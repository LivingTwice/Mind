import Foundation

/// Une couverture proposée, et d'où elle vient.
struct Cover: Identifiable, Equatable, Sendable {
    var art: String, title = "", detail = "", source: String, wide = false
    var id: String { art }
    /// La même image, assez petite pour une vignette.
    var thumb: String { Cover.small(art) }
    static func small(_ art: String) -> String {
        art.replacingOccurrences(of: "/1200x1200bb", with: "/300x300bb").replacingOccurrences(of: "-L.jpg", with: "-M.jpg").replacingOccurrences(of: "/1000x1000-", with: "/264x264-")
            .replacingOccurrences(of: "/original_untouched/", with: "/medium_portrait/").replacingOccurrences(of: "_QL80_UX900_", with: "_QL75_UX260_")
    }
}

/// Des couvertures venues de plusieurs catalogues à la fois. Chacun répond à son rythme : ce qui arrive s'ajoute à la suite, rien de ce qui est déjà à l'écran ne bouge.
/// Ce qui porte un autre titre attend que tout le monde ait répondu, et passe en dernier.
enum Covers {
    private typealias Source = @Sendable (String, String) async -> [Cover]
    static func search(_ term: String, _ kind: Kind) -> AsyncStream<[Cover]> {
        let line = sources(kind)
        return AsyncStream { out in
            let work = Task {
                await withTaskGroup(of: [Cover].self) { g in
                    for s in line { g.addTask { await s(term, kind == .series ? "série" : kind == .film ? "film" : "") } }
                    var seen = Set<String>(), far: [Cover] = []
                    for await found in g {
                        let new = found.filter { !$0.art.isEmpty && seen.insert($0.art).inserted }, near = new.filter { close($0.title, term) }
                        far += new.filter { !close($0.title, term) }
                        if !near.isEmpty { out.yield(near) }
                    }
                    if !far.isEmpty { out.yield(Array(far.prefix(40))) }
                }
                out.finish()
            }
            out.onTermination = { _ in work.cancel() }
        }
    }
    /// Même titre, à l'auteur ou au sous-titre près. Les fiches de lecture ne sont pas le livre.
    private static func close(_ title: String, _ term: String) -> Bool {
        let t = Set(title.folded.words), s = Set(term.folded.words)
        guard !t.isEmpty, t.isDisjoint(with: ["analyse", "resume", "fiche", "summary", "study"]) else { return false }
        return t.isSubset(of: s) || s.isSubset(of: t)
    }
    private static func sources(_ k: Kind) -> [Source] {
        switch k {
        case .book, .pdf: [books, shelves, readers, editions]
        case .film, .series: [screens, shows, articles]
        case .album, .song, .playlist: [albums, discs, sleeves]
        case .podcast: [podcasts, pictures]
        case .app: [apps, pictures]
        case .game: [games, articles, pictures]
        case .place: [articles, commons, pictures]
        default: [articles, pictures, commons]
        }
    }
    private static func from(_ l: [Listing], _ source: String) -> [Cover] { l.filter { !$0.art.isEmpty }.map { Cover(art: $0.art, title: $0.title, detail: [$0.author, $0.facts["Année"] ?? ""].filter { !$0.isEmpty }.joined(separator: " · "), source: source) } }

