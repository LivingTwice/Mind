import Foundation
import NaturalLanguage
var bad = 0, all = 0
/// Les formes d'un mot viennent du dictionnaire français de macOS. Un Mac installé dans une autre langue ne l'a pas toujours : ce qui en dépend est alors passé, et dit.
let lexicon: Bool = { let t = NLTagger(tagSchemes: [.lemma]), w = "rêvait"; t.string = w; t.setLanguage(.french, range: w.startIndex..<w.endIndex); return t.tag(at: w.startIndex, unit: .word, scheme: .lemma).0?.rawValue == "rêver" }()
func check(_ ok: Bool, _ what: String, french: Bool = false) { if french, !ok, !lexicon { print("– \(what) : passé, sans dictionnaire français"); return }; all += 1; if !ok { bad += 1; print("✗ " + what) } }
// Un mot sous toutes ses formes, jamais son voisin.
func finds(_ ask: String, _ text: String, _ reach: Wording.Reach = .exact) -> Bool { Wording.Ask(ask).hits(Wording.read(text), reach) != nil }
for (a, t) in [("rêve", "Elle rêvait de partir."), ("mer", "Le bruit des mers."), ("heureux", "Une femme heureuse."), ("amour", "Les amours mortes."), ("aimer", "Nous nous aimions."), ("« tuer le temps »", "Il fallait tuer le temps."), ("la mer", "Une mer calme."), ("nuit étoile", "La nuit, une étoile.")] { check(finds(a, t), "« \(a) » dans « \(t) »", french: ["rêve", "heureux", "aimer"].contains(a)) }
for (a, t) in [("rêve", "Le revers de la main."), ("mer", "Ma mère aime."), ("vent", "Le ventre vide."), ("port", "La porte ouverte."), ("mort", "Nous mourrons."), ("heureux", "Un homme malheureux."), ("« tuer le temps »", "Le temps de tuer."), ("nuit étoile", "La nuit sans lune.")] { check(!finds(a, t), "« \(a) » n'est pas dans « \(t) »") }
check(!finds("reve", "Un rêve.") && finds("reve", "Un rêve.", .loose), "sans accent, on trouve quand même")
check(!finds("mère", "La mer.", .start), "« mère » écrit avec soin ne trouve pas « mer »")
check(Wording.Ask("heureux").terms[0].trunk == "heureu", "tronc de « heureux »")
// Qui parle vraiment.
let hugo = Voice(name: "Victor Hugo", library: "Auteur:Victor Hugo", died: 1885)
check(!Voice(name: "Alexandre Dumas").signs("Alexandre Dumas fils", whole: true) && Voice(name: "Alexandre Dumas fils").signs("Alexandre Dumas fils", whole: true), "Dumas père et fils")
check(Voice(name: "Fernando Pessoa", label: "Fernando Nogueira Pessoa").signs("Fernando Nogueira Pessoa", whole: true), "deux façons d'écrire un nom")
func quote(_ t: String, _ r: String) -> String { "<div class=\"citation\">\(t)</div><ul><li><div class=\"ref\">\(r)</div></li></ul>" }
let page = "<div id=\"mw-content-text\"><h2>Romans<span class=\"mw-editsection\">[modifier]</span></h2>" + quote("Une phrase de roman bien à lui.", "<i>Les Misérables</i> (1862),\u{a0}Victor Hugo, éd. Testard, 1890, p. 12")
    + quote("Une phrase d'un conte rangé dans un recueil.", "« Claude Gueux » (1834), dans <i>Œuvres complètes</i>, Victor Hugo, éd. Hetzel, 1890, p. 7") + "<h2>Sur l'amour</h2>" + quote("Aimer, c'est la moitié de croire, au dix-neuvième siècle.", "<i>Les Chants du crépuscule</i>, Victor Hugo, éd. Renduel, 1835, p. 3")
    + "<h2>Citations rapportées</h2>" + quote("Une phrase que quelqu'un raconte après lui.", "<i>Souvenirs</i> (1901),\u{a0}Paul Durand, éd. Plon, 1901, p. 9") + "<h2>Citations le concernant</h2>" + quote("Hugo a eu bien tort de s'occuper de politique.", "<i>Dictionnaire</i>, Gustave Flaubert, éd. Poche, 1997, p. 90")
    + "<h2>Citations sur Victor Hugo</h2>" + quote("Victor Hugo était un fou qui se croyait Victor Hugo.", "<i>Opium</i>, Jean Cocteau, éd. Stock, 1930, p. 5") + "<h2>Citations apocryphes</h2>" + quote("Une phrase célèbre qu'il n'a jamais écrite nulle part.", "<i>Recueil</i>, Victor Hugo, éd. X, 1950") + "</div>"
