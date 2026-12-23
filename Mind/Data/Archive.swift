import Foundation

/// Sauvegarde lisible sans Mind, restauration, et reprise d'anciennes bibliothèques.
@MainActor
enum Archive {
    struct Pack: Codable { var version = 2; var cards: [Card]; var spaces: [Space]; var bodies: [String: Corpus]; var profile: Profile? }

    static func export(_ store: Store, to folder: URL) throws {
        let cards = store.cards.values.filter { !$0.example }
        var bodies: [String: Corpus] = [:]
        for c in cards { let b = store.body(c.id); if !b.isEmpty { bodies[c.id] = b } }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]; encoder.dateEncodingStrategy = .iso8601
        let media = folder.appending(path: "Media"), notes = folder.appending(path: "Notes")
        for f in [media, notes] { try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true) }
        let profile = store.db.pref("profile").flatMap { try? JSONDecoder().decode(Profile.self, from: Data($0.utf8)) }.flatMap { $0.exists ? $0 : nil }
        if let f = profile?.face, !f.isEmpty, !f.contains("/"), !FileManager.default.fileExists(atPath: media.appending(path: f).path) { try? FileManager.default.copyItem(at: store.file(f), to: media.appending(path: f)) }
        try encoder.encode(Pack(cards: cards, spaces: store.spaces, bodies: bodies, profile: profile)).write(to: folder.appending(path: "Mind.json"), options: .atomic)
        for c in cards {
            for f in c.files + (bodies[c.id]?.files ?? []) where !f.isEmpty && !f.contains("/") {
                let to = media.appending(path: f)
                if !FileManager.default.fileExists(atPath: to.path) { try? FileManager.default.copyItem(at: store.file(f), to: to) }
            }
            if c.kind == .note, c.deleted == nil {
                let safe = c.name.replacingOccurrences(of: "[/:\\\\]", with: "-", options: .regularExpression).prefix(70)
                try? c.text.write(to: notes.appending(path: "\(safe) \(c.id.prefix(4)).md"), atomically: true, encoding: .utf8)
            }
            // Un livre écrit ici sort aussi en clair, lisible sans Mind.
            if c.kind == .manuscript, c.deleted == nil, let b = bodies[c.id]?.book {
                let books = folder.appending(path: "Livres"), safe = c.name.replacingOccurrences(of: "[/:\\\\]", with: "-", options: .regularExpression).prefix(70)
                try? FileManager.default.createDirectory(at: books, withIntermediateDirectories: true)
                try? Binder.markdown(Edition(title: c.title, author: c.author, book: b)).write(to: books.appending(path: "\(safe) \(c.id.prefix(4)).md"), atomically: true, encoding: .utf8)
            }
        }
    }
    static func restore(_ store: Store, from folder: URL, greet: (Profile) -> Void = { _ in }) throws -> Int {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        var pack = try decoder.decode(Pack.self, from: Data(contentsOf: folder.appending(path: "Mind.json")))
        // Une carte effacée partout ne peut pas revenir sous le même nom : les autres Macs l'effaceraient aussitôt.
        let dead = Set(store.db.records().filter { $0.record.gone != nil }.map(\.record.id)), born = Dictionary(uniqueKeysWithValues: dead.map { ($0, UUID().uuidString) })
        for i in pack.cards.indices { let id = pack.cards[i].id; if let n = born[id] { pack.cards[i].id = n; pack.bodies[n] = pack.bodies.removeValue(forKey: id) }; pack.cards[i].links = pack.cards[i].links.map { born[$0] ?? $0 } }
        for i in pack.spaces.indices { pack.spaces[i].members = pack.spaces[i].members.map { born[$0] ?? $0 }; pack.spaces[i].excluded = pack.spaces[i].excluded.map { born[$0] ?? $0 } }
        let fresh = pack.cards.filter { UUID(uuidString: $0.id) != nil && store[$0.id] == nil }
        for c in fresh {
            for f in c.files + (pack.bodies[c.id]?.files ?? []) where !f.isEmpty && !f.contains("/") && !f.contains("..") {
                try? FileManager.default.copyItem(at: folder.appending(path: "Media/" + f), to: store.db.media.appending(path: f))
            }
        }
        store.save(fresh)
        for c in fresh { if let b = pack.bodies[c.id] { store.setBody(c.id, b) } }
        for s in pack.spaces where !store.spaces.contains(where: { $0.id == s.id }) { store.put(s) }
        if let p = pack.profile, p.exists {
            if !p.face.isEmpty, !p.face.contains("/"), !p.face.contains("..") { try? FileManager.default.copyItem(at: folder.appending(path: "Media/" + p.face), to: store.db.media.appending(path: p.face)) }
            greet(p)
        }
        return fresh.count
    }

    /// Favoris exportés par un navigateur, ou export CSV de mymind.
    static func harvest(_ keeper: Keeper, from file: URL) -> Int {
        guard let raw = try? String(contentsOf: file, encoding: .utf8) else { return 0 }
        var count = 0
        if file.pathExtension.lowercased() == "csv" {
            let rows = csv(raw)
            guard let head = rows.first?.map(\.folded) else { return 0 }
            func at(_ row: [String], _ names: String...) -> String { names.lazy.compactMap { head.firstIndex(of: $0) }.first.flatMap { $0 < row.count ? row[$0] : nil } ?? "" }
            for r in rows.dropFirst() {
                let tags = at(r, "tags").split { $0 == "," || $0 == ";" }.map { String($0).clean }
                if let url = at(r, "url", "source", "link").webURL { if keeper.keep(url: url, title: at(r, "title"), tags: tags, quiet: true) != nil { count += 1 }; continue }
                let text = at(r, "content", "text", "note", "body")
                guard !text.isEmpty else { continue }
                var c = Card(at(r, "type").folded.contains("quote") ? .quote : .note, at(r, "title")); c.text = text; c.tags = tags
                keeper.admit(c, nil, true); count += 1
            }
        } else {
            for m in raw.matches("<a\\s+[^>]*href=\"([^\"]+)\"[^>]*>(.*?)</a>") {
                guard let url = m[1].unescaped.webURL else { continue }
                keeper.tips[Identity.clean(url).absoluteString] = ["title": m[2].unescaped]
                if keeper.keep(url: url, quiet: true) != nil { count += 1 }
            }
        }
        return count
    }
    private static func csv(_ s: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = "", quoted = false
        var it = s.makeIterator(), next = it.next()
        while let ch = next {
            next = it.next()
            if quoted { if ch == "\"" { if next == "\"" { field.append(ch); next = it.next() } else { quoted = false } } else { field.append(ch) } }
            else if ch == "\"" { quoted = true }
            else if ch == "," { row.append(field); field = "" }
            else if ch.isNewline { row.append(field); if row.count > 1 { rows.append(row) }; row = []; field = "" }
            else { field.append(ch) }
        }
        row.append(field); if row.count > 1 { rows.append(row) }
        return rows
    }

    /// Reprend les cartes personnelles de Mind 1.x, sans toucher à l'ancienne base.
    static func migrate(_ store: Store) {
        let old = store.db.folder.appending(path: "Mind.sqlite")
        guard store.db.pref("migrated") == nil else { return }
        guard FileManager.default.fileExists(atPath: old.path) else { store.db.setPref("migrated", "1"); return }
        // On lit une copie : une base en journal continu refuse la lecture seule quand ses fichiers annexes manquent.
        let desk = FileManager.default.temporaryDirectory.appending(path: "mind-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: desk) }
        do {
            try FileManager.default.createDirectory(at: desk, withIntermediateDirectories: true)
            for end in ["", "-wal"] where FileManager.default.fileExists(atPath: old.path + end) { try FileManager.default.copyItem(atPath: old.path + end, toPath: desk.appending(path: "Mind.sqlite" + end).path) }
        } catch { return }
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3"); p.arguments = [desk.appending(path: "Mind.sqlite").path, "SELECT json_group_array(json(data)) FROM cards WHERE sample=0"]
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        // Rien n'est marqué comme repris tant que la lecture n'a pas réussi : on réessaiera au prochain lancement.
        guard p.terminationStatus == 0, !data.isEmpty else { return }
        store.db.setPref("migrated", "1")
        let kinds: [String: Kind] = ["webpage": .site, "movie": .film, "tv-series": .series, "tv-episode": .series, "music-album": .album, "music-recording": .song, "music-playlist": .playlist, "x-post": .post, "reel": .post, "substack-note": .post, "repository": .repo, "content": .code, "real-property": .product, "mail": .document, "ted-talk": .video]
        let cards = (try? JSONSerialization.jsonObject(with: data) as? [[String: Any]])?.map { d -> Card in
            let raw = d.string("kind")
            var c = Card(kinds[raw] ?? Kind(rawValue: raw) ?? .note, d.string("title"))
            c.id = d.string("id"); c.text = d.string("body"); c.url = d.string("source"); c.author = d.string("credit"); c.memo = d.string("memo"); c.tldr = d.string("summary")
            c.media = d.string("file"); c.cover = d.string("cover").isEmpty && c.kind.isPicture ? c.media : d.string("cover"); c.aspect = d["aspect"] as? Double ?? 1
            c.tags = d["tags"] as? [String] ?? []; c.colors = d["colors"] as? [String] ?? []; c.links = d["links"] as? [String] ?? []
            c.created = Date(timeIntervalSinceReferenceDate: d["created"] as? Double ?? 0); c.touched = Date(timeIntervalSinceReferenceDate: d["bumped"] as? Double ?? 0)
            c.done = d["done"] as? Bool ?? false; c.phase = .ready
            return c
        } ?? []
        store.save(cards)
    }
}
