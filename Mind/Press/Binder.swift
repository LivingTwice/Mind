import Foundation
import Compression

/// Écrit une archive ZIP, sans rien demander à personne.
struct Satchel {
    private var body = Data(), index = Data(), count: UInt16 = 0
    private static let table: [UInt32] = (0..<256).map { i in (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 } }
    static func crc(_ d: Data) -> UInt32 { ~d.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) } }
    private static func le<T: FixedWidthInteger>(_ v: T) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
    mutating func add(_ name: String, _ data: Data, squeeze: Bool = true) {
        var packed = data, method: UInt16 = 0
        if squeeze, data.count > 64 {
            let room = data.count + 1024; var out = Data(count: room)
            let n = out.withUnsafeMutableBytes { o in data.withUnsafeBytes { i in compression_encode_buffer(o.bindMemory(to: UInt8.self).baseAddress!, room, i.bindMemory(to: UInt8.self).baseAddress!, data.count, nil, COMPRESSION_ZLIB) } }
            if n > 0, n < data.count { packed = out.prefix(n); method = 8 }
        }
        let path = Data(name.utf8), sum = Self.crc(data), at = UInt32(body.count)
        // Date fixe : deux exports du même livre donnent le même fichier. Bit 11 : noms en UTF-8.
        let head = Self.le(UInt16(20)) + Self.le(UInt16(method == 0 && name == "mimetype" ? 0 : 0x0800)) + Self.le(method) + Self.le(UInt16(0)) + Self.le(UInt16(0x5A21)) + Self.le(sum) + Self.le(UInt32(packed.count)) + Self.le(UInt32(data.count)) + Self.le(UInt16(path.count)) + Self.le(UInt16(0))
        body += Self.le(UInt32(0x0403_4B50)) + head + path + packed
        index += Self.le(UInt32(0x0201_4B50)) + Self.le(UInt16(20)) + head + Self.le(UInt16(0)) + Self.le(UInt16(0)) + Self.le(UInt16(0)) + Self.le(UInt32(0)) + Self.le(at) + path
        count += 1
    }
    mutating func add(_ name: String, _ text: String) { add(name, Data(text.utf8)) }
    var data: Data { body + index + Self.le(UInt32(0x0605_4B50)) + Self.le(UInt16(0)) + Self.le(UInt16(0)) + Self.le(count) + Self.le(count) + Self.le(UInt32(index.count)) + Self.le(UInt32(body.count)) + Self.le(UInt16(0)) }
}

