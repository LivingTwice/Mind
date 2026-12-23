import Foundation

/// Ce qu'une adresse dit d'elle-même, avant même d'ouvrir la page. Une librairie en ligne y écrit presque toujours l'ISBN.
enum Identity {
    /// ISBN à treize chiffres contenu dans un texte, sa clé vérifiée. Les dix chiffres d'autrefois sont convertis.
    static func isbn(_ s: String) -> String? {
        for m in s.matches("(?<!\\d)(97[89](?:[- ]?\\d){10})(?!\\d)") { let d = m[1].filter(\.isNumber); if valid(d) { return d } }
        return nil
    }
    static func valid(_ d: String) -> Bool {
        let n = d.compactMap(\.wholeNumberValue); guard n.count == 13 else { return false }
        return n.enumerated().reduce(0) { $0 + $1.element * ($1.offset % 2 == 0 ? 1 : 3) } % 10 == 0
    }
    /// Dix signes, dont un X possible à la fin.
    static func long(_ ten: String) -> String? {
        let c = Array(ten.uppercased()); guard c.count == 10, c.dropLast().allSatisfy(\.isNumber), c[9].isNumber || c[9] == "X" else { return nil }
        let sum = c.enumerated().reduce(0) { $0 + (10 - $1.offset) * ($1.element == "X" ? 10 : $1.element.wholeNumberValue ?? 0) }
        guard sum % 11 == 0 else { return nil }
        let body = "978" + String(c.dropLast()), n = body.compactMap(\.wholeNumberValue), key = (10 - n.enumerated().reduce(0) { $0 + $1.element * ($1.offset % 2 == 0 ? 1 : 3) } % 10) % 10
        return body + "\(key)"
    }
    static func short(_ thirteen: String) -> String? {
        guard thirteen.hasPrefix("978") else { return nil }
        let nine = Array(thirteen.dropFirst(3).prefix(9)), sum = nine.enumerated().reduce(0) { $0 + (10 - $1.offset) * ($1.element.wholeNumberValue ?? 0) }, key = (11 - sum % 11) % 11
        return String(nine) + (key == 10 ? "X" : "\(key)")
    }
    static func amazon(_ url: URL) -> String? {
        guard (url.host() ?? "").range(of: "(^|\\.)amazon\\.[a-z.]{2,6}$", options: .regularExpression) != nil else { return nil }
        return url.path().first("/(?:dp|gp/product|gp/aw/d|product|d)/([A-Z0-9]{10})(?:[/?]|$)")
    }
    static func book(_ url: URL) -> String? {
        if let a = amazon(url) { return long(a) }
        if url.host()?.contains("audible.") == true, let a = url.path().first("/pd/(?:[^/]+/)?(\\d{9}[\\dX])(?:[/?]|$)") { return long(a) }
        return isbn(url.path(percentEncoded: false)) ?? isbn(url.query(percentEncoded: false) ?? "")
    }

