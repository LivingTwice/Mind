import Foundation

/// Les rayons d'une bibliothèque, dits toujours de la même façon. Un sujet n'est retenu que si l'ouvrage le montre : son titre, ses sujets, ses chapitres, ou des mots qui y reviennent. Deux livres de yoga portent ainsi le même tag, quoi qu'en pense un modèle.
enum Shelves {
    /// Ce que l'on sait d'un ouvrage. `story` : une histoire, dont on cherche les thèmes et non les disciplines.
    struct Work { var title = "", genre = "", about = "", subjects: [String] = [], headings: [String] = [], sample = "", story = false }
    private struct Shelf { var tag: String, kind: Character, weight: Double, whole: [String], start: [String], phrase: [String] }

    /// Les rayons d'un ouvrage, du plus évident au moins évident.
    static func read(_ w: Work, limit: Int = 5) -> [String] { Array(rank(w).prefix(limit).map(\.tag)) }
    static func rank(_ w: Work) -> [(tag: String, score: Double)] {
        let title = Text(w.title), genre = Text(w.genre), about = Text(w.about), subjects = w.subjects.map { Text($0) }, headings = w.headings.map { Text($0) }, sample = Text(w.sample)
        let thousand = Double(sample.total) / 1000, long = sample.total > 700
        var out: [(tag: String, score: Double)] = []
        for s in all where s.kind == "x" || (s.kind == "h") == w.story {
            var score = title.count(s) > 0 ? 6 * max(0.6, s.weight) : 0
            score += genre.count(s) > 0 ? 4 : 0
            score += Double(min(2, subjects.filter { $0.count(s) > 0 }.count)) * 3.6
            score += Double(min(3, headings.filter { $0.count(s) > 0 }.count)) * 1.5 * s.weight
            score += Double(min(3, about.count(s))) * 1.7 * s.weight
            let n = Double(sample.count(s))
            // Dans un livre entier, c'est la densité qui parle ; dans un résumé, chaque mot est choisi.
            if long { let d = n / max(1, thousand); if n >= 4 { score += min(7, 2.4 * log2(1 + d * 1.6 * s.weight)) } } else { score += min(3, n) * 1.6 * s.weight }
            // À égalité, le plus précis passe devant : « voyage dans le temps » avant « crime ».
            if score >= 3 { out.append((s.tag, score + (s.tag.contains(" ") ? 0.4 : 0))) }
        }
        out.sort { ($0.score, $1.tag) > ($1.score, $0.tag) }
        let top = out.first?.score ?? 0
        // Dans un livre entier, un sujet effleuré ne compte pas, sauf s'il n'y a rien d'autre.
        let floor = max(top * 0.3, long && out.filter { $0.score >= 4.2 }.count > 1 ? 4.2 : 0); out.removeAll { $0.score < floor }
        // Le mot large s'efface quand l'un de ses mots précis est là.
        let have = Set(out.map(\.tag)); out.removeAll { t in under[t.tag].map { !have.isDisjoint(with: $0) } ?? false }
        return out
    }
    /// Vrai quand ce mot est le nom d'un rayon : on sait alors comment il s'écrit.
    static func named(_ word: String) -> String? { names[word.folded] }
    private static let names = Dictionary(all.map { ($0.tag.folded, $0.tag) }, uniquingKeysWith: { a, _ in a })

