import Foundation

/// Ce qu'une boutique dit d'un objet : son nom, sa marque, son prix. Lu dans ce que la page publie, jamais deviné.
struct Goods: Equatable {
    var name = "", brand = "", text = "", price = "", was = "", stock = "", score = "", material = "", color = "", isbn = ""
    /// Plusieurs modèles, plusieurs prix : celui-ci est le plus bas.
    var from = false
    var images: [String] = []
    /// Un logement se décrit par ses mètres carrés, pas par sa marque.
    var home: [String: String] = [:]
    var isEmpty: Bool { name.isEmpty && price.isEmpty && images.isEmpty }

    /// Les détails tels qu'une carte les garde.
    var facts: [String: String] {
        var f = ["Prix": price.isEmpty || !from ? price : "dès " + price, "Avant": was, "Marque": brand, "Stock": stock, "Avis": score, "Matière": Self.capital(material), "Couleur": Self.capital(color)]
        f.merge(home) { a, _ in a }
        return f.filter { !$0.value.isEmpty }
    }

    private static func capital(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    // MARK: Données publiées

    static let types: Set = ["product", "productgroup", "individualproduct", "productmodel", "vehicle", "car", "someproducts"]
    static let homes: Set = ["realestatelisting", "apartment", "house", "singlefamilyresidence", "residence", "accommodation", "apartmentcomplex", "floorplan"]
    static func kinds(_ d: [String: Any]) -> [String] { ((d["@type"] as? [String]) ?? [(d["@type"] as? String) ?? ""]).map { ($0.components(separatedBy: CharacterSet(charactersIn: "/#")).last ?? $0).lowercased() } }

    /// Le produit d'une page parmi tout ce qu'elle publie. Une page de magasin en cite souvent d'autres : celui qui a un prix, et le premier nommé, l'emporte.
    static func find(_ things: [[String: Any]]) -> [String: Any]? {
        let all = things.filter { !types.isDisjoint(with: kinds($0)) }
        return all.first { !offers($0).isEmpty } ?? all.first
    }
    static func home(_ things: [[String: Any]]) -> [String: Any]? { things.first { !homes.isDisjoint(with: kinds($0)) } }

    /// Les données d'un produit, dans tous les états où les boutiques les laissent.
    init(_ d: [String: Any], page: String = "") {
        name = Self.said(d["name"]); brand = Self.said(d["brand"] ?? d["manufacturer"]); text = Self.said(d["description"])
        material = Self.said(d["material"]); color = Self.said(d["color"]); isbn = Self.said(d["isbn"] ?? d["gtin13"] ?? d["gtin"])
        images = Self.pictures(d["image"])
        // Un groupe donne ses prix modèle par modèle : celui que l'on regarde, sinon le premier.
        let models = (d["hasVariant"] as? [[String: Any]]) ?? [], here = models.first { m in let u = Self.said(m["url"]); return !u.isEmpty && !page.isEmpty && (u == page || page.hasSuffix(u)) }
        var list = Self.offers(d)
        if let here { list = Self.offers(here) + list; if color.isEmpty { color = Self.said(here["color"]) }; let own = Self.pictures(here["image"]); images = own + images.filter { !own.contains($0) } }
        else if list.isEmpty { list = models.flatMap(Self.offers); if images.isEmpty { images = models.flatMap { Self.pictures($0["image"]) } } }
        let priced = list.compactMap { o -> (Double, String, [String: Any])? in Self.cost(o).map { ($0.0, $0.1, o) } }
        if let best = here != nil || priced.count == 1 ? priced.first : priced.min(by: { $0.0 < $1.0 }) {
            price = Self.money(best.0, best.1); from = here == nil && (priced.contains { $0.0 > best.0 * 1.01 } || (Self.amount(Self.said(best.2["highPrice"])) ?? 0) > best.0 * 1.01)
            if let old = Self.before(best.2), old > best.0 * 1.02, old < best.0 * 12 { was = Self.money(old, best.1) }
        }
        let states = list.map { Self.state(Self.said($0["availability"])) }.filter { !$0.isEmpty }
        // Un seul modèle en stock suffit : l'objet se trouve encore.
        stock = states.contains("En stock") ? "En stock" : states.first ?? ""
        if let r = d["aggregateRating"] as? [String: Any], let v = Self.amount(Self.said(r["ratingValue"])), v > 0 {
            score = Self.mark(v, of: Self.amount(Self.said(r["bestRating"])) ?? 5, count: Int(Self.amount(Self.said(r["reviewCount"] ?? r["ratingCount"])) ?? 0))
        }
    }
    init() {}

    static func offers(_ d: [String: Any]) -> [[String: Any]] {
        let v = d["offers"], list = (v as? [[String: Any]]) ?? (v as? [String: Any]).map { [$0] } ?? []
        return list.flatMap { o -> [[String: Any]] in let inner = (o["offers"] as? [[String: Any]]) ?? []; return cost(o) == nil && !inner.isEmpty ? inner : [o] }
    }
    /// Le prix d'une offre et sa monnaie, où qu'ils soient écrits.
    private static func cost(_ o: [String: Any]) -> (Double, String)? {
        let specs = (o["priceSpecification"] as? [[String: Any]]) ?? (o["priceSpecification"] as? [String: Any]).map { [$0] } ?? []
        let now = specs.first { !struck($0) }, money = said(o["priceCurrency"]).nonEmpty ?? said(now?["priceCurrency"]).nonEmpty ?? symbol(said(o["price"]))
        guard let v = [o["price"], o["lowPrice"], now?["price"], now?["minPrice"]].lazy.compactMap({ amount(said($0)) }).first(where: { $0 > 0 }) else { return nil }
        return (v, money)
    }
    private static func struck(_ s: [String: Any]) -> Bool { let t = said(s["priceType"]).lowercased(); return ["list", "strike", "msrp", "srp", "regular"].contains { t.contains($0) } }
    private static func before(_ o: [String: Any]) -> Double? {
        let specs = (o["priceSpecification"] as? [[String: Any]]) ?? (o["priceSpecification"] as? [String: Any]).map { [$0] } ?? []
        return specs.first(where: struck).flatMap { amount(said($0["price"])) }
    }
    static func state(_ s: String) -> String {
        let t = s.lowercased().filter(\.isLetter)
        if t.contains("limitedavailability") { return "Dernières pièces" }
        if t.contains("outofstock") || t.contains("soldout") || t.contains("discontinued") || t.contains("oos") { return "Épuisé" }
        if t.contains("preorder") || t.contains("presale") { return "Précommande" }
        if t.contains("backorder") || t.contains("madetoorder") { return "Sur commande" }
        return t.contains("instock") || t.contains("instoreonly") || t.contains("onlineonly") ? "En stock" : ""
    }
    /// La même chose, dite en toutes lettres sur la page.
    static func shelf(_ s: String) -> String {
        let t = s.folded
        if t.range(of: "indisponible|unavailable|epuise|rupture|out of stock|sold out", options: .regularExpression) != nil { return "Épuisé" }
        if t.range(of: "(plus que|only) \\d+", options: .regularExpression) != nil { return "Dernières pièces" }
        return t.contains("en stock") || t.contains("in stock") ? "En stock" : ""
    }
    static func mark(_ v: Double, of best: Double, count: Int) -> String {
        let fr = Locale(identifier: "fr_FR"), note = "\(v.formatted(.number.precision(.fractionLength(0...1)).locale(fr))) / \(best.formatted(.number.precision(.fractionLength(0)).locale(fr)))"
        return count > 0 ? "\(note), \(count.formatted(.number.locale(fr))) avis" : note
    }
    /// Un mot, une phrase, un nom : quelle que soit la forme où la page l'écrit.
    static func said(_ v: Any?) -> String {
        if let s = v as? String { return s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression).unescaped }
        if let n = v as? NSNumber { return n.stringValue }
        if let d = v as? [String: Any] { return said(d["name"] ?? d["@value"] ?? d["text"] ?? d["value"]) }
        if let a = v as? [Any] { return a.map { said($0) }.filter { !$0.isEmpty }.prefix(3).joined(separator: ", ") }
        return ""
    }
    static func pictures(_ v: Any?) -> [String] {
        if let s = v as? String { return s.clean.isEmpty ? [] : [s.clean] }
        if let a = v as? [Any] { return a.flatMap { pictures($0) } }
        if let d = v as? [String: Any] { return pictures(d["contentUrl"] ?? d["url"] ?? d["@id"]) }
        return []
    }

