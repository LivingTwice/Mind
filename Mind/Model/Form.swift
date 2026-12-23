import Foundation

/// Ce que l'on fait d'une note. La forme décide des morceaux, de leur ordre, de la page de titre, de la mise en page et des usages.
enum Form: String, Codable, CaseIterable, Identifiable, Sendable {
    case book = "livre", essay = "essai", poems = "recueil", memoir = "memoire", thesis = "these", paper = "article", report = "rapport"
    var id: String { rawValue }
    typealias Role = Manuscript.Leaf.Role

    var label: String { switch self { case .book: "Livre"; case .essay: "Essai"; case .poems: "Recueil"; case .memoir: "Mémoire"; case .thesis: "Thèse"; case .paper: "Article"; case .report: "Rapport" } }
    /// « un mémoire », « le mémoire », « du mémoire ».
    var one: String { switch self { case .book: "un livre"; case .essay: "un essai"; case .poems: "un recueil"; case .memoir: "un mémoire"; case .thesis: "une thèse"; case .paper: "un article"; case .report: "un rapport" } }
    var the: String { switch self { case .book: "le livre"; case .essay: "l’essai"; case .poems: "le recueil"; case .memoir: "le mémoire"; case .thesis: "la thèse"; case .paper: "l’article"; case .report: "le rapport" } }
    var of: String { switch self { case .book: "du livre"; case .essay: "de l’essai"; case .poems: "du recueil"; case .memoir: "du mémoire"; case .thesis: "de la thèse"; case .paper: "de l’article"; case .report: "du rapport" } }
    var to: String { switch self { case .book: "au livre"; case .essay: "à l’essai"; case .poems: "au recueil"; case .memoir: "au mémoire"; case .thesis: "à la thèse"; case .paper: "à l’article"; case .report: "au rapport" } }
    var why: String {
        switch self {
        case .book: "Roman, récit, nouvelles, biographie"
        case .essay: "Une idée menée au bout, avec ses sources"
        case .poems: "Poèmes et textes courts, strophes gardées"
        case .memoir: "Licence, master, diplôme d’école"
        case .thesis: "Doctorat : jury, résumés, annexes, index des figures"
        case .paper: "Revue ou colloque : résumé, sections, références"
        case .report: "Étude, stage, mission, dossier"
        }
    }
    var symbol: String { switch self { case .book: "text.book.closed"; case .essay: "lightbulb"; case .poems: "leaf"; case .memoir: "graduationcap"; case .thesis: "building.columns"; case .paper: "doc.text.magnifyingglass"; case .report: "chart.bar.doc.horizontal" } }
    /// Un travail qui se présente devant quelqu'un : titres numérotés, figures légendées, références.
    var scholarly: Bool { [.memoir, .thesis, .paper, .report].contains(self) }
    /// Le nom d'un morceau dans cette forme, pour les menus.
    func name(_ r: Role) -> String { r == .chapter ? unit() : r == .interlude && scholarly ? "Section sans numéro" : r.label }
    /// Ce que porte un morceau du corps.
    func unit(_ french: Bool = true) -> String { switch self { case .poems: french ? "Poème" : "Poem"; case .paper, .report: "Section"; default: french ? "Chapitre" : "Chapter" } }
    /// Les longueurs d'usage, dites à titre d'indication.
    var usual: String { switch self { case .book: "Un roman court tient autour de 50 000 mots."; case .essay: "Un essai tient souvent entre 20 000 et 60 000 mots."; case .poems: "Un recueil réunit souvent quarante à quatre-vingts poèmes."; case .memoir: "Un mémoire de master compte souvent 20 000 à 40 000 mots. L’université fixe la règle."; case .thesis: "Une thèse compte souvent 80 000 à 120 000 mots. L’école doctorale fixe la règle."; case .paper: "Une revue demande souvent 5 000 à 8 000 mots."; case .report: "Un bon rapport se lit en une fois." } }

    // MARK: Les morceaux