let own = Sayings.wikiquote(page, hugo, own: true, link: "w")
check(own.count == 5, "cinq phrases, pas celles des autres : \(own.map(\.text))")
check(own[0].place == "Les Misérables, 1862, p. 12" && own[0].sure, "référence : \(own[0].place)")
check(own[1].work == "Claude Gueux" && own[1].year == "1834", "l'œuvre, pas le recueil : \(own[1].place)")
check(own.first { $0.text.hasPrefix("Aimer") }?.sure == true, "« Sur l'amour » est bien de lui")
check(own.first { $0.text.contains("raconte") }.map { $0.proof == .told && $0.note == "rapportée par Paul Durand" } == true, "une phrase rapportée le dit")
check(own.last?.proof == .wrong && own.last?.sure == false, "une apocryphe n'est jamais sûre")
check(Sayings.wikiquote("<div id=\"mw-content-text\">" + quote("Une lettre qui lui est adressée.", "<i>Lettres</i>, Juliette Drouet, éd. Y, 1850") + quote("Une phrase à lui, rangée ailleurs.", "<i>Hernani</i>, Victor Hugo, éd. Z, 1830") + "</div>", hugo, own: false, link: "t").map(\.work) == ["Hernani"], "à la page d'un thème, la référence doit porter son nom")
func reader(_ id: Int, _ t: String, _ book: String) -> String { "<p class=\"citation-book\"><span>extrait de " + (book.isEmpty ? "<a href=\"/auteur/x/1\">Victor Hugo</a>" : "<a href=\"/livres/x/2\">\(book)</a>") + "</span></p><blockquote class=\"citation-quote collapsed\" id=\"B_CIT\(id)\">\(t)</blockquote><a href=\"/auteur/Victor-Hugo/1/citations/\(id)\">x</a>" }
let read = Sayings.babelio(reader(1, "Le cœur d&#39;une m&egrave;re est un ab&icirc;me, au fond duquel on pardonne.<br />\nVictor Hugo", "Les Misérables") + reader(2, "Le coeur d'une mère est un abime, au fond duquel on pardonne (p. 45)", "Les Misérables") + reader(3, "Une phrase que personne ne sait situer dans son œuvre.", ""), hugo)
check(read.count == 3 && read[0].text.hasSuffix("on pardonne.") && read[1].spot == "p. 45" && read[2].proof == .told, "lecteurs : \(read.map(\.text))")
let sum = Sayings.gather(read + read), twice = Sayings.gather(sum + read)
check(sum.count == 2 && sum[0].times == 2 && twice[0].times == 2, "la même phrase ne compte qu'une fois par lecteur : \(sum.map(\.times)) \(twice.map(\.times))")
let ws = { (who: String, chapter: String) in "<div id=\"mw-content-text\"><div id=\"ws-data\" class=\"ws-noexport\"><span class=\"ws-title\">Les Contemplations</span><span class=\"ws-author\"><a>\(who)</a></span><span class=\"ws-year\">1909</span><span class=\"ws-chapter\">\(chapter)</span><span class=\"ws-scan\">s</span></div><p>Le vent se tait. M. Hugo dit que l’océan<span class=\"pagenum ws-pagenum\" id=\"7\"></span> est sans fond, et que la nuit y tombe. Le ciel est vide.</p><p>LE GRAND OCÉAN DES TITRES EN CAPITALES</p><div class=\"poem\"><p>Sous l’aveugle océan<br />\nÀ jamais enfouis&#160;!</p></div></div>" }
let text = Sayings.wikisource(ws("Victor Hugo", "Oceano nox"), hugo, Wording.Ask("océan"), link: "s")
check(text.map(\.text) == ["M. Hugo dit que l’océan est sans fond, et que la nuit y tombe.", "Sous l’aveugle océan\nÀ jamais enfouis !"] && text[0].place == "Les Contemplations, éd. 1909, Oceano nox", "texte : \(text.map(\.text)) \(text.first?.place ?? "")")
check(Sayings.wikisource(ws("Paul Berret", "Hugo spirite"), hugo, Wording.Ask("océan"), link: "s").isEmpty && Sayings.wikisource(ws("Victor Hugo", "Avertissement de l’Éditeur"), hugo, Wording.Ask("océan"), link: "s").isEmpty, "un article sur lui, un avertissement : pas de lui")
check(Sayings.colophon(ws("Victor Hugo", "x").replacingOccurrences(of: "Les Contemplations", with: "Œuvres complètes de Victor Hugo. Les Misérables (édition 1908).Victor Hugo"), hugo)?.work == "Les Misérables", "le titre sans son emballage")
let flat = Sayings.flat(ws("Victor Hugo", "x"))
check(Sayings.proven(Saying(text: "l'océan est sans fond […] que la nuit y tombe", author: ""), in: flat) && !Sayings.proven(Saying(text: "l'océan est sans fin et que la nuit y tombe", author: ""), in: flat), "contrôle mot pour mot")
let mixed = Sayings.gather([Saying(text: "Une phrase célèbre qu'il n'a jamais écrite nulle part.", author: "x", work: "Livre", sources: ["Babelio"], seen: ["B9"])] + own)
check(mixed.first { $0.text.hasPrefix("Une phrase célèbre") }?.proof == .wrong, "un démenti l'emporte sur les lecteurs")
let two = Sayings.gather([Saying(text: "Il faut toujours défendre jusqu'à la mort votre droit de le dire", author: "x", work: "L", sources: ["Babelio"], seen: ["B1"]), Saying(text: "Il faut toujours défendre jusqu'à la mort votre droit de parler", author: "x", work: "L", sources: ["Babelio"], seen: ["B2"])]).map(\.ready)
check(two.count == 1 && two[0].hit(Wording.Ask("parler"), .exact)?.saying.text.hasSuffix("parler") == true && two[0].hit(Wording.Ask("chanter"), .exact) == nil, "chaque tournure reste trouvable")
print("\(all - bad)/\(all)"); exit(bad == 0 ? 0 : 1)
