import AppKit
import FoundationModels
import NaturalLanguage
import PDFKit

/// Le titre d'une carte quand son fichier n'en a pas : ce qu'elle montre, ou ce qu'elle dit.
extension Mindset {
    @Generable struct Rewritten { @Guide(description: "Le même titre, mot pour mot, avec ses majuscules, ses accents et sa ponctuation") var titre: String }

    private static let scribe = """
    Tu remets au propre un titre tiré d’un nom de fichier. Tu gardes exactement les mêmes mots, dans le même ordre. Tu corriges seulement les majuscules, les accents, les apostrophes et la ponctuation, selon l’usage de sa langue. En français, seuls le premier mot et les noms propres prennent une majuscule.
    Exemples :
    « Asterix Et Les Normands » donne « Astérix et les Normands »
    « compte rendu reunion » donne « Compte rendu réunion »
    « The Great Gatsby » donne « The Great Gatsby »
    « Voyage Au Bout De La Nuit » donne « Voyage au bout de la nuit »
    """
    /// Le nom d'un fichier, tel qu'on l'écrirait sur une couverture. Aucun mot n'entre, aucun ne sort.
    static func polish(_ name: String) async -> String {
        guard name.words.count > 1 else { return await accented(name) }
        var t = name
        if let r = await ask(scribe, "Titre à remettre au propre : « \(name) »", Rewritten.self) { let s = bare(r.titre); if s.folded.words == name.folded.words { t = s } }
        let guess = NLLanguageRecognizer(); guess.processString(t)
        guard guess.dominantLanguage == .french else { return t }
        // Le modèle laisse passer des majuscules et oublie des accents.
        t = t.replacingOccurrences(of: "(?<=[\\p{L}\\d,] )(Et|En|De|Du|Des|La|Le|Les|Au|Aux|Un|Une|Sur|Dans|Par|Pour|À|Ou)(?= )", with: "§$1", options: .regularExpression)
        while let r = t.range(of: "§\\p{Lu}", options: .regularExpression) { t.replaceSubrange(r, with: t[r].dropFirst().lowercased()) }
        return await accented(t)
    }
    /// Une image se nomme par ce qui y est écrit en grand si elle est faite pour être lue, sinon par ce qu'elle montre. Le même sujet reçoit toujours le même titre : personne ne l'invente.
    static func depict(labels: [String], text: String, headline: String = "", share: Double = 0) async -> String? {
        let shown = Glossary.title(labels), paper = Glossary.written(labels) || share > 0.12
        if !headline.isEmpty, paper || shown.isEmpty || share > 0.07 && headline.words.count > 1 { return await typeset(headline) }
        if paper || shown.isEmpty, text.words.count > 7, let t = await entitle(text) { return t }
        return shown.isEmpty ? nil : shown
    }
    /// « LE GRAND BLEU » se crie sur une affiche, pas dans une bibliothèque.
    static func typeset(_ line: String) async -> String {
        let t = line.clean.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:·•-–—|")).replacingOccurrences(of: "'", with: "’"), letters = t.filter(\.isLetter)
        guard letters.count > 5, Double(letters.filter(\.isUppercase).count) > Double(letters.count) * 0.7 else { return t.prefix(1).uppercased() + t.dropFirst() }
        let calm = await polish(t.lowercased())
        return calm.prefix(1).uppercased() + calm.dropFirst()
    }
    /// Un document se nomme par ce qu'il dit : ses mots doivent s'y lire.
    static func entitle(_ text: String) async -> String? {
        guard text.words.count > 7, let raw = await heading(text) else { return nil }
        let t = bare(raw), said = Set(text.folded.words.map { String($0.prefix(5)) }), kept = t.folded.words.filter { $0.count > 3 }
        guard !kept.isEmpty, t.count < 90, kept.filter({ said.contains(String($0.prefix(5))) }).count * 2 >= kept.count else { return nil }
        return t
    }
    /// « Ocean » devient « Océan » : seul l'accent change, jamais le mot.
    @MainActor private static func accented(_ s: String) -> String {
        var out = s
        for w in s.words where w.count > 3 && !french(w) && !french(w.lowercased()) {
            let near = NSSpellChecker.shared.guesses(forWordRange: NSRange(location: 0, length: (w as NSString).length), in: w, language: "fr", inSpellDocumentWithTag: 0) ?? []
            if let hit = near.first(where: { $0.folded == w.folded && $0.words.count == 1 }), let r = out.range(of: w) { out.replaceSubrange(r, with: w.first!.isUppercase ? hit.prefix(1).uppercased() + hit.dropFirst() : hit) }
        }
        return out
    }
    private static func bare(_ s: String) -> String {
        let t = s.clean.trimmingCharacters(in: CharacterSet(charactersIn: " .«»\"“”'*#")).replacingOccurrences(of: "(?i)^(titre\\s*:\\s*)?(une? |l[ae] )?((image|photo|photographie|capture d.écran|vidéo) (d’|d'|de la |de l’|de l'|des |du |de |avec |montrant ))?", with: "", options: .regularExpression)
        let whole = t.isEmpty ? s.clean : t
        return (whole.prefix(1).uppercased() + whole.dropFirst()).replacingOccurrences(of: "'", with: "’")
    }
}

extension Files {
    /// Le titre imprimé en tête d'un document : les plus grandes lettres de sa première page.
    static func headline(_ doc: PDFDocument) -> String {
        guard let page = doc.page(at: 0)?.attributedString, page.length > 0 else { return "" }
        var runs: [(size: CGFloat, text: String)] = [], weight: [CGFloat: Int] = [:]
        page.enumerateAttribute(.font, in: NSRange(location: 0, length: min(page.length, 6000))) { f, r, _ in
            let size = ((f as? NSFont)?.pointSize ?? 0).rounded(), text = page.attributedSubstring(from: r).string
            weight[size, default: 0] += text.count
            if let last = runs.last, last.size == size { runs[runs.count - 1].text += text } else { runs.append((size, text)) }
        }
        let common = weight.max { $0.value < $1.value }?.key ?? 0
        let best = runs.filter { $0.size > common * 1.15 && (4...140).contains($0.text.clean.count) && Names.speaks($0.text) }.max { $0.size < $1.size }
        return (best?.text ?? "").replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).clean
    }
}
