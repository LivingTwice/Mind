import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Tisse l'ouvrage résolu en HTML. L'EPUB en prend les pages une à une, la page web les prend toutes.
struct Weaver {
    let o: Opus
    /// L'adresse d'une image, et celle où mène un renvoi.
    var picture: (String) -> String? = { _ in nil }, route: (String) -> String = { $0 }
    private var s: Manuscript.Shape { o.v.book.shape }
    private var fr: Bool { o.v.french }
    /// Une branche de la table : un titre, où il mène, ce qu'il contient.
    final class Twig { var to: String, name: String, part: Bool, kids: [Twig] = []; init(_ to: String, _ name: String, part: Bool = false) { self.to = to; self.name = name; self.part = part } }

    /// À l'écran, une note s'ouvre là où elle s'appelle : les pages de notes n'ont pas lieu d'être.
    static func pages(_ o: Opus) -> [Opus.Chunk] { o.chunks.filter { $0.leaf.id != "notes" } }
    static func kind(_ r: Manuscript.Leaf.Role) -> String { switch r { case .dedication: "dedication"; case .epigraph: "epigraph"; case .foreword: "foreword"; case .part: "part"; case .chapter: "chapter"; case .interlude: "chapter"; case .afterword: "afterword"; case .thanks: "acknowledgments"; case .about, .appendix: "appendix"; case .abstract, .foreign: "abstract"; case .abbreviations, .glossary: "glossary"; case .introduction: "introduction"; case .conclusion: "conclusion" } }