    // MARK: Prix

    /// « 1 299,00 € », « $1,299.00 », « 1.299 » : le dernier signe suivi d'un ou deux chiffres sépare les centimes, les autres rangent les milliers.
    static func amount(_ s: String) -> Double? {
        // « 49€99 », à la française.
        if let m = s.matches("(\\d[\\d\\s\u{A0}\u{202F}]*)\\s?€\\s?(\\d{2})(?!\\d)").first { return Double(m[1].filter(\.isNumber) + "." + m[2]) }
        guard let raw = s.first("(\\d[\\d\\s.,'’\u{A0}\u{202F}]*)") else { return nil }
        var t = raw.filter { $0.isNumber || $0 == "." || $0 == "," }
        while let l = t.last, !l.isNumber { t.removeLast() }
        guard let i = t.lastIndex(where: { !$0.isNumber }) else { return Double(t) }
        let whole = t[..<i].filter(\.isNumber), tail = t[t.index(after: i)...], marks = Set(t.filter { !$0.isNumber }), once = t.filter { !$0.isNumber }.count == 1
        // Trois chiffres après le dernier signe : des milliers (« 1.299 », « 1.299.000 »), sauf quand ce qui précède est déjà trop long pour cela.
        if tail.count == 3, once ? whole.count < 4 && Int(whole) != 0 : marks.count == 1 { return Double(whole + tail) }
        return Double(whole + "." + tail)
    }
    static let signs: [(String, String)] = [("€", "EUR"), ("£", "GBP"), ("US$", "USD"), ("CA$", "CAD"), ("$", "USD"), ("¥", "JPY"), ("CHF", "CHF"), ("zł", "PLN"), ("kr", "SEK"), ("EUR", "EUR"), ("USD", "USD"), ("GBP", "GBP")]
    static func symbol(_ s: String) -> String { signs.first { s.contains($0.0) }?.1 ?? "" }
    static func money(_ v: Double, _ currency: String) -> String {
        guard v > 0 else { return "" }
        let code = currency.count == 3 ? currency.uppercased() : symbol(currency).nonEmpty ?? "EUR"
        return v.formatted(.currency(code: code).presentation(.narrow).locale(Locale(identifier: "fr_FR")).precision(.fractionLength(v == v.rounded() ? 0 : 2)))
    }
    /// Un prix tel que la page l'écrit, remis à notre façon.
    static func money(_ written: String, _ currency: String = "") -> String { amount(written).map { money($0, currency.nonEmpty ?? symbol(written)) } ?? "" }

