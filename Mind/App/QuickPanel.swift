import SwiftUI

/// La barre : elle s'ouvre partout, prend ce qu'on lui donne et disparaît.
@MainActor final class QuickPanel {
    /// Ce qui entoure la barre au moment où elle s'ouvre : l'app de devant, sa page, ce que porte le presse-papiers.
    @Observable final class Around {
        var app: NSRunningApplication?
        var page: Grasp.Page?
        var files = 0
        var board: Pouch.Sort?
        /// Quelque chose passe au-dessus de la barre.
        var over = false
        var id: String { app?.bundleIdentifier ?? "" }
        var name: String { app?.localizedName ?? "" }
    }
    private let model: Model
    private(set) var panel: Pane?
    let around = Around()
    /// Les gestes vers l'app de devant.
    var reach: Reach?
    init(_ m: Model) { model = m }
    func toggle() { panel?.isVisible == true ? hide() : show() }
    func hide() { panel?.orderOut(nil); panel = nil }
    func show(_ text: String = "") {
        hide(); look()
        let size = NSSize(width: 712, height: 560), p = Pane(size, writes: true)
        let view = NSHostingView(rootView: QuickView(text: text, around: around, reach: reach) { [weak self, weak p] in if self?.panel === p { self?.hide() } }.environment(model))
        let pad = DropPad(view, frame: NSRect(origin: .zero, size: size))
        pad.over = { [around] on in withAnimation(.settle) { around.over = on } }
        pad.take = { [weak self] b in guard let self, Pouch.take(b, model.keeper) else { return false }; hide(); return true }
        p.escape = { [weak self] in self?.hide() }
        p.contentView = pad; p.hang(46); p.makeKeyAndOrderFront(nil); panel = p
    }
    /// Regarde autour sans rien lire : le titre de la page et le nombre de fichiers ne viennent que si macOS l'a déjà permis.
    private func look() {
        let a = NSWorkspace.shared.frontmostApplication
        around.app = a?.processIdentifier == getpid() ? nil : a; around.page = nil; around.files = 0; around.over = false; around.board = Pouch.sort(Keeper.board)
        let id = around.id; guard id == Grasp.finder || Grasp.isBrowser(id) else { return }
        Task { [around] in
            guard await Grasp.allowed(id) else { return }
            if id == Grasp.finder { let n = (try? await Grasp.files())?.count ?? 0; if around.id == id { withAnimation(.quick) { around.files = n } } }
            else { let p = try? await Grasp.page(id); if around.id == id { withAnimation(.quick) { around.page = p } } }
        }
    }
}

struct QuickView: View {
    @State var text: String
    let around: QuickPanel.Around
    var reach: Reach?
    let close: () -> Void
    @Environment(Model.self) private var model
    @State private var shown = false
    @State private var sent = false
    @State private var tall = 28.0
    @State private var found: [Card] = []
    @State private var pick = -1
    @State private var space: Space?
    /// Une idée laissée en route attend la prochaine ouverture. Ce qui vient du navigateur n'en est pas une.
    @AppStorage("quickDraft") private var draft = ""
    @State private var given = false

