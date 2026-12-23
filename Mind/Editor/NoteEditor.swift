import SwiftUI

/// Dialogue entre la feuille de texte et ses menus.
@MainActor @Observable final class Writer: NSObject, NSTextViewDelegate {
    struct Command: Identifiable { var id: String { name }; var name: String, symbol: String, words: String, run: @MainActor (Writer) -> Void }
    /// `cite` et `refer` n'existent que dans un ouvrage : une source après « [@ », une figure ou un chapitre après « [# ».
    enum Prompt: Equatable { case slash(String), link(String), cite(String), refer(String) }
    /// Une proposition, et ce qu'elle écrit une fois choisie.
    struct Choice: Identifiable { var id: String { symbol + name + hint }; var name: String, hint = "", symbol: String, take: @MainActor () -> String? }
    @ObservationIgnored var sources: ((String) -> [Choice])?
    @ObservationIgnored var targets: ((String) -> [Choice])?
    /// Transforme la note en ouvrage, depuis « / ».
    @ObservationIgnored var turn: ((Form) -> Void)?
    private(set) var choices: [Choice] = []
    @ObservationIgnored weak var pad: NotePad? { didSet { wire() } }
    /// Présents seulement dans le composeur : ⌘↩ garde, le focus ouvre la tuile.
    @ObservationIgnored var submit: (() -> Void)? { didSet { wire() } }
    @ObservationIgnored var focused: ((Bool) -> Void)? { didSet { wire() } }
    private func wire() { pad?.submit = submit; pad?.focused = focused; if submit != nil { pad?.unregisterDraggedTypes() } }
    @ObservationIgnored var change: (String) -> Void = { _ in }
    @ObservationIgnored var pickImage: () -> Void = {}
    @ObservationIgnored var dropImage: ((Data) -> Void)?
    @ObservationIgnored var follow: ((String) -> Void)?
    @ObservationIgnored var cards: (String) -> [(name: String, id: String, kind: Kind)] = { _ in [] }
    @ObservationIgnored var create: (String) -> String = { _ in "" }
    @ObservationIgnored var think: (Bool) -> Void = { _ in }
    private(set) var prompt: Prompt?
    private(set) var caret = CGRect.zero
    var index = 0
    /// De combien la page a défilé : un titre posé au-dessus du texte le suit.
    private(set) var scroll: CGFloat = 0
    /// Vrai dans un livre, où les notes de bas de page ont un sens.
    var note = false
    /// Ce qui est choisi, dans la feuille telle qu'on la voit. La barre de mise en forme s'y accroche.
    private(set) var grip: CGRect?
    @ObservationIgnored private var watch: Task<Void, Never>?
    /// Ce que l'on cherche dans la page.
    var hunting = false
    var needle = "" { didSet { if needle != oldValue { track(); if !hits.isEmpty { spot = max(0, hits.firstIndex { $0.location >= (pad?.selectedRange().location ?? 0) } ?? 0); show() } } } }
    var swap = ""
    private(set) var hits: [NSRange] = []
    private(set) var spot = 0
    /// La feuille où l'on écrit, pour qu'Échap sache d'abord fermer ce qui la couvre.
    static weak var current: Writer?
    /// Détache un passage dans sa propre note, et rend son nom et son identifiant.
    @ObservationIgnored var extract: ((String) -> (name: String, id: String))?

