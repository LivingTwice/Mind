import Foundation

/// Un appel à une source, tel qu'on l'écrit : `[voir @camus1942, p. 12 ; @sartre1943]`. Un tiret devant l'arobase tait l'auteur.
struct Cite: Equatable, Sendable {
    var key = "", place = "", lead = "", mute = false
    static func read(_ inner: String) -> [Cite] {
        inner.components(separatedBy: ";").compactMap { p in
            guard let m = p.matches("^\\s*(.*?)(-?)@([\\p{L}\\p{N}_][\\p{L}\\p{N}_:.+/-]*[\\p{L}\\p{N}_]|[\\p{L}\\p{N}_])\\s*,?\\s*(.*?)\\s*$").first else { return nil }
            return Cite(key: m[3], place: m[4], lead: m[1].clean, mute: !m[2].isEmpty)
        }
    }
}

/// Met en forme appels, notes et bibliographie, selon l'usage choisi.
struct Citer: Sendable {
    enum Style: String, Codable, CaseIterable, Identifiable, Sendable {
        case french = "notes", apa, mla, chicago, chicagoNotes = "chicago-notes", harvard, iso = "iso690", isoNumbers = "iso690-numerique", vancouver, ieee
        var id: String { rawValue }
        var label: String { switch self { case .french: "Notes à la française"; case .apa: "APA 7"; case .mla: "MLA 9"; case .chicago: "Chicago, auteur et date"; case .chicagoNotes: "Chicago, notes"; case .harvard: "Harvard"; case .iso: "ISO 690, auteur et date"; case .isoNumbers: "ISO 690, numéros"; case .vancouver: "Vancouver"; case .ieee: "IEEE" } }
        var why: String { switch self { case .french: "Lettres, histoire, droit : note complète, puis op. cit. et ibid."; case .apa: "Psychologie, sciences sociales, éducation"; case .mla: "Littérature et langues, à l’anglo-saxonne"; case .chicago: "Sciences sociales"; case .chicagoNotes: "Histoire et arts, en notes de bas de page"; case .harvard: "Économie, gestion"; case .iso: "La norme internationale, courante en France"; case .isoNumbers: "La même, avec des numéros entre crochets"; case .vancouver: "Médecine et santé"; case .ieee: "Ingénierie et informatique" } }
        /// L'appel descend en note au lieu de rester dans la phrase.
        var noted: Bool { self == .french || self == .chicagoNotes }
        /// Les sources se numérotent dans l'ordre où elles paraissent.
        var numbered: Bool { [.isoNumbers, .vancouver, .ieee].contains(self) }
    }
    typealias Ink = [Prose.Run]
    let style: Style, french: Bool, list: [Source]
    private let letters: [String: String], twins: Set<String>

    /// `list` : les sources de l'ouvrage. `order` : les clés citées, dans l'ordre de leur première apparition.
    init(_ style: Style, french: Bool, list: [Source], order: [String] = []) {
        self.style = style; self.french = french; self.order = order
        let shown = order.isEmpty ? list : list.filter { order.contains($0.id) }; self.list = list
        // Deux textes du même auteur la même année se départagent d'une lettre.
        var mark: [String: String] = [:]
        for g in Dictionary(grouping: shown, by: { ($0.authors.map(\.last).joined(separator: "|") + "·" + $0.when).folded }).values where g.count > 1 && !g[0].when.isEmpty { for (i, s) in g.sorted(by: { $0[.title].folded < $1[.title].folded }).enumerated() where i < 26 { mark[s.id] = String(UnicodeScalar(97 + i)!) } }
        letters = mark
        twins = Set(Dictionary(grouping: shown.filter { !$0.authors.isEmpty }) { $0.authors[0].last.folded }.values.filter { $0.count > 1 }.flatMap { $0.map(\.id) })
    }
    let order: [String]
    func source(_ k: String) -> Source? { list.first { $0.id == k } }

    // MARK: Encre

    private func r(_ s: String) -> Ink { s.isEmpty ? [] : [Prose.Run(text: s)] }
    /// Un titre garde l'italique qu'il porte déjà, inversé dans un titre en italique.
    private func i(_ s: String) -> Ink { s.isEmpty ? [] : Prose.runs(s, Prose.Run(text: "", italic: true)) }
    private func q(_ s: String) -> Ink { s.isEmpty ? [] : r(french ? "«\u{A0}" : style == .harvard ? "‘" : "“") + Prose.runs(s) + r(french ? "\u{A0}»" : style == .harvard ? "’" : "”") }
    private func p(_ s: String) -> Ink { Prose.runs(s) }
    private func link(_ s: String) -> Ink { s.isEmpty ? [] : [Prose.Run(text: s, href: s.hasPrefix("http") ? s : "https://" + s)] }
    static func text(_ r: Ink) -> String { Prose.plain(r) }
    /// Assemble sans jamais doubler un point ni laisser une virgule seule. La ponctuation américaine entre dans les guillemets.
    private func chain(_ parts: [Ink], _ sep: String) -> Ink {
        var out: Ink = []
        for x in parts where !Self.text(x).isEmpty { out = out.isEmpty ? x : glue(out, sep, x) }
        return out
    }
    private func glue(_ a: Ink, _ sep: String, _ b: Ink) -> Ink {
        var out = a, sep = sep
        if let f = sep.first, ".,".contains(f), let k = out.lastIndex(where: { !$0.text.isEmpty }), let l = out[k].text.last {
            let before = l == "”" ? out[k].text.dropLast().last ?? (k > 0 ? out[k - 1].text.last : nil) : l
            if let before, f == "." ? ".?!…".contains(before) : "?!,".contains(before) { sep.removeFirst() }
            else if l == "”" { out[k].text.removeLast(); out[k].text += String(f) + "”"; sep.removeFirst() }
        }
        if !sep.isEmpty { out.append(Prose.Run(text: sep)) }; return Self.melt(out + b)
    }
    private func end(_ a: Ink) -> Ink { guard let l = a.last(where: { !$0.text.isEmpty }), l.href.isEmpty else { return a }; return glue(a, ".", []) }
    /// Deux encres pareilles qui se suivent n'en font qu'une.
    static func melt(_ a: Ink) -> Ink { a.reduce(into: Ink()) { o, x in if let l = o.last, l.note == nil, x.note == nil, { var p = l, q = x; p.text = ""; q.text = ""; return p == q }() { o[o.count - 1].text += x.text } else if !x.text.isEmpty || x.note != nil || !x.cite.isEmpty || !x.ref.isEmpty { o.append(x) } } }

