import AppKit
import CryptoKit
import Observation

/// Garde cette bibliothèque et celles des autres Macs à l'unisson. Chacun a la sienne, complète : le dossier « Mind » d'iCloud Drive n'est que le lieu où ils s'échangent ce qui change. Ce qui manque dans ce dossier n'efface donc jamais rien ici.
@MainActor @Observable
final class Cloud {
    struct Peer: Codable, Identifiable, Equatable, Sendable { var id: String, name: String, at: Date }
    enum State: Equatable { case off, absent, trouble(String), moving(Int), calm }
    private(set) var state = State.off
    private(set) var last: Date?
    private(set) var peers: [Peer] = []
    var on: Bool { didSet { guard on != oldValue else { return }; if !Self.trial { UserDefaults.standard.set(on, forKey: "cloud") }; on ? start() : stop() } }

    @ObservationIgnored let store: Store
    /// Réglages et profil, tenus par la fenêtre.
    @ObservationIgnored var traits: () -> (settings: [String: Jot], profile: Profile) = { ([:], Profile()) }
    @ObservationIgnored var adopt: (_ settings: [String: Jot]?, _ profile: Profile?) -> Void = { _, _ in }
    @ObservationIgnored private var courier: Courier?
    @ObservationIgnored private var dirty = Courier.Bag()
    @ObservationIgnored private var cards: Set<String> = []
    @ObservationIgnored private var spaces = false
    @ObservationIgnored private var self_ = false
    @ObservationIgnored private var all = false
    @ObservationIgnored private var settled = false
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var stream: FSEventStreamRef?
    @ObservationIgnored private var beat: Timer?