    static let commands: [Command] = [
        Command(name: "Titre", symbol: "textformat.size.larger", words: "h1") { $0.line("# ") }, Command(name: "Intertitre", symbol: "textformat.size", words: "h2 sous titre") { $0.line("## ") }, Command(name: "Petit titre", symbol: "textformat.size.smaller", words: "h3 sous titre") { $0.line("### ") },
        Command(name: "Liste", symbol: "list.bullet", words: "puces bullet") { $0.pad?.apply(.format(.bullet)) }, Command(name: "Liste numérotée", symbol: "list.number", words: "numeros nombre") { $0.pad?.apply(.format(.number)) },
        Command(name: "Tâches", symbol: "checklist", words: "todo a faire case") { $0.pad?.apply(.format(.task)) }, Command(name: "Citation", symbol: "quote.opening", words: "quote") { $0.pad?.apply(.format(.quote)) },
        Command(name: "Tableau", symbol: "tablecells", words: "table grille") { $0.table() }, Command(name: "Image", symbol: "photo", words: "photo picture") { $0.pickImage() },
        Command(name: "Relier une carte", symbol: "link", words: "lien [[ link") { $0.pad?.insertText("[[", replacementRange: $0.pad!.selectedRange()) }, Command(name: "Séparateur", symbol: "minus", words: "ligne trait") { $0.line("---\n") },
        Command(name: "Date du jour", symbol: "calendar", words: "aujourd'hui date") { $0.line(Date().formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(Locale(identifier: "fr_FR"))) ) },
        Command(name: "Note de bas de page", symbol: "textformat.superscript", words: "note reference renvoi") { $0.footnote() }, Command(name: "Bloc de code", symbol: "chevron.left.forwardslash.chevron.right", words: "code programme ```") { $0.code() }, Command(name: "Emoji et symboles", symbol: "face.smiling", words: "emoji symboles caracteres") { _ in NSApp.orderFrontCharacterPalette(nil) },
        Command(name: "Trouver un titre", symbol: "sparkles", words: "ia resume titre") { $0.think(true) }
    ]
    /// Dans un ouvrage, « / » sait aussi citer, renvoyer et légender. Dans une note, il sait la transformer.
    private static let work: [Command] = [
        Command(name: "Citer une source", symbol: "quote.bubble", words: "reference bibliographie appel @") { $0.pad?.insertText("[@", replacementRange: $0.pad!.selectedRange()) }, Command(name: "Renvoyer à une figure, un chapitre", symbol: "arrow.turn.down.right", words: "renvoi voir figure tableau section #") { $0.pad?.insertText("[#", replacementRange: $0.pad!.selectedRange()) }
    ]
    private static let forms: [(Form, String)] = [(.book, "livre roman recit nouvelles biographie"), (.essay, "essai"), (.poems, "recueil poemes poesie"), (.memoir, "memoire master licence"), (.thesis, "these doctorat"), (.paper, "article revue scientifique"), (.report, "rapport stage etude dossier")]
    var matches: [Command] { guard case .slash(let q) = prompt else { return [] }; let w = q.folded, all = note ? Self.commands.filter { !["Relier une carte", "Trouver un titre", "Tâches", "Date du jour"].contains($0.name) } + (sources == nil ? [] : Self.work) : Self.commands + (turn == nil ? [] : Self.forms.map { f, k in Command(name: "En faire " + f.one, symbol: f.symbol, words: k + " ouvrage transformer") { $0.turn?(f) } }); return w.isEmpty ? all : all.filter { ($0.name + " " + $0.words).folded.words.contains { $0.hasPrefix(w) } } }
    var links: [(name: String, id: String, kind: Kind)] { guard case .link(let q) = prompt else { return [] }; return cards(q) }

    func line(_ s: String) { pad?.insertText(s, replacementRange: pad!.selectedRange()) }
    func code() { guard let pad else { return }; let at = pad.selectedRange().location; line("```\n\n```\n"); pad.setSelectedRange(NSRange(location: at + 4, length: 0)) }
    /// Un lien sur ce qui est choisi : l'adresse copiée s'y pose, sinon elle reste à écrire.
    func tie() {
        guard let pad else { return }
        let url = NSPasteboard.general.string(forType: .string)?.webURL?.absoluteString
        pad.apply(.wrap("[", "](\(url ?? "https://"))"))
        if url == nil { let r = pad.selectedRange(); if r.length > 0 { pad.setSelectedRange(NSRange(location: NSMaxRange(r) + 10, length: 0)) } }
    }
    func bind() { guard let pad, pad.selectedRange().length > 0 else { return }; let s = (pad.string as NSString).substring(with: pad.selectedRange()).clean; pad.insertText("[[" + s, replacementRange: pad.selectedRange()) }
    func lift() {
        guard let pad, let extract, pad.selectedRange().length > 0 else { return }
        let r = pad.selectedRange(), s = (pad.string as NSString).substring(with: r), made = extract(s.clean)
        pad.insertText("[[\(made.name.replacingOccurrences(of: "[|\\[\\]]", with: " ", options: .regularExpression))|\(made.id)]]" + (s.hasSuffix("\n") ? "\n" : ""), replacementRange: r)
    }

    // MARK: Chercher dans la page

    func hunt() {
        guard let pad else { return }
        let r = pad.selectedRange(), chosen = r.length > 0 && r.length < 80 ? (pad.string as NSString).substring(with: r) : ""
        hunting = true; if !chosen.isEmpty, !chosen.contains("\n") { needle = chosen } else { track() }
    }
    func quit() { hunting = false; paint(clear: true); hits = []; if let pad { pad.window?.makeFirstResponder(pad) } }
    func leap(_ by: Int) { guard !hits.isEmpty else { return }; spot = (spot + by + hits.count) % hits.count; show() }
    private func track() {
        guard let pad, hunting else { return }
        paint(clear: true); hits = []
        let ns = pad.string as NSString, q = needle; guard !q.clean.isEmpty else { return }
        var at = 0
        while at < ns.length, hits.count < 2000 { let r = ns.range(of: q, options: [.caseInsensitive, .diacriticInsensitive], range: NSRange(location: at, length: ns.length - at)); if r.location == NSNotFound { break }; hits.append(r); at = NSMaxRange(r) }
        spot = min(spot, max(0, hits.count - 1)); paint()
    }
    private func paint(clear: Bool = false) {
        guard let l = pad?.layoutManager, let n = pad.map({ ($0.string as NSString).length }) else { return }
        l.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(location: 0, length: n)); if clear { return }
        let flame = NSColor(Color.flame); for (i, r) in hits.enumerated() where NSMaxRange(r) <= n { l.addTemporaryAttribute(.backgroundColor, value: flame.withAlphaComponent(i == spot ? 0.55 : 0.2), forCharacterRange: r) }
    }
    private func show() { paint(); guard let pad, hits.indices.contains(spot) else { return }; pad.setSelectedRange(NSRange(location: hits[spot].location, length: 0)); pad.scrollRangeToVisible(hits[spot]) }
    func replace(all: Bool) {
        guard let pad, !hits.isEmpty else { return }
        if all { let list = hits; pad.breakUndoCoalescing(); pad.undoManager?.beginUndoGrouping(); for r in list.reversed() { pad.replace(r, with: swap) }; pad.undoManager?.endUndoGrouping() }
        else { let r = hits[spot]; pad.replace(r, with: swap); track(); if !hits.isEmpty { spot = hits.firstIndex { $0.location >= r.location } ?? 0; show() } }
        track()
    }

    /// La barre attend que la souris se lève : choisir reste un geste libre.
    private func hold() {
        watch?.cancel()
        guard let pad, pad.selectedRange().length > 0, !pad.mono, submit == nil else { if grip != nil { grip = nil }; return }
        watch = Task { [weak self] in
            repeat { try? await Task.sleep(for: .milliseconds(150)) } while !Task.isCancelled && NSEvent.pressedMouseButtons != 0
            guard !Task.isCancelled, let self, let pad = self.pad, pad.window?.firstResponder === pad else { return }
            self.grip = self.box(pad.selectedRange())
        }
    }
    private func box(_ r: NSRange) -> CGRect? {
        guard let pad, r.length > 0, let l = pad.layoutManager, let c = pad.textContainer, let s = pad.enclosingScrollView, !(pad.string as NSString).substring(with: r).clean.isEmpty else { return nil }
        return l.boundingRect(forGlyphRange: l.glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: c).offsetBy(dx: pad.textContainerOrigin.x, dy: pad.textContainerOrigin.y - s.contentView.bounds.minY)
    }
    /// Une note de bas de page, à l'endroit du curseur.
    func footnote() { guard let pad else { return }; pad.window?.makeFirstResponder(pad); pad.apply(.wrap("^[", "]")) }
    @objc func slid(_ n: Notification) { if let y = pad?.enclosingScrollView?.contentView.bounds.minY, y != scroll { scroll = y }; if grip != nil, let pad { grip = box(pad.selectedRange()) }; if prompt != nil { look() } }
    func table() { guard let pad else { return }; let at = pad.selectedRange().location; line("| Colonne | Colonne |\n| ------- | ------- |\n|         |         |"); pad.setSelectedRange(NSRange(location: at + 2, length: 7)) }
    func insert(image file: String) {
        guard let pad else { return }
        let ns = pad.string as NSString, at = pad.selectedRange().location, fresh = at == 0 || ns.character(at: at - 1) == 10
        line((fresh ? "" : "\n") + "![](media:\(file))\n")
    }

    /// Repère « / » en début de ligne et « [[ » où que ce soit.
    private func look() {
        guard let pad, !pad.mono, !pad.hasMarkedText(), pad.selectedRange().length == 0, pad.window?.firstResponder === pad else { set(nil); return }
        let ns = pad.string as NSString, at = pad.selectedRange().location, start = ns.lineRange(for: NSRange(location: at, length: 0)).location, before = ns.substring(with: NSRange(location: start, length: at - start))
        if let r = before.range(of: "[[", options: .backwards), !before[r.upperBound...].contains("]"), before[r.upperBound...].count < 50 { set(.link(String(before[r.upperBound...]))) }
        else if let sources, let r = before.range(of: "\\[(?:[^\\[\\]]*[\\s;])?-?@[^\\[\\],;]*$", options: .regularExpression), let a = before.range(of: "@", options: .backwards), a.lowerBound >= r.lowerBound, !inside(pad) { let q = String(before[a.upperBound...]); set(.cite(q)) { sources(q) } }
        else if let targets, let r = before.range(of: "\\[#[^\\[\\]]*$", options: .regularExpression), !inside(pad) { let q = String(before[r].dropFirst(2)); set(.refer(q)) { targets(q) } }
        else if before.hasPrefix("/"), before.count < 18, !before.dropFirst().contains("/") { set(.slash(String(before.dropFirst()))) }
        else { set(nil) }
    }
    /// Un appel déjà écrit se corrige sans qu'un menu s'en mêle.
    private func inside(_ pad: NotePad) -> Bool { let ns = pad.string as NSString, at = pad.selectedRange().location, line = ns.lineRange(for: NSRange(location: at, length: 0)), rest = ns.substring(with: NSRange(location: at, length: NSMaxRange(line) - at)); return rest.range(of: "^[^\\[\\]\\n]*\\]", options: .regularExpression) != nil }
    /// Écrit le choix à la place de ce qui a été tapé, et referme le crochet.
    func choose(_ c: Choice) {
        guard let pad else { return }; let q: String; switch prompt { case .cite(let x), .refer(let x): q = x; default: return }
        let at = pad.selectedRange().location, n = q.utf16.count; set(nil); guard let key = c.take() else { return }
        pad.insertText(key + "]", replacementRange: NSRange(location: at - n, length: n))
    }
    private func set(_ p: Prompt?, _ list: () -> [Choice] = { [] }) {
        if p != prompt { choices = list(); prompt = p; index = 0 }
        guard p != nil, let pad, let l = pad.layoutManager, let c = pad.textContainer, let s = pad.enclosingScrollView else { return }
        let n = (pad.string as NSString).length, at = pad.selectedRange().location
        var r = n == 0 ? .zero : l.boundingRect(forGlyphRange: l.glyphRange(forCharacterRange: NSRange(location: max(0, min(at, n) - 1), length: 1), actualCharacterRange: nil), in: c)
        r = r.offsetBy(dx: pad.textContainerOrigin.x, dy: pad.textContainerOrigin.y - s.contentView.bounds.minY)
        caret = r
    }
    func run(_ c: Command) {
        guard let pad, case .slash(let q) = prompt else { return }
        let at = pad.selectedRange().location, n = q.utf16.count + 1
        pad.insertText("", replacementRange: NSRange(location: at - n, length: n)); set(nil); c.run(self)
    }
    func link(_ name: String, _ id: String) {
        guard let pad, case .link(let q) = prompt else { return }
        let at = pad.selectedRange().location, n = q.utf16.count
        let clean = name.replacingOccurrences(of: "[|\\[\\]]", with: " ", options: .regularExpression)
        pad.insertText("\(clean)|\(id)]] ", replacementRange: NSRange(location: at - n, length: n)); set(nil)
    }
    func linkNew() { guard case .link(let q) = prompt, !q.clean.isEmpty else { return }; link(q.clean, create(q.clean)) }

    func route(_ e: NSEvent) -> Bool {
        guard let pad, !pad.mono, !pad.hasMarkedText() else { return false }
        if hunting, e.keyCode == 53 { quit(); return true }
        if e.modifierFlags.isSuperset(of: [.option, .command]), [125, 126].contains(e.keyCode) { return pad.apply(e.keyCode == 125 ? .moveDown : .moveUp) }
        guard let prompt else { return false }
        let count: Int = switch prompt { case .slash: min(8, matches.count); case .link: links.count + 1; case .cite, .refer: choices.count }
        switch e.keyCode {
        case 53: set(nil); return true
        case 126: index = (index + count - 1) % max(1, count); return true
        case 125: index = (index + 1) % max(1, count); return true
        case 36, 76, 48:
            if case .slash = prompt { guard matches.indices.contains(index) else { return false }; run(matches[index]) }
            else if prompt.offers { guard choices.indices.contains(index) else { return false }; choose(choices[index]) }
            else if links.indices.contains(index) { let l = links[index]; link(l.name, l.id) } else { linkNew() }
            return true
        default: return false
        }
    }
    func textDidChange(_ n: Notification) { if let t = pad?.string { change(t) }; look(); if hunting { track() } }
    func textViewDidChangeSelection(_ n: Notification) { look(); pad?.updateEmphasis(); hold(); if pad?.manner.spot == true { pad?.needsDisplay = true }; if pad?.manner.centred == true { pad?.centre() } }
}

