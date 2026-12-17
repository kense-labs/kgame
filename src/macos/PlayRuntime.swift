import CryptoKit
import Darwin
import Foundation

private struct PlayError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct PlayFrame: Decodable, Sendable {
    let state: [Int]
    let objects: [[Int]]
    let goal: [Int]
    let end: Int

    fileprivate func validate(mode: String, limit: Int) throws {
        let catalog = PlayRuntime.genreID(mode) != nil
        let length = catalog ? 20 : mode == "duel" ? 13 : mode == "frontier" ? 11 : 9
        let bounds = -32_768...32_768
        guard state.count == length, state.allSatisfy(bounds.contains),
              (0...limit).contains(state[0]), state[5] >= 0,
              catalog ? (state[18] == end && PlayRuntime.validInput(state[19], mode: mode)) :
                  (state[5] <= 100 && (0...100).contains(state[6])),
              (0...2).contains(end), end != 0 || state[0] < limit,
              goal.count == 2, goal.allSatisfy(bounds.contains),
              objects.count <= 512, objects.allSatisfy({ item in
                  if catalog && mode.hasPrefix("3d-") {
                      return item.count == 10 && item.allSatisfy(bounds.contains) &&
                          (0...16).contains(item[0]) && (0...15).contains(item[1]) &&
                          item[5...7].allSatisfy { (1...8192).contains($0) }
                  }
                  guard item.count == 5, item.allSatisfy(bounds.contains), item[3] > 0 else { return false }
                  if item[0] == 2 { return mode == "frontier" && (0...1).contains(item[4]) }
                  return (0...1).contains(item[0]) && item[4] > 0
              }) else { throw PlayError("Invalid KRun game snapshot.") }
        if mode == "duel" && (!(0...5).contains(state[10]) || !(0...5).contains(state[11])) {
            throw PlayError("Invalid duel pose.")
        }
        if mode == "frontier" && (!(0..<64).contains(state[7]) || !(0..<32).contains(state[10])) {
            throw PlayError("Invalid frontier heading or landmark mask.")
        }
    }
}

final class PlayRuntime: Sendable {
    // Fixed ABI: index = 5 + 2 * genre + perspective. Never sort by localized title.
    static let genres = """
    fighting open-world management-sim card-game strategy
    role-playing casual puzzle action-adventure platformer
    action-rpg massively-multiplayer sandbox survival roguelike
    stealth grand-strategy real-time-strategy tactical-rpg tower-defense
    deck-builder auto-battler board-game logistics city-builder
    farming life-sim pet-care idle physics-sim
    driving-sim flight-sim rhythm party match-three
    merge box-puzzle maze word-game endless-runner
    racing sports football basketball interactive-fiction
    visual-novel horror mystery first-person-shooter third-person-shooter
    bullet-hell twin-stick-shooter battle-arena battle-royale co-op
    puzzle-adventure educational virtual-reality augmented-reality team-challenge
    """.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    static let modes = ["tide", "orbit", "sprout", "duel", "frontier"]
        + genres.flatMap { ["2d-" + $0, "3d-" + $0] }
    static func genreID(_ mode: String) -> Int? {
        guard let i = modes.firstIndex(of: mode), i >= 5 else { return nil }
        return (i - 5) / 2
    }
    static func supportsLAN(_ genre: Int?) -> Bool {
        guard let genre else { return false }
        return [11,22,33,41,52,53,54,59].contains(genre)
    }
    static func validInput(_ mask: Int, mode: String) -> Bool {
        if (0..<32).contains(mask) { return true }
        return (1024...2047).contains(mask) && supportsLAN(genreID(mode))
    }
    private static let probes = [
        10, 4, 4, 16, 16, 16, 16, 16, 2, 18, 16, 16, 16, 2, 16, 8, 4, 4, 2, 4,
        16, 4, 16, 1, 16, 16, 16, 1, 16, 2, 5, 6, 4, 16, 2, 4, 4, 2, 16, 16,
        2, 2, 2, 16, 16, 2, 4, 4, 8, 1, 1, 21, 16, 2, 1, 2, 2, 1, 16, 16
    ]
    let genre: Int?
    let target: Int
    var firstInput: Int { genre.map { Self.probes[$0] } ?? (mode == "frontier" ? 4 : 2) }
    let mode: String
    let title: String
    let tagline: String
    let seconds: Int
    let initial: PlayFrame
    private let guest: PlayGuest
    var guestFingerprint: Data { guest.fingerprint }

