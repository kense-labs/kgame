// Local MCP over stdio. The launcher selects the sole project for the session.
// Tool arguments carry data only, never a command, working directory or filename.
import Darwin
import Foundation

struct PlayMCP {
    private typealias Object = [String: Any]
    private static let versions = ["2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"]
    private static let markerKeys = ["mode", "seconds", "tick", "x", "y", "score", "life", "mask", "trace", "replay"]
    private static let maxLine = 65_536
    private let project: URL
    private let identity: stat
    private var initialized = false

    static func run(project: URL) -> Int32 {
        let root = project.resolvingSymlinksInPath()
        var info = stat()
        guard root.isFileURL, root.path.hasPrefix("/"), root.path != "/",
              lstat(root.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else {
            FileHandle.standardError.write(Data("Expected a local game directory.\n".utf8))
            return 2
        }
        signal(SIGPIPE, SIG_IGN)
        var server = PlayMCP(project: root, identity: info)
        do { return try server.serve() }
        catch {
            FileHandle.standardError.write(Data("Game MCP stream closed.\n".utf8))
            return 1
        }
    }

    // A pipe may stay open across calls. Respond as soon as the newline
    // arrives, and discard the rest of an oversized line without buffering it.
    private mutating func serve() throws -> Int32 {
        var chunk = [UInt8](repeating: 0, count: 8192)
        var line = Data()
        while true {
            let count = chunk.withUnsafeMutableBytes { Darwin.read(STDIN_FILENO, $0.baseAddress!, $0.count) }
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { throw CocoaError(.fileReadUnknown) }
            if count == 0 {
                if !line.isEmpty { try respond(line) }
                return 0
            }
            for byte in chunk.prefix(count) {
                if byte == 10 {
                    try autoreleasepool { try respond(line) }
                    line.removeAll(keepingCapacity: true)
                } else if line.count <= Self.maxLine {
                    line.append(byte)
                }
            }
        }
    }

    private mutating func respond(_ line: Data) throws {
        guard let reply = dispatch(line) else { return }
        var bytes = try JSONSerialization.data(withJSONObject: reply, options: .withoutEscapingSlashes)
        bytes.append(10)
        try FileHandle.standardOutput.write(contentsOf: bytes)
    }

    private static func integer(_ value: Any?) -> Bool {
        guard let number = value as? NSNumber else { return false }
        return CFGetTypeID(number) == CFNumberGetTypeID() && !CFNumberIsFloatType(number) && number as? Int != nil
    }

    private mutating func dispatch(_ line: Data) -> Object? {
        var id: Any = NSNull()
        func error(_ code: Int, _ message: String) -> Object {
            ["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]]
        }
        func result(_ data: Object) -> Object { ["jsonrpc": "2.0", "id": id, "result": data] }
        guard line.count <= Self.maxLine else { return error(-32600, "Request exceeds 65536 bytes.") }
        guard String(data: line, encoding: .utf8) != nil,
              let value = try? JSONSerialization.jsonObject(with: line, options: .fragmentsAllowed)
        else { return error(-32700, "Parse error") }
        guard let request = value as? Object, request["jsonrpc"] as? String == "2.0",
              let method = request["method"] as? String else { return error(-32600, "Invalid request") }
        // Notifications, including notifications/initialized, have no response.
        guard let requestID = request["id"] else { return nil }
        guard requestID is String || Self.integer(requestID) else { return error(-32600, "Invalid request ID") }
        id = requestID
        guard let params = (request["params"] ?? Object()) as? Object else { return error(-32602, "Invalid params") }
        switch method {
        case "initialize":
            guard !initialized, let version = params["protocolVersion"] as? String else {
                return error(-32602, "Expected one protocol version during initialization.")
            }
            initialized = true
            return result(["protocolVersion": Self.versions.contains(version) ? version : Self.versions.last!,
                           "serverInfo": ["name": "kgame-player", "version": "1.0"],
                           "capabilities": ["tools": ["listChanged": false]]])
        case "ping":
            return result([:])
        case "tools/list", "tools/call":
            guard initialized else { return error(-32002, "Initialize first.") }
            if method == "tools/list" { return result(["tools": Self.tools]) }
            guard let name = params["name"] as? String,
                  let args = (params["arguments"] ?? Object()) as? Object,
                  let report = call(name, args) else { return error(-32602, "Unknown tool or invalid arguments.") }
            let bytes = try? JSONSerialization.data(withJSONObject: report, options: .withoutEscapingSlashes)
            let text = bytes.map { String(decoding: $0, as: UTF8.self) } ?? "Unable to encode the game report."
            return result(["content": [["type": "text", "text": text]], "isError": bytes == nil || report["ok"] as? Bool != true])
        default:
            return error(-32601, "Method not found")
        }
    }

    private static var tools: [Object] {
        let empty: Object = ["type": "object", "properties": Object(), "additionalProperties": false]
        let integer = ["type": "integer"]
        let text = ["type": "string"]
        let state: Object = ["type": "array", "items": integer, "minItems": 9, "maxItems": 13]
        let pair: Object = ["type": "array", "items": integer, "minItems": 2, "maxItems": 2,
                            "description": "[input mask 0–31, tick count 1–4]"]
        let steps: Object = ["type": "array", "items": pair, "minItems": 1, "maxItems": 60]
        let clip: Object = ["type": "object", "required": ["startState", "endState", "steps"],
                            "properties": ["startState": state, "endState": state, "steps": steps],
                            "additionalProperties": false]
        let fields: Object = ["mode": text, "seconds": integer, "tick": integer, "x": integer, "y": integer,
                              "score": integer, "life": integer, "mask": integer, "trace": text, "replay": clip]
        let marker: Object = ["type": "object", "description": "A complete Kgame marker, up to 60 ticks and 8192 bytes.",
                              "properties": fields, "required": markerKeys, "additionalProperties": false]
        let replay: Object = ["type": "object", "properties": ["marker": marker], "required": ["marker"],
                              "additionalProperties": false]
        func tool(_ name: String, _ description: String, _ schema: Object) -> Object {
            ["name": name, "description": description, "inputSchema": schema,
             "annotations": ["readOnlyHint": true, "openWorldHint": false]]
        }
        return [
            tool("kgame_project", "Read the selected game's mode, title, objective, time limit and controls.", empty),
            tool("kgame_audit", "Check the selected game in the native KRun runtime.", empty),
            tool("kgame_replay", "Replay a supplied marker and compare its recorded outcome with the current game.", replay)
        ]
    }

    private func call(_ name: String, _ args: Object) -> Object? {
        var info = stat()
        guard project.resolvingSymlinksInPath().path == project.path, lstat(project.path, &info) == 0,
              info.st_dev == identity.st_dev, info.st_ino == identity.st_ino else {
            return ["ok": false, "summary": "The selected game directory has changed. Restart the server."]
        }
        switch name {
        case "kgame_project" where args.isEmpty:
            // Reading metadata should work without a built guest or compiler.
            guard let game = try? PlayRuntime.settings(project: project) else {
                return ["ok": false, "summary": "Cannot read valid game.json settings."]
            }
            return ["ok": true, "mode": game.mode, "title": game.title, "tagline": game.tagline,
                    "seconds": game.seconds, "ticksPerSecond": PlayHistory.ticksPerSecond,
                    "controls": ["left/A": 1, "right/D": 2, "up/W": 4, "down/S": 8, "space": 16]]
        case "kgame_audit" where args.isEmpty:
            return PlayAudit.report(mark: nil, project: project)
        case "kgame_replay" where args.count == 1:
            // Bound the serialized size, then pass the original numeric types
            // straight to the same validator as --replay. No marker file needed.
            guard let marker = args["marker"] as? Object, Set(marker.keys) == Set(Self.markerKeys),
                  let replay = marker["replay"] as? Object, Set(replay.keys) == ["startState", "endState", "steps"],
                  let bytes = try? JSONSerialization.data(withJSONObject: marker, options: .withoutEscapingSlashes),
                  bytes.count <= 8192 else { return nil }
            return PlayAudit.report(marker: marker, project: project)
        default: return nil
        }
    }
}
