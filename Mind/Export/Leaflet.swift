import Foundation

extension Block {
    /// Un texte gardé, avec son habit, dans l'écriture de Mind.
    var dressed: String {
        guard form != .code, let spans, !spans.isEmpty else { return text }
        let ns = text as NSString, edges = Set(spans.flatMap { [$0.at, $0.at + $0.n] } + [0, ns.length]).filter { (0...ns.length).contains($0) }.sorted(); var out = "", held = "", worn: Set<String> = []
        func put() {
            guard !held.isEmpty else { return }; let core = held.clean; guard !core.isEmpty else { out += held; held = ""; return }
            let lead = held.prefix { $0.isWhitespace }, tail = String(held.reversed().prefix { $0.isWhitespace }.reversed()); var t = core
            if worn.contains("c") { t = "`\(t)`" } else { if worn.contains("u") { t = "^\(t)^" }; if worn.contains("d") { t = "~\(t)~" }; if worn.contains("m") { t = "==\(t)==" }; if worn.contains("i") { t = "*\(t)*" }; if worn.contains("b") { t = "**\(t)**" } }
            if let u = worn.first(where: { $0.hasPrefix("http") }) { t = "[\(t)](\(u))" }
            out += lead + t + tail; held = ""
        }
        for (a, b) in zip(edges, edges.dropFirst()) where b > a {
            let now = Set(spans.filter { $0.at <= a && $0.at + $0.n >= b }.map(\.s)); if now != worn { put(); worn = now }; held += ns.substring(with: NSRange(location: a, length: b - a))
        }
        put(); return out
    }
}

/// Une carte mise à plat : un titre, un auteur, une ligne de provenance, un texte. Tous les documents partent d'ici.
struct Leaflet: Sendable {
    var title = "", author = "", line = "", text = ""

