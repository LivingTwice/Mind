import SwiftUI
import WebKit

/// Un livre ouvert : où l'on en est, ce que l'on y cherche, comment on tourne les pages.
@MainActor @Observable final class Folio: NSObject {
    struct Bubble: Equatable { var text: String, at: CGPoint, kept = false }
    struct Note: Equatable { var text: String, at: CGPoint }
    enum Drawer { case contents, passages, search }

    let id: String
    private(set) var volume: Volume?
    private(set) var failed = false
    private(set) var chapter = 0
    private(set) var page = 0
    private(set) var pages = 1
    /// La page est mise en forme et peut se montrer.
    private(set) var ready = false
    /// Table des matières, préparée avec le livre.
    private(set) var contents: [Volume.Entry] = []
    /// Nombre de signes de chaque page du livre, pour situer la lecture et estimer le temps restant.
    private var lengths: [Int] = []
    var bubble: Bubble?
    var note: Note?
    var drawer: Drawer?
    var marks: [String] = []
    /// Endroits quittés en suivant un lien, pour y revenir.
    private(set) var trail: [(chapter: Int, at: Int)] = []
    private(set) var hits: [Volume.Hit] = []
    private(set) var hunting = false
    var words = "" { didSet { if words != oldValue { hunt() } } }

    @ObservationIgnored let web: WKWebView
    @ObservationIgnored private let shelf = Shelf()
    @ObservationIgnored private var at = 0
    @ObservationIgnored private var target: [String: Any] = [:]
    @ObservationIgnored private var look: [String: Any] = [:]
    @ObservationIgnored private var loose: Set<Int> = []
    @ObservationIgnored private var search: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private let store: Store
    @ObservationIgnored var reading = false
    static let world = WKContentWorld.world(name: "mind")
    /// Le moteur de page met une seconde à naître : on le réveille dès qu'une fiche de livre s'ouvre.
    private static var spark: WKWebView?
    static func warm() { guard spark == nil else { return }; let v = WKWebView(frame: CGRect(x: 0, y: 0, width: 200, height: 200)); v.loadHTMLString("<p style='font-family:ui-serif'>Mind <i>Mind</i></p>", baseURL: nil); spark = v }

