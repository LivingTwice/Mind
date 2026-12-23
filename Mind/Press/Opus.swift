import Foundation

/// Ce qu'il faut pour imprimer un ouvrage, indépendamment de l'app.
struct Edition: Sendable {
    var title = "", author = "", book = Manuscript(), media = URL(fileURLWithPath: "/"), cover: Data?
    /// Où se trouve une image : dans la bibliothèque, ou dans l’app pour les cartes d’exemple.
    func picture(_ f: String) -> URL { f.hasPrefix("sample:") ? Bundle.main.bundleURL.appending(path: "Contents/Resources/" + f.dropFirst(7)) : media.appending(path: f) }
    static func named(_ f: String) -> String { f.hasPrefix("sample:") ? String(f.split(separator: "/").last ?? "image") : f }
    /// Une carte mise en pages plutôt qu'un ouvrage : sans titre, elle ne s'en invente pas.
    var loose = false
    var french: Bool { book.language.hasPrefix("fr") }
    var name: String { title.clean.isEmpty ? "Sans titre" : title.clean }
}

/// L'ouvrage résolu : titres et figures numérotés, renvois et sources à leur place, notes comptées, bibliographie dressée. Le PDF, Word, l'EPUB et la page web partent tous d'ici, et disent donc la même chose.
struct Opus: Sendable {
    struct Head: Sendable { var id: String, depth: Int, number: String, runs: [Prose.Run] }
    struct Chunk: Sendable {
        var leaf: Manuscript.Leaf
        /// « Chapitre 2 », puis « 2 ».
        var label = "", number = ""
        var title: [Prose.Run] = [], pieces: [Prose.Piece] = [], heads: [Head] = []
        /// Une page dressée par Mind, et la langue quand ce n'est pas celle de l'ouvrage.
        var made = false, language = ""
        var id: String { "chap-" + leaf.id }
        var plain: String { Prose.plain(title) }
    }
    /// Une figure ou un tableau légendé, pour leurs listes.
    struct Plate: Sendable { var id: String, label: String, runs: [Prose.Run] }
    /// Ce qui mérite un regard avant de rendre l'ouvrage. `leaf` dit où aller, `source` quoi compléter.
    struct Issue: Identifiable, Equatable, Sendable { var id: String { text + leaf + source }; var text: String, leaf = "", source = "", grave = true }

    /// Ce à quoi l'on peut renvoyer, tel qu'on l'écrit et tel qu'il se dira.
    struct Target: Equatable, Sendable, Identifiable { var id: String, said: String, name: String }

    let v: Edition
    private(set) var targets: [Target] = []
    private(set) var chunks: [Chunk] = [], figures: [Plate] = [], tables: [Plate] = [], issues: [Issue] = [], cited: [String] = [], tally: [String: Int] = [:]
    /// Les notes rassemblées à la fin, quand la mise en page le demande.
    private(set) var ends: [(chunk: String, notes: [(n: Int, runs: [Prose.Run])])] = []

