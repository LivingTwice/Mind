import Foundation
import SQLite3

/// SQLite en mode WAL. Le texte de l'utilisateur passe toujours par des paramètres liés.
final class Database: @unchecked Sendable {
    enum Value { case text(String), real(Double), int(Int), blob(Data), null }
    struct Failure: LocalizedError { let errorDescription: String? }

    private var db: OpaquePointer?
    private let lock = NSRecursiveLock()
    /// Une seconde connexion, pour lire sans jamais attendre une écriture en cours.
    private var glass: OpaquePointer?
    private let gate = NSRecursiveLock()
    /// Une troisième, pour fouiller les livres entiers sans faire attendre le reste.
    private var lamp: OpaquePointer?
    private let wick = NSRecursiveLock()
    let folder: URL
    let media: URL

    /// Cette adresse est-elle déjà gardée ? Demandé par le coursier du navigateur, qui ne fait que lire.
    static func holds(_ address: String, in folder: URL) -> Bool {
        var db: OpaquePointer?, ask: OpaquePointer?; defer { sqlite3_finalize(ask); sqlite3_close(db) }
        guard sqlite3_open_v2(folder.appending(path: "Library.sqlite").path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return false }
        sqlite3_busy_timeout(db, 200)
        guard sqlite3_prepare_v2(db, "SELECT 1 FROM cards WHERE json_extract(json,'$.url')=? AND json_extract(json,'$.kind')<>'highlight' AND json_extract(json,'$.deleted') IS NULL LIMIT 1", -1, &ask, nil) == SQLITE_OK else { return false }
        sqlite3_bind_text(ask, 1, address, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        return sqlite3_step(ask) == SQLITE_ROW
    }

    init(folder: URL) throws {
        self.folder = folder
        media = folder.appending(path: "Media", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard sqlite3_open_v2(folder.appending(path: "Library.sqlite").path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else { throw failure }
        sqlite3_busy_timeout(db, 4000)
        try script("""
        PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;
        CREATE TABLE IF NOT EXISTS cards(id TEXT PRIMARY KEY, json TEXT NOT NULL, touched REAL) WITHOUT ROWID;
        CREATE TABLE IF NOT EXISTS bodies(id TEXT PRIMARY KEY, json TEXT NOT NULL) WITHOUT ROWID;
        CREATE TABLE IF NOT EXISTS prints(id TEXT PRIMARY KEY, data BLOB NOT NULL) WITHOUT ROWID;
        CREATE TABLE IF NOT EXISTS looks(id TEXT PRIMARY KEY, file TEXT NOT NULL, tone INTEGER NOT NULL, data BLOB NOT NULL) WITHOUT ROWID;
        CREATE TABLE IF NOT EXISTS sync(id TEXT PRIMARY KEY, json TEXT NOT NULL, held TEXT NOT NULL) WITHOUT ROWID;
        CREATE TABLE IF NOT EXISTS prefs(key TEXT PRIMARY KEY, value TEXT) WITHOUT ROWID;
        CREATE VIRTUAL TABLE IF NOT EXISTS words USING fts5(id UNINDEXED, title, tags, body, extra, tokenize='unicode61 remove_diacritics 2', prefix='2 3 4');
        """)
        guard sqlite3_open_v2(folder.appending(path: "Library.sqlite").path, &glass, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else { throw failure }
        sqlite3_busy_timeout(glass, 4000)
        guard sqlite3_open_v2(folder.appending(path: "Library.sqlite").path, &lamp, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else { throw failure }
        sqlite3_busy_timeout(lamp, 4000)
    }
    deinit { sqlite3_close(lamp); sqlite3_close(glass); sqlite3_close(db) }

    private var failure: Failure { Failure(errorDescription: String(cString: sqlite3_errmsg(db))) }
    private func script(_ sql: String) throws { if sqlite3_exec(db, sql, nil, nil, nil) != SQLITE_OK { throw failure } }

    @discardableResult
    func run(_ sql: String, _ args: [Value] = [], row: ((OpaquePointer) -> Void)? = nil) throws -> Int { try step(db, lock, sql, args, row) }
    private func read(_ sql: String, _ args: [Value] = [], row: @escaping (OpaquePointer) -> Void) throws { _ = try step(glass, gate, sql, args, row) }
    private func step(_ db: OpaquePointer?, _ lock: NSRecursiveLock, _ sql: String, _ args: [Value], _ row: ((OpaquePointer) -> Void)?) throws -> Int {
        lock.lock(); defer { lock.unlock() }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { throw failure }
        defer { sqlite3_finalize(stmt) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, arg) in args.enumerated() {
            let n = Int32(i + 1)
            switch arg {
            case .text(let s): sqlite3_bind_text(stmt, n, s, Int32(s.utf8.count), transient)
            case .real(let d): sqlite3_bind_double(stmt, n, d)
            case .int(let v): sqlite3_bind_int64(stmt, n, Int64(v))
            case .blob(let d): _ = d.withUnsafeBytes { sqlite3_bind_blob(stmt, n, $0.baseAddress, Int32(d.count), transient) }
            case .null: sqlite3_bind_null(stmt, n)
            }
        }
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW: row?(stmt)
            case SQLITE_DONE: return Int(sqlite3_changes(db))
            default: throw failure
            }
        }
    }
    func transaction(_ work: () throws -> Void) throws {
        lock.lock(); defer { lock.unlock() }
        try script("BEGIN IMMEDIATE")
        do { try work(); try script("COMMIT") } catch { try? script("ROLLBACK"); throw error }
    }
    private static func string(_ s: OpaquePointer, _ i: Int32) -> String { sqlite3_column_text(s, i).map { String(cString: $0) } ?? "" }

    // MARK: Cartes

    func allCards() throws -> [Card] {
        var raw: [String] = []
        try read("SELECT json FROM cards") { raw.append(Self.string($0, 0)) }
        let texts = raw
        // Le décodage JSON domine l'ouverture : on le répartit sur les cœurs.
        var out = [Card?](repeating: nil, count: texts.count)
        out.withUnsafeMutableBufferPointer { buffer in
            nonisolated(unsafe) let base = buffer.baseAddress
            let stride = 64
            DispatchQueue.concurrentPerform(iterations: (texts.count + stride - 1) / stride) { chunk in
                let decoder = JSONDecoder()
                for i in (chunk * stride)..<min(texts.count, (chunk + 1) * stride) { base?[i] = try? decoder.decode(Card.self, from: Data(texts[i].utf8)) }
            }
        }
        return out.compactMap { $0 }
    }
    /// `stale` : les cartes dont les mots ont changé. Réindexer un livre entier pour une simple épingle coûterait bien trop cher.
    func write(_ cards: [Card], stale: Set<String>) throws {
        let encoder = JSONEncoder()
        try transaction {
            for c in cards {
                let json = String(decoding: try encoder.encode(c), as: UTF8.self)
                try run("INSERT OR REPLACE INTO cards VALUES(?,?,?)", [.text(c.id), .text(json), .real(c.touched.timeIntervalSince1970)])
                if stale.contains(c.id) { var own = Corpus(); try run(Self.bodySQL, [.text(c.id)]) { own = Self.corpus($0) }; try index(c, own) }
            }
        }
    }
    private static let bodySQL = "SELECT json FROM bodies WHERE id=?"
    private static func corpus(_ s: OpaquePointer) -> Corpus { (try? JSONDecoder().decode(Corpus.self, from: Data(string(s, 0).utf8))) ?? Corpus() }
    private func index(_ c: Card, _ body: Corpus) throws {
        try run("DELETE FROM words WHERE id=?", [.text(c.id)])
        let extra = ([c.author, c.memo, c.tldr, c.domain, c.origin == c.domain ? "" : c.origin, c.kind.label] + c.facts.values + c.lists.values.flatMap { $0 } + c.objects + body.marks).joined(separator: "\n")
        try run("INSERT INTO words VALUES(?,?,?,?,?)", [.text(c.id), .text(c.name), .text(c.allTags.joined(separator: " , ")),
                                                          .text([c.text.stripped, body.text, body.ocr].joined(separator: "\n")), .text(extra)])
    }
    func erase(_ id: String) throws {
        try transaction {
            for table in ["cards", "bodies", "prints", "looks", "words"] { try run("DELETE FROM \(table) WHERE id=?", [.text(id)]) }
            try run("UPDATE sync SET held=? WHERE id=?", [.text(Self.lost), .text(id)])
        }
    }
    /// Effacé ici, pas encore annoncé aux autres Macs. L'app peut se fermer entre-temps.
    static let lost = "×"
    func drop(_ id: String) { _ = try? run("UPDATE sync SET held=? WHERE id=?", [.text(Self.lost), .text(id)]) }
    func body(_ id: String) -> Corpus {
        var out = Corpus()
        try? read(Self.bodySQL, [.text(id)]) { out = Self.corpus($0) }
        return out
    }
    func setBody(_ id: String, _ body: Corpus, card: Card?, held: String = "") throws {
        let json = String(decoding: try JSONEncoder().encode(body), as: UTF8.self)
        try transaction {
            try run("INSERT OR REPLACE INTO bodies VALUES(?,?)", [.text(id), .text(json)])
            if let card { try index(card, body) }
            // Un texte écrit ici attend son envoi, même si l'app se ferme avant.
            try run("UPDATE sync SET held=? WHERE id=?", [.text(held), .text(id)])
        }
    }

    // MARK: Empreintes visuelles

    func setPrint(_ id: String, _ values: [Float]) throws {
        try run("INSERT OR REPLACE INTO prints VALUES(?,?)", [.text(id), .blob(values.withUnsafeBytes { Data($0) })])
    }
    func prints() -> [String: [Float]] {
        var out: [String: [Float]] = [:]
        try? read("SELECT id,data FROM prints") { s in
            guard let p = sqlite3_column_blob(s, 1) else { return }
            let n = Int(sqlite3_column_bytes(s, 1)) / 4
            out[Self.string(s, 0)] = Array(UnsafeBufferPointer(start: p.assumingMemoryBound(to: Float.self), count: n))
        }
        return out
    }

    /// L'ambiance d'une image. Elle ne voyage pas entre les Macs : chacun la retrouve en la regardant.
    func setLook(_ id: String, _ l: Look) throws {
        try run("INSERT OR REPLACE INTO looks VALUES(?,?,?,?)", [.text(id), .text(l.file), .int(l.hues.count * 1000 + l.mood.count), .blob((l.hues + l.mood + l.print).withUnsafeBytes { Data($0) })])
    }
    func looks() -> [String: Look] {
        var out: [String: Look] = [:]
        try? read("SELECT id,file,tone,data FROM looks") { s in
            guard let p = sqlite3_column_blob(s, 3) else { return }
            let all = Array(UnsafeBufferPointer(start: p.assumingMemoryBound(to: Float.self), count: Int(sqlite3_column_bytes(s, 3)) / 4)), t = Int(sqlite3_column_int64(s, 2)), h = t / 1000, m = t % 1000
            guard all.count > h + m else { return }
            out[Self.string(s, 0)] = Look(file: Self.string(s, 1), print: Array(all[(h + m)...]), hues: Array(all[..<h]), mood: Array(all[h..<(h + m)]))
        }
        return out
    }

    // MARK: Dans les pages

    /// Les cartes dont le texte contient chacun de ces mots, sous l'une de ses écritures, des plus parlantes aux moins.
    func pages(_ words: [[String]]) -> [(row: Int, id: String)] {
        var out: [(Int, String)] = []
        let all = words.map { "(" + $0.map { "\"\($0.replacingOccurrences(of: "\"", with: " "))\"" }.joined(separator: " OR ") + ")" }.joined(separator: " AND ")
        _ = try? step(lamp, wick, "SELECT rowid, id FROM words WHERE words MATCH ? ORDER BY rank LIMIT 400", [.text("{body} : (" + all + ")")]) { s in out.append((Int(sqlite3_column_int64(s, 0)), Self.string(s, 1))) }
        return out
    }
    func page(_ row: Int) -> String {
        var out = ""
        _ = try? step(lamp, wick, "SELECT body FROM words WHERE rowid=?", [.int(row)]) { out = Self.string($0, 0) }
        return out
    }
    /// Les mots lus sur chaque image.
    func seen() -> [String: String] {
        var out: [String: String] = [:]
        _ = try? step(lamp, wick, "SELECT id, json_extract(json, '$.ocr') FROM bodies WHERE json_extract(json, '$.ocr') <> ''", []) { out[Self.string($0, 0)] = Self.string($0, 1) }
        return out
    }

    // MARK: Synchronisation

    /// Ce qui a été échangé en dernier pour chaque enregistrement, et l'empreinte du texte détenu ici.
    func records() -> [(record: Record, held: String)] {
        var raw: [(String, String)] = []
        try? run("SELECT json, held FROM sync") { raw.append((Self.string($0, 0), Self.string($0, 1))) }
        return raw.compactMap { r in (try? JSONDecoder().decode(Record.self, from: Data(r.0.utf8))).map { ($0, r.1) } }
    }
    func setLeaf(_ leaf: Record, held: String) { if let d = leaf.data() { _ = try? run("INSERT OR REPLACE INTO sync VALUES(?,?,?)", [.text(leaf.id), .text(String(decoding: d, as: UTF8.self)), .text(held)]) } }

    // MARK: Réglages

    func pref(_ key: String) -> String? {
        var out: String?
        try? read("SELECT value FROM prefs WHERE key=?", [.text(key)]) { out = Self.string($0, 0) }
        return out
    }
    func setPref(_ key: String, _ value: String) { _ = try? run("INSERT OR REPLACE INTO prefs VALUES(?,?)", [.text(key), .text(value)]) }
}
