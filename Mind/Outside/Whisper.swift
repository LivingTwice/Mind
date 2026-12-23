import SwiftUI

/// Un mot de Mind quand sa fenêtre n'est pas là : ce qui vient d'être gardé, de quoi l'ouvrir ou le reprendre.
@MainActor final class Whisper {
    struct Deed { var name: String, run: () -> Void }
    private(set) var pane: Pane?
    private(set) var said = ""
    private(set) var deeds: [Deed] = []
    private var fade: Task<Void, Never>?
    /// Une répétition ne parle pas par-dessus l'écran de la personne, sauf si c'est ce qu'elle essaie.
    var mute = false

    func say(_ text: String, _ list: [Deed] = [], for time: Double? = nil) {
        guard !mute else { return }
        fade?.cancel(); pane?.orderOut(nil); said = text
        deeds = list.map { d in Deed(name: d.name) { [weak self] in self?.hush(); d.run() } }
        let p = Pane(NSSize(width: 620, height: 110), level: .statusBar)
        p.contentView = NSHostingView(rootView: WhisperView(text: text, deeds: deeds) { [weak self] on in if on { self?.fade?.cancel() } else { self?.leave(after: 1.6) } })
        p.hang(0); p.orderFrontRegardless(); pane = p
        leave(after: time ?? (list.isEmpty ? 2.6 : 5))
    }
    func hush() { fade?.cancel(); pane?.orderOut(nil); pane = nil }
    private func leave(after s: Double) { fade?.cancel(); fade = Task { [weak self] in try? await Task.sleep(for: .seconds(s)); if !Task.isCancelled { self?.dim() } } }
    private func dim() {
        guard let p = pane else { return }
        NSAnimationContext.runAnimationGroup { $0.duration = 0.25; p.animator().alphaValue = 0 } completionHandler: { [weak self] in MainActor.assumeIsolated { p.orderOut(nil); if self?.pane === p { self?.pane = nil } } }
    }
}

private struct WhisperView: View {
    let text: String, deeds: [Whisper.Deed], hold: (Bool) -> Void
    @State private var shown = false
    var body: some View {
        HStack(spacing: 13) {
            Mark(size: 18, spin: shown ? 180 : 0)
            Text(text).font(.voice(15.5)).italic().foregroundStyle(Color.ink).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            ForEach(Array(deeds.enumerated()), id: \.offset) { i, d in Button(d.name, action: d.run).buttonStyle(.word).font(.label(13, .semibold)).foregroundStyle(i == 0 ? Color.flame : Color.soft).fixedSize() }
        }
        .padding(.horizontal, 20).padding(.vertical, 12).glassEffect(.regular, in: .capsule).shadow(color: .black.opacity(0.18), radius: 18, y: 8)
        .onHover(perform: hold)
        .scaleEffect(shown ? 1 : 0.86, anchor: .top).opacity(shown ? 1 : 0).offset(y: shown ? 0 : -22)
        .padding(.top, 12).frame(width: 620, height: 110, alignment: .top)
        .onAppear { withAnimation(.settle) { shown = true } }
    }
}
