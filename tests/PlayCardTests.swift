// Compiled in the PlayWindow file scope by play_studio.sh so an off-screen
// AppKit window can exercise the production hit test, clock and replay.
@main
private enum PlayCardTests {
    @MainActor
    static func main() throws {
        _ = NSApplication.shared
        precondition(CommandLine.arguments.count == 4)
        for path in CommandLine.arguments.dropFirst().dropLast() {
            let project = URL(fileURLWithPath: path)
            let game = try PlayRuntime(project: project)
            precondition(game.genre == 3)
            let player = Player(project)
            player.window = PlayWindow(contentRect: CGRect(x: 0, y: 0, width: 960, height: 632),
                                       styleMask: [.titled], backing: .buffered, defer: false)
            player.window.contentView = player.root
            player.root.addSubview(player.surface)
            player.surface.player = player
            player.runtime = game
            player.attachScene(game, initial: game.initial, to: player.surface)
            player.reset()
            player.setPhase(.ready)

            func click(_ x: Double, _ y: Double) {
                let point = player.surface.convert(NSPoint(x: x, y: y), to: nil)
                let event = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [],
                                               timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: player.window.windowNumber, context: nil,
                                               eventNumber: 1, clickCount: 1, pressure: 1)!
                let tick = player.frame!.state[0]
                player.surface.mouseDown(with: event)
                let limit = Date(timeIntervalSinceNow: 3)
                while player.phase == .playing && player.frame!.state[0] < tick+3 && Date() < limit {
                    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.01))
                }
                precondition(player.frame!.state[0] > tick, "Player stopped responding to card input")
            }

            click(237, 245)
            precondition(player.frame!.state[5] == 1 && player.frame!.state[6] == 2)
            click(723, 245)
            precondition(player.frame!.state[5] == 4 && player.frame!.state[6] == 1)
            click(480, 430)
            precondition(player.frame!.state[2] == 2 && player.frame!.state[6] == 3)
            click(237, 245)
            click(480, 245)
            click(480, 430)
            click(237, 245)
            precondition(player.frame!.end == 1 && player.frame!.state[5] == 11)
            let record = player.history.report(mode: game.mode, seconds: game.seconds)!
            let outcome = PlayAudit.report(marker: record, project: project)
            precondition(outcome["ok"] as? Bool == true)
            player.startOver()
            precondition(player.frame!.state == game.initial.state)
            player.setPhase(.paused)
            player.shutdown()
            print("PASS \(game.mode) AppKit clicks, charge, combo, draw, win, replay and restart")
        }
        try multiplayer(URL(fileURLWithPath: CommandLine.arguments.last!))
    }

    // Deliver events only to this window. No global event monitor or desktop access.
    @MainActor static func multiplayer(_ project: URL) throws {
        let game = try PlayRuntime(project: project)
        precondition(game.genre == 54)
        let host = try PlayNetworkPeer(PlayRuntime(project: project), .host, queue: DispatchQueue(label: "test.ui"))
        let player = Player(project)
        defer { player.shutdown(); host.stop() }
        player.window = PlayWindow(contentRect: CGRect(x: 0, y: 0, width: 960, height: 632), styleMask: [.titled], backing: .buffered, defer: false)
        player.window.contentView = player.root
        player.root.addSubview(player.surface)
        player.surface.player = player
        player.runtime = game
        player.attachScene(game, initial: game.initial, to: player.surface)
        player.reset()
        player.setPhase(.ready)
        player.network.install()
        let control = player.root.subviews.compactMap { $0 as? NSButton }.first { $0.title == "联机" }!
        precondition(!control.isHidden && control.title == "联机")
        host.onInvite = { invitation in player.network.joinForTest(invitation) }
        host.input = { _ in 2 }
        try host.host(on: "127.0.0.1")
        func key(_ code: UInt16, down: Bool) {
            let event = NSEvent.keyEvent(with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,windowNumber: player.window.windowNumber,
                context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
            precondition(player.input(event))
        }
        let deadline = Date(timeIntervalSinceNow: 4)
        var pressed = false
        repeat {
            host.drive(ProcessInfo.processInfo.systemUptime)
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.01))
            if player.phase == .playing && !pressed {
                precondition(!player.play.isEnabled && !player.restart.isEnabled && control.title == "离开联机")
                key(125, down: true)
                pressed = true
            }
        } while Date() < deadline && (player.frame?.state[0] ?? 0)<12
        let frame = player.frame!
        precondition(frame.state[0]>=12 && frame.state[1]>0 && frame.state[2]>0)
        key(125,down:false)
        key(53,down:true)
        precondition(!player.network.active && player.phase == .paused)
        precondition(control.title == "联机" && player.play.isEnabled)
        let marker = player.history.report(mode: game.mode, seconds: game.seconds)!
        let replay = PlayAudit.report(marker: marker, project: project)
        precondition(replay["ok"] as? Bool == true)
        print("PASS AppKit player loopback, input + controls, leave and PlayAudit replay #\(frame.state[0])")
    }
}
