import AppKit
import FoundationModels
import NaturalLanguage

/// Des tags justes : cherchés dans tout l'ouvrage et pas seulement dans sa préface, vérifiés contre le texte, écrits comme ceux que la bibliothèque connaît déjà.
struct Tagger {
    /// Ce que l'on sait d'un document avant de le confier au modèle.
    struct Source {
        var kind: Kind = .note, title = "", author = "", about = "", genre = ""
        var subjects: [String] = [], headings: [String] = [], passages: [String] = [], sample = ""
        /// Ce que l'on tient pour certain, et l'histoire que raconte une œuvre.
        var given: [String] = [], plot = "", tale = false
        var long: Bool { sample.count > 280 }
    }
    @Generable struct Index {
        @Guide(description: "Résumé fidèle en une ou deux phrases courtes, en français, qui commence directement par le sujet, sans « Ce texte », « Ce livre » ni « L’article »") var resume: String
        @Guide(description: "Forme de l’ouvrage", .anyOf(Tagger.forms)) var forme: String
        @Guide(description: "Disciplines ou domaines précis dont il relève, en français : économie, botanique, cuisine, urbanisme, musique…", .count(2)) var domaines: [String]
        @Guide(description: "Sujets dont il parle le plus : noms communs ou noms propres, un ou deux mots chacun, choisis d’abord parmi les mots relevés", .count(5)) var sujets: [String]
    }
    @Generable struct Few {
        @Guide(description: "Noms communs ou noms propres en français, un ou deux mots chacun, qui disent de quoi parle le texte", .maximumCount(3)) var sujets: [String]
    }
    @Generable struct Thing {
        @Guide(description: "Ce que c’est, en français : un nom commun précis, comme « canapé », « restaurant », « journal », « jeu de plateforme », « rock »") var nature: String
        @Guide(description: "Noms français, un ou deux mots chacun : thème, usage, matière, style, univers. Jamais le titre", .count(3)) var themes: [String]
    }
    @Generable struct Themes {
        @Guide(description: "Thèmes de l’histoire, en français : noms communs, un ou deux mots chacun, comme « deuil », « amitié », « captivité », « intelligence artificielle ». Jamais un métier, un nom de personne, un genre, un pays ni le titre", .count(5)) var themes: [String]
    }
    /// Les mots du générique ne disent rien de l'histoire.
    private static let crew: Set<String> = Set("acteur actrice acteurs actrices comedien comedienne realisateur realisatrice realisation producteur productrice production scenariste scenario createur creatrice creation interprete interpretation episode episodes saison saisons serie series film films cinema television tele diffusion streaming plateforme tournage casting personnage personnages heros heroine protagoniste protagonistes audience public critique critiques sortie adaptation roman livre recompense prix genre succes suite spectateur musique bande originale intrigue narration suspense".split(separator: " ").map(String.init))
    static let forms = ["roman", "nouvelles", "conte", "poésie", "théâtre", "bande dessinée", "essai", "biographie", "autobiographie", "correspondance", "entretiens", "journal intime", "manuel", "texte sacré", "discours", "enquête", "tutoriel", "actualité", "autre"]
    /// Mots trop larges ou trop creux pour distinguer une carte d'une autre.
    private static let hollow: Set<String> = Set("""
    vie mort art science monde univers homme hommes femme gens personne temps jour jours annee annees moment fois chose choses partie part cote point sens maniere facon forme formes exemple question reponse probleme idee idees fait faits cas nom noms mot mots phrase \
    lettre lettres conversation conversations discours conseil conseils edition editions traduction volume tome chapitre chapitres partie introduction preface instruction instructions illustration illustrations note notes ecrit ecrits enseignement enseignements lecture lecteur auteur \
    histoire recit pratique pratiques methode technique techniques theorie recherche etude etudes travail experience experiences formation tradition traditions culture personnalite caractere verite verites realite nature etat etats force forces maitre disciple eleve \
    aide besoin but cause effet resultat raison choix action actions mouvement niveau ordre place lieu maison pays effort attitude responsabilite developpement progres changement lumiere main mains tete corps oeil yeux coeur soir matin nuit minute heure heures semaine mois \
    ingredient ingredients jeu jeux fiction star president alternative presentation description mystere mysteres legende legendes bienfait bienfaits connaissance connaissances recette recettes superieur superieure parfait parfaite mental mentale etre plan plans pouvoir pouvoirs passage passages presence influence aspect aspects element elements ensemble groupe systeme base source valeur role \
    volonte destin transformation evolution fraternite publicite esprit esprits sentiment sentiments emotion emotions relation relations rapport rapports article articles page pages site sites contenu contenus produit produits service services prix client clients entreprise societe equipe projet projets outil outils decouverte decouvertes rencontre rencontres quete parcours \
    universel universelle divin divine physique humain humaine interieur interieure personnel personnelle grand grande nouveau nouvelle general generale important importante simple possible pratiquer verifier trouver
    """.split(whereSeparator: \.isWhitespace).map(String.init))
    private static let small: Set = ["de", "du", "des", "la", "le", "les", "l", "d", "et", "en", "a", "au", "aux", "sur", "the", "of"]

