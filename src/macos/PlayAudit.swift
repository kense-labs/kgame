import Darwin
import Foundation

// Headless probes share the player's guest loader, tick limits and input protocol.
// No window, project commands or project-local writes are needed.
enum PlayAudit {
    private struct Report {
        let kind: String
        var mode = ""
        var tick = 0
        var checks: [String] = []
        var problems: [String] = []
        var detail = ""

        mutating func check(_ name: String, _ passed: Bool, _ failure: String) {
            checks.append(name)
            if !passed { problems.append(failure) }
        }

        var result: [String: Any] {
            let passed = checks.count - problems.count
            let subject = kind == "audit" ? "Fixed input probes" : "Recorded inputs"
            let summary = "\(subject) \(passed)/\(checks.count). \(problems.first ?? detail)"
            return ["kind": kind, "mode": mode, "tick": tick, "ok": problems.isEmpty,
                    "passed": passed, "total": checks.count, "summary": summary,
                    "checks": checks, "problems": problems]
        }
    }

    static func run(mark: URL?, project: URL) -> Int32 {
        let result = report(mark: mark, project: project)
        guard var data = try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys, .withoutEscapingSlashes]),
              data.count < 4096 else {
            print(#"{"ok":false,"passed":0,"total":1,"mode":"","tick":0,"summary":"Could not encode report.","problems":["Invalid report."],"checks":["Report"]}"#)
            return 1
        }
        data.append(10)
        FileHandle.standardOutput.write(data)
        return result["ok"] as? Bool == true ? 0 : 1
    }

    static func report(mark: URL?, project: URL) -> [String: Any] {
        evaluate(project, kind: mark == nil ? "audit" : "replay") { try mark.map(Recording.init) }
    }

    // MCP has already decoded the object. Keep its numeric types intact.
    static func report(marker: [String: Any], project: URL) -> [String: Any] {
        evaluate(project, kind: "replay") { try Recording(marker) }
    }

    private static func evaluate(_ project: URL, kind: String, load: () throws -> Recording?) -> [String: Any] {
        var report = Report(kind: kind)
        do {
            let recording = try load()
            let game = try PlayRuntime(project: project)
            report.mode = game.mode
            if let recording {
                try replay(recording, game, &report)
            } else {
                try audit(game, &report)
            }
        } catch let error as InvalidRecording {
            report.check("Recording", false, error.reason)
        } catch {
            // A compiler or guest can return arbitrary text. Only include its short
            // diagnostic headline, never raw command output or lines of source.
            let headline = error.localizedDescription.components(separatedBy: ". ").first ?? ""
            let reason = headline.utf8.prefix(140).filter { (32...126).contains($0) }
            report.check("Runtime", false, reason.isEmpty ? "Could not run the KRun guest." : String(decoding: reason, as: UTF8.self))
        }
        return report.result
    }

    private static func same(_ a: PlayFrame, _ b: PlayFrame) -> Bool {
        a.state == b.state && a.goal == b.goal && a.objects == b.objects && a.end == b.end
    }

    private static func audit(_ game: PlayRuntime, _ report: inout Report) throws {
        let start = game.initial
        let frontier = game.mode == "frontier"
        report.check("Spawn", start.state[0] == 0 && start.end == 0 && (game.genre != nil || start.state[6] > 0),
                     "Expected a live player at tick 0.")
        func probe(_ mask: Int, _ count: Int = 4) throws -> PlayFrame {
            try game.step(frame: start, mask: mask, steps: count)
        }
        let idle = try probe(0)
        if game.genre != nil {
            let action = try probe(game.firstInput)
            report.tick = action.state[0]
            report.check("Input", action.state[0] == 4 && action.state[1...18] != idle.state[1...18],
                         "No simulation response to the genre control.")
            let release = try game.step(frame: action, mask: 0, steps: 1)
            report.check("Release", release.state[19] == 0, "Input remained latched.")
            let reset = try game.step(frame: release, mask: 0, steps: 0)
            report.check("Restart", same(start, reset), "Initial state differs after restart.")
            let repeatAction = try game.step(frame: reset, mask: game.firstInput, steps: 4)
            report.check("Replay", same(action, repeatAction), "The same input diverged.")
            try boundary(game, start, game.firstInput, &report)
            return
        }
        let left = try probe(1), right = try probe(2), up = try probe(4), down = try probe(8)
        report.tick = idle.state[0]
        report.check("Idle", idle.state[0] == 4 && idle.end == 0, "The opening four idle ticks did not stay playable.")
        if frontier {
            let heading = idle.state[7]
            report.check("Turn left", (heading - left.state[7] + 64) % 64 > 0 &&
                         (heading - left.state[7] + 64) % 64 < 32, "A did not turn left at spawn.")
            report.check("Turn right", (right.state[7] - heading + 64) % 64 > 0 &&
                         (right.state[7] - heading + 64) % 64 < 32, "D did not turn right at spawn.")
        } else {
            report.check("Move left", left.state[1] < idle.state[1], "A did not move left relative to idle at tick 4.")
            report.check("Move right", right.state[1] > idle.state[1], "D did not move right relative to idle at tick 4.")
        }
        let jump = game.mode == "sprout" || game.mode == "duel"
        report.check(jump ? "Jump" : "Move forward", up.state[2] < idle.state[2],
                     jump ? "W did not jump at spawn." : "W did not move forward at spawn.")
        if game.mode == "duel" {
            report.check("Guard", down.state[10] == 3, "S did not produce a guard pose at tick 4.")
        } else if !jump {
            report.check("Move back", down.state[2] > idle.state[2], "S did not move back at spawn.")
        }
        switch game.mode {
        case "tide":
            let boost = try probe(18)
            report.check("Boost", boost.state[1] > right.state[1], "D + Space did not outpace D alone at tick 4.")
        case "orbit":
            let coast = try game.step(frame: right, mask: 0, steps: 3)
            let brake = try game.step(frame: right, mask: 16, steps: 3)
            report.check("Brake", coast.state[1] > right.state[1] && abs(brake.state[3]) < abs(coast.state[3]),
                         "After D for four ticks, Space did not slow the ship relative to coasting.")
        case "sprout":
            let leap = try probe(16)
            report.check("Space jump", leap.state[2] < idle.state[2], "Space did not lift the player from the platform.")
        case "duel":
            let windup = try probe(16, 1), punch = try probe(16)
            report.check("Punch", windup.state[10] == 1 && punch.state[10] == 2,
                         "Space did not produce a windup at tick 1 and strike at tick 4.")
        default:
            let leap = try probe(16)
            report.check("Jump", leap.state[8] > idle.state[8], "Space did not raise the player above the starting ground.")
        }

        // Exercise the real opening route. A failure only describes this bounded
        // input sequence, since an edited level may require a different path.
        let mask = frontier ? 4 : jump ? 18 : 2
        let keys = frontier ? "W" : jump ? "D + Space" : "D"
        var frame = start
        var trail: [PlayFrame] = []
        while frame.end == 0 && frame.state[0] < 80 && frame.state[5] <= start.state[5] {
            frame = try game.step(frame: frame, mask: mask, steps: 4)
            trail.append(frame)
            report.tick = frame.state[0]
        }
        report.check("First point", frame.state[5] > start.state[5],
                     "No point holding \(keys) for \(report.tick) ticks. Stopped at (\(frame.state[1]), \(frame.state[2])).")
        report.detail = "First point observed by tick \(report.tick) holding \(keys)."
        var repeated = try game.step(frame: frame, mask: 0, steps: 0)
        report.check("Restart", same(repeated, start), "Restart did not restore the initial frame.")
        var mismatch: Int?
        for expected in trail {
            repeated = try game.step(frame: repeated, mask: mask, steps: 4)
            if !same(expected, repeated) { mismatch = expected.state[0]; break }
        }
        report.check("Repeat route", mismatch == nil, "Repeating \(keys) diverged by tick \(mismatch ?? 0).")

        try boundary(game, start, mask, &report)
    }

    private static func boundary(_ game: PlayRuntime, _ start: PlayFrame, _ mask: Int, _ report: inout Report) throws {
        // Boundary fixture, independent of the from-spawn route above.
        let limit = game.seconds * 20
        var state = start.state
        state[0] = limit - 1
        let late = PlayFrame(state: state, objects: start.objects, goal: start.goal, end: 0)
        let end = try game.step(frame: late, mask: 0, steps: 4)
        report.check("Timeout boundary", end.state[0] == limit && end.end == 2,
                     "An idle snapshot one tick before timeout did not lose at tick \(limit).")
        let held = try game.step(frame: end, mask: mask, steps: 1)
        report.check("Terminal state", end.end != 0 && same(held, end), "The round advanced after timeout.")
        let rejected = (try? game.step(frame: start, mask: 32, steps: 1)) == nil && (try? game.step(frame: start, mask: 0, steps: 5)) == nil
        report.check("Input limits", rejected, "The player accepted an invalid key mask or batch size.")
    }

    private static func replay(_ record: Recording, _ game: PlayRuntime, _ report: inout Report) throws {
        guard record.mode == game.mode && record.seconds == game.seconds else {
            throw InvalidRecording("The marker's mode or time limit differs from this project.")
        }
        guard record.start[0] != 0 || record.start == game.initial.state else {
            throw InvalidRecording("The tick 0 snapshot differs from this project's initial state.")
        }
        // The KRun snapshot protocol consumes only the state vector. Never
        // reconstruct a session from a human-readable trace or merge calls.
        var frame = PlayFrame(state: record.start, objects: [], goal: [0, 0], end: 0)
        report.tick = record.start[0]
        for step in record.steps {
            guard frame.end == 0 else { break }
            frame = try game.step(frame: frame, mask: step.mask, steps: step.count)
            report.tick = frame.state[0]
        }
        let expected = record.end
        let changes = expected.indices.filter { expected[$0] != frame.state[$0] }
        let names = ["tick", "x", "y", "vx", "vy", "score", "life"]
        let diff = changes.prefix(4).map { i in
            let key = i < names.count ? names[i] : "state[\(i)]"
            return "\(key) expected \(expected[i]), got \(frame.state[i])"
        }.joined(separator: ", ")
        report.check("End state", changes.isEmpty, "Replay from tick \(record.start[0]) differs. \(diff).")
        report.detail = "Matched all \(expected.count) state values at tick \(report.tick) from tick \(record.start[0])."
    }
}

