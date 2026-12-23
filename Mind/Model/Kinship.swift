import Foundation

/// La parenté des cartes. Deux œuvres sont du même esprit par ce qu'elles partagent de rare : un thème, un genre, un auteur.
/// Un mot que presque tout le monde porte compte peu, et la couleur d'une couverture ne dit rien d'un livre.
struct Kinship: Sendable {
    /// Ce qu'une carte est, et les mots qu'elle ne fait que raconter.
    struct Sketch: Sendable { var traits: [String: Double], told: Set<String>, stem: String }
    private(set) var sketches: [String: Sketch] = [:]

    init(_ cards: [Card] = []) { for c in cards { sketches[c.id] = Self.sketch(c) } }
    mutating func forget(_ id: String) { sketches[id] = nil }
    mutating func learn(_ cards: [Card]) { for c in cards where sketches[c.id] == nil { sketches[c.id] = Self.sketch(c) } }
    /// Reprend ce qui a été préparé à l'écart, sans toucher à ce qui a changé depuis.
    mutating func adopt(_ other: Kinship, unless fresh: (String) -> Bool) { for (id, s) in other.sketches where sketches[id] == nil && !fresh(id) { sketches[id] = s } }

    /// De 0, rien en commun, à 1, la même chose. Au-delà, deux tomes de la même œuvre.
    func close(_ id: String, _ among: [String]) -> [String: Double] {
        guard let me = sketches[id] else { return [:] }
        var bearers: [String: Int] = [:]
        for i in Set(among).union([id]) { for t in sketches[i]?.traits.keys ?? [:].keys { bearers[t, default: 0] += 1 } }
        let all = Double(among.count + 1)
        // Un trait partagé l'est au moins par deux : seul de son espèce, il ne pèse pas davantage.
        func rare(_ t: String) -> Double { log((all + 1) / Double(max(2, bearers[t] ?? 1))) * (Self.forms.contains(t) ? 0.08 : 1) }
        func size(_ s: Sketch) -> Double { s.traits.reduce(0) { $0 + $1.value * $1.value * rare($1.key) }.squareRoot() }
        let mine = size(me); guard mine > 0 else { return [:] }
        var out: [String: Double] = [:]
        for i in among where i != id {
            guard let s = sketches[i] else { continue }
            var sum = 0.0
            for (t, v) in me.traits { if let w = s.traits[t] ?? (s.told.contains(t) ? Self.whisper : nil) { sum += v * w * rare(t) } }
            // Ce que l'autre est peut n'être qu'évoqué ici.
            for (t, w) in s.traits where me.traits[t] == nil && me.told.contains(t) { sum += Self.whisper * w * rare(t) }
            let theirs = size(s), next = !me.stem.isEmpty && me.stem == s.stem
            // Deux tomes d'une même œuvre se suivent toujours.
            if sum > 0 || next, theirs > 0 { out[i] = min(1, sum / (mine * theirs)) + (next ? 1 : 0) }
        }
        return out
    }

    // MARK: Portrait

    private static let whisper = 0.12
    /// Des mots qui disent la forme, pas l'esprit.
    private static let forms: Set = ["livre", "roman", "serie", "film", "cinema", "musique", "album", "single", "chanson", "podcast", "video", "image", "photo", "article", "site", "lecture", "entretien", "correspondance", "lettre", "recueil", "essai", "guide", "traite"]
    private static let hollow: Set = ["avec", "dans", "pour", "sans", "sous", "vers", "chez", "elle", "elles", "leur", "leurs", "notre", "votre", "cette", "ceux", "celle", "quand", "comme", "plus", "tout", "tous", "toute", "toutes", "etre", "avoir", "meme", "entre", "apres", "avant", "volume", "tome", "livre", "partie", "numero", "edition", "from", "with", "that", "this", "your", "them", "when", "what", "into", "episode", "saison"]