    static func settings(project: URL) throws -> (mode: String, index: Int, title: String, tagline: String, seconds: Int, target: Int) {
        let data = try readGameFile(project.appendingPathComponent("game.json"), limit: 65_536)
        guard let settings = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let mode = settings["mode"] as? String, let index = modes.firstIndex(of: mode),
              let number = settings["seconds"] as? NSNumber, CFGetTypeID(number) == CFNumberGetTypeID(),
              !CFNumberIsFloatType(number),
              let seconds = number as? Int, (10...600).contains(seconds),
              let title = settings["title"] as? String, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let tagline = settings["tagline"] as? String, !tagline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw PlayError("Check game.json mode, title, tagline and integer seconds (10–600).") }
        let target = settings["target"] as? Int ?? 5
        guard (1...32767).contains(target) else { throw PlayError("Invalid target.") }
        return (mode, index, title, tagline, seconds, target)
    }

    init(project: URL, cancellation: Cancellation = Cancellation()) throws {
        let (mode, index, title, tagline, seconds, target) = try Self.settings(project: project)
        self.genre = Self.genreID(mode)
        self.target = target
        self.mode = mode
        self.title = title
        self.tagline = tagline
        self.seconds = seconds
        guest = try PlayGuest(project: project, mode: mode, index: index, limit: seconds * 20, token: cancellation)
        initial = try guest.snapshot(previous: [], mask: 0, steps: 0)
    }

    func step(frame: PlayFrame, mask: Int, steps: Int) throws -> PlayFrame {
        try guest.token.check()
        guard Self.validInput(mask, mode: mode), (0...4).contains(steps) else { throw PlayError("Invalid game input.") }
        if steps == 0 { return initial }
        try frame.validate(mode: mode, limit: guest.limit)
        if frame.end != 0 { return frame }
        return try guest.snapshot(previous: frame.state, mask: mask, steps: steps)
    }

    func cancel() { guest.token.cancel() }

    // The window owns this token before the first frame exists, including during a rebuild.
    final class Cancellation: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false
        private var active: Process?

        func cancel() {
            lock.withLock {
                cancelled = true
                if let active { stop(active) }
            }
        }

        fileprivate func check() throws {
            if lock.withLock({ cancelled }) { throw CancellationError() }
        }

        private func stop(_ child: Process) {
            guard child.isRunning else { return }
            let pid = child.processIdentifier
            // Include compiler and KRun children when Foundation created a private process group.
            if pid > 1 { kill(getpgid(pid) == pid ? -pid : pid, SIGKILL) }
        }

        @discardableResult
        fileprivate func run(_ tool: URL, _ arguments: [String], in directory: URL,
                             timeout: Int, knix: URL? = nil) throws -> Data {
            let child = Process()
            child.executableURL = tool
            child.arguments = arguments
            child.currentDirectoryURL = directory
            if let knix {
                child.environment = ["KRUN_KNIX_BIN": knix.path, "PATH": "/usr/bin:/bin",
                                     "HOME": directory.path, "TMPDIR": directory.path]
            }
            let pipes = [Pipe(), Pipe()]
            child.standardInput = FileHandle.nullDevice
            child.standardOutput = pipes[0]
            child.standardError = pipes[1]
            let finished = DispatchSemaphore(value: 0)
            child.terminationHandler = { _ in finished.signal() }
            try lock.withLock {
                if cancelled { throw CancellationError() }
                guard active == nil else { throw PlayError("A game request is already running.") }
                try child.run()
                active = child
            }
            defer {
                lock.withLock {
                    stop(child)
                    active = nil
                }
            }

            // Drain both streams while the child runs. A noisy guest must never block on
            // a full pipe, consume unlimited memory, or outlive the snapshot deadline.
            let deadline = DispatchTime.now() + .seconds(timeout)
            let expired = PlayError("\(tool.lastPathComponent) timed out.")
            var descriptors = pipes.map { pollfd(fd: $0.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0) }
            for descriptor in descriptors {
                guard fcntl(descriptor.fd, F_SETFL, O_NONBLOCK) == 0 else { throw PlayError("Could not open game output.") }
            }
            var chunk = [UInt8](repeating: 0, count: 16_384)
            var output = [Data(), Data()]
            while descriptors.contains(where: { $0.fd >= 0 }) {
                try check()
                guard DispatchTime.now() < deadline else { throw expired }
                if poll(&descriptors, 2, 100) < 0 {
                    if errno == EINTR { continue }
                    throw PlayError("Could not read game output.")
                }
                for i in pipes.indices where descriptors[i].revents != 0 {
                    let length = chunk.withUnsafeMutableBytes { Darwin.read(descriptors[i].fd, $0.baseAddress!, $0.count) }
                    if length > 0 {
                        output[i].append(contentsOf: chunk.prefix(length))
                        guard output[i].count <= 131_072 else { throw PlayError("Excessive game output.") }
                    } else if length == 0 {
                        descriptors[i].fd = -1
                    } else if errno != EINTR && errno != EAGAIN {
                        throw PlayError("Could not read game output.")
                    }
                }
            }
            guard finished.wait(timeout: deadline) == .success else { throw expired }
            try check()
            let code = child.terminationStatus + (child.terminationReason == .uncaughtSignal ? 128 : 0)
            guard code == 0 else {
                let detail = String(decoding: (output[1].isEmpty ? output[0] : output[1]).prefix(1500), as: UTF8.self)
                throw PlayError("\(tool.lastPathComponent) exited with \(code). \(detail)")
            }
            return output[0]
        }
    }
}

