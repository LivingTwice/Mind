import SwiftUI

/// Ce que l'on pense d'une carte : la même feuille vivante que les notes, à côté de l'image, du livre ou du lien. Listes, cases à cocher, « / » et « [[ ».
struct MemoPad: View {
    let card: Card
    @Environment(Model.self) private var model
    @Environment(\.noteFace) private var face
    @State private var writer = Writer()
    @State private var text = ""
    @State private var tall: CGFloat = 24
    @State private var on = false
    @State private var ready = false
    @State private var late: Task<Void, Never>?
    private let mine: String, focused: (Bool) -> Void
    init(card: Card, focused: @escaping (Bool) -> Void) { self.card = card; mine = card.id; self.focused = focused }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                if text.isEmpty { Text(on ? "Écris, ou tape / pour une liste, des tâches…" : "Une pensée, un contexte, une chose à faire…").font(.voice(14.5)).italic().foregroundStyle(Color.faint).padding(.leading, 5).padding(.top, 2).allowsHitTesting(false) }
                if ready { PadView(writer: writer, text: text, code: false, face: face, size: 14.5, column: 9000, top: 2, focus: false, ink: NSColor(Color.ink), margin: 0, cut: .tile, grown: { h in if tall != h { tall = h } }).frame(height: max(24, tall)) }
            }
            if on {
                HStack(spacing: 2) {
                    tool("checklist", "Tâches  ⌘T") { $0.apply(.format(.task)) }; tool("list.bullet", "Liste  ⌘U") { $0.apply(.format(.bullet)) }
                    tool("bold", "Gras  ⌘B") { $0.apply(.wrap("**", "**")) }; tool("highlighter", "Surligner  ⇧⌘H") { $0.apply(.wrap("==", "==")) }
                    Spacer()
                }
                .transition(.opacity)
            }
        }
        .padding(12).background(Color.wash.opacity(0.6), in: .rect(cornerRadius: 14, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.flame.opacity(on ? 0.45 : 0), lineWidth: 1) }
        .overlay(alignment: .topLeading) { if on { PromptMenu(writer: writer).offset(x: 12, y: 12) } }
        .zIndex(on ? 5 : 0).animation(.settle, value: on)
        .onAppear(perform: setUp)
        .onDisappear { late?.cancel(); save() }
        .onReceive(NotificationCenter.default.publisher(for: .parting)) { _ in late?.cancel(); save() }
        .onChange(of: card.memo) { _, m in if !on, m != text { text = m } }
    }
    private func setUp() {
        text = card.memo; writer.connect(model); ready = true
        writer.change = { t in text = t; late?.cancel(); late = Task { try? await Task.sleep(for: .milliseconds(350)); if !Task.isCancelled { save() } } }
        writer.focused = { f in DispatchQueue.main.async { on = f; focused(f); if !f { late?.cancel(); save() } } }
        writer.follow = { to in
            if to.hasPrefix("card:") { let k = String(to.dropFirst(5)); if let c = model.store[k] ?? NoteLinks.find(k, model.store) { model.open(c.id) } } else if let u = URL(string: to) { NSWorkspace.shared.open(u) }
        }
    }
    private func save() { guard ready, let c = model.store[mine], c.memo != text else { return }; model.store.update(mine) { $0.memo = text } }
    private func tool(_ s: String, _ h: String, _ go: @escaping (NotePad) -> Void) -> some View {
        Button { if let p = writer.pad { go(p) } } label: { Image(systemName: s).font(.system(size: 11.5, weight: .medium)).frame(width: 26, height: 24).contentShape(.rect) }.buttonStyle(.pill).foregroundStyle(Color.soft).help(h).accessibilityLabel(h).focusable(false)
    }
}