    /// La place d'un morceau dans l'ouvrage. Les remerciements ouvrent une thèse et ferment un roman.
    func rank(_ r: Role) -> Int {
        switch r {
        case .dedication: 0; case .epigraph: 1; case .foreword: 3; case .abstract: 4; case .foreign: 5; case .abbreviations: 6
        case .introduction: 10; case .part, .chapter, .interlude: 11; case .conclusion: 12
        case .afterword: 30; case .glossary: 31; case .appendix: 32; case .about: 34
        case .thanks: scholarly && self != .paper ? 2 : 33
        }
    }
    func front(_ r: Role) -> Bool { rank(r) < 10 }
    func back(_ r: Role) -> Bool { rank(r) >= 30 }
    var before: [Role] {
        switch self {
        case .book: [.dedication, .epigraph, .foreword, .introduction]
        case .essay: [.dedication, .epigraph, .foreword, .introduction]
        case .poems: [.dedication, .epigraph, .foreword]
        case .memoir, .thesis: [.dedication, .epigraph, .thanks, .foreword, .abstract, .foreign, .abbreviations, .introduction]
        case .paper: [.abstract, .foreign]
        case .report: [.thanks, .foreword, .abstract, .abbreviations, .introduction]
        }
    }
    var after: [Role] {
        switch self {
        case .book: [.conclusion, .afterword, .glossary, .appendix, .thanks, .about]
        case .essay: [.conclusion, .afterword, .glossary, .appendix, .thanks, .about]
        case .poems: [.afterword, .thanks, .about]
        case .memoir, .thesis: [.conclusion, .glossary, .appendix]
        case .paper: [.appendix, .thanks]
        case .report: [.conclusion, .glossary, .appendix]
        }
    }
    func holds(_ r: Role) -> Bool { r.body || before.contains(r) || after.contains(r) }
    /// Ce que l'on attend d'un tel travail, posé d'avance. Une page restée vide ne s'imprime pas.
    var bones: [(Role, String)] {
        switch self {
        case .book, .poems: [(.chapter, "")]
        case .essay: [(.introduction, ""), (.chapter, ""), (.conclusion, "")]
        case .memoir: [(.thanks, ""), (.abstract, ""), (.foreign, ""), (.introduction, ""), (.chapter, ""), (.conclusion, "")]
        case .thesis: [(.thanks, ""), (.abstract, ""), (.foreign, ""), (.abbreviations, ""), (.introduction, ""), (.chapter, ""), (.conclusion, ""), (.appendix, "")]
        case .paper: [(.abstract, ""), (.foreign, ""), (.chapter, "Introduction"), (.chapter, "Méthode"), (.chapter, "Résultats"), (.chapter, "Discussion"), (.chapter, "Conclusion")]
        case .report: [(.abstract, ""), (.introduction, ""), (.chapter, ""), (.conclusion, "")]
        }
    }

    // MARK: La fiche

