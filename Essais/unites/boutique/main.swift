import Foundation
var bad = 0, all = 0
func same(_ what: String, _ got: String, _ want: String) { all += 1; if got != want { bad += 1; print("✗ \(what) → « \(got) », voulu « \(want) »") } }
// Les prix, tels que les boutiques les écrivent.
for (a, b) in [("1 299,00 €", "1299.0"), ("$1,299.00", "1299.0"), ("1.299", "1299.0"), ("49€99", "49.99"), ("12,5 €", "12.5"), ("0.995", "0.995"), ("1.299.000 €", "1299000.0"), ("89", "89.0"), ("Prix : 34,90 € TTC", "34.9"), ("gratuit", "rien")] { same("prix \(a)", Goods.amount(a).map { "\($0)" } ?? "rien", b) }
let nb = "\u{a0}", fine = "\u{202f}"
for (a, c, b) in [("1299", "EUR", "1\(fine)299\(nb)€"), ("$84.00", "", "84\(nb)$"), ("33.6", "USD", "33,60\(nb)$"), ("£12", "", "12\(nb)£"), ("0", "EUR", "")] { same("somme \(a)", Goods.money(a, c), b) }
// Le nom de l'objet, sans l'enseigne.
for (a, shop, brand, b) in [
    ("Fauteuil Oslo | Maison Claire", "Maison Claire", "", "Fauteuil Oslo"), ("Maison Claire | Fauteuil Oslo", "Maison Claire", "", "Fauteuil Oslo"), ("ACHETER CANAPÉ OSLO", "", "", "Canapé oslo"),
    ("Lampe Brume - Vert sauge", "Maison Claire", "", "Lampe Brume - Vert sauge"), ("CASQUE NOVA HX2 LED", "", "Nova", "Casque Nova HX2 LED"), ("tasse en grès", "", "", "Tasse en grès"), ("Théière Yuki – Achat en ligne pas cher", "", "", "Théière Yuki")
] { same("nom \(a)", Goods.title(a, shop: [shop], brand: brand), b) }
// La même photo en plusieurs tailles.
same("photo", Goods.plate("https://exemple.test/img/lampe_600x600.jpg?v=2"), Goods.plate("https://exemple.test/img/lampe_1200x.jpg"))
// Ce que publie la page.
let sofa: [String: Any] = ["@type": "Product", "name": "Canapé Brume", "brand": ["@type": "Brand", "name": "Claire"], "image": ["https://exemple.test/a.jpg", ["contentUrl": "https://exemple.test/b.jpg"]], "color": "vert sauge",
    "offers": ["@type": "Offer", "price": "890.00", "priceCurrency": "EUR", "availability": "https://schema.org/InStock", "priceSpecification": [["priceType": "https://schema.org/ListPrice", "price": 1090, "priceCurrency": "EUR"]]], "aggregateRating": ["ratingValue": "4.6", "reviewCount": 145]]
let g = Goods(sofa)
same("canapé", ["Prix", "Avant", "Marque", "Stock", "Avis", "Couleur"].map { g.facts[$0] ?? "–" }.joined(separator: " | "), "890\(nb)€ | 1\(fine)090\(nb)€ | Claire | En stock | 4,6 / 5, 145 avis | Vert sauge"); same("photos", "\(g.images.count)", "2")
let group: [String: Any] = ["@type": "ProductGroup", "name": "Chaise Lys", "hasVariant": [["url": "https://exemple.test/lys?c=1", "color": "bleu", "offers": ["price": 120, "priceCurrency": "EUR", "availability": "OutOfStock"]], ["url": "https://exemple.test/lys?c=2", "offers": ["price": 95, "priceCurrency": "EUR", "availability": "InStock"]]]]
same("plusieurs modèles", Goods(group).facts["Prix"] ?? "–", "dès 95\(nb)€"); same("un seul suffit", Goods(group).stock, "En stock"); same("le modèle regardé", Goods(group, page: "https://exemple.test/lys?c=1").facts["Prix"] ?? "–", "120\(nb)€")
same("le produit de la page", Goods.said(Goods.find([["@type": "Product", "name": "Voisin"], ["@type": "Organization", "name": "Enseigne"], sofa])?["name"]), "Canapé Brume")
// Un logement.
let r = Goods.rooms("Appartement T3 de 64,5 m² avec 2 chambres et 1 salle de bain"); same("logement", ["Surface", "Pièces", "Chambres", "Salles de bains"].map { r[$0] ?? "–" }.joined(separator: " | "), "64,5 m² | 3 | 2 | 1"); same("d'un coup d'œil", Goods.gist(r), "64,5 m² · 3 pièces")
print("boutique : \(all - bad)/\(all)"); exit(bad == 0 ? 0 : 1)
