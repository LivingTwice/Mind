import Foundation

/// Une recherche se compose de jetons validés et d'un texte libre en cours de frappe.
struct Token: Identifiable, Equatable, Hashable, Codable {
    enum Form: String, Codable { case kind, tag, color, date, site, state, text, like, object, words, format }
    var form: Form
    var value: String
    var label: String
    var not = false
    var id: String { "\(not ? "-" : "")\(form.rawValue):\(value)" }

    static func kind(_ k: Kind) -> Token { Token(form: .kind, value: k.rawValue, label: k.plural) }
    static func tag(_ t: String) -> Token { Token(form: .tag, value: t.folded, label: t) }
    static func like(_ c: Card) -> Token { Token(form: .like, value: c.id, label: "Dans l’esprit de « \(c.name.clipped(28)) »") }
    static func color(_ hex: String, _ label: String? = nil) -> Token { Token(form: .color, value: hex, label: label ?? hex) }

    /// Écriture textuelle, relue à l'identique par `Query.parse`.
    var source: String {
        let sign = not ? "-" : ""
        return switch form {
        case .kind: sign + "type:" + value
        case .tag: sign + "#\"" + value + "\""
        case .color: sign + "couleur:" + value
        case .date: sign + "date:" + value
        case .site: sign + "site:" + value
        case .state: sign + "est:" + value
        case .text: sign + "\"" + value + "\""
        case .like: sign + "comme:" + value
        case .object: sign + "objet:\"" + value + "\""
        case .words: sign + "texte:\"" + value + "\""
        case .format: sign + "format:" + value
        }
    }
}

struct Query: Equatable {
    var tokens: [Token] = []
    var text = ""
    var isEmpty: Bool { tokens.isEmpty && text.clean.isEmpty }
    /// « chats || chiens » : chaque côté se cherche avec les mêmes jetons.
    var rule: String { sides.map { t in (tokens.map(\.source) + [t]).filter { !$0.isEmpty }.joined(separator: " ") }.joined(separator: " || ") }
    var sides: [String] { let s = text.components(separatedBy: "||").map(\.clean).filter { !$0.isEmpty }; return s.isEmpty ? [text.clean.trimmingCharacters(in: CharacterSet(charactersIn: "| "))] : s }

    static let states: [(value: String, label: String, words: [String])] = [
        ("todo", "Tâches", ["taches", "todo", "todos", "a faire"]), ("wanted", "Plus tard", ["plus tard", "a lire", "a voir", "a ecouter", "a visiter", "a acheter", "a cuisiner", "watchlist"]),
        ("done", "Terminé", ["lu", "lus", "vu", "vus", "termine", "ecoute", "fait"]), ("pinned", "Top of Mind", ["top of mind", "epingle", "en tete"]),
        ("hidden", "Cartes cachées", ["cache", "caches", "prive", "hidden"]), ("trash", "Corbeille", ["corbeille", "trash", "oublies"]),
        ("untagged", "Sans tag", ["sans tag", "sans tags"])
    ]

