// Native, standalone window. KRun owns gameplay; only interpolate its snapshots.
import AppKit
import SceneKit

enum Phase { case loading, ready, replaying, playing, paused, won, lost, error }
let keyBits: [UInt16: Int] = [0:1, 123:1, 2:2, 124:2, 13:4, 126:4, 1:8, 125:8, 49:16]
private let accent = NSColor(srgbRed: 0.42, green: 0.94, blue: 0.77, alpha: 1)
private let pointColor = NSColor(srgbRed: 1, green: 0.79, blue: 0.35, alpha: 1)
private let lifeColor = NSColor(srgbRed: 1, green: 0.47, blue: 0.55, alpha: 1)

// Keep AppKit's native tracking, keyboard focus and VoiceOver support.
private final class HistoryCell: NSSliderCell {
    weak var player: Player?

    override func drawBar(inside rect: NSRect, flipped: Bool) {
        super.drawBar(inside: rect, flipped: flipped)
        guard let player, maxValue > minValue else { return }
        let knob = knobRect(flipped: flipped)
        let unit = (trackRect.width - knob.width) / (maxValue - minValue)
        let y = rect.midY
        let second = PlayHistory.ticksPerSecond
        NSColor.black.withAlphaComponent(0.4).setFill()
        for tick in stride(from: (Int(minValue) / second + 1) * second, to: Int(maxValue), by: second) {
            let x = knob.midX + (Double(tick) - doubleValue) * unit
            NSBezierPath(ovalIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2)).fill()
        }
        for sample in player.history.samples where sample.isEvent {
            let x = knob.midX + (Double(sample.tick) - doubleValue) * unit
            if sample.scoreDelta != 0 {
                let diamond = NSBezierPath()
                diamond.move(to: CGPoint(x: x - 6, y: y))
                diamond.line(to: CGPoint(x: x, y: y - 6))
                diamond.line(to: CGPoint(x: x + 6, y: y))
                diamond.line(to: CGPoint(x: x, y: y + 6))
                diamond.close()
                pointColor.setFill()
                diamond.fill()
                NSColor.black.setStroke()
                diamond.stroke()
            }
            if sample.lifeDelta != 0 {
                let dot = NSBezierPath(ovalIn: CGRect(x: x - 4, y: y - 4, width: 8, height: 8))
                lifeColor.setFill()
                dot.fill()
                NSColor.black.setStroke()
                dot.stroke()
            }
        }
        if let change = player.comparison?.firstChange, Double(change) <= maxValue {
            let x = knob.midX + (Double(change) - doubleValue) * unit
            accent.setFill()
            NSBezierPath(roundedRect: CGRect(x: x - 1.5, y: y - 8, width: 3, height: 16), xRadius: 1.5, yRadius: 1.5).fill()
        }
    }
}

final class PlayWindow: NSWindow {
    weak var player: Player?
    override var canBecomeKey: Bool { true }
    override func sendEvent(_ event: NSEvent) {
        if (event.type == .keyDown || event.type == .keyUp) &&
            (event.type == .keyUp || event.modifierFlags.intersection([.command, .control, .option]).isEmpty) &&
            player?.input(event) == true { return }
        super.sendEvent(event)
    }
}

