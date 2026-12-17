// Build with src/macos/{PlayRuntime,PlayAudit}.swift in a private Helpers/
// directory beside krun, knix and krun-vm, with ../Resources/prebuilt/ available.
// Run from the repository root. Each project and marker is a private fixture.
import Darwin
import Foundation

@main
enum PlayAuditTests {
    static func main() throws {
        let fs = FileManager.default
        let root = fs.temporaryDirectory.appendingPathComponent("kgame-audit-tests-\(UUID().uuidString)")
        let assets = URL(fileURLWithPath: fs.currentDirectoryPath).appendingPathComponent("assets/game")
        try fs.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fs.removeItem(at: root) }
        try fs.copyItem(at: assets.appendingPathComponent("kx"), to: root.appendingPathComponent("kx"))
        let marker = root.appendingPathComponent("mark.json")
        let link = root.appendingPathComponent("link.json")
        try fs.createSymbolicLink(at: link, withDestinationURL: marker)

        func check(_ result: [String: Any], ok: Bool, mode: String? = nil) throws {
            let data = try JSONSerialization.data(withJSONObject: result)
            let passed = result["passed"] as! Int, total = result["total"] as! Int
            let problems = result["problems"] as! [String]
            precondition(data.count < 4096 && result["ok"] as? Bool == ok, String(decoding: data, as: UTF8.self))
            precondition(total > 0 && total == (result["checks"] as! [String]).count)
            precondition(problems.isEmpty == ok && total == passed + problems.count)
            precondition(!(result["summary"] as! String).contains("\n"))
            if let mode { precondition(result["mode"] as? String == mode) }
        }

        for mode in ["tide", "orbit", "sprout", "duel", "frontier"] {
            let project = root.appendingPathComponent(mode)
            try fs.createDirectory(at: project, withIntermediateDirectories: false)
            try fs.copyItem(at: assets.appendingPathComponent("genres"), to: project.appendingPathComponent("genres"))
            try fs.copyItem(at: assets.appendingPathComponent("game.k"), to: project.appendingPathComponent("game.k"))
            try fs.copyItem(at: assets.appendingPathComponent("\(mode).json"), to: project.appendingPathComponent("game.json"))
            let audit = PlayAudit.report(mark: nil, project: project)
            try check(audit, ok: true, mode: mode)
            let tick = audit["tick"] as! Int
            precondition((1...80).contains(tick) && (audit["total"] as! Int) >= 10)
            let game = try PlayRuntime(project: project)
            let first = mode == "tide" ? game.initial : try game.step(frame: game.initial, mask: 4, steps: 3)
            let calls = [[2, 4], [2, 2], [16, 1], [4, 3]]
            let result = try calls.reduce(first) { frame, pair in
                try game.step(frame: frame, mask: pair[0], steps: pair[1])
            }
            let s = result.state
            let replay: [String: Any] = ["startState": first.state, "steps": calls, "endState": s]
            let record: [String: Any] = ["mode": mode, "seconds": game.seconds, "tick": s[0], "x": s[1],
                                         "y": s[2], "score": s[5], "life": s[6], "mask": 4,
                                         "trace": "Test → \(s[0])", "replay": replay]
            func submit(_ edits: [String: Any] = [:], replayEdits: [String: Any] = [:]) throws -> [String: Any] {
                var body = record
                body["replay"] = replay.merging(replayEdits) { _, new in new }
                body.merge(edits) { _, new in new }
                let bytes = try JSONSerialization.data(withJSONObject: body)
                try bytes.write(to: marker)
                let report = PlayAudit.report(mark: marker, project: project)
                let after = try Data(contentsOf: marker)
                precondition(after == bytes)
                return report
            }
            let matched = try submit()
            try check(matched, ok: true, mode: mode)
            precondition(matched["tick"] as? Int == s[0] && matched["kind"] as? String == "replay")
            var different = s
            different[3] += 1
            let mismatch = try submit(replayEdits: ["endState": different])
            try check(mismatch, ok: false, mode: mode)
            precondition((mismatch["summary"] as! String).contains("vx expected"))
            var invalid = first.state
            invalid[mode == "duel" || mode == "frontier" ? 10 : 1] = mode == "duel" ? 6 : mode == "frontier" ? 32 : 32769
            try check(submit(replayEdits: ["startState": invalid]), ok: false)
            if mode == "tide" {
                var changedSpawn = first.state
                changedSpawn[1] += 1
                try check(submit(replayEdits: ["startState": changedSpawn]), ok: false)
                try check(submit(["mode": "orbit"]), ok: false)
                try check(submit(["seconds": game.seconds + 1]), ok: false)
                try check(submit(["replay": NSNull()]), ok: false)
                try check(submit(["tick": true]), ok: false)
                try check(submit(["x": s[1] + 1]), ok: false)
                try check(submit(["mask": 0]), ok: false)
                try check(submit(["trace": "invalid\ntrace"]), ok: false)
                try check(submit(replayEdits: ["startState": [] as [Int]]), ok: false)
                try check(submit(replayEdits: ["endState": Array(s.dropLast())]), ok: false)
                for steps in [[], [[4, 0]], [[4, 5]], [[32, 1]], [[-1, 1]], [[4]], [[0, 2, 1]],
                              Array(repeating: [4, 4], count: 16)] as [[[Int]]] {
                    try check(submit(replayEdits: ["steps": steps]), ok: false)
                }
                try check(PlayAudit.report(mark: link, project: project), ok: false)
                try Data(repeating: 32, count: 8193).write(to: marker)
                try check(PlayAudit.report(mark: marker, project: project), ok: false)
                try fs.removeItem(at: marker)
                try check(PlayAudit.report(mark: marker, project: project), ok: false)
            }
            print("PASS \(mode) audit, first point by tick \(tick), replay and divergence")
        }
        try check(PlayAudit.report(mark: nil, project: root), ok: false)
    }
}
