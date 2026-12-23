import Foundation
// Les sources : lues d'où qu'elles viennent, citées selon l'usage.
var bad = 0
func check(_ what: String, _ got: String, _ want: String) { let g = got.replacingOccurrences(of: "\u{A0}", with: " "), w = want.replacingOccurrences(of: "\u{A0}", with: " "); if g == w { print("✓ \(what)") } else { bad += 1; print("✗ \(what)\n    obtenu  \(g)\n    attendu \(w)") } }
/// L'italique se voit entre étoiles.
func said(_ r: [Prose.Run]) -> String { r.map { $0.italic ? "*\($0.text)*" : $0.text }.joined() }
let book = Source(.book, [.author: "Camus, Albert", .title: "L’Étranger", .place: "Paris", .publisher: "Gallimard", .year: "1942"], id: "camus1942")
let pair = Source(.book, [.author: "Deleuze, Gilles ; Guattari, Félix", .title: "Mille plateaux", .place: "Paris", .publisher: "Minuit", .year: "1980", .edition: "2"], id: "deleuze1980")
let paper = Source(.article, [.author: "Nora, Pierre", .title: "Entre mémoire et histoire", .container: "Le Débat", .volume: "12", .issue: "3", .year: "1984", .pages: "45-67", .doi: "10.1000/xyz"], id: "nora1984")
let part = Source(.chapter, [.author: "Roy, Anne", .title: "Le quai", .editor: "Martin, Paul", .container: "Les ports", .place: "Lyon", .publisher: "PUL", .year: "2001", .pages: "12-34"], id: "roy2001")
let page = Source(.site, [.author: "Petit, Luc", .title: "Lire en ligne", .container: "OpenEdition", .date: "2019-03-05", .url: "https://a.fr/x", .seen: "3 mars 2024"], id: "petit2019")
let many = Source(.article, [.author: "Un, Alain ; Deux, Béa ; Trois, Carl", .title: "Étude", .container: "Nature", .year: "2020", .pages: "1-9"], id: "un2020")
let all = [book, pair, paper, part, page, many]
func c(_ s: Citer.Style, _ fr: Bool = true, order: [String] = all.map(\.id)) -> Citer { Citer(s, french: fr, list: all, order: order) }

print("Lire les noms")
check("prénom nom", "\(Source.names("Albert Camus").map { "\($0.last)|\($0.first)" })", "[\"Camus|Albert\"]")
check("particule", "\(Source.names("Simone de Beauvoir").map { "\($0.last)|\($0.first)" })", "[\"de Beauvoir|Simone\"]")
check("deux auteurs à la suite", "\(Source.names("Gilles Deleuze & Félix Guattari").map(\.last))", "[\"Deleuze\", \"Guattari\"]")
check("trois auteurs à virgules", "\(Source.names("Paul Martin, Anne Roy et Luc Petit").map(\.last))", "[\"Martin\", \"Roy\", \"Petit\"]")
check("nom, prénom", "\(Source.names("Camus, Albert").map { "\($0.last)|\($0.first)" })", "[\"Camus|Albert\"]")
check("institution", "\(Source.names("Ministère de la Culture").map { "\($0.last)|\($0.first)" })", "[\"Ministère de la Culture|\"]")
check("clé", book.key(among: [book]), "camus1942a")
check("clé neuve", paper.key(among: []), "nora1984")

print("Lire un appel")
let two = Cite.read("voir @camus1942, p. 12 ; -@nora1984, chap. 3")
check("deux sources", "\(two.map { "\($0.lead)|\($0.key)|\($0.place)|\($0.mute)" })", "[\"voir|camus1942|p. 12|false\", \"|nora1984|chap. 3|true\"]")
check("dans le texte", Prose.runs("Vu [@camus1942, p. 12].").map { $0.cite.isEmpty ? $0.text : "{\($0.cite)}" }.joined(), "Vu {@camus1942, p. 12}.")
check("un mail n’est pas une source", Prose.html("Écris à [a@b.fr](https://b.fr) ou a@b.fr"), "<p>Écris à <a href=\"https://b.fr\">a@b.fr</a> ou a@b.fr</p>")
check("exposant et indice", Prose.html("Le XIX^e^ siècle, H~2~O, 5 ~ 6"), "<p>Le XIX<sup>e</sup> siècle, H<sub>2</sub>O, 5 ~ 6</p>")
check("légende de tableau", "\(Prose.pieces("| A | B |\n| - | - |\n| 1 | 2 |\n: Les âges").map { if case .caption(let r) = $0 { return "légende " + Prose.plain(r) }; if case .table = $0 { return "tableau" }; return "autre" })", "[\"légende Les âges\", \"tableau\"]")

