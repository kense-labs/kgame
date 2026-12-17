// One KRun guest per player, no state received from the wire ever enters the
// guest. The host chooses the ordered input masks and time steps. The visitor
// replays each command, then acknowledges its digest with the next input.
// Exactly one command can be pending, even if a machine sleeps or lags.
import CryptoKit
import Darwin
import Foundation
import Network

@MainActor final class PlayNetworkPeer {
    enum Role { case host, guest }
    struct Fault: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    nonisolated static func supports(_ genre: Int?) -> Bool {
        PlayRuntime.supportsLAN(genre)
    }

    nonisolated static func hint(_ g: Int, _ s: [Int], _ zh: Bool) -> String? {
        guard s.count == 20, s[19]&1024 != 0 else { return nil }
        switch g {
        case 11: return zh ? "← → 选货箱，空格交付。两人各交三个，与两名电脑队友一起建成星港" :
            "Left/Right selects a crate. Space delivers. Bring three each and finish the port with two bots."
        case 22: return zh ? "P1 房主先行，P2 访客后行。← → 选航道，空格前进，↑ 设浮标。先到港三艘胜" :
            "P1 hosts and moves first. Left/Right selects a lane, Space moves, Up sets a buoy. Dock three ships first."
        case 33: return zh ? "A 是房主，B 是访客。轮到自己时按空格，每两秒一次机会，五局比总分" :
            "A hosts, B visits. On your turn hit Space inside the target. One shot per two seconds. Best score after five rounds."
        case 41: return zh ? "P1 在下，P2 在上。← → 移动，空格轮流发球或接球，先得五分" :
            "P1 bottom, P2 top. Move with Left/Right. Space serves or returns. First to five wins."
        case 52: return zh ? "P1 绿色，P2 红色。↑ ↓ 换线，空格消耗半格增援。攻破任一路获胜" :
            "P1 green, P2 red. Up/Down changes lanes. Space spends half a charge. Breach a base to win."
        case 53: return zh ? "方向键移动，留在光圈内并避开红色障碍。先出局者输，同时出局平局" :
            "Use arrows to stay inside the ring. Dodge the sweeper. First player out loses. Simultaneous exits tie."
        case 54: return zh ? "房主用 ← →，访客用 ↑ ↓。按顺序对准开关并保持，共运三箱" :
            "Host uses Left/Right, visitor Up/Down. Align in order and hold. Deliver three crates together."
        case 59: return zh ? "← → 选岛，己方回合按空格占领。每岛每秒一分，先到三十分获胜" :
            "Select with Left/Right. Space claims an island on your turn. One point per island per second. First to 30 wins."
        default: return nil
        }
    }

    nonisolated static func outcome(_ g: Int, _ s: [Int], _ zh: Bool) -> String? {
        guard s.count == 20, s[19]&1024 != 0, s[18] != 0 else { return nil }
        if g == 11 || g == 54 {
            return s[18] == 1 ? (zh ? "协作成功" : "Team victory") : (zh ? "协作未完成" : "Team incomplete")
        }
        if g == 53 && s[8]&48 == 48 { return zh ? "同时出局 · 平局" : "Simultaneous exit · Draw" }
        if s[18] == 2 {
            let won = g == 22 && s[2] == 1 && s[5] == 3 ||
                g == 33 && s[8] > s[7] || g == 41 && s[9] >= 5 ||
                g == 52 && s[10...12].contains(0) || g == 53 && s[8]&32 != 0 ||
                g == 59 && s[3] >= 30
            return won ? (zh ? "P2 获胜" : "P2 wins") : (zh ? "时间到" : "Time up")
        }
        return zh ? "P1 获胜" : "P1 wins"
    }