    init(_ card: Card, _ store: Store) {
        id = card.id; self.store = store
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent(); c.defaultWebpagePreferences.allowsContentJavaScript = false
        c.setURLSchemeHandler(shelf, forURLScheme: Shelf.scheme)
        if let u = Bundle.main.url(forResource: "book", withExtension: "js"), let js = try? String(contentsOf: u, encoding: .utf8) { c.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Self.world)) }
        web = Leaf(frame: .zero, configuration: c)
        super.init()
        web.setValue(false, forKey: "drawsBackground"); web.allowsMagnification = false; web.allowsBackForwardNavigationGestures = false
        web.navigationDelegate = self; (web as? Leaf)?.keep = { [weak self] in self?.keepSelection?() }
        c.userContentController.add(Relay(self), contentWorld: Self.world, name: "mind")
        let file = store.file(card.media), part = card.progress, saved = store.db.pref("lieu." + id)?.split(separator: "|").compactMap { Int($0) } ?? []
        Task {
            let v = await Task.detached(priority: .userInitiated) { () -> Volume? in let v = Volume(file); _ = v?.contents; return v }.value
            guard let v else { failed = true; return }
            shelf.volume = v; volume = v; contents = v.contents; if words.clean.count > 1 { hunt() }
            if saved.count == 2, v.spine.indices.contains(saved[0]) { go(saved[0], ["at": saved[1]]) } else { let (i, p) = Self.locate(part, v.weights); go(i, ["part": p]) }
            lengths = await Task.detached(priority: .utility) { v.spine.map { i in v.zip[i.path].map { Markup.blocks($0).reduce(0) { $0 + $1.text.count } } ?? 0 } }.value
        }
    }
    @ObservationIgnored var keepSelection: (() -> Void)?

    // MARK: Où l'on en est

    private static func locate(_ part: Double, _ weights: [Double]) -> (Int, Double) {
        var left = part
        for (i, w) in weights.enumerated() { if left < w || i == weights.count - 1 { return (i, min(1, left / max(w, 1e-9))) }; left -= w }
        return (0, 0)
    }
    private var inside: Double { pages > 1 ? Double(page) / Double(pages) : 0 }
    var progress: Double {
        guard let v = volume else { return 0 }
        if chapter == v.spine.count - 1, page >= pages - 1 { return 1 }
        let w = lengths.reduce(0, +) > 0 ? lengths.map { Double($0) / Double(lengths.reduce(0, +)) } : v.weights
        return w.prefix(chapter).reduce(0, +) + (w.indices.contains(chapter) ? w[chapter] : 0) * inside
    }
    /// Signes restants dans le chapitre, puis dans le livre.
    var left: (chapter: Int, book: Int)? {
        guard lengths.indices.contains(chapter) else { return nil }
        let here = Int(Double(lengths[chapter]) * (1 - inside)); return (here, here + lengths.dropFirst(chapter + 1).reduce(0, +))
    }
    /// Ligne de la table où se trouve la page ouverte.
    var entry: Volume.Entry? {
        guard let v = volume, v.spine.indices.contains(chapter) else { return nil }
        let order = Dictionary(v.spine.enumerated().map { ($1.path, $0) }) { a, _ in a }
        return contents.last { (order[$0.path] ?? .max) <= chapter && ($0.anchor.isEmpty || order[$0.path] != chapter || $0.id == chosen) } 
    }
    @ObservationIgnored private var chosen = -1

    // MARK: Se déplacer

    private func go(_ i: Int, _ to: [String: Any]) {
        guard let v = volume, v.spine.indices.contains(i) else { return }
        bubble = nil; note = nil; target = to
        if i == chapter, ready { tell("land", to); return }
        chapter = i; ready = false; page = 0; pages = 1
        web.load(URLRequest(url: Shelf.url(v.spine[i].path, loose: loose.contains(i))))
    }
    func turn(_ by: Int) {
        bubble = nil; note = nil; call("mind.turn(\(by))")
        // Quelques pages plus loin, on ne revient plus : on lit.
        strides += 1; if strides > 5, !trail.isEmpty { trail = [] }
    }
    @ObservationIgnored private var strides = 0
    func edge(_ first: Bool) { call(first ? "mind.first()" : "mind.last()") }
    func open(_ e: Volume.Entry) { chosen = e.id; leap(e.path, e.anchor) }
    func open(_ h: Volume.Hit) { remember(); let bare = h.text.trimmingCharacters(in: CharacterSet(charactersIn: "…")); go(h.page, ["passage": bare, "words": h.word]) }
    func open(passage: String) {
        guard let v = volume else { return }
        let first = passage.components(separatedBy: "\n")[0]
        Task { if let i = await Task.detached(operation: { v.find(first) }).value { remember(); go(i, ["passage": first]) } }
    }
    /// Se rend à un endroit du livre, entre 0 et 1.
    func jump(_ part: Double) {
        guard let v = volume else { return }
        remember(); let total = lengths.reduce(0, +), (i, p) = Self.locate(min(0.9999, max(0, part)), total > 0 ? lengths.map { Double($0) / Double(total) } : v.weights); go(i, ["part": p])
    }
    private func leap(_ path: String, _ anchor: String) {
        guard let v = volume, let i = v.spine.firstIndex(where: { $0.path == path }) ?? v.spine.firstIndex(where: { $0.path.folded == path.folded }) else { return }
        remember(); go(i, anchor.isEmpty ? (i == chapter ? ["part": 0.0, "at": 0] : [:]) : ["anchor": anchor])
        if i == chapter, anchor.isEmpty { edge(true) }
    }
    private func remember() { strides = 0; if trail.last.map({ $0.chapter != chapter || abs($0.at - at) > 40 }) ?? true { trail.append((chapter, at)); if trail.count > 30 { trail.removeFirst() } } }
    func back() { guard let p = trail.popLast() else { return }; go(p.chapter, ["at": p.at]) }

    private func hunt() {
        search?.cancel(); let q = words.clean
        guard q.count > 1, let v = volume else { hits = []; hunting = false; return }
        hunting = true
        search = Task {
            try? await Task.sleep(for: .milliseconds(180)); guard !Task.isCancelled else { return }
            let found = await Task.detached(priority: .userInitiated) { v.search(q) }.value
            guard !Task.isCancelled else { return }
            hits = found; hunting = false
        }
    }

    // MARK: Apparence

    func dress(_ room: CGSize, size: Double, face: NoteFace, tone: ReaderTone, dark: Bool, spread: Bool, calm: Bool) {
        let night = tone == .night || tone == .paper && dark, fonts: [NoteFace: String] = [.serif: "ui-serif,'New York',Georgia,serif", .sans: "-apple-system,system-ui,sans-serif", .round: "ui-rounded,system-ui,sans-serif", .mono: "ui-monospace,Menlo,monospace"]
        let o: [String: Any] = ["width": Int(room.width), "height": Int(room.height), "size": size, "face": fonts[face] ?? "serif", "ink": tone.hex(dark), "accent": night ? "#FF8A5C" : "#D9501F", "pick": "rgba(242,100,58,.26)", "mark": night ? "rgba(249,200,70,.30)" : "rgba(249,200,70,.46)", "found": "rgba(242,100,58,.42)", "dim": night, "spread": spread, "calm": calm, "justify": true, "lang": volume?.language ?? "fr"]
        guard !NSDictionary(dictionary: o).isEqual(to: look) else { return }
        look = o; if ready { bubble = nil; tell("dress", o) }
    }
    func paint(_ list: [String]) { marks = list; tell("mark", list) }
    func unselect() { bubble = nil; call("mind.unselect()") }
    /// Le texte à dire à voix haute depuis cette page.
    func rest() async -> String { (try? await web.evaluateJavaScript("mind.rest()", in: nil, contentWorld: Self.world) as? String) ?? "" }
    func aloud() -> Bool { guard let v = volume, chapter < v.spine.count - 1 else { return false }; go(chapter + 1, [:]); return true }

    private func call(_ js: String) { web.evaluateJavaScript(js, in: nil, in: Self.world) { _ in } }
    private func tell(_ verb: String, _ value: Any, _ second: Any? = nil) {
        func json(_ v: Any) -> String { (try? JSONSerialization.data(withJSONObject: v, options: .fragmentsAllowed)).map { String(decoding: $0, as: UTF8.self) } ?? "null" }
        call("mind.\(verb)(\(json(value))\(second.map { "," + json($0) } ?? ""))")
    }

    // MARK: Ce que dit la page

    fileprivate func hear(_ m: [String: Any]) {
        func point() -> CGPoint { CGPoint(x: m["x"] as? Double ?? 0, y: m["y"] as? Double ?? 0) }
        switch m["kind"] as? String {
        case "broken":
            // La page n'est pas du XHTML valide : on la relit avec indulgence.
            guard let v = volume, loose.insert(chapter).inserted else { ready = true; return }
            web.load(URLRequest(url: Shelf.url(v.spine[chapter].path, loose: true)))
        case "loaded": tell("mark", marks); tell("dress", look, target)
        case "page":
            page = m["page"] as? Int ?? 0; pages = max(1, m["pages"] as? Int ?? 1); at = m["at"] as? Int ?? 0
            if m["fresh"] as? Bool == true { target = [:]; ready = true; turned?() }
            save()
        case "edge": let by = m["by"] as? Int ?? 1; if let v = volume, v.spine.indices.contains(chapter + by) { go(chapter + by, by < 0 ? ["end": true] : [:]) }
        case "select": note = nil; bubble = Bubble(text: (m["text"] as? String ?? "").clean, at: point(), kept: m["kept"] as? Bool ?? false)
        case "clear": bubble = nil; note = nil
        case "link": follow(m["href"] as? String ?? "", m["note"] as? Bool ?? false, point())
        default: break
        }
    }
    @ObservationIgnored var turned: (() -> Void)?
    private func follow(_ href: String, _ call: Bool, _ at: CGPoint) {
        guard let u = URL(string: href) else { return }
        guard u.scheme == Shelf.scheme else { if ["http", "https", "mailto"].contains(u.scheme ?? "") { NSWorkspace.shared.open(u) }; return }
        let path = String(u.path(percentEncoded: false).dropFirst()), anchor = u.fragment(percentEncoded: false) ?? ""
        // Un appel de note s'ouvre sur place : on ne perd pas sa page.
        if call, let v = volume, let t = v.note(path, anchor), t.count < 2400 { bubble = nil; note = Note(text: t, at: at); return }
        leap(path, anchor)
    }
    private func save() {
        saving?.cancel()
        saving = Task { try? await Task.sleep(for: .milliseconds(700)); if !Task.isCancelled { keepPlace() } }
    }
    /// Retient la phrase où l'on s'arrête.
    func keepPlace() {
        saving?.cancel(); guard volume != nil, ready else { return }
        store.mark("\(chapter)|\(at)", in: id)
        let p = progress
        if let c = store[id], abs(c.progress - p) > 0.004 { store.update(id) { $0.progress = p; if p > 0.995, !$0.done { $0.done = true; $0.wanted = false } } }
    }
}

