import AppKit

/// Les cartes en données : pour un tableur, un script, un navigateur, un GPS, une bibliographie.
enum Ledger {
    private static let e = Prose.escape
    private static func iso(_ d: Date) -> String { d.formatted(.iso8601) }

    static func csv(_ items: [Cargo.Item], comma: Bool) -> String {
        let keys = items.reduce(into: [String: Int]()) { n, i in for k in i.card.facts.keys where !Leaflet.hushed.contains(k) { n[k, default: 0] += 1 } }.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map(\.key), cut = comma ? "," : ";"
        func cell(_ s: String) -> String { s.contains(where: { "\",;\n\r\t".contains($0) }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s }
        // Un tableur prendrait pour une formule ce qui commence ainsi.
        func tame(_ s: String) -> String { s.first.map { "=@".contains($0) || "+-".contains($0) && Double(s.replacingOccurrences(of: ",", with: ".")) == nil } == true ? "'" + s : s }
        let head = ["Titre", "Nature", "Auteur", "Texte", "Résumé", "Mes notes", "Adresse", "Tags", "Fait", "Créée", "Modifiée"] + keys
        let rows = items.map { i -> [String] in let c = i.card; return [c.name, c.kind.label, c.author, c.kind == .manuscript ? i.body.book?.flat ?? "" : c.text, c.tldr, c.memo, c.way, c.allTags.joined(separator: ", "), c.kind.progress == nil ? "" : c.done ? "oui" : "non", iso(c.created), iso(c.touched)] + keys.map { c.facts[$0] ?? "" } }
        // Excel a besoin de cette marque pour lire les accents.
        return "\u{FEFF}" + ([head] + rows).map { $0.map { cell(tame($0)) }.joined(separator: cut) }.joined(separator: "\r\n") + "\r\n"
    }
    static func json(_ items: [Cargo.Item]) -> Data {
        let list: [[String: Any]] = items.map { i in
            let c = i.card; var d: [String: Any] = ["id": c.id, "nature": c.kind.label, "titre": c.name, "cree": iso(c.created), "modifie": iso(c.touched)]
            for (k, v) in ["auteur": c.author, "texte": c.kind == .manuscript ? i.body.book?.flat ?? "" : c.text, "resume": c.tldr, "notes": c.memo, "adresse": c.way] where !v.isEmpty { d[k] = v }
            if !c.allTags.isEmpty { d["tags"] = c.allTags }; if !c.colors.isEmpty { d["couleurs"] = c.colors }; if c.done { d["fait"] = true }
            let f = c.facts.filter { !["format", "wave", "embed", "shot", "slug", "Forme", "pose", "brut", "teinte", "icone"].contains($0.key) }; if !f.isEmpty { d["details"] = f }
            let l = c.lists.filter { !["nope", "previews", "full", "hint", "dressed", "drawn"].contains($0.key) && !$0.value.isEmpty }; if !l.isEmpty { d["listes"] = l }
            if ![.note, .manuscript].contains(c.kind), case let t = Leaflet.text(i.body), !t.isEmpty { d["contenu"] = t }; if !i.body.marks.isEmpty { d["surlignes"] = i.body.marks }
            return d
        }
        return (try? JSONSerialization.data(withJSONObject: items.count == 1 ? list[0] : list, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
    }
    /// Le format que tous les navigateurs savent importer.
    static func bookmarks(_ cards: [Card], _ title: String) -> String {
        "<!DOCTYPE NETSCAPE-Bookmark-file-1>\n<META HTTP-EQUIV=\"Content-Type\" CONTENT=\"text/html; charset=UTF-8\">\n<TITLE>Bookmarks</TITLE>\n<H1>Bookmarks</H1>\n<DL><p>\n    <DT><H3>\(e(title))</H3>\n    <DL><p>\n"
            + cards.filter { !$0.way.isEmpty }.map { c in "        <DT><A HREF=\"\(e(c.way))\" ADD_DATE=\"\(Int(c.created.timeIntervalSince1970))\"\(c.allTags.isEmpty ? "" : " TAGS=\"\(e(c.allTags.joined(separator: ",")))\"")>\(e(c.name))</A>\n" }.joined() + "    </DL><p>\n</DL><p>\n"
    }
    /// Une carte de Mind devient une source, avec une clé qui lui est propre.
    static func sources(_ cards: [Card]) -> [Source] {
        cards.filter { [.book, .article, .pdf, .film, .series, .site, .video, .podcast].contains($0.kind) }.reduce(into: []) { l, c in var s = Source.from(c); guard !s[.title].isEmpty else { return }; s.id = s.key(among: l); l.append(s) }
    }

    // MARK: Les lieux

    private static func spot(_ c: Card) -> (lat: Double, lon: Double)? { guard let a = c.facts["lat"].flatMap(Double.init), let b = c.facts["lon"].flatMap(Double.init) else { return nil }; return (a, b) }
    static func gpx(_ cards: [Card], _ title: String) -> String {
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<gpx version=\"1.1\" creator=\"Mind\" xmlns=\"http://www.topografix.com/GPX/1/1\">\n  <metadata><name>\(e(title))</name></metadata>\n" + cards.compactMap { c in spot(c).map { p in "  <wpt lat=\"\(p.lat)\" lon=\"\(p.lon)\"><name>\(e(c.name))</name>\(told(c).isEmpty ? "" : "<desc>\(e(told(c)))</desc>")</wpt>\n" } }.joined() + "</gpx>\n"
    }
    static func kml(_ cards: [Card], _ title: String) -> String {
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<kml xmlns=\"http://www.opengis.net/kml/2.2\"><Document><name>\(e(title))</name>\n" + cards.compactMap { c in spot(c).map { p in "  <Placemark><name>\(e(c.name))</name>\(told(c).isEmpty ? "" : "<description>\(e(told(c)))</description>")<Point><coordinates>\(p.lon),\(p.lat),0</coordinates></Point></Placemark>\n" } }.joined() + "</Document></kml>\n"
    }
    static func geojson(_ cards: [Card]) -> String {
        let list = cards.compactMap { c in spot(c).map { p in ["type": "Feature", "geometry": ["type": "Point", "coordinates": [p.lon, p.lat]], "properties": ["name": c.name, "address": c.facts["Adresse"] ?? "", "note": c.memo].filter { !$0.value.isEmpty }] as [String: Any] } }
        return (try? JSONSerialization.data(withJSONObject: ["type": "FeatureCollection", "features": list], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) + "\n" } ?? ""
    }
    private static func told(_ c: Card) -> String { [c.facts["Adresse"] ?? "", c.memo].filter { !$0.clean.isEmpty }.joined(separator: "\n") }
    static func vcard(_ cards: [Card]) -> String {
        func x(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: ",", with: "\\,").replacingOccurrences(of: ";", with: "\\;") }
        return cards.filter { $0.facts["lat"] != nil || !($0.facts["Adresse"] ?? "").isEmpty }.map { c in
            var l = ["BEGIN:VCARD", "VERSION:3.0", "N:;;;;", "FN:\(x(c.name))", "ORG:\(x(c.name))", "X-ABShowAs:COMPANY"]; if let a = c.facts["Adresse"], !a.isEmpty { l.append("ADR;TYPE=WORK:;;\(x(a));;;;") }; if let t = c.facts["Téléphone"], !t.isEmpty { l.append("TEL;TYPE=WORK:\(x(t))") }
            if !c.way.isEmpty { l.append("URL:\(c.way)") }; if let p = spot(c) { l.append("GEO:\(p.lat);\(p.lon)") }; if !c.memo.isEmpty { l.append("NOTE:\(x(c.memo))") }; return (l + ["END:VCARD"]).joined(separator: "\r\n")
        }.joined(separator: "\r\n") + "\r\n"
    }

    // MARK: Le code

    private static let tongues = ["swift": "swift", "python": "py", "javascript": "js", "typescript": "ts", "html": "html", "css": "css", "scss": "scss", "rust": "rs", "go": "go", "c": "c", "c++": "cpp", "c#": "cs", "objective-c": "m", "java": "java", "kotlin": "kt", "ruby": "rb", "php": "php", "shell": "sh", "bash": "sh", "sql": "sql", "json": "json", "yaml": "yml", "xml": "xml", "markdown": "md", "lua": "lua", "r": "r", "dart": "dart", "scala": "scala", "haskell": "hs", "perl": "pl"]
    static func ext(_ c: Card) -> String { let f = (c.facts["Langage"] ?? c.facts["format"] ?? "").lowercased(); return tongues[f] ?? URL(fileURLWithPath: c.media).pathExtension.lowercased().nilled ?? c.title.first("\\.([a-z0-9]{1,5})$") ?? "txt" }
}
private extension String { var nilled: String? { isEmpty ? nil : self } }

/// Une palette, dans la langue de chaque logiciel.
enum Swatches {
    typealias Tone = (name: String, hex: String)
    private static func rgb(_ h: String) -> (Int, Int, Int) { let v = Int(h.dropFirst(), radix: 16) ?? 0; return (v >> 16 & 255, v >> 8 & 255, v & 255) }
    private static func slug(_ s: String) -> String { s.folded.replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: "-")) }

