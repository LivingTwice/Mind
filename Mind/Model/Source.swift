import Foundation

/// Une source : ce qu'il faut savoir d'un ouvrage pour le citer dans n'importe quel style.
struct Source: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case book = "livre", chapter = "chapitre", article = "article", press = "presse", thesis = "these", report = "rapport", site = "site", film = "film", talk = "communication", law = "loi", archive = "archive", other = "autre"
        var label: String { switch self { case .book: "Livre"; case .chapter: "Chapitre d’un livre"; case .article: "Article de revue"; case .press: "Article de presse"; case .thesis: "Thèse ou mémoire"; case .report: "Rapport"; case .site: "Page web"; case .film: "Film ou vidéo"; case .talk: "Communication"; case .law: "Texte juridique"; case .archive: "Archive"; case .other: "Autre" } }
        /// Le pluriel, pour une bibliographie classée.
        var shelf: String { switch self { case .book: "Ouvrages"; case .chapter: "Chapitres d’ouvrages"; case .article: "Articles"; case .press: "Presse"; case .thesis: "Thèses et mémoires"; case .report: "Rapports"; case .site: "Sites et pages web"; case .film: "Films et vidéos"; case .talk: "Communications"; case .law: "Textes juridiques"; case .archive: "Archives"; case .other: "Autres sources" } }
        var shelfAbroad: String { switch self { case .book: "Books"; case .chapter: "Book chapters"; case .article: "Articles"; case .press: "Press"; case .thesis: "Theses"; case .report: "Reports"; case .site: "Websites"; case .film: "Films and videos"; case .talk: "Conference papers"; case .law: "Legal texts"; case .archive: "Archives"; case .other: "Other sources" } }
        var symbol: String { switch self { case .book: "book.closed"; case .chapter: "bookmark"; case .article: "doc.text"; case .press: "newspaper"; case .thesis: "graduationcap"; case .report: "chart.bar.doc.horizontal"; case .site: "globe"; case .film: "film"; case .talk: "person.wave.2"; case .law: "building.columns"; case .archive: "archivebox"; case .other: "questionmark.folder" } }
        /// Un titre contenu dans un autre se met entre guillemets, l'autre en italique.
        var inside: Bool { [.chapter, .article, .press, .site, .talk].contains(self) }
        /// Ce qu'il faut remplir, dans l'ordre où on le lit.
        var fields: [Field] {
            switch self {
            case .book: [.author, .title, .editor, .translator, .edition, .volume, .place, .publisher, .year, .isbn, .doi, .url]
            case .chapter: [.author, .title, .editor, .container, .edition, .volume, .place, .publisher, .year, .pages, .doi, .url]
            case .article: [.author, .title, .container, .volume, .issue, .year, .pages, .doi, .url]
            case .press: [.author, .title, .container, .date, .year, .pages, .url, .seen]
            case .thesis: [.author, .title, .genre, .publisher, .place, .year, .url]
            case .report: [.author, .title, .issue, .place, .publisher, .year, .pages, .doi, .url]
            case .site: [.author, .title, .container, .date, .year, .url, .seen]
            case .film: [.author, .title, .genre, .publisher, .year, .url, .seen]
            case .talk: [.author, .title, .container, .place, .date, .year, .pages, .doi, .url]
            case .law: [.title, .container, .issue, .date, .year, .url]
            case .archive: [.author, .title, .genre, .container, .issue, .place, .date, .year, .url]
            case .other: [.author, .title, .container, .publisher, .place, .date, .year, .pages, .url, .seen]
            }
        }
        func name(_ f: Field) -> String {
            switch (self, f) {
            case (.film, .author): "Réalisation"; case (.film, .publisher): "Production"; case (.chapter, .container): "Titre du livre"; case (.article, .container): "Revue"; case (.press, .container): "Journal"; case (.site, .container): "Nom du site"; case (.talk, .container): "Colloque"; case (.law, .container): "Journal officiel, code…"
            case (.archive, .container): "Fonds, centre d’archives"; case (.archive, .issue): "Cote"; case (.thesis, .publisher): "Université"; case (.law, .issue), (.report, .issue): "Numéro"; default: f.label
            }
        }
        /// Sans cela, la référence boite.
        var needed: [Field] { switch self { case .book: [.author, .title, .publisher, .year]; case .chapter: [.author, .title, .container, .publisher, .year, .pages]; case .article: [.author, .title, .container, .year, .pages]; case .press: [.title, .container, .date]; case .thesis: [.author, .title, .publisher, .year]; case .report: [.title, .publisher, .year]; case .site: [.title, .url, .seen]; case .film: [.author, .title, .year]; case .talk: [.author, .title, .container, .year]; case .law: [.title, .date]; case .archive: [.title, .container, .issue]; case .other: [.title] } }
    }
    enum Field: String, Codable, CaseIterable, Sendable {
        case author, title, editor, translator, container, publisher, place, year, date, edition, volume, issue, pages, genre, url, doi, isbn, seen
        var label: String { switch self { case .author: "Auteurs"; case .title: "Titre"; case .editor: "Sous la direction de"; case .translator: "Traduction"; case .container: "Dans"; case .publisher: "Éditeur"; case .place: "Lieu"; case .year: "Année"; case .date: "Date"; case .edition: "Édition"; case .volume: "Volume"; case .issue: "Numéro"; case .pages: "Pages"; case .genre: "Type"; case .url: "Adresse web"; case .doi: "DOI"; case .isbn: "ISBN"; case .seen: "Consulté le" } }
        var hint: String { switch self { case .author: "Nom, Prénom ; Nom, Prénom"; case .editor, .translator: "Nom, Prénom"; case .edition: "2"; case .pages: "45-67"; case .date, .seen: "3 mars 2026"; case .genre: "Facultatif"; default: "" } }
        var short: Bool { [.year, .date, .edition, .volume, .issue, .pages, .seen, .place].contains(self) }
    }
    /// La clé qui la nomme dans le texte : `[@camus1942]`.
    var id = "", kind = Kind.book, data: [String: String] = [:]
    /// La carte de Mind d'où elle vient, et ce que l'on en retient pour soi.
    var card = "", note = ""
    init(_ kind: Kind = .book, _ fields: [Field: String] = [:], id: String = "") { self.kind = kind; for (k, v) in fields where !v.clean.isEmpty { data[k.rawValue] = v.clean }; self.id = id }
    init(from d: Decoder) throws { let c = try d.container(keyedBy: CodingKeys.self); func get<T: Decodable>(_ k: CodingKeys, _ f: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? f }; id = get(.id, ""); kind = get(.kind, .other); data = get(.data, [:]); card = get(.card, ""); note = get(.note, "") }
    subscript(_ f: Field) -> String { get { (data[f.rawValue] ?? "").clean } set { data[f.rawValue] = newValue.isEmpty ? nil : newValue } }

    struct Name: Equatable, Sendable {
        var last = "", first = ""
        /// Une institution se cite entière.
        var group: Bool { first.isEmpty }
        /// « Jean-Paul » devient « J.-P. ».
        func initials(_ dot: String = ".", _ gap: String = " ", dash: Bool = true) -> String { first.split(separator: " ").map { w in w.split(separator: "-").compactMap(\.first).map { $0.uppercased() + dot }.joined(separator: dash ? "-" : "") }.joined(separator: gap) }
    }
    /// « Camus, Albert ; Sartre, Jean-Paul », « Albert Camus et Jean-Paul Sartre », « {Ministère de la Culture} ».
    static func names(_ s: String) -> [Name] {
        let s = s.replacingOccurrences(of: "\n", with: ";").clean; guard !s.isEmpty else { return [] }
        var parts = s.contains(";") ? s.components(separatedBy: ";") : s.components(separatedBy: " and ")
        if parts.count == 1, !s.contains("{") {
            // « Paul Martin, Anne Roy & Luc Petit » : sans point-virgule, une virgule sépare des gens dès que chacun porte prénom et nom.
            let some = s.replacingOccurrences(of: "\\s+(&|et)\\s+", with: ",", options: .regularExpression).components(separatedBy: ",").map(\.clean).filter { !$0.isEmpty }
            if some.count > 1, some.allSatisfy({ $0.contains(" ") }) || some.count > 2 && s.range(of: "\\s(&|et)\\s", options: .regularExpression) != nil && some[0].contains(" ") { parts = some } else if s.range(of: "\\s(&|et)\\s", options: .regularExpression) != nil, !s.contains(","), some.allSatisfy({ $0.contains(" ") }) { parts = some }
        }
        return parts.map(\.clean).filter { !$0.isEmpty }.map { p in
            if p.hasPrefix("{"), p.hasSuffix("}") { return Name(last: String(p.dropFirst().dropLast())) }
            if let c = p.firstIndex(of: ",") { return Name(last: String(p[..<c]).clean, first: String(p[p.index(after: c)...]).clean) }
            let w = p.components(separatedBy: " ").filter { !$0.isEmpty }; guard w.count > 1, p.folded.range(of: "\\b(universite|ministere|institut|societe|association|centre|organisation|commission|conseil|office|agence|assemblee|bibliotheque|musee|collectif|fondation|university|department)\\b", options: .regularExpression) == nil else { return Name(last: p) }
            // La particule minuscule reste avec le nom : « Simone de Beauvoir ».
            let at = w.dropFirst().firstIndex { ["de", "du", "des", "d’", "van", "von", "der", "den", "di", "da", "della", "del", "le", "la", "ter", "ten"].contains($0) } ?? w.count - 1
            return Name(last: w[at...].joined(separator: " "), first: w[..<at].joined(separator: " "))
        }
    }
    var authors: [Name] { Self.names(self[.author]) }
    var editors: [Name] { Self.names(self[.editor]) }
    /// L'année, même quand seule la date est donnée.
    var when: String { let y = self[.year]; return y.isEmpty ? self[.date].first("([12][0-9]{3})") ?? "" : y }
    /// La ligne qui la résume dans une liste.
    var brief: String { let a = authors.first ?? editors.first; return [a.map { $0.last + (authors.count > 1 ? " et al." : "") } ?? "", when].filter { !$0.isEmpty }.joined(separator: ", ") }
    var lacks: [Field] { kind.needed.filter { self[$0].isEmpty && !($0 == .author && !self[.editor].isEmpty) && !($0 == .publisher && !self[.place].isEmpty) && !($0 == .date && !self[.year].isEmpty) } }

    /// Une clé lisible, unique dans l'ouvrage.
    func key(among all: [Source]) -> String {
        let who = (authors.first ?? editors.first)?.last ?? self[.title].words.first { $0.count > 3 } ?? "source"
        let base = who.folded.filter { $0.isLetter || $0.isNumber }.prefix(18) + when.filter(\.isNumber).prefix(4), taken = Set(all.map(\.id)); var k = String(base.isEmpty ? "source" : base), n = 0
        while taken.contains(k) { k = base + (n < 26 ? String(UnicodeScalar(97 + n)!) : "\(n)"); n += 1 }
        return k
    }
    /// Le même ouvrage, d'où qu'il vienne.
    func same(_ o: Source) -> Bool {
        if !card.isEmpty, card == o.card { return true }
        if !self[.doi].isEmpty, self[.doi].folded == o[.doi].folded { return true }
        return !self[.title].isEmpty && self[.title].folded == o[.title].folded && when == o.when && authors.first?.last.folded == o.authors.first?.last.folded
    }

    /// Ce qu'une carte de Mind sait déjà de l'ouvrage.
    static func from(_ c: Card) -> Source {
        var kind: Kind = switch c.kind { case .book: .book; case .article: .press; case .film, .series, .video: .film; case .podcast, .song, .album: .other; case .pdf: .report; case .quote, .highlight: c.facts["Source"].map { !$0.clean.isEmpty } == true || !c.title.clean.isEmpty ? .book : .other; default: c.way.isEmpty ? .other : .site }
        if c.kind == .pdf, !(c.facts["DOI"] ?? "").isEmpty { kind = .article }
        var s = Source(kind); let day = { (d: Date) in d.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "fr_FR"))) }
        let who = [c.author, c.facts["Réalisation"] ?? "", c.facts["Auteur"] ?? ""].first { !$0.clean.isEmpty } ?? ""
        // Une revue ou un site qui signe ses propres pages n'a ni nom ni prénom.
        s[.author] = !who.isEmpty && [c.facts["Source"] ?? "", c.domain].contains { $0.folded == who.folded } ? "{\(who.clean)}" : names(who).map { $0.group ? ($0.last.contains(" ") ? "{\($0.last)}" : $0.last) : "\($0.last), \($0.first)" }.joined(separator: " ; ")
        s[.title] = [.quote, .highlight].contains(c.kind) ? (c.facts["Source"] ?? c.title).clean : c.name
        s[.year] = (c.facts["Année"] ?? c.facts["Date"] ?? "").first("([12][0-9]{3})") ?? ""; s[.publisher] = c.facts["Éditeur"] ?? ""; s[.isbn] = c.facts["ISBN"] ?? ""; s[.doi] = c.facts["DOI"] ?? ""
        if [.press, .site].contains(kind) { s[.container] = c.facts["Source"] ?? c.domain; s[.date] = c.facts["Publié"] ?? c.facts["Date"] ?? "" }
        if !c.way.isEmpty, [.press, .site, .film, .report, .article].contains(kind) { s[.url] = c.way; if [.press, .site, .film].contains(kind) { s[.seen] = day(c.created) } }
        s.card = c.id; return s
    }

    // MARK: BibTeX et RIS

    private static let bib: [(Field, String)] = [(.author, "author"), (.title, "title"), (.editor, "editor"), (.translator, "translator"), (.publisher, "publisher"), (.place, "address"), (.year, "year"), (.date, "date"), (.edition, "edition"), (.volume, "volume"), (.issue, "number"), (.pages, "pages"), (.url, "url"), (.doi, "doi"), (.isbn, "isbn"), (.seen, "urldate")]
    var bibtex: String {
        let type = switch kind { case .book: "book"; case .chapter: "incollection"; case .article, .press: "article"; case .thesis: self[.genre].folded.contains("m") && !self[.genre].folded.contains("doctorat") && !self[.genre].isEmpty ? "mastersthesis" : "phdthesis"; case .report: "techreport"; case .site: "online"; case .talk: "inproceedings"; default: "misc" }
        var out: [String] = []
        for (f, k) in Self.bib { var v = self[f]; if v.isEmpty { continue }; var k = k
            if [.author, .editor, .translator].contains(f) { v = Self.names(v).map { $0.group ? "{\($0.last)}" : "\($0.last), \($0.first)" }.joined(separator: " and ") }
            if f == .publisher { k = kind == .thesis ? "school" : kind == .report ? "institution" : "publisher" }; if f == .pages { v = v.replacingOccurrences(of: "[-–]+", with: "--", options: .regularExpression) }
            out.append("  \(k) = {\(v)}")
        }
        if !self[.container].isEmpty { out.append("  \(kind == .article || kind == .press ? "journal" : kind == .site ? "organization" : kind == .archive || kind == .law ? "howpublished" : "booktitle") = {\(self[.container])}") }
        if !self[.genre].isEmpty { out.append("  type = {\(self[.genre])}") }
        return "@\(type){\(id),\n" + out.joined(separator: ",\n") + "\n}"
    }
    var ris: String {
        let type = switch kind { case .book: "BOOK"; case .chapter: "CHAP"; case .article: "JOUR"; case .press: "NEWS"; case .thesis: "THES"; case .report: "RPRT"; case .site: "ELEC"; case .film: "VIDEO"; case .talk: "CONF"; case .law: "STAT"; case .archive: "MANSCPT"; case .other: "GEN" }
        var l = ["TY  - \(type)", "ID  - \(id)"]; func add(_ k: String, _ v: String) { if !v.isEmpty { l.append("\(k)  - \(v)") } }
        for a in authors { add("AU", a.group ? a.last : "\(a.last), \(a.first)") }; for a in editors { add("ED", a.group ? a.last : "\(a.last), \(a.first)") }
        add("TI", self[.title]); add("T2", self[.container]); add("PB", self[.publisher]); add("CY", self[.place]); add("PY", when); add("DA", self[.date]); add("ET", self[.edition]); add("VL", self[.volume]); add("IS", self[.issue])
        let p = self[.pages].components(separatedBy: CharacterSet(charactersIn: "-–")).map(\.clean).filter { !$0.isEmpty }; if let a = p.first { add("SP", a) }; if p.count > 1 { add("EP", p[p.count - 1]) }
        add("DO", self[.doi]); add("SN", self[.isbn]); add("UR", self[.url]); add("M3", self[.genre]); l.append("ER  - "); return l.joined(separator: "\n")
    }
    /// Une bibliothèque Zotero, JabRef ou Mendeley, en BibTeX ou en RIS.
    static func read(_ text: String) -> [Source] { text.range(of: "(?m)^\\s*TY\\s{0,2}-", options: .regularExpression) != nil ? readRIS(text) : readBib(text) }
    private static func readBib(_ text: String) -> [Source] {
        let s = Array(text), n = s.count; var out: [Source] = [], i = 0
        func blank() { while i < n, s[i].isWhitespace || s[i] == "," { i += 1 } }
        func word(_ stop: (Character) -> Bool) -> String { var w = ""; while i < n, !stop(s[i]) { w.append(s[i]); i += 1 }; return w.clean }
        while i < n {
            guard s[i] == "@" else { i += 1; continue }; i += 1
            let type = word { $0 == "{" || $0 == "(" }.lowercased(); guard i < n else { break }; i += 1
            if ["comment", "preamble", "string"].contains(type) { var d = 1; while i < n, d > 0 { if s[i] == "{" { d += 1 } else if s[i] == "}" { d -= 1 }; i += 1 }; continue }
            var r = Source(); r.id = word { $0 == "," || $0 == "}" }.replacingOccurrences(of: "[^\\p{L}\\p{N}_:.+/-]", with: "", options: .regularExpression); var f: [String: String] = [:]
            while i < n {
                blank(); if i >= n || s[i] == "}" || s[i] == ")" { i += 1; break }
                let k = word { $0 == "=" || $0 == "}" }.lowercased(); guard i < n, s[i] == "=" else { continue }; i += 1; blank(); var v = ""
                while i < n, s[i] != ",", s[i] != "}" {
                    if s[i] == "{" { var d = 1; i += 1; while i < n { if s[i] == "\\", i + 1 < n { v.append(s[i]); v.append(s[i + 1]); i += 2; continue }; if s[i] == "{" { d += 1 } else if s[i] == "}" { d -= 1; if d == 0 { i += 1; break } }; v.append(s[i]); i += 1 } }
                    else if s[i] == "\"" { i += 1; var d = 0; while i < n, s[i] != "\"" || d > 0 { if s[i] == "{" { d += 1 } else if s[i] == "}" { d -= 1 }; v.append(s[i]); i += 1 }; i += 1 }
                    else { v.append(s[i]); i += 1 }
                    while i < n, s[i].isWhitespace || s[i] == "#" { i += 1 }
                }
                f[k] = v.clean
            }
            r.kind = switch type { case "book", "booklet", "manual", "collection", "proceedings", "mvbook": .book; case "incollection", "inbook": .chapter; case "article": f["entrysubtype"] == "newspaper" || f["journal"] == nil && f["journaltitle"] == nil ? .press : .article; case "phdthesis", "mastersthesis", "thesis": .thesis; case "techreport", "report": .report; case "online", "electronic", "webpage", "www": .site; case "inproceedings", "conference": .talk; case "movie", "video": .film; case "legislation", "jurisdiction", "legal": .law; default: f["url"] != nil && f["publisher"] == nil ? .site : .other }
            for (k, t) in bib { if let v = f[t] { r[k] = [.author, .editor, .translator].contains(k) ? v.components(separatedBy: " and ").map { let w = $0.clean; return w.hasPrefix("{") && w.hasSuffix("}") ? w : plain(w) }.joined(separator: " ; ") : plain(v) } }
            r[.container] = plain(f["journal"] ?? f["journaltitle"] ?? f["booktitle"] ?? f["organization"] ?? f["howpublished"] ?? ""); if r[.publisher].isEmpty { r[.publisher] = plain(f["school"] ?? f["institution"] ?? "") }; if r[.place].isEmpty { r[.place] = plain(f["location"] ?? "") }
            r[.genre] = plain(f["type"] ?? (type == "mastersthesis" ? "Mémoire de master" : type == "phdthesis" ? "Thèse de doctorat" : "")); if r[.issue].isEmpty { r[.issue] = plain(f["issue"] ?? "") }
            if r[.year].isEmpty, let y = r[.date].first("^([12][0-9]{3})") { r[.year] = y; if r[.date] == y { r[.date] = "" } }
            if let sub = f["subtitle"], !sub.isEmpty { r[.title] += r[.title].isEmpty ? plain(sub) : " : " + plain(sub) }
            r[.pages] = r[.pages].replacingOccurrences(of: "-{2,}|–", with: "-", options: .regularExpression)
            if r.id.isEmpty { r.id = r.key(among: out) }; if !r[.title].isEmpty { out.append(r) }
        }
        return out
    }
    private static let accents: [Character: String] = ["'": "\u{301}", "`": "\u{300}", "^": "\u{302}", "\"": "\u{308}", "~": "\u{303}", "c": "\u{327}", "v": "\u{30C}", "=": "\u{304}", ".": "\u{307}", "u": "\u{306}", "H": "\u{30B}", "k": "\u{328}", "r": "\u{30A}"]
    /// Le texte sous les commandes de LaTeX : `{\'e}` est un é.
    static func plain(_ t: String) -> String {
        var s = t; for (a, b) in [("\\&", "&"), ("\\%", "%"), ("\\_", "_"), ("\\$", "$"), ("\\#", "#"), ("\\oe", "œ"), ("\\OE", "Œ"), ("\\ae", "æ"), ("\\AE", "Æ"), ("\\ss", "ß"), ("\\o ", "ø"), ("\\textendash", "–"), ("\\textemdash", "—"), ("---", "—"), ("~", "\u{A0}"), ("``", "“"), ("''", "”")] { if a == "~", s.contains("\\~") { continue }; s = s.replacingOccurrences(of: a, with: b) }
        s = s.replacingOccurrences(of: "\\\\(emph|textit|mkbibemph)\\{([^{}]*)\\}", with: "*$2*", options: .regularExpression)
        for m in s.matches("\\{?\\\\(['`^\"~=.]|[cvuHkr](?=[\\s{]))\\s*\\{?\\\\?([a-zA-Z])\\}?\\}?") { if let k = m[1].first, let mark = accents[k] { s = s.replacingOccurrences(of: m[0], with: (m[2] + mark).precomposedStringWithCanonicalMapping) } }
        return s.replacingOccurrences(of: "\\\\text[a-z]{2}\\{", with: "", options: .regularExpression).replacingOccurrences(of: "[{}]", with: "", options: .regularExpression).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).clean
    }
    private static func readRIS(_ text: String) -> [Source] {
        var out: [Source] = [], r = Source(), names: [Field: [String]] = [:], first = "", open = false
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            guard let m = raw.matches("^\\s*([A-Z][A-Z0-9])\\s{0,2}-\\s?(.*)$").first else { continue }; let k = m[1].uppercased(), v = m[2].clean
            switch k {
            case "TY": open = true; let k: Kind = switch v { case "BOOK", "EBOOK", "EDBOOK": .book; case "CHAP", "ECHAP": .chapter; case "JOUR", "EJOUR", "MGZN": .article; case "NEWS", "BLOG": .press; case "THES": .thesis; case "RPRT", "GOVDOC": .report; case "ELEC", "WEB": .site; case "VIDEO", "MPCT": .film; case "CONF", "CPAPER": .talk; case "STAT", "BILL", "CASE", "LEGAL": .law; case "MANSCPT", "UNPB": .archive; default: .other }; r = Source(k); names = [:]; first = ""
            case "ER": if open { for (f, l) in names { r[f] = l.joined(separator: " ; ") }; if r[.pages].isEmpty { r[.pages] = first }; if r.id.isEmpty || out.contains(where: { $0.id == r.id }) { r.id = r.key(among: out) }; if !r[.title].isEmpty { out.append(r) } }; open = false
            case "AU", "A1": names[.author, default: []].append(v); case "ED", "A2", "A3": names[.editor, default: []].append(v); case "A4": names[.translator, default: []].append(v)
            case "TI", "T1": r[.title] = v; case "T2", "JO", "JF", "BT", "J2": if r[.container].isEmpty || k == "T2" || k == "JF" { r[.container] = v }; case "PB": r[.publisher] = v; case "CY": r[.place] = v
            case "PY", "Y1": r[.year] = v.first("([12][0-9]{3})") ?? v; case "DA": let d = v.split(separator: "/").map(String.init); if d.count > 2 { r[.date] = d[0] + "-" + d[1] + "-" + d[2] } else if r[.year].isEmpty { r[.year] = v.first("([12][0-9]{3})") ?? "" }
            case "ET": r[.edition] = v; case "VL": r[.volume] = v; case "IS": r[.issue] = v; case "SP": first = v; case "EP": r[.pages] = first.isEmpty || first == v || first.contains("-") ? first : first + "-" + v
            case "DO": r[.doi] = v; case "SN": if r.kind != .article { r[.isbn] = v }; case "UR", "L1": if r[.url].isEmpty { r[.url] = v }; case "Y2": r[.seen] = v.split(separator: "/").prefix(3).joined(separator: "-"); case "M3": r[.genre] = v
            case "ID": r.id = v.replacingOccurrences(of: "[^\\p{L}\\p{N}_:.+/-]", with: "", options: .regularExpression)
            default: break
            }
        }
        return out
    }
}