    // MARK: Noms, dates, pages

    private var et: String { french ? " et " : " and " }
    private enum Dress { case initials, inverted, caps, bare, medical, engineer, straight, civil }
    private func name(_ n: Source.Name, _ d: Dress) -> String {
        if n.group { return d == .caps || d == .bare ? n.last.uppercased() : n.last }
        switch d {
        case .initials: return "\(n.last), \(n.initials())"; case .inverted: return "\(n.last), \(n.first)"; case .caps: return "\(n.last.uppercased()), \(n.first)"; case .bare: return "\(n.last.uppercased()) \(n.first)"
        case .medical: return "\(n.last) \(n.initials("", "", dash: false))"; case .engineer: return "\(n.initials()) \(n.last)"; case .straight: return "\(n.first) \(n.last)"; case .civil: return "\(n.initials()) \(n.last)"
        }
    }
    /// Une liste de gens : la manière du premier, celle des suivants, et combien on en nomme.
    private func people(_ l: [Source.Name], _ first: Dress, _ rest: Dress, most: Int, keep: Int = 1, and: String, comma: Bool = false) -> String {
        guard !l.isEmpty else { return "" }
        let some = (l.count > most ? Array(l.prefix(keep)) : l).enumerated().map { name($1, $0 == 0 ? first : rest) }
        if l.count > most { return some.joined(separator: ", ") + (keep > 1 || first == .inverted ? "," : "") + " et al." }
        guard some.count > 1 else { return some[0] }
        return some.dropLast().joined(separator: ", ") + (comma && (some.count > 2 || first == .initials || first == .inverted) ? "," : "") + and + some.last!
    }
    private static let monthsFR = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"], monthsEN = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    /// « 2019-03-05 », « 05/03/2019 » et « 5 mars 2019 » disent le même jour.
    static func date(_ s: String) -> (d: Int, m: Int, y: Int)? {
        if let m = s.matches("^([12][0-9]{3})-([0-9]{1,2})-([0-9]{1,2})").first { return (Int(m[3])!, Int(m[2])!, Int(m[1])!) }
        if let m = s.matches("^([0-9]{1,2})[/.]([0-9]{1,2})[/.]([12][0-9]{3})$").first { return (Int(m[1])!, Int(m[2])!, Int(m[3])!) }
        if let m = s.folded.matches("^([0-9]{1,2})(?:er)? +([a-z]+)\\.? +([12][0-9]{3})$").first, let k = month(m[2]) { return (Int(m[1])!, k, Int(m[3])!) }
        if let m = s.folded.matches("^([a-z]+)\\.? +([0-9]{1,2})(?:st|nd|rd|th)?,? +([12][0-9]{3})$").first, let k = month(m[1]) { return (Int(m[2])!, k, Int(m[3])!) }
        return nil
    }
    private static func month(_ s: String) -> Int? { guard s.count > 2 else { return nil }; let k = s.folded; return (monthsFR.firstIndex { $0.folded.hasPrefix(k) } ?? monthsEN.firstIndex { $0.folded.hasPrefix(k) }).map { $0 + 1 } }
    private func day(_ s: String, year: Bool = true, first: Bool = false) -> String {
        guard let d = Self.date(s), (1...12).contains(d.m) else { return s }
        if french { return "\(d.d == 1 ? "1er" : "\(d.d)") \(Self.monthsFR[d.m - 1])" + (year ? " \(d.y)" : "") }
        return style == .harvard || style == .mla ? "\(d.d) \(style == .mla && d.m != 5 && d.m != 6 && d.m != 7 ? String(Self.monthsEN[d.m - 1].prefix(d.m == 9 ? 4 : 3)) + "." : Self.monthsEN[d.m - 1])" + (year ? " \(d.y)" : "") : "\(Self.monthsEN[d.m - 1]) \(d.d)" + (year ? ", \(d.y)" : "")
    }
    private var none: String { french ? "s.\u{A0}d." : "n.d." }
    private func year(_ s: Source) -> String { (s.when.isEmpty ? none : s.when) + (letters[s.id].map { (s.when.isEmpty ? "-" : "") + $0 } ?? "") }
    private func edition(_ s: Source) -> String { let e = s[.edition]; guard let n = Int(e) else { return e }; if n < 2 { return "" }; if french { return "\(n)e éd." }; return "\(n)\(n % 10 == 2 && n % 100 != 12 ? "nd" : n % 10 == 3 && n % 100 != 13 ? "rd" : n % 10 == 1 && n % 100 != 11 ? "st" : "th") ed." }
    private var dash: String { french ? "-" : "–" }
    private func span(_ s: String) -> String { s.replacingOccurrences(of: "\\s*[-–]+\\s*", with: dash, options: .regularExpression) }
    private func pages(_ s: Source, mark: Bool = true) -> String { let p = span(s[.pages]); guard !p.isEmpty else { return "" }; return mark ? (french ? "p.\u{A0}" : p.contains(dash) || p.contains(",") ? "pp.\u{A0}" : "p.\u{A0}") + p : p }
    private func house(_ s: Source, _ sep: String? = nil) -> String { [s[.place], s[.publisher]].filter { !$0.isEmpty }.joined(separator: sep ?? (french ? "\u{A0}: " : ": ")) }
    private func address(_ s: Source) -> String { let d = s[.doi].replacingOccurrences(of: "^(https?://(dx\\.)?doi\\.org/|doi: ?)", with: "", options: [.regularExpression, .caseInsensitive]); return d.isEmpty ? s[.url] : "https://doi.org/" + d }
    private func bare(_ s: Source) -> String { address(s).replacingOccurrences(of: "https://doi.org/", with: "") }
    private func seen(_ s: Source) -> String { s[.seen].isEmpty ? "" : day(s[.seen]) }
    /// L'endroit cité : « 12 » est une page, « chap. 3 » reste tel quel.
    func place(_ s: String, mark: Bool = true) -> String {
        guard let m = s.matches("^(?:pp?\\.?\\s*)?([0-9ivxlc]+(?:\\s*[-–,]\\s*[0-9ivxlc]+)*(?:\\s*sq{1,2}\\.)?)$").first else { return s }
        let n = span(m[1]); return mark ? (french || !(n.contains(dash) || n.contains(",")) ? "p.\u{A0}" : "pp.\u{A0}") + n : n
    }
    private func genre(_ s: Source) -> String { !s[.genre].isEmpty ? s[.genre] : s.kind == .thesis ? french ? "Thèse de doctorat" : "Doctoral dissertation" : s.kind == .film ? "Film" : s.kind == .talk ? "Communication" : "" }
    private func low(_ s: String) -> String { s.first.map { $0.lowercased() + s.dropFirst() } ?? s }
    /// Un titre sans son sous-titre.
    private func short(_ s: Source) -> String { let t = s[.title].components(separatedBy: CharacterSet(charactersIn: ":.?")).first?.clean ?? ""; return t.count > 3 ? t : s[.title] }