print("Dans la phrase")
let one = [Cite(key: "camus1942", place: "12")]
check("APA", said(c(.apa).call(one)), "(Camus, 1942, p. 12)"); check("APA, deux auteurs", said(c(.apa).call([Cite(key: "deleuze1980")])), "(Deleuze et Guattari, 1980)"); check("APA en anglais", said(c(.apa, false).call([Cite(key: "deleuze1980", place: "12-14")])), "(Deleuze & Guattari, 1980, pp. 12–14)")
check("APA, trois auteurs", said(c(.apa).call([Cite(key: "un2020")])), "(Un et al., 2020)"); check("MLA", said(c(.mla).call(one)), "(Camus 12)"); check("Chicago", said(c(.chicago).call(one)), "(Camus 1942, 12)")
check("ISO", said(c(.iso).call(one)), "(Camus, 1942, p. 12)"); check("ISO numéros", said(c(.isoNumbers).call([Cite(key: "nora1984", place: "50")])), "[3, p. 50]"); check("Vancouver, suite", said(c(.vancouver).call(all.prefix(3).map { Cite(key: $0.id) })), "(1–3)"); check("IEEE", said(c(.ieee).call([Cite(key: "camus1942"), Cite(key: "nora1984")])), "[1], [3]")
check("auteur tu", said(c(.apa).call([Cite(key: "camus1942", mute: true)])), "(1942)"); check("deux sources", said(c(.apa).call(two)), "(voir Camus, 1942, p. 12 ; 1984, chap. 3)"); check("source inconnue", said(c(.apa).call([Cite(key: "rien")])), "(rien ?)")

print("En note")
var t = Citer.Trail(); let f = c(.french)
check("première fois", said(f.note(one, &t)), "Albert Camus, *L’Étranger*, Paris, Gallimard, 1942, p. 12.")
check("aussitôt après", said(f.note([Cite(key: "camus1942", place: "15")], &t)), "*Ibid.*, p. 15."); check("même page", said(f.note([Cite(key: "camus1942", place: "15")], &t)), "*Ibid.*")
check("article", said(f.note([Cite(key: "nora1984", place: "50")], &t)), "Pierre Nora, « Entre mémoire et histoire », *Le Débat*, vol. 12, n° 3, 1984, p. 45-67, ici p. 50.")
check("plus loin", said(f.note([Cite(key: "camus1942", place: "20")], &t)), "A. Camus, *op. cit.*, p. 20."); check("article plus loin", said(f.note([Cite(key: "nora1984")], &t)), "P. Nora, *art. cit.*")
var k = Citer.Trail(); let h = c(.chicagoNotes, false)
check("Chicago, première note", said(h.note(one, &k)), "Albert Camus, *L’Étranger* (Paris: Gallimard, 1942), 12."); check("Chicago, ensuite", said(h.note(one, &k)), "Camus, *L’Étranger*, 12.")

