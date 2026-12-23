import Foundation

/// Tout ce sous quoi une carte peut sortir de Mind.
enum Format: String, CaseIterable, Identifiable, Codable, Sendable {
    case pdf, printing, word, epub, page, markdown, latex, rtf, text, poster
    case original, png, jpeg, heic, tiff, album
    case ase, clr, css, tokens, svg, gpl
    case code, gpx, kml, vcard, geojson, webloc, shortcut
    case bib, ris, csv, json, bookmarks

    enum Group: String, CaseIterable { case file = "Fichier d’origine", document = "Document", image = "Image", colour = "Couleurs", code = "Code", place = "Lieu", link = "Lien", source = "Références", data = "Données" }
    var id: String { rawValue }
    var group: Group {
        switch self {
        case .original: .file; case .pdf, .printing, .word, .epub, .page, .markdown, .latex, .rtf, .text: .document; case .poster, .png, .jpeg, .heic, .tiff, .album: .image; case .ase, .clr, .css, .tokens, .svg, .gpl: .colour
        case .code: .code; case .gpx, .kml, .vcard, .geojson: .place; case .webloc, .shortcut: .link; case .bib, .ris: .source; case .csv, .json, .bookmarks: .data
        }
    }
    var name: String {
        switch self {
        case .pdf: "PDF"; case .printing: "PDF pour l’imprimeur"; case .word: "Word"; case .epub: "EPUB"; case .page: "Page web"; case .markdown: "Markdown"; case .latex: "LaTeX"; case .rtf: "Texte enrichi"; case .text: "Texte brut"; case .poster: "Citation en image"
        case .original: "Tel quel"; case .png: "PNG"; case .jpeg: "JPEG"; case .heic: "HEIC"; case .tiff: "TIFF"; case .album: "PDF d’images"
        case .ase: "Adobe"; case .clr: "Palette du Mac"; case .css: "CSS"; case .tokens: "JSON"; case .svg: "SVG"; case .gpl: "GIMP, Inkscape"
        case .code: "Fichier source"; case .gpx: "GPX"; case .kml: "KML"; case .vcard: "Contact"; case .geojson: "GeoJSON"; case .webloc: "Raccourci du Mac"; case .shortcut: "Raccourci Windows"
        case .bib: "BibTeX"; case .ris: "RIS"; case .csv: "Tableau CSV"; case .json: "JSON"; case .bookmarks: "Favoris"
        }
    }
    var why: String {
        switch self {
        case .pdf: "Composé et prêt à lire ou à envoyer"; case .printing: "L’intérieur seul, au format choisi"; case .word: "Styles et notes natifs, à reprendre ou à annoter"; case .epub: "Pour les liseuses et Apple Books"; case .page: "Un seul fichier, qui s’ouvre partout"; case .markdown: "Pour Obsidian, Notion, iA Writer"; case .latex: "Texte, bibliographie et images, pour Overleaf"; case .rtf: "Pour TextEdit, Pages et les vieux logiciels, sans les images"; case .text: "Les mots, et rien d’autre"; case .poster: "Une image à partager, aux couleurs de ton choix"
        case .original: "Le fichier exact que tu as gardé"; case .png: "Sans perte, transparence gardée"; case .jpeg: "Léger, lisible partout"; case .heic: "Plus léger encore, pour les appareils Apple"; case .tiff: "Pour l’impression et la retouche"; case .album: "Une image par page"
        case .ase: "Photoshop, Illustrator, InDesign, Affinity"; case .clr: "Le sélecteur de couleurs de macOS"; case .css: "Des variables à coller dans un site"; case .tokens: "Des jetons de design, pour Figma ou du code"; case .svg: "Des pastilles vectorielles"; case .gpl: "Aussi pour Krita et Aseprite"
        case .code: "Avec la bonne extension"; case .gpx: "Pour un GPS ou une app de randonnée"; case .kml: "Google Earth et Google Maps"; case .vcard: "Une fiche pour Contacts, avec l’adresse"; case .geojson: "Pour une carte ou un logiciel de cartographie"; case .webloc: "Un double clic ouvre la page"; case .shortcut: "S’ouvre aussi sur Mac"
        case .bib: "LaTeX, Zotero, JabRef"; case .ris: "Zotero, Mendeley, EndNote"; case .csv: "Une ligne par carte, pour Numbers ou Excel"; case .json: "Toutes les données, pour un script"; case .bookmarks: "À importer dans un navigateur"
        }
    }
    var symbol: String {
        switch self {
        case .pdf: "doc.richtext"; case .printing: "printer"; case .word: "doc.text"; case .epub: "book.closed"; case .page: "globe"; case .markdown: "number"; case .latex: "function"; case .rtf: "textformat"; case .text: "text.alignleft"; case .poster: "quote.opening"
        case .original: "doc"; case .png, .jpeg, .heic, .tiff: "photo"; case .album: "photo.on.rectangle"; case .ase, .clr, .gpl: "swatchpalette"; case .css, .tokens: "curlybraces"; case .svg: "square.on.circle"
        case .code: "chevron.left.forwardslash.chevron.right"; case .gpx: "point.bottomleft.forward.to.point.topright.scurvepath"; case .kml: "globe.europe.africa"; case .vcard: "person.crop.rectangle"; case .geojson: "map"; case .webloc, .shortcut: "link"
        case .bib, .ris: "books.vertical"; case .csv: "tablecells"; case .json: "curlybraces"; case .bookmarks: "bookmark"
        }
    }
    var ext: String {
        switch self { case .pdf, .printing, .album: "pdf"; case .word: "docx"; case .page, .bookmarks: "html"; case .markdown: "md"; case .latex: "zip"; case .text: "txt"; case .poster, .png: "png"; case .jpeg: "jpg"; case .tokens: "json"; case .vcard: "vcf"; case .shortcut: "url"; case .original, .code: ""; default: rawValue }
    }
    /// Ce qui peut se coller ailleurs, plutôt que de s'enregistrer.
    var copies: Bool { [.markdown, .text, .rtf, .css, .tokens, .svg, .gpl, .code, .bib, .ris, .csv, .json, .geojson, .png, .jpeg, .poster].contains(self) }
    /// Plusieurs cartes tiennent dans un seul de ces fichiers.
    var gathers: Bool { [.pdf, .word, .epub, .page, .markdown, .rtf, .text, .album, .gpx, .kml, .vcard, .geojson, .bib, .ris, .csv, .json, .bookmarks].contains(self) }
    /// Une bibliothèque de données n'a de sens que rassemblée.
    var whole: Bool { [.csv, .json, .bookmarks, .bib, .ris, .gpx, .kml, .geojson].contains(self) }
}