    /// Titre lisible tiré de l'adresse : « /livres/l-etranger-9782070360024.html » donne « L'Etranger ».
    static func slug(_ url: URL) -> String {
        let plain: Set = ["dp", "fiche", "livre", "livres", "produit", "product", "products", "item", "ebook", "fr", "en", "www", "catalogue", "boardgame", "book", "books", "watch", "article", "articles", "detail", "title", "pd", "film", "films", "ebooks", "movie", "movies", "serie", "series", "série", "séries", "show", "shows", "tv", "album", "albums", "track", "tracks", "song", "songs", "music", "musique", "podcast", "podcasts", "episode", "episodes", "work", "works", "video", "videos", "release", "master", "game", "games", "jeu", "jeux", "auteur", "author", "shop", "store"]
        for part in url.path(percentEncoded: false).split(separator: "/").reversed() where !part.contains("=") {
            let name = String(part).replacingOccurrences(of: "\\.(html?|php|aspx?|jsp)$|^@", with: "", options: .regularExpression)
            var words = name.components(separatedBy: CharacterSet(charactersIn: "-_+ .,")).filter { t in !t.isEmpty && t.range(of: "^[a-z]?\\d{4,}$|^[A-Z0-9]{10}$", options: .regularExpression) == nil && t.range(of: "^(?=.*\\d)[A-Z0-9]{9,}$|^(?=(?:[^\\d]*\\d+[^\\d]+){3})[\\w]{12,}$", options: .regularExpression) == nil }
            if words.count == 1, plain.contains(words[0].lowercased()) { continue }
            if words.first?.lowercased() == "p" { words.removeFirst() }
            let line = words.joined(separator: " ")
                .replacingOccurrences(of: "(?i) (livre audio|ebook|kindle|broche|broché|poche)$", with: "", options: .regularExpression)
                // Beaucoup de librairies avalent l'apostrophe : « LEtranger », « l etranger ».
                .replacingOccurrences(of: "\\b([LDSCJNMldscjnm]) ?([A-ZÉÈÊÀÂÎÔÛ][a-zà-ÿ])", with: "$1'$2", options: .regularExpression)
                .replacingOccurrences(of: "\\b([ldscjnm]) ([aeiouyhéèêàâîôû])", with: "$1'$2", options: .regularExpression)
            if line.filter(\.isLetter).count > 2 { return line.prefix(1).uppercased() + line.dropFirst() }
        }
        return ""
    }

    /// Une adresse sans mouchards : deux liens vers la même chose se reconnaissent.
    static func clean(_ url: URL) -> URL {
        if let id = amazon(url), let host = url.host() { return URL(string: "https://\(host)/dp/\(id)") ?? url }
        guard var c = URLComponents(url: url, resolvingAgainstBaseURL: false), let q = c.queryItems, !q.isEmpty else { return url }
        let spies: Set = ["fbclid", "gclid", "gbraid", "wbraid", "msclkid", "dclid", "igshid", "igsh", "si", "mc_cid", "mc_eid", "ref_src", "ref_url", "_ga", "yclid", "twclid", "ttclid", "srsltid", "feature", "pp"]
        let kept = q.filter { !spies.contains($0.name) && !$0.name.hasPrefix("utm_") && !$0.name.hasPrefix("at_") }
        guard kept.count != q.count else { return url }
        c.queryItems = kept.isEmpty ? nil : kept
        return c.url ?? url
    }
    /// Les adresses raccourcies ne disent rien : on les suit d'abord.
    static let shorts: Set = ["amzn.to", "amzn.eu", "a.co", "bit.ly", "t.co", "tinyurl.com", "spoti.fi", "goo.gl", "maps.app.goo.gl", "deezer.page.link", "link.deezer.com", "spotify.link", "ow.ly", "buff.ly", "is.gd", "lnkd.in", "fnac.me", "imdb.to", "shorturl.at", "vm.tiktok.com", "pin.it"]
    static func resolve(_ url: URL) async -> URL {
        guard let host = url.host()?.replacingOccurrences(of: "www.", with: ""), shorts.contains(host), let (_, r) = await Net.data(url), let end = r.url, end.host() != url.host() else { return url }
        return end
    }

    /// Contrôle anti-robot, bandeau de consentement ou page disparue : rien de tout cela n'est le contenu.
    static func wall(_ title: String, _ host: String, _ length: Int) -> Bool {
        let t = title.folded
        if t.range(of: "verification humaine|just a moment|un instant|attention required|access (to this page has been )?denied|acces refuse|are you a (human|robot)|robot or human|captcha|avant d.acceder a|before you continue|security check|pardon our interruption|one more step|page (non |not )?(found|trouvee|introuvable|unavailable)|acces bloque|temporarily unavailable|service unavailable|^o+u?ps\\b.{0,30}$|n.est (pas|plus) disponible|(not|no longer|isn.t) available( in your (country|region))?$|une erreur (est survenue|s.est produite)|something went wrong|an error occurred|^(you have been )?blocked$|^(erreur |error )?40[34]\\b|fermeture du site|enable javascript|verifying you are human|bot verification", options: .regularExpression) != nil { return length < 4000 }
        // « Amazon.fr », « www.cultura.com » : le seul nom du site en guise de titre, et rien à lire.
        let bare = host.replacingOccurrences(of: "www.", with: "").folded
        return length < 200 && (t.isEmpty || t == bare || t == "www." + bare || t == bare.components(separatedBy: ".").dropLast().joined(separator: "."))
    }
}

