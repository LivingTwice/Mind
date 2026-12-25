import SwiftUI
import AVFoundation

enum ReaderTone: String, CaseIterable {
    case paper, sepia, night
    var ground: Color { switch self { case .paper: .pair("#FFFFFF", "#1D1E25"); case .sepia: Color(hex: "#F6EEDD"); case .night: Color(hex: "#0E0F12") } }
    var ink: NSColor { switch self { case .paper: NSColor(Color.ink); case .sepia: NSColor(Color(hex: "#3D3222")); case .night: NSColor(Color(hex: "#C9CBD3")) } }
    /// Encre de la page, pour les livres mis en page par la vue web.
    func hex(_ dark: Bool) -> String { switch self { case .paper: dark ? "#E4E5EC" : "#22242C"; case .sepia: "#3D3222"; case .night: "#C9CBD3" } }
    var name: String { ["paper": "Papier", "sepia": "Sépia", "night": "Nuit"][rawValue]! }
}

struct ReaderControls: View {
    /// Déjà mis en page : ni taille ni police à choisir.
    var set = false
    @AppStorage("readerTone") private var tone = ReaderTone.paper
    @AppStorage("readerSize") private var size = 19.0
    @AppStorage("readerFace") private var face = NoteFace.serif
    @State private var voice = Speaker.shared
    var body: some View {
        HStack(spacing: 14) {
            if !set {
            Button { size = max(14, size - 1) } label: { Text("A").font(.voice(13)) }.help("Texte plus petit")
            Button { size = min(30, size + 1) } label: { Text("A").font(.voice(20)) }.help("Texte plus grand")
            Menu { Picker("Police", selection: $face) { ForEach(NoteFace.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.inline) } label: { Image(systemName: "textformat") }.menuStyle(.button).menuIndicator(.hidden).fixedSize().help("Police")
            }
            ForEach(ReaderTone.allCases, id: \.self) { t in
                Button { withAnimation(.glide) { tone = t } } label: { Circle().fill(t.ground).frame(width: 18, height: 18).overlay(Circle().strokeBorder(tone == t ? Color.flame : Color.line, lineWidth: tone == t ? 2 : 1)) }.help(t.name)
            }
            Button { voice.toggle() } label: { Image(systemName: voice.on ? "stop.fill" : "speaker.wave.2") .contentTransition(.symbolEffect(.replace)) }.help(voice.on ? "Arrêter la lecture à voix haute" : "Écouter")
        }
        .buttonStyle(.icon).foregroundStyle(Color.ink).font(.system(size: 13, weight: .medium)).padding(.horizontal, 16).frame(height: 34).glassEffect(.regular, in: .capsule)
    }
}
@MainActor @Observable final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()
    private(set) var on = false
    @ObservationIgnored var text = ""
    /// Un livre donne son texte au fur et à mesure, et passe au chapitre suivant.
    @ObservationIgnored var source: (() async -> String)?
    @ObservationIgnored var follow: (() -> Bool)?
    @ObservationIgnored private(set) var waiting = false
    @ObservationIgnored private let synth = AVSpeechSynthesizer()
    override init() { super.init(); synth.delegate = self }
    func toggle() {
        if on { stop(); return }
        if source != nil { on = true; resume() } else { speak(text) }
    }
    func resume() { waiting = false; guard on, let source else { return }; Task { let t = await source(); if on { if t.clean.isEmpty { next() } else { speak(t) } } } }
    private func next() { if on, source != nil, follow?() == true { waiting = true } else { on = false } }
    private func speak(_ text: String) {
        guard !text.isEmpty else { return }
        let u = AVSpeechUtterance(string: text)
        let lang = NSLinguisticTagger.dominantLanguage(for: String(text.prefix(600))) ?? "fr"
        u.voice = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(lang) }.max { $0.quality.rawValue < $1.quality.rawValue }
        synth.speak(u); on = true
    }
    func stop() { on = false; waiting = false; synth.stopSpeaking(at: .immediate) }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { Task { @MainActor in self.next() } }
}

/// Ce que le lecteur désigne : une sélection, ou un passage déjà gardé.
struct ReaderPick: Equatable { var rect: CGRect, text: String, kept = false }
/// Un intertitre et sa place dans la page.
struct ReaderStop: Identifiable, Equatable { var id: Int, title: String, level: Int }

