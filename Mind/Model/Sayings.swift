import Foundation
import NaturalLanguage

/// Qui parle. Le numéro de Wikidata distingue les homonymes et mène à la bonne page de chaque site.
struct Voice: Codable, Hashable, Sendable {
    var name: String, label = "", about = "", id = "", quote = "", english = "", library = "", babelio = "", died = 0
    /// Chaque site a sa façon de l'écrire : « Fernando Pessoa », « Fernando Nogueira Pessoa ».
    var names: [String] { [name, label, quote, library.components(separatedBy: ":").last ?? ""].filter { !$0.isEmpty } }
    func signs(_ s: String, whole: Bool) -> Bool { names.contains { Self.signs(s, $0, whole) } }
    /// « Alexandre Dumas » n'est pas « Alexandre Dumas fils ».
    private static func signs(_ s: String, _ name: String, _ whole: Bool) -> Bool {
        let have = Set(s.folded.words), mine = name.folded.words.filter { !["de", "du", "la", "le", "von", "van", "d"].contains($0) }
        guard let last = mine.last(where: { !["fils", "pere"].contains($0) }), have.contains("fils") == mine.contains("fils") else { return false }
        return whole ? Set(mine).subtracting(["pere"]).isSubset(of: have) : have.contains(last)
    }
}

/// Une phrase, qui l'a dite, où la retrouver, et ce qui le prouve.
struct Saying: Identifiable, Equatable, Codable, Sendable {
    /// De la moins sûre à la plus sûre.
    enum Proof: Int, Codable, Comparable, Sendable {
        case wrong, told, cited, sourced, read
        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }
    var text: String, author: String, work = "", year = "", spot = "", note = "", page = "", lang = "fr"
    var proof = Proof.cited, sources: [String] = []
    /// Où on l'a relevée, chaque fois une seule fois : la plus citée passe devant.
    var seen: Set<String> = []
    var times: Int { max(1, seen.count) }
    /// Quelqu'un l'a choisie, ce n'est pas seulement une phrase du texte.
    var picked: Bool { sources != ["Wikisource"] }
    /// Les autres tournures de la même phrase : un mot qui n'est que dans l'une d'elles la retrouve aussi.
    var forms: [String] = []
    var words: [Wording.Word] = [], formWords: [[Wording.Word]] = []
    var id: String { text }
    private enum CodingKeys: String, CodingKey { case text, author, work, year, spot, note, page, lang, proof, sources, seen, forms }
    /// « Noces, 1938, p. 24 ».
    var place: String { [work, year, spot].filter { !$0.isEmpty }.joined(separator: ", ") }
    /// Un texte lu, une référence précise, ou deux sources qui ne se copient pas.
    var sure: Bool { proof >= .sourced || proof == .cited && sources.count > 1 }
    var why: String {
        let two = sources.count > 1 ? sources.dropLast().joined(separator: ", ") + " et " + sources.last! : sources.first ?? ""
        switch proof {
        case .read: return "Lue dans le texte de l’œuvre, sur Wikisource"
        case .sourced: return sources.count > 1 ? "Référence précise, confirmée par \(two)" : "Référence précise sur \(two)"
        case .cited: return sources.count > 1 ? "Donnée à la fois par \(two)" : (times > 1 ? "Relevée \(times) fois" : "Relevée par un lecteur") + " sur \(two)"
        case .told: return note.isEmpty ? "Sans source précise" : note.prefix(1).uppercased() + note.dropFirst()
        case .wrong: return "Attribuée à tort, selon Wikiquote"
        }
    }
    /// Lue une fois pour toutes, prête à être cherchée.
    var ready: Saying { var s = self; if s.words.isEmpty { s.words = Wording.read(text, lang) }; if s.formWords.count != forms.count { s.formWords = forms.map { Wording.read($0, lang) } }; return s }
    /// La phrase, dans la tournure qui porte ces mots, et leur place.
    func hit(_ ask: Wording.Ask, _ reach: Wording.Reach) -> (saying: Saying, marks: [Range<String.Index>])? {
        if let m = ask.hits(words, reach) { return (self, m) }
        for (i, w) in formWords.enumerated() { if let m = ask.hits(w, reach) { var s = self; s.text = forms[i]; s.words = w; s.forms = [text] + forms.filter { $0 != forms[i] }; s.formWords = []; return (s.ready, m) } }
        return nil
    }
    var key: String { text.folded.replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "æ", with: "ae").words.joined(separator: " ") }
}