extension Writer.Prompt { var offers: Bool { switch self { case .cite, .refer: true; default: false } } }
extension Notification.Name { /// L'app va se fermer : ce qui est en train d'être tapé se range tout de suite.
    static let parting = Notification.Name("mind.parting") }

extension Writer {
    /// Branche la feuille sur la bibliothèque : liens entre cartes, notes créées à la volée, images.
    func connect(_ model: Model) {
        cards = { q in let w = q.folded.clean; return model.store.alive.filter { !$0.hidden && (w.isEmpty || $0.name.folded.contains(w)) }.sorted { $0.touched > $1.touched }.prefix(5).map { ($0.name, $0.id, $0.kind) } }
        create = { name in var c = Card(.note); c.text = "# " + name; c.phase = .ready; model.store.save(c); return c.id }
        dropImage = { [weak self] d in guard let ext = d.imageExtension, let f = try? Store.keep(d, ext, in: model.store.db.media) else { return }; self?.insert(image: f) }
        pickImage = { [weak self] in let p = NSOpenPanel(); p.allowedContentTypes = [.image]; if p.runModal() == .OK, let u = p.url, let d = try? Data(contentsOf: u) { self?.dropImage?(d) } }
    }
}

struct PadView: NSViewRepresentable {
    let writer: Writer, text: String
    var code: Bool, face: NoteFace, size: CGFloat, column: CGFloat, top: CGFloat, focus: Bool
    var ink: NSColor
    var margin: CGFloat = 30, cut = Cut.page, manner = Manner()
    /// Présent, la feuille grandit avec son texte et ne montre pas de barre.
    var grown: ((CGFloat) -> Void)?
    @Environment(\.colorScheme) private var scheme
    func makeNSView(context: Context) -> NSScrollView {
        let s = Scroll(); s.hasVerticalScroller = grown == nil; s.scrollerStyle = .overlay; if grown != nil { s.verticalScrollElasticity = .none }; s.autohidesScrollers = true; s.drawsBackground = false; s.automaticallyAdjustsContentInsets = false
        let p = NotePad(usingTextLayoutManager: false)
        p.isVerticallyResizable = true; p.autoresizingMask = [.width]; p.minSize = .zero; p.maxSize = NSSize(width: 1e7, height: 1e7); p.textContainer?.widthTracksTextView = true
        p.drawsBackground = false; p.isRichText = true; p.importsGraphics = false; p.allowsUndo = true; p.usesFindBar = true
        p.isAutomaticQuoteSubstitutionEnabled = false; p.isAutomaticDashSubstitutionEnabled = false; p.isAutomaticTextReplacementEnabled = false; p.isAutomaticLinkDetectionEnabled = false
        // La suite proposée en gris par macOS s'écrit à même la page : mêlée à une mise en forme vivante, elle brisait les lignes lettre par lettre.
        p.inlinePredictionType = .no
        p.isContinuousSpellCheckingEnabled = !code; p.insertionPointColor = NSColor(Color.flame); p.selectedTextAttributes = [.backgroundColor: NSColor(Color.flame).withAlphaComponent(0.2)]
        p.mono = code; p.face = face; p.pointSize = size; p.column = column; p.top = top; p.margin = margin; p.cut = cut; p.ink = ink; p.manner = manner; p.string = text; p.delegate = writer; p.registerForDraggedTypes([.fileURL, .string])
        // Un long texte ne se compose que là où l'on regarde : la page s'ouvre sans attendre la dernière ligne.
        p.layoutManager?.allowsNonContiguousLayout = grown == nil && (text as NSString).length > 5000
        context.coordinator.scheme = scheme
        writer.pad = p; s.documentView = p; p.style(); p.grown = grown
        s.contentView.postsBoundsChangedNotifications = true; NotificationCenter.default.addObserver(writer, selector: #selector(Writer.slid(_:)), name: NSView.boundsDidChangeNotification, object: s.contentView)
        if focus { DispatchQueue.main.async { p.window?.makeFirstResponder(p); p.setSelectedRange(NSRange(location: (p.string as NSString).length, length: 0)) } }
        return s
    }
    func updateNSView(_ s: NSScrollView, context: Context) {
        guard let p = s.documentView as? NotePad else { return }
        let mine = p.window?.firstResponder === p, changed = p.face != face || p.pointSize != size || p.column != column || p.cut != cut || p.top != top || context.coordinator.scheme != scheme
        if p.manner != manner { p.manner = manner }
        p.dropImage = writer.dropImage; p.follow = writer.follow
        // Une écriture venue d'ailleurs ne remplace jamais ce qui est en train d'être tapé.
        if !mine, p.string != text { p.string = text; p.style() }
        if changed { context.coordinator.scheme = scheme; p.face = face; p.pointSize = size; p.column = column; p.cut = cut; p.top = top; p.ink = ink; p.setFrameSize(p.frame.size); p.style() }
    }
    func makeCoordinator() -> Memory { Memory() }
    final class Memory { var scheme: ColorScheme? }
    static func dismantleNSView(_ s: NSScrollView, coordinator: Memory) { if let w = (s.documentView as? NotePad)?.delegate as? Writer { NotificationCenter.default.removeObserver(w, name: NSView.boundsDidChangeNotification, object: s.contentView) }; (s.documentView as? NotePad)?.delegate = nil }
}

struct NoteEditor: View {
    let id: String
    var code = false, focus = false, size: CGFloat = 17, column: CGFloat = 580, top: CGFloat = 62
    var ink: NSColor?
    @Environment(Model.self) private var model
    @Environment(\.noteFace) private var face
    @State private var writer = Writer()
    @State private var text = ""
    @State private var late: Task<Void, Never>?
    @State private var ready = false
    @State private var thinking = false
    @State private var habit = Habit()
    @State private var telling = false
    @State private var fitting = false

