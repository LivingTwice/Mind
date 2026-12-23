import Foundation

struct Card: Codable, Identifiable, Equatable, Hashable {
    enum Phase: String, Codable { case fresh, ready, failed }

    var id = UUID().uuidString
    var created = Date()
    var touched = Date()
    var kind: Kind = .note
    var title = ""
    /// Vrai quand la personne a choisi ce titre : Mind n'y touche plus.
    var named = false
    /// Note en Markdown, texte de la citation, description d'une page.
    var text = ""
    var url = ""
    var author = ""
    var tldr = ""
    var memo = ""
    var tags: [String] = []
    var mindTags: [String] = []
    var objects: [String] = []
    var colors: [String] = []
    /// Fichier d'origine puis visuel affiché, dans le dossier Media.
    var media = ""
    var cover = ""
    var cutout = ""
    var gallery: [String] = []
    var aspect = 1.0
    /// Détails propres à la nature de la carte : prix, durée, éditeur…
    var facts: [String: String] = [:]
    var lists: [String: [String]] = [:]
    var links: [String] = []
    var pinned: Double?
    var done = false
    var wanted = false
    var hidden = false
    var example = false
    var phase: Phase = .fresh
    var deleted: Date?
    /// Variante choisie pour la couverture dessinée.
    var look = 0
    /// Position de lecture, entre 0 et 1.
    var progress = 0.0

    init() {}
    init(_ kind: Kind, _ title: String = "") { self.kind = kind; self.title = title }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback }
        id = try c.decode(String.self, forKey: .id)
        created = get(.created, Date()); touched = get(.touched, created)
        kind = get(.kind, .note); title = get(.title, ""); text = get(.text, ""); url = get(.url, "")
        author = get(.author, ""); tldr = get(.tldr, ""); memo = get(.memo, "")
        tags = get(.tags, []); mindTags = get(.mindTags, []); objects = get(.objects, []); colors = get(.colors, [])
        media = get(.media, ""); cover = get(.cover, ""); cutout = get(.cutout, ""); gallery = get(.gallery, [])
        aspect = get(.aspect, 1); facts = get(.facts, [:]); lists = get(.lists, [:]); links = get(.links, [])
        pinned = try? c.decodeIfPresent(Double.self, forKey: .pinned)
        done = get(.done, false); wanted = get(.wanted, false); hidden = get(.hidden, false); example = get(.example, false)
        phase = get(.phase, .ready); deleted = try? c.decodeIfPresent(Date.self, forKey: .deleted)
        named = get(.named, false); look = get(.look, 0); progress = get(.progress, 0)
    }

    /// Titre affiché. Une note sans titre prend son premier intertitre, sinon sa première ligne.
    var name: String {
        let own = title.clean
        if !own.isEmpty { return own }
        if kind == .palette { return "Palette" }
        if kind == .quote, !author.isEmpty { return author }
        let lines = text.split(separator: "\n").map { String($0).clean }.filter { !$0.isEmpty }
        let line = lines.first { $0.hasPrefix("# ") } ?? lines.first ?? ""
        let bare = line.stripped
        if bare.isEmpty { return domain.isEmpty ? kind.label : domain }
        return String(bare.prefix(80))
    }
    /// Où mène la carte : l'adresse choisie par la personne, sinon celle d'où elle vient.
    var way: String { let own = facts["lien"] ?? ""; return own.isEmpty ? url : own }
    var domain: String { Self.site(way) }
    /// La couverture choisie à la main, tant que c'est elle qui est portée.
    var dressed: String? { !cover.isEmpty && lists["dressed"]?.first == cover ? cover : nil }
    /// Le site d'où vient la carte, même si elle mène ailleurs.
    var origin: String { Self.site(url) }
    private static func site(_ address: String) -> String {
        guard let host = URL(string: address)?.host() else { return "" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
    var allTags: [String] {
        var seen = Set<String>()
        return (tags + mindTags).filter { seen.insert($0.folded).inserted }
    }
    /// Vrai quand Mind a de quoi lire : un article, ou un livre dont on possède le fichier.
    var isReadable: Bool { kind == .article || kind == .site && facts["Pages gardées"] != nil || [.pdf, .book].contains(kind) && !media.isEmpty }
    var picture: String { cutout.isEmpty ? cover : cutout }
    var files: [String] { ([media, cover, cutout] + gallery + (kind == .note ? text.matches("\\(media:([^)/]+)\\)").map { $0[1] } : [])).filter { !$0.isEmpty && !$0.hasPrefix("sample:") } }
    var tasks: (done: Int, total: Int) { let a = Self.tasks(in: text), b = Self.tasks(in: memo); return (a.done + b.done, a.total + b.total) }
    static func tasks(in s: String) -> (done: Int, total: Int) {
        var done = 0, total = 0
        for line in s.split(separator: "\n") {
            let l = line.drop { $0 == " " || $0 == "\t" }
            if l.hasPrefix("- [ ] ") { total += 1 } else if l.hasPrefix("- [x] ") || l.hasPrefix("- [X] ") { total += 1; done += 1 }
        }
        return (done, total)
    }
    /// Tout ce que la recherche plein texte connaît d'une carte. Tant que rien n'y change, son index reste valable.
    var words: [String] {
        var out: [String] = [title, text, url, author, tldr, memo, kind.rawValue]
        out += tags; out.append("·"); out += mindTags; out += objects
        for k in facts.keys.sorted() { out.append(facts[k]!) }
        for k in lists.keys.sorted() where !["nope", "previews", "full", "hint", "dressed"].contains(k) { out += lists[k]! }
        return out
    }
    /// Un album contient plusieurs morceaux, un single un seul : c'est leur nombre qui décide, pas le mot du magasin.
    mutating func settle() {
        let named = lists["tracks"]?.count ?? 0
        guard kind == .album, (named > 0 ? named : Int(facts["Titres"] ?? "") ?? 0) == 1 else { return }
        kind = .song; facts["Titres"] = nil
        if (facts["preview"] ?? "").isEmpty { facts["preview"] = lists["previews"]?.first }
        if (facts["Durée"] ?? "").isEmpty { facts["Durée"] = lists["lengths"]?.first }
        for k in ["tracks", "lengths", "previews"] { lists[k] = nil }
    }
    var seed: UInt64 { (title + id).stableHash }
    var link: String { "mind://card/\(id)" }
}

struct Space: Codable, Identifiable, Equatable, Hashable {
    var id = UUID().uuidString
    var name = ""
    var color = "#F2643A"
    /// Règle de tri automatique, vide pour un espace composé à la main.
    var rule = ""
    var members: [String] = []
    var excluded: [String] = []
    var created = Date()

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback }
        id = try c.decode(String.self, forKey: .id); name = try c.decode(String.self, forKey: .name)
        color = get(.color, "#F2643A"); rule = get(.rule, ""); members = get(.members, []); excluded = get(.excluded, []); created = get(.created, Date())
    }
}

