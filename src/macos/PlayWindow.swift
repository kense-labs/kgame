// Native, standalone window. KRun owns gameplay; only interpolate its snapshots.
import AppKit
import SceneKit

private enum Phase { case loading, ready, playing, paused, won, lost, error }
private let keyBits: [UInt16: Int] = [0:1, 123:1, 2:2, 124:2, 13:4, 126:4, 1:8, 125:8, 49:16]
private let accent = NSColor(srgbRed: 0.42, green: 0.94, blue: 0.77, alpha: 1)

private final class PlayWindow: NSWindow {
    weak var player: Player?
    override var canBecomeKey: Bool { true }
    override func sendEvent(_ event: NSEvent) {
        if (event.type == .keyDown || event.type == .keyUp) &&
            (event.type == .keyUp || event.modifierFlags.intersection([.command, .control, .option]).isEmpty) &&
            player?.input(event) == true { return }
        super.sendEvent(event)
    }
}

private final class GameSurface: NSView {
    weak var player: Player?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func mouseDown(with event: NSEvent) {
        if player?.phase != .playing { player?.toggle() }
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let player, let c = NSGraphicsContext.current?.cgContext, bounds.width > 0 else { return }
        c.saveGState()
        c.scaleBy(x: bounds.width/960, y: bounds.height/540)
        if let runtime = player.runtime, let snapshot = player.frame {
            if let island = player.frontier { island.drawMap(c, frame: snapshot) }
            else {
                player.art.draw(c, mode: runtime.mode, frame: snapshot, previous: player.previous ?? snapshot,
                                mix: player.mix, time: player.time)
            }
        }
        if player.phase != .playing {
            let center = player.phase != .ready
            if center {
                c.setFillColor(NSColor.black.withAlphaComponent(0.48).cgColor)
                c.fill(CGRect(x: 0, y: 0, width: 960, height: 540))
            }
            let words = player.overlay
            let region = CGRect(x: 350, y: center ? 230 : 448, width: 260, height: 62)
            let plate = CGPath(roundedRect: region, cornerWidth: 19, cornerHeight: 19, transform: nil)
            c.setFillColor(NSColor(white: 0.065, alpha: 0.93).cgColor)
            c.addPath(plate); c.fillPath()
            c.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor)
            c.addPath(plate); c.strokePath()
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            for (i, line) in [words.0,words.1].enumerated() {
                (line as NSString).draw(in: region.insetBy(dx: 12, dy: 0).offsetBy(dx: 0, dy: i == 0 ? 8 : 34),
                    withAttributes: [.font: NSFont.systemFont(ofSize: i == 0 ? 18 : 13, weight: .medium),
                                     .foregroundColor: i == 0 ? NSColor.white : accent, .paragraphStyle: style])
            }
        }
        c.restoreGState()
    }
}