    var body: some View {
        let body = code ? size : size + habit.scale, wide = code ? column : column * habit.span
        ZStack(alignment: .topLeading) {
            if ready {
                PadView(writer: writer, text: text, code: code, face: code ? .mono : face, size: body, column: wide, top: top, focus: focus || text.isEmpty, ink: ink ?? (code ? NSColor(Color(hex: "#E4E6EF")) : NSColor(Color.ink)), cut: habit.cut, manner: habit.manner)
                if text.isEmpty { Text("Écris, ou tape / pour choisir une forme.").font(.system(size: body, design: face.design)).italic().foregroundStyle(Color.faint).frame(maxWidth: wide - 10, alignment: .leading).frame(maxWidth: .infinity).padding(.top, top).allowsHitTesting(false) }
                PromptMenu(writer: writer)
                GripBar(writer: writer)
                tools
                FindBar(writer: writer).padding(.top, focus ? 14 : 12)
            }
        }
        .onAppear(perform: setUp)
        .onDisappear { late?.cancel(); save() }
        .onReceive(NotificationCenter.default.publisher(for: .parting)) { _ in late?.cancel(); if ready { save() } }
    }
    private func setUp() {
        text = model.store[id]?.text ?? ""; ready = true
        writer.change = { t in text = t; late?.cancel(); late = Task { try? await Task.sleep(for: .milliseconds(400)); if !Task.isCancelled { save() } } }
        writer.dropImage = { d in insert(d) }
        writer.pickImage = { let p = NSOpenPanel(); p.allowedContentTypes = [.image]; if p.runModal() == .OK, let u = p.url, let d = try? Data(contentsOf: u) { insert(d) } }
        writer.cards = { q in
            let w = q.folded.clean
            return model.store.alive.filter { $0.id != id && !$0.hidden && (w.isEmpty || $0.name.folded.contains(w)) }.sorted { $0.touched > $1.touched }.prefix(6).map { ($0.name, $0.id, $0.kind) }
        }
        writer.create = { name in var c = Card(.note); c.text = "# " + name; c.phase = .ready; model.store.save(c); return c.id }
        writer.follow = { to in
            save()
            if to.hasPrefix("card:") { let k = String(to.dropFirst(5)); if let c = model.store[k] ?? NoteLinks.find(k, model.store) { model.focus = nil; model.open(c.id) } }
            else if let u = URL(string: to) { NSWorkspace.shared.open(u) }
        }
        if model.store[id]?.kind == .note { writer.turn = { f in save(); model.become([id], f) } }
        writer.extract = { s in var c = Card(.note); c.text = s; c.phase = .ready; c.links = [id]; model.store.save(c); model.keeper.ponder(c.id); model.say("Le passage a sa propre note.", c.id); return (c.name, c.id) }
        writer.think = { _ in
            thinking = true
            Task { let asked = text, closed = model.store[id]?.hidden == true, far = closed ? nil : await DeepSeek.title(asked), t = if let far { far } else { await Mindset.heading(asked) }; thinking = false; if let t { model.store.update(id) { $0.title = t }; model.say("Titre : \(t)") } else { model.say("Pas assez de texte pour un titre.") } }
        }
    }
    private func insert(_ d: Data) { guard let ext = d.imageExtension, let f = try? Store.keep(d, ext, in: model.store.db.media) else { return }; writer.insert(image: f) }
    /// Une note devenue ouvrage n'est plus à cette feuille : ce qui s'y tapait vit désormais dans ses chapitres.
    private func save() { guard model.store[id]?.kind != .manuscript else { return }; let t = text; model.store.update(id) { if $0.text != t { $0.text = t; $0.touched = Date() } } }

