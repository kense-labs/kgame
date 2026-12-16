// SpeechAnalyzer is Swift-only. Expose the same tap, endAudio and polling
// boundaries used by the K host. Only the host opens the microphone.
import AVFoundation
import Foundation
import Speech

@objc(KgameSpeechResult)
final class KgameSpeechResult: NSObject {
    @objc var bestTranscription: KgameSpeechResult { self }
    @objc let formattedString: String
    @objc let isFinal: Bool

    init(_ text: String, final: Bool) {
        formattedString = text
        isFinal = final
    }
}

@objc(KgameSpeechAnalyzer)
final class KgameSpeechAnalyzer: NSObject, @unchecked Sendable {
    // Only start a local analyzer for an already installed language.
    // Unavailable during preparation lets the host try SFSpeechRecognizer
    // before a single buffer is captured. Never switch mid-recording.
    private enum Phase: Int { case preparing, ready, unavailable, failed, cancelled }
    private let lock = NSLock()
    private var phase = Phase.preparing
    private var pending: KgameSpeechResult?
    private var finalText: String?
    private var drained = false
    private var analyzer: SpeechAnalyzer?
    private let input = AsyncStream.makeStream(of: AnalyzerInput.self, bufferingPolicy: .bufferingOldest(16))
    private var outputFormat: AVAudioFormat?
    private var converter: AVAudioConverter?

    @objc(initWithLocale:)
    init(locale: NSLocale) {
        super.init()
        Task { await run(locale as Locale) }
    }

    @objc var state: Int { lock.withLock { phase.rawValue } }

    @objc func takeResult() -> KgameSpeechResult? {
        lock.withLock {
            defer { pending = nil }
            return pending
        }
    }

    private func fail() {
        lock.withLock {
            if phase == .cancelled { return }
            phase = phase == .preparing ? .unavailable : .failed
            pending = nil
        }
        input.continuation.finish()
    }

    private func run(_ locale: Locale) async {
        do {
            if SpeechTranscriber.isAvailable,
               let lang = await SpeechTranscriber.supportedLocale(equivalentTo: locale),
               await SpeechTranscriber.installedLocales.contains(lang) {
                let module = SpeechTranscriber(locale: lang, preset: .progressiveTranscription)
                try await recognize(module) { String($0.text.characters) }
            } else if let lang = await DictationTranscriber.supportedLocale(equivalentTo: locale),
                      await DictationTranscriber.installedLocales.contains(lang) {
                let module = DictationTranscriber(locale: lang, preset: .progressiveLongDictation)
                try await recognize(module) { String($0.text.characters) }
            } else {
                fail()
            }
        } catch {
            fail()
        }
    }

    private func recognize<M: SpeechModule>(_ module: M, text: (M.Result) -> String) async throws {
        guard state == Phase.preparing.rawValue else { return }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            fail()
            return
        }
        let engine = SpeechAnalyzer(modules: [module], options: .init(priority: .userInitiated, modelRetention: .whileInUse))
        try await engine.start(inputSequence: input.stream)
        let ready = lock.withLock {
            guard phase == .preparing else { return false }
            outputFormat = format
            analyzer = engine
            phase = .ready
            return true
        }
        guard ready else { await engine.cancelAndFinishNow(); return }

        // Final segments are immutable. A provisional segment replaces the
        // previous preview and can never become the delivered transcript.
        var committed = ""
        for try await result in module.results {
            let current = committed + text(result)
            if result.isFinal { committed = current }
            lock.withLock {
                if phase == .ready { pending = KgameSpeechResult(current, final: false) }
            }
        }
        completed(committed)
    }

    // The result sequence and the explicit drain can finish in either
    // order. A late drain failure must still prevent automatic delivery.
    private func completed(_ transcript: String?) {
        lock.withLock {
            guard phase == .ready else { return }
            if let transcript { finalText = transcript } else { drained = true }
            if drained, let finalText { pending = KgameSpeechResult(finalText, final: true) }
        }
    }

    // The AVAudioEngine tap is serial. Feed owned, converted buffers to a
    // bounded stream. Losing audio under load invalidates the entire turn.
    @objc func appendAudioPCMBuffer(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0,
              let format = lock.withLock({ phase == .ready ? outputFormat : nil }) else { return }
        if converter == nil { converter = AVAudioConverter(from: buffer.format, to: format) }
        let size = ceil(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate)
        guard let converter, converter.inputFormat == buffer.format,
              let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(size) + 32)
        else { fail(); return }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: pcm, error: &error) { _, flag in
            if supplied { flag.pointee = .noDataNow; return nil }
            supplied = true
            flag.pointee = .haveData
            return buffer
        }
        if status == .error || error != nil { fail(); return }
        if pcm.frameLength > 0, case .dropped = input.continuation.yield(AnalyzerInput(buffer: pcm)) { fail() }
    }

    @objc func endAudio() {
        input.continuation.finish()
        guard let engine = lock.withLock({ analyzer }) else { return }
        Task {
            do {
                try await engine.finalizeAndFinishThroughEndOfInput()
                completed(nil)
            }
            catch { fail() }
        }
    }

    @objc func cancel() {
        let engine = lock.withLock {
            phase = .cancelled
            pending = nil
            return analyzer
        }
        input.continuation.finish()
        if let engine { Task { await engine.cancelAndFinishNow() } }
    }
}
