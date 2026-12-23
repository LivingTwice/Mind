import Foundation
import NaturalLanguage

/// Voisinages de sens, calculés sur l'appareil.
enum Lexicon {
    private static let french = NLEmbedding.wordEmbedding(for: .french)
    private static let english = NLEmbedding.wordEmbedding(for: .english)
    /// Quelques familles courantes que le modèle d'Apple rapproche mal.
    private static let families: [[String]] = [
        ["mer", "ocean", "plage", "vague", "vagues", "littoral", "eau"], ["foret", "arbre", "bois", "nature", "fougere", "plante", "plantes"],
        ["montagne", "sommet", "alpes", "randonnee", "paysage"], ["voiture", "auto", "automobile", "route"],
        ["design", "graphisme", "typographie", "affiche"], ["maison", "interieur", "architecture", "decoration", "habitat"],
        ["voyage", "vacances", "destination", "route"], ["musique", "chanson", "album", "vinyle", "concert"],
        ["film", "cinema", "realisateur"], ["livre", "roman", "lecture", "litterature"], ["cuisine", "recette", "plat", "dessert"],
        ["nuit", "soir", "neon", "etoiles"], ["ville", "urbain", "rue", "tokyo", "paris"], ["amour", "coeur", "tendresse"],
        ["code", "programmation", "developpement", "swift"], ["chaussures", "baskets", "sneakers"]
    ]
    static func near(_ word: String) -> [String] {
        guard word.count > 2 else { return [] }
        var out = families.filter { $0.contains(word.folded) }.flatMap { $0 }
        for model in [french, english] {
            guard let model, model.contains(word) else { continue }
            model.enumerateNeighbors(for: word, maximumCount: 9) { n, d in if d < 0.935 { out.append(n.folded) }; return true }
            break
        }
        var seen: Set = [word.folded]
        return out.filter { !$0.contains("\"") && seen.insert($0).inserted }
    }
}