    /// Le nuancier d'échange d'Adobe : gros-boutiste, un groupe, une entrée par couleur.
    static func ase(_ t: [Tone], _ title: String) -> Data {
        func be<T: FixedWidthInteger>(_ v: T) -> Data { withUnsafeBytes(of: v.bigEndian) { Data($0) } }
        func word(_ s: String) -> Data { let u = Array(s.utf16) + [0]; return be(UInt16(u.count)) + u.reduce(into: Data()) { $0 += be($1) } }
        func block(_ k: UInt16, _ d: Data) -> Data { be(k) + be(UInt32(d.count)) + d }
        var out = Data("ASEF".utf8) + be(UInt16(1)) + be(UInt16(0)) + be(UInt32(t.count + 2)) + block(0xC001, word(title))
        for x in t { let (r, g, b) = rgb(x.hex); out += block(0x0001, word(x.name) + Data("RGB ".utf8) + [r, g, b].reduce(into: Data()) { $0 += be((Float($1) / 255).bitPattern) } + be(UInt16(2))) }
        return out + block(0xC002, Data())
    }
    static func clr(_ t: [Tone], _ title: String) -> Data {
        let l = NSColorList(name: title); for x in t { let (r, g, b) = rgb(x.hex); l.setColor(NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1), forKey: x.name) }
        let u = FileManager.default.temporaryDirectory.appending(path: "mind-\(UUID().uuidString).clr"); defer { try? FileManager.default.removeItem(at: u) }; try? l.write(to: u); return (try? Data(contentsOf: u)) ?? Data()
    }
    static func css(_ t: [Tone], _ title: String) -> String { "/* \(title) */\n:root {\n" + t.map { "  --\(slug($0.name)): \($0.hex.lowercased());\n" }.joined() + "}\n" }
    static func tokens(_ t: [Tone], _ title: String) -> String {
        let d: [String: Any] = [slug(title): Dictionary(t.map { (slug($0.name), ["$type": "color", "$value": $0.hex.lowercased(), "$description": $0.name]) }, uniquingKeysWith: { a, _ in a })]
        return (try? JSONSerialization.data(withJSONObject: d, options: [.prettyPrinted, .sortedKeys])).map { String(decoding: $0, as: UTF8.self) + "\n" } ?? ""
    }
    static func svg(_ t: [Tone]) -> String {
        "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(t.count * 160)\" height=\"220\" viewBox=\"0 0 \(t.count * 160) 220\" font-family=\"Helvetica, Arial, sans-serif\">\n" + t.enumerated().map { i, x in "  <rect x=\"\(i * 160)\" width=\"160\" height=\"160\" fill=\"\(x.hex)\"/>\n  <text x=\"\(i * 160 + 12)\" y=\"184\" font-size=\"14\" fill=\"#222\">\(Prose.escape(x.name))</text>\n  <text x=\"\(i * 160 + 12)\" y=\"204\" font-size=\"12\" fill=\"#777\">\(x.hex)</text>\n" }.joined() + "</svg>\n"
    }
    static func gpl(_ t: [Tone], _ title: String) -> String { "GIMP Palette\nName: \(title)\nColumns: \(min(8, t.count))\n#\n" + t.map { x in let (r, g, b) = rgb(x.hex); return String(format: "%3d %3d %3d\t", r, g, b) + x.name + "\n" }.joined() }
}
