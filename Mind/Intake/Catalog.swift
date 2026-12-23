import Foundation

/// Recherche de fiches dans des catalogues publics : livres, musique, films, podcasts, apps.
struct Listing: Identifiable, Equatable {
    var id = UUID().uuidString
    var kind: Kind
    var title = "", author = "", detail = "", art = "", url = "", text = ""
    var facts: [String: String] = [:]
}

enum Catalog {
    enum Shelf: String, CaseIterable, Identifiable {
        case books = "Livres", music = "Albums", songs = "Singles", films = "Films et séries", podcasts = "Podcasts", apps = "Apps"
        var id: String { rawValue }
        var symbol: String { [.books: "book.closed", .music: "opticaldisc", .songs: "music.note", .films: "film", .podcasts: "mic", .apps: "app.dashed"][self]! }
    }

    static func search(_ term: String, _ shelf: Shelf) async -> [Listing] {
        switch shelf {
        case .books:
            async let a = itunes(term, "ebook", .book), b = library(term)
            let (first, second) = await (a, b)
            var seen = Set<String>()
            // Une même œuvre peut sortir des deux catalogues.
            return (first + second).filter { seen.insert($0.title.folded.words.prefix(4).joined() + $0.author.folded.words.suffix(1).joined()).inserted }
        case .music:
            async let a = itunes(term, "album", .album), b = deezer(term)
            let (first, second) = await (a, b)
            var seen = Set<String>()
            // Un disque d'un seul morceau sort comme un single, à sa place : ce que l'on cherche reste en tête.
            return (first + second).filter { seen.insert(($0.title.folded.words + $0.author.folded.words + [$0.kind.rawValue]).joined()).inserted }
        case .songs: return await itunes(term, "song", .song)
        case .podcasts: return await itunes(term, "podcast", .podcast)
        case .apps: return await itunes(term, "software", .app) + itunes(term, "macSoftware", .app)
        case .films: return await films(term)
        }
    }