/// Lire les pages : la phrase, l'œuvre, l'année, et surtout qui parle vraiment.
enum Sayings {
    // MARK: Wikiquote

    /// `own` : la page de l'auteur lui-même. Ailleurs, la référence doit porter son nom en entier.
    static func wikiquote(_ html: String, _ v: Voice, own: Bool, link: String) -> [Saying] {
        guard let page = tree(html), let nodes = try? page.nodes(forXPath: "//h2 | //h3 | //div[@class='citation'] | //div[@class='ref'] | //span[@class='precisions']") else { return [] }
        // La page doit vivre jusqu'au bout : sans elle, une référence ne retrouve plus son titre.
        defer { withExtendedLifetime(page) {} }
        var out: [Saying] = [], open: Saying?, part = "", sub = ""
        for n in nodes {
            let said = say(n)
            switch (n as? XMLElement)?.attribute(forName: "class")?.stringValue ?? "" {
            case "citation": open = said.count < 8 || own && (others(part, v) || others(sub, v)) ? nil : Saying(text: unquoted(said), author: v.name, page: link, proof: denied(part + " " + sub) ? .wrong : part.contains("attribu") || part.contains("rapporte") || sub.contains("attribu") ? .told : .sourced, sources: ["Wikiquote"], seen: [link])
            case "precisions": if open != nil { open?.note = said }
            case "ref":
                guard var s = open else { continue }
                open = nil
                let r = reference(n, v)
                if !own { guard v.signs(r.who, whole: true) else { continue } }
                else if !r.who.isEmpty, !v.signs(r.who, whole: false), named(r.who) { if s.proof > .told { s.proof = .told }; s.note = "rapportée par \(r.who)" }
                (s.work, s.year, s.spot) = (r.work, r.year, r.spot)
                if s.work.isEmpty, s.proof == .sourced { s.proof = .told }
                out.append(s)
            default:
                let head = (said.components(separatedBy: "[").first ?? said).folded.clean
                if n.name == "h2" { part = head; sub = "" } else { sub = head }
                open = nil
            }
        }
        return out
    }
    /// « Citations sur Voltaire », « Citations le concernant » : d'autres parlent de lui. « Sur l'amour » : c'est bien lui.
    private static func others(_ head: String, _ v: Voice) -> Bool {
        if head.range(of: "concernant|a son (sujet|propos)|hommage|\\b(sur|propos de|vue? par) (lui|elle|l'auteur)", options: .regularExpression) != nil { return true }
        guard let r = head.range(of: "\\b(sur|a propos d[eu']|au sujet d[eu'])\\b", options: .regularExpression) else { return false }
        return v.signs(String(head[r.upperBound...]), whole: false)
    }
    private static func denied(_ head: String) -> Bool { head.range(of: "apocryph|a tort|fausse|erron|misattribut", options: .regularExpression) != nil }
    /// « Marguerite Yourcenar » : un nom de personne, pas un bout de référence.
    private static func named(_ s: String) -> Bool { s.range(of: "^\\p{Lu}[\\p{L}'’.-]+( (de|du|des|la|le|von|van|et|d['’]?|\\p{Lu}[\\p{L}'’.-]*))+", options: .regularExpression) != nil }

