import Foundation

/// Chercher une citation : un auteur, puis un mot ou plusieurs. Trois sources se complètent et se contrôlent : Wikiquote et ses références, Wikisource et le texte même des œuvres, Babelio et ses lecteurs.
enum Quotes {
    // MARK: Qui

    /// Les personnes de ce nom, les plus connues d'abord, avec de quoi les distinguer.
    static func people(_ term: String) async -> [Voice] {
        let want = term.folded.words; guard !want.isEmpty else { return [] }
        if let kept: [Voice] = await Shelf.shared.read("qui|" + want.joined(separator: " ")) { return kept }
        // Une personne a une date ou un lieu de naissance : une station de métro du même nom n'en a pas.
        var people = await ask("fr.wikipedia.org", ["generator": "search", "gsrsort": "incoming_links_desc", "gsrlimit": "10", "gsrnamespace": "0", "gsrsearch": want.map { "intitle:\($0)*" }.joined(separator: " ") + " insource:\"Catégorie Naissance\"", "prop": "description|pageprops", "ppprop": "wikibase_item"]), firm = people != nil
        if people?["pages"] == nil { people = await ask("fr.wikiquote.org", ["generator": "prefixsearch", "gpslimit": "8", "gpssearch": term.clean, "prop": "description|pageprops", "ppprop": "wikibase_item"]); firm = firm && people != nil }
        guard let people else { return [] }
        let found = (people["pages"] as? [String: [String: Any]] ?? [:]).values.sorted { ($0["index"] as? Int ?? 99) < ($1["index"] as? Int ?? 99) }.compactMap { p -> Voice? in
            let name = p.string("title").replacingOccurrences(of: "\\s*\\([^)]*\\)$", with: "", options: .regularExpression), have = name.folded.words
            // Une redirection peut mener à un autre nom : celui qu'on tape doit se lire dans celui qu'on propose.
            guard want.allSatisfy({ w in have.contains { $0.hasPrefix(w) } }) else { return nil }
            return Voice(name: name, about: p.string("description"), id: (p["pageprops"] as? [String: Any])?.string("wikibase_item") ?? "")
        }
        let best = Array(found.prefix(7)); if firm { await Shelf.shared.keep("qui|" + want.joined(separator: " "), best) }
        return best
    }
    /// Une question au moteur d'un wiki. Il répond parfois qu'il est occupé, ou qu'on en a trop posé dans la minute : ce n'est pas « rien ». On attend, puis on redemande.
    private static func ask(_ host: String, _ what: [String: String]) async -> [String: Any]? {
        for turn in 0..<3 {
            if turn > 0 { try? await Task.sleep(for: .seconds(2)); await Net.calm() }
            guard !Task.isCancelled, let raw = await Net.json(Net.query("https://\(host)/w/api.php", what.merging(["action": "query", "format": "json"]) { a, _ in a })) as? [String: Any] else { continue }
            if raw["error"] == nil { return raw["query"] as? [String: Any] ?? [:] }
        }
        return nil
    }
    /// Ses pages sur chaque site. Si personne ne répond, son nom suffit pour ouvrir Wikiquote.
    static func know(_ v: Voice) async -> Voice {
        if !v.quote.isEmpty || !v.babelio.isEmpty { return v }
        let key = "voix|" + (v.id.isEmpty ? v.name.folded : v.id)
        if let kept: Voice = await Shelf.shared.read(key) { return kept }
        var w = v
        // Un nom entier se lit sur sa page, sans déranger le moteur. S'il désigne autre chose qu'une personne, on cherche.
        var entity: [String: Any]?
        if w.id.isEmpty, case .page(let html, _) = await Net.page(wiki("fr.wikipedia.org", v.name)), let id = html.first("\"wgWikibaseItemId\":\\s*\"(Q\\d+)\""), let e = await item(id), human(e) { entity = e; w.id = id }
        if w.id.isEmpty { let all = await people(v.name); w = all.first { $0.name.folded == v.name.folded } ?? all.first { $0.signs(v.name, whole: true) } ?? v }
        if entity == nil, !w.id.isEmpty { entity = await item(w.id) }
        guard let e = entity else { var b = w; b.quote = w.name; return b }
        let sites = e["sitelinks"] as? [String: [String: Any]] ?? [:]
        w.label = ((e["labels"] as? [String: [String: Any]])?["fr"])?.string("value") ?? ""
        if let title = sites["frwiki"]?.string("title"), !title.isEmpty { w.name = title.replacingOccurrences(of: "\\s*\\([^)]*\\)$", with: "", options: .regularExpression) }
        func claim(_ p: String) -> Any? { value(e, p) }
        w.quote = sites["frwikiquote"]?.string("title") ?? ""; w.english = sites["enwikiquote"]?.string("title") ?? ""; w.library = sites["frwikisource"]?.string("title") ?? ""
        w.babelio = claim("P3630") as? String ?? ""; w.died = Int(((claim("P570") as? [String: Any])?.string("time") ?? "").dropFirst().prefix(4)) ?? 0
        await Shelf.shared.keep(key, w)
        return w
    }

