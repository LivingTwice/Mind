import SwiftUI
import PDFKit

/// Ce que tout livre ouvert sait faire, qu'il soit recomposé (EPUB) ou déjà mis en page (PDF).
@MainActor protocol Tome: AnyObject {
    var id: String { get }
    var bubble: Folio.Bubble? { get set }
    var note: Folio.Note? { get set }
    var drawer: Folio.Drawer? { get set }
    var words: String { get set }
    var hits: [Volume.Hit] { get }
    var hunting: Bool { get }
    var contents: [Volume.Entry] { get }
    var entry: Volume.Entry? { get }
    var progress: Double { get }
    func turn(_ by: Int)
    func jump(_ part: Double)
    func back()
    func unselect()
    func open(_ e: Volume.Entry)
    func open(_ h: Volume.Hit)
    func open(passage: String)
    func paint(_ list: [String])
}
extension Folio: Tome {}

/// Un PDF ouvert : ses pages restent telles qu'elles ont été composées, le reste se comporte comme un livre.
@MainActor @Observable final class Paper: NSObject, Tome, PDFViewDelegate {
    let id: String
    private(set) var pages = 0
    private(set) var page = 0
    private(set) var ready = false
    private(set) var failed = false
    private(set) var contents: [Volume.Entry] = []
    private(set) var hits: [Volume.Hit] = []
    private(set) var hunting = false
    private(set) var trail: [Int] = []
    /// Largeur d'une page pour une hauteur de un.
    private(set) var shape = 0.72
    var bubble: Folio.Bubble?
    var note: Folio.Note?
    var drawer: Folio.Drawer?
    var words = "" { didSet { if words != oldValue { hunt() } } }

    @ObservationIgnored let view = Sheet()
    @ObservationIgnored private let store: Store
    @ObservationIgnored private var texts: [String] = []
    @ObservationIgnored private var marks: [(text: String, page: Int?)] = []
    /// Page de la phrase choisie, comptée à partir de un.
    @ObservationIgnored private(set) var chosen = 1
    @ObservationIgnored private var search: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var strides = 0
    @ObservationIgnored var calm = false
    @ObservationIgnored var turned: (() -> Void)?
    @ObservationIgnored var keepSelection: (() -> Void)?