    /// « Zadig » (1747), dans Œuvres complètes, Voltaire, éd. Sanson, 1792, p. 27 : l'œuvre n'est pas le recueil, et l'année n'est pas celle de l'édition.
    static func reference(_ n: XMLNode, _ v: Voice) -> (work: String, year: String, spot: String, who: String) {
        let all = say(n).replacingOccurrences(of: "\\(\\s*ISBN[^)]*\\)", with: "", options: .regularExpression)
        let book = (try? n.nodes(forXPath: ".//i | .//em | .//cite"))?.first.map(say)?.clean ?? "", piece = all.first("^(?:\\([^)]{1,4}\\)\\s*)?«\\s*(.+?)\\s*»") ?? ""
        var rest = all, lead = ""
        if !piece.isEmpty, let r = all.range(of: "»") { rest = String(all[r.upperBound...]) }
        else if !book.isEmpty, let r = all.range(of: book) { lead = String(all[..<r.lowerBound]); rest = String(all[r.upperBound...]) }
        let first = rest.first("^[^,]{0,6}\\([^)]*?\\b(1[0-9]{3}|20[0-9]{2})\\b[^)]*\\)")
        if !piece.isEmpty, rest.range(of: "^[^,]{0,40},?\\s*dans\\b", options: .regularExpression) != nil, !book.isEmpty, let r = rest.range(of: book) { rest = String(rest[r.upperBound...]) }
        let bits = rest.replacingOccurrences(of: "\\([^)]*\\)", with: "", options: .regularExpression).components(separatedBy: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " .;[]")) }
        let who = lead.folded.words.count > 1 ? lead.trimmingCharacters(in: CharacterSet(charactersIn: " ,:«»")) : bits.first { !$0.isEmpty && $0.range(of: "^(éd|p|t|vol|chap|dans|n[º°o]|partie|acte|sc[èe]ne|coll|trad|livre|tome)\\b|^\\d", options: [.regularExpression, .caseInsensitive]) == nil } ?? ""
        var year = first ?? ""
        if year.isEmpty, let y = rest.first("\\b(1[0-9]{3}|20[0-9]{2})\\b") { year = v.died > 0 && (Int(y) ?? 0) > v.died + 2 ? "éd. \(y)" : y }
        var work = (piece.isEmpty ? book : piece).replacingOccurrences(of: "\\s*\\[[^\\]]*\\]?", with: "", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: " ,.«»"))
        for stop in ["(—–", ",:"] where work.count > 70 { if let cut = work.firstIndex(where: { stop.contains($0) }) { work = String(work[..<cut]).clean } }
        return (work, year, rest.first("\\bp\\.\\s?(\\d+)").map { "p. " + $0 } ?? "", who)
    }
    /// Les pages anglaises sont de simples listes : la phrase, puis sa source un cran plus bas.
    static func english(_ html: String, _ v: Voice, link: String) -> [Saying] {
        guard let page = tree(html), let nodes = try? page.nodes(forXPath: "//h2 | //h3 | //li[ul and not(ancestor::li)]") else { return [] }
        defer { withExtendedLifetime(page) {} }
        var out: [Saying] = [], part = "", sub = ""
        for n in nodes {
            guard n.name == "li" else { let h = (say(n).components(separatedBy: "[").first ?? "").folded; if n.name == "h2" { part = h; sub = "" } else { sub = h }; continue }
            guard (part + " " + sub).range(of: "\\b(about|quotes about|external|see also|references|contents)\\b", options: .regularExpression) == nil else { continue }
            let under = (n.children ?? []).first { $0.name == "ul" }, text = (n.children ?? []).filter { $0.name != "ul" }.map { $0.stringValue ?? "" }.joined().replacingOccurrences(of: "[\\s\u{00A0}]+", with: " ", options: .regularExpression).replacingOccurrences(of: "¶", with: "\n").clean
            guard text.count > 12, let under else { continue }
            let from = say(under), work = (try? under.nodes(forXPath: ".//i | .//em | .//cite"))?.first.map(say) ?? "", bad = denied(part + " " + sub), loose = (part + sub).contains("disputed") || (part + sub).contains("attributed")
            out.append(Saying(text: unquoted(text), author: v.name, work: work, year: from.first("\\b(1[0-9]{3}|20[0-9]{2})\\b") ?? "", page: link, lang: "en", proof: bad ? .wrong : loose || work.isEmpty ? .told : .sourced, sources: ["Wikiquote"], seen: [link]))
        }
        return out
    }

    // MARK: Babelio

    /// Des lecteurs y recopient des passages de leurs livres. Sans titre de livre, personne ne sait d'où vient la phrase.
    static func babelio(_ html: String, _ v: Voice, ask: Wording.Ask? = nil) -> [Saying] {
        html.matches("<p class=\"citation-book\">(.*?)</p>\\s*<blockquote class=\"citation-quote[^>]*id=\"B_CIT(\\d+)\"[^>]*>(.*?)</blockquote>").flatMap { m -> [Saying] in
            var text = plain(m[3]), spot = ""
            if let p = text.first("[\\s\\n]*[(\\[]?\\s*\\b(?:p|page|pages)\\b\\.?\\s*(\\d{1,4})(?:\\s*[-–/]\\s*\\d+)?\\s*[)\\]]?\\s*\\.?$") { spot = "p. " + p; text = text.replacingOccurrences(of: "[\\s\\n]*[(\\[]?\\s*\\b(?:p|page|pages)\\b\\.?\\s*\\d{1,4}(?:\\s*[-–/]\\s*\\d+)?\\s*[)\\]]?\\s*\\.?$", with: "", options: .regularExpression).clean }
            let work = plain(m[1].first("<a href=\"/livres/[^\"]*\"[^>]*>([^<]+)</a>") ?? ""), page = "https://www.babelio.com" + (html.first("href=\"(/auteur/[^\"?]*/citations/\(m[2]))\"") ?? "")
            // La signature du lecteur n'est pas dans la phrase.
            while let cut = text.lastIndex(of: "\n"), case let tail = String(text[text.index(after: cut)...]).clean, tail.isEmpty || tail.count < 60 && (v.signs(tail, whole: false) && tail.words.count < 5 || !work.isEmpty && tail.folded.contains(work.folded)) { text = String(text[..<cut]).clean }
            // Un long passage n'est pas une citation : on en retient la phrase qui porte les mots.
            let parts = text.count <= 420 ? [text] : ask.map { pick(text, $0, "fr") } ?? []
            return parts.filter { $0.count > 14 }.map { Saying(text: unquoted($0), author: v.name, work: work, spot: spot, page: page, proof: work.isEmpty ? .told : .cited, sources: ["Babelio"], seen: ["B" + m[2]]) }
        }
    }

    // MARK: Wikisource

    /// Le texte même de l'œuvre. La page dit qui l'a écrite : un article sur Hugo n'est pas de Hugo.
    static func wikisource(_ html: String, _ v: Voice, _ ask: Wording.Ask, link: String) -> [Saying] {
        guard let from = colophon(html, v), let page = tree(html) else { return [] }
        defer { withExtendedLifetime(page) {} }
        let nodes = (try? page.nodes(forXPath: "//p[not(ancestor::*[contains(@class,'ws-noexport') or contains(@class,'reference') or contains(@class,'headertemplate') or contains(@class,'note')])]")) ?? []
        var out: [Saying] = []
        for n in nodes {
            let t = say(n); guard t.count > 25, case let low = t.folded, ask.terms.allSatisfy({ w in (w.run.isEmpty ? w.roots.map(\.folded) : [w.run[0]]).contains { low.contains($0.prefix(3)) } }) else { continue }
            out += pick(t, ask, "fr").map { Saying(text: $0, author: v.name, work: from.work, year: from.year, spot: from.spot, page: link, proof: .read, sources: ["Wikisource"]) }
            if out.count > 11 { break }
        }
        return out
    }
    /// L'œuvre, l'année et le chapitre que porte la page, si elle est bien de lui.
    static func colophon(_ html: String, _ v: Voice) -> (work: String, year: String, spot: String)? {
        guard let i = html.range(of: "id=\"ws-data\""), case let data = String(html[i.lowerBound...].prefix(9000)), v.signs(plain(field(data, "author")), whole: true) else { return nil }
        let title = plain(field(data, "title")).components(separatedBy: " — "), chapter = plain(field(data, "chapter")), year = plain(field(data, "year")).first("\\b(1[0-9]{3}|20[0-9]{2})\\b") ?? ""
        // Un avertissement d'éditeur est rangé dans son œuvre sans être de lui.
        guard (chapter + " " + title.joined(separator: " ")).folded.range(of: "editeur|notice|historique|bibliograph|variantes|revue de la critique|\\b(notes?|table|index|sommaire)\\b", options: .regularExpression) == nil else { return nil }
        // « Œuvres complètes de Victor Hugo. Les Misérables (édition 1908).Victor Hugo » : Les Misérables.
        var work = title.first?.components(separatedBy: "\n").first ?? ""
        for n in v.names where work.hasSuffix(n) && work.count > n.count + 4 { work = String(work.dropLast(n.count)).clean }
        for p in ["^Œuvres complètes( de [^.,:/]+)?\\s*[.,:/]\\s*(?=\\p{L})", "[\\s.]*\\([^)]*\\)[\\s.]*$", "[\\s.,]+$"] { work = work.replacingOccurrences(of: p, with: "", options: .regularExpression) }
        return (work, year.isEmpty || v.died == 0 || (Int(year) ?? 0) <= v.died ? year : "éd. \(year)", chapter.isEmpty || chapter.folded == work.folded || chapter.count > 60 ? "" : chapter)
    }
    /// Une phrase recopiée par un lecteur est-elle vraiment dans cette page ? Mot pour mot, aux coupures « […] » près.
    static func proven(_ s: Saying, in page: String) -> Bool {
        let bits = s.text.replacingOccurrences(of: "[\\[(]?(\\.\\.\\.|…)[\\])]?", with: "\u{1}", options: .regularExpression).components(separatedBy: "\u{1}").map { Saying(text: $0, author: "").key }.filter { $0.components(separatedBy: " ").count > 2 }
        return !bits.isEmpty && bits.joined(separator: " ").components(separatedBy: " ").count > 5 && bits.allSatisfy { page.contains(" " + $0 + " ") }
    }
    /// Toute la page en une seule suite de mots.
    static func flat(_ html: String) -> String {
        var s = String(content(html))
        for (p, v) in [("<style[^>]*>.*?</style>", ""), ("<span[^>]*class=\"[^\"]*pagenum[^\"]*\"[^>]*>(<span[^>]*>.*?</span>)*[^<]*</span>", ""), ("<sup[^>]*class=\"[^\"]*reference[^\"]*\"[^>]*>.*?</sup>", ""), ("<(br|p|div|li|dd|td)\\b[^>]*>", " "), ("<[^>]+>", ""), ("&#160;|&nbsp;", " "), ("&#39;|&#8217;|&rsquo;", "'"), ("&[a-z#0-9]+;", " ")] {
            if let re = try? NSRegularExpression(pattern: p, options: [.dotMatchesLineSeparators]) { s = re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: v) }
        }
        return " " + Saying(text: s, author: "").key + " "
    }
    private static func field(_ data: String, _ name: String) -> String { data.first("<span class=\"ws-\(name)\">(.*?)</span>\\s*(?=<span class=\"(?:ws-|Z39)|</div>)") ?? "" }

    /// Les phrases entières d'un passage qui portent tous les mots.
    static func pick(_ text: String, _ ask: Wording.Ask, _ lang: String) -> [String] {
        let flat = text.replacingOccurrences(of: "\n", with: " ¶ "), t = NLTokenizer(unit: .sentence); t.string = flat; t.setLanguage(NLLanguage(lang))
        var all: [String] = []
        t.enumerateTokens(in: flat.startIndex..<flat.endIndex) { r, _ in
            let s = String(flat[r]).clean
            // « M. Myriel » n'est pas la fin d'une phrase, et une miette suit sa voisine.
            if let last = all.last, last.count < 16 || last.range(of: "\\b(M|MM|Mme|Mlle|St|Dr|[A-Z])\\.$", options: .regularExpression) != nil || s.first?.isLowercase == true { all[all.count - 1] = last + " " + s } else { all.append(s) }
            return true
        }
        func has(_ s: String) -> Bool { ask.hits(Wording.read(s, lang), .loose) != nil }
        return all.compactMap { s -> String? in
            guard has(s) else { return nil }
            if s.count <= 420 { return s }
            // Une phrase d'une page : seulement le membre qui porte les mots, et cela se voit.
            guard let bit = s.replacingOccurrences(of: "([;:])\\s", with: "$1\u{1}", options: .regularExpression).components(separatedBy: "\u{1}").first(where: { (30...420).contains($0.count) && has($0) }) else { return nil }
            return "[…] " + bit.trimmingCharacters(in: CharacterSet(charactersIn: " ;:¶")) + " […]"
        }.map { $0.replacingOccurrences(of: "\\s*¶\\s*", with: "\n", options: .regularExpression).clean }.filter { s in
            // Un titre en capitales ou un mot de l'éditeur n'est pas une phrase de l'auteur.
            let letters = s.filter(\.isLetter)
            return s.count > 24 && letters.filter(\.isUppercase).count * 2 < letters.count && s.folded.range(of: "present(e)? (ouvrage|volume|edition)|dactylographi|l'editeur|les editeurs|(note|n\\.) d(e l'|u |\\. ?l'?)(editeur|traducteur|e\\.)", options: .regularExpression) == nil
        }
    }

    // MARK: Réunir

    /// La même phrase donnée par plusieurs sources ne fait qu'une ligne, plus sûre. Un doute ou un démenti de Wikiquote l'emporte sur les lecteurs.
    static func gather(_ all: [Saying]) -> [Saying] {
        var out: [Saying] = [], keys: [(flat: String, bag: Set<String>)] = []
        for s in all.enumerated().sorted(by: { ($1.element.proof, $0.offset) < ($0.element.proof, $1.offset) }).map(\.element) {
            let k = " " + s.key + " ", bag = Set(s.key.components(separatedBy: " ")); guard k.count > 8 else { continue }
            // Un extrait plus long, plus court ou recopié avec une faute reste la même phrase.
            let head = s.key.components(separatedBy: " ").prefix(8).joined(separator: " ")
            guard let i = keys.firstIndex(where: { o in
                o.flat == k || bag.count > 7 && o.bag.count > 7 && o.flat.hasPrefix(" " + head + " ") || min(o.flat.count, k.count) > 25 && (o.flat.contains(k) || k.contains(o.flat)) || min(o.bag.count, bag.count) > 7 && Double(o.bag.intersection(bag).count) >= 0.86 * Double(max(o.bag.count, bag.count))
            }) else { out.append(s); keys.append((k, bag)); continue }
            var kept = out[i]; kept.seen.formUnion(s.seen)
            for f in [s.text] + s.forms where f != kept.text && !kept.forms.contains(f) && kept.forms.count < 8 { kept.forms.append(f) }
            for x in s.sources where !kept.sources.contains(x) { kept.sources.append(x) }
            if s.proof == .wrong, kept.proof < .read { kept.proof = .wrong; kept.note = s.note }
            if s.proof == .told, s.sources.contains("Wikiquote"), kept.proof == .cited { kept.proof = .told; kept.note = s.note }
            if kept.work.isEmpty { (kept.work, kept.year, kept.spot) = (s.work, s.year, s.spot) }
            out[i] = kept
        }
        return out
    }

    // MARK: Texte

    /// Le cœur d'une page de wiki, sans ses menus.
    private static func content(_ html: String) -> Substring {
        guard let a = html.range(of: "id=\"mw-content-text\""), let open = html[a.upperBound...].firstIndex(of: ">") else { return Substring(html) }
        let body = html[html.index(after: open)...]
        return (body.range(of: "<div class=\"printfooter\"") ?? body.range(of: "id=\"catlinks\"")).map { body[..<$0.lowerBound] } ?? body
    }
    private static func tree(_ html: String) -> XMLDocument? {
        // Les vers gardent leurs retours à la ligne ; les renvois, les styles et les numéros de livres s'effacent, mais pas le « e » de XIXe.
        var flat = String(content(html))
        for (p, v) in [("<style[^>]*>.*?</style>", ""), ("<br ?/?>\\s*", "¶"), ("<small[^>]*>.*?</small>", ""), ("<sup[^>]*class=\"[^\"]*reference[^\"]*\"[^>]*>.*?</sup>", ""), ("<span[^>]*class=\"[^\"]*(mw-editsection|pagenum)[^\"]*\"[^>]*>(<span[^>]*>.*?</span>)*[^<]*</span>", "")] {
            if let re = try? NSRegularExpression(pattern: p, options: [.dotMatchesLineSeparators]) { flat = re.stringByReplacingMatches(in: flat, range: NSRange(flat.startIndex..., in: flat), withTemplate: v) }
        }
        return try? XMLDocument(xmlString: "<html><body>" + flat + "</body></html>", options: [.documentTidyHTML])
    }
    private static func say(_ n: XMLNode) -> String {
        (n.stringValue ?? "").replacingOccurrences(of: "[ \\t\\n\u{00A0}\u{202F}]+", with: " ", options: .regularExpression).components(separatedBy: "¶").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n").replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression).clean
    }
    /// Un bout de page sans ses balises.
    static func plain(_ html: String) -> String {
        guard html.contains("<") || html.contains("&") else { return html.clean }
        return (try? XMLDocument(xmlString: "<html><body><p>" + html.replacingOccurrences(of: "<br ?/?>\\s*", with: "¶", options: .regularExpression) + "</p></body></html>", options: [.documentTidyHTML])).flatMap { d in d.rootElement()?.elements(forName: "body").first.map(say) } ?? html.clean
    }
    private static func unquoted(_ s: String) -> String {
        for (a, b) in [("«", "»"), ("“", "”"), ("\"", "\"")] where s.hasPrefix(a) && s.hasSuffix(b) && s.filter({ String($0) == a }).count == (a == b ? 2 : 1) { return String(s.dropFirst().dropLast()).clean }
        return s
    }
}
