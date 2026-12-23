import AppKit
import ImageIO

/// Une trouvaille du dehors : une image, un livre, un film, un disque, un lieu. Rien n'en est gardé tant qu'on ne le demande pas.
struct Echo: Identifiable, Equatable, @unchecked Sendable {
    var listing: Listing
    /// L'adresse d'une petite version, puis l'image elle-même une fois reçue.
    var thumb = "", maker = "", source = "", licence = "", near = 0.0
    var image: CGImage?
    var id: String { listing.url.isEmpty ? listing.art : listing.url }
    var aspect: Double { image.map { Double($0.width) / Double(max(1, $0.height)) } ?? 1 }
    static func == (a: Echo, b: Echo) -> Bool { a.id == b.id && a.near == b.near }
}

/// Ce qui ressemble à une carte, hors de ta mémoire. Seuls quelques mots partent, jamais l'image : la ressemblance se juge ici, sur le Mac.
enum Echoes {
    struct Seed: Sendable { var cards: [Card], looks: [Look] = [] }

    /// Vrai quand il y a de quoi chercher. Ce que tu écris ne sert jamais de question.
    static func able(_ c: Card) -> Bool {
        switch c.kind {
        case .image, .screenshot, .palette: return true
        case .book, .film, .series: return !c.title.isEmpty
        case .album, .song: return !c.author.isEmpty
        case .podcast, .article, .recipe, .site, .video: return !c.mindTags.isEmpty
        case .place: return Double(c.facts["lat"] ?? "") != nil && Double(c.facts["lon"] ?? "") != nil
        default: return false
        }
    }
    static func like(_ seed: Seed, pictures: Bool = false) async -> [Echo] {
        guard let me = seed.cards.first else { return [] }
        if pictures || [.image, .screenshot, .palette].contains(me.kind) { return await images(seed) }
        let found: [Echo] = switch me.kind {
        case .film, .series: await screens(me)
        case .book: await books(me)
        case .album, .song: await music(me)
        case .podcast: await podcasts(me)
        case .place: await around(me)
        default: await further(me)
        }
        let own = me.title.folded.words.joined(), kept = once(found).filter { $0.listing.title.folded.words.joined() != own }
        return Array(await seen(Array(kept.prefix(18))).prefix(12))
    }

    // MARK: Images