    func runs(_ r: [Prose.Run], _ c: Opus.Chunk, _ notes: inout [Prose.Run]) -> String {
        var found: [Prose.Run] = []
        let out = Prose.html(r.map { var x = $0; if x.href.hasPrefix("#") { x.href = route(x.href) }; return x }) { n in found.append(n); return "<a class=\"call\" epub:type=\"noteref\" role=\"doc-noteref\" id=\"appel-\(c.id)-\(n.index)\" href=\"#note-\(c.id)-\(n.index)\">\(n.index)</a>" }
        notes += found; return out
    }
    /// Le nom d'un morceau, avec son numéro s'il en porte un.
    func name(_ c: Opus.Chunk) -> String {
        let own = !c.leaf.title.clean.isEmpty && !c.plain.isEmpty
        switch c.leaf.role {
        case .part: return own ? "\(c.label)\(fr ? "\u{A0}:" : ":") \(c.plain)" : c.label
        case .appendix: return own ? "\(c.label)\(fr ? "\u{A0}:" : ":") \(c.plain)" : c.label
        case .chapter: return own ? (s.numbered ? "\(c.number). " : "") + c.plain : c.label
        default: return own || !c.plain.isEmpty ? c.plain : c.label
        }
    }
    func head(_ c: Opus.Chunk, _ notes: inout [Prose.Run], level: Int = 1) -> String {
        let l = c.leaf, own = !l.title.clean.isEmpty, h = "h\(level)"; guard l.role.titled else { return "" }
        let title = runs(c.title, c, &notes), label = Prose.escape(c.label)
        if l.role == .part { return "<header class=\"part\">" + (own ? "<p class=\"number\">\(label)</p><\(h)>\(title)</\(h)>" : "<\(h)>\(label)</\(h)>") + "</header>\n" }
        let counts = l.role == .chapter && s.numbered || l.role == .appendix, short = ["litteraire", "moderne"].contains(s.style) && l.role == .chapter
        if ["revue", "rapport"].contains(s.style), counts, own { return "<header><\(h)>\(l.role == .appendix ? label + (fr ? "\u{A0}: " : ": ") : c.number + (s.style == "revue" ? "." : "") + "\u{2002}")\(title)</\(h)></header>\n" }
        if !own, counts { return "<header><\(h)>\(short ? c.number : label)</\(h)></header>\n" }
        guard own || !c.plain.isEmpty else { return "" }
        return "<header>" + (counts ? "<p class=\"number\">\(short ? c.number : label)</p>" : "") + "<\(h)>\(title)</\(h)></header>\n"
    }
    /// Un morceau entier, notes comprises.
    func section(_ c: Opus.Chunk, level: Int = 1, headed: Bool = true) -> String {
        let l = c.leaf, poem = s.style == "poesie" || !l.role.titled; var notes: [Prose.Run] = [], out = headed ? head(c, &notes, level: level) : "", flush = true, first = true, caption = "", mark = ""
        for p in c.pieces {
            // Un repère se pose sur ce qu'il annonce, pas à côté.
            let id = mark.isEmpty ? "" : " id=\"\(Prose.escape(mark))\""
            switch p {
            case .anchor(let a): mark = a; continue
            case .paragraph(let r):
                var kind = flush || poem ? "flush" : "", t: String
                if first, s.drop, l.role.titled, !poem, l.role != .part, !c.made, let k = r.first?.text.first, k.isLetter, r[0].href.isEmpty, !r[0].code, r[0].note == nil, Prose.plain(r).count > 160 { kind = "flush opening"; var rest = r; rest[0].text.removeFirst(); t = "<span class=\"drop\">\(k.uppercased())</span>" + runs(rest, c, &notes) } else { t = runs(r, c, &notes) }
                if l.role == .epigraph, Prose.plain(r).hasPrefix("—") { kind = "sign" }
                out += "<p\(id)\(kind.isEmpty ? "" : " class=\"\(kind)\"")>\(t)</p>\n"; flush = false
            case .rule: out += s.ornament.isEmpty ? "<div class=\"blank\"></div>\n" : "<p class=\"ornament\">\(Prose.escape(s.ornament))</p>\n"; flush = true
            case .gap: out += "<div class=\"stanza\"></div>\n"
            case .heading(let d, let r): let h = min(6, max(2, d) + level - 1); out += "<h\(h)\(id)>\(runs(r, c, &notes))</h\(h)>\n"; flush = true
            case .entry(let r): out += "<p\(id) class=\"entry\">\(runs(r, c, &notes))</p>\n"; flush = true
            case .image(let f, let r): if let src = picture(f) { out += "<figure\(id)><img src=\"\(src)\" alt=\"\(Prose.escape(Prose.plain(r)))\"/>" + (r.isEmpty ? "" : "<figcaption>\(runs(r, c, &notes))</figcaption>") + "</figure>\n" }; flush = true
            case .caption(let r): caption = "<caption\(id)>\(runs(r, c, &notes))</caption>"; mark = ""; first = false; continue
            case .table(let t):
                func row(_ r: [[Prose.Run]], _ tag: String) -> String { "<tr>" + r.map { "<\(tag)\(tag == "th" ? " scope=\"col\"" : Self.number($0) ? " class=\"n\"" : "")>\(runs($0, c, &notes))</\(tag)>" }.joined() + "</tr>" }
                out += "<table>\(caption)" + (t.first.map { "<thead>\(row($0, "th"))</thead>" } ?? "") + (t.count > 1 ? "<tbody>\(t.dropFirst().map { row($0, "td") }.joined())</tbody>" : "") + "</table>\n"; caption = ""; flush = true
            case .quote(let q): out += "<blockquote\(id)>" + q.map { "<p>\(runs($0, c, &notes))</p>" }.joined() + "</blockquote>\n"; flush = true
            case .list(let items): out += Prose.html(.list(items.map { var i = $0; i.runs = i.runs.map { var x = $0; if x.href.hasPrefix("#") { x.href = route(x.href) }; return x }; return i })) { n in notes.append(n); return "<a class=\"call\" epub:type=\"noteref\" role=\"doc-noteref\" id=\"appel-\(c.id)-\(n.index)\" href=\"#note-\(c.id)-\(n.index)\">\(n.index)</a>" } + "\n"; flush = true
            case .code: out += Prose.html(p) + "\n"; flush = true
            }
            first = false; mark = ""
        }
        if !notes.isEmpty {
            var none: [Prose.Run] = []
            out += "<section class=\"notes\" epub:type=\"footnotes\" role=\"doc-endnotes\">" + notes.map { "<aside epub:type=\"footnote\" role=\"doc-footnote\" id=\"note-\(c.id)-\($0.index)\"><p><a href=\"#appel-\(c.id)-\($0.index)\">\($0.index).</a> \(runs($0.note ?? [], c, &none))</p></aside>" }.joined(separator: "\n") + "</section>\n"
        }
        let k = Self.kind(l.role), lang = c.language.isEmpty ? "" : " lang=\"\(c.language)\" xml:lang=\"\(c.language)\""
        return "<section class=\"\(l.id == "biblio" ? "bibliography" : k)\" epub:type=\"\(l.id == "biblio" ? "bibliography" : k)\" id=\"\(Prose.escape(c.id))\"\(lang)>\n\(out)</section>"
    }
    private static func number(_ r: [Prose.Run]) -> Bool { Prose.plain(r).range(of: "^[-−+]?[0-9][0-9\\s\u{A0}\u{202F}.,]*\\s?[%€$°]?$", options: .regularExpression) != nil }