    private var tools: some View {
        HStack(spacing: 3) {
            if !code {
                tool("bold", "Gras  ⌘B") { writer.pad?.apply(.wrap("**", "**")) }; tool("italic", "Italique  ⌘I") { writer.pad?.apply(.wrap("*", "*")) }; tool("highlighter", "Surligner  ⇧⌘H") { writer.pad?.apply(.wrap("==", "==")) }
                tool("textformat.size", "Titre  ⌥⌘2") { writer.pad?.apply(.head(2)) }; tool("list.bullet", "Liste  ⌘U") { writer.pad?.apply(.format(.bullet)) }; tool("checklist", "Tâches  ⌘T") { writer.pad?.apply(.format(.task)) }
                tool("link", "Relier une carte  [[") { writer.line("[[") }; tool("photo", "Image") { writer.pickImage() }
            }
            Rectangle().fill(Color.line).frame(width: 1, height: 16).padding(.horizontal, 3)
            if !code { tool("textformat", "Confort d’écriture") { fitting = true }.popover(isPresented: $fitting, arrowEdge: .bottom) { HabitPanel(habit: habit) } }
            tool("magnifyingglass", "Chercher dans la page  ⌘F") { writer.hunt() }
            Button { telling = true } label: { Text(thinking ? "Un instant…" : count).font(.label(11.5)).foregroundStyle(Color.faint).padding(.horizontal, 10).frame(height: 30).monospacedDigit().contentShape(.capsule) }.buttonStyle(.pill).help("Mots, signes, temps de lecture").popover(isPresented: $telling, arrowEdge: .bottom) { TellPanel(text: text) }
        }
        .padding(.horizontal, 6).frame(height: 38).glassEffect(.regular, in: .capsule).padding(.bottom, 18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .environment(\.colorScheme, code ? .dark : scheme)
    }
    @Environment(\.colorScheme) private var scheme
    private var count: String { let n = code ? text.components(separatedBy: "\n").count : text.spoken; return "\(n) \(code ? "ligne" : "mot")\(n > 1 ? "s" : "")" }
    private func tool(_ s: String, _ h: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: s).font(.system(size: 13, weight: .medium)).frame(width: 30, height: 30).contentShape(.circle) }.buttonStyle(.pill).foregroundStyle(Color.soft).help(h).accessibilityLabel(h)
    }
}

