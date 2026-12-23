import Foundation

/// Ce qu'est une œuvre et de quoi elle parle, en mots de tous les jours. Les sources parlent chacune à leur façon : « série télévisée de science-fiction », « mystery drama », « SF et fantasy ».
enum Genres {
    /// Le tag, et ce qui le trahit dans un texte sans accents.
    private static let clues: [(tag: String, sign: String)] = [
        ("science-fiction", "science[- ]?fiction|\\bsci-?fi\\b|\\bsf\\b|space opera|cyberpunk"), ("fantastique", "fantastique|supernatural|surnaturel"), ("fantasy", "\\bfantasy\\b"),
        ("mystère", "\\bmyster[ey]|a enigme|whodunit"), ("policier", "\\bpolicier|policiere|crime fiction|\\bpolar\\b|\\bcrime (film|drama|series|television|thriller)|detective"), ("thriller", "thriller|suspense"),
        ("drame", "dramatique|\\bdrame\\b|\\bdrama\\b"), ("comédie", "\\bcomedie(?! musicale)|\\bcomique|\\bcomedy|sitcom|humoristique"), ("comédie musicale", "comedie musicale|film musical|musical film|serie televisee musicale"),
        ("horreur", "horreur|\\bhorror|epouvante|slasher"), ("aventure", "\\baventure|adventure"), ("action", "\\bd'action\\b|\\baction (film|series|thriller|comedy)|action-adventure"),
        ("western", "\\bwestern"), ("guerre", "\\bde guerre\\b|\\bwar (film|drama|novel)|guerre mondiale"), ("espionnage", "espionnage|\\bspy\\b"), ("braquage", "\\bde casse\\b|\\bheist\\b|braquage"),
        ("animation", "d'animation|animated|\\banimee?\\b|dessin anime"), ("documentaire", "documentaire|documentary"), ("romance", "\\bromance|romantique|romantic|roman d'amour|sentimental"),
        ("historique", "\\bhistoriques?\\b|\\bhistorical|en costumes|period drama"), ("biographie", "biographi|biopic"), ("dystopie", "dystopi"), ("post-apocalyptique", "post-?apocalyp"),
        ("super-héros", "super-?heros|superhero"), ("catastrophe", "film catastrophe|disaster film"), ("road movie", "road movie"), ("péplum", "peplum"), ("arts martiaux", "arts martiaux|martial arts|kung-fu"),
        ("noir", "film noir|roman noir|neo-noir"), ("satire", "\\bsatir"), ("conte", "\\bcontes?\\b|fairy tale"), ("philosophie", "philosophi"), ("poésie", "\\bpoesie|poetry|\\bpoemes?\\b"), ("théâtre", "piece de theatre|\\btheatre\\b"),
        ("jeunesse", "pour la jeunesse|litterature jeunesse|young adult|pour enfants|children's"), ("autobiographie", "autobiograph"), ("bande dessinée", "bande dessinee|\\bcomics?\\b|graphic novel"), ("manga", "\\bmangas?\\b"), ("LGBT", "\\blgbt")
    ]
    /// Chaque source vote. Un genre que plusieurs confirment écarte ceux qu'une seule avance : une base ouverte range volontiers une série dans six rayons.
    static func read(_ sources: [String], limit: Int = 4) -> [String] {
        var votes: [(tag: String, n: Int, rank: Int)] = []
        let said = sources.map(\.folded).filter { !$0.isEmpty }
        for (i, c) in clues.enumerated() {
            let n = said.reduce(0) { $0 + ($1.range(of: c.sign, options: .regularExpression) != nil ? 1 : 0) }
            if n > 0 { votes.append((c.tag, n, i)) }
        }
        // « Fantasy » et « fantastique » se traduisent l'un pour l'autre d'une source à l'autre.
        if let a = votes.firstIndex(where: { $0.tag == "fantastique" }), let b = votes.firstIndex(where: { $0.tag == "fantasy" }) { let keep = votes[a].n >= votes[b].n ? a : b, drop = keep == a ? b : a; votes[keep].n += votes[drop].n; votes.remove(at: drop) }
        let top = votes.map(\.n).max() ?? 0
        return votes.filter { $0.n >= min(2, top) }.sorted { ($0.n, $1.rank) > ($1.n, $0.rank) }.prefix(limit).map(\.tag)
    }
    /// Les genres musicaux, dits en français et sans majuscule. Un magasin écrit « Hip-Hop/Rap », un autre « Rap & Hip Hop ».
    static func sound(_ genre: String) -> [String] {
        let f = genre.folded; guard !f.clean.isEmpty else { return [] }
        var out: [String] = []
        for (tag, sign) in sounds where f.range(of: sign, options: .regularExpression) != nil && !out.contains(tag) { out.append(tag) }
        if out.contains("rock alternatif") || out.contains("rock indépendant") || out.contains("hard rock") || out.contains("rock progressif") { out.removeAll { $0 == "rock" } }
        if out.contains("synthpop") || out.contains("k-pop") || out.contains("chanson française") || out.contains("pop indépendante") { out.removeAll { $0 == "pop" } }
        if out.contains("house") || out.contains("techno") || out.contains("ambient") { out.removeAll { $0 == "électro" } }
        if out.isEmpty { out = genre.components(separatedBy: CharacterSet(charactersIn: ",/&;")).map { $0.clean.lowercased() }.filter { (3...22).contains($0.count) && $0 != "music" && $0 != "musique" } }
        return Array(out.prefix(2))
    }
    private static let sounds: [(String, String)] = [
        ("rap", "\\brap\\b|hip[- ]?hop|\\btrap\\b"), ("r&b", "r ?& ?b|\\brnb\\b"), ("soul", "\\bsoul\\b"), ("funk", "\\bfunk"), ("disco", "\\bdisco"), ("jazz", "\\bjazz"), ("blues", "\\bblues"), ("reggae", "\\breggae\\b|dancehall|\\bdub\\b"), ("reggaeton", "reggaeton"),
        ("metal", "\\bmetal\\b"), ("punk", "\\bpunk"), ("hard rock", "hard rock"), ("rock progressif", "prog(ressive)? rock|rock progressif"), ("rock alternatif", "alternati(ve|f)"), ("rock indépendant", "indie rock"), ("pop indépendante", "indie pop|pop inde"), ("rock", "\\brock\\b"),
        ("k-pop", "k-?pop"), ("synthpop", "synth-?pop|new wave"), ("chanson française", "french pop|chanson|variete francaise|pop francaise"), ("pop", "\\bpop\\b"),
        ("house", "\\bhouse\\b"), ("techno", "\\btechno\\b"), ("ambient", "\\bambient|new age"), ("électro", "\\bdance\\b|electro|\\bedm\\b|\\btrance\\b"),
        ("musique classique", "classi(cal|que)|baroque|symphon"), ("opéra", "\\bopera\\b"), ("musique de film", "soundtrack|\\bfilms?\\b|\\bscore\\b|bande originale"), ("folk", "\\bfolk|singer/songwriter|auteur-compositeur"), ("country", "\\bcountry\\b"), ("gospel", "gospel|christian"),
        ("musique latine", "latin"), ("musique africaine", "afro|\\bafri"), ("musique du monde", "world(wide)?|musiques? du monde"), ("musique instrumentale", "instrumental"), ("musique pour enfants", "children|enfants")
    ]
    /// Les catégories d'un article disent parfois le sujet en toutes lettres : « Film sur les rêves », « Labyrinthe au cinéma ». Le reste n'est que classement : pays, prix, lieux de tournage.
    static func subjects(_ categories: [String]) -> [String] {
        var out: [String] = [], seen = Set<String>()
        for c in categories {
            let f = c.folded; var said = ""
            if let m = c.first("^(?:films?|séries? télévisées?|téléfilms?|mini-séries?|romans?|livres?|œuvres?|albums?|jeux? vidéo)(?: [\\p{L}-]+){0,2} (?:sur|traitant d[eu']|évoquant|consacrée?s? [àa])(?: le thème (?:de|du|des))? ?(.+)$") { said = m }
            else if let m = c.first("^(.+?) (?:au cinéma|à la télévision|dans la fiction|dans la littérature|dans l'art et la culture|dans les séries télévisées)$") { said = m }
            else if f.range(of: "\\d|\\b(film|serie|telefilm|roman|livre|album|jeu|prix|oscar|award|golden|cesar|emmy|bafta|festival|article|page|portail|wikipedia|sorti|paru|tourne|doublage|personnage|liste|langue|adapt|projet|naissance|deces|acteur|actrice|realisa|episode|saison|chaine|netflix|personnalite|liees? a)", options: .regularExpression) == nil { said = c }
            said = said.replacingOccurrences(of: "^(?i)(le |la |les |l['’]|un |une |des |du |de la |de l['’])", with: "", options: .regularExpression).clean
            guard said.count > 2, said.count < 48, seen.insert(said.folded).inserted else { continue }
            out.append(said.prefix(1).lowercased() + said.dropFirst())
        }
        return Array(out.prefix(12))
    }
}
