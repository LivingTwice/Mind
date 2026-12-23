import SwiftUI
import UniformTypeIdentifiers

/// Le bureau où un livre s'écrit : ce qui est tapé, ce qui est rangé, ce qui en sort.
@MainActor @Observable final class Desk {
    enum Mode: String { case write = "Écrire", browse = "Feuilleter", face = "Couverture" }
    enum Side: String, CaseIterable { case notes = "Carnet", sources = "Sources", sheet = "Fiche", shape = "Mise en page", check = "Relecture", path = "Chemin"
        var symbol: String { switch self { case .notes: "note.text"; case .sources: "books.vertical"; case .sheet: "text.page"; case .shape: "textformat"; case .check: "checklist"; case .path: "chart.line.uptrend.xyaxis" } } }
    let id: String
    @ObservationIgnored let model: Model
    var book: Manuscript { didSet { if book != oldValue { later() } } }
    var title: String { didSet { if title != oldValue { later() } } }
    var author: String { didSet { if author != oldValue { later() } } }
    var mode = Mode.write { didSet { if oldValue == .write { commit() }; if oldValue == .face, mode != .face { wear() } } }
    var side: Side?
    var plan = true
    /// Le compte de mots de chaque morceau, relu seulement quand il change.
    private(set) var counts: [String: Int] = [:]
    private(set) var writer = Writer()
    /// Vrai quand quelque chose attend d'être rangé, et ce que porte la carte depuis le dernier rangement.
    @ObservationIgnored private var dirty = false
    @ObservationIgnored private var mark = ""
    @ObservationIgnored private var draft: (id: String, text: String)?
    @ObservationIgnored private var pause: Task<Void, Never>?
    @ObservationIgnored private var rest: Task<Void, Never>?

    /// Le livre ouvert sur le bureau.
    static weak var current: Desk?
    init(_ id: String, _ model: Model) {
        self.id = id; self.model = model
        var b = model.store.body(id).book ?? .fresh(); if b.live.isEmpty { b.add(.chapter) }
        if b.leaf(b.here) == nil { b.here = b.live.first { $0.role == .chapter }?.id ?? b.live[0].id }
        let c = model.store[id]
        // Une autre couverture choisie depuis l'emporte sur celle qui était composée ici.
        if let c, !c.cover.isEmpty, c.dressed != nil, c.lists["drawn"]?.first != c.cover { b.face = nil }
        book = b; title = c?.title ?? ""; author = c?.author ?? ""
        for l in b.leaves { counts[l.id] = l.words }
        mark = stamp; Self.current = self; scan(0)
    }
    var form: Form { book.form }
    private var stamp: String { let c = model.store[id]; return "\(c?.title ?? "")|\(c?.author ?? "")|\(c?.text ?? "")|\(c?.facts["Mots"] ?? "")" }
    /// Le livre a grandi sur un autre Mac pendant que celui-ci restait ouvert, sans rien à y perdre.
    func refresh() async {
        for wait in [0.0, 2.5] {
            try? await Task.sleep(for: .seconds(wait)); guard !dirty, draft == nil, stamp != mark || wait > 0, let c = model.store[id] else { return }
            model.store.flush(); guard var b = model.store.body(id).book, !b.live.isEmpty else { continue }
            if b.leaf(book.here) != nil { b.here = book.here } else if b.leaf(b.here) == nil { b.here = b.live[0].id }
            if b != book { writer = Writer(); book = b; recount(b) }; title = c.title; author = c.author; rest?.cancel(); dirty = false; mark = stamp
        }
    }
    /// La double page montrée quand on feuillette.
    var spread = 0
    var leaf: Manuscript.Leaf { book.leaf(book.here) ?? book.live.first ?? Manuscript.Leaf() }
    var words: Int { book.live.reduce(0) { $0 + (counts[$1.id] ?? 0) } }
    /// Ce qui est à l'écran, frappe en cours comprise.
    func text(_ l: Manuscript.Leaf) -> String { if let d = draft, d.id == l.id { return d.text }; return l.text }

    // MARK: Écrire

