import Foundation
var bad = 0
func check(_ ok: Bool, _ what: String) { if !ok { bad += 1; print("✗ " + what) } }
func card(_ k: Kind, _ title: String, _ author: String = "", _ tags: [String] = [], genre: String = "", text: String = "") -> Card { var c = Card(k, title); c.id = title + k.rawValue; c.author = author; c.mindTags = tags; c.text = text; if !genre.isEmpty { c.facts["Genre"] = genre }; c.colors = ["#101010", "#202020"]; return c }
let shelf = [
    card(.book, "Conseils — Volume I", "Paul Verdier", ["conscience", "yoga", "correspondance"]), card(.book, "Conseils — Tome II", "Paul Verdier", ["conscience", "yoga", "correspondance"]),
    card(.book, "Postures", "Ana Costa", ["yoga", "postures", "respiration"]), card(.book, "Respirer", "Léo Marchand", ["yoga", "respiration", "sanskrit"]),
    card(.book, "La nuit des temps", "René Barjavel", ["science-fiction", "roman", "antarctique"]), card(.series, "Fringe", "J. J. Abrams", ["série", "science-fiction", "horreur"]), card(.series, "The OA", "Brit Marling", ["série", "science-fiction", "mystère"]),
    card(.album, "Moon Safari", "Air", ["musique"], genre: "Électronique"), card(.song, "Moon River", "Frank Ocean", ["musique"], genre: "Pop"), card(.album, "Discovery", "Daft Punk", ["musique"], genre: "Dance"),
    card(.place, "Vieux-Port", "", ["Marseille"]), card(.recipe, "Tarte aux pommes", "", ["dessert", "cuisine"])
]
let k = Kinship(shelf), ids = shelf.map(\.id)
func near(_ title: String) -> [String] { let me = shelf.first { $0.title == title }!; return k.close(me.id, ids).filter { $0.value >= 0.1 }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map { p in shelf.first { $0.id == p.key }!.title } }
check(near("Conseils — Volume I").first == "Conseils — Tome II", "l'autre tome d'abord : \(near("Conseils — Volume I"))")
check(near("Postures").first == "Respirer", "le même sujet : \(near("Postures"))")
check(Set(near("La nuit des temps")) == ["Fringe", "The OA"], "un roman et deux séries du même genre : \(near("La nuit des temps"))")
check(near("Moon Safari") == ["Discovery"], "des genres voisins, pas des titres voisins : \(near("Moon Safari"))")
check(near("Vieux-Port").isEmpty && near("Tarte aux pommes").isEmpty, "rien en commun, rien à montrer : \(near("Vieux-Port")) \(near("Tarte aux pommes"))")
check(k.close(ids[0], ids)[ids[0]] == nil, "une carte n'est pas sa propre voisine")
var one = card(.album, "I Don't", "Johnny Orlando"); one.lists["tracks"] = ["I Don't"]; one.settle(); check(one.kind == .song, "un seul titre : un single")
var many = card(.album, "Thriller", "Michael Jackson"); many.lists["tracks"] = ["Beat It", "Billie Jean"]; many.settle(); check(many.kind == .album, "plusieurs titres : un album")
var none = card(.album, "Inconnu"); none.settle(); check(none.kind == .album, "sans liste, on ne devine pas")
print(bad == 0 ? "esprit : tout passe" : "\(bad) échecs")
exit(bad == 0 ? 0 : 1)
