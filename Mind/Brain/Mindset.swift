import AppKit
import FoundationModels
import NaturalLanguage

/// Le modèle de langage d'Apple, exécuté sur le Mac. Rien ne quitte l'appareil.
enum Mindset {
    @Generable struct Insight {
        @Guide(description: "Résumé fidèle en une ou deux phrases courtes, en français, sans commencer par « Ce texte » ni « L’article »") var resume: String
        @Guide(description: "Mots-clés en français, minuscules, un ou deux mots chacun : sujet, thème, ambiance, domaine", .count(7)) var motsCles: [String]
    }
    /// Un texte court ne mérite pas sept mots-clés : le modèle broderait.
    @Generable struct Brief {
        @Guide(description: "Mots-clés en français, minuscules, un ou deux mots chacun, tirés du texte ou de son thème évident", .count(4)) var motsCles: [String]
    }
    /// Le nom du type compte : le modèle s'en inspire.
    @Generable struct Associations {
        @Guide(description: "Noms français associés à l’expression, au singulier, minuscules, un seul mot chacun : synonymes, exemples, lieux, villes, objets, œuvres", .count(12)) var mots: [String]
    }
    @Generable struct Heading { @Guide(description: "Titre de trois à six mots, en français, sans guillemets ni point final") var titre: String }

    static var available: Bool { if case .available = SystemLanguageModel.default.availability { true } else { false } }
    static var status: String {
        switch SystemLanguageModel.default.availability {
        case .available: "Modèle Apple actif sur ce Mac"
        case .unavailable(.appleIntelligenceNotEnabled): "Active Apple Intelligence dans Réglages Système"
        case .unavailable(.modelNotReady): "Le modèle Apple se télécharge encore"
        case .unavailable: "Modèle Apple indisponible sur ce Mac"
        }
    }

    static func ask<T: Generable>(_ role: String, _ prompt: String, _ type: T.Type) async -> T? {
        guard available else { return nil }
        // Les garde-fous permissifs conviennent à la transformation de textes choisis par l'utilisateur.
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        let session = LanguageModelSession(model: model, instructions: role)
        return try? await session.respond(to: prompt, generating: type, options: GenerationOptions(temperature: 0.2)).content
    }

    static func read(kind: Kind, title: String, author: String, text: String) async -> (tldr: String, tags: [String])? {
        let source = [title.isEmpty ? "" : "Titre : \(title)", author.isEmpty ? "" : "Auteur : \(author)", "Texte :\n" + String(text.prefix(5200))].filter { !$0.isEmpty }.joined(separator: "\n")
        if text.count < 240 {
            return await ask("Tu aides une personne à retrouver ce qu’elle garde. Tu réponds toujours en français, avec des mots concrets.", "Nature : \(kind.label)\n\(source)", Brief.self).map { ("", tidy($0.motsCles)) }
        }
        guard let r = await ask("Tu aides une personne à retrouver ce qu’elle garde. Tu réponds toujours en français. Tu résumes seulement ce qui est écrit, sans rien inventer.",
                                "Nature : \(kind.label)\n\(source)", Insight.self) else { return nil }
        return (r.resume.clean, tidy(r.motsCles))
    }
    @Generable struct Scenes {
        @Guide(description: "Personnes, lieux, œuvres et sujets cités dans le nom de la vidéo, recopiés tels quels. Un titre reste entier, sans être découpé", .maximumCount(3)) var noms: [String]
    }
    /// Une vidéo ne donne que son nom et ce qu'on y voit. Mieux vaut peu de mots que des mots inventés.
    static func watch(labels: [String], title: String) async -> [String] {
        var names: [String] = []
        if title.words.contains(where: { $0.count > 3 }), let r = await ask("Tu relèves les noms qui aideront une personne à retrouver sa vidéo. Tu ne donnes que ce qui est écrit dans son nom, sans rien ajouter.", "Nom de la vidéo : \(title)", Scenes.self) {
            // Le modèle comble parfois les vides : un nom doit se lire dans le titre.
            names = r.noms.filter { n in title.folded.contains(n.folded.clean) && n.words.contains { $0.count > 3 } }
        }
        return tidy(names) + labels.compactMap(Glossary.word).reduce(into: []) { r, w in if !r.contains(w) { r.append(w) } }.prefix(4)
    }
    @MainActor static func french(_ word: String) -> Bool { NSSpellChecker.shared.checkSpelling(of: word, startingAt: 0, language: "fr", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound }
    /// Recherche élargie, déclenchée seulement quand la recherche simple reste courte.
    static func family(_ words: String) async -> [String] {
        await ask("Tu es un dictionnaire d’associations d’idées. Pour un pays tu cites ses villes, pour un lieu ce qu’on y voit, pour une ambiance ce qui la crée.", "Thème : \(words)", Associations.self).map { tidy($0.mots) } ?? []
    }
    static func heading(_ text: String) async -> String? {
        await ask("Tu donnes un titre court et concret à une note personnelle.", String(text.prefix(2400)), Heading.self)?.titre.clean
    }

    static func tidy(_ list: [String]) -> [String] {
        let dull = Set(["image", "photo", "contenu", "texte", "article", "note", "citation", "site web", "page", "titre", "auteur", "outdoor", "adult", "structure", "material", "unknown", "aucun", "objet", "personne", "divers", "livre", "film", "album", "activité", "journée", "gestion", "planification", "organisation", "information", "informations", "sujet", "mot", "indices", "trouver", "affaires", "tâches", "vidéo", "clip", "site", "chanson"].map(\.folded))
        var seen = Set<String>()
        return list.map { $0.clean.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "#.,;:«»\"'")).clean }
            .filter { (3...26).contains($0.count) && !dull.contains($0.folded) && $0.words.count <= 3 && seen.insert($0.folded).inserted }
    }

    /// Repli sans modèle : premières phrases et noms fréquents.
    static func plain(_ text: String) -> (tldr: String, tags: [String]) {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        let sentences = tokenizer.tokens(for: text.startIndex..<text.endIndex).prefix(2).map { String(text[$0]).clean }
        let tagger = NLTagger(tagSchemes: [.lexicalClass, .lemma])
        tagger.string = String(text.prefix(9000))
        var counts: [String: Int] = [:]
        tagger.enumerateTags(in: tagger.string!.startIndex..<tagger.string!.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitPunctuation, .omitWhitespace]) { tag, range in
            if tag == .noun {
                let lemma = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lemma).0?.rawValue ?? String(tagger.string![range])
                if lemma.count > 3 { counts[lemma.lowercased(), default: 0] += 1 }
            }
            return true
        }
        let top = counts.filter { $0.value > 1 }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(6).map(\.key)
        return (sentences.joined(separator: " ").clipped(260), tidy(top))
    }
}