struct ReaderView: View {
    let card: Card
    var wide = false
    @Environment(Model.self) private var model
    @AppStorage("readerTone") private var tone = ReaderTone.paper
    @AppStorage("readerSize") private var size = 19.0
    @AppStorage("readerFace") private var face = NoteFace.serif
    @State private var body_ = Corpus()
    @State private var progress = 0.0
    @State private var bubble: ReaderPick?
    @State private var mate = ReaderMate()
    @State private var noting: String?
    @State private var note = ""
    @State private var contents = false
    @State private var busy = false
    @FocusState private var typing: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            if body_.blocks.isEmpty && body_.plain.isEmpty { empty }
            else {
                ReaderText(card: card, content: body_, notes: notes, size: wide ? size : 17, face: face, tone: wide ? tone : .paper, column: wide ? 680 : 600, mate: mate, progress: $progress, bubble: $bubble, open: follow, key: strike) { h in if wide, model.hushed != h { model.hushed = h } }
                if let b = bubble { bar(b) }
                if wide { margins }
            }
            GeometryReader { g in Rectangle().fill(Color.flame).frame(width: g.size.width * progress, height: 3) }.frame(height: 3).allowsHitTesting(false)
        }
        .onAppear { body_ = model.store.body(card.id); progress = card.progress; Speaker.shared.text = body_.text }
        .onChange(of: model.store.thinking.contains(card.id)) { reload() }
        .onChange(of: model.store.revision) { if body_.isEmpty { reload() } }
        .onDisappear { Speaker.shared.stop(); let p = progress; if abs(p - card.progress) > 0.01 { model.store.update(card.id) { $0.progress = p; if p > 0.96, !$0.done { $0.done = true; $0.wanted = false } } } }
        .onAppear { model.hushed = false }.onDisappear { model.hushed = false }
        .onContinuousHover { p in if case .active(let q) = p, q.y < 74, model.hushed { model.hushed = false } }
        .onChange(of: bubble?.text) { _, _ in if noting != bubble?.text { noting = nil } }
        .animation(.settle, value: bubble?.text).animation(.settle, value: noting)
    }
    private func reload() { body_ = model.store.body(card.id); Speaker.shared.text = body_.text }
    /// Les notes posées sur les passages gardés.
    private var notes: [String: String] { Dictionary(model.store.alive.filter { $0.kind == .highlight && $0.links.contains(card.id) && !$0.memo.clean.isEmpty }.map { ($0.text, $0.memo) }) { a, _ in a } }

    // MARK: Autour d'un passage

    private func bar(_ b: ReaderPick) -> some View {
        let marked = body_.marks.contains(b.text)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 15) {
                Button { marked ? drop(b.text) : mark(b.text); bubble = nil } label: { Label(marked ? "Retirer" : "Surligner", systemImage: "highlighter") }.help(marked ? "Retirer ce passage" : "Garder ce passage  H")
                Button { note = model.store.passage(b.text, of: card.id)?.memo ?? ""; noting = b.text; typing = true } label: { Label("Note", systemImage: "square.and.pencil") }.help("Écrire à côté de ce passage  N")
                Button { model.copy(b.text); bubble = nil } label: { Image(systemName: "doc.on.doc") }.help("Copier")
                if marked, let c = model.store.passage(b.text, of: card.id) { Button { bubble = nil; model.open(c.id) } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }.help("Ouvrir la carte de ce passage") }
                else { Button { seekOut(b.text) } label: { Image(systemName: "magnifyingglass") }.help("Chercher dans ton esprit") }
            }
            .buttonStyle(.icon).font(.label(13, .semibold)).foregroundStyle(Color.ink)
            if noting == b.text {
                TextField("Ce que ce passage t’évoque…", text: $note, axis: .vertical).textFieldStyle(.plain).font(.voice(14.5)).foregroundStyle(Color.ink).lineLimit(1...6).focused($typing).frame(width: 300)
                    .onKeyPress(.return) { if NSEvent.modifierFlags.contains(.shift) { return .ignored }; annotate(b.text); return .handled }
                    .onKeyPress(.escape) { noting = nil; return .handled }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10).background(Color.paper.opacity(0.82), in: .rect(cornerRadius: 20, style: .continuous)).glassEffect(.regular, in: .rect(cornerRadius: 20, style: .continuous))
        .fixedSize().onGeometryChange(for: CGSize.self) { $0.size } action: { mate.bar = $0 }
        .offset(x: max(10, b.rect.midX - mate.bar.width / 2), y: b.rect.minY > 118 ? b.rect.minY - mate.bar.height - 10 : b.rect.maxY + 10).transition(.scale(scale: 0.86, anchor: .bottom).combined(with: .opacity))
    }
    private func mark(_ s: String) { model.highlight(s, in: card); body_ = model.store.body(card.id).merging(body_, removing: nil, adding: s) }
    private func drop(_ s: String) { model.unhighlight(s, in: card); body_ = model.store.body(card.id).merging(body_, removing: s, adding: nil) }
    private func annotate(_ s: String) {
        let words = note.clean
        if !body_.marks.contains(s) { mark(s) }
        if let id = model.highlight(s, in: card) { model.store.update(id) { $0.memo = words } }
        noting = nil; bubble = nil
    }
    private func seekOut(_ s: String) { bubble = nil; let words = s.words.prefix(5).joined(separator: " "); model.closeThen { model.page = .all; model.query = Query(text: words) } }
    /// Une lettre suffit : H garde le passage choisi, N ouvre sa note.
    private func strike(_ key: String) -> Bool {
        guard let b = bubble, noting == nil else { return false }
        switch key {
        case "h": body_.marks.contains(b.text) ? drop(b.text) : mark(b.text); bubble = nil; return true
        case "n": note = model.store.passage(b.text, of: card.id)?.memo ?? ""; noting = b.text; typing = true; return true
        default: return false
        }
    }
    /// Un lien mène à la carte qui garde déjà cette page, sinon au navigateur. Avec ⌥, la page est gardée sans quitter la lecture.
    private func follow(_ u: URL) {
        let address = Identity.clean(u).absoluteString
        if NSEvent.modifierFlags.contains(.option) { model.keeper.keep(url: u); return }
        if let c = model.store.alive.first(where: { $0.url == address && $0.id != card.id && $0.kind != .highlight }) { model.open(c.id); if c.isReadable { model.reading = wide } } else { NSWorkspace.shared.open(u) }
    }

    // MARK: Autour de la page

    private var margins: some View {
        ZStack {
            if mate.stops.count > 2 {
                GlassDot("list.bullet.indent", "Sommaire", size: 34) { contents.toggle() }
                    .popover(isPresented: $contents, arrowEdge: .bottom) {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 1) {
                                ForEach(mate.stops) { s in
                                    Button { contents = false; mate.go(s) } label: { Text(s.title).font(.voice(s.level < 3 ? 14.5 : 13.5)).foregroundStyle(s.id == mate.here ? Color.flame : Color.ink).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, CGFloat(max(0, s.level - 2)) * 14).padding(.horizontal, 12).padding(.vertical, 6).contentShape(.rect) }.buttonStyle(.row)
                                }
                            }
                            .padding(8)
                        }
                        .frame(width: 320).frame(maxHeight: 460)
                    }
                    .opacity(model.hushed && !contents ? 0 : 1).offset(y: model.hushed && !contents ? -14 : 0).animation(.easeOut(duration: 0.22), value: model.hushed)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(.top, 12).padding(.trailing, 18)
            }
            Group {
                if progress > 0.965 || mate.short { ending.transition(.move(edge: .bottom).combined(with: .opacity)) }
                else if let left { Text(left).font(.label(12)).foregroundStyle(Color(nsColor: tone.ink).opacity(0.5)).padding(.horizontal, 12).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 14).allowsHitTesting(false).transition(.opacity) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 16)
        }
        .animation(.settle, value: progress > 0.965)
    }
    private var left: String? {
        guard let n = card.facts["Lecture"].flatMap({ Int($0.prefix { $0.isNumber }) }), n > 1 else { return nil }
        let rest = Int((Double(n) * (1 - progress)).rounded(.up)); return rest > 1 ? "encore \(rest) min" : "bientôt fini"
    }
    /// Au bout de l'article : le marquer lu, et passer au suivant de la pile.
    private var ending: some View {
        let next = model.store.alive.filter { $0.kind == .article && $0.wanted && !$0.done && !$0.hidden && $0.id != card.id }.max { $0.touched < $1.touched }
        return HStack(spacing: 8) {
            // La page s'arrêtait à un péage : on ouvre la vraie, et l'on garde ce qu'elle montre une fois connecté.
            if card.facts["péage"] != nil, !card.way.isEmpty {
                Button { withAnimation(.glide) { model.live = true } } label: { HStack(spacing: 7) { Image(systemName: "lock.open").foregroundStyle(Color.flame); Text("La suite est réservée aux abonnés") }.foregroundStyle(Color.ink).padding(.horizontal, 14).frame(height: 38).contentShape(.capsule) }.help("Ouvre la page ici : connecte-toi, puis « Garder cet article » en reprend le texte entier")
                Rectangle().fill(Color.line).frame(width: 1, height: 18)
            }
            Button { model.store.update(card.id) { $0.done.toggle(); $0.wanted = false; $0.progress = 1 } } label: {
                HStack(spacing: 7) { Image(systemName: card.done ? "checkmark.circle.fill" : "checkmark.circle").contentTransition(.symbolEffect(.replace)); Text(card.done ? "Lu" : "Marquer comme lu") }.foregroundStyle(card.done ? Color.flame : Color.ink).padding(.horizontal, 14).frame(height: 38).contentShape(.capsule)
            }
            if let next {
                Rectangle().fill(Color.line).frame(width: 1, height: 18)
                Button { if !card.done { model.store.update(card.id) { $0.done = true; $0.wanted = false; $0.progress = 1 } }; model.direction = 1; withAnimation(.glide) { model.opened = next.id } } label: {
                    HStack(spacing: 8) { Text("Ensuite").foregroundStyle(Color.soft); Text(next.name).font(.voice(14.5)).foregroundStyle(Color.ink).lineLimit(1).frame(maxWidth: 300).fixedSize(horizontal: true, vertical: false); Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.flame) }.padding(.horizontal, 14).frame(height: 38).contentShape(.capsule)
                }
            }
        }
        .buttonStyle(.pill).font(.label(13, .semibold)).padding(.horizontal, 5).glassEffect(.regular, in: .capsule)
    }
    private var empty: some View {
        VStack(spacing: 18) {
            if !card.cover.isEmpty { Picture(file: card.cover, side: 900).frame(height: 300).clipped() }
            VStack(alignment: .leading, spacing: 16) {
                Text(card.name).font(.voice(34, .medium)).foregroundStyle(Color.ink)
                Text(card.text.isEmpty ? "Le texte de cette page n’a pas pu être gardé." : card.text).font(.voice(18)).lineSpacing(6).foregroundStyle(Color.ink.opacity(0.85))
                if let u = URL(string: card.way), !card.way.isEmpty {
                    // Un site qui se ferme aux programmes s'ouvre souvent à une vraie visite.
                    HStack(spacing: 8) {
                        PillButton("Ouvrir ici et garder le texte", "text.page.badge.magnifyingglass") { withAnimation(.glide) { model.live = true } }
                        PillButton(busy ? "Je relis…" : "Réessayer", "arrow.clockwise") { busy = true; model.keeper.refresh(card.id); Task { try? await Task.sleep(for: .seconds(4)); busy = false } }
                        PillButton("Lire sur \(card.domain)", "arrow.up.right") { NSWorkspace.shared.open(u) }
                    }
                }
            }
            .frame(maxWidth: 620, alignment: .leading).padding(48)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}
extension Corpus {
    /// Le disque écrit en différé : on met à jour la copie affichée sans l'attendre.
    func merging(_ shown: Corpus, removing: String?, adding: String?) -> Corpus {
        var b = shown
        if let removing { b.marks.removeAll { $0 == removing } }
        if let adding, !b.marks.contains(adding) { b.marks.append(adding) }
        return b
    }
}

/// Ce que la page de lecture sait d'elle-même : ses intertitres, l'endroit où l'on est.
@MainActor @Observable final class ReaderMate {
    fileprivate(set) var stops: [ReaderStop] = []
    fileprivate(set) var here = -1
    fileprivate(set) var short = false
    @ObservationIgnored var bar = CGSize(width: 300, height: 40)
    @ObservationIgnored fileprivate(set) weak var view: NSTextView? { didSet { Self.now = self } }
    /// La page de lecture ouverte, pour la version de contrôle.
    static weak var now: ReaderMate?
    func go(_ s: ReaderStop) {
        guard let v = view, let l = v.layoutManager, let c = v.textContainer, let scroll = v.enclosingScrollView else { return }
        let r = l.boundingRect(forGlyphRange: l.glyphRange(forCharacterRange: NSRange(location: s.id, length: 1), actualCharacterRange: nil), in: c)
        NSAnimationContext.runAnimationGroup { a in a.duration = 0.45; a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); scroll.contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: max(0, min(r.minY + v.textContainerOrigin.y - 74, v.frame.height - scroll.contentView.bounds.height)))) }
        scroll.reflectScrolledClipView(scroll.contentView)
    }
}

