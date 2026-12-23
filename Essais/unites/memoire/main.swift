import Foundation
import NaturalLanguage
var bad = 0, all = 0
/// Les formes d'un mot viennent du dictionnaire français de macOS. Un Mac installé dans une autre langue ne l'a pas toujours : ce qui en dépend est alors passé, et dit.
let lexicon: Bool = { let t = NLTagger(tagSchemes: [.lemma]), w = "rêvait"; t.string = w; t.setLanguage(.french, range: w.startIndex..<w.endIndex); return t.tag(at: w.startIndex, unit: .word, scheme: .lemma).0?.rawValue == "rêver" }()
func check(_ ok: Bool, _ what: String, french: Bool = false) { if french, !ok, !lexicon { print("– \(what) : passé, sans dictionnaire français"); return }; all += 1; if !ok { bad += 1; print("✗ " + what) } }
func card(_ k: Kind, _ title: String, _ author: String = "", _ tags: [String] = [], _ text: String = "", _ facts: [String: String] = [:]) -> Card { var c = Card(k, title); c.id = title.isEmpty ? text : title; c.author = author; c.mindTags = tags; c.text = text; c.facts = facts; return c }
let shelf = [
    card(.book, "La nuit des temps", "René Barjavel", ["science-fiction", "antarctique"], "Une expédition découvre une civilisation sous la glace.", ["Année": "1968", "format": "epub"]),
    card(.book, "Lettres à Lucilius — Volume I", "Sénèque", ["philosophie", "poésie"], "Une correspondance où la mère apparaît souvent, de 1924 à 1933."),
    card(.book, "Lettres à Lucilius — Volume II (1936-1937)", "Sénèque", ["philosophie"], "Il écrit la nuit, en voiture ou à pied."),
    card(.book, "Entretiens — Volume 2", "Eckermann", ["guerre"], "Le temps de la guerre."),
    card(.book, "Les Chroniques de ma mère", "Camille Essai", ["alchimie"]),
    card(.book, "Études sur l’alchimie", "Nicolas Flamel", ["magie noire"]),
    card(.place, "Le Moulin", "", ["Mérindol"], "", ["Adresse": "Le Moulin, Mérindol, France", "lat": "43.75"]),
    card(.note, "", "", [], "Penser aux pêches et au sac de Paris"),
    card(.note, "Confession", "", [], "Le péché, le pari, une fois"),
    card(.series, "The OA", "Brit Marling", ["mystère"], "Diffusée sur Netflix.", ["Diffusion": "Netflix", "Pages": "50", "Année": "2016-2019"]),
    card(.image, "Vitrine", "", ["ville"])
]
let r = Recall(shelf); r.see("Vitrine", "GRANDE BRADERIE")
func find(_ s: String, start: Bool = false) -> [String] { r.find(Recall.ask(s), start: start).cards.sorted { ($0.score, $1.id) > ($1.score, $0.id) }.map(\.id) }
func told(_ s: String) -> Set<String> { Set(r.find(Recall.ask(s)).told) }
let one = "Lettres à Lucilius — Volume I", two = "Lettres à Lucilius — Volume II (1936-1937)"
for (ask, want) in [("la nuit des temps", ["La nuit des temps"]), ("nuit", ["La nuit des temps"]), ("barjavel", ["La nuit des temps"]), ("BARJAVEL temps", ["La nuit des temps"]), ("lucilius volume 2", [two]), ("lucilius volume II", [two]), ("lucilius vol 1", [one]), ("volume 2", ["Entretiens — Volume 2", two]),
                    ("netflix", ["The OA"]), ("oa", ["The OA"]), ("mérindol", ["Le Moulin"]), ("merindol", ["Le Moulin"]), ("mère", ["Les Chroniques de ma mère"]), ("mere", ["Les Chroniques de ma mère"]), ("chronique", ["Les Chroniques de ma mère"]), ("1968", ["La nuit des temps"]), ("2016", ["The OA"]),
                    ("science fiction", ["La nuit des temps"]), ("science-fiction", ["La nuit des temps"]), ("braderie", ["Vitrine"]), ("paris", ["Penser aux pêches et au sac de Paris"]), ("pari", ["Confession"]), ("pêche", ["Penser aux pêches et au sac de Paris"]), ("péché", ["Confession"]), ("lettre lucilius", [one, two])] {
    check(Set(find(ask)) == Set(want), "« \(ask) » → \(find(ask)), voulu \(want)")
}
for ask in ["mer", "voiture", "feu", "50", "43", "chat", "temps guerre lune", "1924", "noires chats", "epu"] { check(find(ask).isEmpty, "« \(ask) » ne doit rien donner : \(find(ask))") }
check(find("volume 2").first == "Entretiens — Volume 2" && find("temps").first == "La nuit des temps", "le plus juste d'abord : \(find("volume 2"))")
check(find("alchimie").first == "Études sur l’alchimie", "le titre passe avant le tag : \(find("alchimie"))")
check(told("voiture") == [two] && told("nuit") == [two] && told("mère") == [one] && told("glace") == ["La nuit des temps"], "raconté, pas trouvé : \(told("voiture")) \(told("nuit")) \(told("mère"))")
check(find("barj", start: true) == ["La nuit des temps"] && find("barj").isEmpty && find("la nuit des t", start: true) == ["La nuit des temps"], "un mot en cours de frappe")
check(find("mer", start: true).isEmpty && find("meri", start: true) == ["Le Moulin"] && find("luci", start: true).count == 2 && !find("nuit bar", start: false).contains("La nuit des temps"), "un début n'est accepté que pour le dernier mot", french: true)
func exact(_ s: String) -> [String] { r.find(Recall.ask("", [s])).cards.map(\.id) }
check(exact("nuit des temps") == ["La nuit des temps"] && exact("temps des nuits").isEmpty && exact("chronique").isEmpty && exact("chroniques").count == 1, "entre guillemets, à la lettre")
for (typed, meant) in [("barjavelle", "barjavel"), ("sennèque", "sénèque"), ("merindole", "mérindol"), ("ekerman", "eckermann"), ("netflx", "netflix"), ("sénèk", "sénèque"), ("lucillius", "lucilius")] { check(r.mend(Recall.ask(typed))?.now == meant, "« \(typed) » → \(r.mend(Recall.ask(typed))?.now ?? "rien")") }
for typed in ["voiture", "cuisine", "barjavel", "proust", "chaise", "lune", "abc"] { check(r.mend(Recall.ask(typed)) == nil, "« \(typed) » est bien écrit : \(r.mend(Recall.ask(typed))?.now ?? "")") }
check(Recall.ear("rimbo") == Recall.ear("rimbaud") && Recall.ear("bodelere") == Recall.ear("baudelaire") && Recall.ear("mer") != Recall.ear("mort"), "à l’oreille : \(Recall.ear("rimbaud")), \(Recall.ear("baudelaire"))")
check(r.sensible(Recall.ask("océan")) && !r.sensible(Recall.ask("xqzt")), "un mot de la langue, un mot qui n’en est pas un", french: true)
check(r.mend(Recall.ask("barjavelle nuit"))?.text == "barjavel nuit", "on ne corrige que le mot fautif")
// Une carte changée ou effacée ne laisse pas d'ombre.
var mill = shelf[6]; mill.title = "Chez Paul"; mill.facts = [:]; r.put(mill); check(find("moulin").isEmpty && find("paul").count == 1, "titre changé"); r.see("Vitrine", ""); check(find("braderie").isEmpty, "image relue")
// Citer un passage.
let page = "Il marchait.\n\nLa mer était calme, et le cœur léger. " + String(repeating: "Rien à dire de plus. ", count: 40) + "Le MER-credi, sa mère vit les mers du Sud. Un vaisseau. " + String(repeating: "Encore du texte. ", count: 40) + "Le vent."
func cite(_ s: String) -> Recall.Excerpt? { Recall.excerpt(page, r.forms(Recall.ask(s))) }
check(cite("mer").map { $0.count == 3 } == true, "« mer » : trois passages, pas « mère » : \(cite("mer")?.count ?? 0)")
check(cite("mère")?.count == 1 && cite("coeur").map { $0.text.contains("cœur") && ($0.text as NSString).substring(with: NSRange($0.marks[0])) == "cœur" } == true, "accents et ligatures : \(cite("coeur")?.text ?? "rien")")
check(cite("mer calme")?.count == 1 && cite("calme vent") == nil && cite("vaisseau mers") != nil, "les mots doivent être voisins")
let tome = "Sommaire\n1. Le vent 12\n2. La mer 40\n" + String(repeating: "Rien à dire de plus. ", count: 3000) + "Alors, dans le silence, le vent se leva sur la plaine. " + String(repeating: "Encore du texte. ", count: 40)
check(Recall.excerpt(tome, r.forms(Recall.ask("vent"))).map { $0.count == 2 && $0.text.contains("se leva") } == true, "une phrase plutôt que le sommaire")
let sea = "La Mère regardait la mer. Les mers du Sud, l’amertume, le mérou.", eye = Recall.finder("mer", whole: true)(sea).map { (sea as NSString).substring(with: $0) }
check(eye == ["mer", "mers"], "dans un livre, « mer » ne trouve que la mer : \(eye)")
check(Recall.finder("mère", whole: true)(sea).count == 1 && Recall.finder("vers", whole: true)("un ver, des vers").count == 1, "accents et mots invariables dans un livre", french: true)
check(Recall.finder("mer du", whole: true)("la mer, du haut").count == 1 && Recall.finder("amert", whole: true)(sea).isEmpty && Recall.finder("amert", whole: false)(sea).count == 1, "suite de mots, début de mot")
check(cite("lune") == nil && cite("vent")?.text.hasSuffix("Le vent.") == true, "bords du texte")
let many = (0..<3000).map { i in card(.article, "Article \(i) sur le sujet \(i % 97)", "Auteur \(i % 211)", ["tag\(i % 50)", "voyage"], String(repeating: "mot\(i % 700) quelconque ", count: 30)) }
var t = Date(); let big = Recall(many); let built = Date().timeIntervalSince(t); t = Date(); let hit = big.find(Recall.ask("article sujet 42")).cards.count, took = Date().timeIntervalSince(t)
check(hit > 0 && built < 3 && took < 0.15, "3000 cartes : rangées en \(Int(built * 1000)) ms, cherchées en \(Int(took * 1000)) ms, \(hit) trouvées"); print("3000 cartes : \(Int(built * 1000)) ms puis \(Int(took * 1000)) ms")
print("\(all - bad)/\(all)"); exit(bad == 0 ? 0 : 1)