    init(_ store: Store) {
        self.store = store
        on = Self.trial || UserDefaults.standard.object(forKey: "cloud") as? Bool ?? true
        store.onChange = { [weak self] c in self?.note(c) }
    }
    /// Une bibliothèque d'essai ne touche jamais au vrai iCloud.
    nonisolated private static var trial: Bool { ProcessInfo.processInfo.environment["MIND_LIBRARY"] != nil }
    nonisolated static var root: URL? {
        let env = ProcessInfo.processInfo.environment
        if let c = env["MIND_CLOUD"] { return URL(fileURLWithPath: c, isDirectory: true) }
        guard !trial else { return nil }
        let drive = URL.homeDirectory.appending(path: "Library/Mobile Documents/com~apple~CloudDocs", directoryHint: .isDirectory)
        return FileManager.default.fileExists(atPath: drive.path) ? drive.appending(path: "Mind", directoryHint: .isDirectory) : nil
    }
    func start() {
        guard on, !Self.trial || Self.root != nil else { state = .off; return }
        // Le reste du temps, c'est le dossier lui-même qui prévient.
        beat?.invalidate(); beat = .scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in Task { @MainActor in self?.join(); self?.kick() } }
        join(); kick()
    }
    /// iCloud Drive peut n'être activé que plus tard.
    private func join() {
        guard on, courier == nil else { return }
        guard let root = Self.root else { state = .absent; return }
        courier = Courier(root: root, db: store.db, cloud: self); all = true; spaces = true; self_ = true
    }
    private func stop() {
        if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) }
        stream = nil; beat?.invalidate(); beat = nil; courier = nil; state = .off; peers = []
    }
    /// Le dossier a changé : iCloud vient d'y poser quelque chose.
    private func watch(_ root: URL) {
        guard stream == nil else { return }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let heard: FSEventStreamCallback = { _, info, _, _, _, _ in guard let info else { return }; let me = Unmanaged<Cloud>.fromOpaque(info).takeUnretainedValue(); MainActor.assumeIsolated { me.kick() } }
        guard let s = FSEventStreamCreate(nil, heard, &context, [root.path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.2, FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer)) else { return }
        FSEventStreamSetDispatchQueue(s, .main); FSEventStreamStart(s); stream = s
    }

    // MARK: Ce qui change ici

    private func note(_ c: Store.Change) {
        switch c {
        case .cards(let ids): cards.formUnion(ids)
        case .body(let id): cards.insert(id); dirty.bodies.insert(id)
        case .gone(let lost): dirty.gone.merge(lost) { $0.union($1) }
        case .spaces: spaces = true; self_ = true
        case .dropped(let id): dirty.dropped.insert(id)
        case .settings: self_ = true
        }
        kick()
    }
    func touch() { note(.settings) }
    var waiting: Bool { courier != nil && (busy || !cards.isEmpty || !dirty.gone.isEmpty || spaces || self_) }
    func kick() {
        guard courier != nil else { return }
        guard !busy else { again = true; return }
        busy = true
        Task {
            // Une frappe continue ne part pas lettre par lettre.
            try? await Task.sleep(for: .milliseconds(300))
            await turn()
        }
    }
    private func turn() async {
        var more = false
        repeat { again = false; guard let courier else { break }; let r = await courier.turn(); report(r); more = r.waiting + r.rising > 0 } while again
        busy = false
        if more { Task { try? await Task.sleep(for: .seconds(1.5)); kick() } }
    }
    private func report(_ r: Courier.Report) {
        guard let courier else { return }
        if r.absent { self.courier = nil; state = .absent; return }
        settled = r.settled
        let next: State = r.trouble.map { .trouble($0) } ?? (r.waiting + r.rising > 0 ? .moving(r.waiting + r.rising) : .calm)
        if next != state { state = next }
        if next == .calm { last = Date() }
        if r.trouble == nil { watch(courier.root) } else { all = true }
        if r.peers != peers { peers = r.peers }
    }
    /// Avant de quitter : ce qui vient de changer part, sans jamais retenir l'app plus de quelques secondes.
    func settle(within seconds: Double) async {
        let end = Date().addingTimeInterval(seconds)
        while waiting, Date() < end { try? await Task.sleep(for: .milliseconds(80)) }
    }

    // MARK: Pour le messager

    fileprivate func collect() -> Courier.Bag {
        var b = dirty; dirty = Courier.Bag()
        if all { cards = Set(store.cards.keys) }
        b.cards = cards.compactMap { store.slip($0) }.filter { !$0.card.example }
        if spaces || all { b.spaces = store.spaces.filter { !$0.id.hasPrefix("example-") } }
        b.bare = !store.cards.values.contains { !$0.example }
        if self_ || all || !settled { let t = traits(); b.settings = t.settings; b.settings?["order"] = .list(store.spaces.filter { !$0.id.hasPrefix("example-") }.map { .text($0.id) }); b.settings?["renames"] = .map(store.renames.mapValues(Jot.text)); b.settings?["examples"] = .flag(store.db.pref("examples") == "cleared"); b.profile = t.profile }
        cards = []; spaces = false; self_ = false; all = false
        return b
    }
    fileprivate func slip(_ id: String) -> Store.Slip? { store.slip(id) }
    fileprivate func space(_ id: String) -> Space? { store.spaces.first { $0.id == id } }
    fileprivate func absorb(_ s: Store.Slip, _ old: Store.Slip?) -> Bool { store.absorb(s, over: old) }
    fileprivate func absorb(_ s: Space?, _ id: String, _ old: Space?) -> Bool { store.absorb(s, id: id, over: old) }
    fileprivate func absorb(_ b: Corpus, _ id: String, _ held: String) { store.absorb(body: b, of: id, held: held) }
    fileprivate func erase(_ id: String) { store.erase([id], quiet: true) }
    fileprivate func nudge(_ file: String) { store.nudge(file) }
    /// Faux si un réglage vient de changer ici : il part d'abord.
    fileprivate func settings(_ f: [String: Jot]) -> Bool {
        guard !self_ else { return false }
        var names: [String: String] = [:]; if case .map(let m)? = f["renames"] { names = m.compactMapValues(\.text) }
        store.absorb(order: f["order"]?.texts ?? [], renames: names)
        if f["examples"]?.flag == true { if store.hasExamples { store.clearExamples() } } else if store.db.pref("examples") == "cleared" { DispatchQueue.main.async { self.touch() } }
        adopt(f, nil); return true
    }
    fileprivate func profile(_ p: Profile?) -> Bool { guard !self_ else { return false }; adopt(nil, p ?? Profile()); return true }
}

