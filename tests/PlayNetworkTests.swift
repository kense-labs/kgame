// Run this executable twice. The only out-of-band message is the invitation.
// No replay or game state is shared by the two independent KRun players.
import Foundation

@main
@MainActor
struct PlayNetworkTests {
    static func main() async throws {
        let args = CommandLine.arguments
        let host = args[1] == "host"
        let project = URL(fileURLWithPath: args[2])
        let invite = URL(fileURLWithPath: args[3])
        let kind = args.count > 4 ? args[4] : "play"
        let runtime = try PlayRuntime(project: project)
        let game = runtime.genre!
        let peer = try PlayNetworkPeer(runtime, host ? .host : .guest, queue: DispatchQueue(label: "kgame.network.test"))
        defer { peer.stop(); runtime.cancel() }
        var stopped = false
        var errorMessage: String?
        var actions = 0
        var seen = [Int]()
        var last: PlayFrame = runtime.initial
        peer.onInvite = { code in try! Data(code.utf8).write(to: invite, options: .atomic) }
        peer.onStop = { reason in stopped = true; errorMessage = reason }
        peer.onFrame = { frame, mask in
            precondition((1...4).contains(frame.state[0]-last.state[0]) && mask == frame.state[19] && mask&1024 != 0)
            precondition(frame.objects.isEmpty == runtime.mode.hasPrefix("2d-"))
            if game == 22 && seen.count == 1 {
                // P1 has already moved. P1 attempts to change P2's lane.
                precondition(mask == 1026 && last.state[2] == 1 && frame.state[1...17] == last.state[1...17])
            }
            seen.append(mask)
            last = frame
            print(frame.state.map(String.init).joined(separator: ","))
        }
        peer.input = { _ in
            precondition(last.end == 0, "Requested input after the final move")
            defer { actions += 1 }
            let s = last.state, t = s[0]
            switch game {
            case 11:
                // Both must deliver three distinct crates. Repeats must not score.
                return [16,0,18,0,18,0,16,0][min(actions,7)]
            case 22:
                if host && actions == 1 { return 2 }
                if !host && actions == 0 { return 0 }
                guard s[2] == (host ? 0 : 1) else { return 0 }
                // Two buoys on consecutive turns cost P1 two moves but
                // only delay P2 by one full move in this lane.
                if host && kind == "visitor-wins" && s[13] > 0 { return 4 }
                let i = host ? 7 : 10
                guard let lane = (0..<3).first(where: { s[i+$0] < 6 }) else {
                    preconditionFailure("No legal lane in a running game")
                }
                let delta = (lane - s[1] + 3) % 3
                return 16 | (delta == 0 ? 0 : delta == 1 ? 2 : 1)
            case 33:
                // Only A can score in the first ten seconds. B then plays
                // every window. Verify a full five-round win by B.
                if host { return t == 1 ? 16 : 0 }
                let turn = t/200, round = turn/2
                let phase = (t%40)*(2+round%4)%40
                let distance = abs(min(phase,40-phase) - (4+(round*7+t%200/40*5)%13))
                return (turn+round)%2 == 1 && distance <= 2 ? 16 : 0
            case 41:
                if s[8] == 0 { return (s[5]+s[9])%2 == (host ? 0 : 1) ? 16 : 0 }
                return !host && s[8] == 1 && s[3] <= 7 ? 16 : 0
            case 52:
                if actions == 0 { return host ? 20 : 24 }
                return !host && actions%5 == 0 ? 16 : 0
            case 53:
                if kind == "tie" { return host ? 1 : (t < 9 ? 2 : 10) }
                if kind == "visitor-wins" { return 1 }
                if !host { return 2 }
                let dx = s[3]-s[1]
                return (dx > 7 ? 2 : dx < -8 ? 1 : 0) | (s[2] < -25 ? 8 : 0)
            case 54:
                if s[5] >= 3 { return 0 }
                // Both try the other player's axis as well. Each crane
                // should respond only to inputs from its assigned player.
                let target = (host ? [-200,172,-84] : [84,-92,40])[s[5]]
                let delta = target - s[host ? 1 : 2]
                let wait = (s[5] == 1) == host && s[4] == 0
                let move = wait ? 0 : delta < -8 ? 1 : delta > 8 ? 2 : 0
                return host ? (move | 8) : ((move << 2) | 2)
            case 59:
                if host { return t == 0 ? 16 : 0 }
                if s[2] != 2 { return 0 }
                return s[8] != 2 ? 16 : s[9] != 2 ? 18 : 0
            default: preconditionFailure("unrecognized game")
            }
        }
        if host {
            if kind == "interface" {
                guard let ip = PlayNetworkPeer.localAddress() else {
                    throw PlayNetworkPeer.Fault("LAN test needs a private Ethernet or Wi-Fi address")
                }
                try peer.host(on: ip)
            } else {
                try peer.host(on: "127.0.0.1")
            }
        } else {
            do {
                try peer.join("8.8.8.8:5000#" + Data(repeating: 0,count: 32).base64EncodedString())
                preconditionFailure("a room outside the LAN was accepted")
            } catch is PlayNetworkPeer.Fault {}
            var invitation = try String(contentsOf: invite, encoding: .utf8)
            if kind == "invalid" {
                invitation = String(invitation.prefix { $0 != "#" }) + "#" + Data(repeating: 0,count: 32).base64EncodedString()
            }
            try peer.join(invitation)
        }
        let deadline = ProcessInfo.processInfo.systemUptime + 75
        while !stopped && ProcessInfo.processInfo.systemUptime < deadline {
            // Speed wall time up but preserve the actual four-step cap and all
            // simulation ticks, ACK barriers and network reads.
            if host { peer.drive(1 + Double(seen.count) * 0.25) }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        if kind == "mismatch" || kind == "invalid" {
            precondition(stopped && errorMessage != nil && !peer.ready && seen.isEmpty)
            if host {
                precondition(errorMessage!.hasPrefix(kind == "invalid" ? "邀请不匹配" : "游戏设置不匹配"))
            }
            return
        }
        guard stopped, errorMessage == nil else { throw PlayNetworkPeer.Fault(errorMessage ?? "deadline exceeded") }
        let s = last.state
        precondition(last.end != 0 && !seen.isEmpty)
        precondition(seen.contains { $0&31 != 0 } && seen.contains { $0&992 != 0 })
        precondition(PlayNetworkPeer.outcome(game,s,true) != nil)
        switch game {
        case 11: precondition(last.end == 1 && s[2] == 7 && s[4] == 7 && s[5] == 12)
        case 22:
            if kind == "visitor-wins" {
                precondition(last.end == 2 && s[2] == 1 && s[5] == 3 && Array(s[7...12]) == [6,6,4,6,6,6])
                precondition(PlayNetworkPeer.outcome(game,s,false) == "P2 wins")
            } else {
                precondition(last.end == 1 && s[2] == 0 && s[5] == 3 && Array(s[7...12]) == [6,6,6,6,6,4])
            }
        case 33: precondition(s[5] == 5 && s[7] == 1 && s[8] > s[7])
        case 41: precondition(s[9] == 5 && s[5] == 0)
        case 52: precondition(s[1] == 0 && s[3] == 2 && s[10] == 60 && s[12] == 0)
        case 53:
            if kind == "tie" { precondition(last.end == 2 && s[8]&48 == 48 && s[0] == 13) }
            else if kind == "visitor-wins" { precondition(last.end == 2 && s[8]&48 == 32) }
            else { precondition(last.end == 1 && s[8]&48 == 16) }
        case 54: precondition(last.end == 1 && s[5] == 3)
        case 59: precondition(s[7] == 1 && s[8] == 2 && s[9] == 2 && s[3] >= 30 && s[5] > 0)
        default: preconditionFailure()
        }
    }
}
