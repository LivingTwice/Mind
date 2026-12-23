import Foundation

/// Un livre que l'on écrit : ses pages dans l'ordre, sa fiche, sa mise en page, et le chemin parcouru.
struct Manuscript: Codable, Equatable, Sendable {
    /// Un morceau du livre. Son rôle décide de sa place, de sa page et de son allure.
    struct Leaf: Codable, Equatable, Identifiable, Sendable {
        enum Role: String, Codable, CaseIterable, Sendable {
            case dedication, epigraph, foreword, part, chapter, interlude, afterword, thanks, about
            case abstract, foreign, abbreviations, introduction, conclusion, glossary, appendix
            var label: String {
                switch self {
                case .dedication: "Dédicace"; case .epigraph: "Épigraphe"; case .foreword: "Avant-propos"; case .part: "Partie"; case .chapter: "Chapitre"; case .interlude: "Interlude"; case .afterword: "Postface"; case .thanks: "Remerciements"; case .about: "À propos de l’auteur"
                case .abstract: "Résumé"; case .foreign: "Résumé en anglais"; case .abbreviations: "Abréviations"; case .introduction: "Introduction"; case .conclusion: "Conclusion"; case .glossary: "Glossaire"; case .appendix: "Annexe"
                }
            }
            /// Ce qui s'imprime en tête quand la page n'a pas d'autre titre.
            func printed(_ french: Bool) -> String {
                switch self {
                case .foreign: french ? "Abstract" : "Résumé"
                case .dedication, .epigraph, .introduction, .conclusion, .part, .interlude: label
                case .foreword: french ? label : "Preface"; case .chapter: french ? label : "Chapter"; case .afterword: french ? label : "Afterword"; case .thanks: french ? label : "Acknowledgments"; case .about: french ? label : "About the author"
                case .abstract: french ? label : "Abstract"; case .abbreviations: french ? "Liste des abréviations" : "Abbreviations"; case .glossary: french ? label : "Glossary"; case .appendix: french ? label : "Appendix"
                }
            }
            var symbol: String {
                switch self {
                case .dedication: "heart"; case .epigraph: "quote.opening"; case .foreword: "text.book.closed"; case .part: "rectangle.portrait.on.rectangle.portrait"; case .chapter: "doc.text"; case .interlude: "leaf"; case .afterword: "text.append"; case .thanks: "hands.clap"; case .about: "person.crop.rectangle"
                case .abstract: "text.alignleft"; case .foreign: "globe"; case .abbreviations: "textformat.abc"; case .introduction: "arrow.right.to.line"; case .conclusion: "flag.checkered"; case .glossary: "character.book.closed"; case .appendix: "paperclip"
                }
            }
            var prompt: String {
                switch self {
                case .dedication: "À qui ces pages s’adressent-elles ?"; case .epigraph: "Une phrase d’un autre, puis — son nom à la ligne."; case .part: "Quelques mots pour ouvrir la partie, ou rien."; case .about: "Quelques lignes sur toi."; case .thanks: "Merci à…"
                case .abstract: "L’objet, la méthode, les résultats, en une dizaine de lignes."; case .foreign: "The same summary, in English."; case .abbreviations: "Une par ligne : BnF : Bibliothèque nationale de France"; case .glossary: "Un terme par ligne : terme : sa définition"
                case .introduction: "La question, pourquoi elle se pose, comment tu vas y répondre."; case .conclusion: "Ce qui est établi, ce qui reste ouvert."; case .appendix: "Un entretien, un tableau, une source reproduite…"
                default: "Écris ici."
                }
            }
            /// Le corps du texte : ce qui se déplace, se coupe et se rattache librement.
            var body: Bool { self == .part || self == .chapter || self == .interlude }
            /// Une dédicace, une conclusion : une seule de chaque. Des chapitres et des annexes, autant qu'on veut.
            var many: Bool { body || self == .appendix }
            /// Un titre se lit en tête, sauf sur une dédicace ou une épigraphe.
            var titled: Bool { self != .dedication && self != .epigraph }
        }
        var id = UUID().uuidString, role = Role.chapter, title = "", text = "", notes = "", done = false
        /// Retirée du livre, gardée au fond du tiroir.
        var gone: Date?
        init(_ role: Role = .chapter, _ title: String = "", _ text: String = "") { self.role = role; self.title = title; self.text = text }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            func get<T: Decodable>(_ k: CodingKeys, _ f: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? f }
            id = get(.id, UUID().uuidString); role = get(.role, .chapter); title = get(.title, ""); text = get(.text, ""); notes = get(.notes, ""); done = get(.done, false); gone = try? c.decodeIfPresent(Date.self, forKey: .gone)
        }
        /// Les renvois et les citations de sources ne sont pas des mots de l'auteur.
        var words: Int { text.spoken }
    }
    /// L'allure du livre imprimé.
    struct Shape: Codable, Equatable, Sendable {
        var trim = "roman", style = "classique", font = "Hoefler Text", size = 11.0, lead = 1.34
        var drop = true, recto = true, heads = true, numbered = true, ragged = false, hyphens = true, airy = false
        /// Table des matières : 0 aucune, 1 au début, 2 à la fin, comme en France, 3 un sommaire au début et la table complète à la fin.
        var toc = 2
        var ornament = "⁂"
        /// Les marges en millimètres, zéro pour celles que Mind calcule, et ce que mange la reliure.
        var margin = 0.0, bind = 0.0
        /// Recto verso : pages en vis-à-vis, ouvertures à droite.
        var duplex = true
        /// Les titres numérotés : « » aucun, « decimal » 1.1.1, « lettres » I. A. 1. a). Et jusqu'où descend la table.
        var numbering = "", depth = 1
        /// Les légendes numérotées : 0 non, 1 à la suite, 2 par chapitre. Puis les listes que l'on en tire.
        var captions = 0, figures = false, tables = false
        /// Les notes : 0 en bas de page, 1 à la fin du chapitre, 2 à la fin de l'ouvrage. `running` les numérote à la suite.
        var notes = 0, running = false
        /// Les pages de seuil en chiffres romains.
        var roman = false
        /// Les sections s'enchaînent sans changer de page, sur une ou deux colonnes.
        var flow = false, columns = 1
        init() {}
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self); let z = Shape()
            func get<T: Decodable>(_ k: CodingKeys, _ f: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? f }
            trim = get(.trim, z.trim); style = get(.style, z.style); font = get(.font, z.font); size = get(.size, z.size); lead = get(.lead, z.lead); drop = get(.drop, true); recto = get(.recto, true); heads = get(.heads, true); numbered = get(.numbered, true); ragged = get(.ragged, false); hyphens = get(.hyphens, true); airy = get(.airy, false); toc = get(.toc, 2); ornament = get(.ornament, z.ornament)
            margin = get(.margin, 0); bind = get(.bind, 0); duplex = get(.duplex, true); numbering = get(.numbering, ""); depth = get(.depth, 1); captions = get(.captions, 0); figures = get(.figures, false); tables = get(.tables, false); notes = get(.notes, 0); running = get(.running, false); roman = get(.roman, false); flow = get(.flow, false); columns = get(.columns, 1)
        }
        /// Les formats du livre, en millimètres.
        static let trims: [(id: String, name: String, w: Double, h: Double)] = [("poche", "Poche", 108, 178), ("roman", "Roman", 135, 210), ("a5", "A5", 148, 210), ("grand", "Grand format", 155, 240), ("carre", "Carré", 210, 210), ("a4", "A4", 210, 297)]
        static let styles: [(id: String, name: String, why: String)] = [("classique", "Classique", "Titres centrés, lettrine, titres courants"), ("litteraire", "Littéraire", "Un chiffre, un titre en italique, du blanc"), ("moderne", "Moderne", "Grand chiffre fin, titres à gauche"), ("essai", "Essai", "Intertitres marqués, lecture claire"), ("poesie", "Poésie", "Vers libres, strophes, rien qui coupe"), ("academique", "Académique", "A4, marges de 2,5 cm, interligne 1,5, titres numérotés"), ("revue", "Revue", "Titre et résumé en tête, sections à la suite"), ("rapport", "Rapport", "Titres sans empattement, lecture rapide")]
        static let fonts = ["Hoefler Text", "Baskerville", "Palatino", "Iowan Old Style", "Charter", "Athelas", "Georgia", "Times New Roman", "Optima", "Avenir Next", "Helvetica Neue", "Arial"]
        static let ornaments = ["⁂", "❦", "✦", "• • •", "—", ""]
        /// Un style arrive avec ses habitudes. On peut les changer ensuite.
        mutating func adopt(_ s: String) {
            style = s; margin = 0; bind = 0; duplex = true; numbering = ""; running = false; flow = false; columns = 1
            switch s {
            case "academique": font = "Times New Roman"; size = 12; lead = 1.725; drop = false; recto = true; heads = true; ragged = false; airy = false; ornament = "• • •"; numbered = true; margin = 25; bind = 5; numbering = "decimal"; running = true
            case "revue": font = "Times New Roman"; size = 10.5; lead = 1.24; drop = false; recto = false; heads = true; ragged = false; airy = false; ornament = ""; numbered = true; margin = 22; duplex = false; numbering = "decimal"; running = true; flow = true
            case "rapport": font = "Charter"; size = 10.5; lead = 1.45; drop = false; recto = false; heads = true; ragged = true; airy = true; ornament = ""; numbered = true; margin = 25; duplex = false; numbering = "decimal"; running = true
            case "litteraire": font = "Baskerville"; size = 11.5; lead = 1.34; drop = false; recto = false; heads = false; ragged = false; airy = false; ornament = "❦"; numbered = true
            case "moderne": font = "Charter"; size = 10.5; lead = 1.42; drop = false; recto = true; heads = true; ragged = false; airy = false; ornament = "• • •"; numbered = true
            case "essai": font = "Iowan Old Style"; size = 10.5; lead = 1.4; drop = false; recto = true; heads = true; ragged = false; airy = false; ornament = "✦"; numbered = true; toc = 1
            case "poesie": font = "Palatino"; size = 11; lead = 1.5; drop = false; recto = false; heads = false; ragged = true; airy = false; ornament = "✦"; numbered = false
            default: font = "Hoefler Text"; size = 11; lead = 1.34; drop = true; recto = true; heads = true; ragged = false; airy = false; ornament = "⁂"; numbered = true
            }
        }
    }
    /// La couverture composée par Mind.
    struct Face: Codable, Equatable, Sendable {
        var layout = 0, palette = 0, motif = 0, type = 0, seed = 0
        /// Une image de la personne, sous le titre.
        var image = ""
        init() {}
        init(from d: Decoder) throws { let c = try d.container(keyedBy: CodingKeys.self); func get<T: Decodable>(_ k: CodingKeys, _ f: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? f }; layout = get(.layout, 0); palette = get(.palette, 0); motif = get(.motif, 0); type = get(.type, 0); seed = get(.seed, 0); image = get(.image, "") }
    }

    var leaves: [Leaf] = [], shape = Shape(), face: Face?
    var subtitle = "", publisher = "", isbn = "", rights = "", language = "fr", blurb = "", year = ""
    /// Les mots visés, ceux du jour, et le compte de chaque journée.
    var goal = 0, daily = 0, log: [String: Int] = [:]
    /// Livre, mémoire, thèse… et ce que sa page de titre demande.
    var form = Form.book, sheet: [String: String] = [:]
    /// La bibliothèque de l'ouvrage, la manière de citer, et si la bibliographie se classe par nature ou donne aussi ce qui n'est pas cité.
    var sources: [Source] = [], citing = Citer.Style.french, sorted = false, entire = false
    /// Où l'on s'est arrêté.
    var here = ""
    /// La note d'où vient l'ouvrage, telle qu'elle était : si rien ne s'écrit entre-temps, elle revient au signe près.
    struct Root: Codable, Equatable, Sendable { var title = "", text = "", mark = "", lead = ""; var headed: Bool { title.clean.isEmpty && text.split(separator: "\n").first?.hasPrefix("#") == true }; var airy: Bool { text.contains("\n\n") } }
    var root: Root?

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ f: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? f }
        leaves = get(.leaves, []); shape = get(.shape, Shape()); face = try? c.decodeIfPresent(Face.self, forKey: .face); subtitle = get(.subtitle, ""); publisher = get(.publisher, ""); isbn = get(.isbn, ""); rights = get(.rights, ""); language = get(.language, "fr"); blurb = get(.blurb, ""); year = get(.year, ""); goal = get(.goal, 0); daily = get(.daily, 0); log = get(.log, [:]); here = get(.here, "")
        form = get(.form, .book); sheet = get(.sheet, [:]); sources = get(.sources, []); citing = get(.citing, form.citing); sorted = get(.sorted, false); entire = get(.entire, false); root = try? c.decodeIfPresent(Root.self, forKey: .root)
    }
    /// Un livre neuf s'ouvre sur son premier chapitre.
    static func fresh() -> Manuscript { var m = Manuscript(); m.leaves = [Leaf(.chapter)]; m.here = m.leaves[0].id; return m }

    var live: [Leaf] { leaves.filter { $0.gone == nil } }
    var words: Int { live.reduce(0) { $0 + $1.words } }
    /// Tout le texte, pour la recherche.
    var whole: String { ([subtitle] + live.flatMap { [$0.title, $0.text.stripped] } + [blurb]).filter { !$0.isEmpty }.joined(separator: "\n") }
    /// Les images posées dans le texte, tiroir compris.
    var files: [String] { leaves.flatMap { $0.text.matches("\\(media:([^)/]+)\\)").map { $0[1] } } + (face.map { [$0.image] } ?? []).filter { !$0.isEmpty } }
    /// Le numéro d'un chapitre, compté sans les parties ni les pages de seuil.
    func number(_ id: String) -> Int? { var n = 0; for l in live where l.role == .chapter { n += 1; if l.id == id { return n } }; return nil }
    func part(_ id: String) -> Int? { var n = 0; for l in live where l.role == .part { n += 1; if l.id == id { return n } }; return nil }
    func leaf(_ id: String) -> Leaf? { leaves.first { $0.id == id && $0.gone == nil } }
    /// Le nom d'un morceau tel qu'on le montre.
    func name(_ l: Leaf) -> String { !l.title.clean.isEmpty ? l.title.clean : l.role == .chapter ? "\(form.unit()) \(number(l.id) ?? 1)" : l.role == .part ? Self.ordinal(part(l.id) ?? 1) + " partie" : l.role == .appendix ? "Annexe \(letter(l.id) ?? "")" : l.role.label }
    static func ordinal(_ n: Int) -> String { ["Première", "Deuxième", "Troisième", "Quatrième", "Cinquième", "Sixième", "Septième", "Huitième", "Neuvième", "Dixième"][safe: n - 1] ?? "\(n)e" }
    static func roman(_ n: Int) -> String { var n = n, s = ""; for (v, r) in [(1000, "M"), (900, "CM"), (500, "D"), (400, "CD"), (100, "C"), (90, "XC"), (50, "L"), (40, "XL"), (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")] { while n >= v { s += r; n -= v } }; return s }

    /// Pose un morceau à sa place : une dédicace en tête, des remerciements à la fin, un chapitre après celui que l'on écrit.
    @discardableResult mutating func add(_ role: Leaf.Role, _ title: String = "", _ text: String = "", after: String? = nil) -> String {
        let l = Leaf(role, title, text)
        if role.many, let a = after, let i = leaves.firstIndex(where: { $0.id == a }), form.rank(leaves[i].role) == form.rank(role) { leaves.insert(l, at: i + 1) }
        else { leaves.insert(l, at: leaves.lastIndex { form.rank($0.role) <= form.rank(role) }.map { $0 + 1 } ?? 0) }
        here = l.id; return l.id
    }
    /// Déplace un morceau devant un autre, ou tout à la fin. Les seuils restent aux seuils.
    mutating func move(_ id: String, before other: String?) {
        guard id != other, let i = leaves.firstIndex(where: { $0.id == id }) else { return }
        let l = leaves.remove(at: i), to = other.flatMap { o in leaves.firstIndex { $0.id == o } } ?? leaves.count
        let low = leaves.lastIndex { form.rank($0.role) < form.rank(l.role) }.map { $0 + 1 } ?? 0, high = leaves.firstIndex { form.rank($0.role) > form.rank(l.role) } ?? leaves.count
        leaves.insert(l, at: min(max(to, low), max(low, high)))
    }
    /// Coupe un chapitre en deux à l'endroit voulu. Si la suite commence par un titre, il nomme le nouveau chapitre.
    mutating func split(_ id: String, at: Int) -> String? {
        guard let i = leaves.firstIndex(where: { $0.id == id }) else { return nil }
        let ns = leaves[i].text as NSString, cut = min(max(0, at), ns.length)
        let head = ns.substring(to: cut), tail = ns.substring(from: cut).trimmingCharacters(in: .newlines); guard !tail.clean.isEmpty else { return nil }
        var n = Leaf(leaves[i].role == .part ? .chapter : leaves[i].role); let lines = tail.components(separatedBy: "\n")
        if let f = lines.first, Outline.Row(f).style == .heading { n.title = Outline.Row(f).text.stripped.clean; n.text = lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .newlines) } else { n.text = tail }
        leaves[i].text = head.trimmingCharacters(in: .newlines); leaves.insert(n, at: i + 1); here = n.id; return n.id
    }
    /// Rattache un chapitre à celui qui le précède.
    mutating func merge(_ id: String) -> String? {
        guard let l = live.firstIndex(where: { $0.id == id }), l > 0, case let prev = live[l - 1], prev.role.body, let i = leaves.firstIndex(where: { $0.id == prev.id }), let j = leaves.firstIndex(where: { $0.id == id }) else { return nil }
        let head = leaves[j].title.clean.isEmpty ? "" : "## \(leaves[j].title.clean)\n"
        leaves[i].text = [leaves[i].text, head + leaves[j].text].filter { !$0.clean.isEmpty }.joined(separator: "\n"); leaves[i].notes = [leaves[i].notes, leaves[j].notes].filter { !$0.clean.isEmpty }.joined(separator: "\n"); leaves.remove(at: j); here = prev.id; return prev.id
    }
    /// Un texte écrit ailleurs, rangé en livre : son titre, ses parties, ses chapitres.
    static func parse(_ text: String) -> (title: String, leaves: [Leaf]) {
        let lines = tidy(text).components(separatedBy: "\n")
        func level(_ l: String) -> Int { let r = Outline.Row(l); return r.style == .heading ? r.marker.filter { $0 == "#" }.count : 0 }
        var heads = lines.indices.compactMap { i -> (at: Int, level: Int, name: String)? in let n = level(lines[i]); return n > 0 ? (i, n, Outline.Row(lines[i]).text.stripped.clean) : nil }
        var from = 0, title = ""
        // Un grand titre seul de son rang, posé en tête sans rien dessous, est celui du livre.
        if heads.count > 1, let f = heads.first, lines[..<f.at].allSatisfy(\.clean.isEmpty), lines[(f.at + 1)..<heads[1].at].allSatisfy(\.clean.isEmpty), kin(f.name).role == .chapter,
           f.level < (heads.dropFirst().map(\.level).min() ?? 9) || !heads.dropFirst().filter({ $0.level == f.level }).isEmpty && heads.dropFirst().filter({ $0.level == f.level }).allSatisfy({ kin($0.name).role != .chapter || !kin($0.name).plain }) { title = f.name; from = f.at + 1; heads.removeFirst() }
        guard let top = heads.map(\.level).min() else { let s = lines[from...].joined(separator: "\n").trimmingCharacters(in: .newlines); return (title, s.clean.isEmpty ? [] : [Leaf(.chapter, "", s)]) }
        /// Un titre qui n'ouvre que sur d'autres titres tient lieu de partie.
        func hollow(_ k: Int) -> Bool { heads.indices.contains(k + 1) && heads[k + 1].level > heads[k].level && lines[(heads[k].at + 1)..<heads[k + 1].at].allSatisfy(\.clean.isEmpty) }
        let firsts = heads.indices.filter { heads[$0].level == top }, parts = firsts.filter { kin(heads[$0].name).role == .part || hollow($0) }
        let split = !parts.isEmpty && parts.count * 2 >= firsts.filter { ![.foreword, .afterword, .thanks, .dedication, .epigraph, .about, .interlude].contains(kin(heads[$0].name).role) }.count
        let rank = split ? heads.map(\.level).filter { $0 > top }.min() ?? top : top
        var out: [Leaf] = [], now = Leaf(.chapter)
        func close() { now.text = now.text.trimmingCharacters(in: .newlines); if !now.text.clean.isEmpty || !now.title.isEmpty || now.role != .chapter { out.append(now) } }
        var k = 0
        for i in from..<lines.count {
            if k < heads.count, heads[k].at == i {
                let h = heads[k]; defer { k += 1 }
                if h.level <= rank { close(); let n = kin(h.name); now = Leaf(split && h.level == top && n.role == .chapter && hollow(k) ? .part : n.role, n.title); continue }
            }
            now.text += lines[i] + "\n"
        }
        close(); return (title, out)
    }
    static func chapters(_ text: String) -> [Leaf] { parse(text).leaves }
    /// Ce qu'un titre annonce, débarrassé de son numéro. `plain` : rien ne dit qu'il est un chapitre.
    private static func kin(_ s: String) -> (role: Leaf.Role, title: String, plain: Bool) {
        let f = s.folded, n = "([0-9]+|[ivxlc]+|premiere?|deuxieme|seconde?|troisieme|quatrieme|cinquieme|sixieme|septieme|huitieme|un|deux|trois|quatre|cinq|six|sept|huit|neuf|dix)"
        func rest(_ pattern: String) -> String { s.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive, .diacriticInsensitive]).clean }
        let tail = "\\s*[:.–—-]?\\s*"
        if !f.matches("^(partie|part|livre|book) \(n)\\b").isEmpty { return (.part, rest("^(partie|part|livre|book)\\s+[^\\s:.–—-]+" + tail), false) }
        if !f.matches("^\(n)e? (partie|livre)\\b").isEmpty { return (.part, rest("^[^\\s]+\\s+(partie|livre)" + tail), false) }
        if !f.matches("^(chapitre|chapter|section|poeme) \(n)\\b").isEmpty { return (.chapter, rest("^(chapitre|chapter|section|poeme)\\s+[^\\s:.–—-]+" + tail), false) }
        if !f.matches("^([0-9]{1,3}|[ivxl]{1,6})[.):]? *$").isEmpty { return (.chapter, "", false) }
        if !f.matches("^(prologue|epilogue|interlude|intermede)\\b").isEmpty { return (.interlude, s, false) }
        if !f.matches("^(preface|avant-propos|avant propos|foreword)\\b").isEmpty { return (.foreword, f.matches("^(preface|avant-propos|avant propos|foreword)$").isEmpty ? s : "", false) }
        if !f.matches("^(postface|afterword)$").isEmpty { return (.afterword, "", false) }
        if !f.matches("^(remerciements?|acknowledg)").isEmpty { return (.thanks, "", false) }
        if !f.matches("^(dedicace)$").isEmpty { return (.dedication, "", false) }
        if !f.matches("^(epigraphe|exergue)$").isEmpty { return (.epigraph, "", false) }
        if !f.matches("^(a propos de l.auteur|l.auteur|l.autrice|about the author)").isEmpty { return (.about, "", false) }
        return (.chapter, s, true)
    }
    /// Des lignes telles qu'on les écrit ici : un paragraphe par ligne, sans blancs de machine. Les vers gardent leurs strophes.
    static func tidy(_ text: String) -> String {
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: "\u{2028}", with: "\n").components(separatedBy: "\n").map { $0.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) }
        var fence = false, plain = lines.map { l -> Bool in if l.hasPrefix("```") { fence.toggle(); return false }; return !fence && !l.isEmpty && Outline.Row(l).style == .paragraph && !l.hasPrefix("|") && !l.hasPrefix("![") && l != "---" && l != "***" }
        let next = lines.indices.dropLast().filter { plain[$0] && plain[$0 + 1] }, paired = next.count, apart = lines.indices.dropLast(2).filter { plain[$0] && lines[$0 + 1].isEmpty && plain[$0 + 2] }.count
        // Une page coupée à la largeur d'une machine à écrire : ses lignes se recollent.
        if paired > 0, apart > 0 || paired > 6 {
            let long = next.map { lines[$0].count }.sorted(), mid = long[long.count / 2]
            if (56...110).contains(mid), long.last! < 125 {
                var out: [String] = [], was = false
                for (i, l) in lines.enumerated() { if was, plain[i], var p = out.popLast() { if p.hasSuffix("-"), l.first?.isLowercase == true { p.removeLast(); out.append(p + l) } else { out.append(p + " " + l.clean) } } else { out.append(l) }; was = plain[i] }
                lines = out; fence = false; plain = lines.map { l in if l.hasPrefix("```") { fence.toggle(); return false }; return !fence && !l.isEmpty && Outline.Row(l).style == .paragraph && !l.hasPrefix("|") }
            } else { return lines.joined(separator: "\n") }
        }
        // Plus d'une ligne vide entre deux paragraphes, quand les autres n'en ont qu'une : on change de scène.
        var out: [String] = [], blanks = 0, single = 0, wide = 0; fence = false
        for (i, l) in lines.enumerated() { if l.isEmpty { blanks += 1 } else { if blanks == 1 { single += 1 } else if blanks > 1, plain[i] { wide += 1 }; blanks = 0 } }
        let scenes = wide > 0 && wide * 3 < single; blanks = 0; var last = -1
        for (i, l) in lines.enumerated() {
            if l.hasPrefix("```") { fence.toggle() }
            if l.isEmpty, !fence { blanks += 1; continue }
            if scenes, blanks > 1, last >= 0, plain[last], plain[i] { out.append("---") }
            blanks = 0; last = i; out.append(l)
        }
        return out.joined(separator: "\n")
    }
    static func day(_ d: Date = Date()) -> String { let c = Calendar.current.dateComponents([.year, .month, .day], from: d); return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!) }
    var today: Int { log[Self.day()] ?? 0 }
    /// Les jours d'affilée où quelque chose s'est écrit.
    func streak(_ now: Date = Date()) -> Int {
        var n = 0, d = now; if (log[Self.day(d)] ?? 0) <= 0 { d = Calendar.current.date(byAdding: .day, value: -1, to: d)! }
        while (log[Self.day(d)] ?? 0) > 0 { n += 1; d = Calendar.current.date(byAdding: .day, value: -1, to: d)! }
        return n
    }
}

extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }

extension String {
    /// Le nombre de mots, sans les appels de sources ni les renvois.
    var spoken: Int { (contains("[@") || contains("[#") ? replacingOccurrences(of: "\\[[^\\[\\]\\n]*(@|#(fig|tab|sec|chap):)[^\\[\\]\\n]*\\](?!\\()", with: "", options: .regularExpression) : self).tally }
}