    struct Slot: Identifiable, Sendable { var id: String, name: String, hint = "", tall = false }
    /// Ce que demande la page de titre, au-delà du titre et de l'auteur.
    var slots: [Slot] {
        let words = [Slot(id: "mots", name: "Mots-clés", hint: "mémoire, archive, récit"), Slot(id: "keywords", name: "Mots-clés en anglais", hint: "memory, archive, narrative")]
        switch self {
        case .book, .essay, .poems: return []
        case .thesis: return [Slot(id: "universite", name: "Université ou établissement"), Slot(id: "ecole", name: "École doctorale"), Slot(id: "labo", name: "Laboratoire ou unité de recherche"), Slot(id: "discipline", name: "Discipline ou spécialité"), Slot(id: "diplome", name: "Grade", hint: "Docteur en littérature comparée"), Slot(id: "direction", name: "Direction, une personne par ligne", hint: "Prénom Nom, qualité, établissement", tall: true), Slot(id: "jury", name: "Jury, une personne par ligne", hint: "Prénom Nom, qualité, rôle", tall: true), Slot(id: "date", name: "Soutenue le", hint: "12 juin 2027"), Slot(id: "lieu", name: "À"), Slot(id: "numero", name: "Numéro national de thèse", hint: "Facultatif")] + words
        case .memoir: return [Slot(id: "universite", name: "Université ou établissement"), Slot(id: "ufr", name: "UFR, faculté ou département"), Slot(id: "diplome", name: "Diplôme", hint: "Master 2 Lettres modernes"), Slot(id: "discipline", name: "Spécialité ou parcours"), Slot(id: "direction", name: "Direction, une personne par ligne", hint: "Prénom Nom, qualité", tall: true), Slot(id: "jury", name: "Jury, une personne par ligne", hint: "Facultatif", tall: true), Slot(id: "annee", name: "Année universitaire", hint: "2026-2027"), Slot(id: "date", name: "Soutenu le", hint: "Facultatif")] + words
        case .paper: return [Slot(id: "affiliation", name: "Affiliation", hint: "Laboratoire, université, ville", tall: true), Slot(id: "contact", name: "Correspondance", hint: "Adresse à imprimer, facultatif"), Slot(id: "revue", name: "Revue ou colloque"), Slot(id: "date", name: "Date")] + words
        case .report: return [Slot(id: "organisme", name: "Organisme ou entreprise"), Slot(id: "destinataire", name: "Destinataire"), Slot(id: "direction", name: "Encadrement, une personne par ligne", hint: "Prénom Nom, qualité", tall: true), Slot(id: "date", name: "Date"), Slot(id: "version", name: "Version", hint: "1.0"), Slot(id: "diffusion", name: "Diffusion", hint: "Publique, interne, confidentielle"), words[0]]
        }
    }
    /// Les styles de page, le plus naturel d'abord.
    var styles: [String] { switch self { case .book: ["classique", "litteraire", "moderne", "essai", "poesie"]; case .essay: ["essai", "classique", "moderne", "litteraire", "academique"]; case .poems: ["poesie", "litteraire", "classique"]; case .memoir, .thesis: ["academique", "essai", "rapport", "classique"]; case .paper: ["revue", "academique", "rapport"]; case .report: ["rapport", "academique", "revue"] } }
    /// Les usages de citation d'où l'on part. Tout se change ensuite.
    var citing: Citer.Style { switch self { case .book, .essay, .poems: .french; case .memoir, .thesis: .apa; case .paper: .apa; case .report: .iso } }
}

extension Manuscript.Shape {
    /// La mise en page d'usage d'une forme : format, marges, interligne, numérotation, tables.
    static func usual(_ f: Form) -> Manuscript.Shape {
        var s = Manuscript.Shape(); s.adopt(f.styles[0])
        switch f {
        case .book: break
        case .essay: s.depth = 2
        case .poems: s.trim = "a5"; s.toc = 2
        case .memoir: s.trim = "a4"; s.captions = 1; s.figures = true; s.tables = true; s.roman = true; s.toc = 1; s.depth = 3
        case .thesis: s.trim = "a4"; s.captions = 2; s.figures = true; s.tables = true; s.roman = true; s.toc = 3; s.depth = 3
        case .paper: s.trim = "a4"; s.captions = 1; s.toc = 0
        case .report: s.trim = "a4"; s.captions = 1; s.toc = 1; s.depth = 2
        }
        return s
    }
}

