import Foundation

/// Ce que l'on sait d'une œuvre : de quoi elle parle, qui l'a faite, où elle se regarde. L'œuvre est d'abord reconnue à coup sûr, par son numéro ou par le titre exact de son article. Un article qui la cite en passant, comme celui d'un de ses acteurs, ne compte pas.
struct Lore: Equatable, Sendable {
    var title = "", page = "", imdb = "", text = "", maker = "", channel = "", plot = ""
    var genres: [String] = [], subjects: [String] = []
    var isEmpty: Bool { text.isEmpty && genres.isEmpty && maker.isEmpty && channel.isEmpty }
}

extension Catalog {
    /// Les natures dont une encyclopédie parle.
    static let told: Set<Kind> = [.film, .series, .book]

    static func lore(_ c: Card) async -> Lore? {
        if c.kind != .book, let u = c.facts["imdb"].flatMap({ URL(string: "https://www.imdb.com/title/\($0)/") }) ?? c.url.webURL, let (property, id) = Links.screens(u), let l = await lore(property, id), !l.isEmpty { return l }
        guard let (title, a) = await article(on: c) else { return nil }
        var l = Lore(); l.page = title; tell(&l, a, [c.facts["Genre"] ?? ""])
        if c.kind == .book, !l.genres.contains("roman"), (a.categories.joined(separator: ", ") + String(a.intro.prefix(300))).folded.range(of: "\\broman\\b", options: .regularExpression) != nil { l.genres.append("roman") }
        return l
    }
    /// L'œuvre qui porte ce numéro, telle que Wikidata la connaît, puis son article en français.
    static func lore(_ property: String, _ id: String) async -> Lore? {
        let api = "https://www.wikidata.org/w/api.php"
        let raw = await Net.json(Net.query(api, ["action": "query", "list": "search", "srsearch": "haswbstatement:\(property)=\(id)", "srlimit": "1", "format": "json"])) as? [String: Any]
        guard let q = ((raw?["query"] as? [String: Any])?["search"] as? [[String: Any]])?.first?.string("title"), !q.isEmpty,
              let about = await Net.json(Net.query(api, ["action": "wbgetentities", "ids": q, "props": "labels|descriptions|sitelinks|claims", "languages": "fr|en", "sitefilter": "frwiki", "format": "json"])) as? [String: Any],
              let e = (about["entities"] as? [String: Any])?[q] as? [String: Any] else { return nil }
        func said(_ key: String, _ lang: String) -> String { ((e[key] as? [String: Any])?[lang] as? [String: Any])?.string("value") ?? "" }
        let claims = e["claims"] as? [String: Any] ?? [:]
        func values(_ p: String) -> [Any] { (claims[p] as? [[String: Any]] ?? []).filter { $0.string("rank") != "deprecated" }.compactMap { (($0["mainsnak"] as? [String: Any])?["datavalue"] as? [String: Any])?["value"] } }
        func items(_ p: String) -> [String] { values(p).compactMap { ($0 as? [String: Any])?.string("id") } }
        var l = Lore(); l.title = said("labels", "fr"); if l.title.isEmpty { l.title = said("labels", "en") }
        l.imdb = property == "P345" ? id : values("P345").first as? String ?? ""
        l.page = ((e["sitelinks"] as? [String: Any])?["frwiki"] as? [String: Any])?.string("title") ?? ""
        // Genre, sujet, chaîne, créateur, réalisateur, auteur : des numéros, dont il faut encore les noms.
        let genres = items("P136"), topics = items("P921"), home = items("P449"), makers = items("P170") + items("P57") + items("P50")
        let ask = Array((home.prefix(2) + makers.prefix(4) + genres.prefix(14) + topics.prefix(10)).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.prefix(50))
        async let words = ask.isEmpty ? nil : Net.json(Net.query(api, ["action": "wbgetentities", "ids": ask.joined(separator: "|"), "props": "labels", "languages": "fr|en", "format": "json"])) as? [String: Any]
        let own = l.page; async let page = own.isEmpty ? nil : article(own)
        // L'article existe mais n'a pas répondu : mieux vaut revenir plus tard que garder une moitié de réponse.
        let (w, a) = await (words, page); if !own.isEmpty, a == nil || !ask.isEmpty && w == nil { return nil }
        let names = w?["entities"] as? [String: Any]
        func name(_ q: String, french: Bool = false) -> String { let n = (names?[q] as? [String: Any])?["labels"] as? [String: [String: Any]]; return n?["fr"]?.string("value") ?? (french ? nil : n?["en"]?.string("value")) ?? "" }
        l.channel = home.map { name($0) }.first { !$0.isEmpty } ?? ""
        l.maker = makers.map { name($0) }.reduce(into: [String]()) { if !$1.isEmpty, !$0.contains($1) { $0.append($1) } }.prefix(2).joined(separator: ", ")
        l.subjects = topics.map { name($0, french: true) }.filter { !$0.isEmpty }
        // La description tient en une ligne choisie avec soin : elle pèse double.
        tell(&l, a, [genres.map { name($0) }.joined(separator: ", "), said("descriptions", "fr"), said("descriptions", "en"), said("descriptions", "en")])
        return l
    }
    /// Ce que l'article ajoute : le résumé, l'histoire, les genres et les sujets.
    private static func tell(_ l: inout Lore, _ a: Article?, _ sources: [String]) {
        if let a {
            l.text = a.intro; l.plot = a.plot; if l.maker.isEmpty { l.maker = maker(a.intro) }
            l.subjects = (l.subjects + Genres.subjects(a.categories)).reduce(into: []) { r, s in if !r.contains(where: { $0.folded == s.folded }) { r.append(s) } }
        }
        // La première phrase d'un article nomme le genre, la suite parle d'autre chose.
        l.genres = Genres.read(sources + [a?.categories.joined(separator: ", ") ?? "", String((a?.intro ?? "").prefix(220))])
    }

