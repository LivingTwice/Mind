import Foundation

/// Une recherche se compose de jetons validés et d'un texte libre en cours de frappe.
struct Token: Identifiable, Equatable, Hashable, Codable {
    enum Form: String, Codable { case kind, tag, color, date, site, state, text, like }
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
        }
    }
}

struct Query: Equatable {
    var tokens: [Token] = []
    var text = ""
    var isEmpty: Bool { tokens.isEmpty && text.clean.isEmpty }
    var rule: String { (tokens.map(\.source) + [text.clean]).filter { !$0.isEmpty }.joined(separator: " ") }

    static let states: [(value: String, label: String, words: [String])] = [
        ("todo", "Tâches", ["taches", "todo", "todos", "a faire"]), ("wanted", "Plus tard", ["plus tard", "a lire", "a voir", "a ecouter", "a visiter", "a acheter", "a cuisiner", "watchlist"]),
        ("done", "Terminé", ["lu", "lus", "vu", "vus", "termine", "ecoute", "fait"]), ("pinned", "Top of Mind", ["top of mind", "epingle", "en tete"]),
        ("hidden", "Cartes cachées", ["cache", "caches", "prive", "hidden"]), ("trash", "Corbeille", ["corbeille", "trash", "oublies"]),
        ("untagged", "Sans tag", ["sans tag", "sans tags"])
    ]

    /// Reconnaît les jetons dans une phrase et laisse le reste en texte libre.
    static func parse(_ raw: String) -> Query {
        var q = Query()
        var rest: [String] = []
        var s = " " + raw.clean.replacingOccurrences(of: "«", with: "\"").replacingOccurrences(of: "»", with: "\"") + " "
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
    /// Une carte n'a qu'une catégorie : en choisir une autre remplace la première, à la même place. Les « sans … » et le reste se cumulent.
    mutating func add(_ t: Token) {
        guard !tokens.contains(where: { $0.id == t.id }) else { return }
        if t.form == .kind, !t.not, let i = tokens.firstIndex(where: { $0.form == .kind && !$0.not }) { tokens[i] = t } else { tokens.append(t) }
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
        (["la semaine dernière", "semaine dernière"], { _ in date("semaine-1") }), (["cette semaine"], { _ in date("semaine") }),
        (["le mois dernier", "mois dernier"], { _ in date("mois-1") }), (["ce mois-ci", "ce mois"], { _ in date("mois") }),
        (["l'année dernière", "l’année dernière", "an dernier"], { _ in date("annee-1") }), (["cette année"], { _ in date("annee") }),
        (["aujourd'hui", "aujourd’hui"], { _ in date("aujourdhui") }),
        (["à lire", "à voir", "à regarder", "à écouter", "à visiter", "plus tard"], { _ in Token(form: .state, value: "wanted", label: "Plus tard") }),
        (["sans tags", "sans tag"], { _ in Token(form: .state, value: "untagged", label: "Sans tag") }),
        (["top of mind"], { _ in Token(form: .state, value: "pinned", label: "Top of Mind") })
    ]
    static let months = ["janvier", "fevrier", "mars", "avril", "mai", "juin", "juillet", "aout", "septembre", "octobre", "novembre", "decembre"]

    static func date(_ word: String) -> Token? {
        let w = word.folded
        let label: String
        switch w {
        case "aujourdhui", "today": label = "Aujourd’hui"
        case "hier", "yesterday": label = "Hier"
        case "semaine": label = "Cette semaine"
        case "semaine-1": label = "La semaine dernière"
        case "mois": label = "Ce mois-ci"
        case "mois-1": label = "Le mois dernier"
        case "annee": label = "Cette année"
        case "annee-1": label = "L’année dernière"
        default:
            if months.contains(w) { label = word.capitalized }
            else if w.range(of: "^(19|20)\\d\\d(-\\d\\d(-\\d\\d)?)?$", options: .regularExpression) != nil { label = word }
            else { return nil }
        }
        return Token(form: .date, value: w, label: label)
    }
    static func interval(_ w: String) -> DateInterval? {
        var cal = Calendar(identifier: .gregorian); cal.firstWeekday = 2; cal.timeZone = .current
        let now = Date()
        func unit(_ u: Calendar.Component, _ back: Int) -> DateInterval? { cal.date(byAdding: u, value: -back, to: now).flatMap { cal.dateInterval(of: u, for: $0) } }
        switch w {
        case "aujourdhui", "today": return unit(.day, 0)
        case "hier", "yesterday": return unit(.day, 1)
        case "semaine": return unit(.weekOfYear, 0)
        case "semaine-1": return unit(.weekOfYear, 1)
        case "mois": return unit(.month, 0)
        case "mois-1": return unit(.month, 1)
        case "annee": return unit(.year, 0)
        case "annee-1": return unit(.year, 1)
        default:
            if let m = months.firstIndex(of: w) {
                let year = cal.component(.year, from: now) - (m + 1 > cal.component(.month, from: now) ? 1 : 0)
                return cal.date(from: DateComponents(year: year, month: m + 1)).flatMap { cal.dateInterval(of: .month, for: $0) }
            }
            let p = w.split(separator: "-").compactMap { Int($0) }
            guard let y = p.first else { return nil }
            let d = cal.date(from: DateComponents(year: y, month: p.count > 1 ? p[1] : 1, day: p.count > 2 ? p[2] : 1))
            return d.flatMap { cal.dateInterval(of: p.count > 2 ? .day : p.count > 1 ? .month : .year, for: $0) }
        }
    }
}