    /// La page de titre.
    func front() -> String {
        let v = o.v, e = Prose.escape, x = { (s: String) in Prose.html(Prose.runs(s)) }
        guard v.book.form.scholarly else { return "<section class=\"titlepage\" epub:type=\"titlepage\">" + (v.author.clean.isEmpty ? "" : "<p class=\"author\">\(e(v.author.clean))</p>") + "<h1>\(x(v.name))</h1>" + (v.book.subtitle.clean.isEmpty ? "" : "<p class=\"subtitle\">\(x(v.book.subtitle.clean))</p>") + (v.book.publisher.clean.isEmpty ? "" : "<p class=\"publisher\">\(e(v.book.publisher.clean))</p>") + "</section>" }
        return "<section class=\"titlepage work\" epub:type=\"titlepage\">" + o.frontispiece.map { l in
            switch l {
            case .house(let s): "<p class=\"house\">\(x(s))</p>"; case .small(let s): "<p class=\"small\">\(x(s))</p>"; case .mention(let s): "<p class=\"mention\">\(e(s))</p>"; case .title(let s): "<h1>\(x(s))</h1>"; case .subtitle(let s): "<p class=\"subtitle\">\(x(s))</p>"
            case .author(let s): "<p class=\"author\">\(e(s))</p>"; case .plain(let s): "<p>\(x(s))</p>"; case .heading(let s): "<p class=\"label\">\(e(s))</p>"; case .person(let a, let b): "<p><strong>\(e(a))</strong>\(b.isEmpty ? "" : ", " + e(b))</p>"; case .gap: "<div class=\"gap\"></div>"
            }
        }.joined(separator: "\n") + "</section>"
    }
    /// La table : parties, chapitres, puis sections jusqu'où la mise en page le demande.
    func tree(_ list: [Opus.Chunk]) -> [Twig] {
        var out: [Twig] = [], part: Twig?
        for c in list where c.leaf.role.titled {
            let t = Twig(route("#" + c.id), name(c), part: c.leaf.role == .part); var stack = [t]
            for h in c.heads where h.depth < max(1, s.depth) { let k = Twig(route("#" + h.id), (h.number.isEmpty ? "" : h.number + " ") + h.runs.filter { $0.note == nil && $0.cite.isEmpty }.map(\.text).joined()); while stack.count > h.depth { stack.removeLast() }; stack.last!.kids.append(k); stack.append(k) }
            if t.part { out.append(t); part = t } else if let p = part, o.v.book.form.rank(c.leaf.role) < 12 { p.kids.append(t) } else { out.append(t); part = nil }
        }
        return out
    }
    static func list(_ t: [Twig]) -> String { "<ol>" + t.map { "<li><a href=\"\($0.to)\">\(Prose.escape($0.name))</a>" + ($0.kids.isEmpty ? "" : list($0.kids)) + "</li>" }.joined() + "</ol>" }

    // MARK: La page web