    /// Un texte prêt à être compté : ses mots, leur nombre, et sa suite entière pour les locutions.
    private struct Text {
        var counts: [String: Int] = [:], sorted: [String] = [], run = "", total = 0
        init(_ s: String) {
            guard !s.isEmpty else { return }
            let w = s.folded.words; total = w.count
            for x in w { counts[x, default: 0] += 1 }
            sorted = counts.keys.sorted(); run = " " + w.joined(separator: " ") + " "
        }
        func count(_ s: Shelf) -> Int {
            guard total > 0 else { return 0 }
            var n = 0
            for x in s.whole { n += counts[x] ?? 0 }
            for p in s.start {
                var lo = 0, hi = sorted.count; while lo < hi { let m = (lo + hi) / 2; if sorted[m] < p { lo = m + 1 } else { hi = m } }
                while lo < sorted.count, sorted[lo].hasPrefix(p) { n += counts[sorted[lo]]!; lo += 1 }
            }
            for p in s.phrase { var from = run.startIndex; while let r = run.range(of: p, range: from..<run.endIndex) { n += 1; from = r.upperBound; if from < run.endIndex { from = run.index(before: from) } } }
            return n
        }
    }
    private static let under: [String: Set<String>] = [
        "voyage": ["voyage dans le temps"], "famille": ["maternité", "couple"],
        "spiritualité": ["yoga", "tantra", "zen", "soufisme", "mystique", "chamanisme", "védanta"], "religion": ["christianisme", "islam", "judaïsme", "bouddhisme", "hindouisme", "spiritualité", "yoga"], "hindouisme": ["tantra", "védanta"],
        "sciences": ["physique", "biologie", "astronomie", "mathématiques", "chimie", "neurosciences", "géologie"], "informatique": ["programmation", "intelligence artificielle", "cybersécurité"], "ésotérisme": ["occultisme", "alchimie", "astrologie", "tarot", "kabbale"],
        "art": ["peinture", "sculpture", "photographie", "architecture", "dessin"], "économie": ["finance"], "crime": ["mafia", "meurtre", "tueur en série"], "animaux": ["chiens", "chats", "oiseaux", "chevaux"], "santé": ["nutrition", "médecine"], "philosophie": ["stoïcisme"], "bien-être": ["yoga", "méditation"]
    ]