/// Le va-et-vient avec le dossier partagé, loin du fil principal. Un seul tour à la fois.
final class Courier: @unchecked Sendable {
    /// Ce qui a changé ici depuis le tour d'avant.
    struct Bag: Sendable { var cards: [Store.Slip] = [], bodies: Set<String> = [], gone: [String: Set<String>] = [:], dropped: Set<String> = [], spaces: [Space]?, settings: [String: Jot]?, profile: Profile?, bare = false }
    struct Report: Sendable { var waiting = 0, rising = 0, peers: [Cloud.Peer] = [], trouble: String?, absent = false, settled = false }
    private enum Form: String, CaseIterable { case card = "carte", space = "espace", settings = "réglages", profile = "profil" }

    let root: URL
    private let db: Database, cloud: Cloud, me: String, fm = FileManager.default
    private var shadows: [String: Record] = [:], held: [String: String] = [:]
    /// Taille et date des enregistrements déjà lus, fichiers présents dans le dossier.
    private var seen: [String: String] = [:], files: Set<String> = [], texts: Set<String> = [], leaves: Set<String> = []
    private var wants: Set<String> = [], unread: Set<String> = [], late: [String: Date] = [:], sent: Set<String> = [], lost: Set<String> = [], ghosts: Set<String> = [], high = 0.0, ready = false, audit = true, reorder = false, greeted = Date.distantPast

    init(root: URL, db: Database, cloud: Cloud) {
        self.root = root; self.db = db; self.cloud = cloud
        if let id = db.pref("mac") { me = id } else { me = UUID().uuidString; db.setPref("mac", me) }
    }

    func turn() async -> Report {
        var r = Report()
        do {
            guard fm.fileExists(atPath: root.deletingLastPathComponent().path) else { r.absent = true; return r }
            try open()
            let bag = await cloud.collect()
            try publish(bag)
            r.waiting = try await look()
            r.waiting += await fetch()
            try greet()
            (r.rising, r.trouble) = rising()
            r.peers = neighbours(); r.settled = shadows["reglages"] != nil
        } catch {
            let e = error as NSError
            r.trouble = [NSFileWriteNoPermissionError, NSFileReadNoPermissionError].contains(e.code) || (e.userInfo[NSUnderlyingErrorKey] as? NSError)?.code == Int(EPERM) ? "Mind n’a pas accès à iCloud Drive" : [NSFileWriteOutOfSpaceError].contains(e.code) ? "Il n’y a plus de place sur ce Mac" : e.localizedDescription
        }
        return r
    }

    // MARK: Dossier

    private func place(_ folder: String, _ name: String = "") -> URL { let f = root.appending(path: folder, directoryHint: .isDirectory); return name.isEmpty ? f : f.appending(path: name, directoryHint: .notDirectory) }
    private func path(_ l: Record) -> String {
        switch Form(rawValue: l.form) { case .space: "Espaces/\(l.id).json"; case .settings: "Réglages.json"; case .profile: "Profil.json"; default: "Cartes/\(l.id).json" }
    }
    private func open() throws {
        for f in ["Cartes", "Espaces", "Textes", "Fichiers", "Macs"] where !fm.fileExists(atPath: place(f).path) { try fm.createDirectory(at: place(f), withIntermediateDirectories: true); audit = true; seen = [:]; greeted = .distantPast }
        let note = root.appending(path: "À lire.txt")
        if !fm.fileExists(atPath: note.path) { try? Data("Mind range ici ce que tes Macs s’échangent. L’app s’occupe de tout : il n’y a rien à ouvrir ni à déplacer.\n\nSupprimer ce dossier n’efface aucune carte sur tes Macs.\n".utf8).write(to: note, options: .atomic) }
        files = Set(try fm.contentsOfDirectory(atPath: place("Fichiers").path)); texts = Set(try fm.contentsOfDirectory(atPath: place("Textes").path))
        guard !ready else { return }
        ready = true
        let own = Set((try? fm.contentsOfDirectory(atPath: db.media.path)) ?? [])
        for (l, h) in db.records() {
            shadows[l.id] = l; held[l.id] = h; high = max(high, l.latest)
            if h == Database.lost { held[l.id] = nil; if l.gone == nil { lost.insert(l.id) }; continue }
            // Ce qui n'était pas encore descendu à la dernière fermeture.
            if l.form == Form.card.rawValue, l.gone == nil, let c = Jot.make(Card.self, l.fields) { wants.formUnion(Self.names(c).subtracting(own)); if let b = l.fields["body"]?.text, b != h, !h.isEmpty || db.body(l.id).isEmpty { unread.insert(l.id) } }
            if let f = l.fields["face"]?.text, Self.safe(f), !own.contains(f) { wants.insert(f) }
        }
    }
    private static func names(_ c: Card) -> Set<String> { Set(c.files.filter(safe)) }
    /// Rien de ce qui vient du dossier ne sort de la bibliothèque.
    private static func safe(_ n: String) -> Bool { !n.isEmpty && n.count < 200 && !n.hasPrefix(".") && !n.contains("/") && !n.contains(":") }
    /// Un fichier que macOS a retiré du disque pour gagner de la place : son contenu est encore dans iCloud.
    private func hollow(_ u: URL) -> Bool { var s = stat(); return lstat(u.path, &s) == 0 && s.st_flags & UInt32(SF_DATALESS) != 0 }
    private func call(_ u: URL) { do { try fm.startDownloadingUbiquitousItem(at: u) } catch { DispatchQueue.global(qos: .utility).async { _ = try? FileHandle(forReadingFrom: u).read(upToCount: 1) } } }
    private func mark(_ u: URL) -> String { var s = stat(); guard lstat(u.path, &s) == 0 else { return "" }; return "\(s.st_size).\(s.st_mtimespec.tv_sec).\(s.st_mtimespec.tv_nsec)" }
    /// L'heure des changements ne recule jamais, même si l'horloge d'un autre Mac avance.
    private func now() -> Double { high = max(Date().timeIntervalSinceReferenceDate, high + 0.001); return high }

