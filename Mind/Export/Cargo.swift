import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Ce qui part : des cartes, figées au moment où l'on demande, et de quoi en faire des fichiers sans retenir l'écran.
struct Cargo: Sendable {
    struct Item: Sendable { var card: Card, body: Corpus, cover: Data? = nil }
    /// Un fichier à écrire. Un original ne passe pas par la mémoire : il se copie.
    struct File: Sendable { var name: String, data: Data?, from: URL?; var weight: Int { data?.count ?? from.flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize } ?? 0 } }
    var items: [Item], name: String, media: URL, finish = Finish(), author = ""

    static func safe(_ s: String) -> String { let t = s.stripped.replacingOccurrences(of: "[/:\\\\\\n\\t]+", with: "-", options: .regularExpression).clean.trimmingCharacters(in: CharacterSet(charactersIn: ".")); return t.isEmpty ? "Sans titre" : t.clipped(80) }

    // MARK: Ce que l'on peut proposer

    /// Un livre ou un film emporte sa couverture ; une image, elle-même.
    static func pictures(_ c: Card, _ f: Finish) -> [String] {
        let own = c.kind.isPicture ? c.media.isEmpty ? c.cover : c.media : c.cover, first = f.cut && !c.cutout.isEmpty ? c.cutout : own
        return ([first] + c.gallery).filter { !$0.isEmpty }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
    static let worded: Set<Kind> = [.note, .quote, .highlight, .article, .recipe, .post, .code, .manuscript, .book, .film, .series, .album, .song, .playlist, .podcast, .product, .place, .site, .video, .repo, .app, .game, .pdf, .document, .audio, .palette]
    static func offered(_ cards: [Card]) -> [Format] {
        guard let c = cards.first else { return [] }; let many = cards.count > 1; var out: [Format] = []
        let files = cards.contains { !$0.media.isEmpty }, seen = cards.contains { !pictures($0, Finish()).isEmpty }
        let documents: [Format] = cards.contains { !$0.kind.isPicture } ? [.pdf, .word, .epub, .page, .markdown, .rtf, .text] : []
        if !many, c.kind == .manuscript { return [.word, .pdf, .printing, .epub, .page, .markdown, .latex, .rtf, .text] + (seen ? [.png, .jpeg] : []) }
        if files { out.append(.original) }
        if cards.contains(where: { $0.kind == .code }) { out.append(.code) }
        if cards.allSatisfy({ $0.kind.isPicture }) { out += [.png, .jpeg, .heic, .tiff, .album] }
        if cards.contains(where: { [.quote, .highlight].contains($0.kind) }) { out.append(.poster) }
        if cards.contains(where: { $0.kind == .palette }) { out += [.ase, .clr, .css, .tokens, .svg, .gpl] }
        out += documents
        if !cards.allSatisfy({ $0.kind.isPicture }), seen { out += [.png, .jpeg, .heic, .tiff] + (many ? [.album] : []) }
        if cards.contains(where: { $0.facts["lat"] != nil || !($0.facts["Adresse"] ?? "").isEmpty }) { out += (cards.contains { $0.facts["lat"] != nil } ? [.gpx, .kml, .geojson] : []) + [.vcard] }
        if !cards.contains(where: { $0.kind == .palette }), cards.contains(where: { $0.colors.count > 2 && $0.kind.isPicture }) { out += [.ase, .clr, .css, .tokens, .svg, .gpl] }
        if !many, !c.way.isEmpty { out += [.webloc, .shortcut] }
        if cards.contains(where: { [.book, .article, .pdf, .film, .series, .site].contains($0.kind) }) { out += [.bib, .ris] }
        out += many ? [.csv, .json] + (cards.contains { !$0.way.isEmpty } ? [.bookmarks] : []) : [.json]
        return out
    }

    // MARK: Faire les fichiers

    func files(_ f: Format) -> [File] {
        let title = Self.safe(name)
        // Une palette parmi d'autres cartes : seules les couleurs qui en sont une partent.
        if f.group == .colour, items.count > 1 { let own = items.contains { $0.card.kind == .palette } ? items.filter { $0.card.kind == .palette } : items.filter { $0.card.kind.isPicture && !$0.card.colors.isEmpty }; if own.count < items.count { var p = self; p.items = own; if own.count == 1 { p.name = own[0].card.name }; return p.files(f) } }
        func one(_ d: Data) -> [File] { d.isEmpty ? [] : [File(name: title + "." + f.ext, data: d, from: nil)] }
        func text(_ s: String) -> [File] { one(Data(s.utf8)) }
        // Plusieurs cartes, chacune dans son fichier.
        if items.count > 1, !f.whole, !(finish.one && f.gathers) {
            return Self.unique(items.flatMap { i in var p = self; p.items = [i]; p.name = i.card.name; let made = p.files(f); return made.count > 1 && made[0].name.hasSuffix(".md") ? made.map { x in var x = x; if x.name.hasPrefix("images/") { return x }; x.name = x.name; return x } : made })
        }
        switch f {
        case .pdf: return one(Setter(edition(dressed: true)).pdf(.reading)); case .printing: return one(Setter(edition()).pdf(.printing, marks: finish.crop)); case .word: return one(Word.docx(edition())); case .epub: return one(Binder.epub(edition(dressed: true), id: items.count == 1 ? items[0].card.id : UUID().uuidString))
        case .page: return text(Weaver.page(edition())); case .latex: return one(Latex.zip(edition())); case .rtf: return one(Plainly.rtf(edition())); case .text: return text(Plainly.text(edition()))
        case .markdown:
            let v = edition(), held = Binder.pictures(v)
            return text(items.count == 1 && items[0].card.kind == .note ? note(v) : Binder.markdown(v)) + held.map { File(name: "images/" + Edition.named($0), data: nil, from: v.picture($0)) }
        case .poster: return Self.unique(items.filter { [.quote, .highlight].contains($0.card.kind) }.compactMap { i in Poster.png(i.card, finish).map { File(name: Self.safe(i.card.author.isEmpty ? "Citation" : "Citation, " + i.card.author) + ".png", data: $0, from: nil) } })
        case .original: return Self.unique(items.flatMap { i in ([i.card.media] + (i.card.kind.isPicture ? i.card.gallery : [])).filter { !$0.isEmpty }.map { m in File(name: Self.safe(i.card.name) + "." + URL(fileURLWithPath: m).pathExtension.lowercased(), data: nil, from: Store.locate(m, media)) } })
        case .png, .jpeg, .heic, .tiff:
            return Self.unique(items.flatMap { i in Self.pictures(i.card, finish).compactMap { p in Self.convert(Store.locate(p, media), f, finish).map { File(name: Self.safe(i.card.name) + "." + f.ext, data: $0, from: nil) } } })
        case .album: return one(Self.album(items.flatMap { Self.pictures($0.card, finish).map { Store.locate($0, media) } }, finish))
        case .ase: return one(Swatches.ase(tones, title)); case .clr: return one(Swatches.clr(tones, title)); case .css: return text(Swatches.css(tones, title)); case .tokens: return text(Swatches.tokens(tones, title)); case .svg: return text(Swatches.svg(tones)); case .gpl: return text(Swatches.gpl(tones, title))
        case .code: return Self.unique(items.filter { $0.card.kind == .code }.map { i in File(name: Self.safe(i.card.name).replacingOccurrences(of: "\\.[a-z0-9]{1,5}$", with: "", options: .regularExpression) + "." + Ledger.ext(i.card), data: Data((i.card.text + "\n").utf8), from: nil) })
        case .gpx: return text(Ledger.gpx(cards, title)); case .kml: return text(Ledger.kml(cards, title)); case .geojson: return text(Ledger.geojson(cards)); case .vcard: return text(Ledger.vcard(cards))
        case .webloc: return one((try? PropertyListSerialization.data(fromPropertyList: ["URL": items[0].card.way], format: .xml, options: 0)) ?? Data()); case .shortcut: return text("[InternetShortcut]\r\nURL=\(items[0].card.way)\r\n")
        case .bib, .ris: let list = Ledger.sources(cards); return text(list.map { f == .bib ? $0.bibtex : $0.ris }.joined(separator: "\n\n") + "\n")
        case .csv: return text(Ledger.csv(items, comma: finish.comma)); case .json: return one(Ledger.json(items)); case .bookmarks: return text(Ledger.bookmarks(cards, title))
        }
    }
    private var cards: [Card] { items.map(\.card) }
    private var tones: [(name: String, hex: String)] {
        var seen: [String: Int] = [:]; let all = cards.filter { $0.kind == .palette }.isEmpty ? cards : cards.filter { $0.kind == .palette }
        return all.flatMap(\.colors).reduce(into: [String]()) { if !$0.contains($1.uppercased()) { $0.append($1.uppercased()) } }.map { h in let n = Pigment.name(h); seen[n, default: 0] += 1; return (seen[n]! > 1 ? "\(n) \(seen[n]!)" : n, h) }
    }
    /// Deux cartes du même nom ne s'écrasent pas.
    static func unique(_ list: [File]) -> [File] {
        var taken: Set<String> = []
        return list.map { f in
            var f = f; if f.name.hasPrefix("images/") { return f }; let dot = f.name.lastIndex(of: ".") ?? f.name.endIndex, a = String(f.name[..<dot]), b = String(f.name[dot...]); var k = 2
            while !taken.insert(f.name.lowercased()).inserted { f.name = "\(a) \(k)\(b)"; k += 1 }; return f
        }.reduce(into: []) { out, f in if !(f.name.hasPrefix("images/") && out.contains { $0.name == f.name }) { out.append(f) } }
    }
    /// Une note en Markdown sort telle qu'elle a été écrite. Seules les images changent d'adresse.
    private func note(_ v: Edition) -> String {
        let head = v.title.isEmpty ? "" : "# \(v.title)\n\n", under = v.book.slot("affiliation"); return (head + (under.isEmpty ? "" : under + "\n\n") + (v.book.live.first?.text ?? "")).replacingOccurrences(of: "](media:sample:Samples/", with: "](images/").replacingOccurrences(of: "](media:", with: "](images/").trimmingCharacters(in: .newlines) + "\n"
    }

    /// Une carte, ou plusieurs, mises en pages.
    func edition(dressed: Bool = false) -> Edition {
        if items.count == 1, let i = items.first, i.card.kind == .manuscript, let b = i.body.book { return Edition(title: i.card.title, author: i.card.author, book: b, media: media, cover: dressed ? i.cover : nil) }
        let alone = items.count == 1, sheets = items.map { Leaflet($0.card, $0.body, finish, alone: alone) }; var b = Manuscript(); b.form = .paper
        b.leaves = sheets.map { s in
            let under = [s.author, s.line].filter { !$0.isEmpty }.joined(separator: ", "); return Manuscript.Leaf(.chapter, alone ? "" : s.title, (alone || under.isEmpty ? "" : under + "\n\n") + s.text)
        }
        b.language = "fr"; var h = Manuscript.Shape(); h.adopt("rapport"); h.trim = finish.trim; h.font = finish.font; h.size = finish.size; h.numbered = false; h.numbering = ""; h.captions = 0; h.toc = 0; h.heads = false; h.flow = alone || !finish.apart; h.ragged = false; h.notes = 0; h.ornament = "• • •"
        if !alone { h.heads = true; if finish.apart { b.form = .report; h.toc = 1; h.depth = 1 } }
        if ["poche", "roman", "a5"].contains(finish.trim) { h.margin = 16 }; b.shape = h
        if alone { b.sheet["affiliation"] = sheets[0].line }
        return Edition(title: alone ? sheets[0].title : name, author: alone ? sheets[0].author : "", book: b, media: media, loose: true)
    }

    // MARK: Les images

    static func convert(_ u: URL, _ f: Format, _ o: Finish) -> Data? {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }; let info = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] ?? [:], w = info[kCGImagePropertyPixelWidth] as? Int ?? 0, h = info[kCGImagePropertyPixelHeight] as? Int ?? 0, side = o.side > 0 ? min(o.side, max(w, h)) : max(w, h); guard side > 0 else { return nil }
        guard var i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side] as CFDictionary) else { return nil }
        // Le JPEG ignore la transparence : elle devient blanche plutôt que noire.
        if f == .jpeg, ![.none, .noneSkipFirst, .noneSkipLast].contains(i.alphaInfo), let g = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: 0, space: i.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
            let r = CGRect(x: 0, y: 0, width: i.width, height: i.height); g.setFillColor(CGColor(gray: 1, alpha: 1)); g.fill(r); g.draw(i, in: r); i = g.makeImage() ?? i
        }
        let type: UTType = switch f { case .jpeg: .jpeg; case .heic: .heic; case .tiff: .tiff; default: .png }, out = NSMutableData(); guard let t = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil) else { return nil }
        var p: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: o.quality]; if f == .tiff { p[kCGImagePropertyTIFFDictionary] = [kCGImagePropertyTIFFCompression: 5] }
        // Le lieu et l'appareil ne partent que si on le demande.
        if o.exif { for k in [kCGImagePropertyExifDictionary, kCGImagePropertyGPSDictionary, kCGImagePropertyIPTCDictionary] { p[k] = info[k] }; if var x = info[kCGImagePropertyTIFFDictionary] as? [CFString: Any] { x[kCGImagePropertyTIFFOrientation] = 1; if f == .tiff { x[kCGImagePropertyTIFFCompression] = 5 }; p[kCGImagePropertyTIFFDictionary] = x } }
        if let d = info[kCGImagePropertyDPIWidth] { p[kCGImagePropertyDPIWidth] = d; p[kCGImagePropertyDPIHeight] = info[kCGImagePropertyDPIHeight] ?? d }
        CGImageDestinationAddImage(t, i, p as CFDictionary); return CGImageDestinationFinalize(t) ? out as Data : nil
    }
    static func album(_ list: [URL], _ o: Finish) -> Data {
        let out = NSMutableData(); guard let c = CGDataConsumer(data: out), let g = CGContext(consumer: c, mediaBox: nil, nil) else { return Data() }; var n = 0
        for u in list {
            guard let d = convert(u, .jpeg, o), let s = CGImageSourceCreateWithData(d as CFData, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { continue }
            // Une page à la mesure de l'image, sur la largeur d'une feuille.
            let k = 842 / CGFloat(max(i.width, i.height)); var box = CGRect(x: 0, y: 0, width: CGFloat(i.width) * k, height: CGFloat(i.height) * k); g.beginPage(mediaBox: &box); g.draw(i, in: box); g.endPage(); n += 1
        }
        g.closePDF(); return n > 0 ? out as Data : Data()
    }

    // MARK: Les poser quelque part

    static func write(_ files: [File], in folder: URL) throws {
        let m = FileManager.default
        for f in files {
            let to = folder.appending(path: f.name); try m.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let d = f.data { try d.write(to: to, options: .atomic) } else if let u = f.from { if m.fileExists(atPath: to.path) { try m.removeItem(at: to) }; try m.copyItem(at: u, to: to) }
        }
    }
}
