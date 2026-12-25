import AppKit
import MapKit

/// Transforme une adresse en carte complète. Chaque service connu a son traitement, les autres passent par le lecteur.
@MainActor
enum Links {
    /// « Jardin du Luxembourg — Wikipédia » : le nom du site est déjà sous le titre.
    static func bare(_ title: String, _ sites: [String]) -> String {
        guard let cut = title.range(of: "\\s+[|—–·-]\\s+(?=[^|—–·]{2,40}$)", options: .regularExpression) else { return title }
        let tail = title[cut.upperBound...].description.folded, head = title[..<cut.lowerBound].description.clean
        return head.count > 3 && sites.contains { let s = $0.folded; return s.count > 2 && (s == tail || s.contains(tail) || tail.contains(s)) } ? head : title
    }
    static func guess(_ url: URL) -> Kind? {
        let host = (url.host() ?? "").replacingOccurrences(of: "www.", with: ""), path = url.path()
        func on(_ hosts: String...) -> Bool { hosts.contains { host == $0 || host.hasSuffix("." + $0) } }
        let parts = path.split(separator: "/")
        // Un ISBN dans l'adresse : quelle que soit la librairie, c'est un livre.
        if Identity.book(url) != nil { return .book }
        if Identity.amazon(url) != nil { return path.lowercased().contains("-ebook/") ? .book : .product }
        if host.range(of: "(^|\\.)amazon\\.[a-z.]{2,6}$", options: .regularExpression) != nil { return nil }
        if host == "music.youtube.com" { return path == "/watch" ? .song : path == "/playlist" ? (url.query()?.contains("list=OLAK5uy") == true ? .album : .playlist) : path.hasPrefix("/browse/MPRE") ? .album : nil }
        if on("youtube.com"), parts.first.map({ $0.hasPrefix("@") || ["channel", "c", "user", "feed", "results"].contains(String($0)) }) == true { return nil }
        if on("youtube.com", "youtu.be", "vimeo.com", "dailymotion.com", "ted.com", "arte.tv", "twitch.tv") { return parts.isEmpty ? nil : .video }
        if on("tiktok.com") { return path.contains("/video/") ? .video : nil }
        if on("france.tv", "ina.fr") { return path.range(of: "\\d{5,}", options: .regularExpression) != nil ? .video : nil }
        if on("spotify.com") { return path.contains("/album/") ? .album : path.contains("/track/") ? .song : path.contains("/playlist/") ? .playlist : path.contains("/show/") || path.contains("/episode/") ? .podcast : nil }
        if on("music.apple.com") { return url.query()?.contains("i=") == true || path.contains("/song/") ? .song : path.contains("/album/") ? .album : path.contains("/playlist/") ? .playlist : nil }
        if on("deezer.com") { return path.contains("/album/") ? .album : path.contains("/track/") ? .song : path.contains("/playlist/") ? .playlist : nil }
        if on("bandcamp.com") { return path.contains("/album/") ? .album : path.contains("/track/") ? .song : nil }
        if on("soundcloud.com") { return path.contains("/sets/") ? .playlist : parts.count > 1 ? .song : nil }
        if on("tidal.com", "qobuz.com") || host.hasPrefix("music.amazon.") { return path.contains("/album") ? .album : path.contains("/track") ? .song : path.contains("/playlist") ? .playlist : nil }
        if on("discogs.com") { return path.range(of: "/(master|release)/\\d", options: .regularExpression) != nil ? .album : nil }
        if on("musicbrainz.org") { return path.contains("/release") ? .album : path.contains("/recording/") ? .song : nil }
        if on("genius.com") { return path.hasSuffix("-lyrics") ? .song : path.hasPrefix("/albums/") ? .album : nil }
        if on("last.fm"), let i = parts.firstIndex(of: "music") { return parts.count == i + 3 ? .album : parts.count == i + 4 && parts[i + 2] == "_" ? .song : nil }
        if on("rateyourmusic.com") { return path.contains("/release/album/") ? .album : path.contains("/release/single/") ? .song : nil }
        if on("podcasts.apple.com") { return .podcast }
        if on("imdb.com") && path.contains("/title/") { return .film }
        if on("letterboxd.com") && path.contains("/film/") { return .film }
        if on("allocine.fr") { return path.contains("/film/") ? .film : path.contains("/series/") ? .series : nil }
        if on("themoviedb.org") { return path.contains("/movie/") ? .film : path.contains("/tv/") ? .series : nil }
        if on("rottentomatoes.com") { return path.contains("/m/") ? .film : path.contains("/tv/") ? .series : nil }
        if on("senscritique.com") { return path.contains("/film/") ? .film : path.contains("/serie/") ? .series : path.contains("/livre/") || path.contains("/bd/") ? .book : path.contains("/album/") ? .album : path.contains("/morceau/") ? .song : path.contains("/jeuvideo/") ? .game : nil }
        if on("trakt.tv") { return path.hasPrefix("/movies/") ? .film : path.hasPrefix("/shows/") ? .series : nil }
        if on("tv.apple.com") { return path.contains("/movie/") ? .film : path.contains("/show/") || path.contains("/episode/") ? .series : nil }
        if on("max.com", "hbomax.com") { return path.contains("/movie") ? .film : path.contains("/show") ? .series : nil }
        if on("canalplus.com") { return path.contains("/cinema/") ? .film : path.contains("/series/") ? .series : nil }
        if on("crunchyroll.com") { return path.contains("/series/") ? .series : nil }
        if on("betaseries.com") { return path.contains("/film/") ? .film : path.contains("/serie/") || path.contains("/show/") ? .series : nil }
        if on("myanimelist.net", "anilist.co") { return path.hasPrefix("/anime/") ? .series : path.hasPrefix("/manga/") ? .book : nil }
        if on("netflix.com") && path.contains("/title/") || on("primevideo.com") && path.contains("/detail/") || on("mubi.com") && path.contains("/films/") || on("justwatch.com") && path.contains("/film/") || on("disneyplus.com") && path.contains("/movies/") { return .film }
        if on("disneyplus.com") && path.contains("/series/") || on("justwatch.com") && path.contains("/serie/") || on("thetvdb.com") && path.contains("/series/") { return .series }
        if on("goodreads.com") && path.contains("/book/") { return .book }
        if on("boardgamegeek.com") && path.contains("/boardgame/") { return .game }
        if on("gutenberg.org") && path.contains("/ebooks/") && parts.last?.allSatisfy(\.isNumber) == true { return .book }
        if on("kobo.com") && path.contains("/ebook/") || on("audible.fr", "audible.com") && path.contains("/pd/") || on("librarything.com", "librarything.fr") && path.contains("/work/") || on("thestorygraph.com") && path.contains("/books/") || on("bookshop.org") && path.contains("/books/") || on("leslibraires.fr") && path.contains("/livre/") { return .book }
        if host.hasPrefix("books.google.") || on("google.com", "google.fr") && path.contains("/books/") { return .book }
        if on("fnac.com", "cultura.com", "darty.com", "boulanger.com", "cdiscount.com", "ikea.com", "etsy.com", "ebay.fr", "ebay.com", "zalando.fr", "decathlon.fr", "leroymerlin.fr", "maisonsdumonde.com", "vinted.fr", "leboncoin.fr", "aliexpress.com", "uniqlo.com", "backmarket.fr", "laredoute.fr", "ldlc.com", "materiel.net", "manomano.fr", "zara.com", "hm.com", "asos.com", "nike.com", "adidas.fr", "sezane.com", "conforama.fr", "but.fr", "habitat.fr", "farfetch.com", "sephora.fr"), url.path().range(of: "/(a\\d{5,}|p-|p/|product|produit|listing/|itm/|items/|item/|ref/|f-\\d|_/R-p|ad/|ppdp/|fiche/|prd/|t/)|-p-?\\d|-item-\\d|\\.html$", options: .regularExpression) != nil { return .product }
        if on("seloger.com", "bienici.com", "pap.fr", "logic-immo.com", "immoweb.be", "ouestfrance-immo.com", "immobilier.lefigaro.fr", "proprietes.lefigaro.fr"), path.range(of: "annonce|detail|classified", options: .regularExpression) != nil, path.contains(where: \.isNumber) { return .product }
        if on("openlibrary.org") && (path.contains("/works/") || path.contains("/books/")) { return .book }
        if on("babelio.com") && path.contains("/livres/") { return .book }
        if on("books.apple.com") { return .book }
        if on("github.com", "gitlab.com", "codeberg.org") && parts.count >= 2 && !["topics", "features", "sponsors", "orgs", "settings"].contains(String(parts[0])) { return .repo }
        if on("x.com", "twitter.com", "bsky.app", "threads.net", "threads.com", "mastodon.social", "piaille.fr") { return parts.count > 1 ? .post : nil }
        if parts.count == 2, parts[0].hasPrefix("@"), parts[1].count > 9, parts[1].allSatisfy(\.isNumber) { return .post }
        if on("instagram.com") { return path.contains("/p/") || path.contains("/reel") ? .post : nil }
        if on("reddit.com") && path.contains("/comments/") { return .post }
        if on("apps.apple.com") || (on("play.google.com") && path.contains("/apps/")) { return .app }
        if on("store.steampowered.com") && path.contains("/app/") || on("gog.com") && path.contains("/game/") || on("igdb.com") && path.contains("/games/") || on("store.epicgames.com") && path.contains("/p/") || on("itch.io") && host != "itch.io" && parts.count == 1 { return .game }
        if on("maps.apple.com", "maps.app.goo.gl") || (host.contains("google.") && path.contains("/maps")) || (host == "goo.gl" && path.contains("/maps")) { return .place }
        if on("marmiton.org", "750g.com", "cuisineaz.com", "ptitchef.com", "cuisineactuelle.fr") && parts.count > 1 { return .recipe }
        return nil
    }