    /// Les mots simples qui décrivent ces images, du plus parlant au moins parlant. Ceux de la première comptent double.
    static func words(_ cards: [Card]) -> [String] {
        var tally: [String: Double] = [:]
        for (i, c) in cards.enumerated() {
            let ids = c.objects, said = ids.contains("chiaroscuro") && ids.contains { $0.contains("person") || $0.contains("people") } ? ["silhouette", "backlight"] : Glossary.query(ids)
            for (j, w) in said.prefix(6).enumerated() { tally[w, default: 0] += (i == 0 ? 2 : 1) / Double(j + 2) }
        }
        let out = tally.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
        // Rien de reconnaissable : il reste les couleurs.
        return out.isEmpty ? [hue(cards.first?.colors.first ?? ""), "abstract"].filter { !$0.isEmpty } : Array(out.prefix(4))
    }
    private static func hue(_ hex: String) -> String {
        guard !hex.isEmpty else { return "" }; let p = Lab(hex: hex)
        if p.chroma < 0.03 { return p.l < 0.3 ? "black" : p.l > 0.85 ? "white" : "grey" }
        let turn = (p.hue * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        return [(15, "pink"), (45, "red"), (75, "orange"), (112, "yellow"), (165, "green"), (215, "turquoise"), (280, "blue"), (325, "purple")].first { turn < $0.0 }?.1 ?? "pink"
    }
    private static func images(_ seed: Seed) async -> [Echo] {
        let w = words(seed.cards); guard let head = w.first else { return [] }
        let first = w.prefix(2).joined(separator: " "), asks = [first] + (w.count > 2 ? [head + " " + w[2]] : []) + (w.count > 1 ? [head] : [])
        let beast = Glossary.wild(Array(seed.cards[0].objects.prefix(2)))
        async let a = hurry(4.5) { await commons(asks) }, b = hurry(5) { await met(first) }, c = hurry(5) { await cleveland(first) }, d = hurry(5) { await openverse(first) }
        async let e = hurry(6) { await flickr(asks) }, f = hurry(5) { await victoria(first) }, g = hurry(6) { if let beast { await nature(beast) } else { [] } }
        let all = await [e, a, g, d, f, b, c]
        // Chacun à son tour, pour qu'aucun fonds n'occupe toute la place.
        var mixed: [Echo] = [], crowd: [String: Int] = [:]
        for i in 0..<(all.map(\.count).max() ?? 0) { for l in all where i < min(l.count, l.first?.source == "Wikimedia Commons" ? 24 : 40) { mixed.append(l[i]) } }
        mixed = once(mixed).filter { e in guard !e.maker.isEmpty else { return true }; crowd[e.maker, default: 0] += 1; return crowd[e.maker]! <= 3 }
        let got = await seen(Array(mixed.prefix(90))); guard !seed.looks.isEmpty else { return Array(got.prefix(24)) }
        let looks = seed.looks, judged = await each(got, wide: got.count, within: 9) { e in
            guard let l = await gaze(e) else { return nil }
            var e = e; let rest = looks.dropFirst().map { $0.near(l, .all) }
            e.near = looks[0].near(l, .all) * (rest.isEmpty ? 1 : 0.65) + (rest.isEmpty ? 0 : rest.reduce(0, +) / Double(rest.count) * 0.35); return e
        }.sorted { ($0.near, $0.id) > ($1.near, $1.id) }
        let floor = (judged.first?.near ?? 0) * 0.5
        return Array(judged.prefix { $0.near >= floor }.prefix(28))
    }
    /// Vision attend sur le fil qui l'appelle : trop d'images à la fois, et plus personne n'avance. Une petite file à part, donc.
    private static let eyes: OperationQueue = { let q = OperationQueue(); q.maxConcurrentOperationCount = 4; q.qualityOfService = .userInitiated; return q }()
    private static func gaze(_ e: Echo) async -> Look? {
        guard let i = e.image else { return nil }
        return await withCheckedContinuation { done in eyes.addOperation { var l = Look(); (l.hues, l.mood) = Look.glance(i); l.print = Look.gaze(i); done.resume(returning: l) } }
    }
    /// Wikimedia Commons : d'abord les photos que ses lecteurs ont distinguées, puis les autres.
    private static func commons(_ asks: [String]) async -> [Echo] {
        var out: [Echo] = []
        for q in [asks[0] + " haswbstatement:P6731=Q63348049|P6731=Q63348069", asks[0]] where out.count < 12 && !Task.isCancelled {
            out += await wiki("commons.wikimedia.org", ["generator": "search", "gsrsearch": q + " filetype:bitmap", "gsrnamespace": "6", "gsrlimit": "24", "prop": "imageinfo", "iiprop": "url|size|extmetadata", "iiextmetadatafilter": "Artist|LicenseShortName", "iiurlwidth": "500"]).compactMap { p in
                guard let i = (p["imageinfo"] as? [[String: Any]])?.first, let wide = i["width"] as? Double, let tall = i["height"] as? Double, wide >= 500, wide / max(1, tall) < 2.6, !i.string("thumburl").isEmpty else { return nil }
                let more = i["extmetadata"] as? [String: [String: Any]] ?? [:], small = i.string("thumburl")
                var l = Listing(kind: .image); l.title = p.string("title").replacingOccurrences(of: "^[^:]+:|\\.[a-zA-Z]+$", with: "", options: .regularExpression).replacingOccurrences(of: "_", with: " ").clean
                l.art = wide > 1920 ? small.replacingOccurrences(of: "/500px-", with: "/1920px-") : i.string("url"); l.url = i.string("descriptionurl")
                return Echo(listing: l, thumb: small, maker: plain(more["Artist"]?.string("value") ?? "").clipped(60), source: "Wikimedia Commons", licence: more["LicenseShortName"]?.string("value") ?? "")
            }
        }
        return out
    }
    /// Le flux public de Flickr : les dernières photos qui portent ces mots.
    private static func flickr(_ asks: [String]) async -> [Echo] {
        var out: [Echo] = []
        for q in asks {
            // « hot air balloon » s'écrit d'un seul tenant dans un tag ; deux sujets se séparent d'une virgule.
            let raw = await Net.json(Net.query("https://www.flickr.com/services/feeds/photos_public.gne", ["format": "json", "nojsoncallback": "1", "tagmode": "all", "tags": q.replacingOccurrences(of: " ", with: ",")])) as? [String: Any]
            out += (raw?["items"] as? [[String: Any]] ?? []).compactMap { i in
                guard let m = (i["media"] as? [String: Any])?.string("m"), m.hasSuffix("_m.jpg") else { return nil }
                var l = Listing(kind: .image); l.title = i.string("title").clean; l.url = i.string("link"); l.art = m.replacingOccurrences(of: "_m.jpg", with: "_b.jpg")
                return Echo(listing: l, thumb: m.replacingOccurrences(of: "_m.jpg", with: "_z.jpg"), maker: i.string("author").first("\\(\"(.+)\"\\)") ?? "", source: "Flickr")
            }
        }
        return out
    }
    /// Le Victoria and Albert Museum : affiches, tissus, photographies, dessins.
    private static func victoria(_ q: String) async -> [Echo] {
        let raw = await Net.json(Net.query("https://api.vam.ac.uk/v2/objects/search", ["q": q, "images_exist": "1", "page_size": "16"])) as? [String: Any]
        return (raw?["records"] as? [[String: Any]] ?? []).compactMap { r in
            guard let base = (r["_images"] as? [String: Any])?.string("_iiif_image_base_url"), !base.isEmpty else { return nil }
            var l = Listing(kind: .image); l.title = r.string("_primaryTitle").isEmpty ? r.string("objectType") : r.string("_primaryTitle"); l.url = "https://collections.vam.ac.uk/item/\(r.string("systemNumber"))/"
            l.author = (r["_primaryMaker"] as? [String: Any])?.string("name").components(separatedBy: ", ").reversed().joined(separator: " ") ?? ""; l.art = base + "full/!1600,1600/0/default.jpg"; l.facts = ["Année": r.string("_primaryDate")]
            return Echo(listing: l, thumb: base + "full/!500,500/0/default.jpg", maker: l.author, source: "V&A")
        }
    }
    /// iNaturalist : les bêtes et les plantes, photographiées dehors par ceux qui les ont vues.
    private static func nature(_ q: String) async -> [Echo] {
        let raw = await Net.json(Net.query("https://api.inaturalist.org/v1/observations", ["q": q, "photos": "true", "quality_grade": "research", "order_by": "votes", "per_page": "16"])) as? [String: Any]
        return (raw?["results"] as? [[String: Any]] ?? []).compactMap { r in
            guard let p = (r["photos"] as? [[String: Any]])?.first, p.string("url").contains("/square.") else { return nil }
            var l = Listing(kind: .image); l.title = r.string("species_guess"); l.url = r.string("uri"); l.art = p.string("url").replacingOccurrences(of: "/square.", with: "/large."); let code = p.string("license_code")
            return Echo(listing: l, thumb: p.string("url").replacingOccurrences(of: "/square.", with: "/medium."), maker: (r["user"] as? [String: Any]).map { $0.string("name").isEmpty ? $0.string("login") : $0.string("name") } ?? "", source: "iNaturalist", licence: code.isEmpty ? "" : code.uppercased().replacingOccurrences(of: "CC-", with: "CC "))
        }
    }
    private static func met(_ q: String) async -> [Echo] {
        let base = "https://collectionapi.metmuseum.org/public/collection"
        let ids = ((await Net.json(Net.query("\(base)/v1.1/search", ["q": q, "hasImages": "true", "isPublicDomain": "true"])) as? [String: Any])?["objectIDs"] as? [Int]) ?? []
        return await each(Array(ids.prefix(10))) { id in
            guard let o = await Net.json("\(base)/v1/objects/\(id)") as? [String: Any], o["isPublicDomain"] as? Bool == true, !o.string("primaryImageSmall").isEmpty else { return nil }
            var l = Listing(kind: .image); l.title = o.string("title"); l.author = o.string("artistDisplayName"); l.art = o.string("primaryImage"); l.url = o.string("objectURL"); l.facts = ["Année": o.string("objectDate")]
            return Echo(listing: l, thumb: o.string("primaryImageSmall"), maker: l.author, source: "The Met", licence: "Domaine public")
        }
    }
    private static func cleveland(_ q: String) async -> [Echo] {
        let raw = await Net.json(Net.query("https://openaccess-api.clevelandart.org/api/artworks/", ["q": q, "has_image": "1", "cc0": "1", "limit": "10", "fields": "id,title,creators,creation_date,images,url"])) as? [String: Any]
        return (raw?["data"] as? [[String: Any]] ?? []).compactMap { d in
            guard let i = d["images"] as? [String: [String: Any]], let web = i["web"]?.string("url"), !web.isEmpty else { return nil }
            var l = Listing(kind: .image); l.title = d.string("title"); l.url = d.string("url"); l.art = i["print"]?.string("url") ?? web; l.facts = ["Année": d.string("creation_date")]
            l.author = (d["creators"] as? [[String: Any]])?.first?.string("description").components(separatedBy: " (")[0] ?? ""
            return Echo(listing: l, thumb: web, maker: l.author, source: "Cleveland Museum of Art", licence: "Domaine public")
        }
    }
    /// Openverse n'accorde que quelques recherches par jour : une seule question, et tant pis s'il se tait.
    private static func openverse(_ q: String) async -> [Echo] {
        let raw = await Net.json(Net.query("https://api.openverse.org/v1/images/", ["q": q, "page_size": "20"])) as? [String: Any]
        return (raw?["results"] as? [[String: Any]] ?? []).filter { $0["mature"] as? Bool != true }.map { r in
            var l = Listing(kind: .image); l.title = r.string("title"); l.art = r.string("url"); l.url = r.string("foreign_landing_url")
            let code = r.string("license"), free = ["cc0", "pdm"].contains(code)
            return Echo(listing: l, thumb: l.art.contains("staticflickr.com") ? l.art.replacingOccurrences(of: "(_[a-z])?\\.jpg$", with: "_n.jpg", options: .regularExpression) : r.string("thumbnail"), maker: r.string("creator"), source: "Openverse", licence: free ? "Domaine public" : "CC \(code.uppercased()) \(r.string("license_version"))")
        }
    }

    // MARK: Œuvres

    /// Les pages que Wikipédia juge proches de celle-ci, parmi les œuvres du même genre.
    private static func kindred(_ me: Card, _ box: String) async -> [(name: String, about: String)] {
        let only = "hastemplate:\"\(box)\"", name = head(me.title), site = "fr.wikipedia.org"
        func ask(_ q: String, _ n: Int) async -> [(String, String)] { await wiki(site, ["generator": "search", "gsrsearch": q + " " + only, "gsrlimit": "\(n)", "prop": "description"]).map { ($0.string("title"), $0.string("description")) } }
        var out: [(String, String)] = []
        let near = await ask("intitle:\"\(name)\"", 6).filter { bare($0.0).folded.words == name.folded.words || head($0.0).folded.words == name.folded.words }, who = Set(me.author.folded.words.filter { $0.count > 3 })
        // Deux œuvres peuvent porter le même titre : l'auteur ou l'année départage.
        if let page = near.first(where: { !who.isDisjoint(with: $0.1.folded.words) || !(me.facts["Année"] ?? "").isEmpty && "\($0.0) \($0.1)".contains(me.facts["Année"]!.prefix(4)) }) ?? near.first { out = await ask("morelikethis:\"\(page.0)\"", 14).filter { $0.0 != page.0 } }
        // L'œuvre n'a pas sa page : celle de son auteur dit déjà de quoi il parle.
        let maker = me.author.components(separatedBy: CharacterSet(charactersIn: ",&;("))[0].clean.replacingOccurrences(of: "\"", with: "")
        if out.count < 5, maker.count > 4 { out += await ask("morelikethis:\"\(maker)\"", 14) }
        let themes = topics(me)
        if out.count < 5, !themes.isEmpty { out += await ask(themes.prefix(2).joined(separator: " "), 10); if out.count < 5 { out += await ask(themes[0], 10) } }
        var once = Set<String>(); return out.filter { once.insert($0.0).inserted }.map { (bare($0.0), $0.0.contains("(") && $0.1.isEmpty ? $0.0 : $0.1) }
    }
    private static func screens(_ me: Card) async -> [Echo] {
        await each(Array(await kindred(me, me.kind == .film ? "Infobox Cinéma (film)" : "Infobox Série télévisée").prefix(14))) { w in
            let hits = await Catalog.films(w.name).filter { $0.kind == me.kind && !$0.art.isEmpty }, year = Int(w.about.first("((?:19|20)\\d\\d)") ?? "")
            guard var l = hits.first(where: { h in year.map { abs((Int(h.facts["Année"]?.prefix(4) ?? "") ?? 0) - $0) < 2 } ?? false }) ?? hits.first(where: { $0.title.folded.words == w.name.folded.words }) else { return nil }
            l.title = w.name; l.detail = w.about; return Echo(listing: l, thumb: Cover.small(l.art), source: "Wikipédia et IMDb")
        }
    }
    private static func books(_ me: Card) async -> [Echo] {
        let themes = topics(me)
        async let a = hurry(18) { await each(Array(await kindred(me, "Infobox Livre").prefix(12)), within: 6) { w -> Echo? in
            // « livre de Jared Diamond » : un autre livre du même titre n'est pas celui-là.
            let key = head(w.name).folded.words, who = Set(w.about.words.filter { $0.count > 2 && $0.first?.isUppercase == true }.map(\.folded))
            func fit(_ l: Listing) -> Bool { !l.art.isEmpty && head(l.title).folded.words == key && (who.isEmpty || !who.isDisjoint(with: l.author.folded.words)) }
            var hit = await Catalog.itunes(w.name, "ebook", .book, limit: 6).first(where: fit); if hit == nil { hit = await Catalog.library(w.name).first(where: fit) }
            guard var l = hit else { return nil }; l.title = w.name; l.detail = w.about
            return Echo(listing: l, thumb: Cover.small(l.art), source: hit?.url.contains("apple") == true ? "Apple Books" : "Open Library")
        } }
        async let b = hurry(7) { themes.isEmpty ? [] : await Catalog.itunes(themes.prefix(2).joined(separator: " "), "ebook", .book, limit: 14).filter { !$0.art.isEmpty }.map { Echo(listing: $0, thumb: Cover.small($0.art), source: "Apple Books") } }
        let (near, shelf) = await (a, b); var crowd: [String: Int] = [:]
        return (near + shelf).filter { crowd[$0.listing.author.folded, default: 0] += 1; return $0.listing.author.isEmpty || crowd[$0.listing.author.folded]! <= 2 }
    }
    /// Deezer sait qui s'écoute avec qui.
    private static func music(_ me: Card) async -> [Echo] {
        let name = me.author.components(separatedBy: CharacterSet(charactersIn: ",&;("))[0].replacingOccurrences(of: " (feat|ft)\\.? .*$", with: "", options: [.regularExpression, .caseInsensitive]).clean
        let hits = ((await Net.json(Net.query("https://api.deezer.com/search/artist", ["q": name, "limit": "5"])) as? [String: Any])?["data"] as? [[String: Any]]) ?? []
        guard let who = hits.first(where: { $0.string("name").folded.words == name.folded.words }) else { return [] }
        let radio = ((await Net.json("https://api.deezer.com/artist/\(who.string("id"))/radio?limit=40") as? [String: Any])?["data"] as? [[String: Any]]) ?? []
        var met: Set = [name.folded]
        return radio.compactMap { t in
            let artist = (t["artist"] as? [String: Any])?.string("name") ?? "", disc = t["album"] as? [String: Any] ?? [:], art = disc.string("cover_xl")
            guard !artist.isEmpty, !art.isEmpty, met.insert(artist.folded).inserted else { return nil }
            var l = Listing(kind: me.kind); l.author = artist; l.art = art
            l.title = (me.kind == .song ? t.string("title_short") : disc.string("title")).replacingOccurrences(of: "\\s*[\\(\\[][^)\\]]*(?:[Rr]emaster|[Ee]dition|[Vv]ersion|[Dd]eluxe)[^)\\]]*[\\)\\]]", with: "", options: .regularExpression).clean
            l.url = me.kind == .song ? t.string("link") : "https://www.deezer.com/album/\(disc.string("id"))"; l.detail = artist
            return l.title.isEmpty ? nil : Echo(listing: l, thumb: disc.string("cover_medium"), source: "Deezer")
        }
    }
    private static func podcasts(_ me: Card) async -> [Echo] {
        await Catalog.itunes(topics(me).prefix(2).joined(separator: " "), "podcast", .podcast, limit: 16).filter { !$0.art.isEmpty }.map { Echo(listing: $0, thumb: Cover.small($0.art), source: "Apple Podcasts") }
    }
    /// Les lieux que l'on peut voir à pied ou presque.
    private static func around(_ me: Card) async -> [Echo] {
        await wiki("fr.wikipedia.org", ["generator": "geosearch", "ggscoord": "\(me.facts["lat"] ?? "")|\(me.facts["lon"] ?? "")", "ggsradius": "8000", "ggslimit": "40", "prop": "pageimages|description|coordinates|info", "piprop": "thumbnail|original", "pithumbsize": "500", "pilimit": "40", "colimit": "40", "inprop": "url"]).compactMap { p in
            let about = p.string("description"), small = (p["thumbnail"] as? [String: Any])?.string("source") ?? "", name = bare(p.string("title"))
            guard !small.isEmpty, !small.lowercased().contains(".svg"), about.folded.range(of: "canton|circonscription|commune|arrondissement|station|ligne|ancien|bataille|entreprise|arret|quartier", options: .regularExpression) == nil, let at = (p["coordinates"] as? [[String: Any]])?.first else { return nil }
            var l = Listing(kind: .place); l.title = name; l.detail = about; l.text = about; l.url = p.string("fullurl"); l.art = (p["original"] as? [String: Any])?.string("source") ?? small
            l.facts = ["lat": at.string("lat"), "lon": at.string("lon")]; return Echo(listing: l, thumb: small, source: "Wikipédia")
        }
    }
    /// Pour un article ou une recette : des livres et des pages sur le même sujet.
    private static func further(_ me: Card) async -> [Echo] {
        let q = topics(me).prefix(2).joined(separator: " ")
        async let a = hurry(7) { await wiki("fr.wikipedia.org", ["generator": "search", "gsrsearch": q, "gsrlimit": "10", "prop": "pageimages|description|info", "piprop": "thumbnail", "pithumbsize": "500", "inprop": "url"]).compactMap { p -> Echo? in
            let small = (p["thumbnail"] as? [String: Any])?.string("source") ?? ""; guard !small.isEmpty else { return nil }
            var l = Listing(kind: .article); l.title = p.string("title"); l.detail = p.string("description"); l.url = p.string("fullurl"); l.art = small
            return Echo(listing: l, thumb: small, source: "Wikipédia")
        } }, b = hurry(7) { await Catalog.itunes(q, "ebook", .book, limit: 8).filter { !$0.art.isEmpty }.map { Echo(listing: $0, thumb: Cover.small($0.art), source: "Apple Books") } }
        let (pages, books) = await (a, b); return Array(pages.prefix(6)) + books.prefix(6)
    }

    // MARK: Outils

    private static func topics(_ c: Card) -> [String] { let own = Set((c.title + " " + c.author).folded.words); return c.mindTags.filter { t in t.folded != c.kind.label.folded && !["roman", "essai", "cinéma", "musique"].contains(t) && !t.folded.words.allSatisfy(own.contains) } + (c.lists["genres"] ?? []) }
    private static func head(_ s: String) -> String { let h = s.components(separatedBy: CharacterSet(charactersIn: ":(—–"))[0].replacingOccurrences(of: "\"", with: "").clean; return h.isEmpty ? s : h }
    private static func bare(_ s: String) -> String { s.components(separatedBy: " (")[0] }
    private static func plain(_ s: String) -> String { s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression).unescaped.clean }
    private static func once(_ l: [Echo]) -> [Echo] { var a = Set<String>(), b = Set<String>(); return l.filter { a.insert($0.id).inserted && ($0.listing.kind == .image || b.insert($0.listing.title.folded.words.joined()).inserted) } }
    /// Wikimedia accepte quelques questions à la suite, puis demande une pause : on la respecte, si elle est courte.
    private static func wiki(_ site: String, _ what: [String: String]) async -> [[String: Any]] {
        for turn in 0..<3 {
            if turn > 0 { let rest = await Net.pause; guard rest < 10 else { return [] }; try? await Task.sleep(for: .seconds(max(rest + 0.3, 0.9 * Double(turn)))) }
            guard !Task.isCancelled else { return [] }
            guard let raw = await Net.json(Net.query("https://\(site)/w/api.php", ["action": "query", "format": "json"].merging(what) { $1 })) as? [String: Any], raw["error"] == nil else { continue }
            return ((raw["query"] as? [String: Any])?["pages"] as? [String: [String: Any]] ?? [:]).values.sorted { ($0["index"] as? Int ?? 99) < ($1["index"] as? Int ?? 99) }
        }
        return []
    }
    /// Rend ce qui est arrivé à temps : une source lente ne retient pas les autres.
    private static func hurry(_ seconds: Double, _ work: @escaping @Sendable () async -> [Echo]) async -> [Echo] {
        let (stream, out) = AsyncStream<[Echo]>.makeStream()
        let a = Task { out.yield(await work()); out.finish() }, b = Task { try? await Task.sleep(for: .seconds(seconds)); out.finish() }
        defer { a.cancel(); b.cancel() }
        for await found in stream { return found }
        return []
    }
    /// La même question pour chacun, quelques-uns à la fois, dans l'ordre d'origine. Au bout du temps donné, ce qui est arrivé suffit.
    private static func each<T: Sendable>(_ list: [T], wide: Int = 6, within seconds: Double = 8, _ work: @escaping @Sendable (T) async -> Echo?) async -> [Echo] {
        let (stream, out) = AsyncStream<(Int, Echo)>.makeStream()
        let job = Task {
            await withTaskGroup(of: Void.self) { g in
                var next = 0
                func more() { guard next < list.count, !Task.isCancelled else { return }; let i = next, x = list[i]; next += 1; g.addTask { if let e = await work(x) { out.yield((i, e)) } } }
                for _ in 0..<wide { more() }
                for await _ in g { more() }
            }
            out.finish()
        }, bell = Task { try? await Task.sleep(for: .seconds(seconds)); out.finish() }
        defer { job.cancel(); bell.cancel() }
        var got: [(Int, Echo)] = []; for await e in stream { got.append(e) }
        return got.sorted { $0.0 < $1.0 }.map(\.1)
    }
    /// Reçoit les vignettes. Une adresse muette ne laisse pas de case vide.
    private static func seen(_ list: [Echo]) async -> [Echo] {
        let load: @Sendable (Echo) async -> Echo? = { e in
            guard let u = URL(string: e.thumb), ["http", "https"].contains(u.scheme ?? "") else { return nil }
            var r = URLRequest(url: u), e = e; r.timeoutInterval = 6; r.setValue(Net.name, forHTTPHeaderField: "User-Agent")
            guard let (d, a) = try? await Net.session.data(for: r), (a as? HTTPURLResponse)?.statusCode == 200, let s = CGImageSourceCreateWithData(d as CFData, nil),
                  let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 520] as CFDictionary), i.width > 40, i.height > 40 else { return nil }
            e.image = i; return e
        }
        // Wikimedia demande qu'on ne la presse pas.
        let slow = list.filter { $0.thumb.contains("wikimedia.org") }, fast = list.filter { !$0.thumb.contains("wikimedia.org") }
        async let a = each(slow, wide: 3, within: 5, load), b = each(fast, wide: 8, within: 5, load)
        let got = Dictionary((await a + b).map { ($0.id, $0) }) { x, _ in x }; return list.compactMap { got[$0.id] }
    }
}