    private static func item(_ id: String) async -> [String: Any]? {
        guard case .page(let text, _) = await Net.page("https://www.wikidata.org/wiki/Special:EntityData/\(id).json") else { return nil }
        return ((try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]).flatMap { ($0["entities"] as? [String: [String: Any]])?.values.first }
    }
    private static func value(_ e: [String: Any], _ claim: String) -> Any? { ((((e["claims"] as? [String: [[String: Any]]])?[claim]?.first?["mainsnak"] as? [String: Any])?["datavalue"]) as? [String: Any])?["value"] }
    private static func human(_ e: [String: Any]) -> Bool { (value(e, "P31") as? [String: Any])?.string("id") == "Q5" }

    // MARK: Quoi

    /// Ce qu'on connaît de lui sans chercher : sa page, et ses phrases les plus aimées. `nil` : personne n'a pu répondre, ce qui n'est pas ne rien trouver.
    static func known(_ v: Voice) async -> [Saying]? {
        async let a = wikiquote(v), b = popular(v)
        let (x, y) = await (a, b)
        if x == nil, y == nil { return nil }
        return await Task.detached { read(Sayings.gather((x ?? []) + (y ?? []))) }.value
    }
    /// Ce que chaque source donne pour ces mots, à mesure qu'elle répond.
    static func search(_ v: Voice, _ ask: Wording.Ask) -> AsyncStream<[Saying]> {
        AsyncStream { flow in
            let work = Task {
                await withTaskGroup(of: [Saying].self) { g in
                    g.addTask { await readers(v, ask) }; g.addTask { await texts(v, ask) }; g.addTask { await elsewhere(v, ask) }
                    for await found in g where !Task.isCancelled && !found.isEmpty { flow.yield(found) }
                }
                flow.finish()
            }
            flow.onTermination = { _ in work.cancel() }
        }
    }
    /// Réunit, et prépare chaque phrase à être cherchée.
    static func blend(_ all: [Saying]) async -> [Saying] { await Task.detached { read(Sayings.gather(all)) }.value }
    private static func read(_ all: [Saying]) -> [Saying] { all.map(\.ready) }