    // MARK: D'ici vers iCloud

    private func write(_ l: Record) throws {
        guard let d = l.data() else { return }
        let p = path(l), u = root.appending(path: p)
        try d.write(to: u, options: .atomic); seen[p] = mark(u); leaves.insert(p); sent.insert(p)
    }
    private func keep(_ l: Record) { shadows[l.id] = l; db.setLeaf(l, held: held[l.id] ?? "") }
    private func lift(_ names: Set<String>) throws {
        for n in names where Self.safe(n) && !files.contains(n) {
            let from = db.media.appending(path: n); guard fm.fileExists(atPath: from.path) else { continue }
            try fm.copyItem(at: from, to: place("Fichiers", n)); files.insert(n); sent.insert("Fichiers/" + n)
        }
    }
    private static func fields(_ s: Store.Slip) -> [String: Jot] {
        var f = Jot.fields(s.card); f["id"] = nil
        if let p = s.print, !p.isEmpty { f["print"] = .text(p.withUnsafeBytes { Data($0) }.base64EncodedString()) }
        if let p = s.place { f["place"] = .text(p) }
        return f
    }
    private static let maybe: Set = ["pinned", "deleted"]
    private static func pack(_ b: Corpus) -> (data: Data, hash: String)? {
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        guard let raw = try? e.encode(b), let z = try? (raw as NSData).compressed(using: .lzfse) as Data else { return nil }
        return (z, SHA256.hash(data: raw).prefix(8).map { String(format: "%02x", $0) }.joined())
    }
    private func publish(_ bag: Bag) throws {
        for s in bag.cards {
            let id = s.card.id; guard Self.safe(id) else { continue }
            var l = shadows[id] ?? Record(id: id), first = l.stamps.isEmpty
            if l.gone != nil { continue }
            let was = l.stamps
            l.note(Self.fields(s), at: first ? s.card.touched.timeIntervalSinceReferenceDate : now(), optional: Self.maybe)
            if first || bag.bodies.contains(id) || held[id] == "" {
                let b = db.body(id)
                if !b.isEmpty || l.fields["body"] != nil, let z = Self.pack(b) {
                    try lift(Set(b.files))
                    let n = "\(id)-\(z.hash).z", old = l.fields["body"]?.text
                    if !texts.contains(n) { try z.data.write(to: place("Textes", n), options: .atomic); texts.insert(n); sent.insert("Textes/" + n) }
                    l.note(["body": .text(z.hash)], at: first ? s.card.touched.timeIntervalSinceReferenceDate : now()); held[id] = z.hash
                    if let old, old != z.hash { try? fm.removeItem(at: place("Textes", "\(id)-\(old).z")) }
                } else { held[id] = "-" }
            }
            try lift(Self.names(s.card))
            first = l.stamps != was
            if first || !fm.fileExists(atPath: root.appending(path: path(l)).path) { try write(l) }
            if first || shadows[id] != l { keep(l) }
        }
        // Les effacements d'avant la dernière fermeture.
        var gone = bag.gone
        for id in lost { if let l = shadows[id], l.form == Form.card.rawValue { gone[id] = gone[id] ?? Jot.make(Card.self, l.fields.merging(["id": .text(id)]) { a, _ in a }).map(Self.names) ?? [] } }
        for (id, names) in gone where Self.safe(id) {
            guard let old = shadows[id], old.gone == nil else { continue }
            let l = Record(id: id, gone: now()); try write(l); keep(l); clear(id, names); ghosts.insert(id)
        }
        if let list = bag.spaces {
            for s in list where Self.safe(s.id) { try put(s.id, .space, Jot.fields(s).merging(["off": .flag(false)]) { a, _ in a }, s.created) }
            let kept = Set(list.map(\.id))
            // Seul un espace retiré exprès disparaît ailleurs. Un espace illisible ici ne prouve rien.
            for id in bag.dropped.union(lost) where !kept.contains(id) { if let l = shadows[id], l.form == Form.space.rawValue, l.fields["off"]?.flag != true { try put(id, .space, ["off": .flag(true)]) } }
        }
        // Un Mac qui rejoint les autres prend leurs réglages, il n'impose pas les siens. Un Mac encore vide non plus.
        if let f = bag.settings, shadows["reglages"] != nil || !bag.bare && !fm.fileExists(atPath: root.appending(path: "Réglages.json").path) { try put("reglages", .settings, f) }
        if let p = bag.profile, shadows["profil"] != nil || p.exists && !fm.fileExists(atPath: root.appending(path: "Profil.json").path) { try lift([p.face]); try put("profil", .profile, Jot.fields(p)) }
        if bag.spaces != nil { lost = [] }
    }
    private func put(_ id: String, _ form: Form, _ fields: [String: Jot], _ born: Date? = nil) throws {
        var l = shadows[id] ?? Record(id: id, form: form.rawValue); let was = l.stamps
        l.note(fields, at: was.isEmpty ? born?.timeIntervalSinceReferenceDate ?? now() : now())
        if l.stamps != was || !fm.fileExists(atPath: root.appending(path: path(l)).path) { try write(l); keep(l) }
    }
    private func clear(_ id: String, _ names: Set<String>) {
        for n in names where Self.safe(n) { try? fm.removeItem(at: place("Fichiers", n)); wants.remove(n) }
        for t in texts where t.hasPrefix(id + "-") { try? fm.removeItem(at: place("Textes", t)) }
        unread.remove(id); held[id] = nil
    }