/// Corps volumineux conservé à part : article, texte reconnu, texte d'un PDF.
struct Corpus: Codable, Equatable {
    var blocks: [Block] = []
    var ocr = ""
    var plain = ""
    /// Passages surlignés dans le lecteur.
    var marks: [String] = []
    /// Le livre que l'on écrit, quand la carte en est un.
    var book: Manuscript?
    var isEmpty: Bool { blocks.isEmpty && ocr.isEmpty && plain.isEmpty && marks.isEmpty && book == nil }
    /// Les images que ce corps emporte avec lui.
    var files: [String] { blocks.map(\.file).filter { !$0.isEmpty } + (book?.files ?? []) }
    var text: String { if let book { return book.whole }; return plain.isEmpty ? blocks.map(\.text).joined(separator: "\n") : plain }
    /// Le début du texte, sans recomposer le reste.
    func opening(_ n: Int) -> String {
        if let book { return String(book.whole.prefix(n)) }
        if !plain.isEmpty { return String(plain.prefix(n)) }
        var out = ""
        for b in blocks where !b.text.isEmpty { out += (out.isEmpty ? "" : "\n") + b.text; if out.utf8.count > n { break } }
        return out
    }
}

struct Block: Codable, Equatable {
    enum Form: String, Codable { case paragraph, heading, quote, bullet, number, code, image }
    var form: Form = .paragraph
    var text = ""
    var file = ""
    /// Ce qui habille le texte. Absent des textes gardés avant que Mind sache les lire ainsi.
    var spans: [Span]?
    /// Rang d'un intertitre, retrait d'une liste, ou nombre de colonnes d'une rangée de tableau, en négatif.
    var level: Int?
    /// Un habit : b gras, i italique, c code, u exposant, d indice, m surligné, ou l'adresse où mène un lien. Positions en UTF-16.
    struct Span: Codable, Equatable { var at: Int, n: Int, s: String }
}