    private static func wikiquote(_ v: Voice) async -> [Saying]? {
        guard !v.quote.isEmpty || !v.english.isEmpty else { return [] }
        let key = "wikiquote|" + (v.id.isEmpty ? v.name.folded : v.id)
        if let kept: [Saying] = await Shelf.shared.read(key) { return kept }
        var found: [Saying] = []
        if !v.quote.isEmpty {
            let link = wiki("fr.wikiquote.org", v.quote)
            switch await Net.page(link) {
            case .page(let html, _): found = await Task.detached { Sayings.wikiquote(html, v, own: true, link: link) }.value
            case .silent: return await Shelf.shared.read(key, stale: true)
            case .none: break
            }
        }
        if found.isEmpty, !v.english.isEmpty {
            let link = wiki("en.wikiquote.org", v.english)
            switch await Net.page(link) {
            case .page(let html, _): found = await Task.detached { Sayings.english(html, v, link: link) }.value
            case .silent: return await Shelf.shared.read(key, stale: true)
            case .none: break
            }
        }
        await Shelf.shared.keep(key, found)
        return found
    }
    private static func popular(_ v: Voice) async -> [Saying]? {
        guard !v.babelio.isEmpty else { return [] }
        let key = "babelio|" + v.babelio
        if let kept: [Saying] = await Shelf.shared.read(key) { return kept }
        guard let home = await shop(v) else { return await Shelf.shared.read(key, stale: true) }
        var found: [Saying] = []
        for n in 1...2 { if case .page(let html, _) = await Net.page(home + "?a=a&pageN=\(n)") { found += await Task.detached { Sayings.babelio(html, v) }.value } }
        guard !found.isEmpty else { return nil }
        await Shelf.shared.keep(key, found)
        return found
    }
    /// Babelio ne cherche qu'à l'adresse qui porte le nom de l'auteur : /auteur/Albert-Camus/2615.
    private static func shop(_ v: Voice) async -> String? {
        let key = "adresse|" + v.babelio
        if let kept: String = await Shelf.shared.read(key) { return kept }
        guard case .page(_, let url) = await Net.page("https://www.babelio.com/auteur/x/\(v.babelio)"), url.path.hasPrefix("/auteur/") else { return nil }
        let home = "https://www.babelio.com" + url.path + "/citations"; await Shelf.shared.keep(key, home)
        return home
    }
    /// Les lecteurs de Babelio ont recopié des milliers de passages, et on peut y chercher un mot.
    private static func readers(_ v: Voice, _ ask: Wording.Ask) async -> [Saying] {
        guard !v.babelio.isEmpty else { return [] }
        let key = "lecteurs|\(v.babelio)|" + ask.key
        if let kept: [Saying] = await Shelf.shared.read(key) { return kept }
        guard let home = await shop(v) else { return await Shelf.shared.read(key, stale: true) ?? [] }
        var found: [Saying] = []
        // Le mot fait partie de l'adresse, sinon Babelio ressert la page qu'il vient de montrer sans chercher.
        for n in 1...4 {
            guard !Task.isCancelled else { return found }
            guard let html = await Net.form(home + "?a=a&pageN=\(n)&mot=\(String(ask.key.stableHash, radix: 36))", ["Recherche": ask.terms.map(\.trunk).joined(separator: " "), "recherche": " "], latin: true) else { if n == 1 { return await Shelf.shared.read(key, stale: true) ?? [] }; break }
            found += await Task.detached { Sayings.babelio(html, v, ask: ask) }.value
            if html.components(separatedBy: "id=\"B_CIT").count < 20 { break }
        }
        await Shelf.shared.keep(key, found)
        return found
    }
    /// Le texte des œuvres libres de droits, lu phrase par phrase.
    private static func texts(_ v: Voice, _ ask: Wording.Ask) async -> [Saying] {
        guard !v.library.isEmpty else { return [] }
        let key = "textes|\(v.id)|" + ask.key
        if let kept: [Saying] = await Shelf.shared.read(key) { return kept }
        let near = ask.terms.map { $0.run.isEmpty ? $0.raw : $0.run.joined(separator: " ") }.joined(separator: " ")
        // Les mots proches les uns des autres, dans une page qui mène à la sienne.
        let what = "linksto:\"\(v.library)\" " + (ask.terms.count > 1 ? "\"\(near)\"~20~" : near + " -intitle:\"\(near)\"")
        guard let raw = await self.ask("fr.wikisource.org", ["list": "search", "srlimit": "40", "srnamespace": "0", "srprop": "size", "srsearch": what]) else { return await Shelf.shared.read(key, stale: true) ?? [] }
        var found: [Saying] = [], tried = 0, seen: [String: Int] = [:]
        for hit in raw["search"] as? [[String: Any]] ?? [] where (hit["size"] as? Int ?? 0) < 600_000 && !hit.string("title").hasSuffix("Texte entier") && tried < 9 && found.count < 24 {
            // Deux pages par œuvre : un seul livre ne prend pas toute la place.
            let book = hit.string("title").components(separatedBy: "/")[0]; seen[book, default: 0] += 1; guard seen[book]! < 3 else { continue }
            guard !Task.isCancelled else { return found }
            let link = wiki("fr.wikisource.org", hit.string("title")); tried += 1
            if case .page(let html, _) = await Net.page(link) { found += await Task.detached { Array(Sayings.wikisource(html, v, ask, link: link).prefix(4)) }.value }
        }
        await Shelf.shared.keep(key, found)
        return found
    }
    /// Contrôle dans le texte des œuvres ce que des lecteurs ont recopié. Une seule question porte sur plusieurs phrases, et seule la phrase entière fait foi.
    static func trace(_ v: Voice, _ doubts: [Saying]) async -> [Saying] {
        guard !v.library.isEmpty else { return [] }
        let asked = doubts.filter { !$0.sure && $0.proof != .wrong && $0.lang == "fr" && $0.key.components(separatedBy: " ").count > 5 }.prefix(8)
        guard !asked.isEmpty else { return [] }
        let key = "controle|\(v.id)|" + String(asked.map(\.key).joined(separator: "|").stableHash, radix: 36)
        if let kept: [Saying] = await Shelf.shared.read(key) { return kept }
        // Cinq mots pris au milieu : assez pour reconnaître une phrase, assez peu pour toutes les demander.
        let runs = asked.map { s -> String in let w = s.text.components(separatedBy: CharacterSet(charactersIn: "\n.!?;:[]…")).max { $0.count < $1.count }!.split { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "’" && $0 != "-" }; return "\"" + w.dropFirst(max(0, (w.count - 5) / 2)).prefix(5).joined(separator: " ") + "\"" }
        guard !Task.isCancelled, let raw = await self.ask("fr.wikisource.org", ["list": "search", "srlimit": "24", "srnamespace": "0", "srprop": "size", "srsearch": runs.joined(separator: " OR ")]) else { return [] }
        var out: [Saying] = [], left = Array(asked), tried = 0
        for hit in raw["search"] as? [[String: Any]] ?? [] where !left.isEmpty && tried < 10 && !hit.string("title").hasSuffix("Texte entier") {
            guard !Task.isCancelled else { return out }
            let link = wiki("fr.wikisource.org", hit.string("title")); tried += 1
            guard case .page(let html, _) = await Net.page(link), html.utf8.count < 3_000_000 else { continue }
            let here = left
            let found = await Task.detached { () -> [Saying] in
                guard let from = Sayings.colophon(html, v) else { return [] }
                let page = Sayings.flat(html)
                return here.filter { Sayings.proven($0, in: page) }.map { var s = $0; s.proof = .read; s.page = link; (s.work, s.year, s.spot) = from; if !s.sources.contains("Wikisource") { s.sources.insert("Wikisource", at: 0) }; return s }
            }.value
            out += found; left.removeAll { l in found.contains { $0.text == l.text } }
        }
        await Shelf.shared.keep(key, out)
        return out
    }
    /// Les phrases du même auteur rangées sur Wikiquote à la page d'un thème ou d'une œuvre.
    private static func elsewhere(_ v: Voice, _ ask: Wording.Ask) async -> [Saying] {
        let key = "ailleurs|\(v.id.isEmpty ? v.name.folded : v.id)|" + ask.key
        if let kept: [Saying] = await Shelf.shared.read(key) { return kept }
        guard let raw = await self.ask("fr.wikiquote.org", ["list": "search", "srlimit": "6", "srnamespace": "0", "srprop": "", "srsearch": "\"\(v.name)\" " + ask.terms.map(\.raw).joined(separator: " ")]) else { return await Shelf.shared.read(key, stale: true) ?? [] }
        var found: [Saying] = []
        for t in (raw["search"] as? [[String: Any]] ?? []).map({ $0.string("title") }) where t != v.quote {
            guard !Task.isCancelled else { return found }
            let link = wiki("fr.wikiquote.org", t)
            if case .page(let html, _) = await Net.page(link) { found += await Task.detached { Sayings.wikiquote(html, v, own: false, link: link) }.value }
        }
        await Shelf.shared.keep(key, found)
        return found
    }
    private static func wiki(_ host: String, _ title: String) -> String { "https://\(host)/wiki/" + (title.replacingOccurrences(of: " ", with: "_").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "?;"))) ?? "") }

    /// Ce qui a été lu reste un mois sur le Mac : la même recherche répond aussitôt, même hors ligne, et personne n'est interrogé deux fois.
    private actor Shelf {
        static let shared = Shelf()
        private struct Box<T: Codable>: Codable { var key: String, date: Date, value: T }
        private let folder: URL = {
            let nook = ProcessInfo.processInfo.environment["MIND_LIBRARY"].map { URL(fileURLWithPath: $0) } ?? URL.cachesDirectory.appending(path: Bundle.main.bundleIdentifier ?? "Mind")
            let f = nook.appending(path: "Citations"); try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
            return f
        }()
        private func file(_ key: String) -> URL { folder.appending(path: String(key.stableHash, radix: 36) + ".json") }
        func read<T: Codable>(_ key: String, stale: Bool = false) -> T? {
            guard let d = try? Data(contentsOf: file(key)), let b = try? JSONDecoder().decode(Box<T>.self, from: d), b.key == key, stale || b.date.timeIntervalSinceNow > -30 * 86400 else { return nil }
            return b.value
        }
        func keep<T: Codable>(_ key: String, _ value: T) { try? JSONEncoder().encode(Box(key: key, date: .now, value: value)).write(to: file(key), options: .atomic) }
    }
}
