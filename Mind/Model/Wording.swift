import Foundation
import NaturalLanguage

/// Reconnaît un mot sous toutes ses formes sans le confondre avec son voisin : « rêve » trouve « rêvait », jamais « revers ».
enum Wording {
    struct Word: Equatable, Sendable { var raw: String, root: String, bare: String, stem: String, range: Range<String.Index> }
    /// Du plus précis au plus large : le mot et ses formes, puis les mêmes sans accents, puis ce qui commence ainsi.
    enum Reach: Int, CaseIterable, Sendable { case exact, loose, start }

    static func read(_ text: String, _ lang: String = "fr") -> [Word] {
        guard !text.isEmpty else { return [] }
        let t = NLTagger(tagSchemes: [.lemma]); t.string = text; t.setLanguage(NLLanguage(lang), range: text.startIndex..<text.endIndex)
        var out: [Word] = []
        t.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .lemma, options: [.omitWhitespace, .omitPunctuation]) { tag, r in
            let raw = low(String(text[r])); guard raw.contains(where: { $0.isLetter || $0.isNumber }) else { return true }
            let root = tag.map { low($0.rawValue) }.flatMap { $0.isEmpty ? nil : $0 } ?? raw
            out.append(Word(raw: raw, root: root, bare: raw.folded, stem: root.folded, range: r)); return true
        }
        return out
    }
    private static func low(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: "'")) }

    /// Ce que la personne demande : des mots, ou une suite exacte entre guillemets.
    struct Ask: Equatable, Sendable {
        struct Term: Equatable, Sendable {
            var raw: String, bare: String, roots: Set<String>, run: [String] = []
            /// Ce que toutes ses formes partagent, pour un site qui cherche lettre à lettre : « heureu » trouve « heureuse ».
            var trunk: String {
                guard run.isEmpty else { return raw }
                let t = roots.reduce(raw) { $1.hasPrefix(String(raw.prefix(3))) ? $0.commonPrefix(with: $1) : $0 }
                return t.hasSuffix("eux") && t.count > 4 ? String(t.dropLast()) : t.count > 2 ? t : raw
            }
        }
        var terms: [Term] = []
        init(_ typed: String, _ lang: String = "fr") {
            var rest = typed
            for m in typed.matches("[«“\"]\\s*([^»”\"]+?)\\s*[»”\"]") {
                let run = Wording.read(m[1], lang).map(\.bare); if run.count > 1 { terms.append(Term(raw: m[1], bare: m[1].folded, roots: [], run: run)); rest = rest.replacingOccurrences(of: m[0], with: " ") }
            }
            let all = Wording.read(rest, lang), full = all.filter { !Self.small.contains($0.raw) }
            for w in full.isEmpty && terms.isEmpty ? all : full where !terms.contains(where: { $0.raw == w.raw }) {
                // Seul, un mot est ambigu : on le lit aussi comme nom et comme verbe.
                var roots: Set<String> = [w.raw, w.root]
                for lead in lang == "fr" ? ["le ", "il "] : ["the ", "they "] {
                    // « marche » mène à « marcher », mais « mort » ne mène pas à « mourir ».
                    if let r = Wording.read(lead + w.raw, lang).last, r.root.commonPrefix(with: w.raw).count > 2 { roots.insert(r.root) }
                }
                terms.append(Term(raw: w.raw, bare: w.bare, roots: roots))
            }
        }
        var isEmpty: Bool { terms.isEmpty }
        /// La même demande, quel que soit l'ordre des lettres tapées autour.
        var key: String { terms.map { $0.run.isEmpty ? $0.raw : "«" + $0.run.joined(separator: " ") + "»" }.sorted().joined(separator: " ") }

        /// Où sont les mots dans la phrase, ou `nil` s'il en manque un.
        func hits(_ words: [Word], _ reach: Reach) -> [Range<String.Index>]? {
            var out: [Range<String.Index>] = []
            for t in terms {
                let found = t.run.isEmpty ? words.filter { Self.same($0, t, reach) }.map(\.range) : Self.run(words, t.run)
                if found.isEmpty { return nil }
                out += found
            }
            return out
        }
        private static func run(_ words: [Word], _ run: [String]) -> [Range<String.Index>] {
            guard words.count >= run.count else { return [] }
            return (0...(words.count - run.count)).filter { i in run.indices.allSatisfy { words[i + $0].bare == run[$0] } }.map { words[$0].range.lowerBound..<words[$0 + run.count - 1].range.upperBound }
        }
        private static func same(_ w: Word, _ t: Term, _ reach: Reach) -> Bool {
            if w.raw == t.raw || t.roots.contains(w.root) || w.raw == t.raw + "s" || w.raw == t.raw + "x" { return true }
            // Qui a pris soin d'écrire « mère » ne veut pas de « mer ».
            guard reach != .exact, t.raw == t.bare else { return false }
            if w.bare == t.bare || w.stem == t.bare || w.bare == t.bare + "s" { return true }
            return reach == .start && t.bare.count > 2 && w.bare.hasPrefix(t.bare)
        }
        private static let small: Set<String> = ["le", "la", "les", "l", "un", "une", "des", "de", "du", "d", "et", "ou", "à", "au", "aux", "en", "ce", "se", "s", "sa", "son", "ses", "que", "qu", "qui", "ne", "n", "y", "the", "of", "and", "to"]
    }
}
