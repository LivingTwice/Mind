import AppKit

/// Un livre numérique ouvert : sa fiche, l'ordre de ses pages, sa table des matières et ses ressources.
final class Volume: @unchecked Sendable {
    struct Item { var id: String, path: String, type: String, role: String }
    /// Une ligne de la table des matières.
    struct Entry: Identifiable, Hashable { var id: Int, title: String, path: String, anchor: String, depth: Int }

    let zip: Zip, base: String, opf: String
    private(set) var items: [String: Item] = [:]
    private(set) var order: [Item] = []
    private(set) var spine: [Item] = []

    init?(_ url: URL) {
        guard let z = Zip(url), let box = z["META-INF/container.xml"], let path = String(decoding: box, as: UTF8.self).first("full-path\\s*=\\s*[\"']([^\"']+)[\"']"), let data = z[path] else { return nil }
        zip = z; opf = Self.text(data); base = Self.folder(path)
        for m in opf.matches("<(?:\\w+:)?item\\s[^>]*>") {
            guard let id = Self.attribute("id", m[0]), let href = Self.attribute("href", m[0]) else { continue }
            let i = Item(id: id, path: Self.resolve(href.unescaped, from: base), type: Self.attribute("media-type", m[0]) ?? "", role: Self.attribute("properties", m[0]) ?? "")
            items[id] = i; order.append(i)
        }
        spine = opf.matches("<(?:\\w+:)?itemref\\s[^>]*>").compactMap { Self.attribute("idref", $0[0]).flatMap { items[$0] } }.filter { z.path($0.path) != nil }
        guard !spine.isEmpty else { return nil }
    }
    /// Les vieux livres ne sont pas tous en UTF-8.
    static func text(_ d: Data) -> String { String(data: d, encoding: .utf8) ?? String(data: d, encoding: .utf16) ?? String(data: d, encoding: .windowsCP1252) ?? String(decoding: d, as: UTF8.self) }
    static func folder(_ path: String) -> String { (path as NSString).deletingLastPathComponent }
    static func attribute(_ name: String, _ tag: String) -> String? { tag.first("\\s\(name)\\s*=\\s*\"([^\"]*)\"") ?? tag.first("\\s\(name)\\s*=\\s*'([^']*)'") }
    /// Chemin d'une ressource dans l'archive, à partir du dossier du fichier qui la cite. Ce dossier est vide quand l'index est à la racine.
    static func resolve(_ href: String, from folder: String) -> String {
        let bare = href.components(separatedBy: "#")[0], path = bare.removingPercentEncoding ?? bare
        var parts = path.hasPrefix("/") ? [] : folder.split(separator: "/").map(String.init)
        for p in path.split(separator: "/") { if p == ".." { _ = parts.popLast() } else if p != "." { parts.append(String(p)) } }
        return parts.joined(separator: "/")
    }

    // MARK: Fiche