final class GameSurface: NSView {
    weak var player: Player?
    let art = Play2D()
    var world: PlayWorld?
    override func rightMouseDragged(with event: NSEvent) {
        world?.moveCamera(dx: event.deltaX,dy: event.deltaY)
        needsDisplay = true
    }
    override func rightMouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            world?.moveCamera(dx: 0,dy: 0,reset: true)
            needsDisplay = true
        }
    }
    override func scrollWheel(with event: NSEvent) {
        world?.moveCamera(dx: 0,dy: 0,scroll: event.scrollingDeltaY)
        needsDisplay = true
    }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard let player, player.comparison == nil else { return }
        if player.runtime?.genre == 3 && (player.phase == .ready || player.phase == .playing) {
            let hit = convert(event.locationInWindow, from: nil)
            if let world {
                if let slot = world.card(at: hit, in: self) { player.cardInput(slot) }
                return
            }
            let u = hit.x*960/max(1,bounds.width), v = hit.y*540/max(1,bounds.height)
            if abs(u-480)<107 && abs(v-431)<22 {
                player.cardInput(-1)
                return
            }
            for i in 0..<3 {
                let top: Double = player.frame?.state[1] == i ? 140 : 155
                if abs(u-(237+Double(i)*243))<=102 && (top...top+234).contains(v) {
                    player.cardInput(i)
                    return
                }
            }
        }
        if player.phase != .playing { player.toggle() }
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let player, let c = NSGraphicsContext.current?.cgContext, bounds.width > 0 else { return }
        c.saveGState()
        c.scaleBy(x: bounds.width/960, y: bounds.height/540)
        let before = self === player.oldSurface
        if let runtime = player.runtime, let snapshot = before ? player.oldFrame : player.frame {
            if let g = runtime.genre {
                GenreCanvas.render(c, runtime,
                                   g, snapshot.state, ready: player.phase == .ready, world: world)
                if player.phase == .ready { c.restoreGState(); return }
            } else if let island = before ? player.oldFrontier : player.frontier { island.drawMap(c, frame: snapshot) }
            else {
                art.draw(c, mode: runtime.mode, frame: snapshot, previous: before ? snapshot : (player.previous ?? snapshot),
                         mix: player.mix, time: player.time)
            }
        }
        if player.phase != .playing && !player.reviewing {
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

@MainActor
final class Player: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let project: URL
    let queue = DispatchQueue(label: "ai.kense.kgame.frames", qos: .userInitiated)
    lazy var network = PlayNetwork(self)
    var pendingLoad: PlayRuntime.Cancellation?
    var pendingReplay: DispatchWorkItem?
    let feedback = PlayFeedback(path: ProcessInfo.processInfo.environment["KGAME_PLAY_FEEDBACK"])
    var requestClock: Timer?
    let surface = GameSurface()
    var reference: PlayReference?
    var comparison: PlayComparison?
    var oldSurface: GameSurface?
    var oldScene: SCNView?
    var oldFrontier: PlayFrontier?
    var oldFrame: PlayFrame? { comparison?.reference.samples[history.index].frame }
    let oldStats = NSTextField(labelWithString: ""), newStats = NSTextField(labelWithString: "")
    let verdict = NSTextField(labelWithString: "")
    let compare = NSButton(), jumpChange = NSButton()
    let title = NSTextField(labelWithString: "kgame")
    let metrics = NSTextField(labelWithString: "")
    let hint = NSTextField(labelWithString: "")
    let play = NSButton(), restart = NSButton()
    let timeline = NSSlider()
    let priorEvent = NSButton(), nextEvent = NSButton()
    let resume = NSButton(), reloadButton = NSButton(), mark = NSButton()
    let root = NSView()
    var window: PlayWindow!
    var scene: SCNView?
    var frontier: PlayFrontier?
    var runtime: PlayRuntime?
    var history = PlayHistory()
    var frame: PlayFrame? { history.current?.frame }
    var previous: PlayFrame?
    var phase = Phase.loading
    var reviewing: Bool { phase == .paused || phase == .won || phase == .lost }
    var frameClock: Timer?
    var held = Set<UInt16>()
    var tapped = 0, generation = 0
    private var pendingCard: Int?

    func cardInput(_ slot: Int) {
        if phase == .ready { setPhase(.playing) }
        if phase == .playing { pendingCard = slot }
    }
    var inFlight = false
    var closed = false
    var time = 0.0, mix = 1.0
    var lastTick = 0.0, received = 0.0, nextFrame = 0.0
    var errorText = ""

    init(_ project: URL) { self.project = project }
    var overlay: (String,String) {
        if let g = runtime?.genre, let s = frame?.state, let result = PlayNetworkPeer.outcome(g,s,true),
           phase == .won || phase == .lost { return (result, "点击联机再开一局") }
        switch phase {
        case .ready: return ("开始游戏", "点击画面或按回车")
        case .replaying: return ("重放相同输入", "正在对比修改前后 · Esc 取消")
        case .paused: return (history.index + 1 == history.samples.count ? "已暂停" : "回看", "按 P 或回车继续")
        case .won: return ("挑战成功", "按 R 或回车再玩一次")
        case .lost: return ("本轮结束", "按 R 或回车重试")
        case .error: return ("无法运行游戏", "按 ⌘R 重新加载")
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
        for view in [surface, title, metrics, hint, play, restart, priorEvent, timeline, nextEvent,
                     resume, reloadButton, mark, compare, jumpChange, oldStats, newStats, verdict] as [NSView] { root.addSubview(view) }
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.lineBreakMode = .byTruncatingTail
        metrics.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        metrics.textColor = accent
        metrics.alignment = .right
        hint.font = .systemFont(ofSize: 13)
        hint.textColor = .secondaryLabelColor
        hint.lineBreakMode = .byTruncatingTail
        for label in [oldStats, newStats, verdict] {
            label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            label.lineBreakMode = .byTruncatingTail
            label.alignment = label == verdict ? .left : .center
            label.textColor = label == oldStats ? .secondaryLabelColor : accent
            label.isHidden = true
        }
        for button in [play, restart, priorEvent, nextEvent, reloadButton, mark, compare, jumpChange] {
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
        let cell = HistoryCell()
        cell.player = self
        timeline.cell = cell
        timeline.trackFillColor = accent
        timeline.isContinuous = true
        timeline.target = self
        timeline.action = #selector(scrub)
        timeline.setAccessibilityLabel("回看试玩记录")
        timeline.toolTip = "拖动回看最近 15 秒。← → 逐帧查看，⇧← ⇧→ 跳转事件"
        for button in [priorEvent, nextEvent] {
            let forward = button == nextEvent
            let label = forward ? "下一事件" : "上一事件"
            button.image = NSImage(systemSymbolName: forward ? "forward.end.fill" : "backward.end.fill",
                                   accessibilityDescription: label)
            button.setAccessibilityLabel(label)
            button.toolTip = label + (forward ? " (⇧→)" : " (⇧←)")
            button.action = #selector(jumpEvent(_:))
        }
        resume.target = self
        resume.action = #selector(toggle)
        resume.bezelStyle = .rounded
        resume.bezelColor = accent
        resume.refusesFirstResponder = true
        reloadButton.title = "重新加载  ⌘R"
        reloadButton.toolTip = "从磁盘重新加载游戏并开始新一轮 (⌘R)"
        reloadButton.action = #selector(load)
        mark.image = NSImage(systemSymbolName: "flag", accessibilityDescription: nil)
        mark.imagePosition = .imageLeading
        mark.action = #selector(markIssue)
        compare.contentTintColor = accent
        compare.action = #selector(compareRun)
        jumpChange.title = "定位首次差异"
        jumpChange.action = #selector(seekChange)
        if feedback != nil {
            requestClock = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkReload() }
            }
            requestClock?.tolerance = 0.06
        }
        load()
        network.install()
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(surface)
        NSApp.activate(ignoringOtherApps: true)
    }

    func layout() {
        let w = root.bounds.width, h = root.bounds.height
        let footer: CGFloat = comparison != nil ? 114 : reviewing ? 82 : 42
        let space = h - footer - 50
        let split = comparison != nil
        let size = split ? min((w-28)/2, (space-36)*16/9) : min(w, space*16/9)
        let y = footer + (space - size*9/16 - (split ? 30 : 0))/2
        let field = CGRect(x: split ? w/2+6 : (w-size)/2, y:y, width:size, height:size*9/16).integral
        surface.frame = field
        scene?.frame = field
        if split {
            let left = field.offsetBy(dx: -field.width - 12, dy: 0)
            oldSurface?.frame = left
            oldScene?.frame = left
            oldStats.frame = CGRect(x: left.minX, y: left.maxY+8, width: left.width, height: 22)
            newStats.frame = oldStats.frame.offsetBy(dx: field.minX-left.minX, dy: 0)
            verdict.frame = CGRect(x: 18, y: 48, width: w - (jumpChange.isHidden ? 36 : 160), height: 22)
            jumpChange.frame = CGRect(x: w-132, y: 46, width: 120, height: 28)
        }
        title.frame = CGRect(x:18,y:h-36,width:w-365,height:22)
        metrics.frame = CGRect(x:w-339,y:h-35,width:235,height:20)
        play.frame = CGRect(x:w-87,y:h-42,width:34,height:34)
        restart.frame = CGRect(x:w-48,y:h-42,width:34,height:34)
        let row = footer - 32
        var right = w - 12
        for button in [mark, reloadButton, compare] where !button.isHidden {
            right -= 110
            button.frame = CGRect(x: right, y: row - 4, width: 110, height: 28)
        }
        hint.frame = CGRect(x: 18, y: row - 3, width: right - 26, height: 22)
        priorEvent.frame = CGRect(x: 12, y: 9, width: 32, height: 30)
        timeline.frame = CGRect(x: 48, y: 11, width: w - 232, height: 26)
        nextEvent.frame = CGRect(x: w - 180, y: 9, width: 32, height: 30)
        resume.frame = CGRect(x: w - 142, y: 5, width: 132, height: 36)
        network.layout()
        surface.needsDisplay = true
    }

    func checkReload() {
        if !closed, feedback?.consumeReload() == true { load() }
    }

    @objc func load() {
        network.close()
        guard !closed else { return }
        closeComparison()
        pendingLoad?.cancel()
        let token = PlayRuntime.Cancellation()
        pendingLoad = token
        errorText = ""
        setPhase(.loading)
        queue.async { [weak self, project] in
            let result = Result { try PlayRuntime(project: project, cancellation: token) }
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.closed, self.pendingLoad === token else { return }
                self.pendingLoad = nil
                switch result {
                case .failure(let error): self.fail(error)
                case .success(let runtime):
                    // Keep the old guest and history usable until the new guest is validated.
                    if let old = self.runtime, old.mode == runtime.mode {
                        if self.history.index > 0 {
                            self.reference = PlayReference(history: self.history, initial: old.initial, seconds: old.seconds)
                        }
                    } else { self.reference = nil }
                    self.runtime?.cancel()
                    self.clearScene()
                    self.runtime = runtime
                    self.title.stringValue = runtime.title
                    self.window.title = runtime.title + " · kgame"
                    self.attachScene(runtime, initial: runtime.initial, to: self.surface)
                    self.reset()
                    if self.reference?.canStart(seconds: runtime.seconds) == false {
                        self.reference = nil
                        self.errorText = "新版时限早于上次回放起点，请重新试玩"
                    }
                    self.setPhase(.ready)
                }
            }
        }
    }

    func fail(_ error: Error) {
        errorText = (runtime != nil && phase == .loading ? "加载失败，已保留进度 · " : "") + error.localizedDescription
        setPhase(runtime == nil ? .error : reviewPhase)
    }

    func attachScene(_ runtime: PlayRuntime, initial: PlayFrame, to layer: GameSurface) {
        guard runtime.mode == "frontier" || runtime.mode.hasPrefix("3d-") else { return }
        let view = SCNView(frame: surface.frame, options: nil)
        root.addSubview(view, positioned: .below, relativeTo: layer)
        let before = layer !== surface
        if before { oldScene = view } else { scene = view }
        if let g = runtime.genre {
            layer.world = PlayWorld(view: view, genre: g, frame: initial)
        } else {
            let map = PlayFrontier(view: view, initial: initial)
            if before { oldFrontier = map } else { frontier = map }
        }
    }

    func clearScene() {
        surface.world = nil
        scene?.isPlaying = false
        scene?.pointOfView = nil
        scene?.scene = nil
        scene?.removeFromSuperview()
        scene = nil
        frontier = nil
    }

    @objc func compareRun() {
        if phase == .replaying {
            setPhase(.ready)
            return
        }
        guard phase == .ready, let reference, let runtime else { return }
        errorText = ""
        setPhase(.replaying)
        replay(PlayComparison(reference: reference, initial: runtime.initial), until: CACurrentMediaTime() + 8)
    }

    // Submit one request at a time. Cancel, restart, reload and close must all
    // take effect between requests without invalidating the newly loaded guest.
    func replay(_ run: PlayComparison, until deadline: Double) {
        guard !closed, phase == .replaying, let runtime else { return }
        guard let input = run.next else {
            showComparison(run)
            return
        }
        guard CACurrentMediaTime() < deadline else {
            errorText = "对比超时，可重试或直接开始试玩"
            setPhase(.ready)
            return
        }
        hint.stringValue = run.reference.origin + "   ·   \(run.after.index) / \(run.reference.samples.count - 1)"
        let version = generation
        let work = DispatchWorkItem { [weak self] in
            let result = Result { try runtime.step(frame: input.frame, mask: input.mask, steps: input.steps) }
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.closed, self.generation == version else { return }
                self.pendingReplay = nil
                switch result {
                case .failure(let error):
                    self.errorText = "对比失败 · " + error.localizedDescription
                    self.setPhase(.ready)
                case .success(let frame):
                    var updated = run
                    updated.accept(frame)
                    self.replay(updated, until: deadline)
                }
            }
        }
        pendingReplay = work
        queue.async(execute: work)
    }

    func showComparison(_ run: PlayComparison) {
        history = run.after
        if let tick = run.firstChange { history.select(history.nearest(to: Double(tick))) }
        comparison = run
        let view = GameSurface()
        oldSurface = view
        view.player = self
        view.wantsLayer = true
        view.setAccessibilityLabel("修改前")
        root.addSubview(view)
        if let runtime { attachScene(runtime, initial: run.reference.initial, to: view) }
        setPhase(reviewPhase)
    }

    func closeComparison() {
        comparison = nil
        oldSurface?.world = nil
        oldScene?.isPlaying = false
        oldScene?.pointOfView = nil
        oldScene?.scene = nil
        oldScene?.removeFromSuperview()
        oldScene = nil
        oldFrontier = nil
        oldSurface?.removeFromSuperview()
        oldSurface = nil
    }

    @objc func seekChange() {
        if let tick = comparison?.firstChange { seek(history.nearest(to: Double(tick))) }
    }

    func refresh() {
        let before = phase == .playing
        let text = before ? "暂停回看" : (phase == .paused ? "继续" : "开始")
        play.image = NSImage(systemSymbolName: before ? "pause.fill" : "play.fill", accessibilityDescription: text)
        play.setAccessibilityLabel(text)
        play.toolTip = text + " (P)"
        play.isEnabled = phase != .loading && phase != .replaying
        restart.isEnabled = phase != .loading
        compare.isHidden = reference == nil || (phase != .ready && phase != .replaying)
        compare.title = phase == .replaying ? "取消对比  Esc" : "同输入对比  C"
        compare.toolTip = phase == .replaying ? "停止重放" : "用新版重放上次选择位置之前最多 3 秒的相同输入"
        if let tick = comparison?.firstChange, let last = history.samples.last {
            jumpChange.isHidden = tick > last.tick
        } else { jumpChange.isHidden = true }
        for label in [verdict, oldStats, newStats] { label.isHidden = comparison == nil }
        mark.isHidden = feedback == nil || phase == .loading || phase == .replaying || runtime == nil
        mark.title = "标记问题  M"
        mark.toolTip = comparison == nil ? "暂停并在 kgame 中创建问题草稿 (M)" : "标记新版当前画面 (M)"
        reloadButton.isHidden = !reviewing && phase != .error
        for control in [timeline, priorEvent, nextEvent, resume] as [NSControl] { control.isHidden = !reviewing }
        if reviewing { refreshReview() }
        if !errorText.isEmpty {
            hint.stringValue = errorText.replacingOccurrences(of:"\n", with:" ")
            hint.toolTip = errorText
        } else if !reviewing {
            let action: String
            switch runtime?.mode {
            case "duel": action = "↑ 跳跃     ↓ 格挡     空格 出拳"
            case "frontier": action = "← → 转向     ↑ ↓ 行走     空格 跳跃"
            case "orbit": action = "空格 制动"
            case "sprout": action = "空格 跳跃"
            default: action = runtime?.genre == nil ? "绕过岛礁和水母" : "空格 操作"
            }
            hint.stringValue = phase == .ready ? (runtime?.tagline ?? "") :
                (phase == .loading ? "" : "WASD / 方向键     " + action + "       P 暂停回看     R 重开")
            if let runtime, runtime.genre != nil {
                let zh = runtime.tagline.unicodeScalars.contains { (0x4e00...0x9fff).contains($0.value) }
                let mouse = runtime.genre == 3 ? (zh ? "点击卡牌出牌    " : "Click to play a card    ") : ""
                let orbit = surface.world == nil ? "" : (zh ? "右拖旋转    滚轮缩放    右键双击复位    " : "Right drag to orbit    Scroll to zoom    Double right-click to reset    ")
                hint.stringValue = mouse + orbit + (zh ? "P 暂停回看    R 重开" : "P Pause and review    R Restart")
            }
            hint.toolTip = nil
        }
        surface.setAccessibilityValue(phase == .playing ? "进行中" : overlay.0)
        network.refresh()
        stats()
        layout()
    }

    var reviewPhase: Phase {
        switch frame?.end {
        case 1: return .won
        case 2: return .lost
        default: return .paused
        }
    }

    func refreshReview() {
        guard let first = history.samples.first, let current = history.current, let last = history.samples.last else { return }
        let end = Double(max(first.tick + 1, last.tick))
        if timeline.maxValue != end { timeline.maxValue = end }
        if timeline.minValue != Double(first.tick) { timeline.minValue = Double(first.tick) }
        timeline.doubleValue = Double(current.tick)
        timeline.isEnabled = last.tick != first.tick
        priorEvent.isEnabled = history.eventIndex(forward: false) != nil
        nextEvent.isEnabled = history.eventIndex(forward: true) != nil
        resume.title = current.frame.end != 0 ? "再玩一次  ↩" : current.tick == last.tick ? "继续试玩  ↩" : "从此处继续  ↩"
        resume.toolTip = current.frame.end != 0 ? "重新开始" : "从选中的画面继续，舍弃之后的记录"
        if last.mask & 1024 != 0 {
            resume.title = "单机重开  ↩"
            resume.toolTip = "重开单机，或点击联机再开一局"
        }
        if let comparison, let old = oldFrame, let runtime {
            func stats(_ name: String, _ frame: PlayFrame, _ limit: Int) -> String {
                let s = frame.state
                let duration = comparison.reference.seconds == runtime.seconds ? "" : " \(limit)s"
                if runtime.genre != nil { return "\(name)\(duration)    ◆ \(s[5])" }
                return "\(name)\(duration)   (\(s[1]), \(s[2]))   ◆ \(s[5])   ♥ \(s[6])"
            }
            oldStats.stringValue = stats("修改前", old, comparison.reference.seconds)
            newStats.stringValue = stats("修改后", current.frame, runtime.seconds)
            let change = PlayComparison.change(old, current.frame)
            verdict.stringValue = comparison.summary
            if comparison.firstChange != nil {
                let status = change.map { "\($0)不同" } ?? "一致"
                verdict.stringValue += "   ·   #\(current.tick) " + status
            }
            verdict.toolTip = verdict.stringValue
            if current.frame.end == 0 { resume.title = "继续新版  ↩" }
        }

        func stamp(_ tick: Int) -> String {
            let scale = PlayHistory.ticksPerSecond
            return String(format: "%02d:%02d.%02d", tick / scale / 60, tick / scale % 60, tick % scale * 100 / scale)
        }
        let label = NSMutableAttributedString()
        func part(_ text: String, _ color: NSColor, delta: Int = 0) {
            let change = delta == 0 ? "" : String(format: " %+d", delta)
            label.append(NSAttributedString(string: text + change,
                attributes: [.foregroundColor: color, .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)]))
        }
        part(overlay.0 + "    " + stamp(current.tick), accent)
        if root.bounds.width >= 670 { part(" / " + stamp(last.tick), .secondaryLabelColor) }
        part("     ◆ 得分", pointColor, delta: current.scoreDelta)
        if runtime?.genre == nil { part("    ● 生命", lifeColor, delta: current.lifeDelta) }
        if root.bounds.width >= 780 { part("     " + current.keys, .secondaryLabelColor) }
        hint.attributedStringValue = label
        hint.toolTip = timeline.toolTip
        timeline.setAccessibilityValueDescription(label.string)
    }

    func seek(_ index: Int) {
        guard reviewing else { return }
        history.select(index)
        errorText = ""
        if phase != reviewPhase {
            setPhase(reviewPhase)
        } else {
            freezeFrame()
            refreshReview()
            stats()
        }
    }

    @objc func scrub() {
        seek(history.nearest(to: timeline.doubleValue))
    }

    @objc func jumpEvent(_ sender: NSButton) {
        if let index = history.eventIndex(forward: sender == nextEvent) { seek(index) }
    }

    @objc func markIssue() {
        guard !network.active else { return }
        guard !closed, phase != .loading, phase != .replaying, let feedback, let runtime else { return }
        if !reviewing { setPhase(reviewPhase) }
        do {
            let published = try feedback.publish(history, mode: runtime.mode, seconds: runtime.seconds)
            mark.title = published ? "已标记" : "上条待处理"
            if let parent = NSRunningApplication(processIdentifier: getppid()),
               parent.bundleIdentifier == "ai.kense.kgame" || parent.bundleIdentifier == "ai.kense.kgame.review" ||
               parent.executableURL?.lastPathComponent.lowercased() == "kgame" {
                if #available(macOS 14, *) { NSApp.yieldActivation(to: parent); parent.activate(options: []) }
                else { parent.activate(options: [.activateIgnoringOtherApps]) }
            }
        } catch {
            mark.title = "标记失败"
            mark.toolTip = error.localizedDescription
        }
    }

    func stats() {
        guard let frame, let runtime else { return }
        let s = frame.state
        let remain = max(0, runtime.seconds-s[0]/20)
        let indicator: String
        if runtime.genre != nil {
            indicator = runtime.mode.hasPrefix("3d-") ? "3D" : "2D"
        } else if runtime.mode == "frontier" {
            indicator = "\(Int((hypot(Double(frame.goal[0]-s[1]),Double(frame.goal[1]-s[2]))/50).rounded())) m"
        } else if runtime.mode == "duel" {
            indicator = "对手 \(max(0,5-s[5])) / 5"
        } else { indicator = "♥ \(s[6])" }
        let score = runtime.mode == "duel" ? "我方 \(s[6]) / 5" : "◆ \(s[5]) / \(runtime.target)"
        let label = score + "     " + indicator + String(format:"     %02d:%02d",remain/60,remain%60)
        if metrics.stringValue != label { metrics.stringValue = label }
    }

    func reset() {
        guard let runtime else { return }
        generation += 1
        errorText = ""
        history.reset(runtime.initial)
        previous = runtime.initial
        time = 0
        mix = 1
        held.removeAll()
        tapped = 0
        pendingCard = nil
        render()
    }

    @objc func startOver() {
        guard !network.active else { return }
        guard phase != .loading else { return }
        if phase == .error {
            load()
        } else {
            closeComparison()
            reset()
            setPhase(.playing)
        }
    }

    @objc func toggle() {
        guard !network.active else { return }
        if phase == .paused, (history.samples.last?.mask ?? 0) & 1024 != 0 { startOver(); return }
        switch phase {
        case .playing: setPhase(.paused)
        case .ready, .paused: setPhase(.playing)
        case .won,.lost,.error: startOver()
        case .loading, .replaying: break
        }
    }

    func setPhase(_ value: Phase) {
        pendingReplay?.cancel()
        pendingReplay = nil
        phase = value
        frameClock?.invalidate()
        frameClock = nil
        if phase == .playing {
            closeComparison()
            reference = nil
            history.trimFuture()
            errorText = ""
            lastTick = CACurrentMediaTime()
            nextFrame = lastTick + 0.05
            let timer = Timer(timeInterval: 1/60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            timer.tolerance = 0.002
            RunLoop.main.add(timer, forMode: .common)
            frameClock = timer
        } else {
            generation += 1
            tapped = 0
            pendingCard = nil
            held.removeAll()
            freezeFrame()
        }
        refresh()
    }

    func freezeFrame() {
        previous = frame
        time = Double(history.current?.tick ?? 0) / Double(PlayHistory.ticksPerSecond)
        mix = 1
        render()
    }

    func render() {
        if let oldFrame {
            oldSurface?.world?.update(oldFrame, previous: oldFrame, mix: 1)
            oldFrontier?.update(frame: oldFrame, previous: oldFrame, mix: 1, time: time)
            oldScene?.needsDisplay = true
            oldSurface?.needsDisplay = true
        }
        if let frame { surface.world?.update(frame, previous: previous ?? frame, mix: mix) }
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
        if network.active { network.drive(now); return }
        guard !inFlight, now >= nextFrame else { return }
        // No unbounded queue or burst of stale requests after sleep or a slow frame.
        let steps = 1 + min(3, Int((now-nextFrame)/0.05))
        nextFrame = max(now, nextFrame + 0.05*Double(steps))
        var mask = held.reduce(tapped) { $0 | (keyBits[$1] ?? 0) }
        if let slot = pendingCard, runtime.genre == 3 {
            let s = start.state
            let canPlay = (0..<3).contains { (s[3] & (1 << $0)) == 0 && s[13+$0] <= s[6] }
            let chosen = slot < 0 ? s[1] : slot
            let move = [0,2,1][(chosen-s[1]+3)%3]
            mask = slot < 0 && !canPlay ? 8 : move | 16
            if mask & s[19] != 0 { mask = 0 } else { pendingCard = nil }
            tapped = 0
        } else if runtime.genre != nil && tapped & start.state[19] != 0 {
            // A quick release and second tap can both arrive between guest frames.
            // Persist the edge until a release tick has been recorded for replay.
            mask &= ~tapped
        } else { tapped = 0 }
        let inputMask = mask
        inFlight = true
        let version = generation
        queue.async { [weak self] in
            let result = Result { try runtime.step(frame: start, mask: inputMask, steps: steps) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.inFlight = false
                guard !self.closed, self.generation == version else { return }
                switch result {
                case .failure(let error): self.fail(error)
                case .success(let snapshot):
                    self.previous = start
                    self.history.append(snapshot, mask: inputMask)
                    let s = snapshot.state
                    if runtime.genre == 32 && s[4] == 0 && s[0] <= 387 && s[0]/12 > start.state[0]/12 {
                        NSSound(named: "Tink")?.play()
                    } else if runtime.genre == 46 && s[17] == 1 {
                        NSSound(named: "Pop")?.play()
                    }
                    self.received = CACurrentMediaTime()
                    self.stats()
                    if snapshot.end != 0 { self.setPhase(snapshot.end == 1 ? .won : .lost) }
                }
            }
        }
    }

    func input(_ event: NSEvent) -> Bool {
        if network.active && phase != .playing {
            if event.type == .keyDown && event.keyCode == 53 { network.leave() }
            return true
        }
        let code = event.keyCode
        if reviewing, event.type == .keyDown, code == 123 || code == 124 {
            if event.modifierFlags.contains(.shift) {
                jumpEvent(code == 124 ? nextEvent : priorEvent)
            } else {
                seek(history.index + (code == 124 ? 1 : -1))
            }
            return true
        }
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
        case 46: if !event.isARepeat { markIssue() }
        case 8: if !event.isARepeat && phase == .ready { compareRun() }
        case 53:
            if network.active { network.leave(); return true }
            if phase == .playing { setPhase(.paused) }
            else if phase == .replaying { compareRun() }
            else { return false }
        default: return false
        }
        return true
    }

    func windowDidResize(_ notification: Notification) {
        if reviewing && errorText.isEmpty { refreshReview() }
        layout()
    }
    func windowDidBecomeKey(_ notification: Notification) {
        checkReload()
        mark.title = "标记问题  M"
    }
    func windowDidResignKey(_ notification: Notification) {
        if network.active { held.removeAll(); tapped = 0; return }
        if !closed && phase == .playing { setPhase(.paused) }
    }
    func shutdown() {
        network.close()
        guard !closed else { return }
        closed = true
        frameClock?.invalidate()
        requestClock?.invalidate()
        pendingReplay?.cancel()
        pendingLoad?.cancel()
        runtime?.cancel()
        runtime = nil
        closeComparison()
        clearScene()
    }
    func windowWillClose(_ notification: Notification) { shutdown() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { shutdown() }
}