    // MARK: Dans la phrase

    private func who(_ s: Source) -> String {
        let a = s.authors.isEmpty ? s.editors : s.authors; guard let f = a.first else { return "" }
        if a.count == 1 { return f.last }; if a.count == 2 { return f.last + (style == .apa && !french ? " & " : et) + a[1].last }
        return f.last + " et al."
    }
    /// Un appel entre parenthèses, un numéro, ou rien quand l'usage est à la note.
    func call(_ cites: [Cite]) -> Ink {
        if style.numbered {
            let known = cites.map { ($0, order.firstIndex(of: $0.key).map { $0 + 1 }) }, plain = known.allSatisfy { $0.0.place.isEmpty && $0.0.lead.isEmpty && $0.1 != nil }
            func body(_ c: Cite, _ n: Int?) -> String { (c.lead.isEmpty ? "" : c.lead + " ") + (n.map { "\($0)" } ?? "?") + (c.place.isEmpty ? "" : ", " + place(c.place)) }
            if style == .ieee { return r(known.map { "[\(body($0.0, $0.1))]" }.joined(separator: ", ")) }
            let inside = plain ? Self.runs(known.compactMap(\.1)) : known.map { body($0.0, $0.1) }.joined(separator: "; ")
            return r(style == .vancouver ? "(\(inside))" : "[\(inside)]")
        }
        let parts: [Ink] = cites.map { c in
            guard let s = source(c.key) else { return [Prose.Run(text: "\(c.key)\u{A0}?", bold: true)] }
            let w = c.mute ? [] : who(s).isEmpty ? (s.kind.inside ? q(short(s)) : i(short(s))) : r(who(s)), at = place(c.place, mark: style != .mla && style != .chicago), lead = c.lead.isEmpty ? [] : p(c.lead + " ")
            switch style {
            case .mla: let t = !w.isEmpty && !who(s).isEmpty && twins.contains(s.id) ? (s.kind.inside ? q(short(s)) : i(short(s))) : []; return lead + chain([chain([w, t], ", "), r(at)], " ")
            case .chicago: return lead + chain([chain([w, r(year(s))], " "), r(at)], ", ")
            default: return lead + chain([w, r(year(s)), r(at)], ", ")
            }
        }
        return Self.melt(r("(") + chain(parts, "; ".replacingOccurrences(of: ";", with: french ? "\u{A0};" : ";")) + r(")"))
    }
    /// 1, 2, 3, 7 → 1–3, 7.
    static func runs(_ n: [Int]) -> String {
        var out: [String] = [], l = Array(Set(n)).sorted()[...]
        while let a = l.first { var b = a; while l.dropFirst().first == b + 1 { b += 1; l = l.dropFirst() }; l = l.dropFirst(); out.append(b > a + 1 ? "\(a)–\(b)" : b > a ? "\(a),\(b)" : "\(a)") }
        return out.joined(separator: ",")
    }

    // MARK: En note

