import Foundation

/// Une valeur quelconque, telle qu'elle voyage.
enum Jot: Codable, Equatable, Sendable {
    case null, flag(Bool), number(Double), text(String), list([Jot]), map([String: Jot])
    init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if c.decodeNil() { self = .null } else if let v = try? c.decode(Bool.self) { self = .flag(v) } else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .text(v) } else if let v = try? c.decode([Jot].self) { self = .list(v) } else { self = .map(try c.decode([String: Jot].self)) }
    }
    func encode(to e: Encoder) throws {
        var c = e.singleValueContainer()
        switch self {
        case .null: try c.encodeNil(); case .flag(let v): try c.encode(v); case .number(let v): try c.encode(v)
        case .text(let v): try c.encode(v); case .list(let v): try c.encode(v); case .map(let v): try c.encode(v)
        }
    }
    var texts: [String] { if case .list(let l) = self { l.compactMap { if case .text(let s) = $0 { s } else { nil } } } else { [] } }
    var text: String? { if case .text(let s) = self { s } else { nil } }
    var flag: Bool? { if case .flag(let b) = self { b } else { nil } }
    /// Un ordre quelconque mais le même partout, pour départager deux changements simultanés.
    fileprivate var rank: String { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; return (try? e.encode([self])).map { String(decoding: $0, as: UTF8.self) } ?? "" }

    static func fields<T: Encodable>(_ v: T) -> [String: Jot] { (try? JSONEncoder().encode(v)).flatMap { try? JSONDecoder().decode([String: Jot].self, from: $0) } ?? [:] }
    static func make<T: Decodable>(_ type: T.Type, _ fields: [String: Jot]) -> T? { (try? JSONEncoder().encode(fields)).flatMap { try? JSONDecoder().decode(type, from: $0) } }
}

/// Un enregistrement partagé entre plusieurs Macs. Chaque champ porte l'heure de son dernier changement : le plus récent l'emporte, champ par champ. Deux personnes, ou deux Macs, qui retouchent la même carte ne s'effacent donc pas l'un l'autre.
struct Record: Codable, Equatable, Sendable {
    var id: String
    /// « carte », « espace », « réglages » ou « profil ».
    var form = "carte"
    var fields: [String: Jot] = [:]
    /// « titre » pour un champ entier, « tags#voyage » pour un élément de liste. Négatif : élément retiré.
    var stamps: [String: Double] = [:]
    /// Effacé pour de bon. Rien ne le ramène.
    var gone: Double?

    /// Ces listes se fusionnent élément par élément.
    static let loose: Set = ["tags", "links", "members", "excluded"]
    var latest: Double { max(gone ?? 0, stamps.values.map(abs).max() ?? 0) }

    /// Relève ce qui a changé ici. `optional` : les champs qui disparaissent quand ils sont vides. Un champ inconnu, venu d'une version plus récente, reste intact.
    mutating func note(_ now: [String: Jot], at t: Double, optional: Set<String> = []) {
        for k in Set(now.keys).union(optional) {
            let a = fields[k] ?? .null, b = now[k] ?? .null
            guard a != b || stamps[k] == nil && !Self.loose.contains(k) && b != .null else { continue }
            if Self.loose.contains(k) {
                let was = Set(a.texts), new = Set(b.texts)
                for e in new.subtracting(was) { stamps[k + "#" + e] = t }
                for e in was.subtracting(new) { stamps[k + "#" + e] = -t }
            } else { stamps[k] = t }
            fields[k] = b
        }
    }
    /// L'ordre des fusions ne change rien au résultat, et refaire une fusion non plus.
    mutating func merge(_ o: Record) {
        if let g = o.gone { gone = max(gone ?? 0, g) }
        for (k, t) in o.stamps where !k.contains("#") {
            let mine = stamps[k] ?? 0
            if t > mine || t == mine && (o.fields[k] ?? .null).rank > (fields[k] ?? .null).rank { fields[k] = o.fields[k] ?? .null; stamps[k] = t }
        }
        for k in Self.loose {
            let head = k + "#"; var touched = false
            for (e, t) in o.stamps where e.hasPrefix(head) { let mine = stamps[e] ?? 0; if abs(t) > abs(mine) || abs(t) == abs(mine) && t > mine { stamps[e] = t; touched = true } }
            guard touched else { if fields[k] == nil, o.fields[k] != nil { fields[k] = .list([]) }; continue }
            var seen = Set<String>()
            let all = (fields[k] ?? .null).texts + (o.fields[k] ?? .null).texts + stamps.keys.filter { $0.hasPrefix(head) }.map { String($0.dropFirst(head.count)) }.sorted()
            fields[k] = .list(all.filter { (stamps[head + $0] ?? 0) > 0 && seen.insert($0).inserted }.map(Jot.text))
        }
    }
    func data() -> Data? { let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]; return try? e.encode(self) }
}
