import AppKit
import QuartzCore

/// A room is created only after an explicit user action. No discovery, server,
/// clipboard reads or file transfer. The host shares just the one-use invitation.
@MainActor final class PlayNetwork: NSObject {
    private weak var player: Player?
    private let button = NSButton()
    private var peer: PlayNetworkPeer?
    private var invite: String?
    private var sheet: NSAlert?

    init(_ player: Player) { self.player = player }

    var active: Bool { peer != nil }

    func install() {
        guard let player else { return }
        button.target = self
        button.action = #selector(open)
        button.refusesFirstResponder = true
        button.bezelStyle = .rounded
        button.image = NSImage(systemSymbolName: "person.2", accessibilityDescription: nil)
        button.imagePosition = .imageLeading
        player.root.addSubview(button)
        refresh()
        layout()
    }

    func layout() {
        guard let player, !button.isHidden else { return }
        let end = player.metrics.frame.minX-8
        let width: CGFloat = active ? 106 : 87
        button.frame = CGRect(x: end-width,y: player.root.bounds.height-40,width: width,height: 30)
        player.title.frame.size.width = max(0, end-width-player.title.frame.minX-8)
    }

    func refresh() {
        guard let player else { return }
        button.isHidden = !PlayNetworkPeer.supports(player.runtime?.genre)
        button.isEnabled = player.phase != .loading && player.phase != .replaying && player.comparison == nil
        guard let peer else {
            button.title = "联机"
            button.toolTip = "局域网双人联机"
            return
        }
        player.play.isEnabled = false
        player.restart.isEnabled = false
        player.mark.isHidden = true
        player.compare.isHidden = true
        player.reloadButton.isHidden = true
        for control in [player.timeline, player.priorEvent, player.nextEvent, player.resume] as [NSControl] {
            control.isEnabled = false
        }
        let name = peer.role == .host ? "P1 · 房主" : "P2 · 访客"
        button.title = peer.ready ? "离开联机" : invite != nil ? "查看邀请" : "取消连接"
        button.toolTip = peer.ready ? "结束本次联机 (Esc)" : nil
        player.hint.stringValue = name + (peer.ready ? "     双人联机     Esc 离开" : invite != nil ? "     等待另一位玩家加入…" : "     正在连接…")
        player.hint.toolTip = nil
    }

    @objc private func open() {
        guard let player, sheet == nil else { return }
        if let peer {
            if !peer.ready, let invite { showInvitation(invite) } else { leave() }
            return
        }
        if player.phase == .playing { player.setPhase(.paused) }
        let menu = NSMenu()
        for (title, action) in [("创建局域网房间",#selector(create)),("加入房间…",#selector(join))] {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0,y: -4), in: button)
    }

    @objc private func create() {
        guard let ip = PlayNetworkPeer.localAddress() else { failure("请先连接 Wi-Fi 或有线局域网"); return }
        connect(.host, ip)
    }

    @objc private func join() {
        guard let player else { return }
        let alert = NSAlert()
        alert.messageText = "加入双人房间"
        alert.informativeText = "与房主连接同一局域网，打开相同的游戏。加入后从头开始。"
        let address = NSTextField(frame: CGRect(x: 0,y: 0,width: 365,height: 26))
        address.placeholderString = "粘贴房主分享的完整邀请"
        address.lineBreakMode = .byClipping
        alert.accessoryView = address
        alert.addButton(withTitle: "加入")
        alert.addButton(withTitle: "取消")
        alert.window.initialFirstResponder = address
        sheet = alert
        alert.beginSheetModal(for: player.window) { [weak self, weak alert] response in
            guard let self, self.sheet === alert else { return }
            self.sheet = nil
            if response == .alertFirstButtonReturn {
                self.connect(.guest, address.stringValue.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
    }

    private func showInvitation(_ code: String) {
        guard let player, sheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = "房间已创建"
        alert.informativeText = "邀请一名局域网内的好友打开相同游戏，点击「联机 → 加入房间」。邀请五分钟内有效，加入后自动开局。"
        let field = NSTextField(wrappingLabelWithString: code)
        field.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        field.isSelectable = true
        field.frame = CGRect(x: 0,y: 0,width: 364,height: 45)
        alert.accessoryView = field
        alert.addButton(withTitle: "复制邀请")
        alert.addButton(withTitle: "关闭房间")
        sheet = alert
        alert.beginSheetModal(for: player.window) { [weak self, weak alert] response in
            guard let self, self.sheet === alert else { return }
            self.sheet = nil
            if response == .alertFirstButtonReturn {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(code, forType: .string)
            } else { self.leave() }
        }
    }

    private func dismiss() {
        guard let panel = sheet?.window else { return }
        sheet = nil
        panel.sheetParent?.endSheet(panel)
    }

    private func failure(_ message: String) {
        guard let player else { return }
        player.errorText = message
        player.refresh()
    }

    private func connect(_ role: PlayNetworkPeer.Role, _ code: String) {
        guard let player, let runtime = player.runtime, !active else { return }
        do {
            let link = try PlayNetworkPeer(runtime, role, queue: player.queue)
            peer = link
            link.onInvite = { [weak self] code in
                self?.invite = code
                self?.refresh()
                self?.showInvitation(code)
            }
            link.onStart = { [weak self, weak player] in
                guard let self, let player else { return }
                self.dismiss()
                self.invite = nil
                player.reset()
                player.setPhase(.playing)
            }
            link.input = { [weak player] last in
                guard let player else { return 0 }
                let mask = player.held.reduce(player.tapped) { $0 | (keyBits[$1] ?? 0) }
                if last & player.tapped != 0 { return mask & ~player.tapped }
                player.tapped = 0
                return mask
            }
            link.onFrame = { [weak player] frame, mask in
                guard let player else { return }
                player.previous = player.frame
                player.history.append(frame, mask: mask)
                player.received = CACurrentMediaTime()
                player.stats()
                player.render()
            }
            link.onStop = { [weak self, weak player] reason in
                guard let self, let player else { return }
                let started = self.peer?.ready == true
                self.close()
                player.errorText = reason ?? ""
                if started { player.setPhase(player.reviewPhase) }
                else { player.refresh() }
            }
            player.errorText = ""
            player.refresh()
            if role == .host { try link.host(on: code) } else { try link.join(code) }
        } catch {
            close()
            failure(error.localizedDescription)
        }
    }

    func drive(_ now: Double) { peer?.drive(now) }
    func leave() { peer?.stop() }

    func close() {
        dismiss()
        invite = nil
        peer?.onStop = { _ in }
        peer?.stop()
        peer = nil
        guard let player else { return }
        for control in [player.timeline, player.priorEvent, player.nextEvent, player.resume] as [NSControl] {
            control.isEnabled = true
        }
    }
}