private struct InvalidRecording: Error {
    let reason: String
    init(_ reason: String) { self.reason = reason }
}

private struct Recording {
    let mode: String
    let seconds: Int
    let start: [Int]
    let end: [Int]
    let steps: [(mask: Int, count: Int)]

    init(_ file: URL) throws {
        let invalid = InvalidRecording("Expected a regular marker file with a complete recording (1–60 ticks).")
        guard file.isFileURL else { throw invalid }
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw invalid }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, (1...8192).contains(info.st_size),
              let data = try? handle.read(upToCount: Int(info.st_size) + 1), data.count == info.st_size,
              let marker = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { throw invalid }
        try self.init(marker)
    }

    init(_ marker: [String: Any]) throws {
        let invalid = InvalidRecording("Malformed marker or incomplete input recording (expected 1–60 ticks).")
        guard let slug = marker["mode"] as? String,
              PlayRuntime.modes.contains(slug),
              let trace = marker["trace"] as? String, trace.utf8.count <= 480,
              trace.utf8.allSatisfy({ $0 >= 32 && $0 != 127 }),
              let recording = marker["replay"] as? [String: Any],
              let calls = recording["steps"] as? [[Any]], (1...60).contains(calls.count)
        else { throw invalid }

        func integer(_ value: Any?) throws -> Int {
            guard let number = value as? NSNumber, CFGetTypeID(number) == CFNumberGetTypeID(),
                  !CFNumberIsFloatType(number), let result = number as? Int else { throw invalid }
            return result
        }
        let duration = try integer(marker["seconds"])
        guard (10...600).contains(duration) else { throw invalid }
        func snapshot(_ key: String) throws -> [Int] {
            let length = PlayRuntime.genreID(slug) != nil ? 20 : slug == "duel" ? 13 : slug == "frontier" ? 11 : 9
            guard let raw = recording[key] as? [Any], raw.count == length else { throw invalid }
            let s = try raw.map { try integer($0) }
            guard s.allSatisfy((-32768...32768).contains), (0...duration*20).contains(s[0]),
                  length == 20 ? (s[5] >= 0 && (0...2).contains(s[18]) && PlayRuntime.validInput(s[19], mode: slug)) :
                      ((0...100).contains(s[5]) && (0...100).contains(s[6])),
                  slug != "duel" || ((0...5).contains(s[10]) && (0...5).contains(s[11])),
                  slug != "frontier" || ((0..<64).contains(s[7]) && (0..<32).contains(s[10]))
            else { throw invalid }
            return s
        }
        let first = try snapshot("startState"), last = try snapshot("endState")
        var batches: [(Int, Int)] = []
        var ticks = 0
        for pair in calls {
            guard pair.count == 2 else { throw invalid }
            let mask = try integer(pair[0]), count = try integer(pair[1])
            guard PlayRuntime.validInput(mask, mode: slug), (1...4).contains(count) else { throw invalid }
            batches.append((mask, count))
            ticks += count
        }
        guard ticks <= 60, first[0] + ticks == last[0], first.count == 20 ? first[18] == 0 : first[6] > 0,
              try integer(marker["tick"]) == last[0], try integer(marker["mask"]) == batches.last?.0,
              try integer(marker["score"]) == last[5], try integer(marker["life"]) == last[6],
              try integer(marker["x"]) == last[1], try integer(marker["y"]) == last[2]
        else { throw invalid }
        mode = slug
        seconds = duration
        start = first
        end = last
        steps = batches
    }
}
