import Foundation

/// Un endroit où mener : la page exacte de l'œuvre quand on la connaît, sinon la recherche de son titre.
struct Door: Identifiable, Equatable, Sendable {
    var name: String, url: String, exact = false
    var id: String { name }
}

/// Où peut mener une carte. Le lien d'origine reste gardé : en choisir un autre ne change ni la fiche, ni sa couverture.
enum Doors {
    /// Ce qui est sûr sans rien demander à personne.
    static func plain(_ c: Card) -> [Door] {
        let title = c.title.components(separatedBy: CharacterSet(charactersIn: ":(—"))[0].clean, who = c.author.components(separatedBy: CharacterSet(charactersIn: ",&"))[0].clean
        func find(_ name: String, _ base: String, _ key: String, _ words: String, _ more: [String: String] = [:]) -> Door { Door(name: name, url: Net.query(base, more.merging([key: words]) { a, _ in a })) }
        func path(_ name: String, _ base: String, _ words: String) -> Door { Door(name: name, url: base + (words.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")) }
        let both = [title, who].filter { !$0.isEmpty }.joined(separator: " ")
        guard !title.isEmpty else { return [] }
        let wiki = find("Wikipédia", "https://fr.wikipedia.org/w/index.php", "search", c.kind.isObject ? both : title)
        return switch c.kind {
        case .book, .pdf: [find("Goodreads", "https://www.goodreads.com/search", "q", both), find("Babelio", "https://www.babelio.com/recherche", "Recherche", both), find("SensCritique", "https://www.senscritique.com/search", "query", title), find("Open Library", "https://openlibrary.org/search", "q", both), wiki]
        case .film, .series:
            [c.facts["imdb"].map { Door(name: "IMDb", url: "https://www.imdb.com/title/\($0)/", exact: true) } ?? find("IMDb", "https://www.imdb.com/find/", "q", title), find("AlloCiné", "https://www.allocine.fr/rechercher/", "q", title), find("SensCritique", "https://www.senscritique.com/search", "query", title)]
            + (c.kind == .film ? [path("Letterboxd", "https://letterboxd.com/search/", title)] : []) + [find("Netflix", "https://www.netflix.com/search", "q", title), find("JustWatch", "https://www.justwatch.com/fr/recherche", "q", title), wiki]
        case .album, .song, .playlist: [find("Apple Music", "https://music.apple.com/fr/search", "term", both), path("Spotify", "https://open.spotify.com/search/", both), path("Deezer", "https://www.deezer.com/search/", both), find("YouTube Music", "https://music.youtube.com/search", "q", both), find("Bandcamp", "https://bandcamp.com/search", "q", both), wiki]
        case .podcast: [path("Spotify", "https://open.spotify.com/search/", title), path("Deezer", "https://www.deezer.com/search/", title)]
        case .place:
            [Door(name: "Plans", url: Net.query("https://maps.apple.com/", c.facts["lat"].flatMap { a in c.facts["lon"].map { ["q": title, "ll": "\(a),\($0)"] } } ?? ["q": title + ", " + (c.facts["Adresse"] ?? "")]), exact: true),
             Door(name: "Google Maps", url: Net.query("https://www.google.com/maps/search/", ["api": "1", "query": [title, c.facts["Adresse"] ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")]), exact: true), find("Tripadvisor", "https://www.tripadvisor.fr/Search", "q", title), wiki]
        case .game: [find("Steam", "https://store.steampowered.com/search/", "term", title), find("SensCritique", "https://www.senscritique.com/search", "query", title), wiki]
        case .app: [find("App Store", "https://www.apple.com/fr/search/" , "q", title), wiki]
        default: [wiki]
        }
    }
    /// Les pages exactes, à mesure qu'elles se trouvent. Une adresse qui n'est pas sûrement la bonne reste une recherche.
    static func exact(_ c: Card) -> AsyncStream<Door> {
        AsyncStream { out in
            let work = Task {
                await withTaskGroup(of: [Door].self) { g in
                    switch c.kind {
                    case .book, .pdf: g.addTask { await babelio(c).map { [$0] } ?? [] }; g.addTask { await best(c).map { [$0] } ?? [] }
                    case .film, .series: if let id = c.facts["imdb"] { g.addTask { await known(id) } }
                    case .album:
                        g.addTask { (await Catalog.deezer([c.title, c.author].joined(separator: " "))).first { same($0.title, $0.author, c) }.map { [Door(name: "Deezer", url: $0.url, exact: true)] } ?? [] }
                        g.addTask { (await Catalog.itunes([c.title, c.author].joined(separator: " "), "album", .album, limit: 6)).first { same($0.title, $0.author, c) }.map { [Door(name: "Apple Music", url: $0.url, exact: true)] } ?? [] }
                    default: break
                    }
                    for await found in g { for d in found { out.yield(d) } }
                }
                out.finish()
            }
            out.onTermination = { _ in work.cancel() }
        }
    }
    private static func flat(_ s: String) -> String { s.components(separatedBy: CharacterSet(charactersIn: ":(—"))[0].folded.words.joined(separator: " ") }
    /// Même titre, et au moins un nom de l'auteur en commun.
    private static func same(_ title: String, _ author: String, _ c: Card) -> Bool {
        let mine = Set(c.author.folded.words.filter { $0.count > 2 })
        return flat(title) == flat(c.title) && (mine.isEmpty || !mine.isDisjoint(with: author.folded.words))
    }

    struct Reader: Sendable { var title: String, author: String, url: String, art: String, votes: Int }
    static func goodreads(_ term: String) async -> [Reader] {
        (await Net.json(Net.query("https://www.goodreads.com/book/auto_complete", ["format": "json", "q": term])) as? [[String: Any]] ?? []).map { r in
            // La vignette porte sa taille dans son nom : sans elle, l'image est entière.
            let art = r.string("imageUrl").replacingOccurrences(of: "\\._S[XY]\\d+_(?=\\.)", with: "", options: .regularExpression)
            return Reader(title: r.string("bookTitleBare"), author: (r["author"] as? [String: Any])?.string("name") ?? "", url: "https://www.goodreads.com" + r.string("bookUrl"), art: art.contains("nophoto") ? "" : art, votes: r["ratingsCount"] as? Int ?? 0)
        }
    }
    private static func best(_ c: Card) async -> Door? {
        let own = c.title.components(separatedBy: CharacterSet(charactersIn: ":(—"))[0].clean
        return (await goodreads([own, c.author].joined(separator: " "))).filter { same($0.title, $0.author, c) }.max { $0.votes < $1.votes }.map { Door(name: "Goodreads", url: $0.url, exact: true) }
    }
    /// Babelio ne répond qu'à un formulaire. Ses adresses se lisent : /livres/Barjavel-La-Nuit-des-temps/3018.
    private static func babelio(_ c: Card) async -> Door? {
        let own = c.title.components(separatedBy: CharacterSet(charactersIn: ":(—"))[0].clean
        guard let page = await Net.form("https://www.babelio.com/recherche", ["Recherche": [own, c.author].joined(separator: " ").clean]) else { return nil }
        let name = c.author.folded.words.last ?? "", title = own.folded.words.joined()
        let hit = page.matches("/livres/([^/\"'?<> ]+)/(\\d+)").first { m in
            let slug = m[1].folded.words.joined()
            return slug.hasSuffix(title) && slug.count - title.count < 30 && (name.count < 3 || slug.contains(name))
        }
        return hit.map { Door(name: "Babelio", url: "https://www.babelio.com" + $0[0], exact: true) }
    }
    /// Wikidata connaît le numéro d'un même film chez chacun.
    private static func known(_ imdb: String) async -> [Door] {
        let api = "https://www.wikidata.org/w/api.php"
        guard let raw = await Net.json(Net.query(api, ["action": "query", "list": "search", "srsearch": "haswbstatement:P345=\(imdb)", "srlimit": "1", "format": "json"])) as? [String: Any], let q = ((raw["query"] as? [String: Any])?["search"] as? [[String: Any]])?.first?.string("title"),
              let about = await Net.json(Net.query(api, ["action": "wbgetentities", "ids": q, "props": "claims|sitelinks", "sitefilter": "frwiki", "format": "json"])) as? [String: Any], let e = (about["entities"] as? [String: Any])?[q] as? [String: Any] else { return [] }
        func value(_ p: String) -> String? { ((((e["claims"] as? [String: Any])?[p] as? [[String: Any]])?.first?["mainsnak"] as? [String: Any])?["datavalue"] as? [String: Any])?.string("value") }
        var out: [Door] = []
        for (name, p, form) in [("AlloCiné", "P1265", "https://www.allocine.fr/film/fichefilm_gen_cfilm=$1.html"), ("AlloCiné", "P1267", "https://www.allocine.fr/series/ficheserie_gen_cserie=$1.html"), ("Letterboxd", "P6127", "https://letterboxd.com/film/$1/"), ("Netflix", "P1874", "https://www.netflix.com/title/$1"), ("SensCritique", "P10100", "https://www.senscritique.com/film/-/$1")] {
            if let v = value(p), !v.isEmpty { out.append(Door(name: name, url: form.replacingOccurrences(of: "$1", with: v), exact: true)) }
        }
        if let page = ((e["sitelinks"] as? [String: Any])?["frwiki"] as? [String: Any])?.string("title"), let path = page.replacingOccurrences(of: " ", with: "_").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) { out.append(Door(name: "Wikipédia", url: "https://fr.wikipedia.org/wiki/" + path, exact: true)) }
        return out
    }
}
