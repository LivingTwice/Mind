import Foundation

/// Les morceaux entiers, tels que les maisons de disques les publient elles-mêmes sur YouTube.
/// Mind n'y cherche que des numéros. L'écoute passe par le lecteur officiel : rien n'est téléchargé.
enum Airwaves {
    struct Song: Sendable, Equatable { var id = "", title = "", by = "", length = 0.0 }

    /// Un album, dans l'ordre du disque. `count` départage les éditions quand on sait combien de morceaux on attend.
    static func album(_ title: String, _ artist: String, count: Int = 0) async -> [Song] {
        // Sans artiste ni liste pour vérifier, un titre seul mènerait au disque de quelqu'un d'autre.
        guard !title.clean.isEmpty, !artist.clean.isEmpty || count > 0 else { return [] }
        let found = rows(await ask("search", ["query": "\(artist) \(title)".clean, "params": "EgWKAQIYAWoKEAkQChAFEAMQBA%3D%3D"])).compactMap { r -> (list: String, fit: Int)? in
            guard let list = strings(r, "playlistId").first(where: { $0.hasPrefix("OLAK") }), kin(column(r, 1), artist), let fit = near(column(r, 0), title) else { return nil }
            return (list, fit)
        }
        var best: [Song] = []
        // La liste de lecture de l'album donne les morceaux du disque ; sa page, elle, mène souvent aux clips.
        for c in found.enumerated().sorted(by: { ($0.element.fit, $0.offset) < ($1.element.fit, $1.offset) }).prefix(count > 0 ? 3 : 1) {
            let songs = rows(await ask("browse", ["browseId": "VL" + c.element.list])).map(song)
            guard songs.contains(where: { !$0.id.isEmpty }) else { continue }
            if count == 0 || songs.count == count { return songs }
            if best.isEmpty || abs(songs.count - count) < abs(best.count - count) { best = songs }
        }
        return best
    }
    /// Un seul morceau, du plus ressemblant au moins ressemblant. Une durée connue écarte les versions de concert et les clips.
    static func song(_ title: String, _ artist: String, _ length: Double = 0) async -> [Song] {
        guard !title.clean.isEmpty, !artist.clean.isEmpty || length > 0 else { return [] }
        let found = rows(await ask("search", ["query": "\(artist) \(title)".clean, "params": "EgWKAQIIAWoKEAkQChAFEAMQBA%3D%3D"])).map { r -> Song in
            var s = song(r); let line = column(r, 1).components(separatedBy: " • ")
            s.by = line.first ?? ""; if s.length == 0 { s.length = seconds(line.last ?? "") }; return s
        }
        return found.enumerated().compactMap { i, s -> (Song, Double)? in
            guard !s.id.isEmpty, kin(s.by, artist), let fit = near(s.title, title) else { return nil }
            let gap = length > 0 && s.length > 0 ? abs(s.length - length) : 0
            return gap > (artist.clean.isEmpty ? 2 : 12) ? nil : (s, Double(fit) * 4 + gap + Double(i) * 0.1)
        }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// Pose sur une carte le numéro de ses morceaux entiers, et la liste des titres si elle lui manquait.
    static func dress(_ c: inout Card) async {
        guard c.kind == .album else {
            guard let s = await song(c.title, c.author, seconds(c.facts["Durée"] ?? "")).first else { return }
            c.lists["full"] = [s.id]; if (c.facts["Durée"] ?? "").isEmpty, s.length > 0 { c.facts["Durée"] = Catalog.clock(s.length) }
            return
        }
        let names = c.lists["tracks"] ?? [], songs = await album(c.title, c.author, count: names.count)
        guard !names.isEmpty else {
            guard !songs.isEmpty else { return }
            c.lists["tracks"] = songs.map(\.title); c.lists["lengths"] = songs.map { Catalog.clock($0.length) }; c.lists["full"] = songs.map(\.id); return
        }
        let lengths = (c.lists["lengths"] ?? []).map(seconds), by = c.author
        var full = align(names, lengths, songs), lost = full.indices.filter { full[$0].isEmpty }.prefix(24)[...]
        // Un titre absent du disque se cherche seul, quatre à la fois.
        await withTaskGroup(of: (Int, String).self) { g in
            func one() { guard let i = lost.popFirst() else { return }; let long = lengths.indices.contains(i) ? lengths[i] : 0; g.addTask { (i, await song(names[i], by, long).first?.id ?? "") } }
            for _ in 0..<4 { one() }
            for await (i, id) in g { full[i] = id; one() }
        }
        if full.contains(where: { !$0.isEmpty }) { c.lists["full"] = full }
    }
    /// Le numéro de chaque morceau d'une carte. Vide quand rien ne lui correspond : mieux vaut un extrait du bon que le mauvais en entier.
    static func align(_ names: [String], _ lengths: [Double], _ songs: [Song]) -> [String] {
        var left = songs.filter { !$0.id.isEmpty }
        return names.indices.map { i in
            let long = lengths.indices.contains(i) ? lengths[i] : 0
            let hits = left.compactMap { s -> (Song, Double)? in
                guard let fit = near(s.title, names[i]) else { return nil }
                let gap = long > 0 && s.length > 0 ? abs(s.length - long) : 0
                return gap > (fit == 0 ? 25 : 8) ? nil : (s, Double(fit) * 30 + gap)
            }
            // Même place et même durée : c'est lui, même si son titre est traduit ou écrit autrement.
            let twin = songs.count == names.count && long > 0 && abs(songs[i].length - long) <= 3 && !songs[i].id.isEmpty ? songs[i] : nil
            guard let s = hits.min(by: { $0.1 < $1.1 })?.0 ?? twin, let at = left.firstIndex(of: s) else { return "" }
            left.remove(at: at); return s.id
        }
    }

    /// « 4:05 », « 1:02:33 » ou « 1 h 02 » en secondes.
    static func seconds(_ clock: String) -> Double {
        if let m = clock.matches("^\\s*(\\d+)\\s*h\\s*(\\d+)").first { return (Double(m[1]) ?? 0) * 3600 + (Double(m[2]) ?? 0) * 60 }
        let parts = clock.clean.split(separator: ":").map { Double($0) }
        guard parts.count > 1, !parts.contains(where: { $0 == nil }) else { return 0 }
        return parts.reduce(0) { $0 * 60 + $1! }
    }

    // MARK: Ressemblance

    /// 0 : le même titre. 1 : le même, à l'édition près. 2 : l'un commence par l'autre. Rien : une autre œuvre.
    static func near(_ a: String, _ b: String) -> Int? {
        let x = key(a), y = key(b)
        guard !x.isEmpty, !y.isEmpty else { return a.clean == b.clean && !a.clean.isEmpty ? 0 : nil }
        if x == y { return 0 }
        let p = key(plain(a)), q = key(plain(b))
        guard !p.isEmpty, !q.isEmpty else { return nil }
        if p == q { return 1 }
        return p.hasPrefix(q + " ") || q.hasPrefix(p + " ") ? 2 : nil
    }
    private static func key(_ s: String) -> String { s.folded.replacingOccurrences(of: "&", with: " and ").replacingOccurrences(of: "'", with: "").words.joined(separator: " ") }
    /// Le titre sans ce que les magasins y ajoutent : « (feat. …) », « [Remastered] », « - 2011 Version ».
    private static func plain(_ s: String) -> String { s.replacingOccurrences(of: "\\s*[(\\[][^)\\]]*[)\\]]|\\s+-\\s+.*(remaster|version|mix|edition|single|ep|live|deluxe).*$|\\s+(feat\\.?|ft\\.?)\\s.*$", with: "", options: [.regularExpression, .caseInsensitive]) }
    /// L'artiste compte autant que le titre : une reprise n'est pas l'original.
    private static func kin(_ line: String, _ artist: String) -> Bool {
        let own = Set(artist.folded.words.filter { $0.count > 2 && !["the", "les", "and", "feat"].contains($0) }), who = Set(line.folded.words)
        return own.isEmpty ? artist.clean.isEmpty || line.folded.contains(artist.folded.clean) : !own.isDisjoint(with: who)
    }

    // MARK: Réponses

    private static func ask(_ door: String, _ what: [String: Any]) async -> Any? {
        let me: [String: Any] = ["client": ["clientName": "WEB_REMIX", "clientVersion": "1.20251210.03.00", "hl": "fr", "gl": "FR"]]
        // « SOCS=CAI » refuse les traceurs : c'est la réponse que YouTube attend en Europe.
        return await Net.ask("https://music.youtube.com/youtubei/v1/\(door)?prettyPrint=false", what.merging(["context": me]) { a, _ in a }, ["Origin": "https://music.youtube.com", "Cookie": "SOCS=CAI"])
    }
    private static func song(_ r: [String: Any]) -> Song {
        let ids = every(r, "watchEndpoint").compactMap { ($0 as? [String: Any])?["videoId"] as? String }
        let time = (r["fixedColumns"] as? [Any] ?? []).map(said).first { !$0.isEmpty } ?? ""
        return Song(id: ids.first ?? "", title: column(r, 0), by: column(r, 1), length: seconds(time))
    }
    private static func rows(_ v: Any?) -> [[String: Any]] { every(v, "musicResponsiveListItemRenderer").compactMap { $0 as? [String: Any] } }
    private static func column(_ r: [String: Any], _ i: Int) -> String { let c = r["flexColumns"] as? [Any] ?? []; return c.indices.contains(i) ? said(c[i]) : "" }
    private static func said(_ v: Any) -> String { every(v, "runs").first.flatMap { $0 as? [[String: Any]] }?.map { $0["text"] as? String ?? "" }.joined().replacingOccurrences(of: "\u{a0}", with: " ") ?? "" }
    private static func strings(_ v: Any, _ name: String) -> [String] { every(v, name).compactMap { $0 as? String } }
    /// Tout ce qui porte ce nom, à n'importe quelle profondeur : la forme des réponses change plus souvent que leurs mots.
    private static func every(_ v: Any?, _ name: String) -> [Any] {
        if let d = v as? [String: Any] { return (d[name].map { [$0] } ?? []) + d.sorted { $0.key < $1.key }.filter { $0.key != name }.flatMap { every($0.value, name) } }
        return (v as? [Any])?.flatMap { every($0, name) } ?? []
    }
}