    /// La frappe ne réveille pas tout le bureau : elle s'y pose à la première respiration.
    func type(_ s: String, in leaf: String) {
        if let d = draft, d.id != leaf { commit() }
        draft = (leaf, s); pause?.cancel(); pause = Task { try? await Task.sleep(for: .milliseconds(450)); if !Task.isCancelled { commit() } }
    }
    func commit() {
        guard let d = draft else { return }; draft = nil; pause?.cancel()
        guard let i = book.leaves.firstIndex(where: { $0.id == d.id }), book.leaves[i].text != d.text else { return }
        let n = d.text.spoken, was = counts[d.id] ?? 0; counts[d.id] = n
        var b = book; b.leaves[i].text = d.text; if n != was { let day = Manuscript.day(); b.log[day] = max(0, (b.log[day] ?? 0) + n - was) }; book = b
    }
    private func later() { dirty = true; scan(700); rest?.cancel(); rest = Task { try? await Task.sleep(for: .milliseconds(900)); if !Task.isCancelled { keep() } } }
    func keep() {
        rest?.cancel(); guard dirty, !gone else { return }; dirty = false; let b = book, t = title, a = author, n = words, k = b.live.filter { $0.role == .chapter }.count
        model.store.update(id) { c in
            c.touched = Date(); c.title = t; c.named = !t.clean.isEmpty; c.author = a; c.text = b.blurb
            c.facts["Forme"] = b.form.label; c.facts["Mots"] = n.formatted(.number.locale(Locale(identifier: "fr_FR"))); c.facts["Chapitres"] = "\(k)"; c.facts["Année"] = b.year.clean.isEmpty ? nil : b.year; c.facts["Éditeur"] = b.publisher.clean.isEmpty ? nil : b.publisher
        }
        model.store.edit(id) { $0.book = b }; mark = stamp
    }
    /// L'app se ferme : rien de ce qui vient d'être tapé ne se perd.
    func part() { commit(); keep() }
    /// Quitter le bureau : tout est rangé avant que la lumière s'éteigne.
    func leave() {
        look?.cancel(); Speaker.shared.stop(); if gone { return }; commit(); if book.face != nil { wear() }
        if title.clean.isEmpty, words == 0, book.notesEmpty, model.store[id]?.cover.isEmpty != false { dirty = false; model.store.forget([id]); model.store.erase([id]) } else { keep() }
    }

    /// L'ouvrage a changé de nature ailleurs : ce bureau n'a plus rien à ranger.
    func abandon() { gone = true; dirty = false; draft = nil; pause?.cancel(); rest?.cancel(); look?.cancel() }
    @ObservationIgnored private var gone = false

    // MARK: Relire

    /// L'ouvrage résolu, refait en arrière-plan dès que l'écriture se pose : numéros, renvois, sources citées, ce qui manque.
    private(set) var opus: Opus?
    @ObservationIgnored private var look: Task<Void, Never>?
    private func scan(_ wait: Int) {
        look?.cancel(); look = Task { [weak self] in
            if wait > 0 { try? await Task.sleep(for: .milliseconds(wait)) }; guard !Task.isCancelled, let self else { return }
            let v = Edition(title: title, author: author, book: book), made = await Task.detached(priority: .utility) { Opus(v) }.value
            guard !Task.isCancelled else { return }; opus = made; writer.pad?.relabel()
        }
    }
    var issues: [Opus.Issue] { opus?.issues ?? [] }

    // MARK: Les sources