    private func field(_ name: String) -> String { opf.first("<dc:\(name)[^>]*>(.*?)</dc:\(name)>")?.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression).unescaped ?? "" }
    var title: String { field("title") }
    var language: String { field("language").isEmpty ? "fr" : field("language") }
    func describe(_ c: inout Card) {
        if !title.isEmpty { c.title = title }
        c.author = field("creator"); c.text = field("description").replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        c.facts["Éditeur"] = field("publisher"); c.facts["Année"] = field("date").first("(1[4-9]\\d\\d|20\\d\\d)") ?? ""
        c.facts["Langue"] = Locale(identifier: "fr_FR").localizedString(forIdentifier: field("language"))?.capitalized ?? field("language")
        c.facts["ISBN"] = opf.first("(97[89][- ]?(?:\\d[- ]?){9}\\d)")?.replacingOccurrences(of: "[- ]", with: "", options: .regularExpression) ?? ""
        c.facts = c.facts.filter { !$0.value.isEmpty }
    }
    /// Les sujets que l'éditeur a lui-même choisis.
    var subjects: [String] { opf.matches("<dc:subject[^>]*>(.*?)</dc:subject>").map { $0[1].unescaped }.filter { !$0.isEmpty } }

    // MARK: Texte

    /// Le livre entier : titres, paragraphes et citations restent distincts.
    func blocks(limit: Int = 8_000_000) -> [Block] {
        var out: [Block] = [], length = 0
        for item in spine where length < limit {
            guard let d = zip[item.path] else { continue }
            let utf = String(data: d, encoding: .utf8) != nil ? d : Data(Self.text(d).utf8)
            for b in Markup.blocks(utf) { length += b.text.count; out.append(b) }
        }
        return out
    }
    /// Place que tient chaque page du livre, entre 0 et 1.
    lazy var weights: [Double] = {
        let sizes = spine.map { Double(max(400, zip.path($0.path).flatMap { zip.entries[$0]?.size } ?? 0)) }, all = sizes.reduce(0, +)
        return sizes.map { $0 / all }
    }()

    // MARK: Table des matières

    lazy var contents: [Entry] = {
        var list: [Entry] = []
        func add(_ title: String, _ href: String, _ folder: String, _ depth: Int) {
            let t = title.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression).unescaped.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            guard !t.isEmpty, !href.isEmpty else { return }
            let parts = href.unescaped.components(separatedBy: "#")
            list.append(Entry(id: list.count, title: t, path: Self.resolve(parts[0], from: folder), anchor: parts.count > 1 ? parts[1].removingPercentEncoding ?? parts[1] : "", depth: depth))
        }
        if let nav = order.first(where: { $0.role.contains("nav") }), let d = zip[nav.path] {
            let page = Self.text(d), body = page.first("<nav[^>]*type\\s*=\\s*[\"']toc[\"'][^>]*>(.*?)</nav>") ?? page.first("<nav[^>]*>(.*?)</nav>") ?? ""
            var depth = -1
            for m in body.matches("<(ol|/ol|ul|/ul)\\b[^>]*>|<a\\b([^>]*)>(.*?)</a>") {
                if m[1].isEmpty { add(m[3], Self.attribute("href", " " + m[2]) ?? "", Self.folder(nav.path), max(0, depth)) } else { depth += m[1].hasPrefix("/") ? -1 : 1 }
            }
        }
        if list.isEmpty, let ncx = order.first(where: { $0.type.contains("ncx") || $0.path.hasSuffix(".ncx") }), let d = zip[ncx.path] {
            var depth = -1, name = ""
            for m in (Self.text(d).first("<(?:\\w+:)?navMap\\b[^>]*>(.*?)</(?:\\w+:)?navMap>") ?? "").matches("<(?:\\w+:)?(navPoint|/navPoint)\\b|<(?:\\w+:)?text\\b[^>]*>(.*?)</(?:\\w+:)?text>|<(?:\\w+:)?content\\b([^>]*)>") {
                if !m[1].isEmpty { depth += m[1].hasPrefix("/") || m[1].contains("/") ? -1 : 1 }
                else if m[0].range(of: "^<(\\w+:)?content", options: .regularExpression) != nil { add(name, Self.attribute("src", " " + m[3]) ?? "", Self.folder(ncx.path), max(0, depth)) }
                else { name = m[2] }
            }
        }
        if list.isEmpty {
            // Sans table, le premier titre de chaque page en tient lieu.
            for i in spine.prefix(400) {
                guard let d = zip[i.path], let h = Markup.blocks(d).prefix(6).first(where: { $0.form == .heading }) else { continue }
                list.append(Entry(id: list.count, title: h.text.clipped(90), path: i.path, anchor: "", depth: 0))
            }
        }
        // Une table qui se numérote toute seule n'a qu'un niveau utile : on ramène le premier à zéro.
        let low = list.map(\.depth).min() ?? 0
        return low == 0 ? list : list.map { var e = $0; e.depth -= low; return e }
    }()
    /// Texte d'un élément précis, pour montrer une note sans quitter sa page.
    func note(_ path: String, _ anchor: String) -> String? {
        guard let d = zip[path], !anchor.isEmpty else { return nil }
        let page = Self.text(d), id = NSRegularExpression.escapedPattern(for: anchor)
        guard let at = page.range(of: "\\sid\\s*=\\s*[\"']\(id)[\"']", options: .regularExpression) else { return nil }
        // L'ancre est souvent posée sur le seul numéro : on remonte au paragraphe qui la contient, s'il n'est pas déjà refermé.
        let before = page[..<at.lowerBound], own = before.lastIndex(of: "<") ?? before.startIndex
        var start = own
        for tag in ["p", "li", "aside", "dd", "td"] {
            if let r = before.range(of: "<\(tag)(?=[\\s>]|$)", options: [.regularExpression, .backwards]), page.distance(from: r.lowerBound, to: at.lowerBound) < 900, !before[r.lowerBound...].contains("</\(tag)>") { start = r.lowerBound; break }
        }
        let blocks = Markup.blocks(Data(page[start...].prefix(6000).utf8))
        return blocks.first.map { b in b.text.count < 5 ? blocks.prefix(2).map(\.text).joined(separator: " ") : b.text }
    }
    /// Page du livre qui contient ce passage.
    func find(_ passage: String) -> Int? {
        let probe = passage.components(separatedBy: "\n")[0].folded.words.joined(separator: " ").prefix(60)
        guard probe.count > 3 else { return nil }
        return spine.firstIndex { i in zip[i.path].map { Markup.blocks($0).contains { $0.text.folded.words.joined(separator: " ").contains(probe) } } ?? false }
    }
    /// Un passage trouvé. `mark` : le mot, dans l'extrait montré.
    struct Hit: Identifiable {
        let id: Int, page: Int, text: String, mark: Range<Int>, place: Int, span: Int
        var word: String { (text as NSString).substring(with: NSRange(mark)) }
        init(id: Int, page: Int, in s: NSString, at r: NSRange) {
            let a = max(0, r.location - 60), b = min(s.length, NSMaxRange(r) + 90), all = s.rangeOfComposedCharacterSequences(for: NSRange(location: a, length: b - a))
            func piece(_ from: Int, _ to: Int) -> String { s.substring(with: NSRange(location: from, length: max(0, to - from))).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression) }
            var head = piece(all.location, r.location); while head.first == " " { head.removeFirst() }
            if a > 0 { head = "…" + head }
            let word = piece(r.location, NSMaxRange(r)), from = (head as NSString).length
            self.id = id; self.page = page; place = r.location; span = r.length; mark = from..<(from + (word as NSString).length)
            text = head + word + piece(NSMaxRange(r), NSMaxRange(all)) + (b < s.length ? "…" : "")
        }
    }
    /// Cherche dans tout le livre, sans accents ni majuscules.
    func search(_ words: String, limit: Int = 120) -> [Hit] {
        guard words.clean.count > 1 else { return [] }
        return Self.hits(spine.enumerated().flatMap { n, i in (zip[i.path].map(Markup.blocks) ?? []).map { (n, $0.text) } }, words, limit)
    }
    /// Les mots entiers ; à défaut seulement, ce qui les contient.
    static func hits(_ texts: [(page: Int, text: String)], _ words: String, _ limit: Int = 120) -> [Hit] {
        for whole in [true, false] {
            let find = Recall.finder(words, whole: whole); var out: [Hit] = []
            for (n, t) in texts { for r in find(t) { out.append(Hit(id: out.count, page: n, in: t as NSString, at: r)); if out.count >= limit { return out } } }
            if !out.isEmpty { return out }
        }
        return []
    }

    // MARK: Couverture

    /// Les éditeurs déclarent la couverture de bien des façons. On suit la norme d'abord, les habitudes ensuite, puis on regarde ce que montrent les premières pages.
    func cover() -> Data? {
        func picture(_ path: String) -> Data? { zip[path].flatMap { d in d.count > 1500 && d.imageExtension != nil ? d : nil } }
        /// Image citée par une page. Une page de titre peut porter un petit ornement : on n'accepte alors que ce qui ressemble à une couverture.
        func shown(_ path: String, strict: Bool) -> Data? {
            guard let d = zip[path] else { return nil }
            for m in Self.text(d).matches("<(?:img|(?:\\w+:)?image)\\b[^>]*>").prefix(3) {
                guard let src = Self.attribute("src", m[0]) ?? Self.attribute("xlink:href", m[0]) ?? Self.attribute("href", m[0]), let art = picture(Self.resolve(src.unescaped, from: Self.folder(path))) else { continue }
                if !strict || Self.stands(art) { return art }
            }
            return nil
        }
        func open(_ i: Item) -> Data? { i.type.hasPrefix("image") ? picture(i.path) : shown(i.path, strict: false) }

        if let i = order.first(where: { $0.role.contains("cover-image") }), let d = open(i) { return d }
        for m in opf.matches("<(?:\\w+:)?meta\\s[^>]*>") where Self.attribute("name", m[0])?.lowercased() == "cover" {
            guard let v = Self.attribute("content", m[0]) else { continue }
            if let i = items[v], let d = open(i) { return d }
            if let d = picture(Self.resolve(v, from: base)) { return d }
        }
        for m in opf.matches("<(?:\\w+:)?reference\\s[^>]*>") where Self.attribute("type", m[0])?.lowercased().contains("cover") == true {
            guard let href = Self.attribute("href", m[0]) else { continue }
            let path = Self.resolve(href.unescaped, from: base)
            if let d = picture(path) ?? shown(path, strict: false) { return d }
        }
        for i in order where i.type.hasPrefix("image") && ["cover", "couv", "jaquette"].contains(where: (i.id + " " + (i.path as NSString).lastPathComponent).folded.contains) { if let d = picture(i.path) { return d } }
        for i in spine.prefix(3) { if let d = shown(i.path, strict: true) { return d } }
        return nil
    }
    private static func stands(_ d: Data) -> Bool {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? Double, let h = p[kCGImagePropertyPixelHeight] as? Double else { return false }
        return w >= 250 && h >= 350 && (0.5...0.95).contains(w / h)
    }
}

/// Fiche, couverture et texte d'un livre numérique, pour en faire une carte.
enum Epub {
    static func read(_ url: URL, media: URL, card c: inout Card, body: inout Corpus) {
        guard let v = Volume(url) else { return }
        v.describe(&c)
        if let art = v.cover(), let ext = art.imageExtension, let n = try? Store.keep(art, ext, in: media) { c.cover = n; c.aspect = Eye.aspect(media.appending(path: n)) }
        body.blocks = v.blocks()
        let words = body.blocks.reduce(0) { $0 + $1.text.count } / 6
        if words > 3000 { let m = words / 250; c.facts["Lecture"] = m < 60 ? "\(m) min" : "\(m / 60) h" + (m % 60 >= 10 && m < 600 ? " \(m % 60 / 10 * 10)" : "") }
        if !v.subjects.isEmpty { c.lists["subjects"] = Array(v.subjects.prefix(12)) }
    }
}