    // MARK: Lire l'ouvrage

    static func source(_ card: Card, _ body: Corpus) -> Source {
        var s = Source(kind: card.kind, title: card.name, author: card.author, about: card.kind.isWriting ? "" : card.text.stripped, genre: card.facts["Genre"] ?? "")
        s.subjects = card.lists["subjects"] ?? []; s.given = given(card); s.plot = card.lists["plot"]?.first ?? ""
        s.tale = [.film, .series].contains(card.kind) || card.kind == .book && card.media.isEmpty && Self.fiction(card)
        if card.kind == .site { s.about = ""; s.sample = card.text.stripped.isEmpty ? card.name : card.text.stripped; s.passages = [s.sample]; return s }
        let paragraphs = body.blocks.isEmpty ? (body.plain.clean.isEmpty && !card.media.isEmpty ? body.ocr : body.plain).components(separatedBy: "\n") : body.blocks.filter { $0.form != .heading && $0.form != .image }.map(\.text)
        let whole = paragraphs.reduce(0) { $0 + $1.utf8.count }
        var seen = Set<String>()
        for b in body.blocks where b.form == .heading {
            let t = b.text.clean
            guard s.headings.count < 26 else { break }
            guard t.count > 3, t.count < 80, t.folded.range(of: "^(chapitre|partie|chapter|tome|livre|note|page|\\d+|[ivxlc]+)[ .:\\d]*$|table des matieres|sommaire|copyright|remerciement|du meme auteur|preface|avant-propos|introduction|index|glossaire|bibliographie", options: .regularExpression) == nil, seen.insert(t.folded).inserted else { continue }
            s.headings.append(t)
        }
        if whole < 6000 {
            var text = whole == 0 ? card.text.stripped : paragraphs.joined(separator: "\n")
            if let i = card.lists["ingredients"] { text += "\nIngrédients : " + i.joined(separator: ", ") }
            if let t = card.lists["tracks"] { text += "\nTitres : " + t.prefix(14).joined(separator: ", ") }
            if whole == 0 { s.about = "" }
            s.sample = text; s.passages = [String(text.prefix(5200))]
            return s
        }
        // Les premières pages sont des mentions légales, les dernières un index : on lit au cœur, à intervalles réguliers.
        let from = whole > 60_000 ? whole / 20 : 0, to = whole > 60_000 ? whole - whole / 25 : whole
        let slices = 20, step = (to - from) / slices, size = min(step, 8000)
        var at = 0, slice = 0, room = size, pieces: [String] = [], piece = ""
        for p in paragraphs {
            let end = at + p.utf8.count; defer { at = end }
            guard slice < slices, end > from + slice * step else { continue }
            piece += p + "\n"; room -= p.utf8.count
            if room <= 0 { pieces.append(piece); piece = ""; room = size; slice = max(slice + 1, (end - from) / max(1, step) + (step > size ? 1 : 0)) }
        }
        if !piece.isEmpty { pieces.append(piece) }
        s.sample = pieces.joined(separator: "\n")
        let picks = pieces.count > 4 ? [1, pieces.count * 2 / 5, pieces.count * 3 / 5, pieces.count * 4 / 5].map { pieces[$0] } : pieces
        s.passages = picks.map { Self.excerpt($0, 3000 / picks.count) }
        return s
    }
    /// Un livre dont on n'a que la fiche raconte une histoire, sauf si son rayon ou son titre disent le contraire.
    static func fiction(_ card: Card) -> Bool {
        let g = ((card.lists["genres"] ?? []) + [card.facts["Genre"] ?? ""] + (card.lists["subjects"] ?? [])).joined(separator: " · ").folded
        if g.range(of: "\\b(roman|romans|fiction|novel|fantasy|fantastique|policier|thriller|polar|nouvelles|conte|manga|bande dessinee|comics|theatre|horreur|romance|jeunesse|dystopie)\\b", options: .regularExpression) != nil { return g.range(of: "\\b(non-?fiction|nonfiction|essai|essais|documents?)\\b", options: .regularExpression) == nil }
        if !g.words.isEmpty { return false }
        return card.text.folded.range(of: "\\b(roman|novel|intrigue|heros|heroine)\\b", options: .regularExpression) != nil
    }
    /// L'ouvrage tel que les rayons le lisent.
    static func work(_ s: Source) -> Shelves.Work { Shelves.Work(title: s.title, genre: s.genre, about: s.tale ? s.about + "\n" + s.plot : s.about, subjects: s.subjects, headings: s.headings, sample: s.tale ? "" : s.sample, story: s.tale) }
    /// Les tags qui ne se devinent pas : la nature d'une œuvre, ses genres, la ville d'un lieu.
    static func given(_ card: Card) -> [String] {
        let genre = card.facts["Genre"] ?? "", genres = (card.lists["genres"] ?? []).isEmpty ? Genres.read([genre]) : card.lists["genres"]!
        func themes() -> [String] { let tale = card.kind != .book || fiction(card); return Shelves.read(.init(title: tale ? "" : card.title, genre: tale ? "" : genre, about: card.text + "\n" + (card.lists["plot"]?.first ?? ""), subjects: card.lists["subjects"] ?? [], story: tale), limit: 4).filter { t in !genres.contains { $0.folded == t.folded } } }
        func distinct(_ t: [String]) -> [String] { t.reduce(into: []) { r, x in if !r.contains(where: { $0.folded == x.folded }) { r.append(x) } } }
        return switch card.kind {
        case .film: distinct(["cinéma"] + genres + themes())
        case .series: distinct(["série", "cinéma"] + genres + themes())
        case .book where card.media.isEmpty: distinct((genres.isEmpty ? shelf(genre) : genres) + (genres.isEmpty || genres.contains { ["roman", "bande dessinée", "manga", "théâtre", "poésie", "biographie", "autobiographie", "documentaire", "philosophie", "conte"].contains($0) } || !fiction(card) ? [] : ["roman"]) + themes())
        case .album, .song, .playlist: distinct(["musique"] + Genres.sound(genre))
        case .game: distinct(["jeu vidéo"] + genres)
        case .place: place(card)
        case .product: goods(card)
        default: []
        }
    }
    /// Un objet se retrouve par ce qu'il est, qui le fait et de quoi il est fait. La photo le dit, la fiche le confirme.
    private static func goods(_ card: Card) -> [String] {
        let said = Set((card.name + " " + card.text).words.map(root))
        if let city = card.facts["Ville"] ?? (card.facts["Surface"] == nil ? nil : "") { return ["logement", city.replacingOccurrences(of: "\\S*\\d\\S*", with: "", options: .regularExpression).clean].filter { !$0.isEmpty } }
        // Des oranges posées sur un dessous-de-plat n'en font pas un fruit, et la table derrière une chaise n'est pas en vente.
        let spoken = Glossary.spoken(card.name)
        let seen = card.objects.filter { id in Glossary.entry(id).map { e in e.nature == .thing ? spoken.thing == nil : ![.food, .place, .folk, .moment, .form].contains(e.nature) || said.contains(root(e.word)) && Pigment.named(e.word.folded) == nil && Pigment.named(root(e.word)) == nil } ?? true }
        let color = (card.facts["Couleur"] ?? "").words.lazy.compactMap { Pigment.named($0.folded)?.name.lowercased() }.first ?? "", brand = card.facts["Marque"] ?? ""
        let stuff = (card.facts["Matière"] ?? "").components(separatedBy: CharacterSet(charactersIn: ",/%")).first.map { $0.filter { !$0.isNumber }.clean.lowercased() } ?? ""
        let things = Glossary.shown((spoken.thing.map { [$0] } ?? []) + seen, limit: 3) + Glossary.manners(seen.filter { Glossary.traits[$0]?.axis == "o" })
        return (things + [brand] + Glossary.famous(seen) + spoken.stuff.prefix(1) + [stuff.words.count < 3 ? stuff : "", color] + Glossary.manners(seen)).reduce(into: []) { r, w in if w.count > 1, w.count < 28, r.count < 7, !r.contains(where: { key($0) == key(w) }) { r.append(w) } }
    }
    /// Le rayon du libraire, quand il ne nomme pas un genre : « Romans et littérature », « Sciences sociales ».
    private static func shelf(_ g: String) -> [String] {
        let f = g.folded; if f.range(of: "roman|litterature|\\bfiction\\b", options: .regularExpression) != nil { return ["roman"] }
        return g.isEmpty || g.contains(" et ") || g.contains("&") || f == "livres" ? [] : [g.lowercased()]
    }
    /// Un lieu se retrouve par ce qu'il est et par où il se trouve. Rien d'autre n'en est connu : un modèle à qui l'on demande son « univers » l'invente.
    private static func place(_ card: Card) -> [String] {
        var parts = (card.facts["Adresse"] ?? "").components(separatedBy: CharacterSet(charactersIn: ",\n")).map(\.clean).filter { !$0.isEmpty }
        var land = card.facts["Pays"] ?? ""; if land.isEmpty, parts.count > 1 { land = parts.last! }
        if let last = parts.last, last.folded == land.folded { parts.removeLast() }
        // « 13002 Marseille », « Paris 6e » : le nom sans ses chiffres.
        var city = card.facts["Ville"] ?? ""
        if city.isEmpty { city = parts.reversed().lazy.map { $0.replacingOccurrences(of: "\\S*\\d\\S*", with: "", options: .regularExpression).clean }.first { !$0.isEmpty } ?? "" }
        if land.range(of: "\\d", options: .regularExpression) != nil { land = "" }
        let home = Locale.current.region.flatMap { Locale(identifier: "fr_FR").localizedString(forRegionCode: $0.identifier) } ?? "France"
        return [card.facts["Catégorie"]?.lowercased() ?? "", city, land.folded == home.folded || land.folded == "france" ? "" : land].filter { t in t.count > 1 && t.count < 32 && t.folded != card.title.folded }.reduce(into: []) { r, x in if !r.contains(x) { r.append(x) } }
    }
    /// Commence à une phrase, pas au milieu d'un mot.
    private static func excerpt(_ text: String, _ n: Int) -> String {
        let lines = text.components(separatedBy: "\n").map(\.clean).filter { $0.count > 90 }
        return (lines.isEmpty ? text.clean : lines.dropFirst(lines.count / 3).joined(separator: " ")).clipped(n)
    }