    var body: some View {
        let (words, tags) = Self.part(text), guess = Self.kind(words), blank = text.clean.isEmpty
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                Mark(size: 26, spin: sent ? 360 : 0).padding(.top, 1)
                ZStack(alignment: .topLeading) {
                    if text.isEmpty { Text("Une idée, un lien, un fichier à lâcher ici…").font(.voice(21)).italic().foregroundStyle(Color.faint).lineLimit(1).allowsHitTesting(false) }
                    BarPad(text: $text, tall: $tall, act: act).frame(height: tall)
                }
            }
            if blank { offers.padding(.top, 16).transition(.opacity) }
            else {
                if !found.isEmpty { memory.padding(.top, 14).transition(.opacity) }
                HStack(spacing: 8) {
                    Image(systemName: guess.symbol); Text(guess.label).contentTransition(.opacity)
                    ForEach(tags, id: \.self) { Text("#" + $0).font(.label(12, .semibold)).foregroundStyle(Color.flame).lineLimit(1) }
                    Spacer(minLength: 8)
                    if !model.store.spaces.isEmpty { room }
                    Text("⇧↩ ligne").foregroundStyle(Color.faint)
                    Button(pick < 0 ? "Garder  ↩" : "Garder", action: keep).buttonStyle(FlameButton())
                }
                .font(.label(12.5)).foregroundStyle(Color.soft).padding(.top, 16).animation(.quick, value: guess)
            }
        }
        .padding(22).glassEffect(.regular, in: .rect(cornerRadius: 28, style: .continuous))
        .overlay { if around.over { veil } }
        .shadow(color: .black.opacity(0.24), radius: 32, y: 16)
        .padding(36).frame(width: 712, height: 560, alignment: .top)
        .scaleEffect(sent ? 0.7 : shown ? 1 : 0.94, anchor: .top).opacity(sent || !shown ? 0 : 1).offset(y: sent ? -50 : 0)
        .animation(.quick, value: blank).animation(.quick, value: found.map(\.id))
        .onChange(of: text) { pick = -1; if !given, !sent { draft = text } }
        .task(id: text) { await recall() }
        .onAppear { given = !text.isEmpty; if !given { text = draft }; withAnimation(.settle) { shown = true } }
    }

    // MARK: Ce que la barre propose

    /// Rien n'est encore écrit : ce que l'on a sous les yeux se garde d'un clic.
    private var offers: some View {
        HStack(spacing: 8) {
            if Grasp.isBrowser(around.id) { offer(around.page.map { "« \(($0.title.isEmpty ? $0.url.host() ?? "" : $0.title).clipped(34)) »" } ?? "La page de \(around.name)", "globe") { let id = around.id, n = around.name; Task { await reach?.page(id, n) } } }
            else if around.id == Grasp.finder { offer(around.files > 0 ? "\(around.files) fichier\(around.files > 1 ? "s" : "") du Finder" : "La sélection du Finder", "folder") { Task { await reach?.files() } } }
            else if !around.id.isEmpty { offer("La sélection de \(around.name.clipped(18))", "text.cursor") { let a = around.app; reach?.seize(a) } }
            if let b = around.board { offer("Coller \(b.rawValue)", "doc.on.clipboard") { Pouch.take(Keeper.board, model.keeper) } }
            offer("Un morceau d’écran", "viewfinder") { reach?.snap() }
            Spacer(minLength: 0)
        }
    }
    private func offer(_ name: String, _ symbol: String, _ go: @escaping () -> Void) -> some View { PillButton(name, symbol) { close(); go() } }

    /// Ce que Mind garde déjà et qui répond à ces mots.
    private var memory: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(found.enumerated()), id: \.element.id) { i, c in
                Button { close(); model.reveal(c.id) } label: {
                    HStack(spacing: 12) {
                        Group { if c.picture.isEmpty { Image(systemName: c.kind.symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.soft).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.wash) } else { Picture(file: c.picture, side: 60) } }.frame(width: 32, height: 32).clipShape(.rect(cornerRadius: 7, style: .continuous))
                        Text(c.name).font(.label(13.5, .semibold)).foregroundStyle(Color.ink).lineLimit(1)
                        Text([c.kind.label, c.author].filter { !$0.isEmpty }.joined(separator: " · ")).font(.label(12)).foregroundStyle(Color.soft).lineLimit(1)
                        Spacer(minLength: 0)
                        if i == pick { Text("↩").font(.label(12.5, .semibold)).foregroundStyle(Color.flame) }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5).background(i == pick ? Color.ink.opacity(0.07) : .clear, in: .rect(cornerRadius: 11, style: .continuous)).contentShape(.rect)
                }
                .buttonStyle(.row)
            }
            Button { close(); model.reveal(words: text.clean) } label: { HStack(spacing: 6) { Text("Tout voir dans Mind"); Text("⌘↩").foregroundStyle(Color.faint) }.font(.label(12)).foregroundStyle(Color.soft).padding(.horizontal, 8).padding(.vertical, 6).contentShape(.rect) }.buttonStyle(.word)
        }
        .padding(.leading, 32)
    }
    private var room: some View {
        Menu { if space != nil { Button("Aucun espace") { space = nil } }; ForEach(model.store.spaces) { s in Button(s.name) { space = s } } } label: { HStack(spacing: 5) { Image(systemName: "circle.dashed"); if let space { Text(space.name.clipped(18)) } }.foregroundStyle(space == nil ? Color.soft : Color.flame) }
            .menuStyle(.button).buttonStyle(.icon).menuIndicator(.hidden).fixedSize().help("Ranger dans un espace")
    }
    private var veil: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color.canvas.opacity(0.86))
            Halo(shape: RoundedRectangle(cornerRadius: 28, style: .continuous), width: 2.5)
            Text("Lâche, c’est retenu.").font(.voice(24)).italic().foregroundStyle(Color.ink)
        }
        .transition(.opacity).allowsHitTesting(false)
    }

    // MARK: Ce que l'on tape

    static func kind(_ t: String) -> Kind { t.looseURL.map { Links.guess($0) ?? .site } ?? Keeper.recognise(t).kind }
    /// Les #mots de la fin sont des tags, pas du texte. Une couleur (#FF8800) reste une couleur, et un #mot seul reste ce qu'il est.
    static func part(_ s: String) -> (String, [String]) {
        var rest = s.clean, tags: [String] = []
        while let r = rest.range(of: "\\s#[\\p{L}\\d][\\p{L}\\d_-]*$", options: .regularExpression) {
            let word = String(rest[r]).clean; guard word.hexCodes == nil else { break }
            tags.insert(word.dropFirst().replacingOccurrences(of: "[-_]", with: " ", options: .regularExpression).clean, at: 0); rest = String(rest[..<r.lowerBound]).clean
        }
        return (rest, tags)
    }
    private func act(_ a: BarPad.Act) -> Bool {
        switch a {
        case .close: close()
        case .keep: if found.indices.contains(pick) { let id = found[pick].id; close(); model.reveal(id) } else { keep() }
        case .seek: guard !text.clean.isEmpty else { return false }; close(); model.reveal(words: text.clean)
        case .down: guard pick + 1 < found.count else { return false }; pick += 1
        case .up: guard pick >= 0 else { return false }; pick -= 1
        // Du texte se colle dans la barre ; une image ou des fichiers se gardent aussitôt.
        case .paste: let b = Keeper.board; guard [.files, .image].contains(Pouch.sort(b)), Pouch.take(b, model.keeper, space: space?.id) else { return false }; finish()
        }
        return true
    }
    /// Une bibliothèque verrouillée ne montre rien hors de sa fenêtre.
    private func recall() async {
        let t = text.clean; guard !model.lock, t.count > 1, t.count < 60, !t.contains("\n"), t.looseURL == nil else { if !found.isEmpty { found = [] }; return }
        try? await Task.sleep(for: .milliseconds(110)); guard !Task.isCancelled else { return }
        found = Array(model.store.seek(Query(text: t), typing: true).cards.lazy.filter { !$0.hidden && $0.deleted == nil }.prefix(4))
    }
    private func keep() {
        let (words, tags) = Self.part(text); guard !words.isEmpty else { return }
        // Le texte garde ses lignes et ses retraits : seuls les tags de la fin s'en détachent.
        model.keeper.keep(text: tags.isEmpty ? text : words, space: space?.id, tags: tags); if !given { draft = "" }
        finish()
    }
    private func finish() { withAnimation(.easeIn(duration: 0.24)) { sent = true }; Task { try? await Task.sleep(for: .milliseconds(260)); close() } }
}