    init(_ v: Edition) {
        self.v = v
        let b = v.book, s = b.shape, fr = v.french, sheet = b.form
        // Une page posée d'avance par la forme et restée blanche ne s'imprime pas, et ne prend pas de numéro.
        let live = b.live.filter { $0.role == .part || !$0.text.clean.isEmpty || !$0.title.clean.isEmpty && !Self.blank($0, sheet) }
        var nth = (chapter: 0, part: 0, appendix: 0)
        var places: [String: (id: String, said: String)] = [:], goals: [Target] = [], count = (fig: 0, tab: 0)
        func place(_ ref: String, _ id: String, _ said: String, _ name: String) { guard places[ref] == nil else { return }; places[ref] = (id, said); goals.append(Target(id: ref, said: said, name: name)) }

        // Premier passage : lire, numéroter, nommer ce à quoi l'on peut renvoyer.
        for (k, l) in live.enumerated() {
            let poem = s.style == "poesie" || !l.role.titled || l.role == .part
            var raw = Prose.pieces(l.text, gaps: poem), c = Chunk(leaf: l)
            // Le premier titre d'un chapitre qui répète son nom ne se dit pas deux fois.
            if case .heading(_, let r)? = raw.first, !l.title.clean.isEmpty, Prose.plain(r).folded == l.title.folded { raw.removeFirst() }
            switch l.role {
            case .chapter: nth.chapter += 1; c.number = "\(nth.chapter)"; c.label = "\(sheet.unit(fr)) \(c.number)"
            case .part: nth.part += 1; c.number = Manuscript.roman(nth.part); c.label = fr ? Manuscript.ordinal(nth.part) + " partie" : "Part \(c.number)"
            case .appendix: nth.appendix += 1; c.number = Self.letter(nth.appendix); c.label = "\(l.role.printed(fr)) \(c.number)"
            default: c.label = l.role.printed(fr)
            }
            if [.foreign].contains(l.role) { c.language = fr ? "en" : "fr" }
            if [.glossary, .abbreviations].contains(l.role) { raw = Self.terms(raw) }
            let bare = l.title.clean.isEmpty
            c.title = Prose.runs(bare ? [.chapter, .interlude].contains(l.role) ? "" : c.label : l.title.clean)
            let said = l.role == .chapter && s.numbered || l.role == .appendix ? c.label.lowercasedFirst : l.role == .part ? c.label.lowercasedFirst : bare ? c.label.lowercasedFirst : fr ? "«\u{A0}\(c.plain)\u{A0}»" : "“\(c.plain)”"
            place("chap:" + l.id, c.id, said, c.plain)
            let low = raw.compactMap { if case .heading(let n, _) = $0 { return n }; return nil }.min() ?? 1; var at = [Int](repeating: 0, count: 8), last = 0
            var out: [Prose.Piece] = []
            for p in raw {
                switch p {
                case .heading(let n, let r):
                    let d = min(6, n - low + 1); at[d] += 1; for i in (d + 1)..<8 { at[i] = 0 }
                    if d > last + 1, last > 0 { issues.append(Issue(text: "« \(Prose.plain(r).clipped(40)) » saute un niveau de titre.", leaf: l.id, grave: false)) }; last = d
                    let own = [.chapter, .appendix].contains(l.role) && s.numbered, mark: String = switch s.numbering {
                    case "decimal" where own && d < 5: ([c.number] + at[1...d].map { "\(max(1, $0))" }).joined(separator: ".")
                    case "lettres" where sheet.rank(l.role) >= 10 && l.role != .interlude: d == 1 ? Manuscript.roman(at[1]) + "." : d == 2 ? Self.letter(at[2]) + "." : d == 3 ? "\(at[3])." : d == 4 ? Self.letter(at[4]).lowercased() + ")" : ""
                    default: "" }
                    let id = "sec-\(k)-\(c.heads.count + 1)", name = Prose.plain(r); c.heads.append(Head(id: id, depth: d, number: mark, runs: r))
                    place("sec:" + Self.slug(name), id, s.numbering == "decimal" && !mark.isEmpty ? "section \(mark)" : fr ? "«\u{A0}\(name)\u{A0}»" : "“\(name)”", name)
                    out.append(.anchor(id)); out.append(.heading(s.numbering.isEmpty ? n : d + 1, (mark.isEmpty ? [] : [Prose.Run(text: mark + "\u{2002}")]) + r))
                case .image(let f, let r) where s.captions > 0 && !r.isEmpty:
                    count.fig += 1; let n = Self.tag(count.fig, c.number, s.captions), id = "fig-\(figures.count + 1)", label = "Figure \(n)"
                    place("fig:" + f, id, "figure \(n)", Prose.plain(r)); figures.append(Plate(id: id, label: label, runs: r))
                    out.append(.anchor(id)); out.append(.image(f, [Prose.Run(text: label, bold: true), Prose.Run(text: fr ? "\u{A0}– " : ". ")] + r))
                case .image(let f, let r): if r.isEmpty, s.captions > 0 { issues.append(Issue(text: "Une image n’a pas de légende.", leaf: l.id)) } else if !r.isEmpty, places["fig:" + f] == nil { let id = "fig-\(k)-\(out.count)"; place("fig:" + f, id, "«\u{A0}\(Prose.plain(r))\u{A0}»", Prose.plain(r)); out.append(.anchor(id)) }; out.append(p)
                case .caption(let r):
                    let slug = "tab:" + Self.slug(Prose.plain(r)); if s.captions == 0 { let id = "tab-\(k)-\(out.count)"; place(slug, id, "«\u{A0}\(Prose.plain(r))\u{A0}»", Prose.plain(r)); out.append(.anchor(id)); out.append(p); continue }
                    count.tab += 1; let n = Self.tag(count.tab, c.number, s.captions), id = "tab-\(tables.count + 1)", label = fr ? "Tableau \(n)" : "Table \(n)"
                    place(slug, id, label.lowercasedFirst, Prose.plain(r)); tables.append(Plate(id: id, label: label, runs: r))
                    out.append(.anchor(id)); out.append(.caption([Prose.Run(text: label, bold: true), Prose.Run(text: fr ? "\u{A0}– " : ". ")] + r))
                case .table: if s.captions > 0 { if case .caption? = out.last {} else { issues.append(Issue(text: "Un tableau n’a pas de légende.", leaf: l.id, grave: false)) } }; out.append(p)
                default: out.append(p)
                }
            }
            if s.captions == 2, !c.number.isEmpty, l.role != .part { count = (0, 0) }
            if [.abstract, .foreign].contains(l.role), case let words = b.slot((l.role == .abstract) == fr ? "mots" : "keywords"), !words.isEmpty { out.append(.paragraph([Prose.Run(text: (l.role == .abstract) == fr ? "Mots-clés\u{A0}: " : "Keywords: ", bold: true), Prose.Run(text: words)])) }
            c.pieces = out; chunks.append(c)
        }

        targets = goals

        // Deuxième passage : l'ordre des sources, puis chaque appel, chaque renvoi, chaque note.
        for c in chunks { for p in c.pieces { p.each { self.gather($0) } } }
        let known = Set(b.sources.map(\.id)), keys = cited.filter(known.contains), citer = Citer(b.citing, french: fr, list: b.sources, order: b.citing.numbered && b.entire ? keys + b.sources.map(\.id).filter { !keys.contains($0) } : keys)
        var trail = Citer.Trail(), n = 0, notes: [(n: Int, runs: [Prose.Run])] = [], here = ""
        func resolve(_ r: [Prose.Run], _ inside: Bool) -> [Prose.Run] {
            var out: [Prose.Run] = []
            for x in r {
                if let own = x.note { n += 1; let k = n; var y = x; var body = resolve(own, true); if let l = body.last, l.text.isEmpty { body.removeLast() }; y.note = body; y.index = k; notes.append((k, body)); out.append(y) }
                else if !x.cite.isEmpty {
                    let c = Cite.read(x.cite); for k in c where !known.contains(k.key) { let i = Issue(text: "« \(k.key) » ne correspond à aucune source.", leaf: here); if !issues.contains(i) { issues.append(i) } }
                    let to = c.count == 1 && known.contains(c[0].key) ? "#src-" + c[0].key : ""
                    func linked(_ l: [Prose.Run]) -> [Prose.Run] { l.map { var z = $0; if z.href.isEmpty { z.href = to }; return z } }
                    if !b.citing.noted { out += linked(citer.call(c)) }
                    else if inside {
                        var l = citer.note(c, &trail); if let k = l.lastIndex(where: { !$0.text.isEmpty }), l[k].text.hasSuffix("."), !["cit.", "ibid."].contains(where: { l[k].text.lowercased().hasSuffix($0) }) { l[k].text.removeLast() }
                        // Seule dans sa note, la référence reprend son point.
                        let alone = x == r.last; out += l; if alone, out.last?.text.hasSuffix(".") == false { out.append(Prose.Run(text: ".")) }
                    } else {
                        // L'appel de note touche le mot : l'espace tapé devant lui s'en va.
                        if let k = out.indices.last, out[k].note == nil { while let e = out[k].text.last, e == " " { out[k].text.removeLast() } }
                        n += 1; let k = n; var y = Prose.Run(text: ""); y.note = citer.note(c, &trail); y.index = k; notes.append((k, y.note!)); out.append(y)
                    }
                } else if !x.ref.isEmpty {
                    if let to = places[x.ref] { var y = x; y.ref = ""; y.text = to.said; y.href = "#" + to.id; out.append(y) } else { issues.append(Issue(text: "Un renvoi ne mène plus nulle part.", leaf: here)); out.append(Prose.Run(text: "renvoi\u{A0}?", bold: true)) }
                } else { out.append(x) }
            }
            // « op. cit. » finit déjà par un point : celui de la phrase ne s'y ajoute pas.
            for k in out.indices.dropFirst() where out[k].text.hasPrefix(".") && !out[k].text.hasPrefix("..") && out[k - 1].text.hasSuffix(".") && out[k].note == nil && out[k - 1].note == nil { out[k].text.removeFirst() }
            return out
        }
        for i in chunks.indices {
            here = chunks[i].leaf.id; if !s.running { n = 0 }; trail.last = ""; notes = []
            chunks[i].pieces = chunks[i].pieces.map { $0.mapped { resolve($0, false) } }
            if s.notes != 0, !notes.isEmpty { ends.append((chunks[i].id, notes)) }
        }

        // La bibliographie, après la conclusion et avant les annexes.
        let shown = citer.shelf(b.entire ? b.sources.map(\.id) : keys)
        if !shown.isEmpty {
            var l = Manuscript.Leaf(.afterword, sheet == .paper ? fr ? "Références" : "References" : fr ? "Bibliographie" : "Bibliography"); l.id = "biblio"
            var c = Chunk(leaf: l, label: l.title, title: [Prose.Run(text: l.title)], made: true)
            func put(_ list: [Source]) { for x in list { c.pieces.append(.anchor("src-" + x.id)); c.pieces.append(.entry(citer.entry(x))) } }
            if b.sorted, !b.citing.numbered { for k in Source.Kind.allCases { let some = shown.filter { $0.kind == k }; if !some.isEmpty { c.pieces.append(.heading(2, [Prose.Run(text: fr ? k.shelf : k.shelfAbroad)])); put(some) } } } else { put(shown) }
            chunks.insert(c, at: chunks.lastIndex { sheet.rank($0.leaf.role) <= 30 }.map { $0 + 1 } ?? chunks.count)
        }
        if s.notes == 2, !ends.isEmpty {
            var l = Manuscript.Leaf(.afterword, "Notes"); l.id = "notes"; var c = Chunk(leaf: l, label: "Notes", title: [Prose.Run(text: "Notes")], made: true)
            for e in ends { if ends.count > 1, let of = chunks.first(where: { $0.id == e.chunk }) { c.pieces.append(.heading(2, of.title.isEmpty ? [Prose.Run(text: of.label)] : of.title)) }; c.pieces += Self.listed(e) }
            chunks.insert(c, at: chunks.firstIndex { $0.leaf.id == "biblio" } ?? chunks.lastIndex { sheet.rank($0.leaf.role) <= 30 }.map { $0 + 1 } ?? chunks.count)
        }
        review(b, shown)
    }
    /// Les notes en fin de chapitre ou d'ouvrage, sous forme de liste. L'appel et la note se renvoient l'un à l'autre.
    static func listed(_ e: (chunk: String, notes: [(n: Int, runs: [Prose.Run])])) -> [Prose.Piece] { e.notes.flatMap { [.anchor("note-\(e.chunk)-\($0.n)"), .entry([Prose.Run(text: "\($0.n).\u{A0}")] + $0.runs)] } }
    /// L'ouvrage tel qu'une page imprimée le veut : les notes de fin quittent la phrase pour un simple chiffre.
    func settled() -> [Chunk] {
        guard v.book.shape.notes != 0 else { return chunks }
        return chunks.map { c in
            guard let e = ends.first(where: { $0.chunk == c.id }) else { return c }; var c = c
            c.pieces = c.pieces.map { $0.mapped { $0.map { r in guard r.note != nil else { return r }; return Prose.Run(text: "\(r.index)", href: "#note-\(c.id)-\(r.index)", sup: true) } } }
            if v.book.shape.notes == 1 { c.pieces.append(.heading(2, [Prose.Run(text: "Notes")])); c.pieces += Self.listed(e) }
            return c
        }
    }
    private mutating func gather(_ r: [Prose.Run]) { for x in r { if let n = x.note { gather(n) }; if !x.cite.isEmpty { for c in Cite.read(x.cite) { tally[c.key, default: 0] += 1; if !cited.contains(c.key) { cited.append(c.key) } } } } }
    private static func blank(_ l: Manuscript.Leaf, _ f: Form) -> Bool { l.text.clean.isEmpty && f.bones.contains { !$0.1.isEmpty && $0.1 == l.title } }
    private static func tag(_ n: Int, _ chapter: String, _ mode: Int) -> String { mode == 2 && !chapter.isEmpty ? "\(chapter).\(n)" : "\(n)" }
    private static func letter(_ n: Int) -> String { n < 1 ? "" : n < 27 ? String(UnicodeScalar(64 + n)!) : "\(n)" }
    static func slug(_ s: String) -> String { s.folded.words.joined(separator: "-") }
    /// « terme : définition », une par ligne, rangées dans l'ordre alphabétique.
    private static func terms(_ raw: [Prose.Piece]) -> [Prose.Piece] {
        var list: [(String, Prose.Piece)] = [], rest: [Prose.Piece] = []
        func take(_ r: [Prose.Run]) -> Bool {
            guard let f = r.first, let q = f.text.range(of: "[\\s\u{A0}\u{202F}]*[:–—][\\s\u{A0}\u{202F}]+", options: .regularExpression), q.lowerBound > f.text.startIndex else { return false }
            let term = String(f.text[..<q.lowerBound]); var t = f, d = f; t.text = term; t.bold = true; d.text = String(f.text[q.upperBound...]); list.append((term.folded, .entry([t, Prose.Run(text: "\u{2002}"), d] + r.dropFirst()))); return true
        }
        for p in raw { switch p { case .paragraph(let r): if !take(r) { rest.append(p) }; case .list(let l): for i in l where !take(i.runs) { rest.append(.paragraph(i.runs)) }; case .table(let t): rest.append(.table(t)); default: rest.append(p) } }
        return rest + list.sorted { $0.0 < $1.0 }.map(\.1)
    }

