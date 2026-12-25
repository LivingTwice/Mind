import Foundation

/// Cartes de démonstration : une par nature, pour voir l'app respirer dès la première ouverture.
@MainActor enum Samples {
    static func install(_ store: Store) {
        guard store.db.pref("examples") == nil else { return }
        store.db.setPref("examples", "1")
        guard store.cards.isEmpty else { return }
        // Une bibliothèque toute neuve : quelqu'un découvre Mind.
        store.db.setPref("tour", "due")
        var cards: [Card] = [], bodies: [String: Corpus] = [:]
        @discardableResult func add(_ k: Kind, _ title: String = "", _ set: (inout Card) -> Void = { _ in }) -> String {
            var c = Card(k, title); c.example = true; c.phase = .ready
            c.created = Date().addingTimeInterval(-Double(cards.count) * 100_800 - 3600); c.touched = c.created
            set(&c)
            if !c.cover.isEmpty { c.cover = "sample:Samples/" + c.cover; if c.kind.isPicture { c.media = c.cover } }
            cards.append(c); return c.id
        }
        add(.album, "Moon Safari") { $0.author = "Air"; $0.colors = ["#F6EFE2", "#E4572E", "#1F3A5F", "#F3B63F"]; $0.facts = ["Année": "1998", "Genre": "Électronique"]; $0.mindTags = ["musique", "électronique", "nuit"]; $0.lists["tracks"] = ["La femme d’argent", "Sexy Boy", "All I Need", "Kelly Watch the Stars", "Talisman", "Remember", "You Make It Easy", "Ce matin-là", "New Star in the Sky", "Le voyage de Pénélope"]; $0.url = "https://music.apple.com/fr/album/moon-safari/697194953" }
        add(.image, "Sommets") { $0.cover = pick("photo-1464822759023"); $0.mindTags = ["montagne", "brume", "nature"] }
        add(.quote) { $0.text = "J’ai embrassé l’aube d’été."; $0.author = "Arthur Rimbaud"; $0.mindTags = ["poésie", "été", "aube"]; $0.colors = ["#E9A23B", "#F6DD9A", "#C96E3B"] }
        add(.film, "Perfect Days") { $0.author = "Wim Wenders"; $0.colors = ["#24452F", "#C9A24B", "#EFE6D2", "#1D2B45"]; $0.facts = ["Année": "2023", "Durée": "2 h 04"]; $0.wanted = true; $0.mindTags = ["cinéma", "Tokyo", "quotidien"]; $0.text = "À Tokyo, un homme nettoie des toilettes publiques. Ses journées se ressemblent, et il y trouve de quoi s’émerveiller." }
        let trip = add(.note) { $0.text = "# Dimanche au lac\n\n- [x] Charger l’appareil photo\n- [ ] Partir avant huit heures\n- [ ] Trouver un point de vue pour le soir\n- [ ] Pain, fromage, abricots\n\nNe rien prévoir d’autre."; $0.tags = ["week-end"]; $0.mindTags = ["voyage", "lac"] }
        add(.book, "Le Petit Prince") { $0.author = "Antoine de Saint-Exupéry"; $0.colors = ["#23315C", "#F2C14E", "#F3EEDF", "#8E7CC3"]; $0.facts = ["Année": "1943", "Genre": "Conte", "Pages": "96", "Langue": "Français"]; $0.done = true; $0.mindTags = ["littérature", "enfance", "étoiles"] }
        let less = add(.article, "L’art de faire moins") {
            $0.cover = pick("photo-1494438639946"); $0.aspect = 1.49; $0.author = "Carnet d’atelier"; $0.facts = ["Source": "Carnet d’atelier", "Lecture": "2 min"]; $0.mindTags = ["design", "intérieur", "lumière"]
            $0.tldr = "Retirer jusqu’à ce que chaque chose compte. Une lampe, un mur, et la distance entre les deux suffisent à composer une pièce."
        }
        bodies[less] = Corpus(blocks: [Block(text: "Dans une pièce presque vide, une lampe suffit pour donner une direction au regard. Tout se joue alors dans la distance entre deux choses, dans la lumière qui glisse le long d’un mur."), Block(text: "On croit souvent qu’il faut ajouter. Une affiche, un cadre, une plante de plus. Pourtant la pièce dont on se souvient est celle où l’on a pu respirer."), Block(form: .heading, text: "Commencer par le vide"), Block(text: "En dessinant une page, on peut commencer par là. Laisser de la place à ce qui compte, et observer le silence entre les lignes. Ce que l’on retire donne du poids à ce qui reste."), Block(form: .quote, text: "La distance entre deux objets est aussi un objet."), Block(text: "Essaie pendant une semaine. Enlève une chose par jour de la pièce où tu travailles. Le septième jour, regarde ce que tu as envie de remettre. C’est la seule liste dont tu avais besoin."), Block(form: .heading, text: "Une lampe, un mur"), Block(text: "Le mur vert de la photographie n’a rien d’extraordinaire. La lampe non plus. Mais l’une éclaire l’autre, et personne n’a cru bon d’expliquer pourquoi.")], marks: ["Ce que l’on retire donne du poids à ce qui reste."])
        add(.palette, "Dunes") { $0.colors = ["#203C38", "#78998E", "#E7D7B5", "#F69B61", "#E95935"]; $0.mindTags = ["couleurs", "désert"] }
        add(.recipe, "Tarte aux figues et au miel") { $0.facts = ["Temps": "50 min", "Pour": "6 personnes"]; $0.lists = ["ingredients": ["1 pâte brisée", "12 figues mûres", "3 cuillères à soupe de miel", "80 g de poudre d’amande", "2 œufs", "20 cl de crème", "1 brin de thym"], "steps": ["Préchauffe le four à 190 °C et étale la pâte dans un moule.", "Mélange les œufs, la crème, la poudre d’amande et deux cuillères de miel.", "Verse sur la pâte, puis dispose les figues coupées en quatre.", "Enfourne 35 minutes, jusqu’à ce que les bords dorent.", "Nappe avec le reste du miel et effeuille le thym."]]; $0.mindTags = ["cuisine", "automne", "dessert"] }
        add(.image, "Tokyo, minuit") { $0.cover = pick("photo-1519608487953"); $0.mindTags = ["Tokyo", "nuit", "ville"] }
        add(.highlight, "L’art de faire moins") { $0.text = "Ce que l’on retire donne du poids à ce qui reste."; $0.author = "Carnet d’atelier"; $0.links = [less]; $0.mindTags = ["design"]; $0.colors = ["#7A8F6B", "#DDE3CF"] }
        add(.playlist, "Dimanche lent") { $0.author = "Moi"; $0.colors = ["#E2725B", "#F1E6D2", "#2B4C7E", "#E9A23B"]; $0.mindTags = ["musique", "calme"] }
        add(.image, "Équinoxe, étude de forme") { $0.cover = "Equinoxe.png"; $0.mindTags = ["affiche", "graphisme", "typographie"] }
        add(.site, "ArchDaily") { $0.url = "https://www.archdaily.com/"; $0.cover = pick("photo-1487958449943"); $0.text = "Architecture et projets contemporains."; $0.mindTags = ["architecture", "design"] }
        add(.code, "Ressort critique") { $0.facts["Langage"] = "Swift"; $0.text = "struct Spring {\n    var stiffness = 170.0\n\n    // Aucun rebond, retour rapide.\n    var damping: Double {\n        2 * stiffness.squareRoot()\n    }\n\n    func value(at t: Double) -> Double {\n        let w = stiffness.squareRoot()\n        return 1 - exp(-w * t) * (1 + w * t)\n    }\n}"; $0.mindTags = ["code", "animation"] }
        add(.image, "Fougères") { $0.cover = pick("photo-1497250681960"); $0.mindTags = ["plantes", "vert", "forêt"] }
        add(.book, "Les Fleurs du mal") { $0.author = "Charles Baudelaire"; $0.facts = ["Année": "1857", "Genre": "Poésie", "Langue": "Français"]; $0.wanted = true; $0.mindTags = ["poésie", "littérature"]; $0.colors = ["#5B1F3A", "#D98BA5", "#F2E3D5", "#22314F"] }
        add(.place, "Jardin du Luxembourg") { $0.facts = ["Adresse": "Paris 6e", "lat": "48.8462", "lon": "2.3372"]; $0.wanted = true; $0.mindTags = ["Paris", "jardin", "promenade"] }
        add(.image, "Vagues") { $0.cover = pick("photo-1518837695005"); $0.mindTags = ["mer", "eau", "bleu"] }
        add(.quote) { $0.text = "Le beau est toujours bizarre."; $0.author = "Charles Baudelaire"; $0.colors = ["#7C62CF", "#D5C2F0"]; $0.mindTags = ["art", "beauté"] }
        add(.album, "Gymnopédies") { $0.author = "Erik Satie"; $0.facts = ["Année": "1888", "Genre": "Piano"]; $0.colors = ["#1F4D3F", "#B9D3B0", "#F4EFE1", "#E9A23B"]; $0.mindTags = ["musique", "piano", "calme"] }
        add(.repo, "swift") { $0.author = "swiftlang"; $0.url = "https://github.com/swiftlang/swift"; $0.text = "The Swift Programming Language"; $0.facts = ["Langage": "Swift"]; $0.mindTags = ["code", "open source"] }
        add(.product, "Lampe d’atelier") { $0.cover = pick("photo-1494438639946"); $0.aspect = 1.1; $0.facts = ["Prix": "89 €", "Matière": "Métal laqué"]; $0.wanted = true; $0.mindTags = ["lampe", "bureau", "design"] }
        add(.note) { $0.text = "## La couleur des heures\n\nRefaire le même trajet, au même endroit, du ==bleu de l’aube== au rose du soir. Un nuancier pour chaque heure.\n\n- Une photo par heure\n- Toujours la même focale\n- Commencer par [[Dimanche au lac|\(trip)]]"; $0.mindTags = ["photo", "projet"] }
        add(.image, "Fleurs") { $0.cover = pick("photo-1490312278390"); $0.mindTags = ["fleurs", "printemps"] }
        add(.film, "Le Voyage dans la Lune") { $0.author = "Georges Méliès"; $0.facts = ["Année": "1902", "Durée": "14 min"]; $0.colors = ["#1B2440", "#C9A94F", "#F3E9D0", "#7A3B2E"]; $0.mindTags = ["cinéma", "lune", "science-fiction"] }
        add(.image, "La route de l’Ouest") { $0.cover = pick("photo-1500530855697"); $0.mindTags = ["route", "désert", "voyage"] }
        add(.post) { $0.author = "Carnet de marche"; $0.facts["Compte"] = "@carnetdemarche"; $0.text = "Marcher sans destination, c’est la seule façon d’arriver partout."; $0.mindTags = ["marche", "lenteur"] }
        add(.palette, "Après la pluie") { $0.colors = ["#302D4B", "#647398", "#989DC3", "#D1CBDD", "#FADACC"]; $0.mindTags = ["couleurs", "pluie"] }
        add(.image, "Au bord du jour") { $0.cover = pick("photo-1507525428034"); $0.mindTags = ["plage", "mer", "lumière"] }

        for i in cards.indices where !cards[i].cover.isEmpty && cards[i].aspect == 1 { cards[i].aspect = Eye.aspect(store.file(cards[i].cover)) }
        cards[0].pinned = 1; cards[4].pinned = 2; cards[7].pinned = 3
        store.save(cards)
        for (id, b) in bodies { store.setBody(id, b) }
        var sea = Space(); sea.id = "example-bleu"; sea.name = "Grand air"; sea.color = "#3F7BD6"; sea.members = cards.filter { ["Sommets", "Vagues", "Au bord du jour", "Fougères", "La route de l’Ouest", "Jardin du Luxembourg"].contains($0.title) }.map(\.id)
        var music = Space(); music.id = "example-musique"; music.name = "À écouter"; music.color = "#E9A23B"; music.rule = "musique"
        var form = Space(); form.id = "example-design"; form.name = "Formes et matières"; form.color = "#D06AA8"; form.rule = "#design"
        for s in [form, music, sea] { store.put(s) }
        // Couleurs et empreintes calculées une fois, hors du fil principal.
        let work = cards.filter { !$0.cover.isEmpty }.map { ($0.id, store.file($0.cover)) }
        Task.detached(priority: .userInitiated) {
            for (id, url) in work { let s = Eye.look(url, deep: .colors); await MainActor.run { store.update(id) { $0.colors = s.colors }; if !s.print.isEmpty { store.setPrint(id, s.print) } } }
        }
    }
    static func pick(_ prefix: String) -> String {
        let folder = Bundle.main.bundleURL.appending(path: "Contents/Resources/Samples")
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).first { $0.contains(prefix.replacingOccurrences(of: "photo-", with: "")) } ?? ""
    }
}