/// Relie le livre en EPUB 3, lisible aussi par les liseuses anciennes.
enum Binder {
    static func epub(_ v: Edition, id: String) -> Data {
        let b = v.book, s = b.shape, fr = v.french, title = Prose.plain(Prose.runs(v.name)), e = Prose.escape, lang = b.language.isEmpty ? "fr" : b.language, o = Opus(v), all = Weaver.pages(o)
        var z = Satchel(); z.add("mimetype", Data("application/epub+zip".utf8), squeeze: false)
        z.add("META-INF/container.xml", "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/livre.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>")
        var items: [(id: String, file: String, type: String, props: String)] = [("style", "style.css", "text/css", "")], spine: [String] = []
        func page(_ head: String, _ body: String, type: String) -> String {
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE html>\n<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\" lang=\"\(lang)\" xml:lang=\"\(lang)\">\n<head><meta charset=\"UTF-8\"/><title>\(e(head))</title><link rel=\"stylesheet\" type=\"text/css\" href=\"style.css\"/></head>\n<body epub:type=\"\(type)\">\n\(body)\n</body>\n</html>"
        }
        func put(_ key: String, _ head: String, _ body: String, type: String = "bodymatter") { z.add("OEBPS/\(key).xhtml", page(head, body, type: type)); items.append((key, "\(key).xhtml", "application/xhtml+xml", "")); spine.append(key) }

        // Les images d'abord, puis l'adresse de chaque repère : un renvoi passe d'une page à l'autre.
        var images: [String: String] = [:], homes: [String: String] = [:]
        for (k, c) in all.enumerated() {
            let key = String(format: "page-%03d.xhtml", k + 1); homes[c.id] = key
            for p in c.pieces { switch p {
                case .anchor(let a): homes[a] = key
                case .image(let f, _) where images[f] == nil: if let i = Negative.web(v.picture(f)) { let name = "image-\(images.count + 1).\(i.ext)"; images[f] = name; z.add("OEBPS/\(name)", i.data, squeeze: false); items.append(("image-\(images.count)", name, i.type, "")) }
                default: break } }
        }
        let w = Weaver(o: o, picture: { images[$0] }, route: { h in homes[String(h.dropFirst())].map { $0 + h } ?? h })
        if let c = v.cover { let png = c.starts(with: [0x89, 0x50]); z.add("OEBPS/couverture.\(png ? "png" : "jpg")", c, squeeze: false); items.append(("couverture-image", "couverture.\(png ? "png" : "jpg")", png ? "image/png" : "image/jpeg", "cover-image")); put("couverture", title, "<div class=\"cover\"><img src=\"couverture.\(png ? "png" : "jpg")\" alt=\"\(e(title))\"/></div>", type: "cover") }
        put("titre", title, w.front(), type: "frontmatter")
        for (k, c) in all.enumerated() { put(String(format: "page-%03d", k + 1), c.plain.isEmpty ? c.label : c.plain, w.section(c), type: b.form.front(c.leaf.role) ? "frontmatter" : b.form.back(c.leaf.role) ? "backmatter" : "bodymatter") }
        let year = b.year.clean.isEmpty ? "\(Calendar.current.component(.year, from: Date()))" : b.year.clean, legal = ["© \([v.author.clean, year].filter { !$0.isEmpty }.joined(separator: ", "))", b.rights.clean.isEmpty ? fr ? "Tous droits réservés." : "All rights reserved." : b.rights.clean, b.isbn.clean.isEmpty ? "" : "ISBN\u{00A0}: \(b.isbn.clean)"].filter { !$0.isEmpty }
        put("mentions", fr ? "Mentions" : "Copyright", "<section class=\"legal\" epub:type=\"copyright-page\">" + legal.map { "<p>\(Prose.html(Prose.runs($0)))</p>" }.joined() + "</section>", type: "backmatter")

        // La table, pour les liseuses d'aujourd'hui puis pour les anciennes.
        let contents = fr ? "Table des matières" : "Contents"; var tree = w.tree(all); if tree.isEmpty { tree = [Weaver.Twig("titre.xhtml", title)] }
        z.add("OEBPS/nav.xhtml", page(contents, "<nav epub:type=\"toc\" role=\"doc-toc\" id=\"toc\"><h1>\(contents)</h1>\(Weaver.list(tree))</nav>\n<nav epub:type=\"landmarks\" hidden=\"hidden\"><ol>" + (v.cover == nil ? "" : "<li><a epub:type=\"cover\" href=\"couverture.xhtml\">\(fr ? "Couverture" : "Cover")</a></li>") + "<li><a epub:type=\"toc\" href=\"nav.xhtml\">\(contents)</a></li><li><a epub:type=\"bodymatter\" href=\"\(tree[0].to)\">\(fr ? "Début" : "Start")</a></li></ol></nav>", type: "frontmatter"))
        items.append(("nav", "nav.xhtml", "application/xhtml+xml", "nav")); if s.toc != 0 { spine.insert("nav", at: s.toc == 2 ? spine.count - 1 : min(spine.count, (spine.firstIndex(of: "titre") ?? 0) + 1)) }
        let uid = b.isbn.filter(\.isNumber).count >= 10 ? "urn:isbn:" + b.isbn.filter { $0.isNumber || $0 == "X" } : "urn:uuid:" + id.lowercased()
        var order = 0; func points(_ t: [Weaver.Twig]) -> String { t.map { n in order += 1; let k = order; return "<navPoint id=\"p\(k)\" playOrder=\"\(k)\"><navLabel><text>\(e(n.name))</text></navLabel><content src=\"\(n.to)\"/>\(points(n.kids))</navPoint>" }.joined() }
        func deep(_ t: [Weaver.Twig]) -> Int { t.map { 1 + deep($0.kids) }.max() ?? 0 }
        z.add("OEBPS/toc.ncx", "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<ncx xmlns=\"http://www.daisy.org/z3986/2005/ncx/\" version=\"2005-1\" xml:lang=\"\(lang)\"><head><meta name=\"dtb:uid\" content=\"\(uid)\"/><meta name=\"dtb:depth\" content=\"\(deep(tree))\"/><meta name=\"dtb:totalPageCount\" content=\"0\"/><meta name=\"dtb:maxPageNumber\" content=\"0\"/></head><docTitle><text>\(e(title))</text></docTitle><navMap>\(points(tree))</navMap></ncx>")
        items.append(("ncx", "toc.ncx", "application/x-dtbncx+xml", ""))
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]
        var about: [String] = ["<dc:identifier id=\"uid\">\(uid)</dc:identifier>", "<dc:title>\(e(title))</dc:title>", "<dc:language>\(lang)</dc:language>"]
        if !v.author.clean.isEmpty { about.append("<dc:creator id=\"auteur\">\(e(v.author.clean))</dc:creator><meta refines=\"#auteur\" property=\"role\" scheme=\"marc:relators\">aut</meta>") }
        if !b.publisher.clean.isEmpty { about.append("<dc:publisher>\(e(b.publisher.clean))</dc:publisher>") }
        if !b.blurb.clean.isEmpty { about.append("<dc:description>\(e(b.blurb.stripped.clean))</dc:description>") }
        for k in b.slot("mots").components(separatedBy: ",").map(\.clean) where !k.isEmpty { about.append("<dc:subject>\(e(k))</dc:subject>") }
        about.append("<dc:rights>\(e(legal.prefix(2).joined(separator: ". ")))</dc:rights>")
        if year.count == 4, Int(year) != nil { about.append("<dc:date>\(year)</dc:date>") }
        about.append("<meta property=\"dcterms:modified\">\(f.string(from: Date()))</meta>")
        if v.cover != nil { about.append("<meta name=\"cover\" content=\"couverture-image\"/>") }
        let manifest: String = items.map { i in let props = i.props.isEmpty ? "" : " properties=\"\(i.props)\""; return "<item id=\"\(i.id)\" href=\"\(i.file)\" media-type=\"\(i.type)\"\(props)/>" }.joined(separator: "\n")
        let course: String = spine.map { "<itemref idref=\"\($0)\"/>" }.joined(separator: "\n")
        z.add("OEBPS/livre.opf", """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid" xml:lang="\(lang)">
        <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">\(about.joined(separator: "\n"))</metadata>
        <manifest>\(manifest)</manifest>
        <spine toc="ncx">\(course)</spine>
        </package>
        """)
        z.add("OEBPS/style.css", Weaver.css(s)); return z.data
    }

    /// Tout l'ouvrage en Markdown, d'un seul tenant : notes en bas de texte, sources citées en clair, bibliographie dressée.
    static func markdown(_ v: Edition) -> String {
        let o = Opus(v); var s = "# \(v.name)\n" + (v.book.subtitle.clean.isEmpty ? "" : "\n*\(v.book.subtitle.clean)*\n") + (v.author.clean.isEmpty ? "" : "\n\(v.author.clean)\n"), notes: [String] = []
        if v.title.clean.isEmpty { s = v.author.clean.isEmpty ? "" : "\(v.author.clean)\n" }
        func said(_ r: [Prose.Run]) -> String {
            r.map { x in
                if let n = x.note { let k = notes.count + 1; notes.append(""); notes[k - 1] = said(n); return "[^\(k)]" }
                var t = x.text; let lead = String(t.prefix { $0 == " " }), tail = t.clean.isEmpty ? "" : String(t.reversed().prefix { $0 == " " }); t = t.clean; guard !t.isEmpty else { return x.text }
                if x.code { t = "`\(t)`" } else { if x.sup { t = "<sup>\(t)</sup>" }; if x.sub { t = "<sub>\(t)</sub>" }; if x.mark { t = "==\(t)==" }; if x.strike { t = "~~\(t)~~" }; if x.italic { t = "*\(t)*" }; if x.bold { t = "**\(t)**" } }
                if !x.href.isEmpty, !x.href.hasPrefix("#"), x.href != x.text { t = "[\(t)](\(x.href))" }
                return lead + t + tail
            }.joined()
        }
        for c in Weaver.pages(o) {
            let top = c.leaf.role == .part ? "##" : o.chunks.contains { $0.leaf.role == .part } ? "###" : "##", name = Weaver(o: o).name(c)
            if c.leaf.role.titled, !(o.chunks.count == 1 && c.plain.isEmpty) { s += "\n\(top) \(name)\n" } else if !c.leaf.role.titled { s += "\n---\n" }
            for p in c.pieces {
                switch p {
                case .heading(let n, let r): s += "\n\(String(repeating: "#", count: min(6, max(2, n) + top.count - (c.plain.isEmpty && o.chunks.count == 1 ? 2 : 1)))) \(said(r).replacingOccurrences(of: "\u{2002}", with: " "))\n"
                case .paragraph(let r), .entry(let r): s += "\n\(said(r))\n"
                case .quote(let q): s += "\n" + q.map { "> " + said($0) }.joined(separator: "\n>\n") + "\n"
                case .list(let l): s += "\n" + l.map { i in String(repeating: "  ", count: i.depth) + { switch i.mark { case .bullet: "- "; case .number(let n): "\(n). "; case .task(let d): d ? "- [x] " : "- [ ] " } }() + said(i.runs) }.joined(separator: "\n") + "\n"
                case .code(let t): s += "\n```\n\(t)\n```\n"
                case .image(let f, let r): s += "\n![\(Prose.plain(r))](images/\(Edition.named(f)))\n"
                case .rule: s += "\n---\n"
                case .table(let t): s += "\n" + t.enumerated().map { k, r in "| " + r.map(said).joined(separator: " | ") + " |" + (k == 0 ? "\n|" + String(repeating: " --- |", count: r.count) : "") }.joined(separator: "\n") + "\n"
                case .caption(let r): s += "\n\(said(r))\n"
                case .gap, .anchor: break
                }
            }
        }
        if !notes.isEmpty { s += "\n" + notes.enumerated().map { "[^\($0 + 1)]: \($1)" }.joined(separator: "\n") + "\n" }
        return s.trimmingCharacters(in: .newlines) + "\n"
    }
    /// Un dossier zippé quand le texte montre des images, sinon le texte seul.
    static func pictures(_ v: Edition) -> [String] { var out: [String] = []; for l in v.book.live { for m in l.text.matches("\\(media:((?:sample:Samples/)?[^)/]+)\\)") where !out.contains(m[1]) { out.append(m[1]) } }; return out }
}