    // MARK: Relire avant de rendre

    private mutating func review(_ b: Manuscript, _ shown: [Source]) {
        for l in b.live where l.text.clean.isEmpty && l.role != .part {
            if b.form.scholarly, [.abstract, .introduction, .conclusion].contains(l.role) { issues.append(Issue(text: "\(l.role.label) : la page est vide, elle ne s’imprimera pas.", leaf: l.id, grave: false)) }
            else if !l.title.clean.isEmpty, l.role.body { issues.append(Issue(text: "« \(l.title.clean.clipped(40)) » n’a pas encore de texte.", leaf: l.id, grave: false)) }
        }
        for x in shown { let m = x.lacks; if !m.isEmpty { issues.append(Issue(text: "\(x.brief.isEmpty ? x[.title].clipped(40) : x.brief) : il manque \(m.map { x.kind.name($0).lowercasedFirst }.joined(separator: ", ")).", source: x.id)) } }
        let idle = b.sources.filter { !cited.contains($0.id) }
        if !idle.isEmpty, !b.entire { issues.append(Issue(text: idle.count == 1 ? "\(idle[0].brief.isEmpty ? idle[0].id : idle[0].brief)\u{A0}: source jamais citée." : "\(idle.count) sources ne sont citées nulle part.", source: idle[0].id, grave: false)) }
        let needed: [String] = switch b.form { case .thesis: ["universite", "discipline", "direction"]; case .memoir: ["universite", "diplome", "direction"]; case .paper: ["affiliation"]; default: [] }
        for k in needed where b.slot(k).isEmpty { if let s = b.form.slots.first(where: { $0.id == k }) { issues.append(Issue(text: "Page de titre : il manque « \(s.name.components(separatedBy: ",")[0]) ».", grave: false)) } }
        if v.title.clean.isEmpty { issues.append(Issue(text: "L’ouvrage n’a pas de titre.")) }; if v.author.clean.isEmpty { issues.append(Issue(text: "L’auteur n’est pas indiqué.")) }
        var seen = Set<String>(); issues = issues.filter { seen.insert($0.id).inserted }
    }

