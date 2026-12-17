// swiftc src/macos/{PlayRuntime,PlayHistory}.swift tests/PlayHistoryTests.swift -o /tmp/PlayHistoryTests
import Foundation

@main
enum PlayHistoryTests {
    static func main() throws {
        func snapshot(_ tick: Int, _ score: Int = 0, _ life: Int = 3, end: Int = 0) -> PlayFrame {
            PlayFrame(state: [tick, tick * 2, 410, 2, 0, score, life, 0, 0], objects: [], goal: [0,0], end: end)
        }
        var history = PlayHistory()
        history.reset(snapshot(0))
        precondition(history.report(mode: "sprout", seconds: 60)?["replay"] == nil)
        precondition(PlayReference(history: history, initial: snapshot(0), seconds: 60) == nil)
        for tick in 1...340 { history.append(snapshot(tick), mask: 2) }
        precondition(history.samples.count == 301 && history.samples.first?.tick == 40)
        history.append(snapshot(344, 1), mask: 18)
        history.append(snapshot(346, 1), mask: 0)
        history.append(snapshot(347, 1, 0, end: 2), mask: 1)
        precondition(history.nearest(to: 343) == history.samples.count - 3)
        precondition(history.samples.first?.tick == 47 && history.current?.lifeDelta == -3)
        history.select(history.eventIndex(forward: false)!)
        precondition(history.current?.tick == 344 && history.current?.scoreDelta == 1)
        precondition(history.eventIndex(forward: false) == nil)
        precondition(history.eventIndex(forward: true) == history.samples.count - 1)
        precondition(history.trace.contains("D+空格 (688,410) 得分+1") && !history.trace.contains("生命-3"))
        let midRound = PlayReference(history: history, initial: snapshot(0), seconds: 60)!
        precondition(midRound.canStart(seconds: 15) && !midRound.canStart(seconds: 14))

        let fs = FileManager.default
        let folder = fs.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fs.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fs.removeItem(at: folder) }
        let file = folder.appendingPathComponent("report.json")
        precondition(PlayFeedback(path: nil) == nil && PlayFeedback(path: "relative") == nil)
        precondition(PlayFeedback(path: "/tmp/report.json") == nil)
        let feedback = PlayFeedback(path: file.path)!
        let published = try feedback.publish(history, mode: "sprout", seconds: 60)
        let data = try Data(contentsOf: file)
        let draft = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        precondition(published && data.count < 8192 && draft.count == 10)
        let replay = draft["replay"] as! [String: Any]
        let steps = replay["steps"] as! [[Int]]
        precondition((replay["startState"] as! [Int]) == snapshot(284).state)
        precondition((replay["endState"] as! [Int]) == history.current?.frame.state)
        precondition(steps.count == 57 && steps.last == [18, 4] && steps.reduce(0) { $0 + $1[1] } == 60)
        precondition(draft["mode"] as? String == "sprout" && draft["trace"] as? String == history.trace)
        for (key, value) in ["tick":344, "score":1, "life":3, "x":688, "y":410, "mask":18, "seconds":60] {
            precondition(draft[key] as? Int == value)
        }
        history.trimFuture()
        precondition(history.samples.last?.tick == 344 && history.eventIndex(forward: true) == nil)
        history.append(snapshot(345, 1, 2), mask: 4)
        precondition(history.current?.mask == 4 && history.current?.lifeDelta == -1)
        let blocked = try feedback.publish(history, mode: "sprout", seconds: 60)
        let same = try Data(contentsOf: file)
        precondition(!blocked && same == data)
        try fs.removeItem(at: file)
        let republished = try feedback.publish(history, mode: "sprout", seconds: 60)
        precondition(republished)

        let request = file.appendingPathExtension("reload")
        try Data("invalid".utf8).write(to: request)
        precondition(!feedback.consumeReload())
        try Data("reload".utf8).write(to: request)
        precondition(feedback.consumeReload() && !feedback.consumeReload())
        try fs.createSymbolicLink(at: request, withDestinationURL: file)
        precondition(!feedback.consumeReload())
        history.reset(snapshot(0))
        precondition(history.index == 0 && history.samples.count == 1)
        for tick in 1...90 { history.append(snapshot(tick, tick % 2), mask: tick % 32) }
        precondition(history.trace.utf8.count <= 480 && !history.trace.contains("\n") &&
                     history.trace.contains("(180,410)") && !history.trace.contains("(2,410)"))

        let clip = PlayReference(history: history, initial: snapshot(0), seconds: 60)!
        var run = PlayComparison(reference: clip, initial: snapshot(0, 2))
        precondition(clip.samples.first?.tick == 30 && run.firstChange == nil)
        while let next = run.next {
            let tick = next.frame.state[0] + next.steps
            precondition(next.mask == tick % 32 && next.steps == 1)
            run.accept(snapshot(tick, tick % 2))
        }
        precondition(run.after.samples.count == 61 && run.firstChange == nil)
        history.reset(snapshot(0))
        history.append(snapshot(4), mask: 2)
        history.append(snapshot(7, 1), mask: 18)
        let opening = PlayReference(history: history, initial: snapshot(0), seconds: 60)!
        run = PlayComparison(reference: opening, initial: snapshot(0))
        precondition(run.next?.steps == 4)
        run.accept(snapshot(4, 0, 2))
        precondition(run.firstChange == 4 && run.next?.mask == 18 && run.next?.steps == 3)
        run.accept(snapshot(7, 1))
        precondition(run.firstChange == 4 && run.next == nil)
        run = PlayComparison(reference: opening, initial: snapshot(0, 1))
        precondition(run.firstChange == 0)
        run = PlayComparison(reference: opening, initial: snapshot(0))
        run.accept(snapshot(3, 0, 0, end: 2))
        precondition(run.earlyEnd == 3 && run.firstChange == 3 && run.next == nil && run.after.current?.tick == 0)
        run = PlayComparison(reference: opening, initial: snapshot(0))
        run.accept(snapshot(4, 0, 0, end: 2))
        precondition(run.earlyEnd == 4 && run.firstChange == 4 && run.next == nil && run.after.current?.tick == 4)
        print("PASS native play history, branching, drafts, reload and deterministic comparison")
    }
}
