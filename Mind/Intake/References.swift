import Foundation

/// La fiche d'un ouvrage à partir du seul numéro qui l'identifie. Ne part en ligne que si la personne a permis de compléter en ligne, et n'envoie que ce numéro.
enum References {
    /// Ce que désigne ce qui vient d'être tapé ou collé : un DOI, un ISBN, ou rien.
    enum Number: Equatable { case doi(String), isbn(String)
        var said: String { switch self { case .doi(let d): "DOI \(d)"; case .isbn(let n): "ISBN \(n)" } } }
    static func number(_ s: String) -> Number? {
        if let d = s.first("(10\\.[0-9]{4,9}/[^\\s\"<>]+)") { return .doi(d.trimmingCharacters(in: CharacterSet(charactersIn: ".,;)"))) }
        let n = s.uppercased().filter { $0.isNumber || $0 == "X" }, bare = s.replacingOccurrences(of: "[0-9Xx\\s–-]|ISBN|isbn|:", with: "", options: .regularExpression)
        return bare.isEmpty && (n.count == 13 && (n.hasPrefix("978") || n.hasPrefix("979")) || n.count == 10) ? .isbn(n) : nil
    }
    static func find(_ n: Number) async -> Source? { switch n { case .doi(let d): await doi(d); case .isbn(let i): await isbn(i) } }

    private static func isbn(_ n: String) async -> Source? {
        guard let l = await Catalog.isbn(n) else { return nil }
        return Source(.book, [.author: Source.names(l.author).map { $0.group ? $0.last : "\($0.last), \($0.first)" }.joined(separator: " ; "), .title: l.title, .publisher: l.facts["Éditeur"] ?? "", .year: (l.facts["Année"] ?? "").first("([12][0-9]{3})") ?? "", .isbn: n])
    }
    /// Crossref tient le registre des DOI.
    private static func doi(_ d: String) async -> Source? {
        guard let path = d.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed), let m = (await Net.json("https://api.crossref.org/works/" + path) as? [String: Any])?["message"] as? [String: Any] else { return nil }
        return read(m, d)
    }
    static func read(_ m: [String: Any], _ d: String) -> Source? {
        func one(_ k: String) -> String { ((m[k] as? [String])?.first ?? m[k] as? String ?? "").replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression).unescaped.clean }
        func people(_ k: String) -> String { (m[k] as? [[String: Any]] ?? []).map { p in var l = p["family"] as? String ?? p["name"] as? String ?? ""; if l.count > 2, l == l.uppercased(), !l.contains(" ") { l = l.capitalized }; let f = p["given"] as? String ?? ""; return f.isEmpty ? l.contains(" ") ? "{\(l)}" : l : "\(l), \(f)" }.filter { !$0.isEmpty }.joined(separator: " ; ") }
        let date = ["published-print", "issued", "published-online", "created"].lazy.compactMap { ((m[$0] as? [String: Any])?["date-parts"] as? [[Int]])?.first?.first }.first
        let kind: Source.Kind = switch m["type"] as? String ?? "" { case "book", "monograph", "edited-book", "reference-book": .book; case "book-chapter", "book-section", "reference-entry": .chapter; case "dissertation": .thesis; case "report": .report; case "proceedings-article": .talk; case "posted-content": .report; default: .article }
        let sub = one("subtitle"), title = one("title"); guard !title.isEmpty else { return nil }
        return Source(kind, [.author: people("author"), .editor: people("editor"), .title: title + (sub.isEmpty || title.folded.contains(sub.folded) ? "" : "\u{A0}: " + sub), .container: kind == .book ? "" : one("container-title"), .publisher: [.article, .talk].contains(kind) ? "" : one("publisher"), .place: kind == .article ? "" : one("publisher-location"), .year: date.map(String.init) ?? "", .volume: one("volume"), .issue: one("issue"), .pages: one("page"), .doi: d, .isbn: kind == .book ? one("ISBN") : ""])
    }
}
