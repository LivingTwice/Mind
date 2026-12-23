import Foundation

// Les tags et les titres sûrs : ce que l'œil voit, dit en français, et les rayons d'une bibliothèque. Aucun modèle ici : le même ouvrage donne toujours le même résultat.
var bad = 0, good = 0
func check(_ ok: Bool, _ what: String) { if ok { good += 1; print("  ✓ \(what)") } else { bad += 1; print("  ✗ \(what)") } }
/// « eagle .99 9 » : étiquette, degré, justesse.
func see(_ s: String) -> [String] { Glossary.keep(s.components(separatedBy: ", ").map { let p = $0.split(separator: " "); return .init(id: String(p[0]), trust: Float("0" + p[1])!, sure: Int(p[2])!) }) }
func image(_ s: String, _ title: String, _ tags: [String], light: String = "") {
    let l = see(s) + (light.isEmpty ? [] : [light]), t = Glossary.title(l), g = Glossary.tags(l)
    check(t == title, "« \(t) »" + (t == title ? "" : ", voulu « \(title) »")); check(g == tags, "tags \(g)" + (g == tags ? "" : ", voulu \(tags)"))
}
print("Les images")
image("animal .99 9, bird .99 9, eagle .99 9, raptor .99 9", "Aigle", ["aigle", "oiseau"])
image("animal .2 9, bird .2 9, parrot .2 6, toucan .08 6", "Oiseau", ["oiseau"])
image("animal .98 9, mammal .98 9, ungulates .98 9, zebra .98 9, outdoor .14 8, sky .14 8", "Zèbre", ["zèbre", "animal"])
image("animal .8 9, arthropods .8 9, bee .8 9, insect .8 9, flower .63 9, plant .63 9, daisy .63 9, sunflower .18 8", "Abeille et marguerite", ["abeille", "marguerite", "insecte", "fleur"])
image("outdoor .78 9, land .74 9, hill .7 9, sky .57 9, blue_sky .54 9, road .54 8, road_other .54 6, cloudy .37 9, mountain .23 6", "Route dans les collines", ["collines", "route", "paysage"])
image("rocks .75 9, structure .75 9, liquid .61 9, water .61 9, water_body .61 9, ocean .61 9, outdoor .46 9, island .45 8, cliff .24 0", "Île en mer", ["rochers", "mer", "île", "paysage"])
image("outdoor .76 9, sky .74 9, sunset_sunrise .7 9, land .5 9, hill .5 8, blue_sky .49 9, water_body .41 8, ocean .41 8, cloudy .36 9", "Collines en bord de mer au coucher du soleil", ["coucher de soleil", "collines", "mer", "paysage"])
image("food .9 9, fruit .9 9, apple .9 9, banana .8 9", "Fruits", ["pomme", "banane", "fruit"])
image("animal .8 9, dog .8 9, husky .8 6, malamute .7 6, snow .6 9", "Chien sous la neige", ["chien", "neige"])
// Un contre-jour doré passe pour un feu d'artifice : trois images d'une même vibe portaient ce tag.
image("fire .61 9, pyrotechnics .61 9, fireworks .61 8, outdoor .31 9, sky .31 8, night_sky .31 6, people .28 9, adult .28 8", "Silhouettes en clair-obscur", ["clair-obscur"], light: "chiaroscuro")
image("structure .05 0, cord .24 6", "", [])
check(Glossary.query(see("animal .8 9, bee .8 9, insect .8 9, flower .63 9, daisy .63 9")) == ["bee", "daisy"], "les mots d’une recherche sont anglais et précis")
print("Les deux regards")
func cross(_ sure: String, _ near: [String: Float], _ want: [String], _ title: String, _ name: String) {
    // Tout le reste du dictionnaire répond un peu, comme dans la vraie vie.
    var all = Dictionary(uniqueKeysWithValues: Glossary.book.keys.map { ($0, Float(0.05)) }); for (k, v) in near { all[k] = v }
    let ids = Glossary.blend(sure.isEmpty ? [] : sure.components(separatedBy: " "), all), t = Glossary.tags(ids); check(want.isEmpty ? t.isEmpty : want.allSatisfy(t.contains) && Glossary.title(ids) == title, "\(name) : \(t), « \(Glossary.title(ids)) »")
}
cross("insect", ["cactus": 0.141, "insect": 0.082], ["cactus"], "Cactus", "un cactus que le système prenait pour un insecte")
cross("", ["violin": 0.153, "cello": 0.148, "string_instrument": 0.146], ["violon", "musique"], "Violon", "violon et violoncelle ne vont pas ensemble")
cross("", ["tulip": 0.144, "poppy": 0.142, "daffodil": 0.139], ["fleur"], "Fleur", "au coude à coude, on dit la famille")
cross("bee", ["bee": 0.131, "bumblebee": 0.131], ["abeille"], "Abeille", "le système tranche entre deux jumeaux")
cross("", ["ball": 0.122, "billiards": 0.121], ["billard"], "Billard", "le mot précis passe devant le mot large")
cross("", ["~matiere": 0.112, "chalk": 0.104], [], "", "une matière n’a pas de sujet")
cross("", ["gradient": 0.164, "rainbow": 0.138, "~degrade": 0.161], ["dégradé"], "Dégradé", "un dégradé n’est pas un arc-en-ciel")
cross("one_person", ["mythological_scene": 0.138, "deity": 0.130], ["mythologie"], "Scène mythologique", "une scène mythologique")
cross("", ["phoenix": 0.117, "aloe": 0.122], ["aloès"], "Aloès", "un phénix demande plus de preuves")
check(Glossary.blend(["dog", "snow"], [:]) == ["dog", "snow"], "sans le modèle, l’œil du système suffit")
check(Glossary.book.count > 1000, "\(Glossary.book.count) mots au dictionnaire")
let twins = Dictionary(grouping: Glossary.book.values.map(\.word), by: \.folded).filter { Set($0.value).count > 1 }; check(twins.isEmpty, "aucun mot écrit de deux façons \(twins.values.map { Set($0) })")

