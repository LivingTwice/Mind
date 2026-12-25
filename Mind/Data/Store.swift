import SwiftUI
import Observation
import Accelerate

/// L'esprit : toutes les cartes légères en mémoire, SQLite derrière. Les corps longs se chargent à la demande.
@MainActor @Observable
final class Store {
    private(set) var cards: [String: Card] = [:]
    private(set) var spaces: [Space] = []
    /// Change à chaque écriture, pour que les vues sachent quand recalculer.
    private(set) var revision = 0
    /// Ce qui vient de changer ici, pour qui veut le partager.
    enum Change { case cards(Set<String>), body(String), gone([String: Set<String>]), spaces, dropped(String), settings }
    @ObservationIgnored var onChange: (Change) -> Void = { _ in }
    /// Cartes en cours d'analyse, entourées d'un halo dans la grille.
    var thinking: Set<String> = []

    @ObservationIgnored let db: Database
    @ObservationIgnored fileprivate let disk = DispatchQueue(label: "mind.disk", qos: .userInitiated)
    @ObservationIgnored private(set) var prints: [String: [Float]] = [:]

    nonisolated static var home: URL {
        if let custom = ProcessInfo.processInfo.environment["MIND_LIBRARY"] { return URL(fileURLWithPath: custom, isDirectory: true) }
        return URL.applicationSupportDirectory.appending(path: "Mind", directoryHint: .isDirectory)
    }

    init(folder: URL = Store.home) throws {
        db = try Database(folder: folder)
        for c in try db.allCards() { cards[c.id] = c }
        spaces = (db.pref("spaces")?.data(using: .utf8)).flatMap { try? JSONDecoder().decode([Space].self, from: $0) } ?? []
        prints = db.prints()
        recollect()
    }

    // MARK: Lecture

    subscript(id: String) -> Card? { cards[id] }
    var alive: [Card] { cards.values.filter { $0.deleted == nil } }
    var pinned: [Card] { alive.filter { $0.pinned != nil && !$0.hidden }.sorted { $0.pinned! < $1.pinned! } }
    var hasExamples: Bool { cards.values.contains { $0.example && $0.deleted == nil } }
    func body(_ id: String) -> Corpus { db.body(id) }
    /// Un livre entier pèse plusieurs mégaoctets : on le lit hors du fil principal.
    func fetch(_ id: String) async -> Corpus { await Task.detached(priority: .userInitiated) { [db] in db.body(id) }.value }
    func file(_ name: String) -> URL { Store.locate(name, db.media) }
    nonisolated static func locate(_ name: String, _ media: URL) -> URL {
        if name.hasPrefix("sample:") { return Bundle.main.bundleURL.appending(path: "Contents/Resources/" + name.dropFirst(7)) }
        return media.appending(path: name)
    }

    /// Nombre de cartes visibles par type, du plus fourni au moins fourni.
    var stacks: [(kind: Kind, cards: [Card])] {
        Dictionary(grouping: alive.filter { !$0.hidden }, by: \.kind)
            .map { ($0.key, $0.value.sorted { $0.touched > $1.touched }) }
            .sorted { $0.1.count == $1.1.count ? $0.0.label < $1.0.label : $0.1.count > $1.1.count }
    }
    var tagCounts: [(tag: String, count: Int)] {
        // L'orthographe la plus employée l'emporte. À égalité l'ordre alphabétique, pour que la liste ne change jamais d'un affichage à l'autre.
        var forms: [String: [String: Int]] = [:]
        for c in alive where !c.hidden { for t in c.allTags { forms[t.folded, default: [:]][t, default: 0] += 1 } }
        return forms.values.map { f in (tag: f.max { ($0.value, $1.key) < ($1.value, $0.key) }!.key, count: f.values.reduce(0, +)) }
            .sorted { $0.count == $1.count ? $0.tag.localizedStandardCompare($1.tag) == .orderedAscending : $0.count > $1.count }
    }
    func backlinks(_ id: String) -> [Card] { alive.filter { $0.links.contains(id) || $0.text.contains(id) } }