    /// Ce que la feuille montre à la place d'un appel ou d'un renvoi, tels qu'ils s'imprimeront.
    func label(_ raw: String) -> String? {
        if raw.hasPrefix("[#") { let k = String(raw.dropFirst(2).dropLast()); return opus.map { o in o.targets.first { $0.id == k }?.said ?? "renvoi perdu" } ?? "renvoi" }
        let c = Cite.read(String(raw.dropFirst().dropLast())); guard !c.isEmpty else { return nil }
        if let k = c.first(where: { k in !book.sources.contains { $0.id == k.key } }) { return "\(k.key)\u{A0}?" }
        if book.citing.noted { return c.map { k in let s = book.sources.first { $0.id == k.key }!, b = s.brief.isEmpty ? s[.title].clipped(30) : s.brief; return [k.lead, b, k.place].filter { !$0.isEmpty }.joined(separator: ", ") }.joined(separator: "\u{A0}; ") }
        return Citer.text(Citer(book.citing, french: book.french, list: book.sources, order: book.citing.numbered ? (opus?.cited ?? []) + c.map(\.key).filter { opus?.cited.contains($0) != true } : []).call(c))
    }
    /// Ajoute une source, ou retrouve celle qui y est déjà, et rend sa clé.
    @discardableResult func keep(_ s: Source) -> String {
        if let had = book.sources.first(where: { $0.same(s) }) { return had.id }
        var s = s; if s.id.isEmpty || book.sources.contains(where: { $0.id == s.id }) { s.id = s.key(among: book.sources) }; book.sources.append(s); return s.id
    }
    /// Pose un appel au curseur. Deux appels qui se touchent n'en font qu'un.
    func cite(_ key: String, _ place: String = "") {
        guard mode == .write, let pad = writer.pad else { mode = .write; model.say("Place le curseur dans le texte, puis choisis la source."); return }
        let ns = pad.string as NSString, at = pad.selectedRange(), said = "@" + key + (place.isEmpty ? "" : ", " + place); pad.window?.makeFirstResponder(pad)
        if at.location > 1, at.length == 0, ns.character(at: at.location - 1) == 93, case let line = ns.lineRange(for: NSRange(location: at.location, length: 0)), let m = ns.substring(with: NSRange(location: line.location, length: at.location - line.location)).range(of: "\\[[^\\[\\]]*@[^\\[\\]]+\\]$", options: .regularExpression), !m.isEmpty { pad.insertText(" ; " + said, replacementRange: NSRange(location: at.location - 1, length: 0)); return }
        let tight = at.location > 0 && ![32, 10, 0xA0, 40].contains(ns.character(at: at.location - 1)); pad.insertText((tight ? " " : "") + "[" + said + "]", replacementRange: NSRange(location: NSMaxRange(at), length: 0))
    }
    /// Une clé change partout où elle est écrite.
    func rename(_ old: String, _ new: String) {
        let k = new.replacingOccurrences(of: "[^\\p{L}\\p{N}_:.+/-]", with: "", options: .regularExpression); guard !k.isEmpty, k != old, !book.sources.contains(where: { $0.id == k }) else { return }; commit(); var b = book
        for i in b.leaves.indices { b.leaves[i].text = b.leaves[i].text.replacingOccurrences(of: "@" + NSRegularExpression.escapedPattern(for: old) + "(?![\\p{L}\\p{N}_])", with: "@" + NSRegularExpression.escapedTemplate(for: k), options: .regularExpression) }
        if let i = b.sources.firstIndex(where: { $0.id == old }) { b.sources[i].id = k }; writer = Writer(); book = b
    }
    func drop(_ key: String) {
        guard let i = book.sources.firstIndex(where: { $0.id == key }) else { return }; let s = book.sources.remove(at: i), n = opus?.tally[key] ?? 0
        model.say("« \((s.brief.isEmpty ? s[.title] : s.brief).clipped(40)) » retirée." + (n > 0 ? " \(n) appel\(n > 1 ? "s" : "") la cherche\(n > 1 ? "nt" : "") encore." : ""), revert: { [weak self] in guard let self else { return }; book.sources.insert(s, at: min(i, book.sources.count)) })
    }
    func importSources() {
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.prompt = "Ajouter"; p.message = "Une bibliothèque Zotero, Mendeley ou JabRef, en BibTeX ou en RIS."; p.allowedContentTypes = ["bib", "ris", "txt"].compactMap { UTType(filenameExtension: $0) }
        guard p.runModal() == .OK else { return }; var list: [Source] = []; for u in p.urls { if let t = (try? String(contentsOf: u, encoding: .utf8)) ?? (try? String(contentsOf: u, encoding: .isoLatin1)) { list += Source.read(t) } }; bring(list)
    }
    func bring(_ list: [Source]) {
        let n = book.sources.count, was = book.sources; for s in list { keep(s) }; let k = book.sources.count - n
        model.say(list.isEmpty ? "Aucune référence lisible ici." : k == 0 ? "Ces sources y sont déjà." : "\(k) source\(k > 1 ? "s ajoutées" : " ajoutée")." , revert: k == 0 ? nil : { [weak self] in self?.book.sources = was })
    }
    func exportSources(ris: Bool) {
        let p = NSSavePanel(); p.nameFieldStringValue = "Sources, \(title.clean.isEmpty ? "sans titre" : title.clean.replacingOccurrences(of: "[/:]", with: "-", options: .regularExpression)).\(ris ? "ris" : "bib")"; p.canCreateDirectories = true
        guard p.runModal() == .OK, let u = p.url else { return }; do { try Data((book.sources.map { ris ? $0.ris : $0.bibtex }.joined(separator: "\n\n") + "\n").utf8).write(to: u, options: .atomic); model.say("\(book.sources.count) sources exportées.") } catch { model.say("Impossible d’écrire ici.") }
    }
    /// Ce que propose « [@ » : les sources de l'ouvrage, puis les cartes de Mind qui peuvent en devenir.
    func sources(matching q: String) -> [Writer.Choice] {
        let w = q.folded.clean, mine = book.sources.filter { s in w.isEmpty || (s.id + " " + s[.author] + " " + s[.title] + " " + s.when).folded.contains(w) }.prefix(6).map { s in Writer.Choice(name: s.brief.isEmpty ? s[.title] : s.brief, hint: s[.title], symbol: s.kind.symbol) { s.id } }
        guard !w.isEmpty else { return Array(mine) }
        let taken = Set(book.sources.map(\.card)), cards = model.store.alive.filter { c in !c.hidden && !c.example && !taken.contains(c.id) && [.book, .article, .site, .film, .series, .video, .pdf].contains(c.kind) && (c.name + " " + c.author).folded.contains(w) }.prefix(3).map { c in Writer.Choice(name: c.name, hint: c.author.isEmpty ? "Depuis Mind" : c.author, symbol: "plus") { [weak self] in self?.keep(Source.from(c)) } }
        return mine + cards + [Writer.Choice(name: "Nouvelle source « \(q.clean.clipped(24)) »", hint: "Sa fiche s’ouvre à droite", symbol: "square.and.pencil") { [weak self] in guard let self else { return nil }; let k = keep(Source(.book, [.title: q.clean])); editing = k; side = .sources; return k }]
    }
    /// La source ouverte dans la colonne de droite.
    var editing: String?
    /// Ce que propose « [# » : figures, tableaux, chapitres et sections.
    func targets(matching q: String) -> [Writer.Choice] {
        let w = q.folded.replacingOccurrences(of: "^(fig|tab|sec|chap):", with: "", options: .regularExpression).clean
        return (opus?.targets ?? []).filter { t in t.id != "chap:" + book.here && (w.isEmpty || (t.said + " " + t.name).folded.contains(w)) }.prefix(9).map { t in
            Writer.Choice(name: t.said.prefix(1).uppercased() + t.said.dropFirst(), hint: t.said.contains(t.name) ? "" : t.name, symbol: t.id.hasPrefix("fig") ? "photo" : t.id.hasPrefix("tab") ? "tablecells" : t.id.hasPrefix("sec") ? "number" : "doc.text") { t.id } }
    }

