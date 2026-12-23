import Foundation

/// Écrit l'ouvrage en document Word. Tout y est natif : styles de titre, numérotation, notes, légendes, tables et sections. On peut donc le reprendre, l'annoter et le rendre.
struct Word {
    private let v: Edition, o: Opus, s: Manuscript.Shape, fr: Bool, form: Form
    private var media: [(name: String, data: Data)] = [], pictures: [String: (rel: String, size: CGSize)] = [:], rels: [(id: String, type: String, to: String, out: Bool)] = [], links: [String: String] = [:]
    private var foot = "", counters = 0, nums = "", numId = 10, mark = 0, shot = 0, marks: [String: String] = [:]
    /// La largeur d'une ligne, en points.
    private let w: CGFloat, h: CGFloat, inner: CGFloat, outer: CGFloat, top: CGFloat, low: CGFloat, measure: CGFloat
    private let pages: [String: String]
    private var strict: Bool { ["academique", "revue", "rapport"].contains(s.style) }
    private var sans: Bool { ["moderne", "rapport"].contains(s.style) }
    /// Les titres se numérotent d'eux-mêmes dans Word : on peut en ajouter un sans tout reprendre.
    private var auto: Bool { strict && s.numbered && !s.numbering.isEmpty }

    static func docx(_ v: Edition) -> Data { var d = Word(v); return d.pack() }
    private init(_ v: Edition) {
        self.v = v; s = v.book.shape; fr = v.french; form = v.book.form
        // Le composeur donne la géométrie, et les numéros de page affichés en attendant que Word refasse la table.
        let t = Setter(v); t.compose(); o = t.opus; w = t.w; h = t.h; inner = t.inner; outer = t.outer; top = t.top; low = max(36, t.h - t.top - t.depth); measure = s.columns > 1 && s.flow ? (t.full - 24) / 2 : t.full
        var p: [String: String] = [:]; for e in t.entries { p[e.id] = e.folio.isEmpty ? "\(e.page)" : e.folio }; for g in t.pages { for a in g.anchors where p[a.id] == nil { p[a.id] = g.folio } }; pages = p
    }

    // MARK: Le texte