print("Les rayons")
func shelf(_ w: Shelves.Work, _ want: [String], _ not: [String] = [], _ name: String) { let r = Shelves.read(w); check(want.allSatisfy(r.contains) && not.allSatisfy { !r.contains($0) }, "\(name) : \(r)") }
shelf(.init(title: "A Practical Guide to Tantra and Hatha Yoga"), ["yoga", "tantra"], [], "un titre anglais suffit")
shelf(.init(subjects: ["expérience de mort imminente"], story: true), ["spiritualité"], [], "The OA")
shelf(.init(about: "Un agent du FBI enquête sur des phénomènes inexpliqués.", subjects: ["voyage dans le temps", "univers parallèles", "criminalité"], story: true), ["voyage dans le temps", "univers parallèles"], ["voyage"], "Fringe")
shelf(.init(title: "Sapiens : une brève histoire de l’humanité", about: "Un historien raconte la préhistoire, les chasseurs-cueilleurs, l’agriculture et l’essor des civilisations."), ["préhistoire", "histoire"], ["religion"], "Sapiens")
shelf(.init(title: "Recettes de pain au levain", about: "Pétrir, façonner, cuisson au four."), ["cuisine"], [], "un livre de recettes")
let calm = String(repeating: "le vent se lève et la maison dort encore sous la pluie du matin ", count: 90)
shelf(.init(sample: calm), [], ["nature", "mer", "famille"], "un texte sans sujet n’en reçoit pas")
let retreat = String(repeating: calm.prefix(3200) + "le yoga demande la maitrise de l energie sexuelle, dit le maitre du yoga a son disciple, et le yoga commence la. ", count: 6)
check(Shelves.read(.init(sample: retreat)).first == "yoga", "un sujet effleuré ne passe pas devant : \(Shelves.read(.init(sample: retreat)))")
check(Shelves.read(.init(sample: calm)).isEmpty, "rien n’est inventé")

print("Les noms de personnes")
for (a, b) in [("SCaN", ""), ("Microsoft Office User", ""), ("jdupont", ""), ("Victor Hugo", "Victor Hugo"), ("Colette", "Colette"), ("Adobe InDesign CC", ""), ("H. G. Wells", "H. G. Wells"), ("McCarthy", "McCarthy"), ("admin", "")] { let r = Names.person(a); check(r == b, "« \(a) » donne « \(r) »") }
print(bad == 0 ? "Tout est bon." : "\(bad) à revoir sur \(bad + good)"); exit(bad == 0 ? 0 : 1)