    /// Ce que l'on a déjà cité en remontant : de quoi choisir entre la référence entière, op. cit. et ibid.
    struct Trail: Sendable { var known: Set<String> = [], last = "", place = "" }
    func note(_ cites: [Cite], _ trail: inout Trail) -> Ink {
        let parts: [Ink] = cites.map { c in
            guard let s = source(c.key) else { trail.last = ""; return [Prose.Run(text: "\(c.key)\u{A0}?", bold: true)] }
            defer { trail.known.insert(c.key); trail.last = cites.count == 1 ? c.key : ""; trail.place = c.place }
            let lead = c.lead.isEmpty ? [] : p(c.lead + " "), at = r(place(c.place, mark: style == .french))
            if style == .french {
                if trail.last == c.key { return lead + chain([[Prose.Run(text: lead.isEmpty ? "Ibid." : "ibid.", italic: true)], c.place == trail.place ? [] : at], ", ") }
                if trail.known.contains(c.key) {
                    let a = s.authors.isEmpty ? s.editors : s.authors, n = r(people(a, .civil, .civil, most: 3, and: et)), said: Ink = [Prose.Run(text: [.article, .press].contains(s.kind) ? "art. cit." : "op. cit.", italic: true)]
                    return lead + chain([n, a.isEmpty || twins.contains(s.id) ? (s.kind.inside ? q(short(s)) : i(short(s))) : [], said, at], ", ")
                }
                return lead + chain([civil(s, .straight, brief: true), at], !s[.pages].isEmpty && s.kind.inside && !c.place.isEmpty ? ", ici " : ", ")
            }
            if trail.known.contains(c.key) { return lead + chain([r(who(s)), s.kind.inside ? q(short(s)) : i(short(s)), at], ", ") }
            return lead + chain([humanist(s), at], !s[.pages].isEmpty && s.kind == .article ? ": " : ", ")
        }
        return Self.melt(end(chain(parts, french ? "\u{A0}; " : "; ")))
    }
    /// À la française : tout entre virgules.
    private func civil(_ s: Source, _ d: Dress, brief: Bool = false) -> Ink {
        let a = r(people(s.authors, d, d, most: 3, and: et)), dir = s.editors.isEmpty ? "" : people(s.editors, d, d, most: 3, and: et) + (french ? " (dir.)" : " (ed.)"), url = address(s)
        let tr = s[.translator].isEmpty ? "" : (french ? "trad. " : "trans. ") + people(Source.names(s[.translator]), .straight, .straight, most: 3, and: et), vol = s[.volume].isEmpty ? "" : "vol.\u{A0}\(s[.volume])", no = s[.issue].isEmpty ? "" : "n°\u{A0}\(s[.issue])"
        var l: [Ink]
        switch s.kind {
        case .article: l = [a, q(s[.title]), i(s[.container]), r(vol), r(no), r(s.when), r(pages(s))]
        case .press: l = [a, q(s[.title]), i(s[.container]), r(s[.date].isEmpty ? s.when : day(s[.date])), r(pages(s))]
        case .chapter: l = [a, chain([q(s[.title]), r((french ? "in " : "in ") + dir)], ", "), i(s[.container]), r(edition(s)), r(vol), r(s[.place]), r(s[.publisher]), r(s.when), r(pages(s))]; if dir.isEmpty { l[1] = q(s[.title]); l[2] = r("in ") + i(s[.container]) }
        case .thesis: l = [a, i(s[.title]), r(low(genre(s))), r(s[.publisher]), r(s[.place]), r(s.when)]
        case .report: l = [a, i(s[.title]), r(s[.issue].isEmpty ? "" : "rapport n°\u{A0}\(s[.issue])"), r(s[.place]), r(s[.publisher]), r(s.when)]
        case .site: l = [a, q(s[.title]), i(s[.container]), r(s[.date].isEmpty ? s.when : day(s[.date]))]
        case .film: l = [a, i(s[.title]), r(low(genre(s))), r(s[.publisher]), r(s.when)]
        case .talk: l = [a, q(s[.title]), r(low(genre(s))), i(s[.container]), r(s[.place]), r(s[.date].isEmpty ? s.when : day(s[.date])), r(pages(s))]
        case .law: l = [p(s[.title]), r(no), r(s[.date].isEmpty ? s.when : (french ? "du " : "") + day(s[.date])), i(s[.container])]
        case .archive: l = [a, i(s[.title]), r(low(genre(s))), r(s[.date].isEmpty ? s.when : day(s[.date])), r(s[.place]), r(s[.container]), r(s[.issue])]
        default: l = [a.isEmpty && !dir.isEmpty ? r(dir) : a, i(s[.title]), r(a.isEmpty ? "" : dir), r(tr), r(edition(s)), r(vol), r(s[.container]), r(s[.place]), r(s[.publisher]), r(s.when)]
        }
        // Une note ne donne l'adresse que de ce qui n'existe qu'en ligne : la bibliographie donne les autres.
        if !url.isEmpty, (brief ? [.site, .press, .film] : [.site, .press, .film, .report, .article, .thesis, .law, .talk]).contains(s.kind) { l.append([.site, .press].contains(s.kind) ? r(french ? "[en ligne] " : "[online] ") + link(url) : link(url)); if !seen(s).isEmpty, var z = l.popLast() { z += r(french ? " (consulté le \(seen(s)))" : " (accessed \(seen(s)))"); l.append(z) } }
        return chain(l, ", ")
    }
    /// Chicago, première note : l'adresse bibliographique entre parenthèses.
    private func humanist(_ s: Source) -> Ink {
        let a = r(people(s.authors.isEmpty ? s.editors : s.authors, .straight, .straight, most: 2, and: et) + (s.authors.isEmpty && !s.editors.isEmpty ? french ? " (dir.)" : ", ed." : "")), home = [house(s), s.when.isEmpty ? none : s.when].filter { !$0.isEmpty }.joined(separator: ", "), url = address(s), by = s.editors.isEmpty ? "" : (french ? "dir. " : "ed. ") + people(s.editors, .straight, .straight, most: 2, and: et)
        var l: Ink
        switch s.kind {
        case .article: l = chain([a, q(s[.title]), i(s[.container]) + r(s[.volume].isEmpty ? "" : " " + s[.volume])], ", "); l = chain([l, r(s[.issue].isEmpty ? "" : (french ? "n°\u{A0}" : "no. ") + s[.issue])], ", ") + r(" (\(s.when.isEmpty ? none : s.when))"); if !s[.pages].isEmpty { l += r((french ? "\u{A0}: " : ": ") + pages(s, mark: false)) }
        case .press: l = chain([a, q(s[.title]), i(s[.container]), r(s[.date].isEmpty ? s.when : day(s[.date]))], ", ")
        case .chapter: l = chain([a, q(s[.title])], ", "); l = chain([glue(l, french ? ", dans " : ", in ", i(s[.container])), r(by)], ", ") + r(" (\(home))")
        case .thesis: l = chain([a, q(s[.title])], ", ") + r(" (\([low(genre(s)), s[.publisher], s.when].filter { !$0.isEmpty }.joined(separator: ", ")))")
        case .site: l = chain([a, q(s[.title]), r(s[.container]), r(s[.date].isEmpty ? seen(s).isEmpty ? s.when : (french ? "consulté le " : "accessed ") + seen(s) : day(s[.date]))], ", ")
        default: l = chain([a, i(s[.title]), r(s.authors.isEmpty ? "" : by), r(edition(s))], ", ") + r(" (\(home))")
        }
        return url.isEmpty || [.book, .chapter].contains(s.kind) && s[.doi].isEmpty ? l : chain([l, link(url)], ", ")
    }