print("Bibliographie")
func entry(_ s: Citer.Style, _ x: Source, _ fr: Bool = true) -> String { said(c(s, fr).entry(x)) }
check("APA livre", entry(.apa, book), "Camus, A. (1942). *L’Étranger*. Gallimard."); check("APA édition", entry(.apa, pair), "Deleuze, G. et Guattari, F. (1980). *Mille plateaux* (2e éd.). Minuit."); check("APA édition, anglais", entry(.apa, pair, false), "Deleuze, G., & Guattari, F. (1980). *Mille plateaux* (2nd ed.). Minuit.")
check("APA article", entry(.apa, paper), "Nora, P. (1984). Entre mémoire et histoire. *Le Débat*, *12*(3), 45-67. https://doi.org/10.1000/xyz"); check("APA chapitre", entry(.apa, part), "Roy, A. (2001). Le quai. Dans P. Martin (dir.), *Les ports* (p. 12-34). PUL."); check("APA page", entry(.apa, page), "Petit, L. (2019, 5 mars). *Lire en ligne*. OpenEdition. https://a.fr/x")
check("MLA", entry(.mla, paper, false), "Nora, Pierre. “Entre mémoire et histoire.” *Le Débat*, vol. 12, no. 3, 1984, pp. 45–67, https://doi.org/10.1000/xyz."); check("Chicago", entry(.chicago, part, false), "Roy, Anne. 2001. “Le quai.” In *Les ports*, edited by Paul Martin, 12–34. Lyon: PUL.")
check("Chicago notes", entry(.chicagoNotes, paper, false), "Nora, Pierre. “Entre mémoire et histoire.” *Le Débat* 12, no. 3 (1984): 45–67. https://doi.org/10.1000/xyz.")
check("ISO", entry(.iso, book), "CAMUS, Albert, 1942. *L’Étranger*. Paris : Gallimard."); check("ISO article", entry(.iso, paper), "NORA, Pierre, 1984. Entre mémoire et histoire. *Le Débat*. Vol. 12, n° 3, p. 45-67. DOI 10.1000/xyz"); check("ISO numéros", entry(.isoNumbers, book), "[1] CAMUS, Albert. *L’Étranger*. Paris : Gallimard, 1942.")
check("ISO page", entry(.iso, page), "PETIT, Luc, 2019. Lire en ligne. *OpenEdition* [en ligne]. 5 mars 2019. [Consulté le 3 mars 2024]. Disponible à l’adresse : https://a.fr/x")
check("Harvard", entry(.harvard, paper, false), "Nora, P. (1984) ‘Entre mémoire et histoire’, *Le Débat*, 12(3), pp. 45–67. Available at: https://doi.org/10.1000/xyz"); check("Vancouver", entry(.vancouver, paper, false), "3. Nora P. Entre mémoire et histoire. Le Débat. 1984;12(3):45-67. doi:10.1000/xyz")
check("IEEE", entry(.ieee, paper, false), "[3] P. Nora, “Entre mémoire et histoire,” *Le Débat*, vol. 12, no. 3, pp. 45–67, 1984, doi: 10.1000/xyz."); check("IEEE livre", entry(.ieee, pair, false), "[2] G. Deleuze and F. Guattari, *Mille plateaux*, 2nd ed. Paris: Minuit, 1980.")
check("à la française", entry(.french, part), "ROY Anne, « Le quai », in MARTIN Paul (dir.), *Les ports*, Lyon, PUL, 2001, p. 12-34."); check("à la française, page", entry(.french, page), "PETIT Luc, « Lire en ligne », *OpenEdition*, 5 mars 2019, [en ligne] https://a.fr/x (consulté le 3 mars 2024).")
check("ordre alphabétique", c(.apa).shelf(all.map(\.id)).map(\.id).joined(separator: " "), "camus1942 deleuze1980 nora1984 petit2019 roy2001 un2020")
let twin = [book, Source(.book, [.author: "Camus, Albert", .title: "Le Mythe de Sisyphe", .publisher: "Gallimard", .year: "1942"], id: "camus1942a")], g = Citer(.apa, french: true, list: twin, order: twin.map(\.id))
check("même année", said(g.call([Cite(key: "camus1942")])) + said(g.call([Cite(key: "camus1942a")])), "(Camus, 1942b)(Camus, 1942a)".replacingOccurrences(of: "1942b)(Camus, 1942a", with: g.entry(twin[0]).map(\.text).joined().contains("1942a") ? "1942a)(Camus, 1942b" : "1942b)(Camus, 1942a"))

print("Échanger avec Zotero")
let read = Source.read("@book{camus1942,\n author = {Camus, Albert},\n title = {L'{\\'E}tranger},\n publisher = {Gallimard}, address = {Paris}, year = 1942\n}\n@article{nora, author={Nora, Pierre and Roy, Anne}, title=\"Entre {M}{\\'e}moire\", journal={Le D{\\'e}bat}, volume={12}, number={3}, pages={45--67}, year={1984}, doi={10.1000/xyz}}")
check("BibTeX", read.map { "\($0.id)|\($0.kind.rawValue)|\($0[.author])|\($0[.title])|\($0[.container])|\($0[.pages])" }.joined(separator: "\n"), "camus1942|livre|Camus, Albert|L'Étranger||\nnora|article|Nora, Pierre ; Roy, Anne|Entre Mémoire|Le Débat|45-67")
check("BibTeX, aller et retour", Source.read(all.map(\.bibtex).joined(separator: "\n\n")).map { "\($0.id)|\($0.kind.rawValue)|\($0[.title])" }.joined(separator: " "), all.map { "\($0.id)|\($0.kind.rawValue)|\($0[.title])" }.joined(separator: " "))
check("RIS, aller et retour", Source.read(all.map(\.ris).joined(separator: "\n")).map { "\($0.id)|\($0.kind.rawValue)|\($0[.author])|\($0[.pages])" }.joined(separator: " "), all.map { "\($0.id)|\($0.kind.rawValue)|\($0[.author])|\($0[.pages])" }.joined(separator: " "))
print(bad == 0 ? "sources : tout passe" : "sources : \(bad) ratés"); exit(bad == 0 ? 0 : 1)
