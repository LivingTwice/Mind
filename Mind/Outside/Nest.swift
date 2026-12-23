import SwiftUI

/// Le nid : dès que l'on fait glisser quelque chose, n'importe où, une petite place s'ouvre en haut de l'écran. On y lâche, c'est retenu.
@MainActor final class Nest {
    @Observable final class Mood { enum Stage { case far, near, over, kept }; var stage = Stage.far }
    private(set) var pane: Pane?
    let mood = Mood()
    private let take: (NSPasteboard) -> Bool
    private var watch: Any?, seen = 0, wait: Task<Void, Never>?, guardian: Timer?
    private static var board: NSPasteboard { NSPasteboard(name: .drag) }
    init(_ take: @escaping (NSPasteboard) -> Bool) { self.take = take }

    /// Suit la souris des autres apps. macOS ne demande aucune autorisation pour elle, et rien n'est lu avant le dépôt.
    var on = false { didSet {
        guard on != oldValue else { return }
        if on {
            seen = Self.board.changeCount
            watch = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] e in let t = e.type; MainActor.assumeIsolated { self?.feel(t) } }
        } else { watch.map(NSEvent.removeMonitor); watch = nil; close() }
    } }
    private func feel(_ t: NSEvent.EventType) {
        switch t {
        case .leftMouseDown: seen = Self.board.changeCount
        case .leftMouseDragged:
            if pane != nil { approach(); return }
            // Le contenu du glisser vient de changer : ce n'est ni une fenêtre que l'on déplace, ni du texte que l'on choisit.
            guard wait == nil, Self.board.changeCount != seen, Pouch.welcomes(Self.board) else { return }
            wait = Task { [weak self] in try? await Task.sleep(for: .milliseconds(260)); guard let self, !Task.isCancelled else { return }; if NSEvent.pressedMouseButtons & 1 == 1 { open() } else { wait = nil } }
        default: seen = Self.board.changeCount; part()
        }
    }
    /// `held` : quelqu'un tient vraiment quelque chose. Une répétition, elle, n'a pas de souris.
    func open(held: Bool = true) {
        guard pane == nil else { return }
        mood.stage = .far
        let size = NSSize(width: 420, height: 170), p = Pane(size, level: .statusBar)
        let pad = DropPad(NSHostingView(rootView: NestView(mood: mood)), frame: NSRect(origin: .zero, size: size))
        pad.over = { [weak self] on in guard let m = self?.mood, m.stage != .kept else { return }; withAnimation(.settle) { m.stage = on ? .over : .near } }
        pad.take = { [weak self] b in
            guard let self, take(b) else { return false }
            withAnimation(.settle) { self.mood.stage = .kept }; return true
        }
        p.contentView = pad; p.hang(0); p.orderFrontRegardless(); pane = p
        // Un geste annulé par Échap ne prévient personne : quand le bouton est relâché, le nid s'en va.
        guard held else { return }
        let t = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in MainActor.assumeIsolated { if NSEvent.pressedMouseButtons & 1 == 0 { self?.part() } } }
        RunLoop.main.add(t, forMode: .common); guardian = t
    }
    private func approach() {
        guard let p = pane, mood.stage == .far || mood.stage == .near else { return }
        let m = NSEvent.mouseLocation, near = abs(m.x - p.frame.midX) < 330 && m.y > p.frame.minY - 150
        if near != (mood.stage == .near) { withAnimation(.settle) { mood.stage = near ? .near : .far } }
    }
    /// Le dépôt arrive juste après le bouton relâché : on lui laisse le temps, puis celui de dire que c'est fait.
    private func part() {
        wait?.cancel(); wait = nil; guardian?.invalidate(); guardian = nil
        guard pane != nil else { return }
        Task { [weak self] in try? await Task.sleep(for: .milliseconds(320)); if self?.mood.stage == .kept { try? await Task.sleep(for: .milliseconds(420)) }; self?.close() }
    }
    func close() {
        wait?.cancel(); wait = nil; guardian?.invalidate(); guardian = nil
        guard let p = pane else { return }; pane = nil
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; p.animator().alphaValue = 0 } completionHandler: { MainActor.assumeIsolated { p.orderOut(nil) } }
    }
}

private struct NestView: View {
    let mood: Nest.Mood
    @State private var shown = false
    var body: some View {
        let s = mood.stage, wide = s != .far
        HStack(spacing: 12) {
            Mark(size: wide ? 26 : 17, spin: s == .kept ? 360 : s == .over ? 90 : 0)
            Text(s == .kept ? "Retenu." : s == .over ? "Lâche, c’est retenu." : wide ? "Pose-le ici" : "Garder").font(.voice(wide ? 20 : 14)).italic().foregroundStyle(wide ? Color.ink : Color.soft).contentTransition(.opacity).fixedSize()
        }
        .frame(width: wide ? 300 : 116, height: wide ? 88 : 36)
        .glassEffect(.regular, in: .rect(cornerRadius: wide ? 28 : 18, style: .continuous))
        .overlay { if s == .over { Halo(shape: RoundedRectangle(cornerRadius: 28, style: .continuous), width: 2.5) } else if s == .near { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Color.flame.opacity(0.55), style: StrokeStyle(lineWidth: 1.6, dash: [6, 5])) } }
        .shadow(color: .black.opacity(wide ? 0.22 : 0.12), radius: wide ? 22 : 9, y: wide ? 10 : 4)
        .scaleEffect(s == .over ? 1.05 : 1).offset(y: shown ? 0 : -50).opacity(shown ? 1 : 0)
        .padding(.top, 10).frame(width: 420, height: 170, alignment: .top)
        .onAppear { withAnimation(.settle) { shown = true } }
    }
}