    // MARK: Recherche

    /// Les moments à revisiter, du plus proche au plus lointain.
    var moments: [Token] {
        let dates = alive.filter { !$0.hidden }.map(\.created)
        let here = Calendar.current.component(.year, from: Date())
        return (["aujourdhui", "hier", "semaine-1", "mois-1", "ete-\(here)", "annee-1", "\(here - 2)"]).compactMap(Query.date).filter { t in Query.interval(t.value).map { s in dates.contains(where: s.contains) } ?? false }
    }

    /// Ce que la barre a compris et trouvé. `told` : les cartes qui en parlent seulement.
    struct Finding { var cards: [Card] = [], told: [String] = [], ask = Recall.Ask(), start = false, readings: [Token] = [], among: Set<String> = []; /** La période où l'on cherche, dite dans la phrase. */ var when: Token? }
    /// Une carte qui parle de ce que l'on cherche, et le passage qui le prouve.
    struct Mention: Identifiable, Equatable { var card: Card, excerpt: Recall.Excerpt, pages: Bool; var id: String { card.id } }

    func search(_ query: Query, in space: Space? = nil) -> [Card] { seek(query, in: space).cards }

    /// `typing` : le dernier mot peut n'être qu'un début.
    func seek(_ query: Query, in space: Space? = nil, typing: Bool = false) -> Finding {
        if query.text.contains("||") {
            // L'un ou l'autre : chaque côté se cherche seul, les plus récentes d'abord.
            let all = query.sides.map { seek(Query(tokens: query.tokens, text: $0), in: space, typing: typing) }; var out = all.first { !$0.ask.isEmpty } ?? all[0], seen = Set<String>()
            out.cards = all.flatMap(\.cards).filter { seen.insert($0.id).inserted }.sorted { ($0.touched, $0.id) > ($1.touched, $1.id) }; out.told = all.flatMap(\.told).filter { seen.insert($0).inserted }
            out.ask.terms = all.flatMap(\.ask.terms); out.readings = []; out.start = false; return out
        }
        var q = query, out = Finding()
        let typed = Query.parse(q.text)
        out.when = typed.tokens.first { $0.form == .date && !$0.not }
        for t in typed.tokens { q.add(t) }
        let states = q.tokens.filter { $0.form == .state && !$0.not }.map(\.value)
        let trash = states.contains("trash"), hidden = states.contains("hidden")
        var pool = cards.values.filter { ($0.deleted != nil) == trash && ($0.hidden == hidden || trash) }
        if let space { let ids = members(of: space); pool = pool.filter { ids.contains($0.id) } }
        for t in q.tokens where t.form != .text && (t.form != .state || !["trash", "hidden"].contains(t.value)) { pool = pool.filter { keep($0, t) != t.not } }
        for t in q.tokens where t.form == .text && t.not { let f = memory.find(Recall.ask("", [t.value])), out = Set(f.cards.map(\.id) + f.told); pool = pool.filter { !out.contains($0.id) } }

        let ask = Recall.ask(typed.text, q.tokens.filter { $0.form == .text && !$0.not }.map(\.value))
        out.ask = ask; out.among = Set(pool.map(\.id))
        guard !ask.isEmpty else {
            // Un signe seul, un émoji : on le cherche tel quel.
            if case let sign = typed.text.clean, !sign.isEmpty { pool = pool.filter { $0.name.contains(sign) || $0.text.contains(sign) || $0.memo.contains(sign) } }
            out.cards = order(pool, q); return out
        }
        // « livre », « rouge », « mars » peuvent aussi désigner un type, une couleur, une date.
        let words = ask.terms.filter { $0.run.isEmpty && !$0.strict }.compactMap { t in Query.lone(t.raw).map { (Set([t.bare]), $0) } }
        let dates = Query.dates(typed.text).map { ($0.words, $0.token) }, said = dates.reduce(into: Set<String>()) { $0.formUnion($1.0) }
        let kinds = words.filter { $0.1.form == .kind }, others = words.filter { ![.kind, .date].contains($0.1.form) && $0.0.isDisjoint(with: said) } + dates
        func look(_ taken: [(Set<String>, Token)], _ start: Bool) -> Finding {
            let rest = ask.without(taken.reduce(into: []) { $0.formUnion($1.0) }), room = taken.isEmpty ? pool : pool.filter { c in taken.allSatisfy { keep(c, $0.1) } }, ids = Set(room.map(\.id))
            if rest.isEmpty { return Finding(cards: order(room, Query(tokens: taken.map(\.1))), ask: rest) }
            let f = memory.find(rest, start: start) { ids.contains($0) }
            return Finding(cards: f.cards.sorted { a, b in abs(a.score - b.score) > 0.5 ? a.score > b.score : (cards[a.id]!.touched, a.id) > (cards[b.id]!.touched, b.id) }.compactMap { cards[$0.id] }, told: f.told, ask: rest)
        }
        func merge(_ a: Finding, _ b: Finding) -> Finding {
            var out = a, seen = Set(a.cards.map(\.id)); out.cards += b.cards.filter { seen.insert($0.id).inserted }
            if a.ask.isEmpty || !b.ask.isEmpty && b.ask.terms.count < a.ask.terms.count { out.ask = b.ask }; var told = seen; out.told = (b.told + a.told).filter { told.insert($0).inserted }; return out
        }
        // Le mot lui-même d'abord. Le type s'y ajoute toujours ; la couleur ou la date seulement si rien ne porte ce mot.
        var best = look([], false); if !kinds.isEmpty { let k = look(kinds, false); best = k.ask.isEmpty ? merge(best, k) : merge(k, best) }
        if best.cards.isEmpty, !others.isEmpty { let f = look(others + kinds, false); if !f.cards.isEmpty { best = f; out.when = dates.first?.1 ?? out.when } }
        else if others.count == 1, ask.without(others[0].0).isEmpty { out.readings = others.map(\.1).filter { t in pool.contains { keep($0, t) } } }
        if best.cards.isEmpty, typing { var f = look([], true); if !kinds.isEmpty { f = merge(f, look(kinds, true)) }; if !f.cards.isEmpty { f.told = best.told; best = f; best.start = true } }
        best.readings = out.readings; best.among = out.among; best.when = out.when
        return best
    }
    private func order(_ pool: [Card], _ q: Query) -> [Card] {
        if let like = q.tokens.first(where: { $0.form == .like }) { return similar(to: like.value, among: pool) }
        if let color = q.tokens.first(where: { $0.form == .color && !$0.not }) { return pool.map { ($0, Pigment.match($0.colors, color.value, all: $0.kind == .palette) ?? 1) }.sorted { ($0.1, $0.0.id) < ($1.1, $1.0.id) }.map(\.0) }
        return pool.sorted { ($0.touched, $0.id) > ($1.touched, $1.id) }
    }
    func forms(_ f: Finding) -> [Recall.Trace] { memory.forms(f.ask) }
    /// Les cartes qui n'en parlent qu'en passant : d'abord dans leur description, puis au fil de leurs pages.
    func mentions(_ f: Finding) async -> [Mention] {
        guard !f.ask.isEmpty else { return [] }
        let shown = Set(f.cards.map(\.id)), told = f.told.compactMap { cards[$0] }.sorted { $0.touched > $1.touched }, traces = memory.forms(f.ask), pool = cards.filter { f.among.contains($0.key) && !shown.contains($0.key) }
        return await Task.detached(priority: .userInitiated) { [db] in
            var out: [Mention] = [], done = Set<String>()
            for c in told { if let e = Recall.excerpt(Recall.telling(c).joined(separator: "\n"), traces, reach: .max) { out.append(Mention(card: c, excerpt: e, pages: false)); done.insert(c.id) } }
            for p in db.pages(traces.map(\.spelled)) where !done.contains(p.id) {
                guard !Task.isCancelled, out.count < 60 else { break }
                if let c = pool[p.id], let e = Recall.excerpt(db.page(p.row), traces) { out.append(Mention(card: c, excerpt: e, pages: true)) }
            }
            return out
        }.value
    }
    func mend(_ f: Finding) -> (text: String, was: String, now: String)? { memory.mend(f.ask) }
    /// Rien d'exact : les cartes qui réunissent le plus de ces mots.
    func sensible(_ f: Finding) -> Bool { memory.sensible(f.ask) }
    func partly(_ f: Finding) -> [Card] { f.ask.terms.count < 2 ? [] : memory.find(f.ask, most: true) { f.among.contains($0) }.cards.sorted { ($0.score, $0.id) > ($1.score, $1.id) }.prefix(12).compactMap { cards[$0.id] } }
    /// Les cartes dont le titre ou un tag porte l'un de ces mots voisins.
    func akin(_ words: [String], _ f: Finding) -> [Card] {
        var seen = Set<String>()
        return words.flatMap { memory.find(Recall.ask($0), only: [.title, .tag]) { f.among.contains($0) }.cards.sorted { ($0.score, $0.id) > ($1.score, $1.id) } }.compactMap { seen.insert($0.id).inserted ? cards[$0.id] : nil }
    }

