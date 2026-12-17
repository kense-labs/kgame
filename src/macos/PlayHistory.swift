// Only retain confirmed KRun snapshots. A slow request may advance several ticks.
import Darwin
import Foundation

struct PlayHistory {
    static let ticksPerSecond = 20

    struct Sample {
        let frame: PlayFrame
        let mask: Int
        let scoreDelta: Int
        let lifeDelta: Int

        var tick: Int { frame.state[0] }
        var isEvent: Bool { scoreDelta != 0 || lifeDelta != 0 }
        var keys: String {
            let names = ["A", "D", "W", "S", "空格"]
            if mask >= 1024 {
                return [0, 5].map { shift in
                    let actions = names.indices.filter { mask & (1 << ($0 + shift)) != 0 }.map { names[$0] }
                    return (shift == 0 ? "P1 " : "P2 ") + (actions.isEmpty ? "–" : actions.joined(separator: "+"))
                }.joined(separator: " / ")
            }
            return mask == 0 ? "松开" : names.indices.filter { mask & (1 << $0) != 0 }
                .map { names[$0] }.joined(separator: "+")
        }
    }

    private(set) var samples: [Sample] = []
    private(set) var index = 0
    var current: Sample? { samples.isEmpty ? nil : samples[index] }

    mutating func reset(_ initial: PlayFrame) {
        samples = [Sample(frame: initial, mask: 0, scoreDelta: 0, lifeDelta: 0)]
        index = 0
    }

    mutating func append(_ frame: PlayFrame, mask: Int) {
        guard let previous = current, frame.state[0] > previous.tick else { return }
        trimFuture()
        samples.append(Sample(frame: frame, mask: mask, scoreDelta: frame.state[5] - previous.frame.state[5],
                              lifeDelta: frame.state.count == 20 ? 0 : frame.state[6] - previous.frame.state[6]))
        let oldest = frame.state[0] - 15 * Self.ticksPerSecond
        while samples[0].tick < oldest { samples.removeFirst() }
        index = samples.count - 1
    }

    mutating func trimFuture() {
        if index + 1 < samples.count { samples.removeSubrange((index + 1)...) }
    }

    mutating func select(_ position: Int) {
        index = max(0, min(samples.count - 1, position))
    }

    func nearest(to tick: Double) -> Int {
        samples.indices.min { abs(Double(samples[$0].tick) - tick) < abs(Double(samples[$1].tick) - tick) } ?? 0
    }

    func eventIndex(forward: Bool) -> Int? {
        if forward { return samples.indices.first { $0 > index && samples[$0].isEvent } }
        return samples.indices.last { $0 < index && samples[$0].isEvent }
    }

    // The native comparison, human description and machine-readable fixture all
    // end at the selected snapshot. Never include an abandoned future branch.
    var recent: ArraySlice<Sample> {
        guard let current else { return [] }
        return samples[...index].drop { $0.tick < current.tick - 3 * Self.ticksPerSecond }
    }

    func report(mode: String, seconds: Int) -> [String: Any]? {
        guard let sample = current else { return nil }
        let s = sample.frame.state
        var report: [String: Any] = [
            "mode": mode, "tick": s[0], "seconds": seconds, "score": s[5], "life": s[6],
            "x": s[1], "y": s[2], "mask": sample.mask, "trace": trace
        ]
        let clip = recent
        if let start = clip.first, clip.count > 1 {
            let steps = zip(clip, clip.dropFirst()).map { [$1.mask, $1.tick - $0.tick] }
            report["replay"] = ["startState": start.frame.state, "steps": steps, "endState": s] as [String: Any]
        }
        return report
    }

    // Include the selected frame, input transitions, events and a position each second.
    // Keep whole observations when a very busy sequence exceeds the draft budget.
    var trace: String {
        guard let current else { return "" }
        var entries: [String] = []
        var last: Sample?
        for sample in recent {
            if let last, last.mask == sample.mask, !sample.isEvent, sample.tick != current.tick,
               sample.tick - last.tick < Self.ticksPerSecond { continue }
            let state = sample.frame.state
            let time = String(format: "%.2fs", Double(sample.tick) / Double(Self.ticksPerSecond))
            var entry = state.count == 20 ? "\(time) \(sample.keys)" : "\(time) \(sample.keys) (\(state[1]),\(state[2]))"
            if sample.scoreDelta != 0 { entry += String(format: " 得分%+d", sample.scoreDelta) }
            if sample.lifeDelta != 0 { entry += String(format: " 生命%+d", sample.lifeDelta) }
            entries.append(entry)
            last = sample
        }
        var result = entries.joined(separator: " → ")
        while result.utf8.count > 480 {
            entries.removeFirst()
            result = "… " + entries.joined(separator: " → ")
        }
        return result
    }
}

// A reload keeps only the last three seconds and one initial frame for the old
// scene, never the previous executable, renderer or an entire 15-second ring.
struct PlayReference: Sendable {
    let initial: PlayFrame
    let seconds: Int
    let samples: [PlayHistory.Sample]