    init(_ card: Card, _ store: Store) {
        id = card.id; self.store = store
        super.init()
        view.displayMode = .singlePage; view.displaysPageBreaks = true; view.pageBreakMargins = NSEdgeInsets(top: 5, left: 7, bottom: 9, right: 7)
        view.backgroundColor = .clear; view.wantsLayer = true; view.layerUsesCoreImageFilters = true; view.delegate = self
        view.turn = { [weak self] in self?.turn($0) }; view.keep = { [weak self] in self?.keepSelection?() }
        let file = store.file(card.media), part = card.progress, saved = store.db.pref("lieu." + id).flatMap { Int($0) }
        Task {
            // Un gros fichier se lit sur le côté ; la première page n'attend que lui.
            let box = await Task.detached(priority: .userInitiated) { Parcel(PDFDocument(url: file)) }.value
            guard let doc = box.doc, !doc.isLocked, doc.pageCount > 0 else { failed = true; return }
            pages = doc.pageCount
            if let b = doc.page(at: min(1, pages - 1)) { let r = b.bounds(for: .cropBox), side = b.rotation % 180 != 0; if r.width > 1, r.height > 1 { shape = side ? r.height / r.width : r.width / r.height } }
            view.document = doc; contents = Self.outline(doc)
            NotificationCenter.default.addObserver(self, selector: #selector(moved), name: .PDFViewPageChanged, object: view)
            NotificationCenter.default.addObserver(self, selector: #selector(chose), name: .PDFViewSelectionChanged, object: view)
            show(min(pages - 1, max(0, saved ?? Int(part * Double(pages)))), slide: 0); ready = true
            // Une seconde lecture du fichier, à part, pour chercher et pour la voix.
            texts = await Task.detached(priority: .utility) { () -> [String] in guard let d = PDFDocument(url: file) else { return [] }; return (0..<d.pageCount).map { i in autoreleasepool { d.page(at: i)?.string ?? "" } } }.value
            if words.clean.count > 1 { hunt() }
        }
    }
    /// Un document ne change de main qu'une fois, entre sa lecture et la page.
    private struct Parcel: @unchecked Sendable { let doc: PDFDocument?; init(_ d: PDFDocument?) { doc = d } }

    private static func outline(_ doc: PDFDocument) -> [Volume.Entry] {
        var out: [Volume.Entry] = []
        func walk(_ o: PDFOutline, _ depth: Int) {
            for i in 0..<o.numberOfChildren {
                guard out.count < 2000, depth < 6, let c = o.child(at: i) else { continue }
                let at = (c.destination ?? (c.action as? PDFActionGoTo)?.destination)?.page.map { doc.index(for: $0) }
                if let at, at != NSNotFound, let t = c.label?.clean, !t.isEmpty { out.append(Volume.Entry(id: out.count, title: t, path: String(at), anchor: "", depth: depth)) }
                walk(c, depth + 1)
            }
        }
        if let root = doc.outlineRoot { walk(root, 0) }
        return out
    }

    // MARK: Où l'on en est

    private var double: Bool { view.displayMode == .twoUp }
    /// La dernière page visible : c'est elle que l'on a atteinte.
    private var last: Int { min(pages - 1, (visible.max() ?? page)) }
    private var visible: [Int] { guard let d = view.document else { return [] }; return view.visiblePages.map { d.index(for: $0) }.filter { $0 != NSNotFound } }
    var progress: Double { pages < 2 ? (ready ? 1 : 0) : Double(min(pages - 1, page + (spread && page < pages - 1 ? 1 : 0))) / Double(pages - 1) }
    private(set) var spread = false
    var entry: Volume.Entry? { let shown = page + (spread ? 1 : 0); return contents.last { (Int($0.path) ?? .max) <= shown } }
    var strayed: Bool { !trail.isEmpty }
    /// Signes restants, pour estimer le temps.
    var left: Int? { texts.isEmpty ? nil : texts.dropFirst(page).reduce(0) { $0 + $1.count } }

    // MARK: Se déplacer

    private func show(_ i: Int, slide: Int) {
        guard let p = view.document?.page(at: i) else { return }
        bubble = nil; note = nil
        if slide != 0, !calm {
            let t = CATransition(); t.type = .push; t.subtype = slide > 0 ? .fromRight : .fromLeft; t.duration = 0.3; t.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1); view.layer?.add(t, forKey: "page")
        }
        view.go(to: p); settle()
    }
    func turn(_ by: Int) {
        guard ready else { return }
        let step = spread ? 2 : 1, first = spread && page > 0 ? (page - 1) / 2 * 2 + 1 : page, to = by > 0 ? (spread && page == 0 ? 1 : first + step) : max(0, first - step)
        guard to < pages, to != page else { return }
        strides += 1; if strides > 5 { trail = [] }
        show(to, slide: by)
    }
    func jump(_ part: Double) { remember(); show(min(pages - 1, max(0, Int((part * Double(pages - 1)).rounded()))), slide: 0) }
    func back() { guard let p = trail.popLast() else { return }; show(p, slide: 0) }
    func open(_ e: Volume.Entry) { if let i = Int(e.path) { remember(); show(i, slide: 0) } }
    func open(_ h: Volume.Hit) {
        remember(); show(h.page, slide: 0)
        guard let p = view.document?.page(at: h.page), texts.indices.contains(h.page) else { return }
        let s = p.selection(for: NSRange(location: h.place, length: h.span))
        quiet = true; if let s { view.setCurrentSelection(s, animate: !calm) }; quiet = false
    }
    func open(passage: String) {
        if let p = marks.first(where: { $0.text == passage })?.page { remember(); show(min(pages, p) - 1, slide: 0); return }
        let first = Self.bare(passage).text, key = String(first.prefix(40))
        guard !key.isEmpty, let i = texts.firstIndex(where: { Self.bare($0).text.contains(first) }) ?? texts.firstIndex(where: { Self.bare($0).text.contains(key) }) else { return }
        remember(); show(i, slide: 0)
    }
    private func remember() { strides = 0; if trail.last != page { trail.append(page); if trail.count > 30 { trail.removeFirst() } } }
    @objc private func moved() { settle() }
    private func settle() {
        guard let d = view.document, let p = view.currentPage else { return }
        let i = d.index(for: p); guard i != NSNotFound else { return }
        let changed = i != page; if changed { page = i; bubble = nil }
        annotate()
        if changed { saving?.cancel(); saving = Task { try? await Task.sleep(for: .milliseconds(700)); if !Task.isCancelled { keepPlace() } }; turned?() }
    }
    func keepPlace() {
        saving?.cancel(); guard ready else { return }
        store.mark("\(page)", in: id)
        let p = progress
        if let c = store[id], abs(c.progress - p) > 0.002 { store.update(id) { $0.progress = p; if p > 0.995, !$0.done { $0.done = true; $0.wanted = false } } }
    }

    // MARK: Chercher et garder

    private func hunt() {
        search?.cancel(); let q = words.clean, texts = texts
        guard q.count > 1 else { hits = []; hunting = false; return }
        hunting = true; guard !texts.isEmpty else { return }
        search = Task {
            try? await Task.sleep(for: .milliseconds(180)); guard !Task.isCancelled else { return }
            let found = await Task.detached(priority: .userInitiated) { Volume.hits(texts.enumerated().map { ($0.offset, $0.element) }, q) }.value
            guard !Task.isCancelled else { return }
            hits = found; hunting = false
        }
    }
    @ObservationIgnored private var quiet = false
    @objc private func chose() {
        guard !quiet else { return }
        guard let s = view.currentSelection, let raw = s.string?.clean, raw.count > 1, let p = s.pages.first else { if bubble != nil { bubble = nil }; return }
        let r = view.convert(s.bounds(for: p), from: p), text = Self.flowing(raw)
        bubble = Folio.Bubble(text: text, at: CGPoint(x: r.midX, y: view.isFlipped ? r.minY : view.bounds.height - r.maxY), kept: marks.contains { $0.text == text }); chosen = (view.document?.index(for: p) ?? page) + 1
    }
    func unselect() { bubble = nil; quiet = true; view.clearSelection(); quiet = false }
    func paint(_ list: [String]) {
        let numbers = Dictionary(store.alive.filter { $0.kind == .highlight && $0.links.contains(id) }.map { ($0.text, $0.facts["Page"].flatMap { Int($0) }) }) { a, _ in a }
        marks = list.map { ($0, numbers[$0] ?? nil) }; drawn = []; for i in 0..<pages { if let p = view.document?.page(at: i), lit.contains(i) { for a in p.annotations where a.userName == "mind" { p.removeAnnotation(a) } } }; lit = []; annotate() }
    @ObservationIgnored private var drawn: Set<Int> = []
    @ObservationIgnored private var lit: Set<Int> = []
    /// Les passages gardés ne se cherchent que sur les pages que l'on regarde : un pavé de mille pages s'ouvre aussi vite qu'un feuillet.
    private func annotate() {
        guard !marks.isEmpty, let d = view.document else { return }
        for i in visible where !drawn.contains(i) {
            drawn.insert(i); guard let p = d.page(at: i), let s = p.string else { continue }
            let here = Self.bare(s)
            for m in marks where m.page == nil || m.page == i + 1 || m.page == i {
                let want = Self.bare(m.text).text; guard want.count > 1 else { continue }
                var r = here.text.range(of: want).map { ($0.lowerBound, $0.upperBound) }
                if r != nil, let q = m.page, q != i + 1 { continue }
                // Un passage à cheval sur deux pages : sa fin ou son début suffisent à le reconnaître.
                if r == nil, want.count > 60 {
                    if let a = here.text.range(of: String(want.prefix(28))) { let tail = String(here.text[a.lowerBound...]); if want.hasPrefix(String(tail.prefix(want.count).dropLast(min(12, tail.count / 4)))) { r = (a.lowerBound, here.text.endIndex) } }
                    else if let b = here.text.range(of: String(want.suffix(28))), want.hasSuffix(String(here.text[..<b.upperBound].suffix(want.count).dropFirst(12))) { r = (here.text.startIndex, b.upperBound) }
                }
                guard let r else { continue }
                let a = here.text.distance(from: here.text.startIndex, to: r.0), b = here.text.distance(from: here.text.startIndex, to: r.1) - 1
                guard here.places.indices.contains(a), here.places.indices.contains(b), let sel = p.selection(for: NSRange(location: here.places[a], length: here.places[b] - here.places[a] + 1)) else { continue }
                for line in sel.selectionsByLine() { let note = PDFAnnotation(bounds: line.bounds(for: p), forType: .highlight, withProperties: nil); note.color = NSColor(Color(hex: "#F9C846")).withAlphaComponent(0.55); note.userName = "mind"; p.addAnnotation(note) }
                lit.insert(i)
            }
        }
    }
    /// Le texte sans blancs ni césures, et la place de chaque signe dans l'original : un PDF coupe ses lignes n'importe où.
    private nonisolated static func bare(_ s: String) -> (text: String, places: [Int]) {
        var text = "", places: [Int] = [], at = 0
        for c in s { if !c.isWhitespace, c != "-", c != "\u{ad}" { text.append(c); places.append(at) }; at += c.utf16.count }
        return (text, places)
    }
    /// Une phrase se garde d'un trait, sans les retours de ligne de la page.
    private static func flowing(_ s: String) -> String { s.replacingOccurrences(of: "(?<=\\p{L})[-\u{ad}]\\s*\\n\\s*(?=\\p{Ll})", with: "", options: .regularExpression).replacingOccurrences(of: "\\s*\\n\\s*", with: " ", options: .regularExpression).clean }
    /// Ce que la voix lit : les pages ouvertes.
    func rest() async -> String {
        var wait = 0; while texts.isEmpty, wait < 40 { try? await Task.sleep(for: .milliseconds(100)); wait += 1 }
        return Self.flowing((spread ? [page, page + 1] : [page]).filter(texts.indices.contains).map { texts[$0] }.joined(separator: "\n"))
    }
    func aloud() -> Bool { guard last < pages - 1 else { return false }; turn(1); return true }

    // MARK: Apparence

    func dress(two: Bool, tone: ReaderTone, dark: Bool) {
        let mode: PDFDisplayMode = two && pages > 1 ? .twoUp : .singlePage
        if view.displayMode != mode || spread != (mode == .twoUp) { let at = view.currentPage; view.displaysAsBook = mode == .twoUp; view.displayMode = mode; spread = mode == .twoUp; if let at { view.go(to: at) }; settle() }
        view.autoScales = true
        // Teintée, la feuille se fond dans la pièce : ni cadre ni ombre autour d'elle.
        view.backgroundColor = tone == .paper ? .clear : .white; view.pageShadowsEnabled = tone == .paper
        view.contentFilters = tone.filters
    }
    /// Un document peut contenir des liens vers n'importe quoi : seuls ceux du web et du courrier s'ouvrent.
    nonisolated func pdfViewWillClick(onLink sender: PDFView, with url: URL) { if ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") { Task { @MainActor in NSWorkspace.shared.open(url) } } }

    /// La page elle-même. Deux doigts tournent la feuille ; agrandie, ils la déplacent.
    final class Sheet: PDFView {
        var turn: ((Int) -> Void)?, keep: (() -> Void)?
        private var pull: CGFloat = 0, spent = false, last = Date.distantPast
        private var close: Bool { scaleFactor > scaleFactorForSizeToFit * 1.04 }
        override func scrollWheel(with e: NSEvent) {
            if close || e.modifierFlags.contains(.command) { super.scrollWheel(with: e); return }
            if e.phase == .began { pull = 0; spent = false }
            guard e.momentumPhase.isEmpty else { return }
            let d = abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? e.scrollingDeltaX : e.scrollingDeltaY
            if e.phase.isEmpty { if abs(d) > 0.1, Date().timeIntervalSince(last) > 0.22 { last = Date(); turn?(d < 0 ? 1 : -1) }; return }
            pull += d; if !spent, abs(pull) > 46 { spent = true; turn?(pull < 0 ? 1 : -1) }
        }
        override func magnify(with e: NSEvent) { super.magnify(with: e); if e.phase == .ended, scaleFactor < scaleFactorForSizeToFit * 1.04 { autoScales = true } }
        override func menu(for event: NSEvent) -> NSMenu? {
            let m = NSMenu(); guard currentSelection?.string?.clean.isEmpty == false else { return nil }
            for (t, a) in [("Garder ce passage", #selector(keepIt)), ("Copier", #selector(copy(_:)))] { let i = NSMenuItem(title: t, action: a, keyEquivalent: ""); i.target = self; m.addItem(i) }
            return m
        }
        @objc private func keepIt() { keep?() }
    }
}
private extension ReaderTone {
    /// Sépia teinte le papier. Nuit retourne la page, puis l'adoucit : ni blanc ni noir purs.
    var filters: [CIFilter] {
        func tint(_ ground: (CGFloat, CGFloat, CGFloat), _ ink: (CGFloat, CGFloat, CGFloat)) -> CIFilter? {
            CIFilter(name: "CIColorMatrix", parameters: ["inputRVector": CIVector(x: ink.0 - ground.0, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: ink.1 - ground.1, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: ink.2 - ground.2, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1), "inputBiasVector": CIVector(x: ground.0, y: ground.1, z: ground.2, w: 0)])
        }
        switch self {
        case .paper: return []
        // Le blanc de la page devient exactement le fond de la lecture. Les calculs se font en couleurs perçues, pas en lumière.
        case .sepia: return [CIFilter(name: "CILinearToSRGBToneCurve"), tint((0.16, 0.12, 0.07), (246 / 255, 238 / 255, 221 / 255)), CIFilter(name: "CISRGBToneCurveToLinear")].compactMap { $0 }
        case .night: return [CIFilter(name: "CILinearToSRGBToneCurve"), CIFilter(name: "CIColorInvert"), CIFilter(name: "CIHueAdjust", parameters: ["inputAngle": Double.pi]), tint((14 / 255, 15 / 255, 18 / 255), (201 / 255, 203 / 255, 211 / 255)), CIFilter(name: "CISRGBToneCurveToLinear")].compactMap { $0 }
        }
    }
}

struct PaperReader: View {
    let card: Card
    @Environment(Model.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.calm) private var calm
    @AppStorage("readerTone") private var tone = ReaderTone.paper
    @State private var paper: Paper?
    var body: some View {
        GeometryReader { g in
            let lead: CGFloat = paper?.drawer == nil ? 0 : 346, room = CGSize(width: g.size.width - lead, height: g.size.height), h = room.height - 128, one = h * (paper?.shape ?? 0.72)
            let two = one * 2 <= room.width - 110, w = min(room.width - 110, two ? one * 2 + 30 : max(one, room.width * 0.62))
            ZStack(alignment: .topLeading) {
                if let p = paper {
                    if p.failed { Lost(card: card) }
                    else {
                        ZStack(alignment: .topLeading) {
                            Margins(room: room, width: w, ink: Color(nsColor: tone.ink)) { p.turn($0) }
                            PaperLeaf(view: p.view).frame(width: w, height: h).opacity(p.ready ? 1 : 0).animation(.easeOut(duration: 0.18), value: p.ready).offset(x: (room.width - w) / 2, y: 60)
                            if let b = p.bubble { PassageBar(tome: p, card: card, bubble: b, at: CGPoint(x: min(room.width - 170, max(170, (room.width - w) / 2 + b.at.x)), y: max(44, 60 + b.at.y - 30))) }
                            VStack(spacing: 0) {
                                Text(p.entry?.title ?? card.name).font(.voice(14)).italic().foregroundStyle(Color(nsColor: tone.ink).opacity(0.5)).lineLimit(1).frame(maxWidth: 380).padding(.top, 24).opacity(g.size.width > 1040 ? 1 : 0)
                                Spacer(); PaperRuler(paper: p).padding(.horizontal, max(70, (room.width - w) / 2 + 20)).padding(.bottom, 12)
                            }
                            .frame(width: room.width)
                        }
                        .frame(width: room.width, height: room.height, alignment: .topLeading).offset(x: lead)
                        if p.drawer != nil { DrawerView(folio: p).frame(width: 330, height: room.height - 92).padding(.leading, 18).padding(.top, 66).transition(.move(edge: .leading).combined(with: .opacity)) }
                    }
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            .onAppear {
                guard paper == nil else { return }
                let p = Paper(card, model.store); p.calm = calm; p.paint(model.store.passages(of: card.id)); paper = p; model.folio = p
                p.keepSelection = { [weak p] in if let p, let b = p.bubble { if b.kept { model.unhighlight(b.text, in: card) } else { model.highlight(b.text, in: card, page: p.chosen) }; p.unselect(); p.paint(model.store.passages(of: card.id)) } }
                Speaker.shared.source = { [weak p] in await p?.rest() ?? "" }; Speaker.shared.follow = { [weak p] in p?.aloud() ?? false }; p.turned = { if Speaker.shared.waiting { Speaker.shared.resume() } }
            }
            .onChange(of: Look(two: two, tone: tone, dark: scheme == .dark, ready: paper?.ready ?? false, width: w.rounded()), initial: true) { paper?.dress(two: two, tone: tone, dark: scheme == .dark) }
        }
        .animation(.settle, value: paper?.bubble).animation(.glide, value: paper?.drawer)
        .onDisappear { paper?.keepPlace(); Speaker.shared.stop(); Speaker.shared.source = nil; Speaker.shared.follow = nil; if let p = paper, model.folio === p { model.folio = nil } }
    }
    private struct Look: Equatable { var two: Bool, tone: ReaderTone, dark: Bool, ready: Bool, width: CGFloat }
}
private struct PaperLeaf: NSViewRepresentable {
    let view: PDFView
    func makeNSView(context: Context) -> PDFView { view }
    func updateNSView(_ v: PDFView, context: Context) {}
}
/// Les gestes offerts à une phrase choisie.
private struct PassageBar: View {
    let tome: Paper, card: Card, bubble: Folio.Bubble, at: CGPoint
    @Environment(Model.self) private var model
    @State private var translating = false
    var body: some View {
        HStack(spacing: 15) {
            Button { tome.keepSelection?() } label: { Label(bubble.kept ? "Retirer" : "Garder", systemImage: "highlighter").symbolVariant(bubble.kept ? .slash : .none) }.help(bubble.kept ? "Ne plus garder ce passage" : "Garder ce passage")
            Button { model.copy(bubble.text); tome.unselect() } label: { Image(systemName: "doc.on.doc") }.help("Copier")
            Button { translating = true } label: { Image(systemName: "translate") }.help("Traduire")
            Button { tome.words = bubble.text.split(separator: " ").count < 4 ? bubble.text : ""; tome.drawer = .search; tome.unselect() } label: { Image(systemName: "magnifyingglass") }.help("Chercher dans le document")
        }
        .buttonStyle(.icon).font(.label(13, .semibold)).foregroundStyle(Color.ink).padding(.horizontal, 17).padding(.vertical, 11).glassEffect(.regular, in: .capsule).fixedSize()
        .translationPresentation(isPresented: $translating, text: bubble.text)
        .position(at).transition(.scale(scale: 0.86, anchor: .bottom).combined(with: .opacity))
    }
}
private struct PaperRuler: View {
    let paper: Paper
    @AppStorage("readerTone") private var tone = ReaderTone.paper
    @State private var over: CGFloat?
    var body: some View {
        let ink = Color(nsColor: tone.ink), p = paper.progress
        VStack(spacing: 7) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(ink.opacity(0.1)).frame(height: over == nil ? 3 : 6)
                    Capsule().fill(Color.flame.opacity(0.85)).frame(width: max(3, g.size.width * p), height: over == nil ? 3 : 6)
                    if let x = over { Text("Page \(Int((x / g.size.width * Double(max(0, paper.pages - 1))).rounded()) + 1)").font(.label(11, .semibold)).monospacedDigit().foregroundStyle(Color.ink).padding(.horizontal, 9).padding(.vertical, 5).glassEffect(.regular, in: .capsule).fixedSize().position(x: x, y: -14) }
                }
                .frame(height: 14).contentShape(.rect)
                .onContinuousHover { h in withAnimation(.quick) { if case .active(let q) = h { over = min(g.size.width, max(0, q.x)) } else { over = nil } } }
                .gesture(SpatialTapGesture().onEnded { paper.jump($0.location.x / g.size.width) }).hand()
            }
            .frame(height: 14)
            HStack {
                if paper.strayed { Button { paper.back() } label: { Label("Revenir", systemImage: "arrow.uturn.backward").contentShape(.rect) }.buttonStyle(.word).foregroundStyle(Color.flame).transition(.opacity) }
                else { Text(paper.spread && paper.page > 0 && paper.page < paper.pages - 1 ? "Pages \(paper.page + 1) et \(paper.page + 2) sur \(paper.pages)" : "Page \(paper.page + 1) sur \(max(1, paper.pages))") }
                Spacer()
                if let l = paper.left, l > 1500 { Text("\(Int((p * 100).rounded())) %  ·  \(Ruler.time(l)) pour finir") } else { Text("\(Int((p * 100).rounded())) %") }
            }
            .font(.label(11.5)).monospacedDigit().foregroundStyle(ink.opacity(0.45)).lineLimit(1)
        }
        .animation(.glide, value: p).animation(.quick, value: paper.strayed)
    }
}
