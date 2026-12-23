import Foundation
import CryptoKit

extension String {
    var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var folded: String {
        let s = folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "fr_FR"))
        // L'apostrophe et les espaces de la typographie valent celles du clavier.
        guard s.unicodeScalars.contains(where: { $0.value == 0x2019 || $0.value == 0xA0 || $0.value == 0x202F }) else { return s }
        var out = String.UnicodeScalarView(); for u in s.unicodeScalars { out.append(u.value == 0x2019 ? "'" : u.value == 0xA0 || u.value == 0x202F ? " " : u) }
        return String(out)
    }
    var words: [String] { split { !$0.isLetter && !$0.isNumber }.map(String.init) }

    /// Texte sans marques Markdown, pour les titres et les aperçus.
    var stripped: String {
        var s = self
        for (pattern, value) in Self.marks { s = s.replacingOccurrences(of: pattern, with: value, options: .regularExpression) }
        return s.clean
    }
    private static let marks: [(String, String)] = [
        ("(?m)^\\s*(#{1,6}|>|[-*+]( \\[[ xX]\\])?|\\d+[.)])\\s+", ""),
        ("!\\[([^\\]]*)\\]\\([^)]*\\)", ""),
        ("\\[\\[([^\\]|]*)(\\|[^\\]]*)?\\]\\]", "$1"),
        // Une source citée ou un renvoi ne se lisent pas dans un aperçu.
        (" ?\\[([^\\[\\]\\n@]*[\\s;])?-?@[^\\[\\]\\n]+\\](?!\\()| ?\\[#(fig|tab|sec|chap):[^\\]\\n]+\\]", ""),
        ("\\[([^\\]]*)\\]\\([^)]*\\)", "$1"),
        ("(\\*\\*|__|~~|`|==)", ""),
        ("(?<!\\w)[*_](\\S[^*_]*)[*_](?!\\w)", "$1")
    ]

    /// Empreinte stable entre deux lancements, contrairement à hashValue.
    var stableHash: UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for b in utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return h
    }
    var webURL: URL? {
        let s = clean
        guard !s.contains(where: \.isWhitespace), let url = URL(string: s), let host = url.host(), host.contains("."),
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url
    }
    /// Accepte aussi « exemple.fr/page » tapé sans protocole.
    var looseURL: URL? {
        if let url = webURL { return url }
        let s = clean
        guard s.range(of: "^([a-z0-9-]+\\.)+(com|fr|org|net|io|co|app|dev|eu|be|ch|ca|uk|de|it|es|me|tv|ai|info|studio|design)(/\\S*)?$", options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
        return URL(string: "https://" + s)
    }
    /// Une suite de codes hexadécimaux devient une palette.
    var hexCodes: [String]? {
        let parts = split { $0.isWhitespace || $0 == "," || $0 == ";" }.map(String.init)
        guard (1...12).contains(parts.count), parts.allSatisfy({ $0.range(of: "^#([0-9a-fA-F]{6}|[0-9a-fA-F]{3})$", options: .regularExpression) != nil }) else { return nil }
        return parts.map { p in
            let raw = p.dropFirst().uppercased()
            return "#" + (raw.count == 3 ? raw.map { "\($0)\($0)" }.joined() : raw)
        }
    }
    func matches(_ pattern: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        let ns = self as NSString
        return re.matches(in: self, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
        }
    }
    func first(_ pattern: String) -> String? {
        guard let m = matches(pattern).first else { return nil }
        return m.count > 1 ? m[1] : m[0]
    }
    func clipped(_ n: Int) -> String {
        guard count > n else { return self }
        let cut = prefix(n)
        return (cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? String(cut)) + "…"
    }
}