    // MARK: Le plan

    /// Change la forme de l'ouvrage. Le texte ne bouge pas : ses morceaux trouvent leur place, la mise en page et la fiche suivent.
    func become(_ form: Form) {
        commit(); guard form != book.form else { return }; let was = book; var b = book; b.become(form); recount(b); writer = Writer(); withAnimation(.settle) { book = b }
        model.say("C’est maintenant \(form.one).", revert: { [weak self] in guard let self else { return }; commit(); writer = Writer(); withAnimation(.settle) { self.book = was }; recount(was) })
    }

    func go(_ leaf: String) { guard leaf != book.here else { if mode == .face { mode = .write }; return }; commit(); writer = Writer(); book.here = leaf; if mode == .face { mode = .write } }
    func step(_ by: Int) { let l = book.live; if let i = l.firstIndex(where: { $0.id == book.here }), l.indices.contains(i + by) { go(l[i + by].id) } }
    func add(_ role: Manuscript.Leaf.Role, _ title: String = "", _ text: String = "") {
        commit(); var b = book
        // Une dédicace, une postface : une seule de chaque.
        if !role.many, let l = b.live.first(where: { $0.role == role }) { go(l.id); return }
        let n = b.add(role, title, text, after: b.here); counts[n] = text.spoken; writer = Writer(); withAnimation(.settle) { book = b }; mode = .write
    }
    func alter(_ leaf: String, _ change: (inout Manuscript.Leaf) -> Void) { commit(); if let i = book.leaves.firstIndex(where: { $0.id == leaf }) { change(&book.leaves[i]) } }
    func shift(_ leaf: String, _ by: Int) {
        let l = book.live; guard let i = l.firstIndex(where: { $0.id == leaf }), l.indices.contains(i + by) else { return }
        let to = by > 0 ? l[safe: i + by + 1]?.id : l[i + by].id
        var b = book; b.move(leaf, before: to); if b != book { withAnimation(.settle) { book = b } }
    }
    func split(at: Int) { commit(); var b = book; guard let n = b.split(b.here, at: at) else { model.say("Place le curseur là où le nouveau chapitre commence."); return }; recount(b); writer = Writer(); withAnimation(.settle) { book = b }; _ = n }
    func merge(_ leaf: String) { commit(); var b = book; guard b.merge(leaf) != nil else { return }; recount(b); writer = Writer(); withAnimation(.settle) { book = b } }
    func remove(_ leaf: String) {
        commit(); let l = book.live; guard l.count > 1, let i = l.firstIndex(where: { $0.id == leaf }) else { model.say("Il reste toujours au moins une page."); return }
        if book.here == leaf { go(l[i == 0 ? 1 : i - 1].id) }
        let name = book.name(l[i]); withAnimation(.settle) { alter(leaf) { $0.gone = Date() } }
        model.say("« \(name.clipped(40)) » est au tiroir.", revert: { [weak self] in self?.restore(leaf) })
    }
    func restore(_ leaf: String) { withAnimation(.settle) { alter(leaf) { $0.gone = nil } }; go(leaf) }
    func burn(_ leaf: String) { withAnimation(.settle) { book.leaves.removeAll { $0.id == leaf } }; counts[leaf] = nil }
    private func recount(_ b: Manuscript) { for l in b.leaves { counts[l.id] = l.words } }
    /// Toute la typographie d'un chapitre écrit ailleurs, d'un seul geste.
    func polish() { commit(); let l = leaf; let s = Typo.polish(l.text, french: book.language.hasPrefix("fr")); guard s != l.text, let pad = writer.pad else { model.say("La typographie est déjà en ordre."); return }; pad.replace(NSRange(location: 0, length: (pad.string as NSString).length), with: s); model.say("Typographie reprise. ⌘Z pour revenir.") }