    /// « ~ » : un mot de tous les jours, qui doit revenir souvent pour compter. « * » : ce qui commence ainsi. d : discipline, h : histoire, x : les deux.
    private static let all: [Shelf] = list.split(separator: "\n").compactMap { line in
        let p = line.components(separatedBy: " : "); guard p.count == 3 else { return nil }
        let common = p[0].clean.hasPrefix("~"), signs = p[2].components(separatedBy: ",").map(\.clean).filter { !$0.isEmpty }
        return Shelf(tag: common ? String(p[0].clean.dropFirst()) : p[0].clean, kind: p[1].clean.first ?? "x", weight: common ? 0.4 : 1, whole: signs.filter { !$0.hasSuffix("*") && !$0.contains(" ") }, start: signs.filter { $0.hasSuffix("*") && !$0.contains(" ") }.map { String($0.dropLast()) },
                     phrase: signs.filter { $0.contains(" ") }.map { " " + ($0.hasSuffix("*") ? String($0.dropLast()) : $0 + " ") })
    }
    private static let list = """
    yoga : d : yoga, yogi, yogis, yogin*, yogique*, yogic, asana, asanas, sadhana, hatha
    tantra : d : tantra, tantras, tantri*, kula, shakta
    kundalini : d : kundalini, chakra, chakras, sushumna
    pranayama : d : pranayama*, prana, kumbhaka
    méditation : d : meditat*, medite*, mediter, samadhi, dhyana, pleine conscience, mindfulness, vipassana
    mantras : d : mantra, mantras, japa
    védanta : d : vedanta*, vedanti*, advaita, upanishad*, brahman, non dualite, nondual*
    hindouisme : d : hindou*, hindu*, krishna, shiva, siva, vishnu, bhagavad, gita, veda, vedas, vedic, vedique*, ashram*, guru, gourou*, avatar, bhakti
    bouddhisme : d : bouddh*, buddh*, dharma, sutra, sutras, bodhi*, nirvana, dalai, tibetain*
    zen : d : zen, zazen, koan, koans, satori
    taoïsme : d : tao, taois*, taoist*, lao tseu, qi gong, qigong, yin
    soufisme : d : soufi*, sufi*, rumi, derviche*
    chamanisme : d : chaman*, shaman*, ayahuasca, totem*
    mystique : d : mysti*, extase, contemplati*, union divine
    spiritualité : x : spiritu*, eveil spirituel, ame, ames, soul, divin, divine, mort imminente, near death, au dela, vie apres la mort, reincarn*, transcend*, psychique, supramental*
    occultisme : d : occult*, theosoph*, blavatsky, clairvoyan*, astral*, akasha*
    ésotérisme : d : esoter*, initiati*, rose croix, franc macon*, hermeti*, hermetism*, gnos*
    alchimie : d : alchim*, alchem*, pierre philosophale
    kabbale : d : kabbal*, kabal*, sephir*
    astrologie : d : astrolog*, zodia*, horoscope*
    tarot : d : tarot*, arcane*
    magie : x : magie, magique*, magic*, sorcier*, sorciere*, sorcell*, witch*, wizard*, sortilege*, enchant*, grimoire*
    christianisme : d : chretien*, christian*, christ, jesus, evangile*, gospel*, catholi*, eglise, protestant*, orthodox*, saint esprit, bible, biblique*
    islam : d : islam*, musulman*, muslim*, coran*, quran, mahomet
    judaïsme : d : juif, juifs, juive*, judai*, jewish, talmud*, torah*, hebrai*
    religion : x : religi*, croyan*, dieux, theolog*, secte, sectes, cult, pretre*, priest*, moine*, monk*
    mythologie : x : mytholog*, mythe*, myth, myths, zeus, odin, legendes, olymp*, egyptian gods, dieux grecs
    philosophie : d : philosoph*, metaphysi*, ontolog*, epistemolog*, platon, plato, aristot*, nietzsche, kant, spinoza, descartes, hegel, heidegger, socrate*
    stoïcisme : d : stoic*, stoic, marc aurele, marcus aurelius, epictet*, seneque, seneca
    éthique : d : ethique*, ethics, moral philosophy, bioethi*, deontolog*
    logique : d : logique formelle, logic, syllogis*, sophisme*, fallac*
    psychologie : d : psycholog*, cognitif*, cognitive*, comportement*, behavio*, emotion*, therap*, trauma, traumas, traumati*, attachement
    psychanalyse : d : psychanaly*, psychoanaly*, freud*, jung, jungian, jungien*, lacan*, inconscient
    neurosciences : d : neuro*, cerveau, cerebr*, brain, synap*
    développement personnel : d : developpement personnel, self help, confiance en soi, estime de soi, habitude*, habits, motivation, reussite personnelle, personal growth, mindset
    productivité : d : productiv*, gestion du temps, time management, procrastin*, to do list, getting things done, deep work
    relations : d : relations amoureuses, vie de couple, couple, communication non violente, relationship*, seduction
    parentalité : d : parentalit*, parenting, education des enfants, nourrisson*, grossesse, maternite, pregnan*, allaitement
    éducation : d : pedagog*, enseignant*, ecoles, ecoliers, schools, schooling, montessori, systeme scolaire, sciences de l education
    ~sexualité : x : sexualit*, sexuel*, sexual*, erotis*, erotic*, orgasm*, libido
    féminisme : x : feminis*, patriarca*, sexis*, condition feminine, droits des femmes, women s rights, misogyn*
    LGBT : x : lgbt*, homosexu*, gay, gays, lesbien*, lesbian*, queer, transgenre*, transgender, bisexu*
    racisme : x : racis*, segregation*, apartheid, discriminat*, droits civiques, civil rights
    sociologie : d : sociolog*, bourdieu, classes sociales, social class*, inegalit*, inequalit*
    anthropologie : d : anthropolog*, ethnolog*, ethnograph*, levi strauss, tribu, tribus
    histoire : d : historien*, historian*, histoire de france, moyen age, medieval*, antiquit*, siecle, siecles, empire romain, roman empire, renaissance, revolution francaise, civilisation*, civilization*
    préhistoire : d : prehisto*, neolithi*, paleolithi*, neandertal*, neanderthal*, sapiens, chasseurs cueilleurs, hunter gatherer*
    antiquité : x : antiquit*, rome antique, empire romain, roman empire, gladiat*, cesar, pharaon*, pharaoh*, grece antique, ancient greece, ancient rome
    Moyen Âge : x : moyen age, medieval*, chevalier*, knight*, croisade*, crusade*, feodal*
    archéologie : x : archeolog*, archaeolog*, fouilles, vestiges
    Égypte : x : egypt*, pharaon*, pharaoh*, nil
    Seconde Guerre mondiale : x : seconde guerre mondiale, world war ii, second world war, nazi*, hitler, shoah, holocaust*, auschwitz, resistance francaise, wehrmacht, deportat*, camp de concentration
    Première Guerre mondiale : x : premiere guerre mondiale, world war i, first world war, tranchees, poilus, verdun
    colonisation : x : colonis*, colonial*, decolonis*, empire colonial
    esclavage : x : esclav*, slavery, slaves, traite negriere, plantation
    géopolitique : d : geopoliti*, diplomat*, relations internationales, otan, nato, superpuissance*
    ~politique : x : politique, politiques, political, politics, politici*, democrati*, election*, parlement*, senat*, dictat*, totalitar*
    droit : d : juridi*, jurisprud*, code civil, tribunal, avocat*, lawyer*, legislat*, constitution
    économie : d : economi*, econom, capitalis*, inflation, keynes*, macroecon*, microecon*, libre echange
    finance : d : financ*, investiss*, investing, bourse, actions en bourse, stock market, portefeuille, trading, epargne, bitcoin, crypto*
    entreprise : d : entrepris*, entrepreneur*, startup*, start up*, business, management, manager*, leadership, strategie d entreprise
    marketing : d : marketing, publicitaire*, advertis*, branding, copywriting
    écologie : x : ecolog*, climat*, climate, biodivers*, carbone, rechauffement, environnement, sustainab*, decroissance, permacultur*
    ~sciences : d : scientifique, scientifiques, scientific, scientist*, laborato*, experimentation*
    physique : d : physique quantique, quantum*, quantique*, relativite, einstein, particules, thermodynami*, physicien*, physics, physicist*
    astronomie : d : astronom*, astrophysi*, cosmolog*, galaxi*, trou noir, trous noirs, black hole*, big bang, planet*, etoiles, telescope*, exoplanet*
    mathématiques : d : mathemat*, theoreme*, theorem*, algebr*, geometri*, equation*, probabilit*, statisti*
    chimie : d : chimie, chimique*, chemistry, molecul*, atome*
    biologie : d : biolog*, genetiq*, genetic*, adn, dna, cellule*, darwin*, evolutionn*, organism*, microb*
    géologie : d : geolog*, volcan*, seism*, mineral*, tectoni*
    botanique : d : botani*, herbier*, herboris*, phytother*, plantes medicinales, medicinal plants, plantes
    jardinage : d : jardin*, garden*, potager*, semis, compost*, taille des arbres
    ~nature : x : foret, forets, forest, forests, wilderness, faune, flore, wildlife, vie sauvage, animaux sauvages
    animaux : x : animaux, animals, animal, ethologi*, especes animales, zoolog*
    oiseaux : x : oiseau*, birds, bird, ornitholog*
    chiens : x : chien, chiens, chiot*, dog, dogs, canin*
    chats : x : chat, chats, chaton*, cat, cats
    chevaux : x : cheval, chevaux, horse, horses, equitation, equestr*, jument
    médecine : d : medecin*, medical*, medicine, chirurg*, surge*, hopital*, hospital*, diagnosti*, patholog*
    ~santé : d : sante, health, healthy, maladies, disease*, immunit*, sommeil
    nutrition : d : nutrition*, alimentation, dietet*, regime*, diet, diets, vitamine*, proteine*, jeune intermittent, fasting, calories
    cuisine : d : cuisine, cuisiner, recette*, recipe*, cooking, culinair*, gastronom*, patisser*, cuisson
    vin : d : vin, vins, wine, wines, vigneron*, oenolog*, cepage*, vignoble*
    sport : x : sport, sports, sportif*, athlet*, champion*, entraineur*, coach, olympi*
    football : x : football, footballeur*, soccer, coupe du monde
    boxe : x : boxe, boxeur*, boxing, boxer
    course à pied : d : marathon*, course a pied, running, runner*, coureur*
    montagne : x : montagne*, alpinis*, mountain*, everest, himalaya*, escalad*, climb*
    arts martiaux : x : arts martiaux, martial art*, karate, judo, aikido, kung fu, samourai*, samurai*, sabre
    voyage : x : voyage, voyages, voyageur*, travel*, road trip, itineraire*, tour du monde, backpack*, pelerinage*
    ~mer : x : ocean, oceans, sea, marin, marins, maritime*, navire*, navigation maritime, navigatrice*, voilier*, sailor*, naufrag*, shipwreck*, pirate*, sous marin*
    aviation : x : aviat*, pilote de ligne, avion, avions, aircraft, airplane*, pilote d avion
    Japon : x : japon*, japan*, tokyo, kyoto, samourai*, geisha*
    Chine : x : chine, chinois*, china, chinese, pekin
    Inde : x : inde, indien*, india, indian*, calcutta, bombay, himalaya*
    Tibet : x : tibet*, lhassa, lhasa, lama, lamas
    Afrique : x : afrique, africain*, africa*
    États-Unis : d : etats unis, americain*, united states, american history
    Paris : h : paris, parisien*
    New York : h : new york, manhattan, brooklyn
    ~art : d : histoire de l art, art contemporain, modern art, art history, oeuvres d art, artiste*, artist*, esthetique*, musee*, museum*, avant garde
    peinture : d : peintre*, peinture*, painter*, painting*, impressionnis*, aquarelle*, toile, toiles, picasso, van gogh, monet
    dessin : d : dessin*, drawing, sketch*, croquis, illustration technique, perspective
    sculpture : d : sculpt*
    photographie : x : photographe*, photographer*, photographie, photography
    architecture : x : architect*, urbanis*
    design : d : design, designer*, ergonomi*, interface*, bauhaus
    typographie : d : typograph*, polices de caracteres, typeface*, font, fonts, calligraph*
    mode : x : haute couture, fashion, couturier*, styliste*, mannequin*
    bricolage : d : bricol*, menuiser*, woodwork*, diy, plomberie, electricite domestique
    ~musique : x : musique, musical*, music, musicien*, musician*, chanson*, chanteu*, singer*, compositeur*, orchestr*, concert*, guitar*, piano, pianiste*, jazz, rock, rap, opera
    danse : x : danse, danses, danseu*, dance, dancer*, ballet*, choregraph*
    cinéma : d : cinema, cineaste*, filmmak*, realisateur*, hollywood, scenario, screenplay*, mise en scene, montage
    théâtre : x : theatre, theatral*, theater, comedien*, dramaturg*, shakespeare
    littérature : d : histoire litteraire, critique litteraire, litterature, literary, literature, romancier*, novelist*
    écriture : x : ecrivain*, atelier d ecriture, creative writing, romancier*, novelist*, metier d ecrire
    poésie : d : poesie*, poeme*, poete*, poem*, poet, poetry, sonnet*, haiku*
    langues : d : linguist*, grammair*, grammar, etymolog*, apprendre l anglais, langues etrangeres, foreign language*, bilingu*
    journalisme : x : journalis*, reporter*, press investigation, redaction du journal
    médias : d : medias, mass media, news media, desinformation, propagand*, fake news, reseaux sociaux, social media
    informatique : d : informatique*, ordinateur*, computer*, logiciel*, software, internet, numerique, digital
    programmation : d : programmation, programming, python, javascript, swift, swiftui, algorithm*, codebase, source code, compilateur*, compiler*, developpeur*, developer*, framework*, api
    web : d : css, html, frontend, front end, browser*, navigateur web, navigateurs web, site web, sites web, website*, web design, webdesign
    intelligence artificielle : x : intelligence artificielle, artificial intelligence, machine learning, deep learning, reseaux de neurones, neural network*, chatgpt, llm, llms, androide*, android, robot*
    cybersécurité : x : cybersecur*, hacker*, hacking, piratage, malware, cryptograph*, vulnerabilit*
    jeu vidéo : d : jeux video, jeu video, video game*, gameplay, nintendo, playstation
    échecs : x : echecs, chess, grand maitre, joueur d echecs
    suicide : h : suicid*
    deuil : h : deuil*, veuf, veuve, veuvage, grief, grieving, mourning, widow*, perte de son, perte de sa
    ~amour : h : amour, amoureu*, love, lover*, romance, romantic, passionnelle
    amitié : h : amitie*, friendship*, meilleur ami, meilleure amie, best friend*, bande d amis
    ~famille : h : famille*, family, families, freres, soeurs, brothers, sisters, familial*, fratrie*
    enfance : h : enfance, childhood, orphelin*, orphan*, petite fille, petit garcon
    adolescence : h : adolescen*, teenage*, lyceen*, lycee, high school, coming of age, passage a l age adulte
    vieillesse : h : vieilless*, vieillissement, vieillard*, maison de retraite, old age, alzheimer
    couple : h : couple, mariage, marriage, divorce*, adulter*, infidelit*, epouse, epoux, liaison
    vengeance : h : veng*, reveng*, vendetta
    trahison : h : trahi*, betray*, traitre*, traitor*
    secret : h : lourd secret, secrets de famille, family secret*, double vie, double life
    mensonge : h : mensong*, imposteur*, impost*, usurpat*, manipulat*
    solitude : h : solitude, solitaire*, lonel*, isolement, isole, isolee
    identité : h : identite, identity, qui il est vraiment, quete de soi
    mémoire : h : memoire, amnes*, souvenirs, memories, memory
    rêves : h : reve, reves, dream, dreams, onirique*, subconscient, subconscious
    folie : h : folie, psychiatri*, schizophren*, asile, insan*, asylum, paranoi*, sante mentale
    addiction : h : addict*, drogue*, toxicoman*, alcooli*, drug, drugs, heroin*, cocain*
    prison : h : prison*, carceral*, penitentia*, detenu*, inmate*, evasion, jail
    ~justice : h : justice, proces, trial, avocat*, lawyer*, tribunal, courtroom, condamn*, jury, erreur judiciaire
    enquête : h : enquet*, detective*, investigat*, inspecteur*, commissaire
    meurtre : h : meurtr*, murder*, assassin*, homicide*
    tueur en série : h : tueur en serie, tueuse en serie, serial killer*
    disparition : h : dispari*, disappear*, missing, enlevement*, enleve, enlevee, kidnap*
    mafia : h : mafia*, mafieu*, mob, gangster*, cartel, parrain, yakuza, crime organise
    crime : h : crime, crimes, criminel*, criminalit*, criminal*, gang, gangs, trafic, traffick*
    braquage : h : braquage*, casse du siecle, heist*, cambriol*, hold up, bank robber*
    espionnage : h : espion*, spy, spies, cia, kgb, agent secret, secret agent*, services secrets
    complot : h : complot*, conspir*, machination
    guerre : h : guerre, guerres, war, wars, soldat*, soldier*, bataille*, armee, militaire*, military
    exil : h : exil*, refugie*, refugee*, migrant*, immigr*, clandestin*
    pauvreté : h : pauvre*, poverty, misere, chomage, precarit*, sans abri, homeless*
    lutte des classes : h : lutte des classes, class struggle, ouvrier*, greve, bourgeois*, working class
    survie : h : survi*, naufrag*, castaway*, stranded
    apocalypse : h : apocaly*, fin du monde, end of the world, post apocaly*, pandemi*, epidemi*, virus
    dystopie : h : dystop*, regime totalitaire, totalitar*, surveillance de masse, big brother
    espace : h : espace, spatial*, space, astronaut*, vaisseau*, spaceship*, planete*, planet*, interstell*, galaxie, mars
    extraterrestres : h : extraterrestre*, alien, aliens, ovni*, ufo
    voyage dans le temps : h : voyage dans le temps, voyage temporel, voyages temporels, boucle temporelle, time travel*, time loop, paradoxe temporel, remonter le temps
    univers parallèles : h : univers parallele*, monde parallele, mondes paralleles, dimension parallele, dimensions paralleles, autre dimension, autres dimensions, multivers*, parallel univers*, alternate reality
    monde perdu : h : monde perdu, civilisation perdue, civilisation disparue, lost world, atlantide, atlantis, cite perdue
    robots : h : robot*, androide*, cyborg*, machines pensantes
    clones : h : clone*, clonage, cloning, manipulation genetique
    surveillance : h : surveillance, surveille, telesurveillance, mass surveillance
    paranormal : h : paranormal*, surnaturel*, supernatural*, medium, phenomenes inexpliques, telepath*, telekines*, pouvoirs psychiques
    fantômes : h : fantome*, ghost*, spectre*, hante*, haunted
    vampires : h : vampir*, dracula
    zombies : h : zombi*, morts vivants, undead
    démons : h : demon*, possession, exorcis*, diable, satan*, antechrist
    loups-garous : h : loup garou, loups garous, werewol*, lycanthrop*
    dragons : h : dragon, dragons
    super-héros : h : super heros, superhero*, super pouvoir*, superpouvoir*, superpower*
    école : h : ecole de magie, pensionnat*, internat, boarding school, vie etudiante, campus
    monde du travail : h : open space, workplace, licenciement*, burn out, collegues de bureau
    handicap : h : handicap*, tetraplegi*, paralys*, aveugle, sourd*, autis*, disabilit*
    maladie : h : maladie*, cancer, malade, illness, terminal illness, phase terminale
    maternité : h : maternit*, mere celibataire, motherhood, enceinte, accouche*, pregnan*
    réalité virtuelle : h : realite virtuelle, virtual reality, simulation, simulee, cyberespace, metavers*
    ~argent : h : fortune, heritage, millionnaire*, milliardaire*, wall street, billionaire*, millionaire*, wealth
    jeu d'argent : h : casino*, poker, gambl*
    route : h : road trip, road movie, sur la route, traversee des etats unis
    cuisine et chefs : h : grand chef, cuisinier*, restaurant gastronomique, chef cuisinier
    """
}