extension Folio: WKNavigationDelegate {
    /// Rien ne sort du livre : seules ses propres pages se chargent ici.
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy { a.request.url?.scheme == Shelf.scheme ? .allow : .cancel }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { ready = false; w.reload() }
}
/// Le contrôleur retient son interlocuteur : ce relais évite de garder le livre en mémoire une fois fermé.
private final class Relay: NSObject, WKScriptMessageHandler {
    weak var folio: Folio?
    init(_ f: Folio) { folio = f }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { if let d = m.body as? [String: Any] { folio?.hear(d) } }
}

/// Sert les fichiers du livre à la vue, sans jamais rien demander au réseau.
final class Shelf: NSObject, WKURLSchemeHandler {
    static let scheme = "mind-livre"
    var volume: Volume?
    static func url(_ path: String, loose: Bool) -> URL { var c = URLComponents(); c.scheme = scheme; c.host = "livre"; c.path = "/" + path; if loose { c.query = "souple" }; return c.url! }
    private static let types = ["css": "text/css", "jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png", "gif": "image/gif", "svg": "image/svg+xml", "webp": "image/webp", "ttf": "font/ttf", "otf": "font/otf", "woff": "font/woff", "woff2": "font/woff2", "mp3": "audio/mpeg", "m4a": "audio/mp4", "mp4": "video/mp4"]
    func webView(_ w: WKWebView, start task: WKURLSchemeTask) {
        guard let u = task.request.url, let v = volume, var data = v.zip[String(u.path(percentEncoded: false).dropFirst())] else { task.didFailWithError(URLError(.fileDoesNotExist)); return }
        let ext = u.pathExtension.lowercased(); var type = Self.types[ext] ?? "application/xhtml+xml"
        if Self.types[ext] == nil, u.query == "souple" {
            type = "text/html; charset=utf-8"
            // En HTML, une balise vide « fermée sur elle-même » avalerait toute la suite.
            data = Data(Volume.text(data).replacingOccurrences(of: "<\\?xml[^>]*\\?>", with: "", options: .regularExpression).replacingOccurrences(of: "<(title|a|div|span|p|i|b|em|strong|script|style|td|h[1-6])(\\s[^<>]*)?/>", with: "<$1$2></$1>", options: [.regularExpression, .caseInsensitive]).utf8)
        }
        let head = ["Content-Type": type, "Content-Length": "\(data.count)", "Content-Security-Policy": "default-src \(Self.scheme): data: 'unsafe-inline'; script-src 'none'; connect-src 'none'; form-action 'none'"]
        guard let r = HTTPURLResponse(url: u, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: head) else { return }
        task.didReceive(r); task.didReceive(data); task.didFinish()
    }
    func webView(_ w: WKWebView, stop task: WKURLSchemeTask) {}
}

/// La page elle-même. Son menu ne garde que ce qui sert à lire.
final class Leaf: WKWebView {
    var keep: (() -> Void)?
    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        let hide = ["Reload", "GoBack", "GoForward", "OpenLink", "OpenImage", "DownloadImage", "DownloadLinked", "OpenFrame", "Inspect", "CopyLink", "TextDirection", "Spelling", "Transformations", "Substitutions"]
        menu.items.removeAll { i in hide.contains { i.identifier?.rawValue.contains($0) == true } }
        if menu.items.contains(where: { $0.identifier?.rawValue.contains("Copy") == true || $0.identifier?.rawValue.contains("LookUp") == true }) {
            let i = NSMenuItem(title: "Garder ce passage", action: #selector(keepIt), keyEquivalent: ""); i.target = self; i.image = NSImage(systemSymbolName: "highlighter", accessibilityDescription: nil); menu.insertItem(i, at: 0)
        }
        super.willOpenMenu(menu, with: event)
    }
    @objc private func keepIt() { keep?() }
}