extension Catalog {
    /// Le livre exact qui porte cet ISBN : même édition, même couverture.
    static func isbn(_ n: String) async -> Listing? {
        async let store = Net.json(Net.query("https://itunes.apple.com/lookup", ["isbn": n, "country": "fr"])) as? [String: Any]
        async let open = Net.json(Net.query("https://openlibrary.org/api/books", ["bibkeys": "ISBN:" + n, "format": "json", "jscmd": "data"])) as? [String: Any]
        let (a, b) = await (store, open)
        var l = (a?["results"] as? [[String: Any]])?.first.map { item($0, .book) } ?? Listing(kind: .book)
        if let d = b?["ISBN:" + n] as? [String: Any] {
            func names(_ k: String) -> [String] { (d[k] as? [[String: Any]] ?? []).map { $0.string("name") } }
            if l.title.isEmpty { l.title = [d.string("title"), d.string("subtitle")].filter { !$0.isEmpty }.joined(separator: " : "); l.title = l.title.prefix(1).uppercased() + l.title.dropFirst() }
            if l.author.isEmpty { l.author = names("authors").prefix(2).joined(separator: ", ") }
            if l.art.isEmpty { l.art = (d["cover"] as? [String: Any])?.string("large") ?? "" }
            if (l.facts["Pages"] ?? "").isEmpty { l.facts["Pages"] = d.string("number_of_pages") }
            l.facts["Éditeur"] = names("publishers").first ?? ""
            if (l.facts["Année"] ?? "").isEmpty { l.facts["Année"] = d.string("publish_date").first("((?:1[5-9]|20)\\d\\d)") ?? "" }
        }
        guard !l.title.isEmpty else { return nil }
        l.facts["ISBN"] = n; l.facts = l.facts.filter { !$0.value.isEmpty }
        return l
    }
    /// Le livre que désigne une adresse muette : titre et auteur doivent s'y lire tous les deux, ou le titre seul s'il l'occupe en entier.
    static func byslug(_ slug: String, _ kind: Kind = .book) async -> Listing? {
        let plain = kind == .film || kind == .series ? slug.replacingOccurrences(of: " (19|20)\\d\\d$", with: "", options: .regularExpression) : slug
        let whole = plain.folded.words.joined(); guard whole.count > 3 || kind == .film || kind == .series, whole.count > 1 else { return nil }
        let found: [Listing] = switch kind {
        case .book: await itunes(slug, "ebook", .book, limit: 10)
        case .album: await itunes(slug, "album", .album, limit: 10)
        case .song: await itunes(slug, "song", .song, limit: 10)
        case .podcast: await itunes(slug, "podcast", .podcast, limit: 10)
        case .film, .series: await films(plain, translated: true)
        default: []
        }
        return found.first { l in
            let title = l.title.components(separatedBy: CharacterSet(charactersIn: ":(")).first?.folded.words.joined() ?? "", who = l.author.folded.words.last ?? ""
            return title.count > 2 && whole.contains(title) && (whole == title || who.count > 2 && whole.replacingOccurrences(of: title, with: "").contains(who))
        }
    }
    /// Couverture de cette édition précise.
    static func jacket(_ isbn: String, media: URL) async -> (file: String, aspect: Double)? {
        guard let ten = Identity.short(isbn), let art = await Net.image("https://m.media-amazon.com/images/P/\(ten).01._SCLZZZZZZZ_.jpg", into: media), art.aspect > 0.4, art.aspect < 1.4 else { return nil }
        return art
    }

    /// Qui a fait ce film, tel que l'introduction de l'article le dit.
    static func maker(_ text: String) -> String { text.first("(?-i)(?:[Rr]éalisée?|[Cc]réée?) (?:et [^,.]*? )?par ([\\p{Lu}][\\p{L}'’.-]+(?: (?:de |van |von )?[\\p{Lu}][\\p{L}'’.-]+){0,3})") ?? "" }
}