    // MARK: Faire entrer un texte

    func importText() {
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.prompt = "Ajouter"; p.message = "Un texte, un document Word, une page : il se range en chapitres à ses titres."
        p.allowedContentTypes = ["md", "markdown", "txt", "rtf", "docx", "doc", "odt", "html"].compactMap { UTType(filenameExtension: $0) }
        if p.runModal() == .OK { for u in p.urls { take(u) } }
    }
    func take(_ url: URL) {
        guard let s = Self.read(url), !s.clean.isEmpty else { model.say("Rien à lire dans ce fichier."); return }
        let found = Manuscript.parse(s); var list = found.leaves; if list.count == 1, list[0].title.isEmpty { list[0].title = found.title.isEmpty ? url.deletingPathExtension().lastPathComponent : found.title }
        if title.clean.isEmpty, list.count > 1, !found.title.isEmpty { title = found.title }
        insert(list)
    }
    func insert(_ list: [Manuscript.Leaf]) {
        guard !list.isEmpty else { return }; commit(); var b = book
        // Un livre encore vide laisse sa première page blanche à ce qui arrive.
        let blank = b.live.count == 1 && b.live[0].text.clean.isEmpty && b.live[0].title.clean.isEmpty ? b.live[0].id : nil
        var at = blank ?? b.live.last { $0.role.body }?.id
        for l in list { let n = b.add(l.role, l.title, l.text, after: at); if l.role.body { at = n } }
        if let blank { b.leaves.removeAll { $0.id == blank } }
        if let f = b.live.first(where: { $0.title == list[0].title && $0.text == list[0].text }) { b.here = f.id }
        recount(b); writer = Writer(); withAnimation(.settle) { book = b }; mode = .write
        let k = list.filter { $0.role == .chapter }.count; model.say(k > 1 ? "\(k) chapitres ajoutés." : "Texte ajouté.")
    }
    static func read(_ url: URL) -> String? {
        let ext = url.pathExtension.lowercased()
        if ["md", "markdown", "txt"].contains(ext) { return (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1)) }
        if ext == "html", let h = try? String(contentsOf: url, encoding: .utf8) { return Paste.markdown(h) ?? h.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression).unescaped }
        guard let a = try? NSAttributedString(url: url, options: [:], documentAttributes: nil) else { return nil }
        return markdown(a)
    }
    /// Un document mis en forme redevient du texte à titres : ce qui est court et plus grand que le reste en est un.
    static func markdown(_ a: NSAttributedString) -> String {
        let ns = a.string as NSString; var sizes: [CGFloat: Int] = [:]
        a.enumerateAttribute(.font, in: NSRange(location: 0, length: a.length)) { f, r, _ in sizes[(f as? NSFont)?.pointSize ?? 12, default: 0] += r.length }
        let body = sizes.max { $0.value < $1.value }?.key ?? 12; var out: [String] = []
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byParagraphs) { s, r, _, _ in
            guard let s, !s.clean.isEmpty else { return }
            var line = "", top: CGFloat = 0, heavy = true
            a.enumerateAttributes(in: r) { at, q, _ in
                let f = at[.font] as? NSFont, traits = f?.fontDescriptor.symbolicTraits ?? [], bold = traits.contains(.bold), italic = traits.contains(.italic), t = ns.substring(with: q)
                top = max(top, f?.pointSize ?? body); if !bold, !t.clean.isEmpty { heavy = false }
                let core = t.clean, lead = String(t.prefix { $0.isWhitespace }), tail = core.isEmpty ? "" : String(t.reversed().prefix { $0.isWhitespace }.reversed())
                line += core.isEmpty ? t : lead + (bold ? "**" : "") + (italic ? "*" : "") + core + (italic ? "*" : "") + (bold ? "**" : "") + tail
            }
            line = line.replacingOccurrences(of: "****", with: "").replacingOccurrences(of: "\u{2028}", with: " ")
            let short = s.count < 90 && !s.clean.hasSuffix(".") && !s.clean.hasSuffix(","), named = s.folded.range(of: "^(chapitre|partie|prologue|epilogue|livre) ?([0-9ivxlc]+)?", options: .regularExpression) != nil && s.count < 60
            if short, top >= body * 1.15 || named || heavy && s.count < 60 { out.append((top >= body * 1.5 || named ? "# " : "## ") + s.clean) }
            else { out.append(line.clean.replacingOccurrences(of: "^[•◦▪·]\\s*", with: "- ", options: .regularExpression)) }
        }
        return out.joined(separator: "\n")
    }

    // MARK: La couverture

    var proportion: CGFloat { Self.proportion(book) }
    static func proportion(_ b: Manuscript) -> CGFloat { let t = Manuscript.Shape.trims.first { $0.id == b.shape.trim } ?? Manuscript.Shape.trims[1]; return t.w / t.h }
    /// La couverture composée devient l'image du livre, dans la grille comme à l'export.
    func wear() {
        guard let f = book.face, let c = model.store[id] else { return }
        let mark = "\(f)|\(title)|\(author)|\(book.subtitle)|\(book.publisher)|\(proportion)".stableHash.description
        guard c.lists["drawn"]?.last != mark || c.cover.isEmpty, let d = drawn(1400), let name = try? Store.keep(d, "jpg", in: model.store.db.media) else { return }
        let old = c.lists["drawn"]?.first
        model.store.update(id) { $0.cover = name; $0.cutout = ""; $0.colors = Tint.house[f.palette % Tint.house.count]; $0.aspect = proportion; $0.lists["drawn"] = [name, mark]; $0.lists["dressed"] = [name] }
        if let old, old != name, old == c.cover { try? FileManager.default.removeItem(at: model.store.file(old)) }
    }
    private func drawn(_ w: CGFloat) -> Data? {
        Self.drawn(book, title, author, model.store.db.media, w)
    }
    private static func drawn(_ book: Manuscript, _ title: String, _ author: String, _ media: URL, _ w: CGFloat) -> Data? {
        guard let f = book.face else { return nil }
        let size = CGSize(width: 700, height: (700 / proportion(book)).rounded()), r = ImageRenderer(content: BookFace(title: title, subtitle: book.subtitle, author: author, publisher: book.publisher, face: f, size: size, image: f.image.isEmpty ? nil : NSImage(contentsOf: media.appending(path: f.image))))
        r.scale = w / 700; r.isOpaque = true; return r.cgImage.flatMap(Self.jpeg)
    }
    private static func jpeg(_ i: CGImage) -> Data? { NSBitmapImageRep(cgImage: i).representation(using: .jpeg, properties: [.compressionFactor: 0.9]) }
    /// La première page d'un travail universitaire est sa page de titre : une couverture n'y vient que si on la choisit.
    var covered: Bool { Self.covered(book, model.store[id]) }
    static func covered(_ b: Manuscript, _ c: Card?) -> Bool { !b.form.scholarly || b.face != nil || c?.dressed != nil }
    private func cover() -> Data? { model.store[id].flatMap { Self.cover(book, title, author, $0, model.store.db.media) } }
    static func cover(_ book: Manuscript, _ title: String, _ author: String, _ c: Card, _ media: URL) -> Data? {
        guard covered(book, c) else { return nil }; if book.face != nil, let d = drawn(book, title, author, media, 1600) { return d }
        if !c.cover.isEmpty { return CGImageSourceCreateWithURL(media.appending(path: c.cover) as CFURL, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 2600] as CFDictionary) }.flatMap(Self.jpeg) }
        let r = ImageRenderer(content: DrawnCover(card: c, size: CGSize(width: 700, height: (700 / proportion(book)).rounded()))); r.scale = 2.2; r.isOpaque = true; return r.cgImage.flatMap(Self.jpeg)
    }

    // MARK: Faire sortir le livre

    func volume(_ dressed: Bool = false) -> Edition { commit(); return Edition(title: title, author: author, book: book, media: model.store.db.media, cover: dressed ? cover() : nil) }
    /// Une copie du livre fini, rangée parmi les autres livres et lisible tout de suite.
    func shelve() {
        Task {
            let v = volume(true), id = id, d = await Task.detached(priority: .userInitiated) { Binder.epub(v, id: id) }.value, name = title.clean.isEmpty ? "Sans titre" : title.clean.replacingOccurrences(of: "[/:]", with: "-", options: .regularExpression)
            let u = FileManager.default.temporaryDirectory.appending(path: name + ".epub"); guard (try? d.write(to: u)) != nil else { return }
            model.keeper.keep(files: [u]); model.say("Une copie rejoint tes livres.")
        }
    }
}

extension Manuscript {
    var notesEmpty: Bool { leaves.allSatisfy { $0.notes.clean.isEmpty && $0.title.clean.isEmpty } && blurb.isEmpty && subtitle.isEmpty }
}