extension Manuscript {
    /// Un texte prend une forme : ses titres trouvent leur rôle, et les pages d'usage qui manquent se posent, vides.
    init(_ form: Form, leaves: [Leaf] = [], language: String = "fr") {
        self.init(); self.form = form; self.language = language; shape = .usual(form); citing = form.citing; self.leaves = leaves
        settle(); here = live.first { !$0.text.clean.isEmpty }?.id ?? live.first { $0.role == .chapter }?.id ?? live.first?.id ?? ""
    }
    /// Change de forme sans rien perdre du texte, ni de la fiche.
    mutating func become(_ new: Form) {
        guard new != form else { return }
        // Les pages posées d'avance par l'ancienne forme et restées blanches s'en vont.
        leaves.removeAll { l in l.gone == nil && l.text.clean.isEmpty && l.notes.clean.isEmpty && (l.title.clean.isEmpty || form.bones.contains { $0.1 == l.title }) }
        let old = form; form = new; let kept = shape; shape = .usual(new); if old.scholarly == new.scholarly { shape.font = kept.font; shape.trim = kept.trim }
        if citing == old.citing { citing = new.citing }
        settle(); if leaf(here) == nil { here = live.first { !$0.text.clean.isEmpty }?.id ?? live.first?.id ?? "" }
    }
    /// Un seul morceau a changé de rôle : lui seul se déplace, au bout de ceux de son rang.
    mutating func settle(only id: String) {
        guard let i = leaves.firstIndex(where: { $0.id == id }) else { return }; let l = leaves[i], r = form.rank(l.role)
        // Resté parmi les chapitres, il ne bouge pas.
        if !leaves[..<i].contains(where: { form.rank($0.role) > r }), !leaves[(i + 1)...].contains(where: { form.rank($0.role) < r }) { return }
        leaves.remove(at: i); leaves.insert(l, at: leaves.lastIndex { form.rank($0.role) <= r }.map { $0 + 1 } ?? 0)
    }
    /// Range chaque morceau à la place que lui donne la forme, et ajoute ceux que l'on attend.
    mutating func settle() {
        for i in leaves.indices {
            var l = leaves[i]
            if l.role == .chapter, let (r, t) = Self.role(l.title), form.holds(r) { l.role = r; l.title = t }
            // Un morceau que la forme ne connaît pas garde son nom et devient une page du corps.
            if !form.holds(l.role) { if l.title.clean.isEmpty { l.title = l.role.label }; l.role = form == .paper && [.introduction, .conclusion].contains(l.role) ? .chapter : .interlude }
            leaves[i] = l
        }
        // Sans rien d'écrit, on pose tout le plan d'usage. Avec un texte, ses chapitres suffisent : on n'ajoute que les seuils.
        let blank = !live.contains { $0.role.body && !($0.text.clean.isEmpty && $0.title.clean.isEmpty && $0.notes.clean.isEmpty) }
        if blank { leaves.removeAll { $0.gone == nil && $0.role == .chapter } }
        for (r, t) in form.bones where r == .chapter ? blank : !live.contains(where: { $0.role == r }) { leaves.insert(Leaf(r, t), at: leaves.lastIndex { form.rank($0.role) <= form.rank(r) }.map { $0 + 1 } ?? 0) }
        leaves = leaves.enumerated().sorted { (form.rank($0.element.role), $0.offset) < (form.rank($1.element.role), $1.offset) }.map(\.element)
    }
    /// Le rôle que son titre annonce : « Conclusion générale », « Annexe 2 : Entretiens ».
    static func role(_ title: String) -> (Leaf.Role, String)? {
        let f = title.folded.replacingOccurrences(of: "^([0-9]+|[ivx]+)[.):]? +", with: "", options: .regularExpression)
        if f.matches("^introduction( generale)?$").first != nil { return (.introduction, f == "introduction" ? "" : title) }
        if f.matches("^conclusions?( generale)?$").first != nil { return (.conclusion, f == "conclusion" ? "" : title) }
        if ["resume", "synthese", "note de synthese", "resume en francais"].contains(f) { return (.abstract, f == "resume" ? "" : title) }
        if ["abstract", "summary", "resume en anglais"].contains(f) { return (.foreign, "") }
        if ["glossaire", "glossary", "lexique"].contains(f) { return (.glossary, f == "glossaire" ? "" : title) }
        if f.matches("^(liste des )?(abreviations|sigles|acronymes)( et (abreviations|sigles|acronymes))?$").first != nil { return (.abbreviations, title) }
        if f.matches("^(annexe|appendix|appendice)s?\\b").first != nil { return (.appendix, title.replacingOccurrences(of: "^(annexe|appendix|appendice)s?\\s*([0-9]+|[A-Z]|[IVX]+)?\\s*[:.–—-]?\\s*", with: "", options: [.regularExpression, .caseInsensitive]).clean) }
        return nil
    }
    var french: Bool { language.hasPrefix("fr") }
    /// « Annexe B ».
    func letter(_ id: String) -> String? { live.filter { $0.role == .appendix }.firstIndex { $0.id == id }.map { $0 < 26 ? String(UnicodeScalar(65 + $0)!) : "\($0 + 1)" } }
    /// Une ligne de la fiche, sans blancs.
    func slot(_ k: String) -> String { (sheet[k] ?? "").clean }
    func list(_ k: String) -> [String] { (sheet[k] ?? "").components(separatedBy: "\n").map(\.clean).filter { !$0.isEmpty } }