/// Le menu qui suit le curseur : formes après « / », cartes après « [[ ».
struct PromptMenu: View {
    let writer: Writer
    var body: some View {
        if let p = writer.prompt {
            VStack(alignment: .leading, spacing: 1) {
                switch p {
                case .slash: ForEach(Array(writer.matches.prefix(8).enumerated()), id: \.element.id) { i, c in row(c.name, c.symbol, i) { writer.run(c) } }
                case .link(let q):
                    ForEach(Array(writer.links.enumerated()), id: \.element.id) { i, l in row(l.name, l.kind.symbol, i) { writer.link(l.name, l.id) } }
                    if !q.clean.isEmpty { row("Créer « \(q.clean) »", "plus", writer.links.count) { writer.linkNew() } }
                case .cite, .refer:
                    ForEach(Array(writer.choices.enumerated()), id: \.element.id) { i, c in row(c.name, c.symbol, i, c.hint) { writer.choose(c) } }
                    if writer.choices.isEmpty { Text(p.offers && { if case .cite = p { return true }; return false }() ? "Aucune source encore. Tape un nom ou un titre." : "Rien à quoi renvoyer : ni figure légendée, ni section.").font(.label(12)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true).padding(9) }
                }
            }
            .padding(6).frame(width: p.offers ? 330 : 268).glassEffect(.regular, in: .rect(cornerRadius: 18, style: .continuous))
            .offset(x: writer.caret.minX - 6, y: writer.caret.maxY + 8).transition(.scale(scale: 0.92, anchor: .topLeading).combined(with: .opacity)).animation(.quick, value: writer.index)
        }
    }
    private func row(_ name: String, _ symbol: String, _ i: Int, _ hint: String = "", _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 11) { Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(writer.index == i ? Color.flame : Color.soft).frame(width: 22); VStack(alignment: .leading, spacing: 1) { Text(name).lineLimit(1); if !hint.isEmpty { Text(hint).font(.label(11)).foregroundStyle(Color.soft).lineLimit(1) } }; Spacer(minLength: 0) }
                .font(.label(13)).foregroundStyle(Color.ink).padding(.horizontal, 9).padding(.vertical, 7).background(writer.index == i ? Color.ink.opacity(0.07) : .clear, in: .rect(cornerRadius: 11, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(.own).onHover { if $0 { writer.index = i } }
    }
}

/// Mode concentration : une couleur, une page, rien d'autre.
struct FocusView: View {
    let id: String
    @Environment(Model.self) private var model
    @AppStorage("focusTone") private var tone = 0
    @State private var awake = true
    @State private var rest: Task<Void, Never>?
    static let tones: [(String, String)] = [("#EFF0F4", "#1B1C24"), ("#F3E6D4", "#3B2A18"), ("#D5E3D3", "#1C3223"), ("#CFE0EE", "#16293C"), ("#EBD3DB", "#421D2C"), ("#24262F", "#E8EAF1"), ("#1D2C3F", "#DCE8F5"), ("#33231F", "#F3E1D3")]
    var body: some View {
        let (ground, ink) = Self.tones[tone % Self.tones.count], dark = Lab(hex: ground).l < 0.5, l = Lab(hex: ground)
        ZStack {
            Ambient(colors: [l.color, l.lit(l.l + (dark ? 0.05 : -0.035)).color, l.lit(l.l + (dark ? 0.02 : 0.02)).color, l.color], speed: 0.5)
            NoteEditor(id: id, focus: true, size: 21, column: 700, top: 130, ink: NSColor(Color(hex: ink))).environment(\.colorScheme, dark ? .dark : .light)
            VStack {
                HStack { GlassDot("arrow.down.right.and.arrow.up.left", "Quitter  esc", size: 34) { model.focus = nil }; if model.store[id]?.kind == .note { TurnButton(id: id, look: .dot).opacity(awake ? 1 : 0) }; Spacer() }.padding(.top, 12).padding(.leading, 92)
                Spacer()
            }
            VStack(spacing: 10) {
                ForEach(Self.tones.indices, id: \.self) { i in Button { withAnimation(.breeze) { tone = i } } label: { Circle().fill(Color(hex: Self.tones[i].0)).frame(width: 20, height: 20).overlay(Circle().strokeBorder(tone == i ? Color.flame : Color(hex: ink).opacity(0.2), lineWidth: tone == i ? 2.5 : 1)) }.buttonStyle(Pop()) }
            }
            .padding(10).glassEffect(.regular, in: .capsule).frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 22).opacity(awake ? 1 : 0)
        }
        .environment(\.colorScheme, dark ? .dark : .light)
        .ignoresSafeArea()
        .onContinuousHover { _ in if !awake { withAnimation(.breeze) { awake = true } }; rest?.cancel(); rest = Task { try? await Task.sleep(for: .seconds(2.5)); if !Task.isCancelled { withAnimation(.breeze) { awake = false } } } }
        .onDisappear { Task { try? await Task.sleep(for: .milliseconds(60)); if let c = model.store[id], c.kind == .note, c.text.clean.isEmpty, c.title.clean.isEmpty { model.store.forget([id]); model.store.erase([id]) } else if model.store[id]?.kind == .note { model.keeper.ponder(id) } } }
    }
}