@main
private enum GameHost {
    static func main() throws {
        let args = CommandLine.arguments
        if args.count == 4 && args[1] == "--replay" {
            exit(PlayAudit.run(mark: URL(fileURLWithPath: args[2]), project: URL(fileURLWithPath: args[3])))
        }
        if args.count == 3 && args[1] == "--audit" {
            exit(PlayAudit.run(mark: nil, project: URL(fileURLWithPath: args[2])))
        }
        if args.count == 3 && args[1] == "--mcp" && args[2].hasPrefix("/") {
            exit(PlayMCP.run(project: URL(fileURLWithPath: args[2])))
        }
        if args.count == 3 && args[1] == "--check" {
            do {
                let game = try PlayRuntime(project: URL(fileURLWithPath: args[2]))
                defer { game.cancel() }
                let start = game.initial
                let next = try game.step(frame: start, mask: game.firstInput, steps: 4)
                let reset = try game.step(frame: next, mask: 0, steps: 0)
                let idle = try game.step(frame: start, mask: 0, steps: 4)
                let changed = game.genre == nil ? next.state[1...2] != start.state[1...2] :
                    next.state[1...18] != idle.state[1...18]
                guard start.state[0] == 0, next.state[0] == 4,
                      changed, reset.state == start.state else {
                    fputs("Unexpected game movement or reset\n", stderr)
                    exit(1)
                }
                print("kgame-player: \(game.mode) OK")
            } catch { fputs(error.localizedDescription + "\n", stderr); exit(1) }
            return
        }
        guard args.count == 2, !args[1].hasPrefix("--") else {
            fputs("kgame-player [--check|--audit|--mcp|--replay MARK] PROJECT\n", stderr)
            exit(2)
        }
        let app = NSApplication.shared
        let player = Player(URL(fileURLWithPath: args[1]))
        app.setActivationPolicy(.regular)
        let icon = Bundle.main.executableURL?.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Kgame.icns")
        if let icon, let image = NSImage(contentsOf: icon) { app.applicationIconImage = image }
        let bar = NSMenu()
        let menu = NSMenu(title: "kgame")
        let entry = NSMenuItem(); bar.addItem(entry); entry.submenu = menu
        menu.addItem(withTitle: "重新加载游戏", action: #selector(Player.load), keyEquivalent: "r").target = player
        menu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        menu.addItem(withTitle: "退出 kgame", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        app.mainMenu = bar
        app.delegate = player
        withExtendedLifetime(player) { app.run() }
    }
}