    private static let works: Set<Kind> = [.book, .album, .song, .playlist, .podcast, .film, .series, .video, .game, .app, .product, .place]
    /// Les airs de famille : mêmes veillées, mêmes oreilles.
    private static let families: [Set<String>] = [
        ["electronique", "electro", "dance", "house", "techno", "ambient", "downtempo", "trip hop", "synthpop", "disco"], ["soul", "funk", "r b", "gospel", "motown", "neo soul"], ["rock", "alternatif", "indie", "punk", "metal", "grunge", "folk"],
        ["hip hop", "hip hop rap", "rap", "trap"], ["jazz", "blue", "bossa nova", "swing"], ["classique", "opera", "bande originale", "musique classique", "instrumental"], ["pop", "variete francaise", "chanson francaise", "k pop"],
        ["science fiction", "fantastique", "fantasy", "dystopie", "post apocalyptique", "univers parallele", "voyage dans temp"], ["mystere", "policier", "thriller", "espionnage", "noir", "criminalite", "braquage"], ["horreur", "vampire", "zombie", "sorcellerie", "epouvante"],
        ["comedie", "satire", "comedie musicale"], ["romance", "amour", "drame"], ["historique", "guerre", "biographie", "autobiographie", "peplum", "histoire"],
        ["spiritualite", "yoga", "meditation", "mystique", "occultisme", "theosophie", "religion", "mantra", "bouddhisme", "hindouisme", "pranayama", "kundalini", "karma"], ["philosophie", "psychologie", "conscience", "essai"]
    ]

    static func sketch(_ c: Card) -> Sketch {
        var out: [String: Double] = [:]
        func add(_ raw: String, _ weight: Double, whole: Bool = true) {
            let words = raw.folded.words.map(root).filter { $0.count > 1 && !hollow.contains($0) && Int($0) == nil }
            guard !words.isEmpty else { return }
            let key = words.joined(separator: " "); if whole { out[key] = max(out[key] ?? 0, weight) }
            // « Yoga intégral » reste du yoga.
            if !whole || words.count > 1 { for w in words where w.count > 3 { out[w] = max(out[w] ?? 0, whole ? weight * 0.4 : weight) } }
        }
        for t in c.tags { add(t, 1) }
        for t in c.mindTags { add(t, 0.85) }
        for t in (c.lists["genres"] ?? []) + (c.lists["subjects"] ?? []) { add(t, 0.8) }
        for t in (c.facts["Genre"] ?? "").components(separatedBy: CharacterSet(charactersIn: ",/")) { add(t, 0.6) }
        for a in c.author.replacingOccurrences(of: " et ", with: ",").components(separatedBy: CharacterSet(charactersIn: ",&;(")) { let k = a.folded.words.map(root).joined(separator: " "); if k.count > 3 { out[k] = max(out[k] ?? 0, 0.9) } }
        // Le titre d'une œuvre est un nom, pas un sujet : « Moon Safari » n'a rien de « Moon River ».
        add(c.title.isEmpty ? c.name : c.title, Self.works.contains(c.kind) ? 0.12 : 0.4, whole: false)
        // Deux genres voisins se répondent sans se confondre.
        let genres = Set(out.keys); for (i, f) in families.enumerated() where !genres.isDisjoint(with: f) { out["~\(i)"] = 0.45 }
        for o in c.objects where c.kind.isPicture || c.kind == .video || c.kind == .product { add(o, 0.6) }
        let said = [c.kind.isWriting || c.text.count < 3000 ? c.text : String(c.text.prefix(3000)), c.tldr, c.memo].joined(separator: " ").folded.words
        // « Conseils — Volume I » et « Conseils — Tome II » portent le même nom.
        let stem = c.title.folded.first("^(.{4,}?)[\\s,:(–—-]+(?:vol(?:ume|\\.)?|tome|t\\.|livre|partie|saison|n°)\\s*[0-9ivxlc]+\\b") ?? ""
        return Sketch(traits: out, told: Set(said.filter { $0.count > 3 }.map(root)).subtracting(hollow), stem: stem.isEmpty ? "" : stem.words.joined(separator: " ") + "|" + c.kind.rawValue)
    }
    /// Singulier et pluriel se confondent.
    private static func root(_ f: String) -> String { f.count > 4 && (f.hasSuffix("s") || f.hasSuffix("x")) ? String(f.dropLast()) : f }
}