    private static let books: Source = { t, _ in from(await Catalog.itunes(t, "ebook", .book, limit: 14), "Apple Books") }
    private static let shelves: Source = { t, _ in from(await Catalog.library(t), "Open Library") }
    /// Goodreads connaît beaucoup d'éditions, avec leur couverture.
    private static let readers: Source = { t, _ in
        (await Doors.goodreads(t)).sorted { $0.votes > $1.votes }.prefix(8).map { Cover(art: $0.art, title: $0.title, detail: $0.author, source: "Goodreads") }
    }
    /// Toutes les éditions de l'œuvre la plus proche.
    private static let editions: Source = { t, _ in
        let raw = await Net.json(Net.query("https://openlibrary.org/search.json", ["q": t, "limit": "1", "fields": "key,title"])) as? [String: Any]
        guard let key = (raw?["docs"] as? [[String: Any]])?.first?.string("key"), !key.isEmpty, let list = await Net.json("https://openlibrary.org\(key)/editions.json?limit=60") as? [String: Any] else { return [] }
        return (list["entries"] as? [[String: Any]] ?? []).compactMap { e in
            guard let n = (e["covers"] as? [Int])?.first(where: { $0 > 0 }) else { return nil }
            return Cover(art: "https://covers.openlibrary.org/b/id/\(n)-L.jpg", title: e.string("title"), detail: [(e["publishers"] as? [String])?.first ?? "", e.string("publish_date")].filter { !$0.isEmpty }.joined(separator: " · "), source: "Open Library")
        }.prefix(16).map { $0 }
    }
    private static let screens: Source = { t, _ in from(await Catalog.films(t), "IMDb") }
    /// TVmaze garde plusieurs affiches par série, souvent une par saison.
    private static let shows: Source = { t, _ in
        guard let hits = await Net.json(Net.query("https://api.tvmaze.com/search/shows", ["q": t])) as? [[String: Any]] else { return [] }
        let shows = hits.compactMap { $0["show"] as? [String: Any] }
        var out: [Cover] = []
        if let first = shows.first, let all = await Net.json("https://api.tvmaze.com/shows/\(first.string("id"))/images") as? [[String: Any]] {
            for i in all where i.string("type") == "poster" { if let u = ((i["resolutions"] as? [String: Any])?["original"] as? [String: Any])?.string("url") { out.append(Cover(art: u, title: first.string("name"), detail: String(first.string("premiered").prefix(4)), source: "TVmaze")) } }
        }
        for s in shows.dropFirst(out.isEmpty ? 0 : 1).prefix(6) { if let u = (s["image"] as? [String: Any])?.string("original"), !u.isEmpty { out.append(Cover(art: u, title: s.string("name"), detail: String(s.string("premiered").prefix(4)), source: "TVmaze")) } }
        return Array(out.prefix(16))
    }
    /// L'image principale des articles, en français puis en anglais, où les affiches sont plus nombreuses.
    private static let articles: Source = { t, word in
        var out: [Cover] = []
        for lang in ["fr", "en"] {
            let raw = await Net.json(Net.query("https://\(lang).wikipedia.org/w/api.php", ["action": "query", "format": "json", "generator": "search", "gsrsearch": [t, lang == "fr" ? word : word.isEmpty ? "" : word == "film" ? "film" : "tv series"].filter { !$0.isEmpty }.joined(separator: " "), "gsrlimit": "5", "prop": "pageimages", "piprop": "original", "pilicense": "any"])) as? [String: Any]
            let pages = ((raw?["query"] as? [String: Any])?["pages"] as? [String: [String: Any]] ?? [:]).values.sorted { ($0["index"] as? Int ?? 99) < ($1["index"] as? Int ?? 99) }
            for p in pages { if let u = (p["original"] as? [String: Any])?.string("source"), !u.isEmpty, !u.hasSuffix(".svg"), !u.hasSuffix(".tif") { out.append(Cover(art: u, title: p.string("title"), source: "Wikipédia")) } }
        }
        return out
    }
    private static let albums: Source = { t, _ in from(await Catalog.itunes(t, "album", .album, limit: 14), "Apple Music") }
    private static let discs: Source = { t, _ in from(await Catalog.deezer(t), "Deezer") }
    private static let sleeves: Source = { t, _ in
        let raw = await Net.json(Net.query("https://musicbrainz.org/ws/2/release-group/", ["query": t, "fmt": "json", "limit": "6"])) as? [String: Any]
        return (raw?["release-groups"] as? [[String: Any]] ?? []).map { Cover(art: "https://coverartarchive.org/release-group/\($0.string("id"))/front-1200", title: $0.string("title"), detail: String($0.string("first-release-date").prefix(4)), source: "Cover Art Archive") }
    }
    private static let podcasts: Source = { t, _ in from(await Catalog.itunes(t, "podcast", .podcast), "Apple Podcasts") }
    private static let apps: Source = { t, _ in from(await Catalog.search(t, .apps), "App Store") }
    private static let games: Source = { t, _ in
        let raw = await Net.json(Net.query("https://store.steampowered.com/api/storesearch/", ["term": t, "l": "french", "cc": "FR"])) as? [String: Any]
        return (raw?["items"] as? [[String: Any]] ?? []).prefix(8).map { Cover(art: "https://cdn.cloudflare.steamstatic.com/steam/apps/\($0.string("id"))/library_600x900.jpg", title: $0.string("name"), source: "Steam") }
    }
    /// Photos sous licence libre.
    private static let pictures: Source = { t, _ in
        let raw = await Net.json(Net.query("https://api.openverse.org/v1/images/", ["q": t, "page_size": "18"])) as? [String: Any]
        return (raw?["results"] as? [[String: Any]] ?? []).map { r in Cover(art: r.string("url"), title: r.string("title"), detail: r.string("creator"), source: "Openverse", wide: (r["width"] as? Double ?? 0) > (r["height"] as? Double ?? 1)) }
    }
    private static let commons: Source = { t, _ in
        let raw = await Net.json(Net.query("https://commons.wikimedia.org/w/api.php", ["action": "query", "format": "json", "generator": "search", "gsrsearch": t + " filetype:bitmap", "gsrnamespace": "6", "gsrlimit": "14", "prop": "imageinfo", "iiprop": "url|size", "iiurlwidth": "1280"])) as? [String: Any]
        let pages = ((raw?["query"] as? [String: Any])?["pages"] as? [String: [String: Any]] ?? [:]).values.sorted { ($0["index"] as? Int ?? 99) < ($1["index"] as? Int ?? 99) }
        return pages.compactMap { p in
            guard let i = (p["imageinfo"] as? [[String: Any]])?.first, !i.string("thumburl").isEmpty else { return nil }
            return Cover(art: i.string("thumburl"), title: p.string("title").components(separatedBy: ":").dropFirst().joined(separator: ":").replacingOccurrences(of: "\\.[a-zA-Z]+$", with: "", options: .regularExpression), source: "Wikimedia Commons", wide: (i["width"] as? Double ?? 0) > (i["height"] as? Double ?? 1))
        }
    }
}