    private static func esc(_ s: String) -> String { String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.value >= 32 || $0 == "\t" || $0 == "\n" })).replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;") }
    private static func tw(_ p: CGFloat) -> Int { Int((p * 20).rounded()) }
    private func tongue(_ c: String) -> String { c.hasPrefix("fr") ? "fr-FR" : c.hasPrefix("en") ? "en-GB" : c.count == 2 ? "\(c)-\(c.uppercased())" : c }
    /// Un repère tel que Word l'admet : une lettre d'abord, quarante signes au plus.
    private mutating func spot(_ id: String) -> String { if let m = marks[id] { return m }; mark += 1; let m = "_Mind\(mark)"; marks[id] = m; return m }
    private mutating func bookmark(_ ids: [String], _ inside: String) -> String {
        var a = "", b = ""; for id in ids { let n = spot(id); let k = n.dropFirst(5); a += "<w:bookmarkStart w:id=\"\(k)\" w:name=\"\(n)\"/>"; b += "<w:bookmarkEnd w:id=\"\(k)\"/>" }; return a + inside + b
    }
    private static func run(_ t: String, _ props: String = "") -> String {
        guard !t.isEmpty else { return "" }; let p = props.isEmpty ? "" : "<w:rPr>\(ranged(props, text: true))</w:rPr>"
        return t.components(separatedBy: "\u{2028}").map { "<w:r>\(p)<w:t xml:space=\"preserve\">\(esc($0))</w:t></w:r>" }.joined(separator: "<w:r><w:br/></w:r>")
    }
    private static func field(_ code: String, _ shown: String, _ props: String = "") -> String {
        let p = props.isEmpty ? "" : "<w:rPr>\(ranged(props, text: true))</w:rPr>"
        return "<w:r>\(p)<w:fldChar w:fldCharType=\"begin\"/></w:r><w:r>\(p)<w:instrText xml:space=\"preserve\"> \(esc(code)) </w:instrText></w:r><w:r>\(p)<w:fldChar w:fldCharType=\"separate\"/></w:r>\(run(shown, props))<w:r>\(p)<w:fldChar w:fldCharType=\"end\"/></w:r>"
    }
    private mutating func ink(_ r: [Prose.Run], _ c: Opus.Chunk? = nil, extra: String = "") -> String {
        var out = ""
        for x in r {
            if let n = x.note {
                counters += 1; let k = counters, ends = s.notes != 0, body = ink(n, c), tag = ends ? "endnote" : "footnote", name = ends ? "Endnote" : "Footnote"
                foot += "<w:\(tag) w:id=\"\(k)\"><w:p><w:pPr><w:pStyle w:val=\"\(name)Text\"/></w:pPr><w:r><w:rPr><w:rStyle w:val=\"\(name)Reference\"/></w:rPr><w:\(tag)Ref/></w:r><w:r><w:t xml:space=\"preserve\"> </w:t></w:r>\(body)</w:p></w:\(tag)>"
                out += "<w:r><w:rPr><w:rStyle w:val=\"\(name)Reference\"/></w:rPr><w:\(tag)Reference w:id=\"\(k)\"/></w:r>"; continue
            }
            var p = extra
            if x.code { p += "<w:rFonts w:ascii=\"Menlo\" w:hAnsi=\"Menlo\" w:cs=\"Menlo\"/>" }; if x.bold { p += "<w:b/>" }; if x.italic { p += "<w:i/>" }; if x.strike { p += "<w:strike/>" }; if x.mark { p += "<w:highlight w:val=\"yellow\"/>" }; if x.sup { p += "<w:vertAlign w:val=\"superscript\"/>" }; if x.sub { p += "<w:vertAlign w:val=\"subscript\"/>" }
            if let l = c?.language, !l.isEmpty { p += "<w:lang w:val=\"\(tongue(l))\"/>" }
            let t = Self.run(x.text, p)
            if x.href.hasPrefix("#") { out += "<w:hyperlink w:anchor=\"\(spot(String(x.href.dropFirst())))\" w:history=\"1\">\(t)</w:hyperlink>" }
            else if !x.href.isEmpty { let id: String; if let k = links[x.href] { id = k } else { id = "rIdL\(links.count + 1)"; links[x.href] = id; rels.append((id, "hyperlink", x.href, true)) }; out += "<w:hyperlink r:id=\"\(id)\" w:history=\"1\">\(Self.run(x.text, "<w:rStyle w:val=\"Hyperlink\"/>" + p))</w:hyperlink>" }
            else { out += t }
        }
        return out
    }
    private func para(_ style: String, _ inside: String, _ props: String = "") -> String { "<w:p><w:pPr>" + (style.isEmpty ? "" : "<w:pStyle w:val=\"\(style)\"/>") + Self.ranged(props) + "</w:pPr>\(inside)</w:p>" }
    /// L'ordre des propriétés compte pour Word : chacune à son rang, d'où qu'elle vienne.
    private static let ranks: [String: Int] = Dictionary(uniqueKeysWithValues: ["rStyle", "rFonts", "b", "i", "caps", "strike", "noProof", "color", "kern", "sz", "szCs", "highlight", "u", "vertAlign", "lang", "pStyle", "keepNext", "keepLines", "widowControl", "numPr", "pBdr", "tabs", "spacing", "ind", "contextualSpacing", "jc", "outlineLvl", "sectPr"].enumerated().map { ($1, $0 * 2) })
    private static func ranged(_ s: String, text: Bool = false) -> String {
        guard !s.isEmpty else { return s }; var out: [(Int, String)] = [], rest = Substring(s)
        while let a = rest.range(of: "<w:"), case let name = String(rest[a.upperBound...].prefix { $0.isLetter }) {
            let head = rest[a.lowerBound...].firstIndex(of: ">")!, end = rest[rest.index(before: head)] == "/" ? rest.index(after: head) : rest.range(of: "</w:\(name)>")!.upperBound
            // « spacing » existe pour les lettres et pour les lignes : dans un caractère, il suit la couleur.
            out.append((text && name == "spacing" ? 15 : ranks[name] ?? 99, String(rest[a.lowerBound..<end]))); rest = rest[end...]
        }
        return out.enumerated().sorted { ($0.element.0, $0.offset) < ($1.element.0, $1.offset) }.map(\.element.1).joined()
    }
    private func num(_ id: Int, _ level: Int) -> String { "<w:numPr><w:ilvl w:val=\"\(level)\"/><w:numId w:val=\"\(id)\"/></w:numPr>" }

    // MARK: Un morceau

    private var restarts: [String: Int] = [:]
    private mutating func open(_ c: Opus.Chunk) -> String {
        let l = c.leaf, own = !l.title.clean.isEmpty, id = [c.id]; guard l.role.titled else { return "" }
        if l.role == .part {
            return (own ? para("PartNumber", Self.run(c.label)) : "") + para("PartTitle", bookmark(id, own ? ink(c.title, c) : Self.run(c.label)))
        }
        let counts = l.role == .chapter && s.numbered
        if auto, l.role == .chapter { return para("Heading1", bookmark(id, own ? ink(c.title, c) : ""), num(heads(c), 0)) }
        if l.role == .appendix { return para("Heading1", bookmark(id, Self.run(c.label + (own ? fr ? "\u{A0}: " : ": " : "")) + (own ? ink(c.title, c) : "")), auto ? num(0, 0) : "") }
        if counts, !own { return para("Heading1", bookmark(id, Self.run(c.label))) }
        guard own || !c.plain.isEmpty else { return "" }
        return (counts ? para("ChapterNumber", Self.run(["litteraire", "moderne"].contains(s.style) ? c.number : c.label)) : "") + para("Heading1", bookmark(id, ink(c.title, c)), auto ? num(0, 0) : "")
    }
    /// La numérotation des titres d'un morceau. Avec des lettres, chaque chapitre repart de I.
    private mutating func heads(_ c: Opus.Chunk) -> Int {
        guard s.numbering == "lettres" else { return 1 }; if let k = restarts[c.id] { return k }
        numId += 1; let k = numId; restarts[c.id] = k; nums += "<w:num w:numId=\"\(k)\"><w:abstractNumId w:val=\"0\"/><w:lvlOverride w:ilvl=\"1\"><w:startOverride w:val=\"1\"/></w:lvlOverride></w:num>"
        // Le premier niveau continue de compter les chapitres : il garde donc sa valeur en clair.
        return k
    }
    private mutating func body(_ c: Opus.Chunk) -> String {
        let l = c.leaf, poem = s.style == "poesie" || !l.role.titled || l.role == .part; var out = open(c), plain = true, waiting: [String] = [], h = 0, caption = ""
        for p in c.pieces {
            func held(_ x: String) -> String { let m = waiting; waiting = []; return m.isEmpty ? x : bookmark(m, x) }
            switch p {
            case .anchor(let a): waiting.append(a); continue
            case .gap: out += para(poem ? "Verse" : "BodyText", ""); plain = true
            case .heading(let n, let r):
                let own = h < c.heads.count && !c.made ? c.heads[h] : nil; h += 1; let deep = own.map(\.depth) ?? 1, style = "Heading\(min(6, s.numbering.isEmpty ? max(2, n) : deep + 1))"
                // Le numéro d'une annexe, « A.1 », reste écrit : la liste de Word ne compte que les chapitres.
                let counted = auto && own?.number.isEmpty == false && l.role != .appendix
                out += para(style, held(ink(counted ? own!.runs : r, c)), counted ? num(heads(c), min(8, deep)) : auto ? num(0, 0) : ""); plain = true
            case .paragraph(let r):
                let style = l.role == .dedication || l.role == .epigraph ? "Epigraph" : l.role == .part ? "PartText" : [.abstract, .foreign].contains(l.role) && s.flow ? "Abstract" : poem ? "Verse" : plain || s.airy ? "FirstParagraph" : "BodyText"
                out += para(style, held(ink(r, c))); plain = false
            case .entry(let r): out += para("Bibliography", held(ink(r, c))); plain = true
            case .quote(let q): for x in q { out += para("Quote", held(ink(x, c))) }; plain = true
            case .list(let items):
                var own: [Int: Int] = [:]
                for i in items {
                    var props = ""
                    switch i.mark {
                    case .bullet: props = num(2, min(8, i.depth)); own = own.filter { $0.key < i.depth }
                    case .number(let n):
                        if own[i.depth] == nil { numId += 1; own[i.depth] = numId; nums += "<w:num w:numId=\"\(numId)\"><w:abstractNumId w:val=\"2\"/><w:lvlOverride w:ilvl=\"\(min(8, i.depth))\"><w:startOverride w:val=\"\(n)\"/></w:lvlOverride></w:num>" }
                        props = num(own[i.depth]!, min(8, i.depth)); own = own.filter { $0.key <= i.depth }
                    case .task(let d): out += para("ListParagraph", held(Self.run(d ? "☑\u{2002}" : "☐\u{2002}") + ink(i.runs, c)), "<w:ind w:left=\"\(360 * (i.depth + 1))\" w:hanging=\"360\"/>"); continue
                    }
                    out += para("ListParagraph", held(ink(i.runs, c)), props)
                }
                plain = true
            case .code(let t): out += para("Code", held(t.components(separatedBy: "\n").map { Self.run($0.isEmpty ? " " : $0) }.joined(separator: "<w:r><w:br/></w:r>"))); plain = true
            case .rule: out += para("Ornament", Self.run(s.ornament.isEmpty ? " " : s.ornament)); plain = true
            case .image(let f, let r):
                guard let d = picture(f) else { continue }; let ratio = d.size.height / max(1, d.size.width); var iw = min(measure, d.size.width * 0.6), ih = iw * ratio; let most = (h_() * 0.78); if ih > most { ih = most; iw = ih / ratio }
                shot += 1; let cx = Int(iw * 12700), cy = Int(ih * 12700), alt = Self.esc(Prose.plain(r))
                out += para("Figure", "<w:r><w:drawing><wp:inline distT=\"0\" distB=\"0\" distL=\"0\" distR=\"0\"><wp:extent cx=\"\(cx)\" cy=\"\(cy)\"/><wp:docPr id=\"\(shot)\" name=\"Image \(shot)\" descr=\"\(alt)\"/><wp:cNvGraphicFramePr><a:graphicFrameLocks noChangeAspect=\"1\"/></wp:cNvGraphicFramePr><a:graphic><a:graphicData uri=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"><pic:pic><pic:nvPicPr><pic:cNvPr id=\"\(shot)\" name=\"Image \(shot)\" descr=\"\(alt)\"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed=\"\(d.rel)\"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"\(cx)\" cy=\"\(cy)\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r>", r.isEmpty ? "" : "<w:keepNext/>")
                if !r.isEmpty { out += para("Caption", held(legend(r, c, "Figure"))) }; plain = true
            case .caption(let r): caption = para("Caption", held(legend(r, c, fr ? "Tableau" : "Table")), "<w:keepNext/>"); out += caption
            case .table(let t): out += grid(t, c) + para("TableAfter", ""); plain = true
            }
        }
        // Un repère resté sans texte se pose à la fin.
        if !waiting.isEmpty { out += para("BodyText", bookmark(waiting, "")) }
        return out
    }
    private func h_() -> CGFloat { h - top - low }
    /// « Figure 3 – Légende » : le chiffre est un champ, Word renumérote tout seul et dresse la liste des figures.
    private mutating func legend(_ r: [Prose.Run], _ c: Opus.Chunk, _ name: String) -> String {
        guard s.captions > 0, let f = r.first, f.bold, f.text.hasPrefix(name + " ") else { return ink(r, c) }
        let n = String(f.text.dropFirst(name.count + 1)), parts = n.components(separatedBy: "."), last = parts.last!, lead = parts.dropLast().joined(separator: ".")
        return Self.run(name + " " + (lead.isEmpty ? "" : lead + "."), "<w:b/>") + Self.field("SEQ \(name) \\* ARABIC" + (last == "1" ? " \\r 1" : ""), last, "<w:b/>") + ink(Array(r.dropFirst()), c)
    }
    private mutating func picture(_ f: String) -> (rel: String, size: CGSize)? {
        if let p = pictures[f] { return p }
        guard let i = Negative.office(v.picture(f)), let z = Negative.size(i.data) else { return nil }
        let name = "image\(media.count + 1).\(i.ext)", rel = "rIdI\(media.count + 1)"; media.append((name, i.data)); rels.append((rel, "image", "media/\(name)", false)); pictures[f] = (rel, z); return (rel, z)
    }
    private mutating func grid(_ t: [[[Prose.Run]]], _ c: Opus.Chunk) -> String {
        let cols = max(1, t.map(\.count).max() ?? 1), wide = Self.tw(measure)
        // Chaque colonne reçoit une part à la mesure de ce qu'elle contient.
        let long = (0..<cols).map { j in Double(min(60, max(5, t.map { $0.indices.contains(j) ? Prose.plain($0[j]).count : 0 }.max() ?? 5))) }, sum = long.reduce(0, +), widths = long.map { Int(Double(wide) * $0 / sum) }
        let figures = (0..<cols).map { j in t.count > 1 && t.dropFirst().allSatisfy { r in guard r.indices.contains(j) else { return true }; let x = Prose.plain(r[j]).clean; return x.isEmpty || x.range(of: "^[-−+]?[0-9][0-9\\s\u{A0}\u{202F}.,]*\\s?[%€$°]?$", options: .regularExpression) != nil } }
        let line = { (n: String, z: Int) in "<w:\(n) w:val=\"single\" w:sz=\"\(z)\" w:space=\"0\" w:color=\"000000\"/>" }
        var out = "<w:tbl><w:tblPr><w:tblStyle w:val=\"TableMind\"/><w:tblW w:w=\"\(wide)\" w:type=\"dxa\"/><w:tblBorders>\(line("top", 8))\(line("bottom", 8))</w:tblBorders><w:tblLayout w:type=\"fixed\"/><w:tblCellMar><w:left w:w=\"60\" w:type=\"dxa\"/><w:right w:w=\"60\" w:type=\"dxa\"/></w:tblCellMar><w:tblLook w:val=\"0420\" w:firstRow=\"1\" w:lastRow=\"0\" w:firstColumn=\"0\" w:lastColumn=\"0\" w:noHBand=\"0\" w:noVBand=\"1\"/></w:tblPr><w:tblGrid>" + widths.map { "<w:gridCol w:w=\"\($0)\"/>" }.joined() + "</w:tblGrid>"
        for (k, r) in t.enumerated() {
            out += "<w:tr><w:trPr><w:cantSplit/>" + (k == 0 ? "<w:tblHeader/>" : "") + "</w:trPr>"
            for j in 0..<cols { let cell = r.indices.contains(j) ? ink(r[j].map { var x = $0; if k == 0 { x.bold = true }; return x }, c) : ""; out += "<w:tc><w:tcPr><w:tcW w:w=\"\(widths[j])\" w:type=\"dxa\"/>" + (k == 0 ? "<w:tcBorders>\(line("bottom", 6))</w:tcBorders>" : "") + "</w:tcPr>" + para("TableText", cell, (k == 0 ? "<w:keepNext/>" : "") + (figures[j] ? "<w:jc w:val=\"right\"/>" : "")) + "</w:tc>" }
            out += "</w:tr>"
        }
        return out + "</w:tbl>"
    }

    // MARK: Les tables

    private mutating func contents(short: Bool = false) -> String {
        let deep = short ? 1 : max(1, s.depth); var rows: [(name: String, id: String, level: Int)] = []
        for c in o.chunks where c.leaf.role.titled && !(s.flow && [.abstract, .foreign].contains(c.leaf.role)) {
            let own = !c.leaf.title.clean.isEmpty, name = c.leaf.role == .part ? (own ? c.plain : c.label) : c.leaf.role == .chapter && auto ? "\(level(0, c.number)) \(c.plain)" : c.leaf.role == .appendix ? c.label + (own ? "\u{A0}: \(c.plain)" : "") : c.plain.isEmpty ? c.label : c.plain
            rows.append((name, c.id, 1)); for x in c.heads where x.depth < deep { rows.append(((x.number.isEmpty ? "" : x.number + " ") + Prose.plain(x.runs.filter { $0.note == nil }), x.id, x.depth + 1)) }
        }
        return table(fr ? short ? "Sommaire" : "Table des matières" : short ? "Outline" : "Contents", "TOC \\o \"1-\(deep)\" \\h \\z \\u", rows)
    }
    private mutating func plates(_ list: [Opus.Plate], _ title: String, _ label: String) -> String { table(title, "TOC \\h \\z \\c \"\(label)\"", list.map { ($0.label + "\u{A0}– " + Prose.plain($0.runs), $0.id, 0) }) }
    private mutating func table(_ title: String, _ code: String, _ rows: [(name: String, id: String, level: Int)]) -> String {
        var out = para("ContentsHeading", Self.run(title))
        for (k, r) in rows.enumerated() {
            let from = k == 0 ? "<w:r><w:fldChar w:fldCharType=\"begin\"/></w:r><w:r><w:instrText xml:space=\"preserve\"> \(Self.esc(code)) </w:instrText></w:r><w:r><w:fldChar w:fldCharType=\"separate\"/></w:r>" : "", to = k == rows.count - 1 ? "<w:r><w:fldChar w:fldCharType=\"end\"/></w:r>" : "", at = spot(r.id)
            out += para(r.level == 0 ? "TableofFigures" : "TOC\(r.level)", from + "<w:hyperlink w:anchor=\"\(at)\" w:history=\"1\">\(Self.run(r.name))<w:r><w:tab/></w:r>\(Self.field("PAGEREF \(at) \\h", pages[r.id] ?? pages[String(r.id.dropFirst(5))] ?? "1"))</w:hyperlink>" + to)
        }
        return out
    }
    private func level(_ n: Int, _ number: String) -> String { s.style == "academique" ? "\(form.unit(fr)) \(number)." : s.style == "revue" ? "\(number)." : number }

    // MARK: La page de titre

    private mutating func front() -> String {
        guard form.scholarly else {
            var out = para("TitleAuthor", Self.run(v.author.clean)) + para("Title", ink(Prose.runs(v.name))); if v.author.clean.isEmpty { out = para("Title", ink(Prose.runs(v.name))) }
            if !v.book.subtitle.clean.isEmpty { out += para("Subtitle", ink(Prose.runs(v.book.subtitle.clean))) }; if !v.book.publisher.clean.isEmpty { out += para("TitleText", Self.run(v.book.publisher.clean), "<w:spacing w:before=\"2400\"/>") }
            return out
        }
        var out = "", gap = 0.0; let step = form == .paper ? 0.0 : 1.35 * 12 * 20
        for l in o.frontispiece {
            let air = gap > 0 ? "<w:spacing w:before=\"\(Int(gap * step * 1.4))\"/>" : ""; if case .gap = l {} else { gap = 0 }
            switch l {
            case .gap(let n): gap = n
            case .house(let s): out += para("TitleHouse", ink(Prose.runs(s)), air); case .small(let s): out += para("TitleSmall", ink(Prose.runs(s)), air); case .mention(let s): out += para("TitleMention", Self.run(s), air); case .title(let s): out += para("Title", ink(Prose.runs(s)), air); case .subtitle(let s): out += para("Subtitle", ink(Prose.runs(s)), air)
            case .author(let s): out += para("TitleAuthor", Self.run(s), air); case .plain(let s): out += para("TitleText", ink(Prose.runs(s)), air); case .heading(let s): out += para("TitleLabel", Self.run(s), air); case .person(let a, let b): out += para("TitleText", Self.run(a, "<w:b/>") + Self.run(b.isEmpty ? "" : ", " + b), air)
            }
        }
        return out
    }

    // MARK: Les sections

    /// `bare` : ni titre courant ni folio. `first` : la première page de la section n'a pas de titre courant.
    private func section(_ kind: String, bare: Bool = false, format: String = "", start: Int? = nil, columns: Int = 1, silent: Bool = false) -> String {
        let run = bare ? "Bare" : "Full"
        var p = ""; for (t, n) in [("default", "Odd"), ("even", "Even"), ("first", "First")] { p += "<w:headerReference w:type=\"\(t)\" r:id=\"rIdH\(run)\(n)\"/>" }; for (t, n) in [("default", "Odd"), ("even", "Even"), ("first", "First")] { p += "<w:footerReference w:type=\"\(t)\" r:id=\"rIdF\(run)\(n)\"/>" }
        let each = !s.running && !s.flow ? "<w:numRestart w:val=\"eachSect\"/>" : ""
        p += s.notes == 0 ? each.isEmpty ? "" : "<w:footnotePr>\(each)</w:footnotePr>" : "<w:endnotePr><w:numFmt w:val=\"decimal\"/>\(s.notes == 2 ? "" : each)</w:endnotePr>"
        p += "<w:type w:val=\"\(kind)\"/><w:pgSz w:w=\"\(Self.tw(w))\" w:h=\"\(Self.tw(h))\"/><w:pgMar w:top=\"\(Self.tw(top))\" w:right=\"\(Self.tw(outer))\" w:bottom=\"\(Self.tw(low))\" w:left=\"\(Self.tw(s.margin > 0 ? inner - s.bind * 72 / 25.4 : inner))\" w:header=\"\(Self.tw(top * 0.5))\" w:footer=\"\(Self.tw(low * 0.45))\" w:gutter=\"\(Self.tw(s.margin > 0 ? s.bind * 72 / 25.4 : 0))\"/>"
        if !format.isEmpty || start != nil { p += "<w:pgNumType" + (format.isEmpty ? "" : " w:fmt=\"\(format)\"") + (start.map { " w:start=\"\($0)\"" } ?? "") + "/>" }
        p += "<w:cols" + (columns > 1 ? " w:num=\"\(columns)\"" : "") + " w:space=\"480\"/>"
        if silent, s.notes == 2 { p += "<w:noEndnote/>" }
        return "<w:sectPr>\(p)<w:titlePg/></w:sectPr>"
    }
    /// La description d'une section se glisse dans son dernier paragraphe, sans en ajouter un vide.
    private static func closed(_ text: String, _ sect: String) -> String {
        guard text.hasSuffix("</w:p>"), let a = text.range(of: "<w:p><w:pPr>", options: .backwards), let b = text.range(of: "</w:pPr>", range: a.upperBound..<text.endIndex) else { return text + "<w:p><w:pPr>\(sect)</w:pPr></w:p>" }
        return text.replacingCharacters(in: b.lowerBound..<b.lowerBound, with: sect)
    }
    private mutating func document() -> String {
        // Une section se décrit dans son dernier paragraphe : la dernière de toutes, à la fin du corps.
        var parts: [(text: String, sect: (String) -> String)] = []; let right = s.duplex ? "oddPage" : "nextPage", me = self
        if s.flow {
            var top = front(), rest = ""; for c in o.chunks where c.leaf.id != "notes" { if [.abstract, .foreign].contains(c.leaf.role) { top += self.abstract(c) } else { rest += body(c) } }
            if s.columns > 1 { return Self.closed(top, me.section("nextPage")) + rest + me.section("continuous", columns: s.columns) }
            return top + rest + me.section("nextPage")
        }
        let door = form.scholarly ? 5 : 1; parts.append((front(), { _ in me.section("nextPage", bare: true) }))
        if !form.scholarly {
            let year = v.book.year.clean.isEmpty ? "\(Calendar.current.component(.year, from: Date()))" : v.book.year.clean, legal = [v.author.clean.isEmpty ? "© \(year)" : "© \(v.author.clean), \(year)", v.book.rights.clean.isEmpty ? fr ? "Tous droits réservés." : "All rights reserved." : v.book.rights.clean, v.book.isbn.clean.isEmpty ? "" : "ISBN\u{A0}: \(v.book.isbn.clean)"].filter { !$0.isEmpty }
            parts.append((legal.map { para("Legal", Self.run($0)) }.joined(), { _ in me.section("nextPage", bare: true) }))
        }
        var sung = false, numbered = false, begun = false
        func lists(_ d: inout Word) -> [String] {
            var l: [String] = []; if d.s.toc == 1 || d.s.toc == 3 { l.append(d.contents(short: d.s.toc == 3)) }
            if d.s.figures, !d.o.figures.isEmpty { l.append(d.plates(d.o.figures, d.fr ? "Table des figures" : "List of figures", "Figure")) }
            if d.s.tables, !d.o.tables.isEmpty { l.append(d.plates(d.o.tables, d.fr ? "Liste des tableaux" : "List of tables", d.fr ? "Tableau" : "Table")) }; return l
        }
        func pose(_ text: String, _ kind: String, bare: Bool = false, body: Bool = false, last: Bool = false) {
            var format = "", start: Int?
            if s.roman { format = body ? "decimal" : "lowerRoman"; if body, !numbered { numbered = true; start = 1 } }
            parts.append((text, { [format, start] _ in me.section(kind, bare: bare, format: format, start: start, silent: !last) }))
        }
        for c in o.chunks {
            let rank = form.rank(c.leaf.role); if rank > door, !sung { sung = true; for l in lists(&self) { pose(l, right) } }
            if rank >= 10 { begun = true }
            if c.leaf.id == "notes" { pose(para("Heading1", Self.run("Notes")), s.recto ? right : "nextPage", body: begun, last: true); continue }
            let quiet = [.dedication, .epigraph, .part].contains(c.leaf.role); pose(body(c), quiet || s.recto ? right : "nextPage", bare: quiet, body: begun)
        }
        if !sung { for l in lists(&self) { pose(l, right) } }
        if s.toc > 1 { pose(contents(), right, body: true) }
        return parts.enumerated().map { i, p in i == parts.count - 1 ? p.text + p.sect("") : Self.closed(p.text, p.sect("")) }.joined()
    }
    private mutating func abstract(_ c: Opus.Chunk) -> String {
        c.pieces.enumerated().map { k, p in if case .paragraph(let r) = p { return para("Abstract", (k == 0 ? bookmark([c.id], Self.run(c.plain + ". ", "<w:b/>")) : "") + ink(r, c)) }; return "" }.joined()
    }

    // MARK: Les styles

    private func styles() -> String {
        let f = Self.esc(s.font), z = Int((s.size * 2).rounded()), head = sans ? "Avenir Next" : f, line = Int((240 * s.lead / 1.15).rounded()), step = Self.tw(s.size * s.lead), left = strict || ["moderne", "essai", "poesie"].contains(s.style), centre = "<w:jc w:val=\"center\"/>", both = s.ragged ? "" : "<w:jc w:val=\"both\"/>", bold = ["classique", "litteraire", "poesie"].contains(s.style) ? "" : "<w:b/>", italic = ["litteraire", "poesie"].contains(s.style) ? "<w:i/>" : "", hf = "<w:rFonts w:ascii=\"\(head)\" w:hAnsi=\"\(head)\" w:cs=\"\(head)\" w:eastAsia=\"\(head)\"/>"
        func pt(_ k: CGFloat) -> String { let n = Int((s.size * k * 2).rounded()); return "<w:sz w:val=\"\(n)\"/><w:szCs w:val=\"\(n)\"/>" }
        func style(_ id: String, _ name: String, on: String = "Normal", next: String = "", p: String = "", r: String = "", link: Bool = false) -> String { "<w:style w:type=\"paragraph\" w:styleId=\"\(id)\"\(link ? " w:customStyle=\"1\"" : "")><w:name w:val=\"\(name)\"/>" + (id == "Normal" ? "" : "<w:basedOn w:val=\"\(on)\"/>") + (next.isEmpty ? "" : "<w:next w:val=\"\(next)\"/>") + "<w:qFormat/><w:pPr>\(Self.ranged(p))</w:pPr><w:rPr>\(Self.ranged(r, text: true))</w:rPr></w:style>" }
        var l: [String] = []
        l.append(style("Normal", "Normal", p: "<w:widowControl/>"))
        l.append(style("BodyText", "Body Text", p: "<w:spacing w:before=\"0\" w:after=\"\(s.airy ? step / 2 : 0)\"/><w:ind w:firstLine=\"\(s.airy ? 0 : Self.tw(s.size * 1.35))\"/>\(both)"))
        l.append(style("FirstParagraph", "First Paragraph", on: "BodyText", next: "BodyText", p: "<w:ind w:firstLine=\"0\"/>", link: true))
        l.append(style("Verse", "Vers", p: "<w:jc w:val=\"left\"/>", link: true))
        // Les titres : le premier ouvre un chapitre, les suivants des sections.
        let one: (Int, Int, CGFloat) = s.flow ? (s.style == "revue" ? step : step * 2, step / 3, s.style == "revue" ? 1.15 : 1.4) : strict ? (0, step, s.style == "rapport" ? 1.9 : 1.6) : (s.style == "poesie" ? step * 2 : step * 4, step * 3, s.style == "litteraire" ? 1.5 : 1.85)
        l.append(style("Heading1", "heading 1", next: "FirstParagraph", p: "<w:keepNext/><w:keepLines/><w:spacing w:before=\"\(one.0)\" w:after=\"\(one.1)\" w:line=\"264\" w:lineRule=\"auto\"/>\(left ? "" : centre)<w:outlineLvl w:val=\"0\"/>", r: hf + bold + italic + pt(one.2)))
        for (k, big) in [(2, strict ? 1.32 : 1.2), (3, strict ? 1.15 : 1.05), (4, 1.0), (5, 1.0), (6, 1.0)] as [(Int, CGFloat)] { l.append(style("Heading\(k)", "heading \(k)", next: "FirstParagraph", p: "<w:keepNext/><w:keepLines/><w:spacing w:before=\"\(k == 2 ? step : step * 3 / 4)\" w:after=\"\(step / 3)\" w:line=\"264\" w:lineRule=\"auto\"/>\(left || k > 2 ? "" : centre)<w:outlineLvl w:val=\"\(k - 1)\"/>", r: hf + (strict ? k < 5 ? "<w:b/>" : "" : k == 2 ? "<w:b/>" : "") + (strict ? k > 3 ? "<w:i/>" : "" : k > 2 ? "<w:i/>" : "") + pt(big))) }
        l.append(style("ChapterNumber", "Numéro de chapitre", next: "Heading1", p: "<w:keepNext/><w:spacing w:before=\"\(step * 3)\" w:after=\"0\"/>\(left ? "" : centre)", r: hf + (s.style == "moderne" || s.style == "litteraire" ? pt(1.5) : "<w:caps/><w:spacing w:val=\"24\"/>" + pt(0.82)) + "<w:color w:val=\"595959\"/>", link: true))
        l.append(style("PartNumber", "Numéro de partie", next: "PartTitle", p: "<w:keepNext/><w:spacing w:before=\"\(s.flow ? step * 3 / 2 : step * 8)\" w:after=\"\(step / 2)\"/>\(left ? "" : centre)", r: hf + "<w:caps/><w:spacing w:val=\"24\"/>\(pt(0.9))<w:color w:val=\"595959\"/>", link: true))
        l.append(style("PartTitle", "Titre de partie", next: "PartText", p: "<w:keepNext/><w:keepLines/>\(left ? "" : centre)<w:outlineLvl w:val=\"0\"/>", r: hf + (strict || sans ? "<w:b/>" : "") + pt(s.flow ? 1.3 : 2.2), link: true)); l.append(style("PartText", "Texte de partie", p: "<w:spacing w:before=\"\(step)\"/>\(left ? "" : centre)", link: true))
        l.append(style("Quote", "Quote", p: "<w:spacing w:before=\"\(step / 3)\" w:after=\"\(step / 3)\"\(strict && s.lead > 1.45 ? " w:line=\"264\" w:lineRule=\"auto\"" : "")/><w:ind w:left=\"\(Self.tw(s.size * 1.8))\" w:right=\"\(Self.tw(s.size * 1.8))\"/>\(both)", r: pt(strict ? 0.92 : 0.95)))
        l.append(style("Epigraph", "Épigraphe", p: "<w:spacing w:before=\"\(step)\"/><w:ind w:left=\"\(Self.tw(measure * 0.35))\"/><w:jc w:val=\"right\"/>", r: "<w:i/>", link: true)); l.append(style("Ornament", "Ornement", p: "<w:keepNext/><w:spacing w:before=\"\(step)\" w:after=\"\(step)\"/>\(centre)", link: true))
        l.append(style("Code", "Code", p: "<w:spacing w:before=\"120\" w:after=\"120\" w:line=\"252\" w:lineRule=\"auto\"/><w:ind w:left=\"240\"/><w:jc w:val=\"left\"/>", r: "<w:rFonts w:ascii=\"Menlo\" w:hAnsi=\"Menlo\" w:cs=\"Menlo\"/><w:noProof/>" + pt(0.8), link: true))
        l.append(style("Figure", "Figure", p: "<w:spacing w:before=\"\(step / 2)\" w:after=\"80\" w:line=\"240\" w:lineRule=\"auto\"/>\(centre)", link: true)); l.append(style("Caption", "caption", p: "<w:spacing w:before=\"80\" w:after=\"\(step / 2)\" w:line=\"252\" w:lineRule=\"auto\"/>\(centre)", r: (strict ? "" : "<w:i/>") + pt(0.86)))
        l.append(style("TableText", "Texte de tableau", p: "<w:spacing w:before=\"40\" w:after=\"40\" w:line=\"247\" w:lineRule=\"auto\"/><w:jc w:val=\"left\"/>", r: pt(0.88), link: true)); l.append(style("TableAfter", "Après un tableau", p: "<w:spacing w:before=\"0\" w:after=\"0\" w:line=\"240\" w:lineRule=\"auto\"/>", r: pt(0.7), link: true))
        l.append(style("ListParagraph", "List Paragraph", p: "<w:spacing w:before=\"0\" w:after=\"\(s.airy ? 60 : 0)\"/><w:contextualSpacing/>\(both)")); l.append(style("Bibliography", "Bibliography", p: "<w:spacing w:before=\"0\" w:after=\"120\" w:line=\"264\" w:lineRule=\"auto\"/><w:ind w:left=\"\(Self.tw(s.size * 1.9))\" w:hanging=\"\(Self.tw(s.size * 1.9))\"/><w:jc w:val=\"left\"/>"))
        l.append(style("Abstract", "Résumé", p: "<w:spacing w:before=\"0\" w:after=\"100\" w:line=\"252\" w:lineRule=\"auto\"/><w:ind w:left=\"\(s.columns > 1 ? 0 : 340)\" w:right=\"\(s.columns > 1 ? 0 : 340)\"/>\(both)", r: pt(0.92), link: true))
        for t in ["footnote", "endnote"] { l.append(style("\(t.capitalized)Text", "\(t) text", p: "<w:spacing w:before=\"0\" w:after=\"20\" w:line=\"240\" w:lineRule=\"auto\"/>\(both)", r: pt(0.82))); l.append("<w:style w:type=\"character\" w:styleId=\"\(t.capitalized)Reference\"><w:name w:val=\"\(t) reference\"/><w:rPr><w:vertAlign w:val=\"superscript\"/></w:rPr></w:style>") }
        l.append("<w:style w:type=\"character\" w:styleId=\"Hyperlink\"><w:name w:val=\"Hyperlink\"/><w:rPr><w:color w:val=\"1F4E79\"/><w:u w:val=\"single\"/></w:rPr></w:style>")
        let tab = "<w:tabs><w:tab w:val=\"right\" w:leader=\"dot\" w:pos=\"\(Self.tw(s.columns > 1 && s.flow ? measure * 2 + 24 : measure))\"/></w:tabs>"
        l.append(style("ContentsHeading", "Titre de table", next: "Normal", p: "<w:keepNext/><w:spacing w:before=\"\(one.0)\" w:after=\"\(one.1)\" w:line=\"264\" w:lineRule=\"auto\"/>\(left ? "" : centre)", r: hf + bold + italic + pt(one.2), link: true))
        for k in 1...4 { l.append(style("TOC\(k)", "toc \(k)", next: "Normal", p: "\(tab)<w:spacing w:before=\"\(k == 1 && s.depth > 1 ? 120 : 0)\" w:after=\"40\" w:line=\"264\" w:lineRule=\"auto\"/><w:ind w:left=\"\((k - 1) * 320)\" w:right=\"560\"/><w:jc w:val=\"left\"/>", r: k == 1 && strict ? "<w:b/>" : "")) }; l.append(style("TableofFigures", "table of figures", p: "\(tab)<w:spacing w:after=\"40\" w:line=\"264\" w:lineRule=\"auto\"/><w:ind w:right=\"560\"/><w:jc w:val=\"left\"/>"))
        // La page de titre.
        let mid = s.style == "rapport" || s.flow && s.columns < 2 ? "" : !form.scholarly && left ? "" : centre, rule = form.scholarly && s.style == "academique" && form != .paper
        l.append(style("Title", "Title", next: "Subtitle", p: (rule ? "<w:pBdr><w:top w:val=\"single\" w:sz=\"6\" w:space=\"12\" w:color=\"000000\"/>\(v.book.subtitle.clean.isEmpty ? "<w:bottom w:val=\"single\" w:sz=\"6\" w:space=\"12\" w:color=\"000000\"/>" : "")</w:pBdr>" : "") + "<w:spacing w:before=\"\(form.scholarly ? 0 : step * 6)\" w:after=\"160\" w:line=\"259\" w:lineRule=\"auto\"/>\(mid)", r: hf + (form.scholarly || !bold.isEmpty ? "<w:b/>" : "") + "<w:sz w:val=\"\(form == .paper ? 38 : form.scholarly ? 48 : 60)\"/>"))
        l.append(style("Subtitle", "Subtitle", next: "BodyText", p: (rule ? "<w:pBdr><w:bottom w:val=\"single\" w:sz=\"6\" w:space=\"12\" w:color=\"000000\"/></w:pBdr>" : "") + "<w:spacing w:after=\"160\" w:line=\"264\" w:lineRule=\"auto\"/>\(mid)", r: hf + "<w:i/>" + pt(1.25)))
        for (id, name, r, after) in [("TitleHouse", "Titre : établissement", "<w:b/>" + pt(1.25), 40), ("TitleSmall", "Titre : détail", pt(0.95) + "<w:color w:val=\"595959\"/>", 20), ("TitleMention", "Titre : mention", "<w:b/><w:caps/><w:spacing w:val=\"40\"/>" + pt(1.3), 60), ("TitleAuthor", "Titre : auteur", (form.scholarly ? "<w:b/>" : "") + pt(1.25), 60), ("TitleText", "Titre : texte", "", 20), ("TitleLabel", "Titre : intitulé", "<w:caps/><w:spacing w:val=\"20\"/>" + pt(0.8) + "<w:color w:val=\"595959\"/>", 20)] { l.append(style(id, name, p: "<w:spacing w:before=\"\(id == "TitleLabel" ? 160 : 0)\" w:after=\"\(after)\" w:line=\"264\" w:lineRule=\"auto\"/>\(mid)", r: hf + r, link: true)) }
        l.append(style("Legal", "Mentions", p: "<w:spacing w:after=\"40\" w:line=\"252\" w:lineRule=\"auto\"/>", r: pt(0.8), link: true)); l.append(style("Header", "header", p: "<w:spacing w:line=\"240\" w:lineRule=\"auto\"/>", r: hf + (sans ? "" : "<w:i/>") + pt(0.84) + "<w:color w:val=\"595959\"/>")); l.append(style("Footer", "footer", p: "<w:spacing w:line=\"240\" w:lineRule=\"auto\"/>", r: hf + pt(0.86)))
        l.append("<w:style w:type=\"table\" w:default=\"1\" w:styleId=\"TableNormal\"><w:name w:val=\"Normal Table\"/><w:tblPr><w:tblInd w:w=\"0\" w:type=\"dxa\"/><w:tblCellMar><w:top w:w=\"0\" w:type=\"dxa\"/><w:left w:w=\"108\" w:type=\"dxa\"/><w:bottom w:w=\"0\" w:type=\"dxa\"/><w:right w:w=\"108\" w:type=\"dxa\"/></w:tblCellMar></w:tblPr></w:style><w:style w:type=\"table\" w:customStyle=\"1\" w:styleId=\"TableMind\"><w:name w:val=\"Tableau Mind\"/><w:basedOn w:val=\"TableNormal\"/></w:style>")
        l[0] = l[0].replacingOccurrences(of: "w:styleId=\"Normal\"", with: "w:default=\"1\" w:styleId=\"Normal\"")
        return "\(Self.top)<w:styles \(Self.space)><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii=\"\(f)\" w:hAnsi=\"\(f)\" w:cs=\"\(f)\" w:eastAsia=\"\(f)\"/><w:sz w:val=\"\(z)\"/><w:szCs w:val=\"\(z)\"/><w:lang w:val=\"\(tongue(v.book.language))\" w:eastAsia=\"\(tongue(v.book.language))\" w:bidi=\"ar-SA\"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:before=\"0\" w:after=\"0\" w:line=\"\(line)\" w:lineRule=\"auto\"/></w:pPr></w:pPrDefault></w:docDefaults>\(l.joined())</w:styles>"
    }
    private func numbering() -> String {
        func lvl(_ i: Int, _ fmt: String, _ text: String, _ p: String, suff: String = "tab", link: String = "", r: String = "") -> String { "<w:lvl w:ilvl=\"\(i)\"><w:start w:val=\"1\"/><w:numFmt w:val=\"\(fmt)\"/>\(link)<w:suff w:val=\"\(suff)\"/><w:lvlText w:val=\"\(Self.esc(text))\"/><w:lvlJc w:val=\"left\"/><w:pPr>\(p)</w:pPr><w:rPr>\(r)</w:rPr></w:lvl>" }
        let letters = s.numbering == "lettres", none = "<w:ind w:left=\"0\" w:firstLine=\"0\"/>"
        var a = lvl(0, "decimal", level(0, "%1"), none, suff: "space")
        for i in 1...8 { a += letters ? lvl(i, ["", "upperRoman", "upperLetter", "decimal", "lowerLetter"][safe: i] ?? "none", ["", "%2.", "%3.", "%4.", "%5)"][safe: i] ?? "", none, suff: "space") : i > 4 ? lvl(i, "none", "", none, suff: "nothing") : lvl(i, "decimal", (1...(i + 1)).map { "%\($0)" }.joined(separator: "."), none, suff: "space") }
        let b = (0..<9).map { i in lvl(i, "bullet", i % 2 == 0 ? "•" : "–", "<w:ind w:left=\"\(360 * (i + 1))\" w:hanging=\"280\"/>") }.joined(), n = (0..<9).map { i in lvl(i, "decimal", "%\(i + 1).", "<w:ind w:left=\"\(400 * (i + 1))\" w:hanging=\"360\"/>") }.joined()
        return "\(Self.top)<w:numbering \(Self.space)><w:abstractNum w:abstractNumId=\"0\"><w:multiLevelType w:val=\"multilevel\"/>\(a)</w:abstractNum><w:abstractNum w:abstractNumId=\"1\"><w:multiLevelType w:val=\"hybridMultilevel\"/>\(b)</w:abstractNum><w:abstractNum w:abstractNumId=\"2\"><w:multiLevelType w:val=\"multilevel\"/>\(n)</w:abstractNum><w:num w:numId=\"1\"><w:abstractNumId w:val=\"0\"/></w:num><w:num w:numId=\"2\"><w:abstractNumId w:val=\"1\"/></w:num>\(nums)</w:numbering>"
    }

    // MARK: Le paquet

    private static let top = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
    private static let space = "xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\" xmlns:wp=\"http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing\" xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:pic=\"http://schemas.openxmlformats.org/drawingml/2006/picture\""
    private mutating func pack() -> Data {
        let doc = document(), base = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/", office = "application/vnd.openxmlformats-officedocument.wordprocessingml."
        var z = Satchel(), parts: [(String, String, String)] = [("styles", styles(), "styles"), ("numbering", numbering(), "numbering"), ("settings", "", "settings")]
        parts[2].1 = "\(Self.top)<w:settings \(Self.space)><w:zoom w:percent=\"100\"/>" + (s.duplex && !s.flow ? "<w:mirrorMargins/>" : "") + "<w:defaultTabStop w:val=\"708\"/>" + (s.hyphens && !s.ragged ? "<w:autoHyphenation/><w:consecutiveHyphenLimit w:val=\"2\"/>" : "") + (s.duplex && s.heads && !s.flow ? "<w:evenAndOddHeaders/>" : "") + "<w:characterSpacingControl w:val=\"doNotCompress\"/>" + (o.chunks.count > 1 && (s.toc != 0 || s.figures || s.tables) && !s.flow ? "<w:updateFields w:val=\"true\"/>" : "") + (s.notes == 0 ? "<w:footnotePr><w:footnote w:id=\"-1\"/><w:footnote w:id=\"0\"/></w:footnotePr>" : "<w:endnotePr>\(s.flow ? "" : "<w:pos w:val=\"sectEnd\"/>")<w:numFmt w:val=\"decimal\"/><w:endnote w:id=\"-1\"/><w:endnote w:id=\"0\"/></w:endnotePr>") + "<w:compat><w:compatSetting w:name=\"compatibilityMode\" w:uri=\"http://schemas.microsoft.com/office/word\" w:val=\"15\"/></w:compat><w:themeFontLang w:val=\"\(tongue(v.book.language))\"/></w:settings>"
        if counters > 0 { let t = s.notes == 0 ? "footnote" : "endnote"; parts.append(("\(t)s", "\(Self.top)<w:\(t)s \(Self.space)><w:\(t) w:type=\"separator\" w:id=\"-1\"><w:p><w:pPr><w:spacing w:after=\"0\" w:line=\"240\" w:lineRule=\"auto\"/></w:pPr><w:r><w:separator/></w:r></w:p></w:\(t)><w:\(t) w:type=\"continuationSeparator\" w:id=\"0\"><w:p><w:pPr><w:spacing w:after=\"0\" w:line=\"240\" w:lineRule=\"auto\"/></w:pPr><w:r><w:continuationSeparator/></w:r></w:p></w:\(t)>\(foot)</w:\(t)s>", "\(t)s")) } else { parts[2].1 = parts[2].1.replacingOccurrences(of: "<w:(foot|end)notePr>.*?</w:(foot|end)notePr>", with: "", options: .regularExpression) }
        // Titres courants et folios : le chapitre à droite, l'ouvrage à gauche. Word relit le titre du chapitre de lui-même.
        let centre = s.style == "academique" || !(strict || ["moderne", "essai", "poesie"].contains(s.style)), work = Self.run(v.title.clean.isEmpty ? v.author.clean : Prose.plain(Prose.runs(v.title.clean))), page = Self.field("PAGE", "1")
        func jc(_ odd: Bool, _ mid: Bool) -> String { "<w:jc w:val=\"\(mid ? "center" : odd ? "right" : "left")\"/>" }
        let aside = strict || ["moderne", "essai", "poesie"].contains(s.style), chapter = s.flow ? work : Self.field("STYLEREF \"heading 1\"", "")
        for (kind, name) in [("Full", "Odd"), ("Full", "Even"), ("Full", "First"), ("Bare", "Odd"), ("Bare", "Even"), ("Bare", "First")] {
            let odd = name != "Even", full = kind == "Full", h = full && s.heads && name != "First" ? odd ? chapter : work : "", f = full ? page : ""
            parts.append(("header\(kind)\(name)", "\(Self.top)<w:hdr \(Self.space)>\(para("Header", h, jc(odd, !aside)))</w:hdr>", "header")); parts.append(("footer\(kind)\(name)", "\(Self.top)<w:ftr \(Self.space)>\(para("Footer", f, jc(odd, centre)))</w:ftr>", "footer"))
        }
        var types = "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Default Extension=\"jpg\" ContentType=\"image/jpeg\"/><Default Extension=\"png\" ContentType=\"image/png\"/><Default Extension=\"gif\" ContentType=\"image/gif\"/><Override PartName=\"/word/document.xml\" ContentType=\"\(office)document.main+xml\"/><Override PartName=\"/docProps/core.xml\" ContentType=\"application/vnd.openxmlformats-package.core-properties+xml\"/><Override PartName=\"/docProps/app.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.extended-properties+xml\"/>", list = ""
        for (n, _, t) in parts { types += "<Override PartName=\"/word/\(n).xml\" ContentType=\"\(office)\(t)+xml\"/>"; let id = n.hasPrefix("header") ? "rIdH" + n.dropFirst(6) : n.hasPrefix("footer") ? "rIdF" + n.dropFirst(6) : "rId" + n; list += "<Relationship Id=\"\(id)\" Type=\"\(base)\(t)\" Target=\"\(n).xml\"/>" }
        for r in rels { list += "<Relationship Id=\"\(r.id)\" Type=\"\(base)\(r.type)\" Target=\"\(Self.esc(r.to))\"\(r.out ? " TargetMode=\"External\"" : "")/>" }
        let wrap = { (s: String) in "\(Self.top)<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">\(s)</Relationships>" }, f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; let now = f.string(from: Date())
        z.add("[Content_Types].xml", "\(Self.top)<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">\(types)</Types>")
        z.add("_rels/.rels", wrap("<Relationship Id=\"rId1\" Type=\"\(base)officeDocument\" Target=\"word/document.xml\"/><Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties\" Target=\"docProps/core.xml\"/><Relationship Id=\"rId3\" Type=\"\(base)extended-properties\" Target=\"docProps/app.xml\"/>"))
        z.add("docProps/core.xml", "\(Self.top)<cp:coreProperties xmlns:cp=\"http://schemas.openxmlformats.org/package/2006/metadata/core-properties\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:dcterms=\"http://purl.org/dc/terms/\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\"><dc:title>\(Self.esc(v.title.clean))</dc:title><dc:subject>\(Self.esc(v.book.subtitle.clean))</dc:subject><dc:creator>\(Self.esc(v.author.clean))</dc:creator><cp:keywords>\(Self.esc(v.book.slot("mots")))</cp:keywords><dcterms:created xsi:type=\"dcterms:W3CDTF\">\(now)</dcterms:created><dcterms:modified xsi:type=\"dcterms:W3CDTF\">\(now)</dcterms:modified><dc:language>\(tongue(v.book.language))</dc:language></cp:coreProperties>")
        z.add("docProps/app.xml", "\(Self.top)<Properties xmlns=\"http://schemas.openxmlformats.org/officeDocument/2006/extended-properties\"><Application>Mind</Application></Properties>")
        z.add("word/document.xml", "\(Self.top)<w:document \(Self.space)><w:body>\(doc)</w:body></w:document>"); z.add("word/_rels/document.xml.rels", wrap(list))
        for (n, x, _) in parts { z.add("word/\(n).xml", x) }; for m in media { z.add("word/media/\(m.name)", m.data, squeeze: false) }
        return z.data
    }
}