    /// La mémoire des mots se prépare à l'écart dès l'ouverture. Qui cherche avant la prépare sur-le-champ.
    private var memory: Recall { if let recall { return recall }; let r = Recall(Array(cards.values)); recall = r; for (id, s) in sights { r.see(id, s) }; return r }
    @ObservationIgnored private var recall: Recall?
    @ObservationIgnored private var sights: [String: String] = [:]
    private func recollect() {
        let list = Array(cards.values)
        Task.detached(priority: .utility) { [db, weak self] in
            let r = Recall(list), seen = db.seen(); for (id, s) in seen { r.see(id, s) }
            await self?.adopt(r, seen, Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) }), Kinship(list))
        }
    }
    private func adopt(_ r: Recall, _ seen: [String: String], _ then: [String: Card], _ kin: Kinship) {
        kinship.adopt(kin) { then[$0] != cards[$0] }
        // Ce qui a changé pendant la préparation l'emporte.
        let fresh = sights; sights.merge(seen) { new, _ in new }
        if let recall { for (id, s) in seen where fresh[id] == nil { recall.see(id, s) } }
        else { for c in cards.values where then[c.id] != c { r.put(c) }; for (id, s) in fresh { r.see(id, s) }; recall = r }
        ready()
    }
    /// Prévient quand les mots des images sont connus.
    @ObservationIgnored var ready: () -> Void = {}

    private func keep(_ c: Card, _ t: Token) -> Bool {
        switch t.form {
        case .kind:
            if t.value == "music" { return [.album, .song, .playlist, .audio].contains(c.kind) }
            return c.kind.rawValue == t.value
        case .tag: return c.allTags.contains { $0.folded == t.value }
        case .color: return Pigment.match(c.colors, t.value, all: c.kind == .palette) != nil
        case .date: return Query.interval(t.value)?.contains(c.created) ?? true
        case .site: return c.domain.contains(t.value) || c.origin.contains(t.value)
        case .text, .like: return true
        case .object: let w = t.value.split(separator: " ").map { Tagger.root(String($0)) }; return Glossary.said(c.objects).contains { s in let own = Set(s.folded.words.map(Tagger.root)); return w.allSatisfy(own.contains) }
        case .words: return memory.reads(c.id, t.value)
        case .format: let f = Set([c.media, c.cover, c.facts["Fichier"] ?? ""].filter { !$0.isEmpty }.prefix(1).map { ($0 as NSString).pathExtension.lowercased() } + [(c.facts["format"] ?? "").lowercased()]); return f.contains(t.value) || t.value == "jpg" && f.contains("jpeg") || t.value == "jpeg" && f.contains("jpg")
        case .state:
            return switch t.value {
            case "todo": c.tasks.total > c.tasks.done
            case "wanted": c.wanted && !c.done
            case "done": c.done
            case "pinned": c.pinned != nil
            case "untagged": c.tags.isEmpty
            case "hidden": c.hidden
            case "trash": c.deleted != nil
            default: true
            }
        }
    }

    /// Dans le même esprit : ce que deux cartes partagent de rare. L'œil n'a son mot à dire qu'entre images, objets et palettes, jamais sur la couverture d'un livre.
    func similar(to id: String, among pool: [Card]? = nil, limit: Int = 60) -> [Card] {
        guard let me = cards[id] else { return [] }
        let all = alive.filter { !$0.hidden }
        kinship.learn(all); if me.deleted != nil || me.hidden { kinship.learn([me]) }
        let bonds = kinship.close(id, all.map(\.id)), mine = me.kind.isSeen ? prints[id] : nil
        let scored = (pool ?? all).compactMap { c -> (Card, Double)? in
            guard c.id != id else { return nil }
            var score = bonds[c.id] ?? 0
            if me.kind.isSeen, c.kind.isSeen { score += likeness(me, c, mine) }
            return score >= 0.1 ? (c, score) : nil
        }
        return scored.sorted { ($0.1, $0.0.touched, $0.0.id) > ($1.1, $1.0.touched, $1.0.id) }.prefix(limit).map(\.0)
    }
    /// La ressemblance à l'œil : l'empreinte de Vision, puis les couleurs.
    private func likeness(_ a: Card, _ b: Card, _ mine: [Float]?) -> Double {
        var score = 0.0
        if let mine, let other = prints[b.id], other.count == mine.count { score += max(0, 1.05 - Double(vDSP.distanceSquared(mine, other).squareRoot())) * 1.4 }
        if !a.colors.isEmpty, !b.colors.isEmpty {
            let d = a.colors.prefix(4).map { Pigment.close(b.colors, to: $0) }.reduce(0, +) / Double(min(4, a.colors.count))
            score += max(0, 0.14 - d) * 1.6
        }
        return score
    }
    /// Le portrait de chaque carte, refait seulement quand elle change.
    @ObservationIgnored private var kinship = Kinship()

    // MARK: Espaces

    func members(of space: Space) -> Set<String> {
        var ids = Set(space.members)
        if !space.rule.isEmpty { ids.formUnion(search(Query.parse(space.rule)).map(\.id)) }
        ids.subtract(space.excluded)
        return ids.filter { id in cards[id].map { $0.deleted == nil } ?? false }
    }
    func cards(in space: Space) -> [Card] { search(Query(), in: space) }
    func spaces(of id: String) -> [Space] { spaces.filter { members(of: $0).contains(id) } }
    func assign(_ id: String, to spaceID: String, _ on: Bool) {
        guard let i = spaces.firstIndex(where: { $0.id == spaceID }) else { return }
        spaces[i].members.removeAll { $0 == id }
        spaces[i].excluded.removeAll { $0 == id }
        if on { spaces[i].members.append(id) } else if members(of: spaces[i]).contains(id) { spaces[i].excluded.append(id) }
        saveSpaces()
    }
    func put(_ space: Space) {
        if let i = spaces.firstIndex(where: { $0.id == space.id }) { spaces[i] = space } else { spaces.insert(space, at: 0) }
        saveSpaces()
    }
    func remove(_ space: Space) { spaces.removeAll { $0.id == space.id }; db.drop(space.id); onChange(.dropped(space.id)); saveSpaces() }
    func restore(_ space: Space, at index: Int?) { guard !spaces.contains(where: { $0.id == space.id }) else { return }; spaces.insert(space, at: min(index ?? spaces.count, spaces.count)); saveSpaces() }
    func move(space id: String, before other: String) {
        guard id != other, let from = spaces.firstIndex(where: { $0.id == id }), let to = spaces.firstIndex(where: { $0.id == other }) else { return }
        let s = spaces.remove(at: from); spaces.insert(s, at: min(to, spaces.count)); saveSpaces()
    }
    private func saveSpaces(quiet: Bool = false) {
        revision += 1
        if !quiet { onChange(.spaces) }
        if let data = try? JSONEncoder().encode(spaces) { db.setPref("spaces", String(decoding: data, as: UTF8.self)) }
    }

    // MARK: Écriture

    func save(_ card: Card) { save([card]) }
    func save(_ list: [Card], quiet: Bool = false) {
        let stale = Set(list.filter { c in cards[c.id].map { $0.words != c.words } ?? true }.map(\.id))
        for c in list { if cards[c.id]?.words != c.words || cards[c.id]?.author != c.author || cards[c.id]?.objects != c.objects { kinship.forget(c.id) }; cards[c.id] = c; if stale.contains(c.id), let recall { recall.put(c); if let s = sights[c.id] { recall.see(c.id, s) } } }
        revision += 1
        if !quiet { onChange(.cards(Set(list.map(\.id)))) }
        disk.async { [db] in
            do { try db.write(list, stale: stale) } catch { NSLog("Mind: écriture impossible, %@", error.localizedDescription) }
        }
    }
    func update(_ id: String, _ change: (inout Card) -> Void) {
        guard var c = cards[id] else { return }
        change(&c)
        if c != cards[id] { save(c) }
    }
    func setBody(_ id: String, _ body: Corpus) {
        let card = cards[id]
        sights[id] = body.ocr; recall?.see(id, body.ocr)
        disk.async { [self, db] in try? db.setBody(id, body, card: card); wrote(id) }
    }
    /// Retouche un texte gardé, dans l'ordre des écritures et sans jamais le relire à l'écran.
    func edit(_ id: String, _ change: @escaping @Sendable (inout Corpus) -> Void) {
        let card = cards[id]
        disk.async { [self, db] in var b = db.body(id); change(&b); try? db.setBody(id, b, card: card); wrote(id) }
    }
    nonisolated private func wrote(_ id: String) { DispatchQueue.main.async { self.onChange(.body(id)) } }
    /// La page où l'on en est dans un livre ou un document.
    func mark(_ place: String, in id: String) { db.setPref("lieu." + id, place); onChange(.cards([id])) }
    /// Passages gardés d'un livre ou d'un article, du premier au dernier.
    func passages(of id: String) -> [String] { alive.filter { $0.kind == .highlight && $0.links.contains(id) }.sorted { $0.created < $1.created }.map(\.text) }
    /// La carte d'un passage gardé, avec la note qui l'accompagne peut-être.
    func passage(_ text: String, of id: String) -> Card? { alive.first { $0.kind == .highlight && $0.links.contains(id) && $0.text == text } }
    func setPrint(_ id: String, _ v: [Float], quiet: Bool = false) { prints[id] = v; if !quiet { onChange(.cards([id])) }; disk.async { [db] in try? db.setPrint(id, v) } }

    func forget(_ ids: [String]) { change(ids) { $0.deleted = Date(); $0.pinned = nil } }
    func recall(_ ids: [String]) { change(ids) { $0.deleted = nil } }
    private func change(_ ids: [String], _ edit: (inout Card) -> Void) {
        save(ids.compactMap { id in guard var c = cards[id] else { return nil }; edit(&c); return c })
    }
    /// Efface définitivement une carte déjà à la corbeille, avec ses fichiers.
    func erase(_ ids: [String], quiet: Bool = false) {
        var lost: [String: Set<String>] = [:]
        for id in ids {
            guard let c = cards[id], c.deleted != nil || quiet else { continue }
            let extra = body(id).files
            cards[id] = nil; prints[id] = nil; kinship.forget(id)
            let names = (c.files + extra).filter { !$0.contains("/") }, files = names.map { db.media.appending(path: $0) }
            lost[id] = Set(names)
            disk.async { [db] in
                try? db.erase(id); ImageBank.shared.attic.forget(names)
                for f in files { try? FileManager.default.removeItem(at: f) }
            }
        }
        revision += 1
        if !quiet, !lost.isEmpty { onChange(.gone(lost)) }
    }
    func clearExamples() {
        let ids = cards.values.filter(\.example).map(\.id)
        for i in spaces.indices { spaces[i].members.removeAll(where: ids.contains) }
        spaces.removeAll { $0.id.hasPrefix("example-") }
        for id in ids { cards[id] = nil; prints[id] = nil; kinship.forget(id) }
        disk.async { [db] in for id in ids { try? db.erase(id) } }
        db.setPref("examples", "cleared"); onChange(.settings)
        saveSpaces()
    }

    func pin(_ id: String, before other: String? = nil) {
        guard cards[id] != nil else { return }
        let row = pinned.filter { $0.id != id }
        let value: Double
        if let other, let i = row.firstIndex(where: { $0.id == other }) {
            value = i == 0 ? row[0].pinned! - 1 : (row[i - 1].pinned! + row[i].pinned!) / 2
        } else { value = (row.last?.pinned ?? 0) + 1 }
        update(id) { $0.pinned = value }
    }
    static let shelf = 8

    /// Renomme, fusionne ou retire un tag partout. Rend les cartes touchées telles qu'elles étaient, pour pouvoir annuler.
    @discardableResult func rename(tag: String, to new: String) -> [Card] {
        let old = tag.folded, target = new.clean
        func swap(_ list: [String]) -> [String] {
            var seen = Set<String>()
            return list.compactMap { t in t.folded == old ? target.nilIfEmpty : t }.filter { seen.insert($0.folded).inserted }
        }
        let before = cards.values.filter { $0.allTags.contains { $0.folded == old } }
        guard !before.isEmpty else { return [] }
        remember { $0[old] = target; for (k, v) in $0 where v.folded == old { $0[k] = target } }
        save(before.map { c in var c = c; c.tags = swap(c.tags); c.mindTags = swap(c.mindTags); return c })
        return before
    }
    /// Un tag renommé ou retiré le reste : les prochaines lectures s'en souviennent.
    @ObservationIgnored private(set) lazy var renames: [String: String] = db.pref("renames").flatMap { try? JSONDecoder().decode([String: String].self, from: Data($0.utf8)) } ?? [:]
    private func remember(_ change: (inout [String: String]) -> Void) {
        change(&renames); renames = renames.filter { $0.key != $0.value.folded }
        if let d = try? JSONEncoder().encode(renames) { jot("renames", String(decoding: d, as: UTF8.self)) }
        onChange(.settings)
    }
    /// Accueille des tags trouvés par Mind : ni ceux que tu as refusés sur cette carte, ni ceux que tu as rebaptisés ailleurs.
    func welcome(_ tags: [String], _ card: Card) -> [String] {
        let no = Set(card.lists["nope"] ?? []); var seen = Set<String>()
        return tags.map { renames[$0.folded] ?? $0 }.filter { !$0.isEmpty && !no.contains($0.folded) && seen.insert($0.folded).inserted }
    }
    /// Tes propres tags d'abord, puis ceux de Mind : l'orthographe qui l'emporte est la tienne.
    var ownTags: [(tag: String, count: Int)] { tally { $0.tags } }
    var vocabulary: [(tag: String, count: Int)] { tally { $0.tags + $0.tags + $0.tags + $0.mindTags } }
    private func tally(_ list: (Card) -> [String]) -> [(tag: String, count: Int)] {
        var n: [String: Int] = [:]; for c in alive where !c.example { for t in list(c) { n[t, default: 0] += 1 } }
        return n.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map { ($0.key, $0.value) }
    }
    func retag(_ before: [Card]) { let back = Set(before.flatMap { $0.allTags.map(\.folded) }); remember { r in r = r.filter { !back.contains($0.key) } }; save(before.compactMap { b in guard var c = cards[b.id] else { return nil }; c.tags = b.tags; c.mindTags = b.mindTags; return c }) }

    // MARK: Fichiers

    nonisolated static func keep(_ data: Data, _ ext: String, in media: URL) throws -> String {
        let name = UUID().uuidString + "." + ext.lowercased()
        try data.write(to: media.appending(path: name), options: .atomic)
        return name
    }
    nonisolated static func keep(copy url: URL, in media: URL) throws -> String {
        let name = UUID().uuidString + "." + url.pathExtension.lowercased()
        try FileManager.default.copyItem(at: url, to: media.appending(path: name))
        return name
    }
    func flush() { disk.sync {} }
    /// Une préférence notée sans faire attendre l'écran.
    func jot(_ key: String, _ value: String) { disk.async { [db] in db.setPref(key, value) } }
}