private final class Player: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let project: URL
    let queue = DispatchQueue(label: "ai.kense.kgame.frames", qos: .userInitiated)
    let token = PlayRuntime.Cancellation()
    let surface = GameSurface()
    let art = Play2D()
    let title = NSTextField(labelWithString: "kgame")
    let metrics = NSTextField(labelWithString: "")
    let hint = NSTextField(labelWithString: "")
    let play = NSButton(), restart = NSButton()
    let root = NSView()
    var window: PlayWindow!
    var scene: SCNView?
    var frontier: PlayFrontier?
    var runtime: PlayRuntime?
    var frame: PlayFrame?, previous: PlayFrame?
    var phase = Phase.loading
    var frameClock: Timer?
    var held = Set<UInt16>()
    var tapped = 0, generation = 0
    var inFlight = false
    var closed = false
    var time = 0.0, mix = 1.0
    var lastTick = 0.0, received = 0.0, nextFrame = 0.0
    var errorText = ""

    init(_ project: URL) { self.project = project }
    var overlay: (String,String) {
        switch phase {
        case .ready: return ("开始游戏", "点击画面或按回车")
        case .paused: return ("暂停中", "按 P 或回车继续")
        case .won: return ("挑战成功", "按 R 或回车再玩一次")
        case .lost: return ("本轮结束", "按 R 或回车重试")
        case .error: return ("无法运行游戏", "按 R 重试")
        default: return ("正在启动 KRun", "载入游戏和场景…")
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1100, height: 800)
        let w = min(1104, screen.width * 0.88, max(560, (screen.height-158)*16/9))
        window = PlayWindow(contentRect: CGRect(x: 0, y: 0, width: w, height: w*9/16+92),
            styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
        window.title = "kgame"
        window.player = self
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentMinSize = NSSize(width: 560, height: 407)
        window.backgroundColor = NSColor(white: 0.075, alpha: 1)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = root
        window.collectionBehavior = [.fullScreenPrimary]
        surface.player = self
        surface.wantsLayer = true
        surface.setAccessibilityLabel("kgame")
        surface.setAccessibilityRole(.group)
        for view in [surface, title, metrics, hint, play, restart] as [NSView] { root.addSubview(view) }
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.lineBreakMode = .byTruncatingTail
        metrics.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        metrics.textColor = accent
        metrics.alignment = .right
        hint.font = .systemFont(ofSize: 13)
        hint.textColor = .secondaryLabelColor
        hint.lineBreakMode = .byTruncatingTail
        for button in [play,restart] {
            button.target = self
            button.isBordered = false
            button.bezelStyle = .regularSquare
            button.contentTintColor = .white
            button.refusesFirstResponder = true
        }
        restart.image = NSImage(systemSymbolName:"arrow.counterclockwise", accessibilityDescription:"重新开始")
        restart.toolTip = "重新开始 (R)"
        restart.action = #selector(startOver)
        play.action = #selector(toggle)
        layout()
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(surface)
        NSApp.activate(ignoringOtherApps: true)
        load()
    }

    func layout() {
        let w = root.bounds.width, h = root.bounds.height
        let size = min(w, (h-92)*16/9)
        let field = CGRect(x:(w-size)/2, y:42+(h-92-size*9/16)/2, width:size, height:size*9/16).integral
        surface.frame = field
        scene?.frame = field
        title.frame = CGRect(x:18,y:h-36,width:w-365,height:22)
        metrics.frame = CGRect(x:w-339,y:h-35,width:235,height:20)
        play.frame = CGRect(x:w-87,y:h-42,width:34,height:34)
        restart.frame = CGRect(x:w-48,y:h-42,width:34,height:34)
        hint.frame = CGRect(x:18,y:10,width:w-36,height:22)
        surface.needsDisplay = true
    }

    func load() {
        phase = .loading
        errorText = ""
        refresh()
        queue.async { [weak self] in
            guard let self else { return }
            let result = Result { try PlayRuntime(project: self.project, cancellation: self.token) }
            DispatchQueue.main.async {
                guard !self.closed else { return }
                switch result {
                case .failure(let error): self.fail(error)
                case .success(let runtime):
                    self.runtime = runtime
                    self.title.stringValue = runtime.title
                    self.window.title = runtime.title + " · kgame"
                    if runtime.mode == "frontier" {
                        let view = SCNView(frame: self.surface.frame, options: nil)
                        self.scene = view
                        self.root.addSubview(view, positioned: .below, relativeTo: self.surface)
                        self.frontier = PlayFrontier(view: view, initial: runtime.initial)
                    }
                    self.reset()
                    self.setPhase(.ready)
                }
            }
        }
    }

    func fail(_ error: Error) {
        errorText = error.localizedDescription
        setPhase(.error)
    }

    func refresh() {
        let before = phase == .playing
        let text = before ? "暂停" : (phase == .paused ? "继续" : "开始")
        play.image = NSImage(systemSymbolName: before ? "pause.fill" : "play.fill", accessibilityDescription: text)
        play.setAccessibilityLabel(text)
        play.toolTip = text + " (P)"
        play.isEnabled = phase != .loading
        restart.isEnabled = phase != .loading
        if phase == .error {
            hint.stringValue = errorText.replacingOccurrences(of:"\n", with:" ")
            hint.toolTip = errorText
        } else {
            let action: String
            switch runtime?.mode {
            case "duel": action = "↑ 跳跃     ↓ 格挡     空格 出拳"
            case "frontier": action = "← → 转向     ↑ ↓ 行走     空格 跳跃"
            case "orbit": action = "空格 制动"
            case "sprout": action = "空格 跳跃"
            default: action = "绕过岛礁和水母"
            }
            hint.stringValue = phase == .ready ? (runtime?.tagline ?? "") :
                (phase == .loading ? "" : "WASD / 方向键     " + action + "       P 暂停     R 重开")
            hint.toolTip = nil
        }
        surface.setAccessibilityValue(phase == .playing ? "进行中" : overlay.0)
        stats()
        surface.needsDisplay = true
    }

    func stats() {
        guard let frame, let runtime else { return }
        let s = frame.state
        let remain = max(0, runtime.seconds-s[0]/20)
        let indicator: String
        if runtime.mode == "frontier" {
            indicator = "\(Int((hypot(Double(frame.goal[0]-s[1]),Double(frame.goal[1]-s[2]))/50).rounded())) m"
        } else if runtime.mode == "duel" {
            indicator = "对手 \(max(0,5-s[5])) / 5"
        } else { indicator = "♥ \(s[6])" }
        let score = runtime.mode == "duel" ? "我方 \(s[6]) / 5" : "◆ \(s[5]) / 5"
        let label = score + "     " + indicator + String(format:"     %02d:%02d",remain/60,remain%60)
        if metrics.stringValue != label { metrics.stringValue = label }
    }

    func reset() {
        generation += 1
        previous = runtime?.initial
        frame = previous
        time = 0
        mix = 1
        held.removeAll()
        tapped = 0
        render()
    }

    @objc func startOver() {
        guard phase != .loading else { return }
        if phase == .error {
            runtime = nil; frame = nil; previous = nil; frontier = nil
            scene?.removeFromSuperview(); scene = nil
            load()
        } else {
            reset()
            setPhase(.playing)
        }
    }

    @objc func toggle() {
        switch phase {
        case .playing: setPhase(.paused)
        case .ready, .paused: setPhase(.playing)
        case .won,.lost,.error: startOver()
        case .loading: break
        }
    }

    func setPhase(_ value: Phase) {
        phase = value
        frameClock?.invalidate()
        frameClock = nil
        if phase == .playing {
            lastTick = CACurrentMediaTime()
            nextFrame = lastTick + 0.05
            let timer = Timer(timeInterval: 1/60, repeats: true) { [weak self] _ in self?.tick() }
            timer.tolerance = 0.002
            RunLoop.main.add(timer, forMode: .common)
            frameClock = timer
        } else {
            generation += 1
            tapped = 0
            held.removeAll()
            mix = 1
            render()
        }
        refresh()
    }

    func render() {
        if let scene, let frame, let frontier {
            frontier.update(frame: frame, previous: previous ?? frame, mix: mix, time: time)
            scene.needsDisplay = true
        }
        surface.needsDisplay = true
    }

    func tick() {
        guard !closed, phase == .playing, let runtime, let start = frame else { return }
        let now = CACurrentMediaTime()
        time += min(0.1, max(0, now - lastTick))
        lastTick = now
        mix = min(1, max(0, (now - received) / 0.05))
        render()
        guard !inFlight, now >= nextFrame else { return }
        // No unbounded queue or burst of stale requests after sleep or a slow frame.
        let steps = 1 + min(3, Int((now-nextFrame)/0.05))
        nextFrame = max(now, nextFrame + 0.05*Double(steps))
        let mask = held.reduce(tapped) { $0 | (keyBits[$1] ?? 0) }
        tapped = 0
        inFlight = true
        let version = generation
        queue.async { [weak self] in
            let result = Result { try runtime.step(frame: start, mask: mask, steps: steps) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.inFlight = false
                guard !self.closed, self.generation == version else { return }
                switch result {
                case .failure(let error): self.fail(error)
                case .success(let snapshot):
                    self.previous = start
                    self.frame = snapshot
                    self.received = CACurrentMediaTime()
                    self.stats()
                    if snapshot.end != 0 { self.setPhase(snapshot.end == 1 ? .won : .lost) }
                }
            }
        }
    }

    func input(_ event: NSEvent) -> Bool {
        let code = event.keyCode
        if let bit = keyBits[code] {
            if event.type == .keyUp { held.remove(code) }
            else if !event.isARepeat {
                if phase == .ready { setPhase(.playing) }
                if phase == .playing { held.insert(code); tapped |= bit }
            }
            return true
        }
        guard event.type == .keyDown else { return false }
        switch code {
        case 36, 76, 35: if !event.isARepeat { toggle() }
        case 15: if !event.isARepeat { startOver() }
        case 53: if phase == .playing { setPhase(.paused) } else { return false }
        default: return false
        }
        return true
    }

    func windowDidResize(_ notification: Notification) { layout() }
    func windowDidResignKey(_ notification: Notification) {
        if phase == .playing { setPhase(.paused) }
    }
    func shutdown() {
        guard !closed else { return }
        closed = true
        frameClock?.invalidate()
        token.cancel()
        scene?.isPlaying = false
    }
    func windowWillClose(_ notification: Notification) { shutdown() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { shutdown() }
}

@main
private enum GameHost {
    static func main() throws {
        let args = CommandLine.arguments
        if args.count == 3 && args[1] == "--check" {
            do {
                let game = try PlayRuntime(project: URL(fileURLWithPath: args[2]))
                defer { game.cancel() }
                let start = game.initial
                let next = try game.step(frame: start, mask: game.mode == "frontier" ? 4 : 2, steps: 4)
                let reset = try game.step(frame: next, mask: 0, steps: 0)
                guard start.state[0] == 0, next.state[0] == 4,
                      next.state[1...2] != start.state[1...2], reset.state == start.state else {
                    fputs("Unexpected game movement or reset\n", stderr)
                    exit(1)
                }
                print("kgame-player: \(game.mode) OK")
            } catch { fputs(error.localizedDescription + "\n", stderr); exit(1) }
            return
        }
        guard args.count == 2 else { fputs("kgame-player [--check] PROJECT\n", stderr); exit(2) }
        let app = NSApplication.shared
        let player = Player(URL(fileURLWithPath: args[1]))
        app.setActivationPolicy(.regular)
        let icon = Bundle.main.executableURL?.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Kgame.icns")
        if let icon, let image = NSImage(contentsOf: icon) { app.applicationIconImage = image }
        let bar = NSMenu()
        let menu = NSMenu(title: "kgame")
        let entry = NSMenuItem(); bar.addItem(entry); entry.submenu = menu
        menu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        menu.addItem(withTitle: "退出 kgame", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        app.mainMenu = bar
        app.delegate = player
        withExtendedLifetime(player) { app.run() }
    }
}