    // Invitations bind the listener to the displayed interface, never 0.0.0.0.
    nonisolated static func localAddress() -> String? {
        var start: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&start) == 0, let first = start else { return nil }
        defer { freeifaddrs(first) }
        var item = start
        while let entry = item?.pointee {
            item = entry.ifa_next
            guard let a = entry.ifa_addr, a.pointee.sa_family == AF_INET,
                  entry.ifa_flags & UInt32(IFF_UP) != 0,
                  String(cString: entry.ifa_name).hasPrefix("en") else { continue }
            var address = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard getnameinfo(a, socklen_t(a.pointee.sa_len), &address, socklen_t(address.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(decoding: address.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            if localIPv4(ip) != nil { return ip }
        }
        return nil
    }

    private nonisolated static func localIPv4(_ ip: String) -> IPv4Address? {
        guard let address = IPv4Address(ip) else { return nil }
        let b = address.rawValue
        guard b[0] == 10 || b[0] == 127 || (b[0] == 192 && b[1] == 168) ||
            (b[0] == 172 && (16...31).contains(b[1])) || (b[0] == 169 && b[1] == 254) else { return nil }
        return address
    }

    private let runtime: PlayRuntime
    private let queue: DispatchQueue
    private let identity: Data
    private var listener: NWListener?
    private var socket: NWConnection?
    private var key = SymmetricKey(size: .bits256)
    private var deadline: DispatchWorkItem?
    private var stepping = false
    private var pending = false
    private var remote = 0
    private var next = 0.0
    private(set) var frame: PlayFrame
    private(set) var ready = false
    private(set) var closed = false
    let role: Role
    var onInvite: (String) -> Void = { _ in }
    var onStart: () -> Void = {}
    var onFrame: (PlayFrame,Int) -> Void = { _,_ in }
    var onStop: (String?) -> Void = { _ in }
    var input: (Int) -> Int = { _ in 0 }

    init(_ runtime: PlayRuntime, _ role: Role, queue: DispatchQueue) throws {
        guard Self.supports(runtime.genre) else { throw Fault("本游戏暂不支持双人联机") }
        self.runtime = runtime
        self.role = role
        self.queue = queue
        self.frame = runtime.initial
        let settings = Data("kgame/1/\(runtime.mode)/\(runtime.seconds)/\(runtime.target)".utf8)
        identity = Data(SHA256.hash(data: settings + runtime.guestFingerprint + Self.digest(runtime.initial)))
    }

    private static func digest(_ frame: PlayFrame) -> Data {
        var bytes = Data()
        for values in [frame.state, frame.goal] + frame.objects {
            for value in values {
                bytes.append(UInt8(truncatingIfNeeded: value >> 16))
                bytes.append(UInt8(truncatingIfNeeded: value >> 8))
                bytes.append(UInt8(truncatingIfNeeded: value))
            }
        }
        return Data(SHA256.hash(data: bytes))
    }

    private static func parameters() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        return NWParameters(tls: nil, tcp: tcp)
    }

    func host(on ip: String) throws {
        guard role == .host, !closed, listener == nil, socket == nil, let address = Self.localIPv4(ip) else {
            throw Fault("请先连接局域网")
        }
        let params = Self.parameters()
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(address), port: .any)
        let room = try NWListener(using: params)
        listener = room
        room.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self, !self.closed, let listener = self.listener else { return }
                switch state {
                case .ready:
                    guard let port = listener.port else { self.stop("无法建立房间"); return }
                    let text = self.key.withUnsafeBytes { Data($0).base64EncodedString() }
                    self.onInvite("\(ip):\(port.rawValue)#\(text)")
                case .failed(let err): self.stop("无法建立房间 · \(err.localizedDescription)")
                default: break
                }
            }
        }
        room.newConnectionHandler = { [weak self] client in
            MainActor.assumeIsolated {
                guard let self, self.socket == nil, !self.closed else { client.cancel(); return }
                self.attach(client)
            }
        }
        timeout(300)
        room.start(queue: .main)
    }

    func join(_ invitation: String) throws {
        let parts = invitation.components(separatedBy: CharacterSet(charactersIn: ":#"))
        guard role == .guest, !closed, socket == nil, invitation.utf8.count < 80, parts.count == 3,
              let ip = Self.localIPv4(parts[0]), let number = UInt16(parts[1]), number >= 1024,
              let port = NWEndpoint.Port(rawValue: number),
              let bytes = Data(base64Encoded: parts[2]), bytes.count == 32 else {
            throw Fault("邀请无效，请粘贴完整的局域网邀请")
        }
        key = SymmetricKey(data: bytes)
        attach(NWConnection(host: .ipv4(ip), port: port, using: Self.parameters()))
    }

    private func attach(_ connection: NWConnection) {
        socket = connection
        timeout(10)
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self, !self.closed else { return }
                switch state {
                case .ready:
                    if self.role == .guest { self.send(.join, tick: 0, digest: self.identity) }
                    self.read()
                case .failed(let err): self.stop("连接失败 · \(err.localizedDescription)")
                default: break
                }
            }
        }
        connection.start(queue: .main)
    }

    private func timeout(_ seconds: Int) {
        deadline?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.stop("连接超时，请重新联机") }
        deadline = task
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(seconds), execute: task)
    }

    func stop(_ error: String? = nil) {
        guard !closed else { return }
        closed = true
        deadline?.cancel()
        listener?.cancel()
        listener = nil
        socket?.cancel()
        socket = nil
        onStop(error)
    }

    // Fixed framing: type, tick, buttons, steps as four big-endian UInt16s,
    // a SHA256 digest, and ChaChaPoly's random nonce and authentication tag.
    private enum Op: UInt16 { case join = 1, welcome, command, response }
    private static let packetSize = 8 + 32 + 12 + 16

    private func send(_ op: Op, tick: Int, mask: Int = 0, steps: Int = 0, digest: Data, final: Bool = false) {
        var message = Data()
        for value in [Int(op.rawValue), tick, mask, steps] {
            message.append(UInt8(truncatingIfNeeded: value >> 8))
            message.append(UInt8(truncatingIfNeeded: value))
        }
        message += digest
        guard let bytes = try? ChaChaPoly.seal(message, using: key).combined else { stop("无法发送输入"); return }
        socket?.send(content: bytes, completion: .contentProcessed { [weak self] err in
            MainActor.assumeIsolated {
                if err != nil { self?.stop("对方已离开房间") }
                else if final { self?.stop() }
            }
        })
    }

    private func read() {
        socket?.receive(minimumIncompleteLength: Self.packetSize, maximumLength: Self.packetSize) { [weak self] bytes, _, _, _ in
            MainActor.assumeIsolated {
                guard let self, !self.closed else { return }
                guard let bytes, bytes.count == Self.packetSize else { self.stop("对方已离开房间"); return }
                guard let box = try? ChaChaPoly.SealedBox(combined: bytes),
                      let packet = try? ChaChaPoly.open(box, using: self.key) else { self.stop("邀请不匹配，请重新联机"); return }
                self.receive(packet)
            }
        }
    }

    private func receive(_ data: Data) {
        func field(_ i: Int) -> Int { Int(data[2*i]) * 256 + Int(data[2*i+1]) }
        let op = Op(rawValue: UInt16(field(0)))
        let tick = field(1), mask = field(2), steps = field(3)
        let digest = data.suffix(32)
        timeout(10)
        if !ready {
            guard tick == 0, mask == 0, steps == 0, op == (role == .host ? .join : .welcome), digest == identity else {
                stop("游戏设置不匹配，请打开相同类型、维度和时限的游戏"); return
            }
            if role == .host {
                listener?.cancel()
                listener = nil
                send(.welcome, tick: 0, digest: identity)
            }
            ready = true
            onStart()
            if role == .guest { read() }
        } else if role == .host {
            guard pending, op == .response, mask < 32, steps == 0,
                  tick == frame.state[0], digest == Self.digest(frame) else {
                stop("双方游戏进度不一致，请确认规则版本"); return
            }
            pending = false
            remote = mask
            if frame.end != 0 { stop() }
        } else {
            guard op == .command, tick == frame.state[0], (1...4).contains(steps),
                  (1024...2047).contains(mask), !stepping, frame.end == 0 else { stop("无效的同步指令"); return }
            advance(mask, steps, expected: digest)
        }
    }

    func drive(_ now: Double) {
        guard role == .host, ready, !closed, !stepping, !pending, now >= next, frame.end == 0 else { return }
        if next == 0 { next = now }
        let steps = 1 + min(3, Int((now - next)/0.05))
        next = max(now, next + Double(steps)*0.05)
        let keys = input(frame.state[19]&31) & 31
        advance(1024 | (remote << 5) | keys, steps, expected: nil)
    }

    private func advance(_ mask: Int, _ steps: Int, expected: Data?) {
        stepping = true
        let start = frame
        queue.async { [weak self, runtime] in
            let result = Result { try runtime.step(frame: start, mask: mask, steps: steps) }
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.closed else { return }
                self.stepping = false
                switch result {
                case .failure(let error): self.stop(error.localizedDescription)
                case .success(let frame):
                    let digest = Self.digest(frame)
                    guard expected == nil || expected == digest else {
                        self.stop("游戏规则不同步，请使用相同的项目版本"); return
                    }
                    self.frame = frame
                    self.onFrame(frame,mask)
                    if self.role == .host {
                        self.pending = true
                        self.send(.command, tick: start.state[0], mask: mask, steps: steps, digest: digest)
                    } else {
                        // A terminal ACK has no next turn. Do not consume
                        // input or ask a controller to play a finished board.
                        let keys = frame.end == 0 ? self.input((mask >> 5)&31) & 31 : 0
                        self.send(.response, tick: frame.state[0], mask: keys, digest: digest, final: frame.end != 0)
                        if frame.end != 0 { return }
                    }
                    self.read()
                }
            }
        }
    }
}