    // MARK: La page de titre

    enum Line: Equatable, Sendable { case house(String), small(String), mention(String), title(String), subtitle(String), author(String), plain(String), heading(String), person(String, String), gap(Double) }
    /// La page de titre d'un travail, dans l'ordre où l'usage la demande. Les lignes que la fiche laisse vides ne paraissent pas.
    var frontispiece: [Line] {
        let b = v.book, fr = v.french; var l: [Line] = []
        func put(_ s: String, _ f: (String) -> Line) { if !s.clean.isEmpty { l.append(f(s.clean)) } }
        func people(_ k: String, _ name: String) { let p = b.list(k); guard !p.isEmpty else { return }; l.append(.heading(name)); for x in p { let c = x.components(separatedBy: ",").map(\.clean); l.append(.person(c[0], c.dropFirst().joined(separator: ", "))) } }
        func head() { if !v.loose || !v.title.clean.isEmpty { l.append(.title(v.name)) }; put(b.subtitle) { .subtitle($0) } }
        switch b.form {
        case .thesis:
            put(b.slot("universite")) { .house($0) }; put(b.slot("ecole")) { .small($0) }; put(b.slot("labo")) { .small($0) }; l.append(.gap(2))
            l.append(.mention(fr ? "Thèse" : "Thesis")); put(b.slot("diplome")) { .plain((fr ? "pour obtenir le grade de " : "for the degree of ") + $0) }; put(b.slot("discipline")) { .plain((fr ? "Discipline\u{A0}: " : "Subject: ") + $0) }; l.append(.gap(1.5)); head(); l.append(.gap(1.5))
            l.append(.plain(fr ? "présentée et soutenue par" : "by")); put(v.author) { .author($0) }
            let when = b.slot("date"), at = b.slot("lieu"); put([when.isEmpty ? "" : (fr ? "le " : "") + when, at.isEmpty ? "" : (fr ? "à " : "in ") + at].filter { !$0.isEmpty }.joined(separator: " ")) { .plain($0) }; l.append(.gap(1.5))
            people("direction", fr ? "Sous la direction de" : "Supervised by"); people("jury", fr ? "Jury" : "Committee"); if !b.slot("numero").isEmpty { l.append(.gap(1)); put(b.slot("numero")) { .small((fr ? "Numéro national de thèse\u{A0}: " : "Thesis number: ") + $0) } }
        case .memoir:
            put(b.slot("universite")) { .house($0) }; put(b.slot("ufr")) { .small($0) }; l.append(.gap(3))
            l.append(.mention(fr ? "Mémoire" : "Dissertation")); put(b.slot("diplome")) { .plain($0) }; put(b.slot("discipline")) { .plain($0) }; l.append(.gap(2)); head(); l.append(.gap(2))
            put(v.author) { .author($0) }; l.append(.gap(2)); people("direction", fr ? "Sous la direction de" : "Supervised by"); people("jury", "Jury"); l.append(.gap(1)); put(b.slot("date")) { .plain((fr ? "Soutenu le " : "") + $0) }; put(b.slot("annee")) { .plain((fr ? "Année universitaire " : "Academic year ") + $0) }
        case .report:
            put(b.slot("organisme")) { .house($0) }; l.append(.gap(5)); head(); l.append(.gap(1.5)); put(v.author) { .author($0) }; l.append(.gap(3))
            put(b.slot("destinataire")) { .plain((fr ? "À l’attention de " : "For ") + $0) }; people("direction", fr ? "Encadrement" : "Supervision"); l.append(.gap(1)); put([b.slot("date"), b.slot("version").isEmpty ? "" : "version " + b.slot("version"), b.slot("diffusion").isEmpty ? "" : (fr ? "diffusion " : "distribution: ") + b.slot("diffusion").lowercasedFirst].filter { !$0.isEmpty }.joined(separator: " · ")) { .plain($0) }
        case .paper:
            head(); put(v.author) { .author($0) }; for a in b.list("affiliation") { l.append(.small(a)) }; put(b.slot("contact")) { .small($0) }; put([b.slot("revue"), b.slot("date")].filter { !$0.isEmpty }.joined(separator: ", ")) { .small($0) }
        default: put(v.author) { .author($0) }; head(); put(b.publisher) { .small($0) }
        }
        // Deux blancs qui se suivent n'en font qu'un.
        return l.reduce(into: []) { o, x in if case .gap = x, case .gap? = o.last { return }; o.append(x) }
    }
}

extension String { var lowercasedFirst: String { first.map { $0.lowercased() + dropFirst() } ?? self } }
extension Prose.Piece {
    /// Le même morceau, chaque suite de texte passée au tamis.
    func mapped(_ f: ([Prose.Run]) -> [Prose.Run]) -> Prose.Piece {
        switch self {
        case .heading(let n, let r): .heading(n, f(r)); case .paragraph(let r): .paragraph(f(r)); case .quote(let q): .quote(q.map(f)); case .image(let s, let r): .image(s, f(r)); case .caption(let r): .caption(f(r)); case .entry(let r): .entry(f(r))
        case .list(let l): .list(l.map { var i = $0; i.runs = f(i.runs); return i }); case .table(let t): .table(t.map { $0.map(f) })
        case .code, .rule, .gap, .anchor: self
        }
    }
    func each(_ f: ([Prose.Run]) -> Void) { _ = mapped { f($0); return $0 } }
}