    /// Tout l'ouvrage dans un seul fichier, images comprises. Il s'ouvre partout, se lit de jour comme de nuit et s'imprime proprement.
    static func page(_ v: Edition, contents: Bool = true) -> String {
        let o = Opus(v), e = Prose.escape, fr = v.french, all = pages(o); var held: [String: String] = [:]
        for c in all { for p in c.pieces { if case .image(let f, _) = p, held[f] == nil, let i = Negative.web(v.picture(f)) { held[f] = "data:\(i.type);base64,\(i.data.base64EncodedString())" } } }
        let w = Weaver(o: o, picture: { held[$0] }), flow = v.book.shape.flow, tree = w.tree(all), level = flow ? 2 : 1
        let single = all.count == 1 && all[0].plain.isEmpty, map = contents && v.book.shape.toc != 0 && !single && tree.count > 1 ? "<nav role=\"doc-toc\"><h2>\(fr ? "Table des matières" : "Contents")</h2>\(list(tree))</nav>\n" : ""
        let body = all.map { w.section($0, level: level) }.joined(separator: "\n"), legal = v.book.form.scholarly || v.author.clean.isEmpty ? "" : "<footer class=\"legal\"><p>© \(e(v.author.clean))\(v.book.year.clean.isEmpty ? "" : ", " + e(v.book.year.clean))</p></footer>"
        return """
        <!DOCTYPE html>
        <html lang="\(v.book.language.isEmpty ? "fr" : v.book.language)">
        <head>
        <meta charset="UTF-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(e(Prose.plain(Prose.runs(v.name))))</title>
        \(v.author.clean.isEmpty ? "" : "<meta name=\"author\" content=\"\(e(v.author.clean))\">")
        <style>
        \(css(v.book.shape))
        :root { color-scheme: light dark; --ink: #1c1b19; --paper: #fdfcfa; --line: #d9d5ce; }
        @media (prefers-color-scheme: dark) { :root { --ink: #e6e3dd; --paper: #171614; --line: #3a3733; } }
        html { background: var(--paper); color: var(--ink); -webkit-text-size-adjust: 100%; } body { max-width: 38em; margin: 0 auto; padding: 8vh 1.4em 14vh; font-size: 1.15rem; line-height: 1.6; }
        section, nav { margin-bottom: 4em; } header { margin: 5em 0 2em; } header.part { margin: 7em 0 3em; } .titlepage { padding-top: 6vh; margin-bottom: 6em; } .titlepage h1 { margin: 0.6em 0 0.3em; } .titlepage .publisher { margin-top: 3em; } .dedication, .epigraph { margin: 5em 0 5em 30%; }
        \(flow ? "section { margin-bottom: 0; } header { margin: 2.2em 0 0.7em; } .titlepage { margin-bottom: 2.5em; padding-top: 0; } h2 { font-size: 1.35em; } .abstract { font-size: 0.93em; margin: 0 1.6em 2em; } .abstract header { margin: 0 0 0.3em; } .abstract h2 { font-size: 1em; }" : "")
        a { color: inherit; text-decoration-color: var(--line); text-underline-offset: 0.18em; } a.call { text-decoration: none; } nav { font-size: 0.95em; } nav h2 { margin-top: 0; } table, th, td { border-color: var(--line); } .notes { border-color: var(--line); } mark { background: #f5e08a; color: #1c1b19; } pre { overflow-x: auto; } figure img { height: auto; } .notes aside:target, .entry:target { background: color-mix(in srgb, var(--ink) 9%, transparent); }
        @media (max-width: 40em) { table { display: block; overflow-x: auto; } }
        @media print { html, body { background: none; color: #000; } body { max-width: none; padding: 0; font-size: 11pt; } a { text-decoration: none; } header { break-after: avoid; } figure, table { break-inside: avoid; } }
        </style>
        </head>
        <body>
        \(w.front())
        \(map)\(body)
        \(legal)
        </body>
        </html>
        """.replacingOccurrences(of: " epub:type=\"[^\"]*\"| xml:lang=\"[^\"]*\"", with: "", options: .regularExpression)
    }
    static func css(_ s: Manuscript.Shape) -> String {
        let strict = ["academique", "revue", "rapport"].contains(s.style), left = strict || ["moderne", "essai", "poesie"].contains(s.style), sans = ["moderne", "rapport"].contains(s.style), serif = ["Optima", "Avenir Next", "Helvetica Neue", "Arial"].contains(s.font) ? "sans-serif" : "serif"
        return """
        body { font-family: "\(s.font)", \(serif); line-height: \(String(format: "%.2f", min(1.6, s.lead + 0.12))); margin: 0 5%; text-align: \(s.ragged ? "left" : "justify"); \(s.hyphens && !s.ragged ? "-webkit-hyphens: auto; hyphens: auto;" : "-webkit-hyphens: none; hyphens: none;") }
        p { margin: 0; text-indent: \(s.airy ? "0" : "1.35em"); widows: 2; orphans: 2; \(s.airy ? "margin-bottom: 0.9em;" : "") }
        p.flush { text-indent: 0; }
        h1, h2, h3, h4, h5, h6 { font-weight: \(["classique", "litteraire", "poesie"].contains(s.style) ? "normal" : "bold"); line-height: 1.2; text-align: \(left ? "left" : "center"); -webkit-hyphens: none; hyphens: none; break-after: avoid; page-break-after: avoid; \(sans ? "font-family: \"Avenir Next\", Helvetica, sans-serif;" : "") }
        h1 { font-size: 1.75em; margin: 0; \(s.style == "litteraire" || s.style == "poesie" ? "font-style: italic;" : "") }
        h2 { font-size: 1.25em; font-weight: bold; margin: 1.6em 0 0.6em; } h3 { font-size: 1.08em; \(strict ? "font-weight: bold;" : "font-style: italic;") margin: 1.4em 0 0.5em; } h4, h5, h6 { font-size: 1em; \(strict ? "font-style: italic; font-weight: bold;" : "") margin: 1.2em 0 0.4em; }
        header { margin: \(s.style == "poesie" ? "2em 0 1.6em" : strict ? "8% 0 1.6em" : "18% 0 3em"); text-align: \(left ? "left" : "center"); break-after: avoid; } header h1, header h2 { margin: 0; }
        header.part { margin: 35% 0 2em; }
        .number { text-indent: 0; margin-bottom: 0.7em; opacity: 0.65; \(s.style == "moderne" ? "font-family: \"Avenir Next\", Helvetica, sans-serif; font-size: 3.6em; font-weight: 200; line-height: 1;" : s.style == "litteraire" ? "font-size: 1.4em;" : strict ? "" : "font-size: 0.8em; letter-spacing: 0.14em; text-transform: uppercase;") }
        .drop { float: left; font-size: 3.5em; line-height: 0.8; padding: 0.06em 0.08em 0 0; }
        .ornament { text-align: center; text-indent: 0; margin: 1.3em 0; } .blank { height: 1.8em; } .stanza { height: 1.2em; }
        .dedication, .epigraph { margin: 30% 0 0 30%; text-align: right; font-style: italic; } .epigraph .sign { font-style: normal; text-indent: 0; margin-top: 0.4em; font-size: 0.92em; }
        .part p { text-align: center; text-indent: 0; }
        blockquote { margin: 1em 1.6em; font-size: 0.96em; } blockquote p { text-indent: 0; }
        ul, ol { margin: 0.8em 0; padding-left: 1.6em; } li { margin: 0.15em 0; }
        pre { white-space: pre-wrap; font-size: 0.8em; text-align: left; margin: 1em; -webkit-hyphens: none; hyphens: none; } code { font-family: Menlo, monospace; font-size: 0.88em; }
        figure { margin: 1.4em 0; text-align: center; break-inside: avoid; page-break-inside: avoid; } figure img { max-width: 100%; max-height: 90vh; } figcaption, caption { font-size: 0.86em; \(strict ? "" : "font-style: italic;") margin-top: 0.5em; text-indent: 0; text-align: center; } caption { margin: 0 0 0.5em; }
        table { border-collapse: collapse; width: 100%; margin: 1.2em 0; font-size: 0.92em; } th, td { text-align: left; padding: 0.35em 0.6em 0.35em 0; border-bottom: 1px solid; vertical-align: top; } td.n { text-align: right; padding-right: 1.6em; font-variant-numeric: lining-nums tabular-nums; }
        sup, sub { font-size: 0.7em; line-height: 0; } .call { font-size: 0.7em; vertical-align: super; line-height: 0; text-decoration: none; }
        .entry { text-indent: -1.8em; padding-left: 1.8em; margin-bottom: 0.45em; text-align: left; overflow-wrap: break-word; }
        .notes { margin-top: 3em; padding-top: 0.8em; border-top: 1px solid; font-size: 0.85em; } .notes p { text-indent: 0; margin-bottom: 0.4em; } .notes a { text-decoration: none; }
        .titlepage { text-align: \(left && s.style != "poesie" ? "left" : "center"); padding-top: 12%; } .titlepage h1 { font-size: 2.4em; margin: 22% 0 0.4em; } .titlepage p { text-indent: 0; } .author { letter-spacing: 0.08em; } .subtitle { font-style: italic; font-size: 1.2em; } .publisher { margin-top: 45%; }
        .titlepage.work { text-align: \(s.style == "academique" ? "center" : "left"); padding-top: 4%; } .work h1 { font-size: 1.9em; margin: 0 0 0.3em; text-align: inherit; } .work .author { letter-spacing: 0; font-size: 1.15em; font-weight: bold; } .work .house { font-size: 1.15em; font-weight: bold; } .work .small { font-size: 0.92em; opacity: 0.7; } .work .mention { font-size: 1.2em; letter-spacing: 0.12em; text-transform: uppercase; font-weight: bold; } .work .label { font-size: 0.78em; letter-spacing: 0.08em; text-transform: uppercase; opacity: 0.65; margin-top: 0.8em; } .work .gap { height: 1.8em; }
        .legal { margin-top: 30%; font-size: 0.82em; text-align: left; } .legal p { text-indent: 0; margin-bottom: 0.5em; }
        .cover { text-align: center; margin: 0; padding: 0; } .cover img { max-width: 100%; max-height: 100vh; }
        nav ol { list-style: none; padding-left: 0; } nav ol ol { padding-left: 1.4em; margin: 0.2em 0; } nav li { margin: 0.45em 0; } nav a { text-decoration: none; color: inherit; }
        """
    }
}