private extension NSAttributedString.Key { static let kept = NSAttributedString.Key("mind.kept"), dress = NSAttributedString.Key("mind.dress") }

private struct ReaderText: NSViewRepresentable {
    let card: Card, content: Corpus, notes: [String: String], size: Double, face: NoteFace, tone: ReaderTone, column: CGFloat, mate: ReaderMate
    @Binding var progress: Double
    @Binding var bubble: ReaderPick?
    var open: (URL) -> Void, key: (String) -> Bool, hush: (Bool) -> Void
    @Environment(\.colorScheme) private var scheme

    final class Column: NSTextView {
        var column: CGFloat = 640
        var strike: (String) -> Bool = { _ in false }, touch: (Int) -> Bool = { _ in false }
        /// L'image d'ouverture, bord à bord, qui défile avec le texte.
        var opening: CGImage?
        /// La grande lettre du premier paragraphe : sa place dans le texte, son dessin.
        var initial: (at: Int, letter: NSAttributedString, lines: Int)?
        private var spot: NSRect?
        var sky: CGFloat { opening.map { min(bounds.width * CGFloat($0.height) / CGFloat($0.width), max(250, bounds.width * 0.5), 460) } ?? 0 }
        private var top: CGFloat { opening == nil ? 78 : sky + 40 }
        // Sans cela, la marge haute disparaît tant que la hauteur n'est pas recalculée.
        override var textContainerOrigin: NSPoint { NSPoint(x: textContainerInset.width, y: top) }
        override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); fit() }
        func fit() {
            let side = max(34, (bounds.width - column) / 2), h = (top + 78) / 2
            if abs(textContainerInset.width - side) > 0.5 || abs(textContainerInset.height - h) > 0.5 { let narrow = abs(textContainerInset.width - side) > 0.5; textContainerInset = NSSize(width: side, height: h); if narrow { settle() } }
        }
        /// Le texte s'écarte pour laisser la place à la lettrine.
        func settle() {
            guard let c = textContainer, let l = layoutManager else { return }
            c.exclusionPaths = []; spot = nil
            guard let initial, initial.at < (string as NSString).length else { return }
            let g = l.glyphIndexForCharacter(at: initial.at); l.ensureLayout(forGlyphRange: NSRange(location: 0, length: g + 1))
            let line = l.lineFragmentUsedRect(forGlyphAt: g, effectiveRange: nil), size = initial.letter.size(), step = l.lineFragmentRect(forGlyphAt: g, effectiveRange: nil).height
            guard c.size.width > 380 else { return }
            let r = NSRect(x: 0, y: line.minY, width: size.width + 14, height: step * CGFloat(initial.lines) - 6)
            c.exclusionPaths = [NSBezierPath(rect: r)]; spot = r
        }
        /// Le trait d'une citation et le fond d'un bloc de code, dessinés sous le texte.
        override func drawBackground(in rect: NSRect) {
            super.drawBackground(in: rect)
            if let i = opening, rect.minY < sky, let g = NSGraphicsContext.current?.cgContext {
                let box = NSRect(x: 0, y: 0, width: bounds.width, height: sky), k = max(box.width / CGFloat(i.width), box.height / CGFloat(i.height)), w = CGFloat(i.width) * k, h = CGFloat(i.height) * k
                g.saveGState(); g.clip(to: box); g.interpolationQuality = .high; g.translateBy(x: 0, y: box.midY); g.scaleBy(x: 1, y: -1); g.draw(i, in: CGRect(x: (box.width - w) / 2, y: -h / 2, width: w, height: h)); g.restoreGState()
            }
            if let spot, let initial { let s = initial.letter.size(); initial.letter.draw(at: NSPoint(x: textContainerOrigin.x + 5, y: textContainerOrigin.y + spot.midY - s.height / 2 + 1)) }
            guard let l = layoutManager, let c = textContainer, let s = textStorage, s.length > 0 else { return }
            let o = textContainerOrigin, seen = l.characterRange(forGlyphRange: l.glyphRange(forBoundingRect: rect.offsetBy(dx: -o.x, dy: -o.y), in: c), actualGlyphRange: nil)
            s.enumerateAttribute(.dress, in: seen) { v, r, _ in
                guard let v = v as? NSColor else { return }
                var whole = NSRange(); _ = s.attribute(.dress, at: r.location, longestEffectiveRange: &whole, in: NSRange(location: 0, length: s.length))
                let b = l.boundingRect(forGlyphRange: l.glyphRange(forCharacterRange: NSRange(location: whole.location, length: max(1, whole.length - 1)), actualCharacterRange: nil), in: c).offsetBy(dx: o.x, dy: o.y)
                v.setFill()
                if v.alphaComponent > 0.5 { NSBezierPath(roundedRect: NSRect(x: o.x + 5, y: b.minY + 2, width: 2.5, height: b.height - 4), xRadius: 1.2, yRadius: 1.2).fill() }
                else { NSBezierPath(roundedRect: NSRect(x: o.x + 5, y: b.minY - 12, width: c.size.width - 10, height: b.height + 24), xRadius: 10, yRadius: 10).fill() }
            }
        }
        override func keyDown(with e: NSEvent) {
            if e.modifierFlags.intersection([.command, .control, .option]).isEmpty, let k = e.charactersIgnoringModifiers?.lowercased() {
                if strike(k) { return }
                if k == " " { e.modifierFlags.contains(.shift) ? pageUp(nil) : pageDown(nil); return }
            }
            super.keyDown(with: e)
        }
        override func mouseDown(with e: NSEvent) {
            if e.clickCount == 1, !e.modifierFlags.contains(.shift) {
                let p = convert(e.locationInWindow, from: nil), i = characterIndexForInsertion(at: p)
                if i < (string as NSString).length, textStorage?.attribute(.link, at: i, effectiveRange: nil) == nil, touch(i) { return }
            }
            super.mouseDown(with: e)
        }
    }
    func makeCoordinator() -> Mate { Mate(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = Scroll(); scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.automaticallyAdjustsContentInsets = false
        let v = Column(usingTextLayoutManager: false); v.isEditable = false; v.isSelectable = true; v.drawsBackground = false; v.isVerticallyResizable = true; v.autoresizingMask = [.width]; v.minSize = .zero; v.maxSize = NSSize(width: 1e7, height: 1e7); v.textContainer?.widthTracksTextView = true
        v.delegate = context.coordinator; v.linkTextAttributes = [.cursor: NSCursor.pointingHand]; v.displaysLinkToolTips = true
        v.selectedTextAttributes = [.backgroundColor: NSColor(Color.flame).withAlphaComponent(0.22)]
        scroll.documentView = v; scroll.contentView.postsBoundsChangedNotifications = true; mate.view = v
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Mate.scrolled(_:)), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        // La page répond au clavier dès qu'elle est ouverte.
        DispatchQueue.main.async { if column > 640 { v.window?.makeFirstResponder(v) } }
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let mate = context.coordinator; mate.parent = self
        guard let v = scroll.documentView as? Column else { return }
        v.strike = key; v.touch = { [weak mate, weak v] i in guard let v else { return false }; return mate?.touch(v, i) ?? false }
        var h = Hasher(); h.combine(card.id); h.combine(size); h.combine(face); h.combine(tone); h.combine(column); h.combine(scheme); h.combine(content.marks); h.combine(notes); h.combine(content.blocks.count); h.combine(content.plain.count); h.combine(content.blocks.first?.text)
        let key = h.finalize()
        guard key != mate.key else { return }
        let first = mate.key == 0 || mate.card != card.id, keep = first ? card.progress : mate.fraction(scroll)
        mate.key = key; mate.card = card.id; v.column = column; v.setFrameSize(v.frame.size)
        let (text, stops, head) = compose(); v.opening = head.image; v.initial = head.letter
        v.textStorage?.setAttributedString(text); v.fit(); v.settle(); v.needsDisplay = true
        DispatchQueue.main.async { if self.mate.stops != stops { self.mate.stops = stops }; mate.jump(scroll, keep) }
        // La première mise en page se termine parfois après coup.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { if mate.key == key { mate.jump(scroll, keep) } }
    }
    private typealias Head = (image: CGImage?, letter: (at: Int, letter: NSAttributedString, lines: Int)?)
    /// Une encyclopédie commence par sa fiche ; l'article commence par son texte. La fiche attend la fin de l'introduction. Un sommaire vide disparaît.
    private static func order(_ list: [Block]) -> [Block] {
        func row(_ b: Block) -> Bool { b.form == .paragraph && (b.level ?? 0) < 0 }
        func said(_ b: Block) -> Bool { b.form == .paragraph && !row(b) && b.text.count > 80 }
        var out = list
        if let start = out.firstIndex(where: said), start < 60, out[..<start].filter(row).count > 2 {
            let sheet = out[..<start].filter { row($0) || $0.form == .image || $0.form == .paragraph }, end = out[start...].firstIndex { $0.form == .heading } ?? min(out.count, start + 2)
            out = Array(out[..<start].filter { $0.form == .heading } + out[start..<end] + sheet + out[end...])
        }
        return out.enumerated().filter { i, b in !(b.form == .heading && i + 1 < out.count && out[i + 1].form == .heading && b.text.folded.range(of: "table of contents|^sommaire$|^contents$|table des matieres|on this page|sur cette page", options: .regularExpression) != nil) }.map(\.element)
    }
    private func compose() -> (NSAttributedString, [ReaderStop], Head) {
        let out = NSMutableAttributedString(), ink = tone.ink, soft = ink.withAlphaComponent(0.6), flame = NSColor(Color.flame), night = tone == .night
        var stops: [ReaderStop] = []
        func style(_ line: CGFloat, _ after: CGFloat, _ before: CGFloat = 0, _ indent: CGFloat = 0, hang: CGFloat = 0) -> NSMutableParagraphStyle { let p = NSMutableParagraphStyle(); p.lineSpacing = line; p.paragraphSpacing = after; p.paragraphSpacingBefore = before; p.headIndent = indent + hang; p.firstLineHeadIndent = indent; p.hyphenationFactor = 0.4; if hang > 0 { p.tabStops = [NSTextTab(textAlignment: .left, location: indent + hang)] }; return p }
        func add(_ s: String, _ font: NSFont, _ color: NSColor, _ p: NSParagraphStyle) { out.append(NSAttributedString(string: s + "\n", attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])) }
        /// Le texte d'un bloc avec ses habits.
        func put(_ b: Block, _ font: NSFont, _ color: NSColor, _ p: NSParagraphStyle, lead: String = "") {
            let at = out.length + lead.utf16.count; add(lead + b.text, font, color, p)
            for s in b.spans ?? [] where s.at + s.n <= b.text.utf16.count {
                let r = NSRange(location: at + s.at, length: s.n)
                func trait(_ t: NSFontTraitMask) { out.enumerateAttribute(.font, in: r) { f, q, _ in if let f = f as? NSFont { out.addAttribute(.font, value: NSFontManager.shared.convert(f, toHaveTrait: t), range: q) } } }
                switch s.s {
                case "b": trait(.boldFontMask)
                case "i": trait(.italicFontMask)
                case "c": out.addAttributes([.font: NoteFace.mono.ns(font.pointSize * 0.84), .backgroundColor: ink.withAlphaComponent(0.07)], range: r)
                case "u": out.addAttributes([.font: NSFont(descriptor: font.fontDescriptor, size: font.pointSize * 0.7) ?? font, .baselineOffset: font.pointSize * 0.34], range: r)
                case "d": out.addAttributes([.font: NSFont(descriptor: font.fontDescriptor, size: font.pointSize * 0.7) ?? font, .baselineOffset: -font.pointSize * 0.14], range: r)
                case "m": out.addAttribute(.backgroundColor, value: ink.withAlphaComponent(0.1), range: r)
                // Un lien se devine à son trait, sans arrêter la lecture.
                default: if let u = URL(string: s.s) { out.addAttributes([.link: u, .underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: flame.withAlphaComponent(0.75)], range: r) }
                }
            }
        }
        func picture(_ file: String, _ said: Bool = false) {
            guard let image = Eye.thumbnail(Store.locate(file, ImageBank.shared.media), 1500) else { return }
            let a = NSTextAttachment(), k = min(1, column / (CGFloat(image.width) / 2)), ratio = CGFloat(image.height) / CGFloat(image.width)
            var w = image.width > 700 ? column - 10 : CGFloat(image.width) / 2 * k; w = min(w, 760 / ratio)
            let small = NSImage(cgImage: image, size: NSSize(width: w, height: w * ratio))
            a.image = NSImage(size: small.size, flipped: false) { r in NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8).addClip(); small.draw(in: r); return true }
            let p = style(0, said ? size * 0.35 : size * 1.1, size * 0.5); if w < column - 20 { p.alignment = .center }
            let m = NSMutableAttributedString(attachment: a); m.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: m.length)); m.append(NSAttributedString(string: "\n")); out.append(m)
        }
        var blocks = Self.order(content.blocks.isEmpty ? content.plain.components(separatedBy: "\n").map { Block(text: $0) } : content.blocks), head: Head = (nil, nil)
        // Une belle image ouvre l'article bord à bord. Trop petite ou trop haute, elle reste dans le texte.
        func large(_ file: String) -> CGImage? { guard !file.isEmpty, let i = Eye.thumbnail(Store.locate(file, ImageBank.shared.media), 2200), i.width >= 760, Double(i.width) > Double(i.height) * 1.2 else { return nil }; return i }
        var credit = ""
        if card.kind == .article {
            let i = blocks.prefix(4).firstIndex { $0.form == .image }
            if let i, let own = large(blocks[i].file) { head.image = own; credit = blocks[i].text.clean; blocks.remove(at: i) }
            else if let own = large(card.cover) {
                head.image = own
                // La même, plus petite, n'a pas à se répéter juste après.
                if let i, let small = Eye.thumbnail(Store.locate(blocks[i].file, ImageBank.shared.media), 200), abs(Double(small.width) / Double(small.height) - Double(own.width) / Double(own.height)) < 0.03 { credit = blocks[i].text.clean; blocks.remove(at: i) }
            }
        }
        if !credit.isEmpty { let p = style(1, size * 0.9); p.alignment = .right; add(credit.clipped(160), NoteFace.round.ns(size * 0.62), soft, p) }
        // L'enseigne au-dessus, le titre, le chapeau, puis qui l'a écrit et quand.
        let source = card.facts["Source"] ?? card.domain
        if card.kind == .article, !source.isEmpty {
            let p = style(0, size * 0.55)
            if let i = Badge.image(card) { let a = NSTextAttachment(), side = size * 0.95; a.image = NSImage(cgImage: i, size: NSSize(width: side, height: side)); a.bounds = CGRect(x: 0, y: -side * 0.17, width: side, height: side); let m = NSMutableAttributedString(attachment: a); m.append(NSAttributedString(string: "  ")); m.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: m.length)); out.append(m) }
            add(source, NoteFace.round.ns(size * 0.74, .semibold), flame, p)
        }
        add(card.name, NoteFace.serif.ns(size * 2.1, .semibold), ink, { let p = style(1, size * 0.6); p.hyphenationFactor = 0; p.lineHeightMultiple = 0.96; return p }())
        let first = blocks.first { $0.form == .paragraph && ($0.level ?? 0) >= 0 && !$0.text.clean.isEmpty }?.text.folded ?? "", lead = card.kind == .article ? card.lead : ""
        if !lead.isEmpty, !first.hasPrefix(lead.folded.prefix(40).description), !lead.hasSuffix("…") { add(lead, NSFontManager.shared.convert(NoteFace.serif.ns(size * 1.16), toHaveTrait: .italicFontMask), ink.withAlphaComponent(0.72), style(size * 0.28, size * 0.8)) }
        let line = [card.author, card.kind == .article || source.folded == card.author.folded ? "" : source, card.facts["Publié"] ?? "", card.kind == .site ? card.facts["Pages gardées"].map { "\($0) page\($0 == "1" ? "" : "s")" } ?? "" : "", card.facts["Lecture"] ?? ""].filter { !$0.isEmpty }.joined(separator: "  ·  ")
        if !line.isEmpty { add(line, NoteFace.round.ns(size * 0.72, .medium), soft, style(2, size * 1.6)) }
        if head.image == nil, !card.cover.isEmpty, !blocks.prefix(4).contains(where: { $0.form == .image }), card.kind == .article { picture(card.cover) }
        let base = face.ns(size)
        var number: [Int: Int] = [:], grid: NSTextTable?, row = 0
        var begun = false
        let long = blocks.reduce(0) { $0 + ($1.form == .paragraph ? $1.text.count : 0) }
        let top = max(2, blocks.compactMap { $0.form == .heading ? $0.level : nil }.min() ?? 2)
        for (i, b) in blocks.enumerated() where !b.text.clean.isEmpty || b.form == .image {
            let depth = max(0, b.level ?? 0), step = size * 1.5
            if b.form != .number { number[depth] = b.form == .bullet ? number[depth] : nil; if b.form != .bullet { number = [:] } }
            // Une rangée de tableau : une case par colonne, un filet dessous.
            if b.form == .paragraph, let n = b.level, n < 0 {
                if grid == nil { let g = NSTextTable(); g.numberOfColumns = -n; g.layoutAlgorithm = .automaticLayoutAlgorithm; g.setContentWidth(100, type: .percentageValueType); g.collapsesBorders = true; grid = g; row = 0 }
                var at = 0; let start = out.length; put(Block(text: b.text, spans: b.spans), face.ns(size * 0.82), ink, style(2, 0))
                for (c, cell) in b.text.components(separatedBy: "\t").enumerated() {
                    let block = NSTextTableBlock(table: grid!, startingRow: row, rowSpan: 1, startingColumn: min(c, -n - 1), columnSpan: 1), p = style(2, 0); p.hyphenationFactor = 0
                    block.setWidth(1, type: .absoluteValueType, for: .border, edge: .maxY); block.setBorderColor(ink.withAlphaComponent(0.14)); for e in [NSRectEdge.minX, .maxX, .minY] { block.setWidth(0, type: .absoluteValueType, for: .border, edge: e) }
                    for e in [NSRectEdge.minY, .maxY] { block.setWidth(6, type: .absoluteValueType, for: .padding, edge: e) }; block.setWidth(12, type: .absoluteValueType, for: .padding, edge: .maxX)
                    p.textBlocks = [block]; let n = cell.utf16.count, r = NSRange(location: start + at, length: n + 1); at += n + 1
                    if c < b.text.components(separatedBy: "\t").count - 1 { out.replaceCharacters(in: NSRange(location: NSMaxRange(r) - 1, length: 1), with: "\n") }
                    out.addAttribute(.paragraphStyle, value: p, range: r)
                }
                row += 1
                if i + 1 >= blocks.count || (blocks[i + 1].level ?? 0) >= 0 || blocks[i + 1].form != .paragraph { grid = nil; add("", face.ns(size * 0.5), ink, style(0, size * 0.4)) }
                continue
            }
            switch b.form {
            case .paragraph:
                let at = out.length; put(b, base, ink, style(size * 0.46, size * 0.95))
                // Un long texte s'ouvre sur une lettrine, comme un livre.
                if card.kind == .article, !begun, stops.isEmpty, b.text.count > 180, long > 2400, let c = b.text.first, c.isLetter, c.isUppercase, !(b.spans ?? []).contains(where: { $0.at == 0 && $0.s != "b" }) {
                    let n = String(c).utf16.count, r = NSRange(location: at, length: n), letter = NSAttributedString(string: String(c), attributes: [.font: NoteFace.serif.ns(size * 4.15, .medium), .foregroundColor: flame])
                    out.addAttributes([.font: NSFont.systemFont(ofSize: 0.1), .foregroundColor: NSColor.clear], range: r); head.letter = (at + n, letter, 3)
                }
                begun = true
            case .heading:
                let rank = max(0, (b.level ?? top) - top)
                stops.append(ReaderStop(id: out.length, title: b.text.replacingOccurrences(of: "\u{2028}", with: " "), level: 2 + rank))
                put(b, NoteFace.serif.ns(size * [1.42, 1.18, 1.04][min(2, rank)], .semibold), ink, style(3, size * 0.5, size * [1.1, 0.8, 0.6][min(2, rank)]))
            case .quote:
                let p = style(size * 0.42, size * 1.05, 0, size * 1.2), at = out.length
                put(b, NSFontManager.shared.convert(NoteFace.serif.ns(size * 1.06), toHaveTrait: .italicFontMask), ink.withAlphaComponent(0.78), p); out.addAttribute(.dress, value: flame, range: NSRange(location: at, length: out.length - at))
            case .bullet, .number:
                if b.form == .number { number[depth, default: 0] += 1; number = number.filter { $0.key <= depth } }
                let last = !blocks.dropFirst(i + 1).prefix(1).contains { [.bullet, .number].contains($0.form) }, mark = b.form == .number ? "\(number[depth]!)." : depth % 2 == 0 ? "•" : "◦"
                let at = out.length; put(b, base, ink, style(size * 0.4, last ? size * 0.95 : size * 0.42, 0, CGFloat(depth) * step, hang: step), lead: mark + "\t")
                out.addAttribute(.foregroundColor, value: b.form == .number ? soft : flame, range: NSRange(location: at, length: mark.utf16.count))
            case .code:
                let at = out.length
                for (k, l) in b.text.components(separatedBy: "\n").enumerated() { let last = k == b.text.components(separatedBy: "\n").count - 1, p = style(4, last ? size * 1.9 : 4, k == 0 ? size * 0.7 : 0, size * 0.85); p.hyphenationFactor = 0; p.tailIndent = -size * 0.85; add(l, NoteFace.mono.ns(size * 0.76), ink, p) }
                out.addAttribute(.dress, value: ink.withAlphaComponent(0.05), range: NSRange(location: at, length: out.length - at))
            case .image: picture(b.file, !b.text.clean.isEmpty); if !b.text.clean.isEmpty { add(b.text, NoteFace.round.ns(size * 0.7), soft, { let p = style(2, size * 1.2); p.alignment = .center; return p }()) }
            }
        }
        // Les marques sont retrouvées par leur texte, ligne à ligne si le passage couvre plusieurs paragraphes.
        let ns = out.string as NSString
        for m in content.marks { for piece in m.components(separatedBy: "\n") where !piece.clean.isEmpty {
            let r = ns.range(of: piece); guard r.location != NSNotFound else { continue }
            out.addAttributes([.backgroundColor: NSColor(Color(hex: "#F9C846")).withAlphaComponent(night ? 0.35 : 0.5), .kept: m, .cursor: NSCursor.pointingHand], range: r)
            if let n = notes[m] { out.addAttributes([.toolTip: n, .underlineStyle: NSUnderlineStyle.patternDot.union(.thick).rawValue, .underlineColor: flame], range: r) }
        } }
        return (out, stops, head)
    }
    @MainActor final class Mate: NSObject, NSTextViewDelegate {
        var parent: ReaderText, key = 0, card = "", quiet = Date.distantPast, turn: CGFloat = 0
        init(_ p: ReaderText) { parent = p }
        func fraction(_ s: NSScrollView) -> Double { let h = (s.documentView?.frame.height ?? 0) - s.contentView.bounds.height; return h > 1 ? min(1, max(0, s.contentView.bounds.minY / h)) : 0 }
        func jump(_ s: NSScrollView, _ f: Double) {
            guard let v = s.documentView as? NSTextView, let c = v.textContainer else { return }
            quiet = Date().addingTimeInterval(0.35); v.layoutManager?.ensureLayout(for: c); v.sizeToFit(); let h = v.frame.height - s.contentView.bounds.height
            if parent.mate.short != (h < 40) { parent.mate.short = h < 40 }
            if f > 0.01, f < 0.97, h > 0 { s.contentView.scroll(to: NSPoint(x: 0, y: h * f)); s.reflectScrolledClipView(s.contentView) } else { s.contentView.scroll(to: .zero) }
        }
        @objc func scrolled(_ n: Notification) {
            guard Date() > quiet, let clip = n.object as? NSClipView, let s = clip.superview as? NSScrollView else { return }
            // Descendre efface les commandes, remonter les ramène.
            let y = clip.bounds.minY; if y < 60 { turn = y; parent.hush(false) } else if y > turn + 36 { turn = y; parent.hush(true) } else if y < turn - 24 { turn = y; parent.hush(false) }
            let f = fraction(s); if abs(f - parent.progress) > 0.002 { DispatchQueue.main.async { self.parent.progress = f; if self.parent.bubble != nil { self.parent.bubble = nil } } }
            if let v = s.documentView as? NSTextView, !parent.mate.stops.isEmpty, let l = v.layoutManager, let c = v.textContainer {
                let i = l.characterIndexForGlyph(at: l.glyphIndex(for: NSPoint(x: 4, y: clip.bounds.minY + 100 - v.textContainerOrigin.y), in: c)), now = parent.mate.stops.last { $0.id <= i }?.id ?? -1
                if now != parent.mate.here { parent.mate.here = now }
            }
        }
        private func box(_ v: NSTextView, _ r: NSRange) -> CGRect? {
            guard let s = v.enclosingScrollView, let l = v.layoutManager, let c = v.textContainer else { return nil }
            return l.boundingRect(forGlyphRange: l.glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: c).offsetBy(dx: v.textContainerOrigin.x, dy: v.textContainerOrigin.y - s.contentView.bounds.minY)
        }
        /// Un clic sur un passage gardé le désigne en entier.
        func touch(_ v: NSTextView, _ i: Int) -> Bool {
            var r = NSRange(); guard let text = v.textStorage?.attribute(.kept, at: i, longestEffectiveRange: &r, in: NSRange(location: 0, length: v.textStorage!.length)) as? String, let b = box(v, r) else { return false }
            v.setSelectedRange(NSRange(location: i, length: 0)); DispatchQueue.main.async { self.parent.bubble = ReaderPick(rect: b, text: text, kept: true) }
            return true
        }
        func textView(_ v: NSTextView, clickedOnLink link: Any, at i: Int) -> Bool { if let u = link as? URL { parent.open(u) }; return true }
        func textView(_ v: NSTextView, menu: NSMenu, for e: NSEvent, at i: Int) -> NSMenu? {
            guard i < v.textStorage?.length ?? 0, let u = v.textStorage?.attribute(.link, at: i, effectiveRange: nil) as? URL else { return menu }
            let item = NSMenuItem(title: "Garder ce lien dans Mind", action: #selector(keepLink(_:)), keyEquivalent: ""); item.target = self; item.representedObject = u; menu.insertItem(item, at: 0); menu.insertItem(.separator(), at: 1); return menu
        }
        @objc func keepLink(_ i: NSMenuItem) { if let u = i.representedObject as? URL { Delegate.model.keeper.keep(url: u) } }
        func textViewDidChangeSelection(_ n: Notification) {
            guard let v = n.object as? NSTextView else { return }
            let r = v.selectedRange(), text = (v.string as NSString).substring(with: r).clean
            DispatchQueue.main.async {
                if text.count < 3 { if self.parent.bubble != nil, self.parent.bubble?.kept != true || r.length > 0 { self.parent.bubble = nil }; return }
                if let b = self.box(v, r) { self.parent.bubble = ReaderPick(rect: b, text: text) }
            }
        }
    }
}