// Reject device files, FIFOs and oversized inputs before reading project data.
private func readGameFile(_ file: URL, limit: Int = 8_388_608) throws -> Data {
    let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
    let error = PlayError("Cannot read \(file.lastPathComponent). Check its size and permissions.")
    guard fd >= 0 else { throw error }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    var info = stat()
    guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
          info.st_size > 0, info.st_size <= limit,
          let data = try handle.read(upToCount: Int(info.st_size) + 1), data.count == info.st_size
    else { throw error }
    return data
}

private final class PlayGuest: Sendable {
    let fingerprint: Data
    let token: PlayRuntime.Cancellation
    let limit: Int
    private let mode: String
    private let index: Int
    private let krun: URL
    private let knix: URL
    private let directory: URL
    private let binary: URL

    init(project: URL, mode: String, index: Int, limit: Int, token: PlayRuntime.Cancellation) throws {
        self.mode = mode
        self.index = index
        self.limit = limit
        self.token = token
        try token.check()
        let helpers = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        krun = helpers.appendingPathComponent("krun")
        knix = helpers.appendingPathComponent("knix")
        let fs = FileManager.default
        guard fs.isExecutableFile(atPath: krun.path), fs.isExecutableFile(atPath: knix.path) else {
            throw PlayError("kgame requires the bundled KRun and knix helpers.")
        }
        let resources = helpers.deletingLastPathComponent().appendingPathComponent("Resources")
        let image = try GuestBuild.resolve(project: project, resources: resources, token: token)
        fingerprint = Data(SHA256.hash(data: image))
        // Pin the verified bytes for the whole session, even when the project is edited mid-game.
        directory = fs.temporaryDirectory.appendingPathComponent("kgame-play-\(UUID().uuidString)")
        binary = directory.appendingPathComponent(GuestBuild.name)
        try fs.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do { try image.write(to: binary, options: .withoutOverwriting) }
        catch { try? fs.removeItem(at: directory); throw error }
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    func snapshot(previous: [Int], mask: Int, steps: Int) throws -> PlayFrame {
        let payload = ([index, limit, mask, steps] + previous).map(String.init).joined(separator: ",")
        let data = try token.run(krun, ["run", "--", binary.path, payload], in: directory, timeout: 5, knix: knix)
        guard let frame = try? JSONDecoder().decode(PlayFrame.self, from: data) else {
            throw PlayError("KRun returned an unreadable game snapshot.")
        }
        try frame.validate(mode: mode, limit: limit)
        let tick = previous.first ?? 0
        guard (frame.end == 0 && frame.state[0] == tick + steps) ||
              (frame.end != 0 && frame.state[0] > tick && frame.state[0] <= tick + steps)
        else { throw PlayError("Unexpected KRun game tick.") }
        return frame
    }
}

private enum GuestBuild {
    #if arch(arm64)
    static let arch = "aarch64"
    #else
    static let arch = "x86_64"
    #endif
    static let name = "game-\(arch)"
    // Keep these flags, filenames and their digest encoding in sync with assets/game/run.py.
    static let flags = ["-static", "-fPIE", "-O2", "-s", "-DK_STACK_RESERVE=1048576", "-DK_STACK_GAP=65536"]
    // knix executes the ARM guest on XNU, where x18 is reserved by the OS.
    static let armFlags = ["-mcpu=generic+reserve_x18"]
    static let modules = ["src/application/app.k", "src/domain/ecs.k", "src/domain/spatial.k"]
    // Exact source sets of the stock 0.4.2 and two pre-3D catalog templates.
    // Hash sorted (path + NUL + SHA256(contents)) without build flags. Never
    // trust a project's own manifest to claim compatibility with new gameplay.
    static let legacyTemplates: Set<String> = [
        "285fd7c4fa40deb15e35ca74d6a1fdd4f293aaad37a11950f3abfbe9e3485be8",
        "d60eb7c8a5827ea2907be32adfef00461493691f905526555b028ec7c237c382",
        "e55dce26f3d63acc6e06e4bc74e066d374bed9e38fb0b8ec3bdaa80c1931e0c4",
    ]
    struct Manifest: Codable {
        let sources: String
        let binaries: [String: String]
    }

