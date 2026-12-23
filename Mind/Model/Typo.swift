import Foundation

/// La typographie se fait pendant la frappe : guillemets, apostrophes, tirets, points de suspension, espaces insécables.
/// Règles pures : on donne le texte, l'endroit et la touche, on reçoit la retouche. ⌘Z rend toujours ce qui a été tapé.
enum Typo {
    struct Fix: Equatable { var range: NSRange, text: String }
    static let fine = "\u{202F}", hard = "\u{00A0}"

    /// `at` est la position du curseur juste après la touche.
    static func fix(_ ns: NSString, at: Int, typed: String, french: Bool) -> Fix? {
        guard at > 0, at <= ns.length, typed.utf16.count == 1 else { return nil }
        let start = ns.lineRange(for: NSRange(location: at - 1, length: 0)).location
        let line = ns.substring(with: NSRange(location: start, length: at - start)), before = String(line.dropLast())
        // Le code, les adresses et les images gardent leurs signes bruts.
        if before.hasPrefix("```") || before.filter({ $0 == "`" }).count % 2 == 1 { return nil }
        if before.components(separatedBy: "[[").count > before.components(separatedBy: "]]").count { return nil }
        let token = before.split(separator: " ", omittingEmptySubsequences: false).last.map(String.init) ?? ""
        if token.contains("://") || token.contains("](") || token.hasPrefix("www.") || token.contains("@") { return nil }
        let prev = before.last, bare = Outline.Row(before).text
        func at_(_ n: Int, _ s: String) -> Fix { Fix(range: NSRange(location: at - n, length: n), text: s) }
        let spaced = prev == " ", open = prev == nil || prev!.isWhitespace || "([{—–-/'’«“‘*_=~\u{2028}".contains(prev!) || bare.isEmpty
        let solid = prev.map { $0.isLetter || $0.isNumber || ")]»”’…%*".contains($0) } ?? false
        switch typed {
        case ".": return before.hasSuffix("..") && !before.hasSuffix("...") ? at_(3, "…") : nil
        case "\"":
            let digit = prev?.isNumber == true
            guard french else { return open ? at_(1, "“") : digit && !before.contains("“") ? nil : at_(1, "”") }
            func more(_ a: Character, _ b: Character) -> Bool { before.filter { $0 == a }.count > before.filter { $0 == b }.count }
            // Une citation dans la citation prend les guillemets anglais, et se ferme la première.
            if more("“", "”") { return at_(1, "”") }
            if more("«", "»") { return prev == "\u{00A0}" ? at_(1, "“") : at_(spaced ? 2 : 1, hard + "»") }
            return open ? at_(1, "«" + hard) : digit ? nil : at_(1, hard + "»")
        case "'": return at_(1, french || !open ? "’" : "‘")
        case hard, fine: return before.hasSuffix("«" + hard) ? at_(1, "") : nil
        case " ":
            // Le tiret d'un dialogue garde sa distance.
            if bare == "--" { return at_(3, "—" + hard) }
            if before.hasSuffix(" ---") { return at_(4, "— ") }
            if before.hasSuffix(" --") { return at_(3, "– ") }
            if before.hasSuffix("->"), !before.hasSuffix("-->") { return at_(3, "→ ") }
            guard french else { return nil }
            // L'espace que l'on tape après « est déjà là.
            if before.hasSuffix("«" + hard) { return at_(1, "") }
            // Deux points : l'espace insécable vient avec l'espace qui suit, pour laisser passer 12:30 et les adresses.
            if prev == ":", let c = before.dropLast().last, c.isLetter || c == ")" || c == "»" { return at_(2, hard + ": ") }
            return nil
        case ";", "!", "?":
            guard french else { return nil }
            if spaced, !bare.clean.isEmpty { return at_(2, fine + typed) }
            return solid && !(typed == ";" && before.range(of: "&\\w{2,7}$", options: .regularExpression) != nil) ? at_(1, fine + typed) : nil
        case ":", "%", "€": return french && spaced && !bare.clean.isEmpty ? at_(2, hard + typed) : nil
        case "»": return french ? spaced ? at_(2, hard + "»") : solid ? at_(1, hard + "»") : nil : nil
        case "«": return french ? at_(1, "«" + hard) : nil
        default: return nil
        }
    }

    /// Reprend un texte entier : utile pour un chapitre écrit ailleurs.
    static func polish(_ text: String, french: Bool) -> String {
        var fence = false
        return text.components(separatedBy: "\n").map { line in
            if line.hasPrefix("```") { fence.toggle(); return line }
            if fence || line.hasPrefix("|") || line.hasPrefix("![") || line == "---" { return line }
            let out = NSMutableString(), row = Outline.Row(line); out.append(row.indent + row.marker)
            // Déjà posées, les espaces insécables ne sont pas doublées.
            for c in row.text.utf16.reduce(into: [[unichar]]()) { r, u in if UTF16.isTrailSurrogate(u), !r.isEmpty { r[r.count - 1].append(u) } else { r.append([u]) } } {
                let s = String(utf16CodeUnits: c, count: c.count); out.append(s)
                if let f = fix(out, at: out.length, typed: s, french: french) { out.replaceCharacters(in: f.range, with: f.text) }
            }
            return out as String
        }.joined(separator: "\n")
    }
}

extension String {
    /// Compte les mots comme un traitement de texte : ce que séparent les blancs, s'il s'y trouve une lettre ou un chiffre.
    var tally: Int {
        var n = 0, live = false
        for u in unicodeScalars {
            if u.value == 32 || u.value == 10 || u.value == 9 || u.value == 0xA0 || u.value == 0x202F || u.value == 0x2028 { if live { n += 1; live = false } }
            else if !live, u.properties.isAlphabetic || (u.value >= 48 && u.value <= 57) { live = true }
        }
        return n + (live ? 1 : 0)
    }
}