    // MARK: Nom

    /// Le nom de l'objet sans l'enseigne qui le vend, ni le cri des capitales : « ACHETER CANAPÉ OSLO | Maison » devient « Canapé Oslo ».
    static func title(_ raw: String, shop: [String] = [], brand: String = "") -> String {
        var t = raw.clean
        let names = (shop + [brand]).map(\.folded).filter { $0.count > 2 }
        // Ce qui suit une barre ou un tiret et ne dit que l'enseigne, la marque ou une réclame.
        while let cut = t.range(of: "\\s+[|–—·-]\\s+(?=[^|–—·]{2,60}$)|\\s*\\|\\s*(?=[^|]{2,60}$)", options: .regularExpression) {
            let tail = t[cut.upperBound...].description.folded, head = t[..<cut.lowerBound].description.clean
            guard head.count > 3, names.contains(where: { tail == $0 || tail.contains($0) && $0.count * 2 > tail.count || $0.contains(tail) }) || tail.range(of: "\\b(achat|acheter|prix|pas cher|livraison|officiel|official|online|en ligne|boutique|soldes?|free shipping|buy)\\b", options: .regularExpression) != nil else { break }
            t = head
        }
        // « Enseigne | Objet » : l'enseigne passe parfois devant.
        if let cut = t.range(of: "^[^|–—·]{2,40}?\\s+[|–—·-]\\s+", options: .regularExpression), names.contains(t[..<cut.upperBound].description.folded.trimmingCharacters(in: CharacterSet(charactersIn: " |–—·-"))), t.distance(from: cut.upperBound, to: t.endIndex) > 3 { t = String(t[cut.upperBound...]) }
        t = t.replacingOccurrences(of: "^(acheter|achetez|achat|buy|shop)\\s+(the |le |la |les |un |une )?", with: "", options: [.regularExpression, .caseInsensitive])
        let letters = t.filter(\.isLetter)
        if letters.count > 9, Double(letters.filter(\.isUppercase).count) > Double(letters.count) * 0.85 {
            // Les sigles et les références gardent leurs capitales.
            let keep = Set(brand.split(separator: " ").map { $0.uppercased() })
            t = t.split(separator: " ", omittingEmptySubsequences: false).enumerated().map { i, w in
                let up = w.uppercased()
                if keep.contains(up), let own = brand.split(separator: " ").first(where: { $0.uppercased() == up }) { return String(own) }
                if w.contains(where: \.isNumber) || ["LED", "USB", "TV", "HD", "UV", "XL", "XXL", "DVD", "SSD", "GPS"].contains(up) { return String(w) }
                return i == 0 ? w.prefix(1).uppercased() + w.dropFirst().lowercased() : w.lowercased()
            }.joined(separator: " ")
        }
        // Certains magasins rangent toute la notice dans le nom : le début suffit à le nommer.
        if t.count > 90, let cut = t.range(of: "\\s*[,;:(|]\\s*|\\s+[–—-]\\s+", options: .regularExpression, range: t.index(t.startIndex, offsetBy: 24)..<t.endIndex), t.distance(from: t.startIndex, to: cut.lowerBound) < 90 { t = String(t[..<cut.lowerBound]) }
        if let f = t.first, f.isLowercase, !t.prefix(6).contains(where: \.isUppercase) { t = t.prefix(1).uppercased() + t.dropFirst() }
        return t.clean
    }