    static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    static func digest(_ data: Data) throws -> String {
        guard data.count >= 64, data.starts(with: [0x7f, 69, 76, 70, 2, 1, 1]),
              (data[16] == 2 || data[16] == 3), data[17] == 0,
              data[18] == (arch == "aarch64" ? 183 : 62), data[19] == 0 else {
            throw PlayError("Invalid \(arch) Linux ELF guest.")
        }
        return hex(SHA256.hash(data: data))
    }

    static func resolve(project: URL, resources: URL, token: PlayRuntime.Cancellation) throws -> Data {
        let fs = FileManager.default
        var roots = [project, project.deletingLastPathComponent()].map { $0.appendingPathComponent("kx") }
        if let home = ProcessInfo.processInfo.environment["KX_HOME"], !home.isEmpty {
            roots = [URL(fileURLWithPath: (home as NSString).expandingTildeInPath)]
        }
        guard let kx = roots.first(where: { root in
            modules.allSatisfy { fs.fileExists(atPath: root.appendingPathComponent($0).path) }
        }) else { throw PlayError("Missing KX sources. Check kx/ or KX_HOME.") }
        var files = ["game.k": try readGameFile(project.appendingPathComponent("game.k"))]
        if fs.fileExists(atPath: project.appendingPathComponent("genres").path) {
            for key in ["genres/first.k", "genres/middle.k", "genres/last.k"] {
                files[key] = try readGameFile(project.appendingPathComponent(key))
            }
        }
        if fs.fileExists(atPath: project.appendingPathComponent("genres/world.k").path) {
            files["genres/world.k"] = try readGameFile(project.appendingPathComponent("genres/world.k"))
            let key = "src/domain/spatial3d.k"
            let local = project.appendingPathComponent("kx").appendingPathComponent(key)
            let shared = project.deletingLastPathComponent().appendingPathComponent("kx").appendingPathComponent(key)
            files[key] = try readGameFile(fs.fileExists(atPath: local.path) ? local : shared)
        }
        for key in modules { files[key] = try readGameFile(kx.appendingPathComponent(key)) }
        var sources = Data()
        for (key, data) in files.sorted(by: { $0.key < $1.key }) {
            sources.append(Data((key + "\0").utf8))
            sources.append(Data(SHA256.hash(data: data)))
        }
        let legacy = legacyTemplates.contains(hex(SHA256.hash(data: sources)))
        var sourceHash = SHA256()
        for flag in flags + armFlags { sourceHash.update(data: Data((flag + "\0").utf8)) }
        sourceHash.update(data: sources)
        let signature = hex(sourceHash.finalize())
        let cache = URL.cachesDirectory.appendingPathComponent("ai.kense.kgame/guests/\(signature)/\(arch)")
        let bundled = resources.appendingPathComponent("prebuilt")
        // A legacy project's own ELF may use x18. Leave it untouched and
        // only accept a replacement from the application bundle.
        let candidates = legacy ? [bundled] : [project.appendingPathComponent("prebuilt"),
                                               project.appendingPathComponent("build/\(arch)"), bundled, cache]
        for folder in candidates {
            guard let data = try? readGameFile(folder.appendingPathComponent("manifest.json"), limit: 65_536),
                  let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
                  legacy || manifest.sources == signature, let expected = manifest.binaries[arch],
                  let image = try? readGameFile(folder.appendingPathComponent(name)),
                  (try? digest(image)) == expected else { continue }
            return image
        }

        let compiler = try tool("k", project: project)
        let zig = try tool("zig", project: project)
        let stage = fs.temporaryDirectory.appendingPathComponent("kgame-build-\(UUID().uuidString)")
        try fs.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fs.removeItem(at: stage) }
        for (key, data) in files {
            let file = stage.appendingPathComponent(key)
            try fs.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file)
        }
        try token.run(compiler, ["--standalone", "-O2", "-o", "game.c", "game.k"], in: stage, timeout: 120)
        let buildFlags = flags + (arch == "aarch64" ? armFlags : [])
        try token.run(zig, ["cc", "-target", "\(arch)-linux-musl"] + buildFlags +
                      ["-ffile-prefix-map=\(stage.path)=.", "game.c", "-o", name], in: stage, timeout: 300)
        let image = try readGameFile(stage.appendingPathComponent(name))
        let manifest = Manifest(sources: signature, binaries: [arch: try digest(image)])
        // Play from memory even if this user's cache isn't writable.
        try? fs.createDirectory(at: cache, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? image.write(to: cache.appendingPathComponent(name), options: .atomic)
        try? JSONEncoder().encode(manifest).write(to: cache.appendingPathComponent("manifest.json"), options: .atomic)
        return image
    }

    static func tool(_ name: String, project: URL) throws -> URL {
        let environment = ProcessInfo.processInfo.environment
        let override = environment[name.uppercased()].flatMap { $0.isEmpty ? nil : ($0 as NSString).expandingTildeInPath }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var directories = ["\(home)/.local/bin", "\(home)/.klang/current", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
        directories += (environment["PATH"] ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        // Allow a private toolchain for Finder launches without changing the user's shell.
        directories.append("\(home)/Library/Application Support/kgame/Toolchains/\(name)")
        let command = override ?? name
        let candidates = command.hasPrefix("/") ? [command] : directories.map { "\($0)/\(command)" }
        let root = project.resolvingSymlinksInPath().path + "/"
        for path in candidates {
            let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            if !url.path.hasPrefix(root), FileManager.default.isExecutableFile(atPath: url.path) { return url }
        }
        throw PlayError("Changed or missing game guest. Install K and Zig and check \(name.uppercased()).")
    }
}