extension String {
    private static let entities: [String: String] = [
        "amp": "&", "quot": "\"", "apos": "'", "lt": "<", "gt": ">", "nbsp": " ", "rsquo": "’", "lsquo": "‘", "ldquo": "“", "rdquo": "”", "laquo": "«", "raquo": "»", "hellip": "…", "mdash": "—", "ndash": "–", "bull": "•", "middot": "·", "euro": "€", "copy": "©", "reg": "®", "trade": "™", "deg": "°", "times": "×", "shy": "", "ensp": " ", "emsp": " ", "thinsp": " ",
        "eacute": "é", "egrave": "è", "ecirc": "ê", "euml": "ë", "agrave": "à", "acirc": "â", "aacute": "á", "auml": "ä", "ccedil": "ç", "icirc": "î", "iuml": "ï", "iacute": "í", "ocirc": "ô", "ouml": "ö", "oacute": "ó", "ugrave": "ù", "ucirc": "û", "uuml": "ü", "uacute": "ú", "ntilde": "ñ", "oelig": "œ", "aelig": "æ", "szlig": "ß",
        "Eacute": "É", "Egrave": "È", "Ecirc": "Ê", "Agrave": "À", "Acirc": "Â", "Ccedil": "Ç", "Icirc": "Î", "Ocirc": "Ô", "OElig": "Œ", "Ouml": "Ö", "Uuml": "Ü"
    ]
    var unescaped: String { decoded.replacingOccurrences(of: "[ \\t]{2,}", with: " ", options: .regularExpression).clean }
    /// Remplace chaque entité HTML par son caractère, en un seul passage : « &amp;lt; » reste « &lt; ».
    var decoded: String {
        guard contains("&") else { return self }
        var out = "", rest = self[...]
        while let start = rest.firstIndex(of: "&") {
            out += rest[..<start]; rest = rest[start...]
            guard let end = rest.prefix(12).firstIndex(of: ";") else { out += "&"; rest = rest.dropFirst(); continue }
            let name = rest[rest.index(after: start)..<end]
            var said = Self.entities[String(name)]
            if name.hasPrefix("#") {
                let hex = name.dropFirst().first.map { $0 == "x" || $0 == "X" } ?? false
                if let v = UInt32(name.dropFirst(hex ? 2 : 1), radix: hex ? 16 : 10), let u = Unicode.Scalar(v) { said = v == 160 ? " " : v == 173 ? "" : String(Character(u)) }
            }
            if let said { out += said; rest = rest[rest.index(after: end)...] } else { out += "&"; rest = rest.dropFirst() }
        }
        return out + rest
    }
}

extension Date {
    /// « à l'instant », « il y a 3 h », puis la date.
    var gentle: String {
        let s = Date().timeIntervalSince(self)
        if s < 60 { return "à l’instant" }
        if s < 3600 { return "il y a \(Int(s / 60)) min" }
        if Calendar.current.isDateInToday(self) { return "il y a \(Int(s / 3600)) h" }
        if Calendar.current.isDateInYesterday(self) { return "hier" }
        if s < 6 * 86400 { return "il y a \(Int(s / 86400) + 1) jours" }
        let sameYear = Calendar.current.isDate(self, equalTo: Date(), toGranularity: .year)
        return formatted(.dateTime.day().month(.wide).year(sameYear ? .omitted : .defaultDigits).locale(Locale(identifier: "fr_FR")))
    }
}

/// Générateur déterministe : la même carte dessine toujours la même couverture.
struct Dice: RandomNumberGenerator {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed | 1 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func pick<T>(_ list: [T]) -> T { list[Int(next() % UInt64(list.count))] }
    mutating func range(_ r: ClosedRange<Double>) -> Double { r.lowerBound + unit() * (r.upperBound - r.lowerBound) }
}

extension String {
    /// Coche ou décoche la tâche d'une ligne de note.
    func togglingTask(_ line: Int) -> String {
        var rows = components(separatedBy: "\n")
        guard rows.indices.contains(line) else { return self }
        for (a, b) in [("- [ ] ", "- [x] "), ("- [x] ", "- [ ] "), ("- [X] ", "- [ ] ")] {
            if let r = rows[line].range(of: a) { rows[line].replaceSubrange(r, with: b); return rows.joined(separator: "\n") }
        }
        return self
    }
}