    /// Le haut d'une page, lu dans son code source sans l'ouvrir.
    struct Head { var title = "", text = "", image = "", site = "", raw = ""; var url: URL }
    static func head(_ url: URL) async -> Head? {
        guard let (data, response) = await Net.data(url, limit: 6_000_000), response.mimeType?.contains("html") == true else { return nil }
        let raw = Volume.text(data.prefix(1_200_000)), top = raw.utf8.count < 400_000 || !raw.prefix(400_000).contains("og:title") ? raw : String(raw.prefix(400_000))
        func meta(_ names: String...) -> String {
            for n in names { for tag in top.matches("<meta\\s[^>]*[\"']\(n)[\"'][^>]*>").map({ $0[0] }) { if let v = tag.first("content=\"([^\"]*)\"") ?? tag.first("content='([^']*)'"), !v.clean.isEmpty { return v.unescaped } } }
            return ""
        }
        var h = Head(url: response.url ?? url)
        h.title = meta("og:title", "twitter:title"); if h.title.isEmpty { h.title = (top.first("<title[^>]*>(.*?)</title>") ?? "").unescaped }
        h.text = meta("og:description", "description"); h.image = meta("og:image", "og:image:url", "twitter:image"); h.site = meta("og:site_name"); h.raw = raw
        return h.title.contains("\u{FFFD}") || Identity.wall(h.title, h.url.host() ?? "", h.text.count) ? nil : h
    }
    /// La même page, lue dans son code source. Elle répond parfois quand la page affichée se cache derrière un bandeau.
    static func source(_ url: URL) async -> WebReader.Page? {
        guard let h = await head(url) else { return nil }
        var things: [[String: Any]] = []
        func gather(_ v: Any) {
            if let a = v as? [Any] { a.forEach(gather) } else if let d = v as? [String: Any] { things.append(d); if let g = d["@graph"] { gather(g) } }
        }
        for m in h.raw.matches("<script[^>]*application/ld\\+json[^>]*>(.*?)</script>") { if let v = try? JSONSerialization.jsonObject(with: Data(m[1].utf8)) { gather(v) } }
        // Un traducteur n'est pas l'auteur.
        things = things.map { d in
            guard let all = d["author"] as? [[String: Any]], all.count > 1 else { return d }
            var d = d
            let kept = all.filter { a in !h.raw.contains(try! Regex(NSRegularExpression.escapedPattern(for: a.string("name")).replacingOccurrences(of: "\\s+", with: "\\\\s+", options: .regularExpression) + "(<[^>]*>|\\s|&nbsp;){1,8}\\((Translator|Traducteur|Traductrice|Narrator)")) }
            d["author"] = kept.isEmpty ? all : kept; return d
        }
        return WebReader.Page(info: ["title": h.title, "page": h.title, "description": h.text, "image": h.image, "site": h.site, "ld": things], url: h.url)
    }
    private static func blocked(_ url: URL, _ p: WebReader.Page) -> Bool {
        let host = url.host() ?? ""
        return Identity.wall(p["title"], host, p.textLength) || Identity.wall(p["page"], host, p.textLength) || strayed(url, p)
    }
    /// Une encyclopédie n'a pas d'auteur, et son logo n'est pas une image.
    private static func wiki(_ c: inout Card, _ page: WebReader.Page, _ media: URL) async {
        c.author = ""; c.facts["Source"] = "Wikipédia"
        guard let host = page.url.host(), let title = page.url.path(percentEncoded: false).first("/wiki/(.+)$") else { return }
        let raw = await Net.json(Net.query("https://\(host)/w/api.php", ["action": "query", "format": "json", "titles": title, "prop": "pageimages|extracts", "piprop": "thumbnail", "pithumbsize": "1200", "exintro": "1", "explaintext": "1", "exchars": "700", "redirects": "1"])) as? [String: Any]
        guard let p = ((raw?["query"] as? [String: Any])?["pages"] as? [String: [String: Any]])?.values.first else { return }
        if !p.string("extract").isEmpty { c.text = p.string("extract") }
        if let art = await Net.image((p["thumbnail"] as? [String: Any])?.string("source") ?? "", into: media), art.aspect < 2.6 { c.cover = art.file; c.aspect = art.aspect; return }
        // L'affiche d'un film ou la pochette d'un disque n'est pas libre de droits, donc absente de l'article : le catalogue la connaît.
        c.cover = ""; c.aspect = 1
        let said = String(c.text.folded.prefix(400)), name = c.title.replacingOccurrences(of: " \\([^)]*\\)$", with: "", options: .regularExpression)
        var hits: [Listing] = []
        if said.contains("film") || said.contains("serie televisee") { hits = await Catalog.films(name, translated: true) } else if said.contains("album") { hits = await Catalog.itunes(name, "album", .album, limit: 10) } else if said.contains("roman") || said.contains("livre") { hits = await Catalog.itunes(name, "ebook", .book, limit: 10) }
        if let hit = hits.first(where: { $0.title.folded == name.folded && ($0.kind == .film || $0.kind == .series || said.contains($0.author.folded.words.last ?? "—")) }), let art = await Catalog.picture(hit.art, media: media) { c.cover = art.file; c.aspect = art.aspect }
    }
    struct Glimpse { var title = "", author = ""; var kind: Kind?; var art: (file: String, aspect: Double)? }
    /// Premier regard : le titre et l'image, en une seconde. La lecture complète suit.
    static func glimpse(_ card: Card, media: URL) async -> Glimpse? {
        // Le navigateur a déjà vu la page : son titre et son image suffisent, sans rien redemander au site.
        let said = Dictionary((card.lists["hint"] ?? []).compactMap { h in h.firstIndex(of: "=").map { (String(h[..<$0]), String(h[h.index(after: $0)...]).unescaped) } }) { a, _ in a }
        if let t = said["title"], !t.clean.isEmpty, let url = card.url.webURL, Identity.book(url) == nil, !Identity.wall(t, card.origin, 200) {
            let title = Identity.amazon(url) != nil ? shop(t).title : bare(t, [card.origin, card.origin.components(separatedBy: ".").dropLast().last ?? ""])
            let art = await Net.image(said["image"] ?? "", into: media, base: url)
            return Glimpse(title: title.clipped(200), art: art.flatMap { $0.aspect < 2.6 ? $0 : nil })
        }
        guard let url = card.url.webURL, url.pathExtension.count != 3 || url.pathExtension == "htm", [nil, .site, .book, .recipe, .product, .film, .series].contains(guess(url)), !quick(url) else { return nil }
        if let n = Identity.book(url) {
            async let l = Catalog.isbn(n), art = Catalog.jacket(n, media: media)
            let (book, cover) = await (l, art)
            return book == nil && cover == nil ? nil : Glimpse(title: book?.title ?? "", author: book?.author ?? "", kind: .book, art: cover)
        }
        if let (p, id) = screens(url), p == "P345" {
            guard let l = await Catalog.films(id).first else { return nil }
            return Glimpse(title: l.title, kind: l.kind, art: await Catalog.picture(l.art, media: media))
        }
        let kind = guess(url), slug = Identity.slug(url), found = await head(url)
        // Porte close, ou page à côté : l'adresse nomme déjà l'œuvre.
        if let kind, Catalog.covered.contains(kind), found == nil || odd(slug, WebReader.Page(info: ["title": found!.title, "description": found!.text], url: url)) {
            guard let l = await Catalog.byslug(slug, kind) else { return nil }
            return Glimpse(title: l.title, author: l.author, kind: l.kind, art: await Catalog.picture(l.art, media: media))
        }
        guard let h = found else { return nil }
        let title = Identity.amazon(url) != nil ? shop(h.title).title : bare(h.title, [card.origin, card.origin.components(separatedBy: ".").dropLast().last ?? ""])
        let art = h.image.isEmpty ? nil : await Net.image(h.image, into: media, base: h.url)
        return title.isEmpty && art == nil ? nil : Glimpse(title: title.clipped(200), art: art.flatMap { $0.aspect < 2.6 ? $0 : nil })
    }
    /// Services qui répondent d'eux-mêmes en moins d'une seconde : inutile d'entrevoir leur page.
    private static func quick(_ url: URL) -> Bool { let h = url.host() ?? ""; return h.contains("openlibrary.org") || h.contains("books.apple.com") }

    /// « L'Étranger : Camus, Albert: Amazon.fr: Livres » : le titre, et le rayon où il est rangé.
    static func shop(_ raw: String) -> (title: String, kind: Kind) {
        let parts = raw.components(separatedBy: ":").map(\.clean), shelf = (parts.last ?? "").folded
        let kind: Kind = ["livre", "book", "kindle"].contains(where: shelf.contains) ? .book : ["dvd", "blu-ray", "movies"].contains(where: shelf.contains) ? .film : ["vinyle", "vinyl", "cds"].contains(where: shelf.contains) ? .album : .product
        var t = raw.replacingOccurrences(of: "^Amazon\\.[a-z.]+\\s*[:\\-|]\\s*", with: "", options: .regularExpression)
        if let cut = t.range(of: "\\s*:\\s*Amazon\\.[a-z.]+.*$", options: .regularExpression) { t = String(t[..<cut.lowerBound]) } else if parts.count > 2, raw.hasPrefix("Amazon") { t = t.components(separatedBy: ":").dropLast().joined(separator: ":") }
        if kind != .product, let cut = t.range(of: "\\s*:\\s*(97[89]\\d{10}|[^:]+, [^:]+)(:.*)?$", options: .regularExpression) { t = String(t[..<cut.lowerBound]) }
        return (t.clean, kind)
    }