/// Une image prête à partir : telle quelle si tout le monde sait la lire, sinon traduite en JPEG.
enum Negative {
    static func web(_ u: URL, side: Int = 3000) -> (data: Data, ext: String, type: String)? {
        guard let d = try? Data(contentsOf: u), d.count > 12 else { return nil }
        if d.starts(with: [0x89, 0x50]) { return (d, "png", "image/png") }; if d.starts(with: [0xFF, 0xD8]) { return (d, "jpg", "image/jpeg") }; if d.starts(with: [0x47, 0x49]) { return (d, "gif", "image/gif") }; if d[d.startIndex + 8 ..< d.startIndex + 12] == Data("WEBP".utf8) { return (d, "webp", "image/webp") }
        return jpeg(d, side: side).map { ($0, "jpg", "image/jpeg") }
    }
    /// Un traitement de texte ne lit que le JPEG, le PNG et le GIF.
    static func office(_ u: URL) -> (data: Data, ext: String, type: String)? { guard let i = web(u) else { return nil }; return i.ext == "webp" ? jpeg(i.data, side: 3000).map { ($0, "jpg", "image/jpeg") } : i }
    static func jpeg(_ d: Data, side: Int, quality: Double = 0.88) -> Data? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side] as CFDictionary) else { return nil }
        let out = NSMutableData(); guard let t = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(t, i, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary); return CGImageDestinationFinalize(t) ? out as Data : nil
    }
    /// Sa taille à l'endroit, en points d'image.
    static func size(_ d: Data) -> CGSize? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? Double, let h = p[kCGImagePropertyPixelHeight] as? Double else { return nil }
        return (p[kCGImagePropertyOrientation] as? Int ?? 1) > 4 ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
    }
}