    /// La même photo se donne en plusieurs tailles : ce nom-là ne retient que la photo.
    static func plate(_ address: String) -> String {
        (address.components(separatedBy: "?")[0] as NSString).lastPathComponent.lowercased()
            .replacingOccurrences(of: "([_-]\\d{2,4}x\\d{0,4}|[_-](large|medium|small|grande|master|thumb|zoom|xl|xxl)|@\\dx|\\._[a-z0-9_,]+_)(?=[._-]|$)", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\.(jpe?g|png|webp|avif)$", with: "", options: .regularExpression)
    }

    // MARK: Logements

    /// Surface, pièces et chambres, tels qu'une annonce les écrit.
    static func rooms(_ s: String) -> [String: String] {
        var f: [String: String] = [:]
        if let m = s.first("(\\d{1,5}(?:[.,]\\d{1,2})?)\\s?(?:m²|m2\\b)") { f["Surface"] = m.replacingOccurrences(of: ".", with: ",") + " m²" }
        else if let m = s.first("(\\d[\\d,]{2,6})\\s?(?:sq\\.? ?ft|sqft)") { f["Surface"] = m + " sq ft" }
        if let n = s.first("\\b(\\d{1,2})\\s?pi[èe]ces?\\b") ?? s.first("\\b[TF](\\d)\\b") { f["Pièces"] = n }
        if let n = s.first("\\b(\\d{1,2})\\s?(?:chambres?|bedrooms?|beds?|bds?)\\b") { f["Chambres"] = n }
        if let n = s.first("\\b(\\d{1,2}(?:\\.5)?)\\s?(?:salles? de bains?|salles? d['’]eau|bathrooms?|baths?|ba)\\b") { f["Salles de bains"] = n }
        return f
    }
    init(home d: [String: Any], title: String, words: String) {
        self.init(d)
        var f = Self.rooms(title + " \n " + words)
        func n(_ keys: String...) -> String? { keys.lazy.compactMap { k in Self.amount(Self.said(d[k])).map { $0 == $0.rounded() ? "\(Int($0))" : "\($0)" } }.first }
        if let size = d["floorSize"] as? [String: Any], let v = Self.amount(Self.said(size["value"])), v > 0 { f["Surface"] = "\(v == v.rounded() ? "\(Int(v))" : "\(v)".replacingOccurrences(of: ".", with: ",")) \(["MTK", "M2", "m²", ""].contains(Self.said(size["unitCode"] ?? size["unitText"])) ? "m²" : "sq ft")" }
        if let v = n("numberOfRooms") { f["Pièces"] = v }; if let v = n("numberOfBedrooms") { f["Chambres"] = v }; if let v = n("numberOfBathroomsTotal", "numberOfFullBathrooms") { f["Salles de bains"] = v }
        if let a = d["address"] as? [String: Any] { f["Ville"] = [Self.said(a["postalCode"]), Self.said(a["addressLocality"])].filter { !$0.isEmpty }.joined(separator: " ") }
        home = f.filter { !$0.value.isEmpty }; brand = ""
    }
    /// « 64 m² · 3 pièces » : ce que l'on veut savoir d'un logement au premier regard.
    static func gist(_ f: [String: String]) -> String {
        guard let s = f["Surface"] else { return "" }
        let n = f["Pièces"].map { $0 == "1" ? "1 pièce" : "\($0) pièces" } ?? f["Chambres"].map { $0 == "1" ? "1 chambre" : "\($0) chambres" }
        return [s, n ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
private extension String { var nonEmpty: String? { isEmpty ? nil : self } }