    /// Lit la page, puis complète avec ce que le navigateur en avait vu : un magasin fermé aux programmes reste reconnaissable.
    static func fill(_ card: Card, media: URL, curious: Bool) async -> (Card, Corpus) {
        await WebReader.arrival(card.url)
        var c = card; let said = (c.lists.removeValue(forKey: "hint") ?? []).compactMap { h in h.firstIndex(of: "=").map { (String(h[..<$0]), String(h[h.index(after: $0)...]).unescaped) } }
        var hint = Dictionary(said) { a, _ in a }; // Un ISBN lu dans le texte ne désigne la page que si elle vend ou présente un livre : un article en cite souvent.
        if (hint["isbn"] ?? "").isEmpty, let p = WebReader.brought[card.url], !p["isbn"].isEmpty, p.thing("Article", "NewsArticle", "BlogPosting") == nil, c.kind == .book || p.thing("Book", "Product") != nil || p["type"].hasPrefix("book") || p["type"].hasPrefix("product") || !p["price"].isEmpty || !(hint["price"] ?? "").isEmpty { hint["isbn"] = p["isbn"] }
        let title = hint["title"] ?? "", by = hint["by"] ?? "", site = c.origin
        let shelf = c.url.webURL.flatMap(Identity.amazon) != nil ? shop(title) : (title: bare(title, [site, site.components(separatedBy: ".").dropLast().last ?? ""]), kind: c.kind)
        if let n = hint["isbn"].flatMap({ Identity.isbn($0) ?? Identity.long($0) }), c.url.webURL.flatMap(Identity.book) == nil {
            c.facts["slug"] = nil; c.title = ""; await complete(&c, n, media)
            if c.title.isEmpty { c.title = shelf.title }; if c.author.isEmpty { c.author = by }
            if c.cover.isEmpty, let art = await Net.image(hint["image"] ?? "", into: media) { c.cover = art.file; c.aspect = art.aspect }
            if curious { await polish(&c, media) }
            c.facts = c.facts.filter { !$0.value.isEmpty }
            return (c, Corpus())
        }
        var (r, body) = await read(c, media: media, curious: curious)
        guard !title.isEmpty, !Identity.wall(title, site, 200) else { return (r, body) }
        let guessed = r.phase == .failed || r.title.isEmpty || r.title.hasPrefix("Produit ") || r.title == c.facts["slug"]
        if guessed {
            r.title = shelf.title; if shelf.kind != .site, [.site, .product].contains(r.kind) { r.kind = shelf.kind }
            if r.author.isEmpty { r.author = by }
            if curious, r.kind == .book { await polish(&r, media) }
        }
        // Le navigateur a vu un prix là où un programme n'a trouvé qu'une vitrine.
        if r.kind == .site, let p = hint["price"], !Goods.money(p).isEmpty, hint["brand"] != nil || hint["sells"] != nil { r.kind = .product; if r.facts["shot"] != nil { r.facts["shot"] = nil; r.cover = r.gallery.first ?? ""; r.gallery = [] } }
        if r.kind == .product {
            if (r.facts["Prix"] ?? "").isEmpty, let p = hint["price"] { r.facts["Prix"] = Goods.money(p).nilIfEmpty ?? p }
            if (r.facts["Marque"] ?? "").isEmpty { r.facts["Marque"] = hint["brand"] }
            if guessed { r.title = Goods.title(r.title, shop: [site], brand: r.facts["Marque"] ?? "") }
        }
        if r.cover.isEmpty || guessed && r.kind == .product, let art = await Net.image(hint["image"] ?? "", into: media), art.aspect < 2.6 { r.cover = art.file; r.aspect = art.aspect }
        if guessed { r.phase = .fresh } // Le titre vient de la vraie page, ouverte sous les yeux.
        return (r, body)
    }
    private static func read(_ card: Card, media: URL, curious: Bool) async -> (Card, Corpus) {
        var c = card, body = Corpus()
        guard var url = c.url.webURL else { return (c, body) }
        url = await Identity.resolve(url)
        // Le nom du produit ne se lit parfois que dans l'adresse complète : on le retient avant de la raccourcir.
        let slug = c.facts.removeValue(forKey: "slug") ?? Identity.slug(url)
        url = Identity.clean(url); c.url = url.absoluteString
        let paper = url.host() == "arxiv.org" ? url.path().first("^/(?:abs|pdf)/([\\w./-]+?)(?:\\.pdf)?$") : nil
        if let paper { url = URL(string: "https://arxiv.org/pdf/" + paper) ?? url }
        let guessed = Identity.amazon(url) != nil && (c.kind == .book || card.url.contains("-ebook/")) ? .book : guess(url)
        if let guessed { c.kind = guessed }

        // Un fichier direct se garde tel quel.
        let framed = guessed == nil && (url.query()?.range(of: "(^|&)(fm|format|f)=(jpe?g|png|webp|avif)", options: [.regularExpression, .caseInsensitive]) != nil || (url.host() ?? "").range(of: "^(images?|img|i|pbs)\\.", options: .regularExpression) != nil)
        if framed || ["pdf", "jpg", "jpeg", "png", "gif", "webp", "avif", "mp4", "mov", "mp3", "m4a"].contains(url.pathExtension.lowercased()) || url.path().contains("/pdf/") {
            if let (data, response) = await Net.data(url, limit: 300_000_000) {
                let type = response.mimeType ?? ""
                if type.contains("pdf") || type.hasPrefix("image/") || type.hasPrefix("video/") || type.hasPrefix("audio/") {
                    let ext = type.contains("pdf") ? "pdf" : url.pathExtension.isEmpty || type.hasPrefix("image/") ? (data.imageExtension ?? "bin") : url.pathExtension
                    if let name = try? Store.keep(data, ext, in: media) {
                        var (filled, text) = await Files.describe(name, media: media, title: response.suggestedFilename ?? "")
                        if let paper { await article(&filled, paper) }
                        filled.id = c.id; filled.url = c.url; filled.created = c.created; filled.touched = c.touched; filled.tags = c.tags
                        return (filled, text)
                    }
                }
            }
        }

        if guessed == nil, showcase(url), let (shown, text) = await picture(c, url, media) { return (shown, text) }
        switch guessed {
        case .video: if await video(&c, url, media) { return (c, body) }
        case .album, .song, .playlist, .podcast: if await music(&c, url, slug, media) { return (c, body) }
        case .film, .series: if await film(&c, url, slug, media) { return (c, body) }
        case .book: if await book(&c, url, slug, media, curious) { return (c, body) }
        case .product where Identity.amazon(url) != nil: await amazon(&c, url, slug, media); return (c, body)
        case .game: if await steam(&c, url, media) { return (c, body) }
        case .place: await place(&c, url, media); if !c.cover.isEmpty { return (c, body) }
        case .repo: if await repo(&c, url, media) { return (c, body) }
        case .post: if await post(&c, url, media) { return (c, body) }
        case .app: if await app(&c, url, media) { return (c, body) }
        default: break
        }

        // Les chaînes de YouTube se présentent dans leur code source ; affichées, elles réclament d'abord un consentement.
        let channel = c.origin.contains("youtube.com") && guessed == nil
        var seen = channel ? await source(url) : await WebReader.read(url, capture: guessed == nil || guessed == .site)
        let strict = guessed.map { Catalog.covered.contains($0) || $0 == .product } == true
        if let p = seen, blocked(url, p) || strict && odd(slug, p) { seen = nil }
        if seen == nil, !channel, let p = await source(url), !blocked(url, p), !(strict && odd(slug, p)) { seen = p }
        guard let page = seen else {
            // Porte close : on garde ce que l'adresse raconte, jamais la photo de la porte.
            if c.title.isEmpty { c.title = slug }
            c.kind = guessed ?? .site
            if curious, let hit = await Catalog.byslug(slug, c.kind) { await adopt(&c, hit, media) }
            // Une librairie vend aussi des objets : c'est un livre si son titre et son auteur se lisent dans l'adresse.
            else if curious, c.kind == .product, c.origin.range(of: "fnac|cultura|decitre|furet|gibert|leclerc|momox|rakuten", options: .regularExpression) != nil, let hit = await Catalog.byslug(slug, .book) { c.kind = .book; await adopt(&c, hit, media) }
            else if curious, Catalog.covered.contains(c.kind), let hit = await Catalog.matches(c, loose: true).first { await adopt(&c, hit, media) }
            if c.cover.isEmpty { c.phase = .failed }
            return (c, body)
        }
        c.title = c.title.isEmpty ? page["title"].unescaped : c.title
        if c.title.isEmpty { c.title = page["page"].unescaped }
        c.text = page["description"].unescaped
        c.author = page["author"].hasPrefix("http") || page["author"].hasPrefix("@") || page["author"].folded.contains("contributeurs aux projets") || page["author"].folded.contains("contributors to wikimedia") ? "" : page["author"].unescaped
        c.facts["Source"] = page["site"].isEmpty ? c.origin : page["site"].unescaped
        c.title = bare(c.title, [c.facts["Source"] ?? "", c.origin, c.origin == "news.ycombinator.com" ? "Hacker News" : "", c.origin.components(separatedBy: ".").dropLast().last ?? ""])
        await sort(&c, page, guessed, &body, media)
        if c.origin.hasSuffix("wikipedia.org"), c.kind == .article { await wiki(&c, page, media) }
        if c.cover.isEmpty, !page["image"].isEmpty, let art = await Net.image(page["image"], into: media, base: page.url), art.aspect < 2.6 { c.cover = art.file; c.aspect = art.aspect }
        if c.kind == .site, let shot = page.shot, let name = try? Store.keep(shot, "jpg", in: media) {
            // L'aperçu défile au survol, l'image de partage reste disponible dans la galerie. Une page restée vide laisse la place à celle-ci.
            let file = media.appending(path: name), seen = Eye.thumbnail(file, 900), blank = seen.map(Eye.empty) ?? true
            if blank, !c.cover.isEmpty { c.gallery = [name] }
            else {
                if !c.cover.isEmpty { c.gallery = [c.cover] }
                c.cover = name; c.aspect = Eye.aspect(file); c.facts["shot"] = "1"; c.facts["teinte"] = seen.flatMap(Eye.brow)
            }
        }
        if [.site, .article].contains(c.kind) { c.facts["icone"] = await badge(page["icon"], page.url) }
        // Sans image de partage, la première image du texte fait office de couverture.
        if c.cover.isEmpty, c.kind == .article, let first = body.blocks.lazy.filter({ $0.form == .image }).map({ ($0.file, Eye.aspect(media.appending(path: $0.file))) }).first(where: { $0.1 > 0.4 && $0.1 < 2.6 }) { (c.cover, c.aspect) = first }
        if c.kind == .book, curious { if let n = c.facts["ISBN"].flatMap(Identity.isbn) { await complete(&c, n, media) }; await polish(&c, media) }
        if [.film, .series].contains(c.kind), curious { await poster(&c, media) }
        if c.kind == .album, curious, c.lists["tracks"] == nil, let hit = await Catalog.itunes("\(c.title) \(c.author)", "album", .album, limit: 4).first(where: { $0.title.folded == c.title.folded }) { c.facts["apple"] = hit.facts["apple"]; await Catalog.enrich(&c) }
        c.facts = c.facts.filter { !$0.value.isEmpty }
        return (c, body)
    }