/// Ce que l'on choisit avant d'exporter. Mind s'en souvient.
struct Finish: Codable, Equatable, Sendable {
    /// Un seul fichier, ou un par carte. Chacune sur sa page, ou à la suite.
    var one = true, apart = false
    var trim = "a4", font = "Charter", size = 11.0
    var link = true, memo = true, marks = true, tags = false, date = false, cover = true
    /// Le côté le plus long, 0 pour la taille d'origine.
    var side = 0, quality = 0.88, exif = false, cut = false
    var crop = false, comma = false
    /// La citation en image : ses proportions, son fond, son caractère.
    var ratio = 0, ground = 0, serif = true
    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self), z = Finish(); func get<T: Decodable>(_ k: CodingKeys, _ v: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? v }
        one = get(.one, z.one); apart = get(.apart, z.apart); trim = get(.trim, z.trim); font = get(.font, z.font); size = get(.size, z.size); link = get(.link, z.link); memo = get(.memo, z.memo); marks = get(.marks, z.marks); tags = get(.tags, z.tags); date = get(.date, z.date); cover = get(.cover, z.cover)
        side = get(.side, z.side); quality = get(.quality, z.quality); exif = get(.exif, z.exif); cut = get(.cut, z.cut); crop = get(.crop, z.crop); comma = get(.comma, z.comma); ratio = get(.ratio, z.ratio); ground = get(.ground, z.ground); serif = get(.serif, z.serif)
    }
}