/// Le champ de la barre. Il laisse passer les dépôts, et rend à la barre les touches qui sont pour elle.
struct BarPad: NSViewRepresentable {
    enum Act { case keep, close, seek, down, up, paste }
    @Binding var text: String
    @Binding var tall: Double
    let act: (Act) -> Bool
    static let most = 170.0

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let s = NSScrollView(), v = Field(frame: NSRect(x: 0, y: 0, width: 580, height: 28))
        v.isRichText = false; v.allowsUndo = true; v.drawsBackground = false; v.textContainerInset = .zero; v.textContainer?.lineFragmentPadding = 0; v.textContainer?.widthTracksTextView = true
        v.isVerticallyResizable = true; v.isHorizontallyResizable = false; v.autoresizingMask = [.width]; v.maxSize = NSSize(width: 10_000, height: 100_000)
        v.font = NoteFace.serif.ns(21); v.textColor = NSColor(Color.ink); v.insertionPointColor = NSColor(Color.flame); v.isAutomaticQuoteSubstitutionEnabled = false; v.isAutomaticDashSubstitutionEnabled = false
        v.setAccessibilityLabel("Garder dans Mind"); v.delegate = context.coordinator; v.string = text
        s.documentView = v; s.drawsBackground = false; s.hasVerticalScroller = false; s.borderType = .noBorder
        return s
    }
    func updateNSView(_ s: NSScrollView, context: Context) {
        context.coordinator.home = self
        guard let v = s.documentView as? Field else { return }; v.act = act
        if v.string != text { v.string = text; v.setSelectedRange(NSRange(location: v.string.utf16.count, length: 0)); context.coordinator.measure(v) }
    }
    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var home: BarPad
        init(_ h: BarPad) { home = h }
        func textDidChange(_ n: Notification) { guard let v = n.object as? NSTextView else { return }; home.text = v.string; measure(v) }
        func measure(_ v: NSTextView) {
            guard let l = v.layoutManager, let c = v.textContainer else { return }; l.ensureLayout(for: c)
            let h = min(BarPad.most, max(28, ceil(l.usedRect(for: c).height))); if abs(h - home.tall) > 0.5 { Task { @MainActor in self.home.tall = h } }
        }
        func textView(_ v: NSTextView, doCommandBy s: Selector) -> Bool {
            switch s {
            case #selector(NSResponder.insertNewline(_:)):
                if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { v.insertNewlineIgnoringFieldEditor(nil); return true }
                return home.act(.keep) || true
            case #selector(NSResponder.cancelOperation(_:)): return home.act(.close)
            case #selector(NSResponder.moveDown(_:)): return home.act(.down)
            case #selector(NSResponder.moveUp(_:)): return home.act(.up)
            default: return false
            }
        }
    }
    final class Field: NSTextView {
        var act: (Act) -> Bool = { _ in false }
        /// Un fichier lâché ici ne doit pas écrire son chemin : la barre entière le reçoit.
        override var acceptableDragTypes: [NSPasteboard.PasteboardType] { [] }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); window?.makeFirstResponder(self) }
        override func paste(_ s: Any?) { if !act(.paste) { pasteAsPlainText(s) } }
        /// Mind n'est pas l'app de devant : ses menus peuvent ne pas entendre ces touches.
        override func performKeyEquivalent(with e: NSEvent) -> Bool {
            let m = e.modifierFlags.intersection([.command, .shift, .option, .control]); guard window?.firstResponder === self, m.contains(.command) else { return super.performKeyEquivalent(with: e) }
            if m == .command, e.keyCode == 36 { return act(.seek) }
            switch (m, e.charactersIgnoringModifiers?.lowercased()) {
            case (.command, "v"): paste(nil)
            case (.command, "c"): copy(nil)
            case (.command, "x"): cut(nil)
            case (.command, "a"): selectAll(nil)
            case (.command, "w"): return act(.close)
            case (.command, "z"): undoManager?.undo()
            case ([.command, .shift], "z"): undoManager?.redo()
            default: return super.performKeyEquivalent(with: e)
            }
            return true
        }
    }
}