    /// L'icône d'un site, assez petite pour vivre dans la carte.
    static func badge(_ address: String, _ page: URL) async -> String? {
        let own = address.isEmpty ? nil : URL(string: address), root = URL(string: "/favicon.ico", relativeTo: page)?.absoluteURL
        for u in [own, root].compactMap({ $0 }) where u.scheme?.hasPrefix("http") == true {
            guard let (d, h) = await Net.data(u, limit: 600_000), h.statusCode == 200, let image = NSImage(data: d), image.size.width > 7 else { continue }
            let n = 48; guard let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            // Le plus grand dessin que porte l'icône.
            var box = CGRect(x: 0, y: 0, width: 96, height: 96); guard let cg = image.cgImage(forProposedRect: &box, context: nil, hints: nil) else { continue }
            let k = Double(n) / Double(max(cg.width, cg.height)), w = Double(cg.width) * k, t = Double(cg.height) * k
            c.interpolationQuality = .high; c.draw(cg, in: CGRect(x: (Double(n) - w) / 2, y: (Double(n) - t) / 2, width: w, height: t))
            if let out = c.makeImage(), let png = NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:]), png.count < 12_000 { return png.base64EncodedString() }
        }
        return nil
    }
    /// Range dans la carte le texte d'une page, avec ses liens et ses images, pour qu'il se lise même quand la page aura disparu.
    static func article(_ c: inout Card, _ page: WebReader.Page, _ body: inout Corpus, _ media: URL) async {
        c.kind = .article
        // Il attend d'être lu, jusqu'à ce qu'il le soit.
        if c.phase == .fresh, !c.done, c.progress == 0 { c.wanted = true }
        func name(_ v: Any?) -> String { v as? String ?? (v as? [String: Any])?.string("name") ?? (v as? [Any])?.map(name).filter { !$0.isEmpty }.prefix(3).joined(separator: ", ") ?? "" }
        if let news = page.thing("Article", "NewsArticle", "BlogPosting", "TechArticle", "Report", "ScholarlyArticle", "OpinionNewsArticle") {
            let who = name(news["author"]).unescaped; if !who.isEmpty, !who.hasPrefix("http") { c.author = who }
        }
        // Le temps de lecture vient du texte gardé, pas des menus ni des commentaires autour.
        let long = page.blocks.reduce(0) { $0 + ($1.form == .image ? 0 : $1.text.count) }
        // La page s'arrête à un péage : on le saura en la lisant.
        c.facts["péage"] = page.info["locked"] as? Bool == true ? "1" : nil
        c.facts["Lecture"] = "\(max(1, (long > 400 ? long : page.textLength) / 1200)) min"
        let day = page["published"], full = ISO8601DateFormatter(); full.formatOptions.insert(.withFractionalSeconds)
        if let d = ISO8601DateFormatter().date(from: day) ?? full.date(from: day) { c.facts["Publié"] = d.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "fr_FR"))) }
        // Les images du corps, six de front.
        let wanted = page.blocks.enumerated().filter { $0.element.form == .image }.prefix(40).map { ($0.offset, $0.element.file) }, base = page.url
        var kept: [Int: String] = [:]
        await withTaskGroup(of: (Int, String?).self) { group in
            var line = wanted[...]
            for _ in 0..<6 { if let (i, f) = line.popFirst() { group.addTask { (i, await Net.image(f, into: media, base: base)?.file) } } }
            for await (i, f) in group { if let f { kept[i] = f }; if let (i, f) = line.popFirst() { group.addTask { (i, await Net.image(f, into: media, base: base)?.file) } } }
        }
        body.blocks = page.blocks.enumerated().compactMap { i, b in guard b.form == .image else { return b }; guard let f = kept[i] else { return nil }; var b = b; b.file = f; return b }
    }

    /// Données structurées d'abord, puis volume de texte pour départager article et site.
    private static func sort(_ c: inout Card, _ page: WebReader.Page, _ guessed: Kind?, _ body: inout Corpus, _ media: URL) async {
        func words(_ v: Any?) -> String {
            if let s = v as? String { return s.unescaped }
            if let n = v as? NSNumber { return n.stringValue }
            if let d = v as? [String: Any] { return words(d["name"] ?? d["text"] ?? d["@value"]) }
            if let a = v as? [Any] { return a.map(words).filter { !$0.isEmpty }.prefix(3).joined(separator: ", ") }
            return ""
        }
        if let r = page.thing("Recipe") {
            c.kind = .recipe
            if !words(r["name"]).isEmpty { c.title = words(r["name"]) }
            c.author = words(r["author"])
            c.lists["ingredients"] = (r["recipeIngredient"] as? [Any] ?? []).map(words)
            func steps(_ v: Any?) -> [String] {
                if let s = v as? String { return s.replacingOccurrences(of: "<[^>]+>", with: "\n", options: .regularExpression).split(separator: "\n").map { String($0).unescaped }.filter { !$0.isEmpty } }
                if let a = v as? [Any] { return a.flatMap(steps) }
                if let d = v as? [String: Any] { return d["itemListElement"] != nil ? steps(d["itemListElement"]) : [words(d["text"] ?? d["name"])] }
                return []
            }
            c.lists["steps"] = steps(r["recipeInstructions"]).filter { !$0.isEmpty }
            c.facts["Temps"] = duration(words(r["totalTime"])) ?? duration(words(r["cookTime"])) ?? ""
            c.facts["Pour"] = words(r["recipeYield"])
            return
        }
        let goods = page.thing("Product", "ProductGroup", "IndividualProduct"), code = [words(page.thing("Book")?["isbn"]), page["isbn"], words(goods?["isbn"]), words(goods?["gtin13"]), words(goods?["gtin"]), words(goods?["sku"]), words(goods?["productID"])].lazy.compactMap(Identity.isbn).first
        // Un produit qui porte un ISBN est un livre, dans n'importe quel magasin.
        if guessed == .book || page.thing("Book", "Audiobook") != nil || page["type"] == "book" || page["type"] == "books.book" || code != nil && (goods != nil || page["type"].hasPrefix("product") || !page["price"].isEmpty) {
            c.kind = .book
            let b = page.thing("Book", "Audiobook") ?? goods ?? [:], free = page.url.host()?.contains("gutenberg.org") == true
            if !words(b["name"]).isEmpty { c.title = words(b["name"]) }
            if !words(b["author"]).isEmpty { c.author = words(b["author"]) }
            c.facts["Pages"] = words(b["numberOfPages"]); c.facts["Éditeur"] = words(b["publisher"]); c.facts["ISBN"] = free ? "" : code ?? words(b["isbn"])
            // Le Projet Gutenberg et Goodreads écrivent l'auteur dans le titre.
            if let who = c.title.first(" by ([\\p{Lu}][^|]{3,60})$"), c.author.isEmpty || c.author.folded.contains(who.folded.words.last ?? "—") { c.author = who; c.title = String(c.title.dropLast(who.count + 4)) }
            c.title = c.title.replacingOccurrences(of: "\\s*(\\||–| - )\\s*(Goodreads|Babelio|Open Library|Amazon.*|Fnac.*|Cultura.*|Livre.*)$", with: "", options: .regularExpression)
            return
        }
        if guessed == .film || guessed == .series || page.thing("Movie", "TVSeries") != nil {
            let m = page.thing("Movie", "TVSeries") ?? [:]
            c.kind = guessed ?? (page.thing("TVSeries") != nil ? .series : .film)
            if !words(m["name"]).isEmpty { c.title = words(m["name"]) }
            c.author = words(m["director"]).isEmpty ? words(m["creator"]) : words(m["director"])
            c.facts["Année"] = String(words(m["datePublished"]).prefix(4)); c.facts["Durée"] = duration(words(m["duration"])) ?? ""
            c.facts["Genre"] = words(m["genre"]); c.facts["Avec"] = words(m["actor"] ?? m["actors"])
            if let y = c.title.first(" ?\\(((?:19|20)\\d\\d)\\)") { c.facts["Année"] = y; c.title = c.title.replacingOccurrences(of: " ?\\((19|20)\\d\\d\\).*$", with: "", options: .regularExpression) }
            return
        }
        if guessed == .place { await place(&c, page.url, media); return }
        if let a = page.thing("MusicAlbum", "MusicRecording"), page.textLength < 6000 {
            c.kind = page.thing("MusicAlbum") != nil ? .album : .song
            if !words(a["name"]).isEmpty { c.title = words(a["name"]) }; if !words(a["byArtist"]).isEmpty { c.author = words(a["byArtist"]) }
            c.facts["Année"] = words(a["datePublished"]).first("((?:19|20)\\d\\d)") ?? ""
            return
        }
        if let g = page.thing("VideoGame"), guessed == nil { c.kind = .game; if !words(g["name"]).isEmpty { c.title = words(g["name"]) }; c.author = words(g["author"] ?? g["publisher"]); c.facts["Genre"] = words(g["genre"]); return }
        if guessed == nil, page.thing("PodcastEpisode", "PodcastSeries") != nil { c.kind = .podcast; c.author = words((page.thing("PodcastEpisode", "PodcastSeries") ?? [:])["partOfSeries"] ?? page["site"]); return }
        if guessed == nil, let v = page.thing("VideoObject"), page.textLength < 900, page["type"].hasPrefix("video") { c.kind = .video; c.facts["Durée"] = duration(words(v["duration"])) ?? ""; c.facts["embed"] = words(v["embedUrl"]); return }
        // Un restaurant, un hôtel ou un musée avec une adresse : c'est un lieu où aller.
        if guessed == nil, page.url.path().count > 1, let p = page.thing("Restaurant", "Hotel", "LodgingBusiness", "TouristAttraction", "Museum", "CafeOrCoffeeShop", "BarOrPub", "LandmarksOrHistoricalBuildings"), let a = p["address"] {
            let d = a as? [String: Any] ?? [:], line = d.isEmpty ? words(a) : [words(d["streetAddress"]), words(d["postalCode"]), words(d["addressLocality"])].filter { !$0.isEmpty }.joined(separator: ", ")
            if !words(p["name"]).isEmpty { c.title = words(p["name"]) }
            c.kind = .place; c.facts["Adresse"] = line; c.facts["Téléphone"] = words(p["telephone"])
            if let g = p["geo"] as? [String: Any], let lat = Double(words(g["latitude"])), let lon = Double(words(g["longitude"])) { c.facts["lat"] = "\(lat)"; c.facts["lon"] = "\(lon)" }
            await place(&c, page.url, media); return
        }
        if [nil, .product].contains(guessed), let g = page.home ?? page.goods { await shelve(&c, g, page.url, media); return }
        if let guessed, ![.site, .article].contains(guessed) { c.kind = guessed; return }
        if page.reads {
            await article(&c, page, &body, media)
        } else { c.kind = .site; body.plain = page.blocks.map(\.text).joined(separator: "\n").clipped(8000) }
    }

    // MARK: Services

    private static func video(_ c: inout Card, _ url: URL, _ media: URL) async -> Bool {
        let host = url.host() ?? ""
        async let said = head(url)
        let end = host.contains("tiktok") ? "https://www.tiktok.com/oembed" : host.contains("vimeo") ? "https://vimeo.com/api/oembed.json" : host.contains("dailymotion") ? "https://www.dailymotion.com/services/oembed" : host.contains("ted.com") ? "https://www.ted.com/services/v1/oembed.json" : "https://www.youtube.com/oembed"
        guard let d = await Net.json(Net.query(end, ["url": url.absoluteString, "format": "json"])) as? [String: Any], !d.string("title").isEmpty else { return false }
        c.kind = .video; c.title = c.title.isEmpty ? d.string("title") : c.title; c.author = d.string("author_name"); c.facts["Source"] = d.string("provider_name")
        if let s = d["duration"] as? Double { c.facts["Durée"] = Catalog.clock(s) }
        c.facts["embed"] = d.string("html").first("src=\"([^\"]+)\"") ?? ""
        if let h = await said {
            if (c.facts["Durée"] ?? "").isEmpty, let n = h.raw.first("\"lengthSeconds\":\"(\\d+)\"").flatMap(Double.init), n > 0 { c.facts["Durée"] = Catalog.clock(n) }
            if c.text.isEmpty { c.text = pitch(h.raw.first("\"shortDescription\":(\"(?:[^\"\\\\]|\\\\.)*\")").flatMap { try? JSONDecoder().decode(String.self, from: Data($0.utf8)) } ?? (host.contains("youtu") ? "" : h.text)) }
        }
        var thumb = d.string("thumbnail_url")
        if url.path() == "/playlist", let list = url.query()?.first("list=([\\w-]+)") { c.facts["embed"] = "https://www.youtube-nocookie.com/embed/videoseries?list=\(list)" }
        if let id = youtube(url) {
            c.facts["embed"] = "https://www.youtube-nocookie.com/embed/\(id)?rel=0"
            thumb = "https://i.ytimg.com/vi/\(id)/maxresdefault.jpg"
            if let art = await Net.image(thumb, into: media) { c.cover = art.file; c.aspect = art.aspect; return true }
            thumb = d.string("thumbnail_url")
        }
        if let art = await Net.image(thumb, into: media) { c.cover = art.file; c.aspect = max(1.2, art.aspect) }
        return true
    }
    /// Sous une vidéo, l'histoire vient d'abord. Les liens, les réseaux et les remerciements qui suivent n'en disent rien.
    static func pitch(_ raw: String) -> String {
        var kept: [String] = []
        for l in raw.components(separatedBy: "\n") {
            let t = l.clean
            if t.range(of: "https?://|www\\.|^[#@]|\\b(subscribe|follow (me|us)|abonne|patreon|instagram|twitter|facebook|tiktok|merch|sponsor|code promo|\\d{1,2}:\\d{2})\\b", options: [.regularExpression, .caseInsensitive]) != nil { if kept.joined().count > 60 { break }; continue }
            kept.append(t)
        }
        return kept.joined(separator: "\n").replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression).clean.clipped(900)
    }
    static func youtube(_ url: URL) -> String? {
        let host = url.host() ?? ""
        guard host.contains("youtu") else { return nil }
        let id = host.contains("youtu.be") ? url.lastPathComponent : URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "v" }?.value ?? (url.path().contains("/shorts/") || url.path().contains("/live/") ? url.lastPathComponent : nil)
        return id?.range(of: "^[\\w-]{8,14}$", options: .regularExpression) != nil ? id : nil
    }

    private static func music(_ c: inout Card, _ url: URL, _ slug: String, _ media: URL) async -> Bool {
        let host = url.host() ?? "", kind = c.kind
        if host.contains("apple.com") {
            let song = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "i" }?.value
            if kind != .playlist, let id = song ?? url.path().first("/(?:id)?(\\d{6,})"), let r = await Catalog.lookup(id).first {
                let l = Catalog.item(r, kind); if !l.title.isEmpty, (r.string("kind") == "podcast") == (kind == .podcast) { await adopt(&c, l, media); return true }
            }
            if let hit = await Catalog.byslug(slug, kind) { await adopt(&c, hit, media); return true }
            return false
        }
        if host.contains("deezer"), let id = url.path().first("/(?:album|track|playlist)/(\\d+)"), await deezer(&c, id, media) { return true }
        if host.contains("spotify"), await spotify(&c, url, media) { return true }
        var title = "", artist = "", art = ""
        if host.contains("soundcloud") {
            if let d = await Net.json(Net.query("https://soundcloud.com/oembed", ["url": url.absoluteString, "format": "json"])) as? [String: Any] { title = d.string("title"); art = d.string("thumbnail_url"); artist = d.string("author_name") }
            title = title.replacingOccurrences(of: " by \(artist)", with: "")
        }
        if host == "music.youtube.com", kind == .song, let id = youtube(url) {
            // La même vidéo, sous son nom de morceau : « Artiste - Topic », « (Official Video) » ne sont que des étiquettes.
            guard let d = await Net.json(Net.query("https://www.youtube.com/oembed", ["url": "https://www.youtube.com/watch?v=" + id, "format": "json"])) as? [String: Any] else { return false }
            artist = d.string("author_name").replacingOccurrences(of: " - Topic$|VEVO$", with: "", options: .regularExpression)
            title = d.string("title").replacingOccurrences(of: "\\s*[(\\[][^)\\]]*(official|officiel|clip|lyric|paroles|audio|video|vidéo|hd|4k|remaster|visuali[sz]er)[^)\\]]*[)\\]]", with: "", options: [.regularExpression, .caseInsensitive])
            if let (a, b) = halves(title) { title = b; if artist.isEmpty || !a.folded.contains(artist.folded) { artist = a } }
            if await match(&c, title, artist, media) { return true }
            return await video(&c, url, media)
        }
        if title.isEmpty {
            let h = await head(url)
            if let h, let (a, b) = halves(bare(h.title, [host, h.site, "Last.fm", "Genius", "Discogs", "MusicBrainz", "TIDAL", "Qobuz"]).replacingOccurrences(of: "\\s*[(\\[](Ft|Feat|Avec)\\.? [^)\\]]*[)\\]]|\\s+Lyrics$", with: "", options: [.regularExpression, .caseInsensitive])) {
                // « Artiste - Titre » ou l'inverse, selon les sites : seul le bon sens a une fiche.
                if await match(&c, b, a, media) { return true }; if await match(&c, a, b, media) { return true }
            }
            if h == nil || odd(slug, WebReader.Page(info: ["title": h!.title, "description": h!.text], url: h!.url)) {
                guard let hit = await Catalog.byslug(slug, kind) else { return false }
                await adopt(&c, hit, media); return true
            }
            guard let h else { return false }
            title = bare(h.title, [host, h.site]); art = h.image; artist = h.title.first(", (?:by|par|de) (.+)$") ?? ""
            title = title.replacingOccurrences(of: ", (by|par|de) .+$", with: "", options: .regularExpression)
        }
        guard !title.isEmpty else { return false }
        if await match(&c, title, artist, media) { return true }
        c.title = title; c.author = artist
        if let kept = await Net.image(art, into: media) { c.cover = kept.file; c.aspect = kept.aspect }
        return true
    }
    /// « Daft Punk - Get Lucky » : les deux moitiés d'un titre de disque.
    static func halves(_ s: String) -> (String, String)? {
        guard let cut = s.range(of: "\\s+[–—-]\\s+|”? by (?=\\p{Lu})", options: .regularExpression) else { return nil }
        let a = s[..<cut.lowerBound].description.clean, b = s[cut.upperBound...].description.clean
        return a.count > 1 && b.count > 1 ? (a, b) : nil
    }
    /// La même œuvre au catalogue d'Apple, avec ses extraits. L'artiste doit correspondre : une reprise n'est pas l'original.
    private static func match(_ c: inout Card, _ title: String, _ artist: String, _ media: URL) async -> Bool {
        guard [.album, .song, .podcast].contains(c.kind) else { return false }
        let entity = c.kind == .album ? "album" : c.kind == .song ? "song" : "podcast", who = Set(artist.folded.words)
        let hit = await Catalog.itunes("\(title) \(artist)", entity, c.kind, limit: 8).first { l in
            let a = l.title.folded, b = title.folded; return (a == b || a.hasPrefix(b) || b.hasPrefix(a) && a.count > 3) && (who.isEmpty || !who.isDisjoint(with: Set(l.author.folded.words)))
        }
        guard let hit else { return false }
        await adopt(&c, hit, media); return true
    }
    private static func deezer(_ c: inout Card, _ id: String, _ media: URL) async -> Bool {
        let shelf = c.kind == .song ? "track" : c.kind == .playlist ? "playlist" : "album"
        guard let d = await Net.json("https://api.deezer.com/\(shelf)/\(id)") as? [String: Any], !d.string("title").isEmpty else { return false }
        c.title = d.string("title"); c.author = (d["artist"] as? [String: Any])?.string("name") ?? (d["creator"] as? [String: Any])?.string("name") ?? ""
        c.facts["Année"] = String(d.string("release_date").prefix(4)); c.facts["Source"] = "Deezer"
        let list = (d["tracks"] as? [String: Any])?["data"] as? [[String: Any]] ?? []
        if c.kind == .song { c.facts["Durée"] = Catalog.clock(d["duration"] as? Double ?? 0); c.facts["preview"] = d.string("preview"); c.facts["Album"] = (d["album"] as? [String: Any])?.string("title") ?? "" }
        else { c.facts["Titres"] = "\(list.count)"; c.lists["tracks"] = list.map { $0.string("title") }; c.lists["lengths"] = list.map { Catalog.clock($0["duration"] as? Double ?? 0) }; c.lists["previews"] = list.map { $0.string("preview") } }
        c.facts["Genre"] = (((d["genres"] as? [String: Any])?["data"] as? [[String: Any]])?.first)?.string("name") ?? ""
        let art = [d.string("cover_xl"), d.string("framedxl"), (d["album"] as? [String: Any])?.string("cover_xl") ?? ""].first { !$0.isEmpty } ?? ""
        // Les extraits de Deezer expirent en une journée : ceux d'Apple durent.
        let mine = c; if await match(&c, c.title, c.author, media) { return true }; c = mine
        if let kept = await Net.image(art, into: media) { c.cover = kept.file; c.aspect = kept.aspect }
        c.facts = c.facts.filter { !$0.value.isEmpty }
        return true
    }
    /// La vignette d'intégration de Spotify dit tout : titre, artiste, morceaux et extraits.
    private static func spotify(_ c: inout Card, _ url: URL, _ media: URL) async -> Bool {
        guard let m = url.path().matches("/(album|track|playlist|episode|show)/([A-Za-z0-9]+)").first, let u = URL(string: "https://open.spotify.com/embed/\(m[1])/\(m[2])"), let (d, _) = await Net.data(u, limit: 6_000_000),
              let raw = String(decoding: d, as: UTF8.self).first("__NEXT_DATA__\" type=\"application/json\">(.*?)</script>"), let j = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any] else { return false }
        func dig(_ v: Any?, _ path: String...) -> Any? { path.reduce(v) { ($0 as? [String: Any])?[$1] } }
        guard let e = dig(j, "props", "pageProps", "state", "data", "entity") as? [String: Any], !e.string("name").isEmpty else { return false }
        let title = e.string("name"), artists = (e["artists"] as? [[String: Any]] ?? []).map { $0.string("name") }, who = artists.isEmpty ? e.string("subtitle") : artists.joined(separator: ", ")
        if await match(&c, title, who, media) { return true }
        c.title = title; c.author = who; c.facts["Source"] = "Spotify"; c.facts["Année"] = String((dig(e, "releaseDate", "isoString") as? String ?? "").prefix(4))
        let list = e["trackList"] as? [[String: Any]] ?? []
        if list.count > 1 { c.facts["Titres"] = "\(list.count)"; c.lists["tracks"] = list.map { $0.string("title") }; c.lists["lengths"] = list.map { Catalog.clock(($0["duration"] as? Double ?? 0) / 1000) }; c.lists["previews"] = list.map { dig($0, "audioPreview", "url") as? String ?? "" } }
        else { if c.kind == .album { c.facts["Titres"] = "1" }; c.facts["preview"] = dig(e, "audioPreview", "url") as? String ?? ""; if let ms = e["duration"] as? Double, ms > 0 { c.facts["Durée"] = Catalog.clock(ms / 1000) } }
        let arts = dig(e, "visualIdentity", "image") as? [[String: Any]] ?? dig(e, "coverArt", "sources") as? [[String: Any]] ?? []
        if let best = arts.max(by: { ($0["maxWidth"] as? Double ?? $0["width"] as? Double ?? 0) < ($1["maxWidth"] as? Double ?? $1["width"] as? Double ?? 0) }), let kept = await Net.image(best.string("url"), into: media) { c.cover = kept.file; c.aspect = kept.aspect }
        c.facts = c.facts.filter { !$0.value.isEmpty }
        return true
    }
    private static func adopt(_ c: inout Card, _ l: Listing, _ media: URL) async {
        var full = await Catalog.card(l, media: media)
        full.id = c.id; full.url = c.url.isEmpty ? l.url : c.url; full.created = c.created; full.touched = c.touched; full.tags = c.tags; full.memo = c.memo
        c = full
    }

    /// Numéro de l'œuvre chez ce service, et la propriété de Wikidata qui le connaît.
    nonisolated static func screens(_ url: URL) -> (String, String)? {
        let host = url.host() ?? "", path = url.path(), all = url.absoluteString
        if host.contains("imdb.com"), let id = path.first("/title/(tt\\d+)") { return ("P345", id) }
        if host.contains("allocine.fr") { if let id = all.first("cfilm=(\\d+)") { return ("P1265", id) }; if let id = all.first("cserie=(\\d+)") { return ("P1267", id) } }
        if host.contains("themoviedb.org") { if let id = path.first("/movie/(\\d+)") { return ("P4947", id) }; if let id = path.first("/tv/(\\d+)") { return ("P4983", id) } }
        if host.contains("netflix.com"), let id = path.first("/title/(\\d+)") { return ("P1874", id) }
        if host.contains("letterboxd.com"), let id = path.first("/film/([\\w-]+)") { return ("P6127", id) }
        if host.contains("rottentomatoes.com"), let id = path.first("/((?:m|tv)/[\\w-]+)") { return ("P1258", id) }
        return nil
    }
    private static func film(_ c: inout Card, _ url: URL, _ slug: String, _ media: URL) async -> Bool {
        if let (property, id) = screens(url) {
            // Les deux questions partent ensemble quand l'adresse porte déjà le numéro d'IMDb.
            async let known = property == "P345" ? Catalog.films(id).first : nil
            let work = await Catalog.lore(property, id), imdb = work?.imdb ?? ""; var hit = await known
            if hit == nil, !imdb.isEmpty { hit = await Catalog.films(imdb).first }
            if hit != nil || work != nil {
                if let hit { c.kind = hit.kind; c.facts.merge(hit.facts) { a, _ in a } }
                c.title = [work?.title, hit?.title].compactMap { $0 }.first { !$0.isEmpty } ?? c.title; c.text = ""; c.author = ""
                if let work { Catalog.apply(work, to: &c) }
                if let hit, let art = await Catalog.picture(hit.art, media: media) { c.cover = art.file; c.aspect = art.aspect }
                if c.text.isEmpty { await Catalog.enrich(&c) }
                if !c.cover.isEmpty { c.facts = c.facts.filter { !$0.value.isEmpty }; return true }
            }
        }
        // Sa page se lit dans son code source en une demi-seconde ; elle n'est ouverte que si elle n'y dit rien.
        var seen = await source(url)
        if let p = seen, p.thing("Movie", "TVSeries") == nil && p["image"].isEmpty || blocked(url, p) || odd(slug, p) { seen = nil }
        if seen == nil { seen = await WebReader.read(url, capture: false) }
        guard let page = seen, !blocked(url, page), !odd(slug, page) else {
            guard let hit = await Catalog.byslug(slug, c.kind) else { return false }
            await adopt(&c, hit, media); return true
        }
        var body = Corpus()
        c.title = page["title"].unescaped; c.text = page["description"].unescaped
        await sort(&c, page, c.kind, &body, media)
        c.title = c.title.replacingOccurrences(of: "^(Où regarder|Regarder|Watch|Voir) | (en streaming|streaming).*$|\\s*[|–-]\\s*(Netflix|Prime Video|Disney\\+|MUBI|JustWatch|Apple TV|Trakt|Max|Canal\\+|SensCritique|Crunchyroll).*$", with: "", options: .regularExpression)
        if let art = await Net.image(page["image"], into: media, base: page.url) { c.cover = art.file; c.aspect = art.aspect }
        await poster(&c, media)
        c.facts = c.facts.filter { !$0.value.isEmpty }
        return true
    }
    /// L'affiche verticale et le résumé d'un film dont on a le titre. L'image de partage d'une page est presque toujours recadrée.
    private static func poster(_ c: inout Card, _ media: URL) async {
        let year = c.facts["Année"] ?? "", title = c.title.folded, hits = await Catalog.films(c.title, translated: true)
        if let hit = hits.first(where: { $0.title.folded == title && (year.isEmpty || $0.facts["Année"]?.hasPrefix(year) == true) }) ?? (year.isEmpty ? nil : hits.first { $0.facts["Année"]?.hasPrefix(year) == true }), let art = await Catalog.picture(hit.art, media: media) {
            c.cover = art.file; c.aspect = art.aspect; c.kind = hit.kind
            for (k, v) in hit.facts where (c.facts[k] ?? "").isEmpty { c.facts[k] = v }
        }
        let text = c.text; c.text = ""
        await Catalog.enrich(&c)
        if c.text.isEmpty { c.text = text }
    }

    // MARK: Images

    /// Une épingle, une photo de Flickr ou d'Unsplash : la page n'existe que pour l'image, c'est elle que l'on garde.
    static func showcase(_ url: URL) -> Bool {
        let h = (url.host() ?? "").replacingOccurrences(of: "www.", with: ""), p = url.path()
        return h.range(of: "(^|\\.)pinterest\\.[a-z.]{2,6}$", options: .regularExpression) != nil && p.contains("/pin/") || h == "unsplash.com" && p.contains("/photos/") || h == "flickr.com" && p.range(of: "/photos/[^/]+/\\d+", options: .regularExpression) != nil
            || h == "artstation.com" && p.contains("/artwork/") || h == "dribbble.com" && p.contains("/shots/") || h == "pexels.com" && p.contains("/photo/") || h == "deviantart.com" && p.contains("/art/") || h == "commons.wikimedia.org" && p.contains("/File:")
    }
    private static func picture(_ c: Card, _ url: URL, _ media: URL) async -> (Card, Corpus)? {
        var seen = await head(url)
        if seen?.image.isEmpty != false, let p = await WebReader.read(url, capture: false), !blocked(url, p) { seen = Head(title: p["title"], text: p["description"], image: p["image"], site: p["site"], url: p.url) }
        guard let h = seen, !h.image.isEmpty else { return nil }
        // La plus grande version, sans le recadrage du partage.
        var tries = [h.image]
        if h.image.contains("pinimg.com/") { tries.insert(h.image.replacingOccurrences(of: "pinimg.com/[^/]+/", with: "pinimg.com/originals/", options: .regularExpression), at: 0) }
        if h.image.contains("images.unsplash.com/photo"), let bare = h.image.components(separatedBy: "?").first { tries.insert(bare + "?w=2400&q=85&fm=jpg", at: 0) }
        if h.image.contains("staticflickr.com") { tries.insert(h.image.replacingOccurrences(of: "_[a-z]\\.jpg$", with: "_b.jpg", options: .regularExpression), at: 0) }
        for t in tries {
            guard let art = await Net.image(t, into: media, base: h.url) else { continue }
            var (f, body) = await Files.describe(art.file, media: media, title: "")
            let title = bare(h.title, [h.site, c.origin, c.origin.components(separatedBy: ".").first ?? ""])
            f.title = title.range(of: "^(pin on|cette épingle|this pin|découvrez|photo by|photo de|photo signée|file:|fichier:)|^[\\w-]+$", options: [.regularExpression, .caseInsensitive]) == nil ? title.clipped(140) : ""
            f.id = c.id; f.url = c.url; f.created = c.created; f.touched = c.touched; f.tags = c.tags; f.facts["Source"] = h.site.isEmpty ? c.origin : h.site
            return (f, body)
        }
        return nil
    }

    // MARK: Livres et magasins

    private static func book(_ c: inout Card, _ url: URL, _ slug: String, _ media: URL, _ curious: Bool) async -> Bool {
        let host = url.host() ?? ""
        if host.contains("books.apple.com"), let id = url.path().first("/id(\\d+)"), let r = await Catalog.lookup(id).first { await adopt(&c, Catalog.item(r, .book), media); return true }
        if host.contains("openlibrary.org"), let key = url.path().first("^(/(?:works|books)/OL\\w+)"), let d = await Net.json("https://openlibrary.org\(key).json") as? [String: Any] {
            c.title = d.string("title"); c.text = d.string("description").isEmpty ? (d["description"] as? [String: Any])?.string("value") ?? "" : d.string("description")
            let who = (d["authors"] as? [[String: Any]])?.first, path = (who?["author"] as? [String: Any])?.string("key") ?? who?.string("key") ?? ""
            if !path.isEmpty, let a = await Net.json("https://openlibrary.org\(path).json") as? [String: Any] { c.author = a.string("name") }
            if let id = (d["covers"] as? [Int])?.first(where: { $0 > 0 }), let art = await Net.image("https://covers.openlibrary.org/b/id/\(id)-L.jpg", into: media) { c.cover = art.file; c.aspect = art.aspect }
            if curious { await polish(&c, media) }
            return !c.title.isEmpty
        }
        if let n = Identity.book(url) {
            // La fiche vient du catalogue, la page du libraire ne sert qu'à compléter.
            async let said = head(url)
            await complete(&c, n, media)
            let h = await said
            if c.title.isEmpty, let h { c.title = Identity.amazon(url) != nil ? shop(h.title).title : bare(h.title, [h.site, c.origin]).components(separatedBy: " - ")[0].components(separatedBy: " | ")[0] }
            if c.title.isEmpty { c.title = slug }
            if c.text.count < 80, let h, h.text.count > 80, Identity.amazon(url) == nil { c.text = h.text }
            if c.cover.isEmpty, let h, !h.image.isEmpty, let art = await Net.image(h.image, into: media, base: h.url), art.aspect < 1.2 { c.cover = art.file; c.aspect = art.aspect }
            if curious { await polish(&c, media); if c.text.isEmpty { await Catalog.enrich(&c) } }
            c.facts = c.facts.filter { !$0.value.isEmpty }
            return !c.title.isEmpty
        }
        if Identity.amazon(url) != nil { await amazon(&c, url, slug, media); return true }
        return false
    }
    /// Complète une fiche par son ISBN, sans effacer ce que l'on sait déjà.
    private static func complete(_ c: inout Card, _ n: String, _ media: URL) async {
        async let found = Catalog.isbn(n), jacket = Catalog.jacket(n, media: media)
        let (l, art) = await (found, jacket)
        if let l {
            if c.title.isEmpty || c.title.count > l.title.count + 30 { c.title = l.title }
            if c.author.isEmpty { c.author = l.author }; if c.text.count < 120, !l.text.isEmpty { c.text = l.text }
            for (k, v) in l.facts where (c.facts[k] ?? "").isEmpty { c.facts[k] = v }
        }
        if let art { c.cover = art.file; c.aspect = art.aspect }
        else if let l, c.cover.isEmpty, let art = await Catalog.picture(l.art, media: media) { c.cover = art.file; c.aspect = art.aspect }
        c.kind = .book; c.facts["ISBN"] = n
    }
    /// Une fiche produit : un nom net, un prix, une photo, et les autres vues de l'objet.
    static func shelve(_ c: inout Card, _ g: Goods, _ page: URL, _ media: URL) async {
        c.kind = .product
        c.title = Goods.title(g.name.isEmpty ? c.title : g.name, shop: [c.facts["Source"] ?? "", c.origin, c.origin.components(separatedBy: ".").dropLast().last ?? ""], brand: g.brand)
        c.facts.merge(g.facts) { _, new in new }; c.author = ""
        // La description de l'objet vaut mieux que la réclame du magasin.
        if g.text.count > 60 || c.text.isEmpty { c.text = g.text }
        // Elle commence souvent par redire le nom.
        if c.text.count > c.title.count + 40, c.text.folded.hasPrefix(c.title.folded) { let rest = c.text.dropFirst(c.title.count).description.trimmingCharacters(in: CharacterSet(charactersIn: " .,:;–—-|\n")); c.text = rest.prefix(1).uppercased() + rest.dropFirst() }
        c.text = c.text.clipped(900)
        let shots = await views(g.images, page, media)
        if let first = shots.first { (c.cover, c.aspect) = (first.file, first.aspect); if shots.count > 1 { c.gallery = shots.map(\.file) } }
    }
    /// Les photos d'un objet, dans l'ordre du magasin. Les vignettes et les bandeaux n'en sont pas.
    private static func views(_ all: [String], _ page: URL, _ media: URL) async -> [(file: String, aspect: Double)] {
        var known = Set<String>(); let wanted = all.filter { !$0.isEmpty && known.insert(Goods.plate($0)).inserted }.prefix(6)
        var kept: [Int: (file: String, aspect: Double)] = [:]
        await withTaskGroup(of: (Int, (file: String, aspect: Double)?).self) { group in
            for (i, u) in wanted.enumerated() { group.addTask { (i, await Net.image(u, into: media, base: page)) } }
            for await (i, art) in group { if let art { kept[i] = art } }
        }
        return kept.sorted { $0.key < $1.key }.map(\.value).filter { $0.aspect > 0.3 && $0.aspect < 2.6 && (Eye.thumbnail(media.appending(path: $0.file), 400).map { max($0.width, $0.height) > 240 } ?? false) }
    }
    /// Un produit d'Amazon. Le navigateur a souvent lu la page ; sinon son code source. Quand elle se refuse, l'adresse et l'image du produit suffisent à le reconnaître.
    private static func amazon(_ c: inout Card, _ url: URL, _ slug: String, _ media: URL) async {
        let id = Identity.amazon(url) ?? "", asked = c.kind, seen = WebReader.brought.removeValue(forKey: url.absoluteString)
        async let said = seen == nil ? head(url) : nil, photo = Net.image("https://m.media-amazon.com/images/P/\(id).01._SCLZZZZZZZ_.jpg", into: media)
        let (h, art) = await (said, photo)
        var g = Goods(), title = ""
        if let seen, !Identity.wall(seen["page"], url.host() ?? "", seen.textLength) { let (t, shelf) = shop(seen["page"]); title = seen["heading"].isEmpty ? t : seen["heading"]; c.kind = asked == .book ? .book : shelf; g = seen.goods ?? g; c.text = seen["description"].folded.contains("amazon") ? "" : seen["description"] }
        else if let h {
            let (t, shelf) = shop(h.title); title = t; c.kind = asked == .book ? .book : shelf
            func bit(_ p: String) -> String { h.raw.first(p)?.unescaped ?? "" }
            let first = bit("class=\"a-offscreen\">\\s*([^<]{2,14}[€$£])\\s*<"); g.price = Goods.money(first.isEmpty ? bit("class=\"a-offscreen\">\\s*([€$£][^<]{1,12})<") : first)
            if let old = Goods.amount(bit("basisPrice.{0,400}?a-offscreen\">\\s*([^<]{2,16})<")), let now = Goods.amount(g.price), old > now * 1.02, old < now * 12 { g.was = Goods.money(old, Goods.symbol(g.price)) }
            g.brand = bit("id=\"bylineInfo\"[^>]*>\\s*(?:Marque\\s*:|Brand:|Visit the|Visiter la boutique|Visitez la boutique)?\\s*([^<]{2,40}?)(?: Store)?\\s*<")
            g.stock = Goods.shelf(bit("id=\"availability\".{0,300}?<span[^>]*>\\s*([^<]{4,80})<"))
            if let v = Goods.amount(bit("id=\"acrPopover\"[^>]*title=\"([^\"]{3,40})\"")) { g.score = Goods.mark(v, of: 5, count: Goods.amount(bit("id=\"acrCustomerReviewText\"[^>]*>\\s*([^<]{1,30})<")).map(Int.init) ?? 0) }
            if c.kind == .book || c.kind == .album { let who = bit("<span class=\"author[^>]*>.*?<a[^>]*>([^<]{2,60})</a>"); c.author = who.isEmpty ? g.brand : who; g.brand = "" }
            c.text = h.text.folded.hasPrefix("amazon") ? "" : h.text
            g.images = h.raw.matches("\"hiRes\":\"(https://[^\"]+)\"").map { $0[1] }; if g.images.isEmpty, let one = h.raw.first("data-old-hires=\"(https://[^\"]+)\"") { g.images = [one] }
        }
        c.facts["Source"] = "Amazon"
        if c.kind == .product, !title.isEmpty { g.name = title; let text = c.text; await shelve(&c, g, url, media); if c.text.isEmpty { c.text = text } }
        else if !title.isEmpty { c.title = title; c.facts["Prix"] = g.price; if let big = g.images.first, let art = await Net.image(big, into: media) { c.cover = art.file; c.aspect = art.aspect } }
        if c.title.isEmpty { c.title = slug }
        if c.cover.isEmpty, let art, art.aspect > 0.2 { c.cover = art.file; c.aspect = art.aspect }
        if c.kind == .book, h == nil, let hit = await Catalog.byslug(slug) { await adopt(&c, hit, media) }
        if c.kind == .book, !c.title.isEmpty { let cover = (c.cover, c.aspect); await polish(&c, media); if !cover.0.isEmpty, c.cover.isEmpty { (c.cover, c.aspect) = cover } }
        c.facts["Source"] = "Amazon"; c.facts = c.facts.filter { !$0.value.isEmpty }
        if c.title.isEmpty { c.title = "Produit \(id)"; c.phase = .failed }
    }
    private static func steam(_ c: inout Card, _ url: URL, _ media: URL) async -> Bool {
        guard let id = url.path().first("/app/(\\d+)"), let raw = await Net.json("https://store.steampowered.com/api/appdetails?appids=\(id)&l=french&cc=fr") as? [String: Any], let d = (raw[id] as? [String: Any])?["data"] as? [String: Any], !d.string("name").isEmpty else { return false }
        c.kind = .game; c.title = d.string("name"); c.author = (d["developers"] as? [String])?.first ?? ""; c.text = d.string("short_description").unescaped
        c.facts["Genre"] = (d["genres"] as? [[String: Any]] ?? []).prefix(3).map { $0.string("description") }.joined(separator: ", ")
        c.facts["Année"] = (d["release_date"] as? [String: Any])?.string("date").first("((?:19|20)\\d\\d)") ?? ""; c.facts["Source"] = "Steam"
        c.facts["Prix"] = (d["is_free"] as? Bool) == true ? "Gratuit" : (d["price_overview"] as? [String: Any])?.string("initial_formatted").isEmpty == false ? (d["price_overview"] as? [String: Any])?.string("initial_formatted") : (d["price_overview"] as? [String: Any])?.string("final_formatted")
        for art in ["https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/\(id)/capsule_616x353.jpg", d.string("header_image")] { if let kept = await Net.image(art, into: media) { c.cover = kept.file; c.aspect = kept.aspect; break } }
        c.facts = c.facts.filter { !$0.value.isEmpty }
        return true
    }
    /// Un article scientifique garde son vrai titre et ses auteurs, pas le numéro de son fichier.
    private static func article(_ c: inout Card, _ id: String) async {
        guard let u = URL(string: Net.query("https://export.arxiv.org/api/query", ["id_list": id])), let (d, _) = await Net.data(u), let e = String(decoding: d, as: UTF8.self).first("<entry>(.*?)</entry>") else { return }
        func flat(_ s: String?) -> String { (s ?? "").unescaped.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression) }
        c.title = flat(e.first("<title>(.*?)</title>")); c.text = flat(e.first("<summary>(.*?)</summary>")); c.facts["Source"] = "arXiv"; c.facts["Année"] = e.first("<published>(\\d{4})") ?? ""
        let who = e.matches("<name>(.*?)</name>").map { flat($0[1]) }; c.author = who.prefix(3).joined(separator: ", ") + (who.count > 3 ? "…" : "")
    }
    /// Une adresse qui nomme une œuvre, une page qui parle d'autre chose : l'accueil du site, ou la fiche d'à côté.
    private static func odd(_ slug: String, _ page: WebReader.Page) -> Bool {
        let wanted = slug.folded.words.filter { $0.count > 3 && !$0.allSatisfy(\.isNumber) }; guard !wanted.isEmpty else { return false }
        let got = ["title", "heading", "page", "description"].map { page[$0] }.joined(separator: " ").folded
        return !wanted.contains { got.contains($0) }
    }
    /// La page demandée n'existe plus et le magasin renvoie ailleurs : son accueil n'est pas ce que l'on voulait garder.
    private static func strayed(_ asked: URL, _ page: WebReader.Page) -> Bool {
        let wanted = Identity.slug(asked).folded.words.filter { $0.count > 3 }
        guard page.url.path() != asked.path(), wanted.count > 1, page.url.path().count < asked.path().count else { return false }
        let got = (page.url.path() + " " + page["title"] + " " + page["heading"] + " " + page["page"]).folded
        return !wanted.contains { got.contains($0) }
    }

    private static func repo(_ c: inout Card, _ url: URL, _ media: URL) async -> Bool {
        let parts = url.path().split(separator: "/").prefix(2).joined(separator: "/")
        guard url.host()?.contains("github") == true, let d = await Net.json("https://api.github.com/repos/\(parts)") as? [String: Any], !d.string("full_name").isEmpty else { return false }
        c.kind = .repo; c.title = d.string("name"); c.author = (d["owner"] as? [String: Any])?.string("login") ?? ""; c.text = d.string("description")
        c.facts = ["Langage": d.string("language"), "Étoiles": d.string("stargazers_count"), "Forks": d.string("forks_count"), "Licence": (d["license"] as? [String: Any])?.string("spdx_id") ?? "", "Source": "GitHub"].filter { !$0.value.isEmpty }
        c.tags += (d["topics"] as? [String] ?? []).prefix(4)
        if let art = await Net.image((d["owner"] as? [String: Any])?.string("avatar_url") ?? "", into: media) { c.gallery = [art.file] }
        return true
    }

    private static func post(_ c: inout Card, _ url: URL, _ media: URL) async -> Bool {
        let host = url.host() ?? ""
        func bare(_ html: String) -> String { html.replacingOccurrences(of: "<br ?/?>|</p>\\s*<p>", with: "\n", options: .regularExpression).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression).unescaped }
        if host.contains("bsky.app"), let m = url.path().matches("/profile/([^/]+)/post/(\\w+)").first {
            guard let d = await Net.json(Net.query("https://public.api.bsky.app/xrpc/app.bsky.feed.getPostThread", ["uri": "at://\(m[1])/app.bsky.feed.post/\(m[2])", "depth": "0", "parentHeight": "0"])) as? [String: Any],
                  let p = (d["thread"] as? [String: Any])?["post"] as? [String: Any], let a = p["author"] as? [String: Any] else { return false }
            c.author = a.string("displayName").isEmpty ? a.string("handle") : a.string("displayName"); c.facts["Compte"] = "@" + a.string("handle"); c.facts["Source"] = "Bluesky"; c.text = (p["record"] as? [String: Any])?.string("text") ?? ""
            if let i = ((p["embed"] as? [String: Any])?["images"] as? [[String: Any]])?.first?.string("fullsize"), let art = await Net.image(i, into: media) { c.cover = art.file; c.aspect = art.aspect }
            return !c.text.isEmpty || !c.cover.isEmpty
        }
        if let id = url.path().first("^/@[^/]+/(\\d+)$"), let d = await Net.json("https://\(host)/api/v1/statuses/\(id)") as? [String: Any], let a = d["account"] as? [String: Any] {
            c.author = a.string("display_name").isEmpty ? a.string("username") : a.string("display_name"); c.facts["Compte"] = "@" + a.string("acct"); c.facts["Source"] = "Mastodon"; c.text = bare(d.string("content"))
            if let i = (d["media_attachments"] as? [[String: Any]])?.first(where: { $0.string("type") == "image" })?.string("url"), let art = await Net.image(i, into: media) { c.cover = art.file; c.aspect = art.aspect }
            return true
        }
        if host.contains("reddit.com"), let d = await Net.json(Net.query("https://www.reddit.com/oembed", ["url": url.absoluteString])) as? [String: Any], let title = d.string("html").first("<a [^>]*>(.*?)</a>")?.unescaped {
            c.author = "u/" + d.string("author_name"); c.facts["Compte"] = "r/" + (url.path().first("/r/(\\w+)") ?? ""); c.facts["Source"] = "Reddit"; c.text = title
            return true
        }
        guard host.contains("x.com") || host.contains("twitter.com"), let d = await Net.json(Net.query("https://publish.twitter.com/oembed", ["url": url.absoluteString, "omit_script": "1", "lang": "fr"])) as? [String: Any] else { return false }
        let html = d.string("html")
        guard let p = html.first("<p[^>]*>(.*?)</p>") else { return false }
        c.kind = .post; c.author = d.string("author_name"); c.facts["Compte"] = "@" + (d.string("author_url").split(separator: "/").last.map(String.init) ?? ""); c.facts["Source"] = "X"
        c.text = bare(p)
        return true
    }

    private static func app(_ c: inout Card, _ url: URL, _ media: URL) async -> Bool {
        guard let id = url.path().first("/id(\\d+)"), let r = await Catalog.lookup(id).first else { return false }
        await adopt(&c, Catalog.item(r, .app), media); return true
    }

    private static func place(_ c: inout Card, _ url: URL, _ media: URL) async {
        c.kind = .place
        let s = url.absoluteString.removingPercentEncoding ?? url.absoluteString
        if let name = s.first("/place/([^/@]+)") { c.title = name.replacingOccurrences(of: "+", with: " ") }
        var point: CLLocationCoordinate2D?
        if let a = c.facts["lat"].flatMap(Double.init), let b = c.facts["lon"].flatMap(Double.init) { point = .init(latitude: a, longitude: b) }
        if point == nil { for pattern in ["!3d(-?[\\d.]+)!4d(-?[\\d.]+)", "@(-?[\\d.]+),(-?[\\d.]+)", "(?:ll|coordinate|center)=(-?[\\d.]+),(-?[\\d.]+)"] {
            if let m = s.matches(pattern).first, let a = Double(m[1]), let b = Double(m[2]) { point = .init(latitude: a, longitude: b); break }
        } }
        if point == nil, !c.title.isEmpty {
            let r = MKLocalSearch.Request(); r.naturalLanguageQuery = [c.title, c.facts["Adresse"] ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
            if let item = try? await MKLocalSearch(request: r).start().mapItems.first { point = item.location.coordinate; for (k, v) in told(item) where (c.facts[k] ?? "").isEmpty { c.facts[k] = v } }
        }
        guard let point else { return }
        c.facts["lat"] = "\(point.latitude)"; c.facts["lon"] = "\(point.longitude)"
        if let shot = await map(point, media) { c.cover = shot.file; c.aspect = shot.aspect }
    }
    /// Ce que Plans sait d'un lieu : son adresse, sa ville, ce que l'on y trouve.
    static func told(_ p: MKMapItem) -> [String: String] {
        let near = p.addressRepresentations
        let kinds: [MKPointOfInterestCategory: String] = [.restaurant: "Restaurant", .cafe: "Café", .bakery: "Boulangerie", .museum: "Musée", .park: "Parc", .nationalPark: "Parc naturel", .beach: "Plage", .hotel: "Hôtel", .library: "Bibliothèque", .theater: "Théâtre", .movieTheater: "Cinéma", .store: "Boutique", .school: "École", .university: "Université", .castle: "Château", .fortress: "Forteresse", .landmark: "Monument", .nationalMonument: "Monument", .campground: "Camping", .winery: "Vignoble", .brewery: "Brasserie", .distillery: "Distillerie", .nightlife: "Bar", .zoo: "Zoo", .aquarium: "Aquarium", .stadium: "Stade", .marina: "Port", .foodMarket: "Marché", .musicVenue: "Salle de concert", .airport: "Aéroport", .publicTransport: "Gare", .spa: "Spa", .amusementPark: "Parc d’attractions", .planetarium: "Planétarium", .swimming: "Piscine", .hiking: "Randonnée", .skiing: "Ski", .surfing: "Surf", .fitnessCenter: "Salle de sport"]
        return ["Adresse": (p.address?.fullAddress ?? "").replacingOccurrences(of: "\n", with: ", "), "Ville": near?.cityName ?? "", "Pays": near?.regionName ?? "", "Catégorie": p.pointOfInterestCategory.flatMap { kinds[$0] } ?? ""].filter { !$0.value.isEmpty }
    }
    /// Le plan autour d'un point, gardé comme image.
    static func map(_ point: CLLocationCoordinate2D, _ media: URL) async -> (file: String, aspect: Double)? {
        let o = MKMapSnapshotter.Options()
        o.region = MKCoordinateRegion(center: point, latitudinalMeters: 900, longitudinalMeters: 900); o.size = NSSize(width: 900, height: 780)
        o.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
        if let shot = try? await MKMapSnapshotter(options: o).start(), let cg = shot.image.cgImage(forProposedRect: nil, context: nil, hints: nil),
           let data = NSBitmapImageRep(cgImage: cg).representation(using: .jpeg, properties: [.compressionFactor: 0.88]), let name = try? Store.keep(data, "jpg", in: media) {
            return (name, 900 / 780.0)
        }
        return nil
    }

    /// Complète une fiche de livre pauvre par le catalogue.
    private static func polish(_ c: inout Card, _ media: URL) async {
        guard let hit = await Catalog.itunes("\(c.title) \(c.author)", "ebook", .book, limit: 3).first(where: { $0.title.folded.contains(c.title.folded.prefix(10)) }) else { return }
        if c.author.isEmpty || c.author.contains(", ") && c.author.contains(hit.author) { c.author = hit.author }
        if c.text.count < 120 { c.text = hit.text }
        for (k, v) in hit.facts where (c.facts[k] ?? "").isEmpty { c.facts[k] = v }
        let small = c.cover.isEmpty || Eye.thumbnail(media.appending(path: c.cover), 2000).map { $0.width < 380 } ?? true
        if small || c.aspect > 0.95, let art = await Catalog.picture(hit.art, media: media) { c.cover = art.file; c.aspect = art.aspect }
    }

    static func duration(_ iso: String) -> String? {
        guard let m = iso.matches("^P(?:\\d+D)?T?(?:(\\d+)H)?(?:(\\d+)M)?").first, iso.hasPrefix("P") else { return nil }
        let t = (Int(m[1]) ?? 0) * 60 + (Int(m[2]) ?? 0)
        return t == 0 ? nil : t < 60 ? "\(t) min" : t % 60 == 0 ? "\(t / 60) h" : "\(t / 60) h \(String(format: "%02d", t % 60))"
    }
}