    // MARK: Bibliographie

    /// Rangée comme l'usage le veut : par auteur, ou dans l'ordre des appels.
    func shelf(_ keys: [String]) -> [Source] {
        let l = list.filter { keys.contains($0.id) }
        if style.numbered { return l.sorted { (order.firstIndex(of: $0.id) ?? .max, $0.id) < (order.firstIndex(of: $1.id) ?? .max, $1.id) } }
        func face(_ s: Source) -> String { let a = s.authors.isEmpty ? s.editors : s.authors; return (a.isEmpty ? s[.title].replacingOccurrences(of: "^(le |la |les |l’|l'|un |une |the |an? )", with: "", options: [.regularExpression, .caseInsensitive]) : a.map { "\($0.last) \($0.first)" }.joined(separator: " ")).folded.filter { $0.isLetter || $0.isNumber || $0 == " " } }
        return l.sorted { (face($0), $0.when, $0[.title].folded) < (face($1), $1.when, $1[.title].folded) }
    }
    func entry(_ s: Source) -> Ink {
        var e: Ink
        switch style {
        case .apa: e = apa(s); case .harvard: e = harvard(s); case .mla: e = mla(s); case .chicago, .chicagoNotes: e = chicago(s); case .iso, .isoNumbers: e = iso(s); case .vancouver: e = vancouver(s); case .ieee: e = ieee(s); case .french: e = end(civil(s, .bare))
        }
        if style.numbered, let n = order.firstIndex(of: s.id) { e = r(style == .vancouver ? "\(n + 1). " : "[\(n + 1)] ") + e }
        return Self.melt(e)
    }
    private func apa(_ s: Source) -> Ink {
        func who(_ l: [Source.Name]) -> String { people(l, .initials, .initials, most: 20, keep: 19, and: french ? " et " : " & ", comma: !french) }
        let own = !s.authors.isEmpty, a = own ? who(s.authors) + (s.kind == .film ? french ? " (réal.)" : " (Director)" : "") : s.editors.isEmpty || s.kind == .chapter ? "" : who(s.editors) + (french ? " (dir.)" : s.editors.count > 1 ? " (Eds.)" : " (Ed.)")
        let exact = [.press, .site, .talk, .law, .archive].contains(s.kind) && Self.date(s[.date]) != nil, y = r("(" + year(s) + (exact ? ", " + day(s[.date], year: false) : "") + ")"), quiet = [.article, .press, .chapter].contains(s.kind)
        let inner = [s.kind == .report && !s[.issue].isEmpty ? (french ? "publication n° " : "Report No. ") + s[.issue] : "", s.kind == .chapter || quiet ? "" : edition(s), !quiet && !s[.volume].isEmpty ? (french ? "vol. " : "Vol. ") + s[.volume] : "", s[.translator].isEmpty ? "" : people(Source.names(s[.translator]), .engineer, .engineer, most: 5, and: french ? " et " : " & ") + (french ? ", trad." : ", Trans.")].filter { !$0.isEmpty }.joined(separator: french ? "\u{A0}; " : "; ")
        var t = quiet ? p(s[.title]) : i(s[.title]); if !inner.isEmpty { t += r(" (\(inner))") }
        let g = s.kind == .thesis ? [genre(s), s[.publisher]].filter { !$0.isEmpty }.joined(separator: ", ") : [.film, .talk, .archive].contains(s.kind) ? genre(s) : ""; if !g.isEmpty { t += r(" [\(g)]") }
        var l: [Ink] = a.isEmpty ? [chain([t, y], " ")] : [chain([glue(r(a), "", []), y], " "), t]
        switch s.kind {
        case .chapter:
            let more = [edition(s), s[.volume].isEmpty ? "" : (french ? "vol. " : "Vol. ") + s[.volume], pages(s)].filter { !$0.isEmpty }.joined(separator: ", ")
            l.append(chain([r((french ? "Dans" : "In") + (s.editors.isEmpty ? "" : " " + people(s.editors, .engineer, .engineer, most: 5, and: french ? " et " : " & ", comma: false) + (french ? " (dir.)," : s.editors.count > 1 ? " (Eds.)," : " (Ed.),"))), i(s[.container])], " ") + r(more.isEmpty ? "" : " (\(more))")); l.append(r(s[.publisher]))
        case .article: l.append(chain([i(s[.container]), i(s[.volume]) + r(s[.issue].isEmpty ? "" : "(\(s[.issue]))"), r(pages(s, mark: false))], ", "))
        case .press: l.append(chain([i(s[.container]), r(pages(s, mark: false))], ", "))
        case .site: if s[.container].folded != a.folded { l.append(r(s[.container])) }
        case .thesis: break
        case .talk: l.append(r([s[.container], s[.place]].filter { !$0.isEmpty }.joined(separator: ", ")))
        case .archive: l.append(r([s[.container], s[.issue], s[.place]].filter { !$0.isEmpty }.joined(separator: ", ")))
        case .law: l.append(r([s[.container], s[.issue]].filter { !$0.isEmpty }.joined(separator: ", ")))
        default: if s[.publisher].folded != a.folded { l.append(r(s[.publisher])) }
        }
        let body = end(chain(l, ". ")), u = address(s); guard !u.isEmpty else { return body }
        let gate = s.kind == .site && s.when.isEmpty && !seen(s).isEmpty ? r(french ? "Consulté le \(seen(s)) à l’adresse " : "Retrieved \(seen(s)), from ") : []
        return body + r(" ") + gate + link(u)
    }
    private func harvard(_ s: Source) -> Ink {
        let a = people(s.authors, .initials, .initials, most: 3, and: et), dir = people(s.editors, .initials, .initials, most: 3, and: et) + (s.editors.isEmpty ? "" : french ? " (dir.)" : s.editors.count > 1 ? " (eds.)" : " (ed.)"), y = r("(\(year(s)))"), t = s.kind.inside ? q(s[.title]) : i(s[.title])
        let head = a.isEmpty ? s.kind == .chapter || dir.isEmpty ? chain([t, y], " ") : chain([r(dir), y, t], " ") : chain([r(a), y, t], " ")
        var l: [Ink]
        switch s.kind {
        case .article: l = [chain([head, i(s[.container]), r(s[.volume] + (s[.issue].isEmpty ? "" : "(\(s[.issue]))")), r(pages(s))], ", ")]
        case .press: l = [chain([head, i(s[.container]), r(day(s[.date], year: false)), r(pages(s))], ", ")]
        case .chapter: l = [chain([glue(head, french ? ", dans " : ", in ", chain([r(dir), i(s[.container])], " "))], ""), r(edition(s)), chain([r(house(s)), r(pages(s))], ", ")]
        case .thesis: l = [head, r(genre(s)), r(s[.publisher])]
        case .site: l = [chain([head, i(s[.container])], ", ")]
        default: l = [head, r(edition(s)), r(s[.container]), r(house(s))]
        }
        let u = address(s), body = end(chain(l, ". ")); guard !u.isEmpty else { return body }
        return body + r(french ? " Disponible sur\u{A0}: " : " Available at: ") + link(u) + r(seen(s).isEmpty ? "" : french ? " (consulté le \(seen(s)))." : " (Accessed: \(seen(s))).")
    }
    private func mla(_ s: Source) -> Ink {
        let a = people(s.authors, .inverted, .straight, most: 2, and: et, comma: !french), by = s.editors.isEmpty ? "" : (french ? "sous la direction de " : "edited by ") + people(s.editors, .straight, .straight, most: 2, and: et), t = s.kind.inside ? q(s[.title]) : i(s[.title])
        let when = [.press, .site, .talk, .law].contains(s.kind) && !s[.date].isEmpty ? day(s[.date]) : s.when, u = address(s)
        var c: [Ink]
        switch s.kind {
        case .article: c = [i(s[.container]), r(s[.volume].isEmpty ? "" : "vol. " + s[.volume]), r(s[.issue].isEmpty ? "" : (french ? "n° " : "no. ") + s[.issue]), r(when), r(pages(s))]
        case .chapter: c = [i(s[.container]), r(by), r(edition(s)), r(s[.publisher]), r(when), r(pages(s))]
        case .thesis: c = [r(s.when), chain([r(s[.publisher]), r(genre(s))], ", ")]
        case .press, .site, .talk: c = [i(s[.container]), r(s.kind == .talk ? s[.place] : ""), r(when), r(pages(s))]
        default: c = [r(s.authors.isEmpty ? "" : by), r(s[.translator].isEmpty ? "" : (french ? "traduit par " : "translated by ") + people(Source.names(s[.translator]), .straight, .straight, most: 2, and: et)), r(edition(s)), r(s[.volume].isEmpty ? "" : "vol. " + s[.volume]), r(s[.container]), r(s[.publisher]), r(when)]
        }
        if !u.isEmpty { c.append(link(u)) }
        let head = a.isEmpty && s.kind != .chapter && !s.editors.isEmpty ? people(s.editors, .inverted, .straight, most: 2, and: et, comma: !french) + (french ? ", dir" : s.editors.count > 1 ? ", editors" : ", editor") : a
        var body = chain([r(head), t, chain(c, ", ")], ". "); body = glue(body, ".", []); return seen(s).isEmpty || s.kind != .site ? body : body + r(french ? " Consulté le \(seen(s))." : " Accessed \(seen(s)).")
    }
    private func chicago(_ s: Source) -> Ink {
        let dated = style == .chicago, y = s.when.isEmpty ? none : year(s), own = !s.authors.isEmpty || s.kind == .chapter, l0 = own ? s.authors : s.editors, a = people(l0, .inverted, .straight, most: 6, keep: 3, and: et, comma: !french) + (own || s.editors.isEmpty ? "" : french ? ", dir" : s.editors.count > 1 ? ", eds" : ", ed")
        let t = s.kind.inside || s.kind == .thesis ? q(s[.title]) : i(s[.title]), by = s.editors.isEmpty || !own ? "" : people(s.editors, .straight, .straight, most: 3, and: et), u = address(s)
        var l: [Ink] = a.isEmpty ? dated ? [t, r(y)] : [t] : dated ? [r(a), r(y), t] : [r(a), t]
        func close(_ s: String) -> String { dated ? s : [s, y].filter { !$0.isEmpty }.joined(separator: ", ") }
        switch s.kind {
        case .article:
            var c = i(s[.container]) + r(s[.volume].isEmpty ? "" : " " + s[.volume]); if dated { if !s[.issue].isEmpty { c += r(" (\(s[.issue]))") } } else { c = chain([c, r(s[.issue].isEmpty ? "" : (french ? "n° " : "no. ") + s[.issue])], ", ") + r(" (\(y))") }
            if !s[.pages].isEmpty { c += r((french ? "\u{A0}: " : ": ") + pages(s, mark: false)) }; l.append(c)
        case .press: l.append(chain([i(s[.container]), r(s[.date].isEmpty ? dated ? "" : y : day(s[.date], year: !dated))], ", "))
        case .chapter: l.append(chain([r(french ? "Dans " : "In ") + i(s[.container]), r(by.isEmpty ? "" : (french ? "sous la direction de " : "edited by ") + by), r(pages(s, mark: false))], ", ")); l.append(r(close(house(s))))
        case .thesis: l.append(r(close([genre(s), s[.publisher]].filter { !$0.isEmpty }.joined(separator: ", "))))
        case .site: l.append(r(s[.container])); if !s[.date].isEmpty { l.append(r(day(s[.date], year: !dated))) } else if !seen(s).isEmpty { l.append(r((french ? "Consulté le " : "Accessed ") + seen(s))) }
        case .talk: l.append(r([genre(s), s[.container], s[.place], s[.date].isEmpty ? "" : day(s[.date])].filter { !$0.isEmpty }.joined(separator: ", ")))
        case .archive: l.append(r([genre(s), s[.issue], s[.container], s[.place]].filter { !$0.isEmpty }.joined(separator: ", "))); if !dated { l.append(r(y)) }
        default: l += [r(by.isEmpty ? "" : (french ? "Sous la direction de " : "Edited by ") + by), r(s[.translator].isEmpty ? "" : (french ? "Traduit par " : "Translated by ") + people(Source.names(s[.translator]), .straight, .straight, most: 3, and: et)), r(edition(s)), r(s[.volume].isEmpty ? "" : "Vol. " + s[.volume]), r(close(house(s)))]
        }
        let body = end(chain(l, ". ")); return u.isEmpty ? body : body + r(" ") + link(u) + r(".")
    }
    private func iso(_ s: Source) -> Ink {
        let dated = style == .iso, own = !s.authors.isEmpty || s.kind == .chapter, a = people(own ? s.authors : s.editors, .caps, .caps, most: 3, and: et) + (own || s.editors.isEmpty ? "" : french ? " (dir.)" : " (ed.)"), y = year(s), u = address(s), online = !u.isEmpty && [.site, .press, .film].contains(s.kind) ? french ? " [en ligne]" : " [online]" : ""
        let t = s.kind.inside ? p(s[.title]) : i(s[.title]) + r(online)
        let head = a.isEmpty ? dated ? chain([t, r(y)], ", ") : t : chain([dated ? chain([r(a), r(y)], ", ") : r(a), t], ". "), tail = dated ? "" : y
        var l: [Ink] = [head]
        switch s.kind {
        case .article: l += [i(s[.container]), chain([r(tail), r(s[.volume].isEmpty ? "" : (tail.isEmpty ? "Vol." : "vol.") + "\u{A0}" + s[.volume]), r(s[.issue].isEmpty ? "" : (french ? "n°\u{A0}" : "no. ") + s[.issue]), r(pages(s))], ", ")]
        case .chapter: l += [r(french ? "In\u{A0}: " : "In: ") + chain([r(s.editors.isEmpty ? "" : people(s.editors, .caps, .caps, most: 3, and: et) + (french ? " (dir.)" : " (ed.)")), i(s[.container])], ", "), r(edition(s)), chain([r(house(s)), r(tail), r(pages(s))], ", ")]
        case .press, .site: l += [i(s[.container]) + r(online), r(s[.date].isEmpty ? tail : day(s[.date])), r(pages(s))]
        case .thesis: l += [r(genre(s)), chain([r(house(s)), r(tail)], ", ")]
        case .talk: l += [r(french ? "In\u{A0}: " : "In: ") + i(s[.container]), chain([r(s[.place]), r(s[.date].isEmpty ? tail : day(s[.date])), r(pages(s))], ", ")]
        case .archive: l += [r(genre(s)), chain([r(s[.place]), r(s[.container]), r(s[.issue]), r(tail)], ", ")]
        case .report: l += [r(s[.issue].isEmpty ? "" : "Rapport n°\u{A0}" + s[.issue]), chain([r(house(s)), r(tail)], ", ")]
        default: l += [r(s[.translator].isEmpty ? "" : (french ? "Trad. " : "Transl. ") + people(Source.names(s[.translator]), .straight, .straight, most: 3, and: et)), r(edition(s)), r(s[.volume].isEmpty ? "" : "Vol.\u{A0}" + s[.volume]), chain([r(house(s)), r(tail)], ", ")]
        }
        if !s[.isbn].isEmpty, [.book, .chapter].contains(s.kind) { l.append(r("ISBN\u{A0}" + s[.isbn])) }
        var body = end(chain(l, ". ")); if !seen(s).isEmpty { body += r(french ? " [Consulté le \(seen(s))]." : " [Accessed \(seen(s))].") }
        return u.isEmpty ? body : body + r(s[.doi].isEmpty ? french ? " Disponible à l’adresse\u{A0}: " : " Available from: " : " DOI ") + (s[.doi].isEmpty ? link(u) : [Prose.Run(text: bare(s), href: u)])
    }
    private func vancouver(_ s: Source) -> Ink {
        let a = people(s.authors, .medical, .medical, most: 6, keep: 6, and: ", "), dir = people(s.editors, .medical, .medical, most: 6, keep: 6, and: ", ") + (s.editors.isEmpty ? "" : french ? ", directeur" + (s.editors.count > 1 ? "s" : "") : ", editor" + (s.editors.count > 1 ? "s" : "")), y = s.when, u = address(s), net = !u.isEmpty && ![.article, .book, .chapter].contains(s.kind) ? french ? " [Internet]" : " [Internet]" : ""
        let home = [house(s), y].filter { !$0.isEmpty }.joined(separator: french ? "\u{A0}; " : "; "), who = a.isEmpty && s.kind != .chapter ? dir : a
        var l: [Ink] = [r(who), p(s[.title]) + r(net)]
        switch s.kind {
        case .article: l.append(p(s[.container])); l.append(r(y + (s[.volume].isEmpty && s[.issue].isEmpty ? "" : ";" + s[.volume] + (s[.issue].isEmpty ? "" : "(\(s[.issue]))")) + (s[.pages].isEmpty ? "" : ":" + s[.pages].replacingOccurrences(of: "–", with: "-"))))
        case .chapter: l += [r(french ? "Dans\u{A0}: " : "In: ") + chain([r(dir), p(s[.container])], ". "), r(edition(s)), r(home), r(s[.pages].isEmpty ? "" : "p. " + s[.pages].replacingOccurrences(of: "–", with: "-"))]
        case .site, .press: l.append(r([s[.container], s[.date].isEmpty ? y : day(s[.date])].filter { !$0.isEmpty }.joined(separator: french ? "\u{A0}; " : "; ") + (seen(s).isEmpty ? "" : french ? " [consulté le \(seen(s))]" : " [cited \(seen(s))]")))
        case .thesis: l[1] = p(s[.title]) + r(" [\(low(genre(s)))]" + net); l.append(r(home))
        default: l += [r(edition(s)), p(s[.container]), r(home)]
        }
        let body = end(chain(l, ". ")); if !s[.doi].isEmpty { return body + r(" doi:") + [Prose.Run(text: bare(s), href: u)] }
        return u.isEmpty ? body : body + r(french ? " Disponible\u{A0}: " : " Available from: ") + link(u)
    }
    private func ieee(_ s: Source) -> Ink {
        let a = people(s.authors, .engineer, .engineer, most: 6, and: et, comma: !french), dir = s.editors.isEmpty ? "" : people(s.editors, .engineer, .engineer, most: 6, and: et) + (french ? ", dir." : s.editors.count > 1 ? ", Eds." : ", Ed."), u = address(s)
        let home = [house(s), s.when].filter { !$0.isEmpty }.joined(separator: ", ")
        var e: Ink
        switch s.kind {
        case .article: e = chain([r(a), q(s[.title]), i(s[.container]), r(s[.volume].isEmpty ? "" : "vol. " + s[.volume]), r(s[.issue].isEmpty ? "" : (french ? "n° " : "no. ") + s[.issue]), r(pages(s)), r(s.when)], ", ")
        case .chapter: e = chain([chain([r(a), q(s[.title])], ", ")], ""); e = glue(e, ", ", r(french ? "dans " : "in ") + i(s[.container])); e = chain([chain([e, r(edition(s)), r(dir)], ", "), chain([r(home), r(pages(s))], ", ")], ". ")
        case .talk: e = glue(chain([r(a), q(s[.title])], ", "), ", ", r(french ? "dans " : "presented at ") + i(s[.container])); e = chain([e, r(s[.place]), r(s[.date].isEmpty ? s.when : day(s[.date])), r(pages(s))], ", ")
        case .thesis: e = chain([r(a), q(s[.title]), r(low(genre(s))), r(s[.publisher]), r(s[.place]), r(s.when)], ", ")
        case .site, .press: e = chain([chain([r(a), q(s[.title]), r(s[.container])], ", "), r(seen(s).isEmpty ? day(s[.date]) : (french ? "Consulté le\u{A0}: " : "Accessed: ") + seen(s))], ". ")
        default: e = chain([chain([r(a.isEmpty ? dir : a), i(s[.title]), r(a.isEmpty ? "" : dir), r(edition(s))], ", "), r(home)], ". ")
        }
        if !s[.doi].isEmpty { return chain([e, r("doi: ") + [Prose.Run(text: bare(s), href: u)]], ", ") + r(".") }
        return u.isEmpty ? end(e) : end(e) + r(french ? " [En ligne]. Disponible\u{A0}: " : " [Online]. Available: ") + link(u)
    }
}