    /// Ce que la fiche garde pour elle.
    static let unseen: Set = ["format", "wave", "embed", "preview", "apple", "shot", "lat", "lon", "Album", "slug", "imdb", "lien", "péage", "Forme", "pose", "brut", "teinte", "icone"]
    static let hushed = unseen.union(["Mots", "Chapitres"])
    static func day(_ d: Date) -> String { d.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "fr_FR"))) }

    static func text(_ b: Corpus, title: String = "") -> String {
        let blocks = b.blocks.isEmpty ? b.plain.components(separatedBy: "\n").filter { !$0.clean.isEmpty }.map { Block(text: $0) } : b.blocks; var out: [String] = [], number: [Int: Int] = [:], last: Block?
        let low = blocks.compactMap { $0.form == .heading ? $0.level ?? 2 : nil }.min() ?? 2
        for (i, b) in blocks.enumerated() where !b.text.clean.isEmpty || b.form == .image {
            // Le titre de la page ouvre souvent son texte : une fois suffit.
            if i < 2, b.form == .heading, b.text.folded == title.folded { continue }
            let depth = max(0, b.level ?? 0), said = b.dressed.replacingOccurrences(of: "\u{2028}", with: " "), listed = [.bullet, .number].contains(b.form), grid = b.form == .paragraph && (b.level ?? 0) < 0
            if b.form != .number { number[depth] = b.form == .bullet ? number[depth] : nil; if b.form != .bullet { number = [:] } }
            let row: String = switch b.form {
            case .heading: String(repeating: "#", count: min(6, max(2, (b.level ?? 2) - low + 2))) + " " + said
            case .quote: said.components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n")
            case .bullet: String(repeating: "  ", count: depth) + "- " + said
            case .number: { number[depth, default: 0] += 1; number = number.filter { $0.key <= depth }; return String(repeating: "  ", count: depth) + "\(number[depth]!). " + said }()
            case .code: "```\n\(b.text)\n```"
            case .image: "![\(b.text.replacingOccurrences(of: "]", with: ")"))](media:\(b.file))"
            case .paragraph: grid ? "| " + said.replacingOccurrences(of: "|", with: "/").components(separatedBy: "\t").joined(separator: " | ") + " |" : said
            }
            let wasGrid = last.map { $0.form == .paragraph && ($0.level ?? 0) < 0 } ?? false, close = last.map { p in listed && [.bullet, .number].contains(p.form) || grid && wasGrid } ?? true
            if !close { out.append("") }; out.append(row); if grid, !wasGrid { out.append("|" + String(repeating: " --- |", count: said.components(separatedBy: "\t").count)) }; last = b
        }
        return out.joined(separator: "\n")
    }

    init(_ c: Card, _ body: Corpus, _ f: Finish, alone: Bool = true) {
        author = c.author.clean; var parts: [String] = []
        func section(_ name: String, _ s: String) { if !s.clean.isEmpty { parts.append("## \(name)\n\n\(s)") } }
        func facts() -> [(String, String)] { c.facts.filter { !Self.hushed.contains($0.key) && !$0.value.clean.isEmpty && $0.key != "Fichier" }.sorted { $0.key < $1.key }.map { ($0.key, $0.value) } }
        var pale: [String] = []
        switch c.kind {
        case .note, .manuscript:
            var t = c.kind == .manuscript ? body.book?.flat ?? "" : c.text; title = c.title.clean
            // Une note qui s'ouvre sur un titre le donne au document.
            if title.isEmpty || t.clean.components(separatedBy: "\n").first.map({ $0.hasPrefix("# ") && String($0.dropFirst(2)).clean.folded == title.folded }) == true {
                var lines = t.components(separatedBy: "\n"); while lines.first?.clean.isEmpty == true { lines.removeFirst() }
                if let h = lines.first, h.hasPrefix("# ") { title = String(h.dropFirst(2)).clean; lines.removeFirst(); t = lines.joined(separator: "\n") }
            }
            if title.isEmpty, !alone { title = "Note du " + Self.day(c.created) }; parts.append(t)
        case .quote, .highlight:
            let source = (c.facts["Source"] ?? c.title).clean, page = (c.facts["Page"] ?? "").clean, who = [alone ? author : "", source.isEmpty || source.folded == author.folded ? "" : "*\(source)*", page.isEmpty ? "" : "p.\u{A0}\(page)"].filter { !$0.isEmpty }.joined(separator: ", ")
            title = alone ? "" : [author, source].first { !$0.isEmpty } ?? "Citation"; parts.append(c.text.components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n") + (who.isEmpty ? "" : "\n\n— \(who)")); author = ""
        case .article, .site, .post, .pdf, .document:
            title = c.name; let read = c.kind == .post ? "" : Self.text(body, title: c.name); parts.append(read.isEmpty ? c.text : read)
            if !author.isEmpty || !c.domain.isEmpty { pale = [c.facts["Source"] ?? c.domain, c.facts["Publié"] ?? ""] }
        case .recipe:
            title = c.name; let told = ["Temps", "Pour"].compactMap { k in c.facts[k].map { "\(k)\u{A0}: \($0)" } }.joined(separator: ", "); if !told.isEmpty { parts.append(told) }; if !c.text.clean.isEmpty { parts.append(c.text) }
            section("Ingrédients", (c.lists["ingredients"] ?? []).map { "- " + $0 }.joined(separator: "\n")); section("Préparation", (c.lists["steps"] ?? []).enumerated().map { "\($0 + 1). \($1)" }.joined(separator: "\n"))
        case .code: title = c.name; parts.append("```\n\(c.text)\n```")
        case .palette: title = c.name; parts.append(c.colors.map { "- \(Pigment.name($0)), `\($0.uppercased())`" }.joined(separator: "\n"))
        default:
            title = c.name; let seen = c.kind.isPicture ? Cargo.pictures(c, f) : f.cover ? [c.cover.isEmpty ? c.picture : c.cover].filter { !$0.isEmpty } : []
            // Une image est là pour être vue ; la couverture d’un livre, seulement si on la veut.
            parts += seen.map { "![](media:\($0))" }
            if !c.text.clean.isEmpty { parts.append(c.text) } else if !c.tldr.clean.isEmpty { parts.append(c.tldr) }
            let list = facts(); if !list.isEmpty { parts.append(list.map { "- **\($0.0)**\u{A0}: \($0.1.replacingOccurrences(of: "\n", with: " "))" }.joined(separator: "\n")) }
            if let t = c.lists["tracks"], !t.isEmpty { let l = c.lists["lengths"] ?? []; section("Titres", t.enumerated().map { "\($0 + 1). \($1)" + ($0 < l.count && !l[$0].isEmpty ? ", \(l[$0])" : "") }.joined(separator: "\n")) }
        }
        if f.marks, !body.marks.isEmpty { section("Passages surlignés", body.marks.map { "> " + $0.replacingOccurrences(of: "\n", with: " ") }.joined(separator: "\n\n")) }
        if f.memo { section("Mes notes", c.memo) }
        if f.tags, !c.allTags.isEmpty { parts.append(c.allTags.map { "#" + $0.replacingOccurrences(of: " ", with: "-") }.joined(separator: " ")) }
        if f.date { pale.append(c.kind == .note ? Self.day(c.created) : "gardé le " + Self.day(c.created)) }; if f.link, !c.way.isEmpty { pale.append(c.way) }
        line = pale.filter { !$0.clean.isEmpty && $0.folded != author.folded }.joined(separator: ", "); text = parts.filter { !$0.clean.isEmpty }.joined(separator: "\n\n")
    }
}