    // MARK: Relever les mots

    /// Tout ce que l'échantillon dit d'un mot : combien de fois, sous quelle orthographe, nom ou adjectif.
    struct Words {
        var nouns: [String: Int] = [:], pairs: [String: Int] = [:], names: [String: Int] = [:]
        var forms: [String: [String: Int]] = [:], adjectives: [String: Int] = [:], known: Set<String> = []
    }
    static func words(_ text: String) -> Words {
        var w = Words(); guard text.count > 60 else { for (i, t) in text.words.enumerated() { w.forms[t.folded, default: [:]][i == 0 ? t.lowercased() : t, default: 0] += 1; w.known.insert(root(t)) }; return w }
        let tagger = NLTagger(tagSchemes: [.nameTypeOrLexicalClass, .lemma]); tagger.string = text
        var before: (word: String, noun: Bool)? = nil, start = true
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameTypeOrLexicalClass, options: [.omitWhitespace, .joinNames]) { tag, r in
            let raw = String(text[r])
            guard let tag, raw.first?.isLetter == true else { before = nil; if let c = raw.first { start = ".!?…:«\n-—\"“".contains(c) }; return true }
            let low = raw.lowercased()
            for part in raw.words { w.known.insert(root(part)); if !start || part != raw { w.forms[part.folded, default: [:]][part, default: 0] += 1 } }
            if start { w.forms[raw.folded, default: [:]][low, default: 0] += 1 }
            let named = [.personalName, .placeName, .organizationName].contains(tag)
            if named, !start || raw.words.count > 1, raw.count > 3 { w.names[raw.clean, default: 0] += 1 }
            if tag == .noun, raw.count > 3 { w.nouns[root(low), default: 0] += 1 }
            if tag == .adjective { w.adjectives[root(low), default: 0] += 1; if let b = before, b.noun { w.pairs[b.word + " " + low, default: 0] += 1 } }
            before = (low, tag == .noun); start = false
            return true
        }
        return w
    }
    /// Singulier et pluriel d'un même mot se confondent.
    static func root(_ word: String) -> String {
        let f = word.folded; return f.count > 4 && (f.hasSuffix("s") || f.hasSuffix("x")) ? String(f.dropLast()) : f
    }
    static func key(_ tag: String) -> String { tag.folded.words.filter { !small.contains($0) }.map(root).joined(separator: " ") }

    // MARK: Choisir

    static func read(_ s: Source, vocabulary: [(tag: String, count: Int)]) async -> (tldr: String, tags: [String])? {
        let w = await Task.detached(priority: .utility) { words(s.sample) }.value
        if s.kind == .place { return ("", s.given) }
        guard Mindset.available else { let t = s.given + Shelves.read(Tagger.work(s)).filter { x in !s.given.contains { key($0) == key(x) } }; return t.isEmpty ? nil : ("", Array(t.prefix(6))) }
        if s.tale { return ("", await tale(s, vocabulary)) }
        let shelved = align(await Task.detached(priority: .utility) { Shelves.read(Tagger.work(s)) }.value, vocabulary)
        if [.album, .song, .playlist].contains(s.kind) { return ("", s.given) }
        if !s.long || s.kind == .product {
            // Un jeu, une app ou un produit se range d'abord par ce qu'il est.
            if !s.kind.isWriting, ![.post, .article, .pdf].contains(s.kind) {
                guard let r = await Mindset.ask("Tu ranges des objets sous les mots qu’une personne taperait pour les retrouver. Tu réponds toujours en français, avec des noms justes. Tu n’inventes rien.", "Nature : \(s.kind.label)\nTitre : \(s.title)\nDe : \(s.author)\nGenre : \(s.genre)\n\(s.sample.prefix(1200))", Thing.self) else { return s.kind == .product && !s.given.isEmpty ? ("", s.given) : nil }
                // La photo et la fiche d'un objet disent déjà l'essentiel : le modèle n'y ajoute que son nom, sans imaginer d'univers.
                if s.kind == .product {
                    // Une boutique anglaise souffle « trivet » : un nom que le dictionnaire français ignore ne range rien ici.
                    func french(_ l: [String]) async -> [String] { await MainActor.run { l.filter { w in w.components(separatedBy: " ").allSatisfy { Mindset.french($0) } } } }
                    let own = await french(await settle([], loose: [r.nature], s, w, vocabulary, limit: 1)), more = s.given.isEmpty ? await french(await settle([], loose: r.themes, s, w, vocabulary, limit: 2)) : []
                    return ("", union(s.given, own, more, limit: 8))
                }
                let more = await settle([], loose: genres(s.genre) + [r.nature] + r.themes, s, w, vocabulary, limit: 4)
                return ("", union(s.given, shelved.prefix(2).map { $0 }, more, limit: 5))
            }
            let plain = [s.title, s.author, s.genre, s.about, s.sample].filter { !$0.isEmpty }.joined(separator: "\n")
            // Trois mots griffonnés n'ont pas de thème : mieux vaut aucun tag qu'un tag inventé.
            guard plain.words.count > 3 else { return ("", shelved) }
            guard let r = await Mindset.ask("Tu aides une personne à retrouver ce qu’elle garde. Tu réponds en français, avec des noms concrets, jamais des verbes.", "Nature : \(s.kind.label)\n\(plain.prefix(3000))", Few.self) else { return nil }
            var all = w; for t in plain.words { all.known.insert(root(t)); all.forms[t.folded, default: [:]][t.lowercased(), default: 0] += 1 }
            let foreign = plain.count > 60 && NLLanguageRecognizer.dominantLanguage(for: plain) != .french
            return ("", union(shelved, foreign ? await settle([], loose: r.sujets, s, all, vocabulary, limit: 3, foreign: true) : await settle(r.sujets, loose: [], s, all, vocabulary, limit: 3), limit: 4))
        }
        let nouns = w.nouns.filter { $0.value > 2 && !hollow.contains($0.key) }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(22).map { spell($0.key, w) }
        let names = w.names.filter { $0.value > 2 }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(9).map(\.key)
        let pairs = w.pairs.filter { $0.value > 3 && !hollow.contains(root(String($0.key.split(separator: " ")[0]))) }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(8).map(\.key)
        let prompt = [("Titre", s.title), ("Auteur", s.author), ("Rayon", s.genre), ("Sujets donnés par l’éditeur", s.subjects.joined(separator: ", ").clipped(240)), ("Présentation", s.about.clipped(700)),
                      ("Chapitres", s.headings.joined(separator: " · ").clipped(620)), ("Mots relevés dans tout le texte", (pairs + nouns + names).joined(separator: ", ").clipped(640)), ("Extraits", "\n" + s.passages.joined(separator: "\n…\n"))]
            .filter { !$0.1.clean.isEmpty }.map { "\($0.0) : \($0.1)" }.joined(separator: "\n")
        guard let r = await Mindset.ask("Tu es bibliothécaire. Tu ranges un document sous les mots qu’une personne taperait pour le retrouver. Tu réponds toujours en français, avec les accents. Tu ne donnes ni date, ni adjectif seul, ni mot passe-partout comme « vie », « monde » ou « enseignement ». Tu résumes seulement ce qui est écrit, sans rien inventer.",
                                        "Nature : \(s.kind.label)\n\(prompt)", Index.self) else { return nil }
        // Les mots du titre et des chapitres comptent autant que ceux du texte.
        var all = w; for t in (s.title + " " + s.about + " " + s.headings.joined(separator: " ") + " " + s.subjects.joined(separator: " ")).words { all.known.insert(root(t)) }
        // Un texte étranger ne contient pas les mots français : le dictionnaire suffit alors à les valider.
        let foreign = NLLanguageRecognizer.dominantLanguage(for: String(s.sample.prefix(4000))) != .french, work = [.film, .series, .album, .song, .game, .podcast, .app].contains(s.kind)
        // Les rayons d'abord : ils disent la même chose du même sujet d'un ouvrage à l'autre. Le modèle ne complète que par ce que l'ouvrage affiche ou répète.
        let shown = Set((s.title + " " + s.headings.joined(separator: " ") + " " + s.about + " " + s.subjects.joined(separator: " ")).words.map(root)), often = Set(w.nouns.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(9).filter { $0.value > max(5, s.sample.count / 9000) }.map(\.key))
        func solid(_ t: String) -> Bool {
            let k = key(t).split(separator: " ").map(String.init); guard !k.isEmpty, k.allSatisfy({ shown.contains($0) || often.contains($0) }) else { return false }
            // Deux mots mis ensemble doivent l'être aussi dans l'ouvrage : « situations cocasses » n'y est qu'une tournure.
            return k.count == 1 || Shelves.named(t) != nil || w.pairs[t.lowercased()] ?? 0 > 1 || w.names.contains { $0.value > 1 && $0.key.folded == t.folded }
        }
        let person = named(s, w).map { [$0] } ?? [], main = union(work ? genres(s.genre) : [], person, shelved, limit: 6), room = max(shelved.count < 3 ? 5 - main.count : s.kind == .book ? 0 : 5 - main.count, 0)
        let said = room == 0 ? [] : foreign || work ? await settle([], loose: r.sujets.filter { foreign || solid($0) } + r.domaines.compactMap(Shelves.named), s, all, vocabulary, limit: room + 1, foreign: foreign) : await settle(r.sujets.filter(solid), loose: r.domaines.compactMap(Shelves.named), s, all, vocabulary, limit: room + 1)
        let tags = union(main, said, limit: max(main.count, min(6, main.count + room))), shape = form(s, r.forme)
        return (direct(r.resume.clean), shape.map { f in Array(tags.filter { key($0) != key(f) }.prefix(6)) + [f] } ?? tags)
    }
    /// La personne ou le lieu que le titre nomme et dont tout l'ouvrage parle : « Conversations avec Goethe ».
    private static func named(_ s: Source, _ w: Words) -> String? {
        let runs = s.title.matches("(?-i)\\p{Lu}[\\p{L}’'-]+(?: \\p{Lu}[\\p{L}’'-]+){1,3}").map { $0[0] }.filter { $0.folded != s.title.folded }; guard !runs.isEmpty else { return nil }
        let text = s.sample.folded
        return runs.filter { r in
            guard w.names.contains(where: { $0.key.folded.contains(r.folded) }) else { return false }
            var n = 0, from = text.startIndex; while n < 5, let f = text.range(of: r.folded, range: from..<text.endIndex) { n += 1; from = f.upperBound }
            return n > 4
        }.first
    }
    /// Plusieurs listes en une, sans doublon ni singulier-pluriel.
    static func union(_ lists: [String]..., limit: Int) -> [String] {
        var out: [String] = [], seen = Set<String>()
        for t in lists.joined() where out.count < limit { let k = key(t); if !k.isEmpty, seen.insert(k).inserted, !seen.contains(where: { $0 != k && $0.split(separator: " ").contains(Substring(k)) && k.count > 3 }) { out.append(t) } }
        return out
    }
    /// Un tag que la personne écrit déjà à sa façon garde son orthographe.
    static func align(_ tags: [String], _ vocabulary: [(tag: String, count: Int)]) -> [String] {
        guard !vocabulary.isEmpty else { return tags }
        var known: [String: (tag: String, count: Int)] = [:]
        for v in vocabulary { let k = key(v.tag); if v.count > known[k]?.count ?? 0 { known[k] = v } }
        return tags.map { t in known[key(t)].flatMap { $0.count > 2 ? $0.tag : nil } ?? t }
    }
    /// Une image se range par ce qu'elle montre, puis par ce qui y est écrit quand elle est faite pour être lue.
    static func picture(_ labels: [String], text: String, vocabulary: [(tag: String, count: Int)]) async -> [String] {
        let seen = Glossary.tags(labels), few = text.words.count
        guard few > 11, Glossary.written(labels) || few > 40 || seen.isEmpty else { return align(seen, vocabulary) }
        let shelved = Shelves.read(.init(sample: text), limit: 3); var said: [String] = []
        if Mindset.available, let r = await Mindset.ask("Tu aides une personne à retrouver une image d’après ce qui y est écrit. Tu réponds en français, avec des noms concrets, jamais des verbes.", String(text.prefix(1800)), Few.self) {
            var w = words(text); for t in text.words { w.known.insert(root(t)) }
            for t in await settle(r.sujets, loose: [], Source(kind: .image, sample: text), w, vocabulary, limit: 3) {
                // Un mot mal lu n'est pas un tag : il existe en français, ou c'est un nom écrit avec sa majuscule.
                var sound = true; for x in t.words where x.count > 2 && !(x.first!.isUppercase && Names.speaks(x)) { if await !Mindset.french(x) { sound = false } }
                if sound { said.append(t) }
            }
        }
        return union(Glossary.famous(labels), align(shelved, vocabulary), said, align(seen, vocabulary), limit: 9)
    }
    /// Une histoire se range par ses genres, déjà connus, puis par ses thèmes : ceux que le résumé dit en toutes lettres d'abord.
    private static func tale(_ s: Source, _ vocabulary: [(tag: String, count: Int)]) async -> [String] {
        let story = [s.plot, s.plot.isEmpty ? s.sample : s.about.isEmpty ? s.sample : s.about].filter { !$0.isEmpty }.joined(separator: "\n").clipped(2600)
        let have = Set(s.given.map(key)), shelved = await Task.detached(priority: .utility) { Shelves.read(Tagger.work(s), limit: 4) }.value.filter { !have.contains(key($0)) }
        let base = union(s.given, align(shelved, vocabulary), limit: 8)
        // Le modèle n'est interrogé que si l'histoire ne s'est pas rangée d'elle-même, et ne propose que ce qu'elle dit en toutes lettres.
        guard base.count - s.given.count < 2, base.count < 6, story.words.count > 25,
              let r = await Mindset.ask("Tu es bibliothécaire. Tu dis de quoi parle une histoire, avec les mots qu’une personne taperait pour la retrouver. Tu réponds toujours en français, avec les accents. Tu ne gardes que des thèmes présents dans le résumé, sans rien inventer.",
                                        ["Nature : \(s.kind.label)", "Titre : \(s.title)", s.given.isEmpty ? "" : "Déjà connu : \(s.given.joined(separator: ", "))", "Histoire : \(story)"].filter { !$0.isEmpty }.joined(separator: "\n"), Themes.self) else { return base }
        let w = await Task.detached(priority: .utility) { words(story) }.value, names = Set(s.author.folded.words + s.title.folded.words)
        let kept = r.themes.filter { t in !t.folded.words.contains { crew.contains($0) || names.contains($0) } && (Shelves.named(t) != nil || key(t).split(separator: " ").allSatisfy { w.known.contains(String($0)) }) }
        var about = s; about.sample = story
        return union(base, await settle([], loose: kept, about, w, vocabulary, limit: 2), limit: min(8, base.count + 2))
    }
    /// Les genres des catalogues, dans les mots de tous les jours.
    private static func genres(_ genre: String) -> [String] {
        let plain = ["alternative": "rock alternatif", "indie rock": "rock indépendant", "r&b/soul": "soul", "hip-hop/rap": "rap", "dance": "électro", "electronic": "électro", "singer/songwriter": "folk", "soundtrack": "musique de film", "classical": "musique classique", "french pop": "chanson française", "worldwide": "musique du monde", "jeux": "jeu", "productivity": "productivité", "action & adventure": "aventure", "sci-fi & fantasy": "science-fiction", "comedy": "comédie", "drama": "drame", "horror": "horreur", "thriller": "thriller", "documentary": "documentaire", "indépendant": "jeu indépendant"]
        return genre.components(separatedBy: ",").map(\.clean).filter { !$0.isEmpty }.prefix(2).compactMap { g in plain[g.lowercased()] ?? (g.contains("&") || g.contains(" et ") || g.contains("/") ? nil : g) }
    }
    /// Un titre ou un rayon disent la forme mieux qu'un modèle. Sans eux, on ne le croit que sur ce qui ne prête pas à confusion.
    private static func form(_ s: Source, _ guess: String) -> String? {
        guard [.book, .pdf].contains(s.kind) else { return nil }
        let t = s.title.folded, g = (s.genre + " " + s.subjects.joined(separator: " ")).folded, all = t + " " + String(s.about.prefix(400)).folded
        for (form, clue) in [("correspondance", "\\b(lettres|correspondance|conseils de)\\b"), ("entretiens", "\\b(entretiens|conversations|dialogues)\\b"), ("journal intime", "\\bjournal\\b"), ("biographie", "\\b(biographie|vie de|chroniques? de)\\b"), ("autobiographie", "\\b(autobiographie|memoires)\\b")] where t.range(of: clue, options: .regularExpression) != nil { return form }
        for (form, clue) in [("bande dessinée", "bande dessinee|comics|manga"), ("poésie", "poesie|poetry"), ("théâtre", "theatre|drama"), ("biographie", "biograph"), ("nouvelles", "nouvelles|short stories"), ("roman", "roman|fiction|novel|litterature")] where g.range(of: clue, options: .regularExpression) != nil { return form }
        if ["manuel", "biographie", "autobiographie", "correspondance", "texte sacré"].contains(guess), all.contains(String(guess.folded.prefix(6))) { return guess }
        return nil
    }
    /// « Ce livre est une histoire de… » : autant commencer par l'histoire.
    static func direct(_ s: String) -> String {
        let t = s.replacingOccurrences(of: "^(Ce|Cet|Cette|Le|L['’]) ?(livre|ouvrage|texte|article|document|recueil|manuel|recette|page) (est|contient|propose|présente|rassemble) (?=(un|une|des|le|la|les|l['’]))", with: "", options: .regularExpression)
            .replacingOccurrences(of: "^(Ce|Cet|Cette|Le|L['’]) ?(livre|ouvrage|texte|article|document|recueil|manuel|recette|page) (?=\\p{Ll}{3,}e\\b)", with: "", options: .regularExpression)
        return t.prefix(1).uppercased() + t.dropFirst()
    }
    /// Sans modèle : les noms qui reviennent le plus, et le rayon du libraire.
    static func plain(_ s: Source, vocabulary: [(tag: String, count: Int)]) async -> [String] {
        let w = words(s.sample)
        let top = w.names.filter { $0.value > 3 }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(2).map(\.key) + w.nouns.filter { $0.value > 2 && !hollow.contains($0.key) }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(5).map { spell($0.key, w) }
        return await settle(Array(top), loose: [], s, w, vocabulary, limit: 6)
    }
    /// Étiquettes d'image : rien à vérifier dans un texte, mais la même orthographe et le même vocabulaire.
    static func settle(labels: [String], vocabulary: [(tag: String, count: Int)]) async -> [String] { await settle([], loose: labels, Source(kind: .image), Words(), vocabulary, limit: 7) }

    /// `strict` doit se lire dans le texte. `loose` nomme un domaine : il suffit qu'il existe.
    private static func settle(_ strict: [String], loose: [String], _ s: Source, _ w: Words, _ vocabulary: [(tag: String, count: Int)], limit: Int, foreign: Bool = false) async -> [String] {
        var known: [String: (tag: String, count: Int)] = [:]
        for v in vocabulary { let k = key(v.tag); if v.count > known[k]?.count ?? 0 { known[k] = v } }
        var out: [String] = [], taken = Set<String>()
        for (raw, sure) in strict.map({ ($0, false) }) + loose.map({ ($0, true) }) {
            for whole in Mindset.tidy([raw]) {
                // « conscience supérieure » : l'adjectif creux tombe, le nom reste.
                let spread = whole.components(separatedBy: " "), one = spread.count == 2 && empty(spread[1]) && !empty(spread[0]) ? spread[0] : whole
                let k = key(one), parts = k.split(separator: " ").map(String.init)
                // « Newman/Rote » : une ligne de crédits, pas un sujet.
                guard !k.isEmpty, k != key(s.title), one.rangeOfCharacter(from: .decimalDigits.union(CharacterSet(charactersIn: "/|\\@©®"))) == nil, !parts.allSatisfy(empty), !(parts.count == 2 && empty(parts[0])) else { continue }
                // « yoga » et « pratique de yoga » : le plus court dit tout.
                guard !taken.contains(k), !taken.contains(where: { t in let a = Set(t.split(separator: " ").map(String.init)); return a.isSubset(of: parts) && a.count < parts.count && parts.filter { !a.contains($0) }.allSatisfy(empty) }) else { continue }
                // « magie » n'ajoute rien à « magie noire ».
                guard !taken.contains(where: { $0.contains(" ") && Set(parts).isSubset(of: $0.split(separator: " ").map(String.init)) }) else { continue }
                let there = parts.allSatisfy(w.known.contains)
                // Un domaine absent d'un livre entier est une invention.
                if !there, !sure || s.sample.count > 20_000 && !foreign { continue }
                if parts.count == 1, w.adjectives[k] ?? 0 > w.nouns[k] ?? 0 { continue }
                var spelled = known[k]?.tag
                if spelled == nil { spelled = await write(one, w, there: there && !foreign, foreign: foreign) }
                guard let tag = spelled else { continue }
                // L'auteur est déjà écrit sous le titre. Son nom ne devient un tag que si d'autres cartes le portent.
                if Set(parts).isSubset(of: key(s.author).split(separator: " ").map(String.init)), known[k] == nil, !s.title.folded.contains(tag.folded) { continue }
                taken.insert(k); out.append(tag)
            }
        }
        return Array(out.prefix(limit))
    }
    private static func empty(_ word: String) -> Bool { let r = root(word); return hollow.contains(r) || hollow.contains(r + "s") || hollow.contains(word.folded) }
    /// Noms communs qui changent de sens avec une majuscule.
    private static let sacred: Set = ["mere", "pere", "dieu", "christ", "eglise", "etat", "bible", "coran"]
    /// L'orthographe du texte lui-même : ses accents, et ses majuscules quand c'est un nom propre.
    private static func spell(_ word: String, _ w: Words) -> String {
        let f = word.folded, forms = w.forms[f] ?? w.forms[f + "s"] ?? w.forms[f + "x"] ?? [:]
        // Une couverture crie en capitales : la moindre occurrence ordinaire dit mieux comment le mot s'écrit.
        let calm = forms.filter { !shouted($0.key) }, best = (calm.isEmpty ? forms : calm).max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? word
        return best.first?.isUppercase == true && best.dropFirst().contains(where: \.isLowercase) ? best : best.lowercased()
    }
    private static func shouted(_ t: String) -> Bool { t.count > 1 && t.contains(where: \.isLetter) && !t.contains(where: \.isLowercase) }
    private static func write(_ tag: String, _ w: Words, there: Bool, foreign: Bool = false) async -> String? {
        var out: [String] = []
        for word in tag.components(separatedBy: " ") where !word.isEmpty {
            if w.forms[word.folded] != nil, !foreign || w.names.keys.contains(where: { $0.folded.words.contains(word.folded) }) {
                let best = spell(word, w)
                // Écrit seulement en capitales : le dictionnaire rend les accents, et un mot qu'il ignore est un nom propre.
                if !foreign, let f = w.forms[word.folded], f.keys.allSatisfy(shouted) { out.append(await dictionary(best) ?? best.capitalized); continue }
                // « Yoga » ou « Ashram » restent des noms communs, même dans un livre qui les écrit avec révérence.
                if best.first?.isUppercase == true, !tag.contains(" "), !sacred.contains(word.folded), w.names[best] ?? 0 < 3, let plain = await dictionary(best.lowercased()) { out.append(plain) } else { out.append(best) }
                continue
            }
            // Inconnu du texte : il doit au moins être un mot français, accents compris.
            guard let good = await dictionary(word) else { if there { out.append(word); continue }; return nil }
            out.append(good)
        }
        return out.joined(separator: " ")
    }
    @MainActor private static func dictionary(_ word: String) -> String? {
        let checker = NSSpellChecker.shared
        func right(_ s: String) -> Bool { checker.checkSpelling(of: s, startingAt: 0, language: "fr", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound }
        if right(word) || right(word.capitalized) { return right(word) ? word : word.capitalized }
        return checker.guesses(forWordRange: NSRange(location: 0, length: word.utf16.count), in: word, language: "fr", inSpellDocumentWithTag: 0)?.first { $0.folded == word.folded }
    }
}