    init?(history: PlayHistory, initial: PlayFrame, seconds: Int) {
        let clip = history.recent
        guard clip.count > 1 else { return nil }
        self.initial = initial
        self.seconds = seconds
        samples = Array(clip)
    }

    func canStart(seconds: Int) -> Bool {
        samples[0].tick < seconds * PlayHistory.ticksPerSecond
    }

    var origin: String {
        let tick = samples[0].tick
        return tick == 0 ? "从开局重放" : "从共用快照 #\(tick) 重放"
    }
}

struct PlayComparison: Sendable {
    let reference: PlayReference
    private(set) var after = PlayHistory()
    private(set) var firstChange: Int?
    private(set) var earlyEnd: Int?

    init(reference: PlayReference, initial: PlayFrame) {
        self.reference = reference
        let start = reference.samples[0]
        // At tick zero each build has its own initial state. A mid-round clip
        // intentionally feeds the same captured state to the replacement guest.
        after.reset(start.tick == 0 ? initial : start.frame)
        if start.tick == 0 && Self.change(start.frame, initial) != nil { firstChange = 0 }
    }

    static func change(_ old: PlayFrame, _ new: PlayFrame) -> String? {
        if old.end != new.end { return "结局" }
        if old.state[5] != new.state[5] { return "得分" }
        if old.state.count == 20 { return old.state == new.state ? nil : "状态" }
        if old.state[6] != new.state[6] { return "生命" }
        if old.state[1...2] != new.state[1...2] { return "位置" }
        if old.state != new.state { return "状态" }
        if old.goal != new.goal { return "目标" }
        if old.objects != new.objects { return "场景" }
        return nil
    }

    var next: (frame: PlayFrame, mask: Int, steps: Int)? {
        guard earlyEnd == nil, let previous = after.current, previous.frame.end == 0,
              after.index + 1 < reference.samples.count else { return nil }
        let sample = reference.samples[after.index + 1]
        return (previous.frame, sample.mask, sample.tick - previous.tick)
    }

    mutating func accept(_ frame: PlayFrame) {
        guard let input = next else { return }
        let old = reference.samples[after.index + 1]
        // A guest can finish inside a batched request. Never pair that terminal
        // snapshot with an old frame from a different tick.
        if frame.state[0] != old.tick {
            earlyEnd = frame.state[0]
            if firstChange == nil { firstChange = earlyEnd }
            return
        }
        after.append(frame, mask: input.mask)
        if firstChange == nil && Self.change(old.frame, frame) != nil { firstChange = old.tick }
        if frame.end != 0 && old.frame.end == 0 { earlyEnd = old.tick }
    }

    var summary: String {
        var text = reference.origin + "   ·   "
        if let firstChange {
            text += "首次差异 #\(firstChange)"
            if let earlyEnd { text += "   ·   新版提前结束" + (earlyEnd == firstChange ? "" : " #\(earlyEnd)") }
        } else {
            text += "\(after.samples.count - 1) 个快照全部一致"
        }
        return text
    }
}

// One private directory per player, supplied by the launching kgame process.
struct PlayFeedback {
    private let file: URL

    init?(path: String?) {
        guard let path, path.hasPrefix("/"), !path.hasSuffix("/") else { return nil }
        let name = (path as NSString).lastPathComponent
        guard name != ".", name != ".." else { return nil }
        let folder = URL(fileURLWithPath: path).deletingLastPathComponent().resolvingSymlinksInPath()
        let roots = [FileManager.default.temporaryDirectory, URL(fileURLWithPath: "/tmp")]
        guard roots.contains(where: { folder.path.hasPrefix($0.resolvingSymlinksInPath().path + "/") }) else { return nil }
        file = folder.appendingPathComponent(name)
        guard validDirectory else { return nil }
    }

    private var validDirectory: Bool {
        var info = stat()
        return lstat(file.deletingLastPathComponent().path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR &&
            info.st_uid == getuid() && info.st_mode & 0o077 == 0
    }

    // Publish a fully written file with an exclusive link. Foundation's .atomic
    // alone would replace a report the parent has not consumed yet.
    func publish(_ history: PlayHistory, mode: String, seconds: Int) throws -> Bool {
        guard validDirectory, let report = history.report(mode: mode, seconds: seconds)
        else { throw CocoaError(.fileWriteNoPermission) }
        let data = try JSONSerialization.data(withJSONObject: report)
        guard data.count < 8192 else { throw CocoaError(.fileWriteUnknown) }
        let staging = file.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        try data.write(to: staging, options: .atomic)
        defer { unlink(staging.path) }
        if link(staging.path, file.path) == 0 { return true }
        if errno == EEXIST { return false }
        throw CocoaError(.fileWriteUnknown)
    }

    func consumeReload() -> Bool {
        let request = file.appendingPathExtension("reload")
        guard validDirectory else { return false }
        let fd = open(request.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return false }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size == 6,
              (try? handle.read(upToCount: 7)) == Data("reload".utf8) else { return false }
        return unlink(request.path) == 0
    }
}