    typealias Article = (intro: String, plot: String, categories: [String])
    /// Un article dont on connaît le titre exact.
    static func article(_ page: String) async -> Article? {
        let raw = await Net.json(Net.query("https://fr.wikipedia.org/w/api.php", ["action": "query", "format": "json", "titles": page, "prop": "extracts|categories", "explaintext": "1", "cllimit": "80", "clshow": "!hidden", "redirects": "1"])) as? [String: Any]
        guard let p = ((raw?["query"] as? [String: Any])?["pages"] as? [String: [String: Any]])?.values.first else { return nil }
        let whole = p.string("extract"), parts = whole.components(separatedBy: "\n== "); guard !whole.clean.isEmpty else { return nil }
        let story = parts.dropFirst().first { $0.folded.range(of: "^(synopsis|resume|intrigue|histoire|argument|scenario|trame|presentation|synopsis et details|resume detaille)[^\\n]{0,30}==", options: .regularExpression) != nil }
        let plot = story.map { $0.drop { $0 != "\n" }.replacingOccurrences(of: "=+[^=\\n]*=+", with: "", options: .regularExpression).clean } ?? ""
        let kinds = (p["categories"] as? [[String: Any]] ?? []).map { $0.string("title").components(separatedBy: ":").dropFirst().joined(separator: ":") }
        return (brief(parts[0].clean, 900), brief(plot, 1600), kinds)
    }
    /// Coupe à la fin d'une phrase, jamais au milieu.
    private static func brief(_ s: String, _ n: Int) -> String {
        guard s.count > n else { return s }
        let head = String(s.prefix(n)); guard let end = head.range(of: "[.!?…»](?=\\s)", options: [.regularExpression, .backwards]) else { return head + "…" }
        return String(head[..<end.upperBound])
    }
    private static let sort: [Kind: (word: String, sign: String)] = [
        .film: ("film", "\\bfilm|metrage|telefilm|thriller|documentaire"), .series: ("série télévisée", "\\bserie|feuilleton|sitcom|\\banime\\b"),
        .book: ("livre", "\\broman|\\blivre|\\bessai|recueil|nouvelle|ouvrage|\\bconte|poeme|bande dessinee|manga|autobiograph|piece de theatre|\\boeuvre|\\brecit|\\btraite")
    ]
    /// L'article de cette œuvre, ou rien : le titre doit être le sien, la première phrase dire sa nature, et ce n'est jamais celui d'une personne.
    private static func article(on c: Card) async -> (String, Article)? {
        guard let s = sort[c.kind] else { return nil }
        let own = c.title.components(separatedBy: CharacterSet(charactersIn: ":(—"))[0].clean, year = String((c.facts["Année"] ?? "").prefix(4)), who = c.author.folded.words.last ?? ""
        guard own.count > 1 else { return nil }
        func flat(_ t: String, _ cut: String = "(") -> String { t.components(separatedBy: CharacterSet(charactersIn: cut))[0].folded.words.joined(separator: " ") }
        let found = await wikis([own, s.word, c.kind == .book ? c.author : year].filter { !$0.isEmpty }.joined(separator: " "), 6)
        let hit = found.first { p in
            let head = String(p.text.prefix(320)).folded
            // « Sapiens : Une brève histoire de l'humanité » : le sous-titre est tantôt là, tantôt non.
            guard [flat(p.title), flat(p.title, "(:")].contains(where: [flat(own), flat(c.title)].contains), head.range(of: s.sign, options: .regularExpression) != nil, !person(p.text) else { return false }
            return c.kind == .book ? who.count < 3 || p.text.folded.contains(who) : year.isEmpty || "\(p.title) \(p.text)".contains(year)
        }
        guard let hit, let a = await article(hit.title) else { return nil }
        return (hit.title, a)
    }
    /// « Brandon Perea, né le 25 mai 1995 à Chicago, est un acteur… » : l'article d'une personne.
    static func person(_ text: String) -> Bool { String(text.prefix(260)).folded.range(of: "\\bnee? (le|en|a|vers)\\b|\\best une? ([a-z-]+ ){0,3}(acteur|actrice|realisat|chant|music|ecrivain|auteur|romanci|scenarist|comedien|product|humorist|journalist|footballeu|politi)", options: .regularExpression) != nil }

    /// Reporte ce savoir sur la carte. Rien de ce qui s'y trouve déjà n'est perdu, sauf un résumé qui parlait d'autre chose.
    static func apply(_ l: Lore, to c: inout Card) {
        if !l.text.isEmpty, c.text.clean.isEmpty || c.kind != .book && person(c.text) { c.text = l.text }
        if c.author.isEmpty { c.author = l.maker }
        if !l.channel.isEmpty { c.facts["Diffusion"] = l.channel }
        if !l.imdb.isEmpty { c.facts["imdb"] = l.imdb }
        if (c.facts["Genre"] ?? "").isEmpty, !l.genres.isEmpty { let g = l.genres.prefix(3).joined(separator: ", "); c.facts["Genre"] = g.prefix(1).uppercased() + g.dropFirst() }
        c.lists["genres"] = l.genres; if !l.subjects.isEmpty { c.lists["subjects"] = Array(l.subjects.prefix(12)) }; if !l.plot.isEmpty { c.lists["plot"] = [l.plot] }
    }
}