// MARK: Ce qui vient d'un autre Mac

extension Store {
    /// Une carte et ce qui l'accompagne d'un Mac à l'autre.
    struct Slip: Equatable, Sendable { var card: Card; var print: [Float]?; var place: String? }
    func slip(_ id: String) -> Slip? { cards[id].map { Slip(card: $0, print: prints[id], place: db.pref("lieu." + id)) } }
    /// Faux si la carte a changé ici entre-temps : il faut refaire la fusion.
    func absorb(_ new: Slip, over old: Slip?) -> Bool {
        let id = new.card.id
        guard slip(id) == old else { return false }
        if let p = new.print, p != prints[id] { setPrint(id, p, quiet: true) }
        if let p = new.place, p != old?.place { db.setPref("lieu." + id, p) }
        if new.card != old?.card { save([new.card], quiet: true) }
        return true
    }
    func absorb(body: Corpus, of id: String, held: String) {
        let card = cards[id]
        sights[id] = body.ocr; recall?.see(id, body.ocr)
        disk.async { [db] in try? db.setBody(id, body, card: card, held: held) }
    }
    func absorb(_ new: Space?, id: String, over old: Space?) -> Bool {
        guard spaces.first(where: { $0.id == id }) == old else { return false }
        if let new { if let i = spaces.firstIndex(where: { $0.id == id }) { spaces[i] = new } else { spaces.insert(new, at: 0) } } else { spaces.removeAll { $0.id == id } }
        saveSpaces(quiet: true); return true
    }
    func absorb(order: [String], renames new: [String: String]) {
        if new != renames { renames = new; if let d = try? JSONEncoder().encode(new) { jot("renames", String(decoding: d, as: UTF8.self)) } }
        let rank = Dictionary(order.enumerated().map { ($1, $0) }) { a, _ in a }
        // Un espace que l'autre Mac ne connaissait pas encore vient en tête, le plus récent d'abord : partout le même ordre.
        let sorted = spaces.sorted { (rank[$0.id] ?? -1, -$0.created.timeIntervalSince1970, $0.id) < (rank[$1.id] ?? -1, -$1.created.timeIntervalSince1970, $1.id) }
        if sorted != spaces { spaces = sorted; saveSpaces(quiet: true) }
    }
    /// Une image arrivée après sa carte : la grille la redessine.
    func nudge(_ file: String) {
        for c in cards.values where c.cover == file || c.cutout == file || c.gallery.contains(file) {
            var bare = c; bare.cover = ""; bare.cutout = ""; bare.gallery = []; cards[c.id] = bare; revision += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in if cards[c.id] == bare { cards[c.id] = c; revision += 1 } }
        }
    }
}

extension Store {
    /// Une copie par jour, sept au plus. Une carte oubliée depuis trente jours s'efface pour de bon.
    func sweep() {
        let folder = db.folder.appending(path: "Backups", directoryHint: .isDirectory), fm = FileManager.default
        let name = "Library \(Date().formatted(.iso8601.year().month().day())).sqlite", file = folder.appending(path: name)
        if !fm.fileExists(atPath: file.path) {
            disk.async { [db] in
                let fm = FileManager.default
                try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
                _ = try? db.run("VACUUM INTO ?", [.text(file.path)])
                let old = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix("Library ") && $0.hasSuffix(".sqlite") }.sorted().dropLast(7)
                for f in old { try? fm.removeItem(at: folder.appending(path: f)) }
            }
        }
        let limit = Date().addingTimeInterval(-30 * 86_400)
        erase(cards.values.filter { ($0.deleted ?? .distantFuture) < limit }.map(\.id))
    }
}