    // MARK: D'une note à un ouvrage, et retour

    /// Une note prend forme. Son grand titre nomme l'ouvrage, ses titres font les parties et les chapitres. `memory` est l'ouvrage qu'elle a déjà été : sa fiche, ses sources et sa mise en page lui reviennent.
    static func made(_ form: Form, title: String, text: String, language: String = "fr", memory: Manuscript? = nil) -> (title: String, book: Manuscript) {
        // Un grand titre en tête, puis un mot d'entrée, puis des titres plus petits : le premier nomme l'ouvrage, le mot d'entrée l'introduit.
        let rows = text.components(separatedBy: "\n"), ranks = rows.map { r in let o = Outline.Row(r); return o.style == .heading ? o.marker.filter { $0 == "#" }.count : 0 }
        var body = text, crown = ""; if let i = rows.firstIndex(where: { !$0.clean.isEmpty }), ranks[i] > 0, case let rest = ranks[(i + 1)...].filter({ $0 > 0 }), let low = rest.min(), low > ranks[i], rest.filter({ $0 == low }).count > 1 { crown = Outline.Row(rows[i]).text.stripped.clean; body = rows[(i + 1)...].joined(separator: "\n") }
        var p = parse(body), lead = ""; if !crown.isEmpty { p.title = crown }; if p.leaves.count > 1, p.leaves[0].role == .chapter, p.leaves[0].title.isEmpty, let r = [Leaf.Role.introduction, .foreword, .interlude].first(where: { r in form.holds(r) && !p.leaves.contains { $0.role == r || Self.role($0.title)?.0 == r } }) { p.leaves[0].role = r; if !crown.isEmpty { lead = p.leaves[0].id } }
        var name = title.clean, list = p.leaves, under = ""
        if name.isEmpty { name = p.title } else if !p.title.isEmpty, p.title.stripped.folded != name.folded { under = p.title }
        // Un seul titre, tout en haut : c'est celui de l'ouvrage, pas celui de son unique chapitre.
        if list.count == 1, list[0].role == .chapter, !list[0].title.isEmpty { if name.isEmpty || name.folded == list[0].title.folded { name = list[0].title; list[0].title = "" } }
        // Une première ligne courte, sans point, se lit comme un titre.
        if name.isEmpty, list.count == 1, list[0].title.isEmpty, case let l = list[0].text.components(separatedBy: "\n"), l.count > 1, let f = l.first?.clean, f.count < 80, f.last.map({ !".!?…:;,»".contains($0) }) == true, Outline.Row(l[0]).style == .paragraph, !l[0].hasPrefix("|"), !l[0].hasPrefix("!["), !l[0].hasPrefix("```"), l[1].clean.isEmpty || l[1].count > f.count { name = f.stripped; list[0].text = l.dropFirst().joined(separator: "\n").trimmingCharacters(in: .newlines) }
        guard var b = memory else { var b = Manuscript(form, leaves: list, language: language); if !under.isEmpty { b.subtitle = under }; b.root = Root(title: title, text: text, mark: b.flat.stableHash.description, lead: lead); return (name, b) }
        // Chaque morceau retrouve son carnet et son nom de naissance.
        var old = b.live; let drawer = b.leaves.filter { $0.gone != nil }
        for i in list.indices { if let k = old.firstIndex(where: { $0.title.folded == list[i].title.folded && ($0.role == list[i].role || list[i].role == .chapter) }) { let o = old.remove(at: k); if lead == list[i].id { lead = o.id }; list[i].id = o.id; list[i].notes = o.notes; list[i].done = o.done; list[i].role = o.role } }
        b.leaves = list + drawer; if b.form == form { b.settle() } else { b.become(form) }
        if b.leaf(b.here) == nil { b.here = b.live.first { !$0.text.clean.isEmpty }?.id ?? b.live.first?.id ?? "" }
        if !under.isEmpty, b.subtitle.isEmpty { b.subtitle = under }; b.root = Root(title: title, text: text, mark: b.flat.stableHash.description, lead: lead); return (name, b)
    }
    /// Tout l'ouvrage en une seule note, ses titres compris. Les pages restées blanches n'y paraissent pas.
    var flat: String { flat(under: 0) }
    /// `under` : de combien de rangs les titres descendent, pour laisser le premier au nom de l'ouvrage.
    func flat(under: Int) -> String {
        let list = live.filter { l in !l.text.clean.isEmpty || !l.title.clean.isEmpty && !form.bones.contains { !$0.1.isEmpty && $0.1 == l.title } }, split = list.contains { $0.role == .part }
        if list.count == 1, list[0].role == .chapter, list[0].title.clean.isEmpty { return list[0].text }
        return list.map { l in
            let deep = (split && l.role != .part ? 2 : 1) + under, name = l.title.clean.isEmpty ? l.role == .chapter ? "Chapitre \(number(l.id) ?? 1)" : l.role == .interlude ? "Interlude" : name(l) : l.role == .appendix ? name(l).isEmpty ? "Annexe" : "Annexe \(letter(l.id) ?? "") : \(l.title.clean)" : l.title.clean
            // Les intertitres descendent d'autant de rangs qu'il faut pour rester sous leur chapitre.
            let lines = l.text.components(separatedBy: "\n"), low = lines.compactMap { r in let o = Outline.Row(r); return o.style == .heading ? o.marker.filter { $0 == "#" }.count : nil }.min() ?? 9, shift = max(0, deep + 1 - low)
            let text = shift == 0 ? l.text : lines.map { Outline.Row($0).style == .heading ? String(repeating: "#", count: min(shift, 6 - Outline.Row($0).marker.filter { $0 == "#" }.count)) + $0 : $0 }.joined(separator: "\n")
            if under > 0, l.id == root?.lead, l.id == list.first?.id, l.title.clean.isEmpty { return text }
            return String(repeating: "#", count: deep) + " " + name + (text.clean.isEmpty ? "" : "\n" + text)
        }.joined(separator: "\n")
    }
    /// L'ouvrage redevenu note, et son titre s'il a changé. Une note espacée le reste.
    func back(_ title: String) -> (title: String, text: String) {
        guard let root else { return (title, flat) }; if root.mark == flat.stableHash.description, Self.made(form, title: root.title, text: root.text).title == title { return (root.title, root.text) }
        var text = flat(under: root.headed ? 1 : 0); if root.headed, !title.clean.isEmpty { text = "# \(title.clean)\n" + text }
        return (root.headed ? "" : title, root.airy ? Self.aired(text) : text)
    }
    /// Une ligne vide entre deux paragraphes. Les listes, les tableaux, les citations et le code restent d'un bloc.
    static func aired(_ s: String) -> String {
        var out: [String] = [], fence = false, was = ""
        func kind(_ l: String) -> String { l.hasPrefix("|") || l.hasPrefix(": ") ? "grille" : { switch Outline.Row(l).style { case .bullet, .number, .task: "liste"; case .quote: "citation"; case .heading: "titre"; case .paragraph: "" } }() }
        for l in s.components(separatedBy: "\n") {
            let k = l.hasPrefix("```") || fence ? "code" : kind(l); if let p = out.last, !p.isEmpty, !l.isEmpty, was != "titre", k.isEmpty || k != was || k == "titre" { out.append("") }
            out.append(l); was = k; if l.hasPrefix("```") { fence.toggle() }
        }
        return out.joined(separator: "\n")
    }
    /// Ce qui se garde sous la note : tout, sauf le texte, qui est désormais le sien.
    var husk: Manuscript { var b = self; for i in b.leaves.indices where b.leaves[i].gone == nil { b.leaves[i].text = "" }; b.root = nil; return b }
}