    /// Reconnaît les jetons dans une phrase et laisse le reste en texte libre.
    static func parse(_ raw: String) -> Query {
        // Une alternative reste entière : chaque côté sera relu à part.
        if raw.contains("||") { return Query(text: raw.clean) }
        var q = Query()
        var rest: [String] = []
        var s = " " + dated(raw.clean.replacingOccurrences(of: "«", with: "\"").replacingOccurrences(of: "»", with: "\"")) + " "
        for (words, make) in phrases {
            for w in words {
                while let r = s.range(of: " \(w) ", options: [.caseInsensitive, .diacriticInsensitive]) {
                    if let t = make(w) { q.add(t) }
                    s.replaceSubrange(r, with: " ")
                }
            }
        }
        for m in s.matches("(-?)(?:(\\p{L}+):)?(#?)(?:\"([^\"]*)\"|(\\S+))") {
            let not = m[1] == "-", key = m[2].folded, value = m[4].isEmpty ? m[5] : m[4]
            guard !value.isEmpty else { continue }
            var t: Token?
            switch key {
            case "type": t = Kind.allCases.first { $0.rawValue == value.folded || $0.aliases.contains(value.folded) }.map(Token.kind)
            case "couleur", "color": t = value.hasPrefix("#") ? .color(value.uppercased(), Pigment.name(value)) : Pigment.named(value.folded).map { .color($0.hex, $0.name) }
            case "site": t = Token(form: .site, value: value.folded, label: value)
            case "tag": t = .tag(value)
            case "date": t = date(value)
            case "est": t = states.first { $0.value == value }.map { Token(form: .state, value: $0.value, label: $0.label) }
            case "objet", "object": t = Token(form: .object, value: value.folded, label: value)
            case "texte", "text": t = Token(form: .words, value: value, label: value)
            case "format": t = Token(form: .format, value: value.folded.trimmingCharacters(in: CharacterSet(charactersIn: ".")), label: value.uppercased())
            case "comme": t = Token(form: .like, value: value, label: "Dans le même esprit")
            default:
                if m[3] == "#" {
                    t = value.range(of: "^[0-9a-fA-F]{6}$", options: .regularExpression) != nil && value.contains(where: \.isNumber) ? .color("#" + value.uppercased(), Pigment.name(value)) : .tag(value)
                } else if !m[4].isEmpty {
                    t = Token(form: .text, value: value, label: value)
                } else if not {
                    t = lone(value) ?? Token(form: .text, value: value, label: value)
                }
            }
            if var t { t.not = not; q.add(t) } else { rest.append(m[0].clean) }
        }
        q.text = rest.joined(separator: " ")
        return q
    }
    /// Une carte n'a qu'une catégorie, et qu'un jour où elle est arrivée : en choisir une autre remplace la première, à la même place. Les « sans … » et le reste se cumulent.
    mutating func add(_ t: Token) {
        guard !tokens.contains(where: { $0.id == t.id }) else { return }
        if [.kind, .date].contains(t.form), !t.not, let i = tokens.firstIndex(where: { $0.form == t.form && !$0.not }) { tokens[i] = t } else { tokens.append(t) }
    }

    /// Un mot seul peut désigner un type, une couleur, une période ou un état.
    static func lone(_ word: String) -> Token? {
        let w = word.folded
        if let k = Kind.allCases.first(where: { $0.aliases.contains(w) }) { return .kind(k) }
        if w == "musique" || w == "music" { return Token(form: .kind, value: "music", label: "Musique") }
        if let c = Pigment.named(w), w.count > 2 { return .color(c.hex, c.name) }
        if let s = states.first(where: { $0.words.contains(w) }) { return Token(form: .state, value: s.value, label: s.label) }
        return date(w)
    }
    private static let phrases: [([String], (String) -> Token?)] = [
        (["à lire", "à voir", "à regarder", "à écouter", "à visiter", "plus tard"], { _ in Token(form: .state, value: "wanted", label: "Plus tard") }),
        (["sans tags", "sans tag"], { _ in Token(form: .state, value: "untagged", label: "Sans tag") }),
        (["top of mind"], { _ in Token(form: .state, value: "pinned", label: "Top of Mind") })
    ]
    /// Ce qui ne peut être qu'une date devient un jeton. Ce qui est entre guillemets ou après deux-points n'est pas touché.
    private static func dated(_ s: String) -> String {
        guard !s.contains("\"") else { return s.components(separatedBy: "\"").enumerated().map { i, t in i % 2 == 0 && !t.hasSuffix(":") ? dated(t) : t }.joined(separator: "\"") }
        let w = s.components(separatedBy: " "), sure = When.hits(w).filter(\.sure); guard !sure.isEmpty else { return s }
        var out: [String] = [], i = 0
        for h in sure { out += w[i..<h.words.lowerBound]; out.append("date:" + h.value); i = h.words.upperBound }
        return (out + w[i...]).joined(separator: " ")
    }
    /// Les dates possibles d'un texte, et ce qu'il en reste sans elles : « chats décembre 2024 ».
    static func dates(_ s: String) -> [(token: Token, words: Set<String>, rest: String)] {
        let w = s.components(separatedBy: " ")
        return When.hits(w).compactMap { h in date(h.value).map { ($0, Set(w[h.words].flatMap { $0.folded.words }), (w[..<h.words.lowerBound] + w[h.words.upperBound...]).joined(separator: " ").clean) } }
    }
    static func date(_ word: String) -> Token? { When.read(word).map { Token(form: .date, value: $0.value, label: When.label($0.value)) } }
    static func interval(_ w: String) -> DateInterval? { When.span(w) }
}