    // MARK: D'iCloud vers ici

    private func look() async throws -> Int {
        // Effacée ici pendant qu'un autre Mac la retouchait : elle a pu revenir entre-temps.
        for id in ghosts where await cloud.slip(id) != nil { await cloud.erase(id) }
        ghosts = []
        var waiting = 0, paths: [String] = []
        for f in ["Espaces", "Cartes"] { paths += try fm.contentsOfDirectory(atPath: place(f).path).filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }.map { f + "/" + $0 } }
        // Les réglages en dernier : ils rangent les espaces, qui doivent être là.
        paths += ["Réglages.json", "Profil.json"].filter { fm.fileExists(atPath: root.appending(path: $0).path) }
        try mend(Set(paths.map(\.precomposedStringWithCanonicalMapping)))
        for p in paths {
            let u = root.appending(path: p), sign = mark(u)
            guard !sign.isEmpty, seen[p] != sign else { continue }
            if hollow(u) { call(u); waiting += 1; continue }
            // Un fichier que Mind ne comprend pas est laissé tel quel.
            // Deux Macs ont écrit en même temps : iCloud garde l'autre version à part, elle est fusionnée aussi.
            if (try? u.resourceValues(forKeys: [.ubiquitousItemHasUnresolvedConflictsKey]))?.ubiquitousItemHasUnresolvedConflicts == true {
                for v in NSFileVersion.unresolvedConflictVersionsOfItem(at: u) ?? [] { if let d = try? Data(contentsOf: v.url), let l = try? JSONDecoder().decode(Record.self, from: d), path(l) == p, Self.safe(l.id), try await take(l) { v.isResolved = true; try? v.remove() } }
            }
            guard let d = try? Data(contentsOf: u), let l = try? JSONDecoder().decode(Record.self, from: d), path(l) == p, Self.safe(l.id) else { seen[p] = sign; continue }
            guard try await take(l) else { waiting += 1; continue }
            // Réécrit après fusion, il porte déjà sa nouvelle marque.
            if shadows[l.id]?.stamps == l.stamps { seen[p] = sign }
        }
        if reorder, let l = shadows["reglages"] { if await cloud.settings(l.fields) { reorder = false } else { waiting += 1 } }
        return waiting
    }
    /// Ce qui manque dans le dossier y est remis. Une absence n'est jamais un effacement : ceux-là sont écrits.
    private func mend(_ there: Set<String>) throws {
        for l in shadows.values where !there.contains(path(l).precomposedStringWithCanonicalMapping) { try write(l); audit = true }
        guard audit else { return }
        for l in shadows.values where l.form == Form.card.rawValue && l.gone == nil {
            guard let c = Jot.make(Card.self, l.fields.merging(["id": .text(l.id)]) { a, _ in a }) else { continue }
            try lift(Self.names(c))
            if let h = l.fields["body"]?.text, held[l.id] == h, !texts.contains("\(l.id)-\(h).z") {
                let b = db.body(l.id); guard let z = Self.pack(b), z.hash == h else { continue }
                try lift(Set(b.files)); try z.data.write(to: place("Textes", "\(l.id)-\(h).z"), options: .atomic); texts.insert("\(l.id)-\(h).z"); sent.insert("Textes/\(l.id)-\(h).z")
            }
        }
        if let f = shadows["profil"]?.fields["face"]?.text { try lift([f]) }
        audit = false
    }
    /// Fusionne un enregistrement venu du dossier. Faux s'il faut y revenir : son image n'est pas encore là.
    private func take(_ remote: Record) async throws -> Bool {
        let id = remote.id, known = shadows[id]
        high = max(high, remote.latest)
        if let known, known.stamps == remote.stamps, known.gone == remote.gone { return true }
        for _ in 0..<6 {
            switch Form(rawValue: remote.form) {
            case .card:
                let mine = await cloud.slip(id)
                var l = known ?? Record(id: id)
                if let mine, l.gone == nil { l.note(Self.fields(mine), at: l.stamps.isEmpty ? mine.card.touched.timeIntervalSinceReferenceDate : now(), optional: Self.maybe) }
                var sum = l; sum.merge(remote)
                if sum.gone != nil {
                    if mine != nil { await cloud.erase(id) }
                    let names = Jot.make(Card.self, sum.fields.merging(["id": .text(id)]) { a, _ in a }).map(Self.names) ?? []
                    sum.fields = [:]; sum.stamps = [:]; keep(sum); clear(id, names)
                    if remote.gone == nil { try write(sum) }
                    return true
                }
                guard let card = Jot.make(Card.self, sum.fields.merging(["id": .text(id)]) { a, _ in a }) else { return true }
                let missing = Self.names(card).filter { !fm.fileExists(atPath: db.media.appending(path: $0).path) }
                // La carte se montre avec son image, sauf si celle-ci tarde trop.
                if missing.contains(card.picture), !bring(card.picture), Date().timeIntervalSince(late[id] ?? { late[id] = Date(); return Date() }()) < 40 { return false }
                let marks = sum.fields["print"]?.text.flatMap { Data(base64Encoded: $0) }.map { d in d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) } }
                guard await cloud.absorb(Store.Slip(card: card, print: marks, place: sum.fields["place"]?.text), mine) else { continue }
                late[id] = nil; wants.formUnion(missing.filter { !fm.fileExists(atPath: db.media.appending(path: $0).path) })
                if held[id] == nil { held[id] = "-" }
                if let b = sum.fields["body"]?.text, b != held[id] { unread.insert(id) }
                keep(sum); if sum.stamps != remote.stamps { try write(sum) }
                return true
            case .space:
                let mine = await cloud.space(id)
                var l = known ?? Record(id: id, form: remote.form)
                if let mine { l.note(Jot.fields(mine).merging(["off": .flag(false)]) { a, _ in a }, at: l.stamps.isEmpty ? mine.created.timeIntervalSinceReferenceDate : now()) }
                l.merge(remote)
                let new = l.fields["off"]?.flag == true ? nil : Jot.make(Space.self, l.fields)
                // Un espace que cette version ne sait pas lire reste où il est.
                if new == nil, l.fields["off"]?.flag != true { return true }
                guard new == mine else { if await cloud.absorb(new, id, mine) { reorder = true; keep(l); if l.stamps != remote.stamps { try write(l) }; return true }; continue }
                keep(l); if l.stamps != remote.stamps { try write(l) }
                return true
            case .settings, .profile:
                var l = known ?? Record(id: id, form: remote.form); l.merge(remote)
                if remote.form == Form.settings.rawValue { guard await cloud.settings(l.fields) else { return false } } else {
                    if let f = l.fields["face"]?.text, Self.safe(f), !fm.fileExists(atPath: db.media.appending(path: f).path), !bring(f) { wants.insert(f) }
                    guard await cloud.profile(Jot.make(Profile.self, l.fields)) else { return false }
                }
                keep(l)
                if l.stamps != remote.stamps { try write(l) }
                return true
            case nil: return true
            }
        }
        return false
    }
    /// Descend un fichier dans la bibliothèque. Faux s'il est encore en route.
    private func bring(_ n: String) -> Bool {
        guard Self.safe(n), files.contains(n) else { return false }
        let from = place("Fichiers", n), to = db.media.appending(path: n)
        if fm.fileExists(atPath: to.path) { return true }
        if hollow(from) { call(from); return false }
        // Copié à côté puis posé d'un coup : jamais de fichier à moitié.
        let desk = db.media.appending(path: ".\(n).part"); try? fm.removeItem(at: desk)
        do { try fm.copyItem(at: from, to: desk); try fm.moveItem(at: desk, to: to); return true } catch { try? fm.removeItem(at: desk); return false }
    }
    private func fetch() async -> Int {
        for n in wants where bring(n) { wants.remove(n); await cloud.nudge(n) }
        for id in unread {
            guard let h = shadows[id]?.fields["body"]?.text, h != held[id] else { unread.remove(id); continue }
            let n = "\(id)-\(h).z", u = place("Textes", n)
            guard texts.contains(n) else { continue }
            if hollow(u) { call(u); continue }
            guard let z = try? Data(contentsOf: u), let raw = try? (z as NSData).decompressed(using: .lzfse) as Data, let b = try? JSONDecoder().decode(Corpus.self, from: raw) else { continue }
            await cloud.absorb(b, id, h); held[id] = h; unread.remove(id)
            wants.formUnion(b.files.filter { Self.safe($0) && !fm.fileExists(atPath: db.media.appending(path: $0).path) })
        }
        return wants.filter(files.contains).count + unread.filter { id in shadows[id]?.fields["body"]?.text.map { texts.contains("\(id)-\($0).z") } ?? false }.count
    }

    // MARK: État

    /// Ce qu'iCloud n'a pas encore fini d'envoyer.
    private func rising() -> (Int, String?) {
        var trouble: String?
        for p in sent {
            guard let v = try? root.appending(path: p).resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemIsUploadedKey, .ubiquitousItemUploadingErrorKey]), v.isUbiquitousItem == true else { sent.remove(p); continue }
            if v.ubiquitousItemIsUploaded == true { sent.remove(p) } else if let e = v.ubiquitousItemUploadingError { trouble = e.code == NSUbiquitousFileNotUploadedDueToQuotaError ? "Ton espace iCloud est plein" : nil }
        }
        return (sent.count, trouble)
    }
    private func greet() throws {
        guard Date().timeIntervalSince(greeted) > 600 else { return }
        greeted = Date()
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        try e.encode(Cloud.Peer(id: me, name: Host.current().localizedName ?? "Mac", at: Date())).write(to: place("Macs", me + ".json"), options: .atomic)
    }
    private func neighbours() -> [Cloud.Peer] {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return ((try? fm.contentsOfDirectory(atPath: place("Macs").path)) ?? []).filter { $0.hasSuffix(".json") && $0 != me + ".json" }.compactMap { n in let u = place("Macs", n); return hollow(u) ? { call(u); return nil }() : (try? Data(contentsOf: u)).flatMap { try? d.decode(Cloud.Peer.self, from: $0) } }.sorted { $0.at > $1.at }
    }
}
