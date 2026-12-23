import Foundation

/// Un nom de fichier dit parfois quelque chose, souvent rien. Lisible, il est remis au propre ; écrit par une machine, il ne donne aucun titre.
enum Names {
    /// Le nom au propre, sans extension, ou rien quand il n'apprend rien.
    static func title(_ file: String) -> String { let s = neat(file); return speaks(s) ? s : "" }
    /// Écrit pour une machine : sans espaces, tout en majuscules ou tout en minuscules. Sa casse et ses accents sont à revoir.
    static func rough(_ file: String) -> Bool { !file.contains(" ") && file.words.count > 1 || file == file.lowercased() || file == file.uppercased() }

    static func neat(_ file: String) -> String {
        var s = (file.removingPercentEncoding ?? file).precomposedStringWithCanonicalMapping.clean
        for p in marks { s = s.replacingOccurrences(of: p, with: " ", options: .regularExpression) }
        s = s.clean
        guard !s.contains(" ") else {
            // Écrit par quelqu'un : on ne retire que ce qu'aucune phrase ne contient.
            return trim(s.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "(?i)[\\[(]?\\b(\(strong))\\b[\\])]?", with: " ", options: .regularExpression))
        }
        let layered = s.contains("_") && s.range(of: "[-.]", options: .regularExpression) != nil
        var parts: [String] = []
        for piece in layered ? s.components(separatedBy: "_") : [s] {
            var words = camel(piece).components(separatedBy: CharacterSet(charactersIn: "_.-–—+ ")).filter { !$0.isEmpty }
            // Titre.Année.Langue.Qualité-Groupe : tout ce qui suit la première mention technique est technique.
            if let i = words.firstIndex(where: { $0.range(of: "(?i)^(\(strong)|\(weak))$", options: .regularExpression) != nil }) {
                words = Array(words[..<i])
                while words.count > 1, let w = words.last, w.range(of: "(?i)^(french|truefrench|vostfr|vost|vf[fiq]?|vo|multi|english|(19|20)\\d\\d)$", options: .regularExpression) != nil { words.removeLast() }
            }
            words.removeAll { $0.range(of: "^\\d{6,}$", options: .regularExpression) != nil }
            let t = words.joined(separator: " ")
            guard !t.isEmpty else { continue }
            // Un numéro d'épisode se rattache à ce qu'il numérote.
            if !parts.isEmpty, t.allSatisfy(\.isNumber) { parts[parts.count - 1] += " " + t } else { parts.append(t) }
        }
        let head = parts.first ?? "", tail = parts.dropFirst().joined(separator: ", ")
        var t = trim(tail.isEmpty ? head : head + " : " + tail)
        t = t.replacingOccurrences(of: "(?i)(?<=\\p{L})( (copie|copy|final|finale|export|v\\d+))+( \\d+)?$", with: "", options: .regularExpression)
        return t.replacingOccurrences(of: "(?i)\\b(qu|[ldjsnmct]) (?=[aeiouyhàâéèêëîïôùûœæ]\\p{L})", with: "$1’", options: .regularExpression)
    }
    /// Vrai quand au moins un mot a un sens pour quelqu'un.
    static func speaks(_ s: String) -> Bool {
        let f = s.folded
        guard f.range(of: "\\b(unsplash|pexels|pixabay|istockphoto|shutterstock|gettyimages)\\b", options: .regularExpression) == nil else { return false }
        return s.words.contains { w in
            let l = w.folded.filter(\.isLetter)
            if l.unicodeScalars.contains(where: { $0.value > 0x2AF }) { return true }
            guard l.count > 2, !hollow.contains(l), l.contains(where: "aeiouyœæ".contains) else { return false }
            // « x7fK2pQ » ou « bcdfgk » : une clef, pas un mot.
            if w.filter(\.isNumber).count > 1 || l.range(of: "[bcdfghjklmnpqrstvwxz]{6,}", options: .regularExpression) != nil { return false }
            let turns = zip(w, w.dropFirst()).filter { $0.isLowercase && $1.isUppercase }.count
            return turns < 2 || l.count / (turns + 1) > 3
        }
    }

    /// Le nom d'une personne, ou rien : un document porte souvent celui d'un logiciel, d'un scanneur ou d'un compte.
    static func person(_ s: String) -> String {
        let t = s.replacingOccurrences(of: "[ \\t\\n]+", with: " ", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: " .,;:-–—_\"")), f = t.folded
        guard t.count > 2, t.count < 90, speaks(t), !t.contains(where: \.isNumber), !t.contains("@"), !t.contains("/"), !t.contains("_"),
              f.range(of: "\\b(scan|scans|scanner|scann?ed|user|utilisateur|admin|administrat(eu|o)r|owner|unknown|inconnu|anonymous|microsoft|adobe|acrobat|calibre|indesign|quarkxpress|word|writer|latex|pdftex|ghostscript|quartz|chrome|skia|canva|google|apple|macbook|windows|team|ebooks?|epub|pdf|www|com)\\b", options: .regularExpression) == nil else { return "" }
        // « SCaN », « jdupont » : un seul mot sans allure de nom.
        let w = t.words; if w.count == 1 { let turns = zip(t, t.dropFirst()).filter { $0.isLowercase && $1.isUppercase }.count; if t == t.lowercased() || turns > 0 && !t.hasPrefix("Mc") && !t.hasPrefix("Mac") && !t.hasPrefix("De") { return "" } }
        return t
    }

    private static func trim(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "[ \\t\\n]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s*(\\(\\d{1,3}\\)|\\(\\s*\\)|\\[\\s*\\])\\s*$", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?i)\\s+(-\\s+)?(copie|copy)( \\d+)?$", with: "", options: .regularExpression)
            .replacingOccurrences(of: "^0\\d[ .]*(-\\s*)?(?=\\p{L})", with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " -–—_.,;:·|"))
        if let c = t.first, c.isLowercase, t == t.lowercased() { t = c.uppercased() + t.dropFirst() }
        return t
    }
    /// « LesPetitsPas » se lit en trois mots.
    private static func camel(_ s: String) -> String {
        guard s.rangeOfCharacter(from: CharacterSet(charactersIn: "_-. ")) == nil, s.rangeOfCharacter(from: .decimalDigits) == nil else { return s }
        let t = s.replacingOccurrences(of: "(?<=\\p{Ll})(?=\\p{Lu})", with: " ", options: .regularExpression)
        let w = t.split(separator: " "); return w.count > 2 && s.count / w.count > 2 ? t : s
    }
    /// Identifiants, empreintes, boutiques et sites collés au nom.
    private static let marks = [
        "(?i)[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}", "\\[[\\w-]{11}\\]", "(?i)(?<![\\p{L}\\d])(?=[0-9a-f]*\\d)(?=[0-9a-f]*[a-f])[0-9a-f]{10,}(?![\\p{L}\\d])",
        "(?i)[\\[({][^\\])}]*(z-?lib|libgen|anna.?s archive|1lib|www\\.|\\.(com|org|net|io)\\b)[^\\])}]*[\\])}]", "(?i)\\s+[-–—]+\\s+(z-?library|libgen(\\.\\w+)?|anna.?s archive)\\s*$", "(?i)^(www\\.)?[\\w-]+\\.(com|org|net)[_ -]+"
    ]
    private static let strong = "\\d{1,2}m\\d{2}s?|\\d+h\\d+m\\d+s?|\\d{3,4}[pi]|\\d{3,4}x\\d{3,4}|[48]k|\\d{2,3} ?fps|x26[45]|h ?26[45]|hevc|web-?(?:rip|dl)|bluray|b[rd]rip|dvdrip|hdtv|hdr10?|xvid|divx|10bit"
    private static let weak = "e?book|scan|web|retail|proper|repack|aac|ac3|dts|flac|mp3|m4a|mp4|mkv|pdf|epub|cbr|cbz"
    /// Mots d'appareils, de logiciels et de liaison : seuls, ils ne nomment rien.
    private static let hollow: Set = ["img", "dsc", "dscn", "dscf", "pxl", "dji", "gopr", "gopro", "mvi", "mov", "vid", "video", "videos", "image", "images", "photo", "photos", "picture", "pic", "unnamed", "unknown", "untitled", "sans", "titre", "capture", "captures", "ecran", "screenshot", "screen", "shot", "cleanshot", "recording", "enregistrement", "nouvel", "nouveau", "nouvelle", "new", "scan", "scanned", "numerisation", "document", "documents", "doc", "file", "fichier", "fichiers", "download", "telechargement", "export", "output", "final", "copie", "copy", "temp", "tmp", "test", "clip", "movie", "film", "audio", "sound", "voice", "memo", "vocal", "note", "notes", "page", "whatsapp", "telegram", "signal", "messenger", "facebook", "instagram", "snapchat", "tiktok", "chatgpt", "dall", "midjourney", "gemini", "generated", "comfyui", "vlc", "snap", "les", "des", "une", "the", "and", "for", "avec", "pour", "dans", "sur", "design", "jan", "janv", "janvier", "fev", "fevr", "fevrier", "mars", "avr", "avril", "mai", "juin", "juil", "juillet", "aout", "sep", "sept", "septembre", "oct", "octobre", "nov", "novembre", "dec", "decembre", "feb", "apr", "may", "jun", "jul", "aug", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
}