    static func itunes(_ term: String, _ entity: String, _ kind: Kind, limit: Int = 18) async -> [Listing] {
        let raw = await Net.json(Net.query("https://itunes.apple.com/search", ["term": term, "country": "fr", "lang": "fr_fr", "entity": entity, "limit": "\(limit)"])) as? [String: Any]
        return (raw?["results"] as? [[String: Any]] ?? []).map { item($0, kind) }
    }
    /// Les magasins ajoutent « - Single » ou « - EP » au nom des disques.
    private static func disc(_ album: String) -> String { album.replacingOccurrences(of: "\\s+-\\s+(Single|EP)$", with: "", options: .regularExpression) }
    static func deezer(_ term: String) async -> [Listing] {
        let raw = await Net.json(Net.query("https://api.deezer.com/search/album", ["q": term, "limit": "14"])) as? [String: Any]
        return (raw?["data"] as? [[String: Any]] ?? []).map { d in
            var l = Listing(kind: .album); l.title = d.string("title"); l.author = (d["artist"] as? [String: Any])?.string("name") ?? ""
            l.art = d.string("cover_xl"); l.url = d.string("link"); l.facts = ["Titres": d.string("nb_tracks")].filter { !$0.value.isEmpty }; return lone(l)
        }.filter { !$0.title.isEmpty && !$0.art.isEmpty }
    }
    static func lookup(_ id: String, _ entity: String? = nil) async -> [[String: Any]] {
        var q = ["id": id, "country": "fr"]; if let entity { q["entity"] = entity }
        return ((await Net.json(Net.query("https://itunes.apple.com/lookup", q)) as? [String: Any])?["results"] as? [[String: Any]]) ?? []
    }
    static func item(_ r: [String: Any], _ kind: Kind) -> Listing {
        var l = Listing(kind: kind)
        l.title = kind == .album ? disc(r.string("collectionName")) : r.string("trackName")
        l.author = r.string("artistName")
        l.art = large(r.string("artworkUrl512").isEmpty ? r.string("artworkUrl100") : r.string("artworkUrl512"))
        l.url = kind == .album ? r.string("collectionViewUrl") : r.string("trackViewUrl")
        l.text = r.string("description").replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression).unescaped
        let year = String(r.string("releaseDate").prefix(4))
        if !year.isEmpty { l.facts["Année"] = year }
        let genre = r.string("primaryGenreName").isEmpty ? (r["genres"] as? [String])?.first ?? "" : r.string("primaryGenreName")
        if !genre.isEmpty { l.facts["Genre"] = genre }
        if kind == .album { l.facts["Titres"] = r.string("trackCount"); l.facts["apple"] = r.string("collectionId") }
        if kind == .song {
            l.facts["Album"] = r.string("collectionName"); l.facts["preview"] = r.string("previewUrl")
            if let ms = r["trackTimeMillis"] as? Double { l.facts["Durée"] = clock(ms / 1000) }
        }
        if kind == .podcast { l.facts["Épisodes"] = r.string("trackCount") }
        if kind == .app { l.facts["Éditeur"] = r.string("sellerName"); l.facts["Prix"] = r.string("formattedPrice") }
        l.facts = l.facts.filter { !$0.value.isEmpty }
        l.detail = [year, genre].filter { !$0.isEmpty }.joined(separator: " · ")
        return lone(l)
    }
    /// Une fiche d'album qui ne compte qu'un morceau est celle d'un single.
    private static func lone(_ l: Listing) -> Listing { guard l.kind == .album, l.facts["Titres"] == "1" else { return l }; var l = l; l.kind = .song; l.facts["Titres"] = nil; return l }
    /// Les vignettes d'Apple acceptent une taille plus grande dans l'adresse.
    static func large(_ art: String) -> String { art.replacingOccurrences(of: "/\\d+x\\d+bb", with: "/1200x1200bb", options: .regularExpression) }
    static func clock(_ s: Double) -> String {
        let t = Int(s); return t >= 3600 ? String(format: "%d h %02d", t / 3600, t % 3600 / 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
    /// Titres d'un album avec leurs extraits de trente secondes.
    static func tracks(_ appleID: String) async -> [(name: String, length: String, preview: String)] {
        await lookup(appleID, "song").filter { $0.string("wrapperType") == "track" }.map {
            ($0.string("trackName"), clock(($0["trackTimeMillis"] as? Double ?? 0) / 1000), $0.string("previewUrl"))
        }
    }

    static func library(_ term: String) async -> [Listing] {
        let raw = await Net.json(Net.query("https://openlibrary.org/search.json", ["q": term, "limit": "14", "fields": "key,title,author_name,cover_i,first_publish_year,number_of_pages_median,publisher"])) as? [String: Any]
        return (raw?["docs"] as? [[String: Any]] ?? []).compactMap { d in
            var l = Listing(kind: .book)
            l.title = d.string("title"); l.author = (d["author_name"] as? [String])?.first ?? ""
            guard !l.title.isEmpty else { return nil }
            if let cover = d["cover_i"] as? Int { l.art = "https://covers.openlibrary.org/b/id/\(cover)-L.jpg" }
            l.url = "https://openlibrary.org" + d.string("key")
            l.facts = ["Année": d.string("first_publish_year"), "Pages": d.string("number_of_pages_median")].filter { !$0.value.isEmpty }
            l.detail = d.string("first_publish_year")
            return l
        }
    }

    /// `translated` : IMDb comprend un titre français mais répond par le titre d'origine. Wikipédia confirme alors, par l'année, qu'il s'agit du même film, et le titre français reste.
    static func films(_ term: String, translated: Bool = false) async -> [Listing] {
        var list = await imdb(term)
        guard translated, let first = list.first, first.title.folded != term.folded, let year = first.facts["Année"]?.prefix(4) else { return list }
        let page = await wikis("\(term) film", 4).first { p in
            let about = p.text.folded
            return bare(p.title).folded == term.folded && (about.contains("film") || about.contains("serie")) && "\(p.title) \(p.text)".contains(year)
        }
        if let page { list[0].title = bare(page.title) }
        return list
    }
    private static func imdb(_ term: String) async -> [Listing] {
        let path = term.folded.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? term
        let raw = await Net.json("https://v3.sg.media-imdb.com/suggestion/x/\(path).json") as? [String: Any]
        return (raw?["d"] as? [[String: Any]] ?? []).compactMap { d in
            let type = d.string("qid")
            guard ["movie", "tvSeries", "tvMiniSeries", "tvMovie", "short"].contains(type) else { return nil }
            var l = Listing(kind: type.hasPrefix("tv") && type != "tvMovie" ? .series : .film)
            l.title = d.string("l"); l.url = "https://www.imdb.com/title/\(d.string("id"))/"
            l.art = ((d["i"] as? [String: Any])?.string("imageUrl") ?? "").replacingOccurrences(of: "._V1_.jpg", with: "._V1_QL80_UX900_.jpg")
            let year = d.string("yr").isEmpty ? d.string("y") : d.string("yr")
            l.facts = ["Année": year, "Avec": d.string("s")].filter { !$0.value.isEmpty }
            l.detail = [l.kind.label, year].joined(separator: " · ")
            return l
        }
    }
    typealias Page = (title: String, text: String, image: String, url: String)
    /// Une édition libre de droits, prête à lire.
    struct Free: Equatable, Sendable { var title: String, url: String, size: Int, french: Bool }
    @MainActor private static var known: [String: Free?] = [:]
    /// Cherche l'œuvre au Projet Gutenberg, en français d'abord. Rien n'est téléchargé tant que l'on ne le demande pas.
    @MainActor static func free(_ title: String, _ author: String) async -> Free? {
        let own = title.components(separatedBy: CharacterSet(charactersIn: ":(—")).first?.clean ?? title, names = author.folded.words.filter { $0.count > 3 }, key = own.folded + "|" + author.folded
        guard own.count > 2, !names.isEmpty else { return nil }
        if let k = known[key] { return k }
        guard let u = URL(string: Net.query("https://www.gutenberg.org/ebooks/search.opds/", ["query": own + " " + (names.last ?? "")])), let (d, _) = await Net.data(u, limit: 4_000_000) else { return nil }
        let entries = String(decoding: d, as: UTF8.self).matches("<entry>(.*?)</entry>").compactMap { m -> (id: String, title: String, french: Bool)? in
            guard let id = m[1].first("/ebooks/(\\d+)\\.opds</id>"), let t = m[1].first("<title>(.*?)</title>")?.unescaped, let who = m[1].first("<content[^>]*>(.*?)</content>")?.unescaped.folded, names.contains(where: who.contains) else { return nil }
            let bare = t.replacingOccurrences(of: "\\s*\\([A-Z][a-z]+\\)$", with: "", options: .regularExpression), a = bare.components(separatedBy: CharacterSet(charactersIn: ":;,")).first!.folded.words, b = own.folded.words
            return a == b || bare.folded.words == b ? (id, bare, t.hasSuffix("(French)")) : nil
        }
        var best: Free?
        if let e = entries.first(where: \.french) ?? entries.first, let detail = URL(string: "https://www.gutenberg.org/ebooks/\(e.id).opds"), let (d, _) = await Net.data(detail, limit: 4_000_000) {
            let links = String(decoding: d, as: UTF8.self).matches("<link type=\"application/epub\\+zip\"[^>]*length=\"(\\d+)\"[^>]*href=\"([^\"]+)\"")
            if let l = links.first(where: { $0[2].contains("epub3") }) ?? links.first(where: { $0[2].contains(".images") }) ?? links.first { best = Free(title: e.title, url: l[2].unescaped, size: Int(l[1]) ?? 0, french: e.french) }
        }
        known[key] = .some(best); return best
    }
    static func wiki(_ term: String) async -> Page? { await wikis(term, 1).first }
    /// Pages de Wikipédia, de la plus pertinente à la moins pertinente.
    static func wikis(_ term: String, _ limit: Int) async -> [Page] {
        let raw = await Net.json(Net.query("https://fr.wikipedia.org/w/api.php", ["action": "query", "format": "json", "generator": "search", "gsrsearch": term, "gsrlimit": "\(limit)",
            "prop": "extracts|pageimages|info", "exintro": "1", "explaintext": "1", "exchars": "900", "piprop": "original", "inprop": "url"])) as? [String: Any]
        let pages = (raw?["query"] as? [String: Any])?["pages"] as? [String: [String: Any]] ?? [:]
        return pages.values.sorted { ($0["index"] as? Int ?? 99) < ($1["index"] as? Int ?? 99) }.map { ($0.string("title"), $0.string("extract"), ($0["original"] as? [String: Any])?.string("source") ?? "", $0.string("fullurl")) }
    }
    /// « Les Évadés (film, 1994) » devient « Les Évadés ».
    private static func bare(_ title: String) -> String { title.components(separatedBy: " (")[0] }
    /// Cherche l'auteur d'une citation sur Wikiquote. Mieux vaut ne rien dire que d'attribuer au hasard.
    static func quoteAuthor(_ quote: String) async -> String? {
        let phrase = quote.words.prefix(9).joined(separator: " ")
        guard quote.words.count >= 5 else { return nil }
        let raw = await Net.json(Net.query("https://fr.wikiquote.org/w/api.php", ["action": "query", "format": "json", "list": "search", "srsearch": "\"\(phrase)\"", "srlimit": "4"])) as? [String: Any]
        let hits = (raw?["query"] as? [String: Any])?["search"] as? [[String: Any]] ?? []
        // Les pages d'auteur portent un nom propre, les pages de thème un seul mot.
        return hits.map { $0.string("title") }.first { t in
            let w = t.split(separator: " "); return (2...5).contains(w.count) && w.allSatisfy { $0.first?.isUppercase == true || $0.count <= 3 } && !t.contains(":")
        }
    }

    /// Transforme une fiche en carte, visuel compris.
    static func card(_ l: Listing, media: URL) async -> Card { var c = await sketch(l, media: media); await enrich(&c); return c }
    /// La carte et sa couverture, sans attendre le résumé ni la liste des titres.
    static func sketch(_ l: Listing, media: URL) async -> Card {
        var c = Card(l.kind, l.title)
        c.author = l.author; c.url = l.url; c.facts = l.facts; c.text = l.text
        if let art = await picture(l.art, media: media) { c.cover = art.file; c.aspect = art.aspect }
        return c
    }
    /// Certaines pochettes n'existent pas en grand format : on redescend plutôt que de renoncer.
    static func picture(_ art: String, media: URL) async -> (file: String, aspect: Double)? {
        guard !art.isEmpty else { return nil }
        if let hit = await Net.image(art, into: media) { return hit }
        let small = art.replacingOccurrences(of: "/1200x1200bb", with: "/600x600bb").replacingOccurrences(of: "-L.jpg", with: "-M.jpg")
        return small == art ? nil : await Net.image(small, into: media)
    }

    /// Œuvres dont la couverture se cherche par le titre.
    static let covered: Set<Kind> = [.book, .film, .series, .album, .song, .podcast]
    /// Fiches qui correspondent vraiment à cette œuvre, avec un visuel. Une couverture fausse serait pire qu'une couverture dessinée.
    static func matches(_ c: Card, loose: Bool) async -> [Listing] {
        // « Sapiens : Une brève histoire… » : les catalogues omettent souvent le sous-titre.
        let title = c.title.components(separatedBy: CharacterSet(charactersIn: ":(—–"))[0].clean, who = c.author.folded.words.filter { $0.count > 2 }
        guard title.count > 1 else { return [] }
        let term = [title, c.author].filter { !$0.isEmpty }.joined(separator: " ")
        let found: [Listing] = switch c.kind {
        case .book: await search(term, .books)
        case .film, .series: await films(title, translated: true)
        case .album: await itunes(term, "album", .album, limit: 10)
        case .song: await itunes(term, "song", .song, limit: 10)
        case .podcast: await itunes(title, "podcast", .podcast, limit: 10)
        default: []
        }
        if !loose, c.author.isEmpty { return [sure(found, c.title, "") ?? sure(found, title, "")].compactMap { $0 } }
        let key = title.folded.words.joined(separator: " ")
        return found.filter { l in
            guard !l.art.isEmpty else { return false }
            let other = l.title.folded.words.joined(separator: " ")
            guard other == key || other.hasPrefix(key + " ") || key.hasPrefix(other + " ") && other.count > 5 else { return false }
            return who.isEmpty || l.author.isEmpty || !Set(l.author.folded.words).isDisjoint(with: who)
        }
    }
    /// L'œuvre dont il s'agit à coup sûr, ou rien. Sans auteur, un titre exact ne suffit pas : il faut que d'autres résultats parlent du même auteur, nettement plus que des homonymes.
    /// « Kafka sur le rivage » se reconnaît, « Mon carnet » reste le carnet de la personne.
    static func sure(_ found: [Listing], _ title: String, _ author: String) -> Listing? {
        let key = title.folded, who = author.folded
        let same = found.filter { !$0.art.isEmpty && $0.title.folded == key && (who.isEmpty || $0.author.isEmpty || $0.author.folded.contains(who)) }
        guard let first = same.first else { return nil }
        // Au cinéma les homonymes abondent : seul le premier résultat compte, sinon « Les Évadés » mènerait au film de 1955.
        if [.film, .series].contains(first.kind) { return found.first?.id == first.id ? first : nil }
        if !who.isEmpty { return first }
        func name(_ l: Listing) -> String { l.author.components(separatedBy: CharacterSet(charactersIn: "&,"))[0].folded.words.last ?? "" }
        func fame(_ l: Listing) -> Int { let n = name(l); return n.count < 3 ? 0 : found.filter { $0.id != l.id && "\($0.title) \($0.author)".folded.words.contains(n) }.count }
        let ranked = same.map { (work: $0, fame: fame($0)) }
        guard let best = ranked.max(by: { $0.fame < $1.fame }), best.fame > 1 else { return nil }
        return best.fame > 2 * (ranked.filter { name($0.work) != name(best.work) }.map(\.fame).max() ?? 0) ? best.work : nil
    }
    /// Pose la couverture de l'œuvre, si elle est reconnue à coup sûr.
    static func dress(_ c: inout Card, media: URL) async {
        for l in await matches(c, loose: false).prefix(3) {
            guard let art = await picture(l.art, media: media) else { continue }
            c.cover = art.file; c.aspect = art.aspect; c.colors = []
            if c.author.isEmpty { c.author = l.author }
            for (k, v) in l.facts where (c.facts[k] ?? "").isEmpty { c.facts[k] = v }
            return
        }
    }
    static func enrich(_ c: inout Card) async {
        switch c.kind {
        case .album:
            guard let id = c.facts["apple"] else { return }
            let list = await tracks(id)
            guard !list.isEmpty else { return }
            c.lists["tracks"] = list.map(\.name); c.lists["lengths"] = list.map(\.length); c.lists["previews"] = list.map(\.preview)
        // Un single trouvé parmi les disques n'a encore ni extrait ni durée.
        case .song where (c.facts["preview"] ?? "").isEmpty:
            guard let id = c.facts["apple"], let one = await tracks(id).first else { return }
            c.facts["preview"] = one.preview; c.facts["Durée"] = one.length
        case .film, .series:
            if let l = await lore(c) { apply(l, to: &c) }
        case .book where c.media.isEmpty:
            if let l = await lore(c) { apply(l, to: &c) }
        default: break
        }
    }
}
