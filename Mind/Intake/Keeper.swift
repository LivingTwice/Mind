import AppKit
import SwiftUI
import QuickLookThumbnailing
import UniformTypeIdentifiers

extension UTType { static let mindCard = UTType(exportedAs: "io.github.livingtwice.mind.card") }

/// Ce qui est en train d'entrer : visible dès le dépôt, jusqu'à sa place dans la grille.
struct Parcel: Identifiable {
    enum Stage: Equatable { case reading, ready(Card), lost }
    let id = UUID()
    var name = "", symbol = "doc"
    var image: CGImage?
    var stage = Stage.reading
    /// Où il est né, en coordonnées de la fenêtre.
    var origin: CGRect
    let born = Date()
    var card: Card? { if case .ready(let c) = stage { c } else { nil } }
}

/// Tout ce qui entre dans l'esprit passe ici : carte immédiate d'abord, compréhension ensuite.
@MainActor @Observable
final class Keeper {
    @ObservationIgnored let store: Store
    /// Éléments visibles à l'écran entre le dépôt et la grille.
    private(set) var parcels: [Parcel] = []
    /// Cartes déjà rangées mais encore en vol : la grille leur garde une place vide.
    private(set) var landing: Set<String> = []
    /// Éléments arrivés depuis la dernière accalmie, pour mesurer l'avancement d'un gros import.
    private(set) var load = 0
    /// Augmente quand une carte rejoint le signe de Mind au lieu de la grille visible.
    private(set) var swallowed = 0
    /// Taille de la scène quand la fenêtre peut montrer une arrivée, rien sinon.
    @ObservationIgnored var scene: () -> CGSize? = { nil }
    @ObservationIgnored var arrived: () -> Void = {}
    @ObservationIgnored var announce: (String, String?) -> Void = { _, _ in }
    @ObservationIgnored private var queue: [String] = []
    @ObservationIgnored private var running = 0
    /// Pages arrivées avec leur image, dont le texte reste à lire.
    @ObservationIgnored private var unread: Set<String> = []
    @ObservationIgnored var curious = true
    /// Musique dont on cherche les morceaux, et celle dont on les a déjà demandés depuis l'ouverture.
    private(set) var tuning: Set<String> = []
    @ObservationIgnored private var tuned: Set<String> = []
    /// Fichiers en cours de lecture, avant même d'avoir une carte.
    private(set) var incoming = 0

    init(_ store: Store) { self.store = store }
    static let done = "C’est dans ton esprit."

    // MARK: Entrées

    /// Un texte se reconnaît : adresse, palette, citation, code ou simple note.
    @discardableResult
    func keep(text raw: String, space: String? = nil, tags: [String] = [], quiet: Bool = false, from: CGRect? = nil) -> Card? {
        let text = raw.clean
        guard !text.isEmpty else { return nil }
        if let url = text.looseURL { return keep(url: url, space: space, tags: tags, quiet: quiet, from: from) }
        // Une liste d'adresses donne autant de cartes.
        let lines = text.components(separatedBy: "\n").map(\.clean).filter { !$0.isEmpty }, links = lines.compactMap(\.webURL)
        if links.count > 1, links.count == lines.count, links.count < 60 { return links.reversed().map { keep(url: $0, space: space, tags: tags, quiet: quiet, from: from) }.last ?? nil }
        var c = Self.recognise(raw)
        c.tags = tags
        return admit(c, space, quiet, from: from)
    }
    /// Devine la nature d'un texte sans rien enregistrer.
    static func recognise(_ raw: String) -> Card {
        let text = raw.clean
        var c = Card(.note)
        c.text = raw.trimmingCharacters(in: .newlines)
        // Un passage suivi de son adresse, tel que l'envoie le navigateur : un extrait sourcé.
        let lines = text.components(separatedBy: "\n")
        if lines.count > 1, let url = lines.last?.webURL, text.hasPrefix("«") {
            c.kind = .highlight; c.url = url.absoluteString; c.title = url.host()?.replacingOccurrences(of: "www.", with: "") ?? ""
            c.text = lines.dropLast().joined(separator: "\n").clean.trimmingCharacters(in: CharacterSet(charactersIn: "«» \n"))
        } else if let colors = text.hexCodes { c.kind = .palette; c.colors = colors; c.text = ""; c.phase = .ready }
        else if let q = quote(text) { c.kind = .quote; c.text = q.text; c.author = q.author }
        else if text.hasPrefix("```"), text.hasSuffix("```"), text.count > 8 {
            let lines = text.components(separatedBy: "\n")
            c.kind = .code; c.facts["Langage"] = lines[0].dropFirst(3).description.clean; c.text = lines.dropFirst().dropLast().joined(separator: "\n")
        }
        else if let language = language(raw) { c.kind = .code; c.facts["Langage"] = language }
        return c
    }
    /// Du code collé tel quel se trahit par sa ponctuation : il faut plusieurs indices concordants.
    static func language(_ s: String) -> String? {
        let lines = s.components(separatedBy: "\n").filter { !$0.clean.isEmpty }
        guard lines.count > 1, !s.contains("- [") else { return nil }
        let ends = lines.filter { l in let t = l.clean; return t.hasSuffix("{") || t.hasSuffix("}") || t.hasSuffix(";") || t.hasSuffix(");") || t.hasSuffix(":") && l.range(of: "^\\s*(def|class|if|for|while|else|elif|try|with)\\b", options: .regularExpression) != nil || t.hasPrefix("</") || t.hasPrefix("<") && t.hasSuffix(">") }.count
        guard Double(ends) / Double(lines.count) >= 0.3 else { return nil }
        func has(_ p: String) -> Bool { s.range(of: p, options: [.regularExpression]) != nil }
        if has("(?m)^\\s*<(!DOCTYPE|html|div|section|span|p|a|ul|svg|head|body)\\b") { return "HTML" }
        if has("\\bfunc \\w+.*(->|\\{)") && has("\\b(let|var|_ |guard|struct)\\b|: (Int|String|Double|Bool)\\b") { return "Swift" }
        if has("(?m)^\\s*(def \\w+\\(|import \\w+$|from \\w+ import)") { return "Python" }
        if has("(?m)^\\s*fn \\w+") { return "Rust" }
        if has("(?m)^\\s*(package|func) \\w+") && has(":=") { return "Go" }
        if has("(=>|\\bfunction\\b|\\bconst \\w+ =|console\\.log|\\blet \\w+ =)") { return "JavaScript" }
        if has("(?s)[.#]?[\\w-]+\\s*\\{[^}]*[\\w-]+\\s*:[^;]+;") { return "CSS" }
        if has("(?m)^\\s*#include|\\bint main\\b") { return "C" }
        if has("\\b(public|private|static|void)\\b") { return "Java" }
        if has("\\b(struct|class|enum|let|var|return)\\b") { return "Code" }
        return nil
    }
    private static func quote(_ s: String) -> (text: String, author: String)? {
        for (a, b) in [("«", "»"), ("“", "”"), ("\"", "\"")] where s.hasPrefix(a) {
            guard let end = s.range(of: b, options: .backwards), s.index(after: s.startIndex) < end.lowerBound else { continue }
            let tail = s[end.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " \n—–-,()"))
            guard tail.count < 80 else { continue }
            return (String(s[s.index(after: s.startIndex)..<end.lowerBound]).clean, tail)
        }
        // « Une phrase. — Prénom Nom » : la signature après un tiret long suffit.
        if let cut = s.range(of: "\\s*\\n?\\s*[—–]\\s*(?=\\p{Lu}[^—–\\n.!?]{2,60}$)", options: .regularExpression), s.distance(from: s.startIndex, to: cut.lowerBound) > 12 {
            let who = s[cut.upperBound...].description.clean, said = s[..<cut.lowerBound].description.clean
            let words = who.split(separator: " ")
            if words.count <= 6, said.count < 900, !said.contains("\n\n"), words.count > 1 || said.last.map({ ".!?…»".contains($0) }) == true { return (said, who) }
        }
        return nil
    }
    /// Ce que le navigateur a lu d'une page qu'il propose, par adresse.
    @ObservationIgnored var tips: [String: [String: String]] = [:]
    @discardableResult
    func keep(url: URL, title: String = "", space: String? = nil, tags: [String] = [], quiet: Bool = false, from: CGRect? = nil, box: UUID? = nil) -> Card? {
        let kind = Links.guess(url) ?? .site, slug = Identity.amazon(url) == nil ? "" : Identity.slug(url), url = Identity.clean(url), address = url.absoluteString
        if let old = same(address) {
            _ = meet(old.id, space, box)
            announce("Déjà dans ton esprit. Remontée en tête.", old.id)
            return old
        }
        var c = Card(kind, title)
        c.url = address; c.tags = tags; if !slug.isEmpty { c.facts["slug"] = slug }
        if let t = tips.removeValue(forKey: address) { c.lists["hint"] = t.map { "\($0.key)=\($0.value)" } }
        return admit(c, space, quiet, from: from, box: box)
    }
    /// Une page déjà entrevue dans l'atelier : elle arrive avec son image, sa lecture complète suit.
    func keep(page card: Card, space: String? = nil, from: CGRect? = nil) {
        guard !store.alive.contains(where: { $0.url == card.url && $0.kind != .highlight && !$0.example }), let url = card.url.webURL else { if let u = card.url.webURL { keep(url: u, space: space, from: from) }; return }
        guard !card.cover.isEmpty else { keep(url: url, title: card.title, space: space, tags: card.tags, from: from); return }
        unread.insert(card.id); admit(card, space, from: from)
    }
    /// Une fiche de catalogue arrive avec sa couverture. Résumé, extraits et tags la complètent ensuite.
    func adopt(_ card: Card, space: String? = nil, from: CGRect? = nil) {
        admit(card, space, false, from: from, think: false)
        Task {
            var c = card
            if curious { await Catalog.enrich(&c) }
            store.update(c.id) { $0.lists.merge(c.lists) { _, new in new }; $0.facts.merge(c.facts) { mine, _ in mine }; if $0.text.isEmpty { $0.text = c.text }; if $0.author.isEmpty { $0.author = c.author }; $0.settle() }
            ponder(c.id)
        }
    }
    /// Une trouvaille du dehors entre comme n'importe quelle carte. Une photo reçoit son nom de Mind, une œuvre de musée garde le sien.
    func welcome(_ e: Echo, from: CGRect? = nil) async -> Bool {
        let l = e.listing, media = store.db.media
        if l.kind == .article, let u = l.url.webURL { return keep(url: u, title: l.title, from: from) != nil }
        guard l.kind == .image else { adopt(await Catalog.sketch(l, media: media), from: from); return true }
        var art = await Net.image(l.art, into: media); if art == nil { art = await Net.image(e.thumb, into: media) }
        guard let art else { return false }
        var (card, _) = await Files.describe(art.file, media: media, title: ""); card.kind = .image
        if ["The Met", "Cleveland Museum of Art", "V&A"].contains(e.source) { card.title = l.title; card.named = !l.title.isEmpty; card.author = l.author } else if !e.maker.isEmpty { card.facts["Photo"] = e.maker }
        for (k, v) in l.facts.merging(["Source": e.source, "Licence": e.licence, "lien": l.url], uniquingKeysWith: { a, _ in a }) where !v.isEmpty { card.facts[k] = v }
        _ = await ImageBank.shared.load(card.cover, 900)
        return admit(card, from: from) != nil
    }
    /// Chaque fichier apparaît aussitôt à l'endroit du dépôt, puis rejoint la grille dès qu'il est lu.
    func keep(files urls: [URL], space: String? = nil, tags: [String] = [], at point: CGPoint? = nil) {
        var files: [URL] = []
        for u in urls {
            if Files.isFolder(u) {
                files += ((try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []).filter { !Files.isFolder($0) }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            } else { files.append(u) }
        }
        // Un dossier et l'un de ses fichiers dans le même geste : chacun n'entre qu'une fois.
        var seen = Set<String>(); files = files.filter { seen.insert($0.resolvingSymlinksInPath().path).inserted }
        guard !files.isEmpty else { announce("Ce dossier est vide.", nil); return }
        incoming += files.count; load += files.count
        Chime.shared.warm()
        // Les premiers se montrent tous ensemble, en éventail. Les suivants entrent en scène à leur tour.
        let fan = min(files.count, 7)
        var waiting: [URL: UUID] = [:]
        for (i, f) in files.prefix(fan).enumerated() { waiting[f] = present(f, seat: i, of: fan, at: point) }
        Task {
            var last: String?, lost: [String] = [], known = 0, line = files[...]
            @MainActor func pull() -> (URL, UUID?)? { line.popFirst().map { ($0, waiting[$0] ?? present($0, seat: 0, of: 1, at: point)) } }
            await withTaskGroup(of: (String, Fate).self) { group in
                for _ in 0..<3 { if let (f, box) = pull() { group.addTask { (f.lastPathComponent, await self.read(f, space, box, tags)) } } }
                for await (name, fate) in group {
                    switch fate { case .new(let id): last = id; case .known(let id): last = id; known += 1; case .lost: lost.append(name) }
                    if let (f, box) = pull() { group.addTask { (f.lastPathComponent, await self.read(f, space, box, tags)) } }
                }
            }
            let kept = files.count - lost.count - known
            if !lost.isEmpty { announce(lost.count == 1 ? "Impossible de lire \(lost[0])." : "\(kept) gardés, \(lost.count) illisibles.", nil) }
            else if known > 0 { announce(files.count == 1 ? "Déjà dans ton esprit. Remontée en tête." : kept == 0 ? "Déjà dans ton esprit, tous les \(known)." : "\(kept) gardé\(kept > 1 ? "s" : ""), \(known) déjà là.", files.count == 1 ? last : nil) }
            else { announce(kept == 1 ? Self.done : "\(kept) éléments gardés.", last) }
        }
    }
    /// Ce que devient un fichier : une carte neuve, celle qui le gardait déjà, ou rien.
    private enum Fate: Sendable { case new(String), known(String), lost }
    /// Copie, décrit et range un fichier.
    private func read(_ file: URL, _ space: String?, _ box: UUID?, _ tags: [String] = []) async -> Fate {
        defer { incoming -= 1; rest() }
        if file.pathExtension == "webloc", let d = NSDictionary(contentsOf: file), let u = (d["URL"] as? String)?.webURL {
            if let old = same(Identity.clean(u).absoluteString) { return meet(old.id, space, box) }
            return keep(url: u, space: space, tags: tags, quiet: true, box: box).map { .new($0.id) } ?? .lost
        }
        // Deux fichiers de même taille passent l'un après l'autre : le second voit la carte du premier.
        let weight = "\(Self.size(file) ?? -1).\(file.pathExtension.lowercased())"
        while underway.contains(weight) { try? await Task.sleep(for: .milliseconds(30)) }
        underway.insert(weight); defer { underway.remove(weight) }
        if let old = await twin(file) { return meet(old, space, box) }
        let media = store.db.media, title = file.lastPathComponent
        let result = await Task.detached(priority: .userInitiated) { () -> (Card, Corpus)? in
            guard let name = try? Store.keep(copy: file, in: media) else { return nil }
            if await Files.isBroken(media.appending(path: name)) { try? FileManager.default.removeItem(at: media.appending(path: name)); return nil }
            return await Files.describe(name, media: media, title: title)
        }.value
        // Une image abîmée se copie sans erreur, mais ne montrera jamais rien.
        guard var (card, body) = result, !card.kind.isPicture || card.media.hasSuffix(".svg") || Eye.thumbnail(media.appending(path: card.media), 64) != nil else {
            if let f = result?.0.media, !f.isEmpty { try? FileManager.default.removeItem(at: media.appending(path: f)) }
            fail(box); return .lost
        }
        // Un texte devient une note, sans fichier : c'est son contenu qui la reconnaît.
        if card.media.isEmpty, let old = store.alive.first(where: { $0.media.isEmpty && !$0.example && $0.kind == card.kind && ($0.title == card.title || $0.facts["Fichier"] == card.facts["Fichier"]) && $0.text == card.text }) { return meet(old.id, space, box) }
        if !tags.isEmpty { card.tags = tags }
        if !body.isEmpty { store.setBody(card.id, body) }
        // Le visuel est décodé avant l'envol : la carte n'arrive jamais vide.
        if !card.cover.isEmpty { _ = await ImageBank.shared.load(card.cover, 900) }
        return admit(card, space, true, box: box, counted: true).map { .new($0.id) } ?? .lost
    }
    @ObservationIgnored private var underway: Set<String> = []
    nonisolated private static func size(_ file: URL) -> Int? { try? URL(fileURLWithPath: file.path).resourceValues(forKeys: [.fileSizeKey]).fileSize }
    /// La carte qui garde déjà ce fichier, à l'octet près.
    private func twin(_ file: URL) async -> String? {
        let ext = file.pathExtension.lowercased(), shelf = store.alive.filter { !$0.example && ($0.media as NSString).pathExtension == ext }.map { ($0.id, store.file($0.media)) }
        return await Task.detached(priority: .userInitiated) {
            guard let n = Self.size(file) else { return nil }
            return shelf.first { Self.size($0.1) == n && FileManager.default.contentsEqual(atPath: file.path, andPath: $0.1.path) }?.0
        }.value
    }
    /// Ce qui est déjà gardé n'entre pas deux fois : sa carte remonte, et rejoint l'espace où l'on se trouve.
    private func meet(_ id: String, _ space: String?, _ box: UUID?) -> Fate {
        store.update(id) { $0.touched = Date() }
        if let space { store.assign(id, to: space, true) }
        withAnimation(.glide) { parcels.removeAll { $0.id == box } }
        return .known(id)
    }
    /// La carte de cette adresse, s'il y en a une.
    private func same(_ address: String) -> Card? { store.alive.first { $0.url == address && $0.kind != .highlight && !$0.example } }
    /// Donne son fichier à un livre que l'on n'avait qu'en fiche. Le titre et la couverture déjà choisis restent.
    @discardableResult
    func attach(_ file: URL, to id: String) async -> Bool {
        let media = store.db.media
        let result = await Task.detached(priority: .userInitiated) { () -> (Card, Corpus)? in
            guard let name = try? Store.keep(copy: file, in: media) else { return nil }
            if await Files.isBroken(media.appending(path: name)) { try? FileManager.default.removeItem(at: media.appending(path: name)); return nil }
            return await Files.describe(name, media: media, title: file.lastPathComponent)
        }.value
        guard let (found, body) = result, store[id] != nil, [.book, .pdf].contains(found.kind), !body.isEmpty || found.kind == .pdf else { announce("Ce fichier n’est pas un livre lisible.", nil); return false }
        store.setBody(id, body)
        store.update(id) { c in
            c.media = found.media; if c.cover.isEmpty { c.cover = found.cover; c.aspect = found.aspect }
            for (k, v) in found.facts where c.facts[k, default: ""].isEmpty && k != "format" { c.facts[k] = v }
            if c.author.isEmpty { c.author = found.author }; if c.lists["subjects"] == nil { c.lists["subjects"] = found.lists["subjects"] }
        }
        return true
    }
    /// Va chercher une édition libre, puis la range dans la carte.
    func borrow(_ free: Catalog.Free, for id: String) async -> Bool {
        guard let u = URL(string: free.url), let (d, _) = await Net.data(u, limit: 120_000_000), d.starts(with: [0x50, 0x4B]) else { announce("L’édition libre ne répond pas.", nil); return false }
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".epub")
        defer { try? FileManager.default.removeItem(at: file) }
        guard (try? d.write(to: file)) != nil else { return false }
        return await attach(file, to: id)
    }
    func keep(image data: Data, title: String = "", page: String = "", space: String? = nil, tags: [String] = [], at point: CGPoint? = nil, seat i: Int = 0, of n: Int = 1, then done: ((String) -> Void)? = nil) {
        guard let ext = data.imageExtension, let name = try? Store.keep(data, ext, in: store.db.media) else { announce("Cette image est illisible.", nil); return }
        let media = store.db.media, box = scene().map { room in enter(Parcel(name: title, symbol: "photo", image: Eye.thumbnail(media.appending(path: name), 400), origin: seat(i, n, point, room))) }
        Task {
            if let old = await twin(media.appending(path: name)) {
                try? FileManager.default.removeItem(at: media.appending(path: name))
                _ = meet(old, space, box); announce("Déjà dans ton esprit. Remontée en tête.", old); done?(old); return
            }
            var (card, _) = await Files.describe(name, media: media, title: title); if !page.isEmpty { card.facts["lien"] = page }; if !tags.isEmpty { card.tags = tags }
            if let screen = NSScreen.main, let i = Eye.thumbnail(media.appending(path: name), 6000), i.width == Int(screen.frame.width * screen.backingScaleFactor) { card.kind = .screenshot }
            _ = await ImageBank.shared.load(card.cover, 900)
            admit(card, space, false, box: box); done?(card.id)
        }
    }
    /// `from` : le cadre d'où la carte s'envole. `box` : l'élément déjà visible qu'elle remplace.
    @discardableResult
    func admit(_ card: Card, _ space: String? = nil, _ quiet: Bool = false, from: CGRect? = nil, box: UUID? = nil, counted: Bool = false, think: Bool = true) -> Card? {
        var box = box
        if box == nil, let from, scene() != nil { box = enter(Parcel(origin: from)) }
        if let i = parcels.firstIndex(where: { $0.id == box }) { landing.insert(card.id); parcels[i].stage = .ready(card); watch(parcels[i].id) }
        store.save(card)
        if let space { store.assign(card.id, to: space, true) }
        if !quiet { announce(Self.done, card.id) }
        if think { ponder(card.id, counted: counted) }
        return card
    }

    // MARK: Arrivée

    private func enter(_ p: Parcel) -> UUID { withAnimation(.settle) { parcels.append(p) }; return p.id }
    private func seat(_ i: Int, _ n: Int, _ point: CGPoint?, _ room: CGSize) -> CGRect {
        let side = 118.0, gap = min(104, 460 / Double(max(1, n))), spread = (Double(i) - Double(n - 1) / 2) * gap, half = Double(n - 1) / 2 * gap + side / 2 + 16
        let x = min(max(half, point?.x ?? room.width / 2), max(half, room.width - half)), y = min(max(150, point?.y ?? room.height * 0.46), max(150, room.height - 130))
        return CGRect(x: x + spread - side / 2, y: y - side / 2, width: side, height: side)
    }
    private func present(_ file: URL, seat i: Int, of n: Int, at point: CGPoint?) -> UUID? {
        guard let room = scene() else { return nil }
        let id = enter(Parcel(name: file.lastPathComponent, symbol: Self.symbol(file), origin: seat(i, n, point, room)))
        Task {
            let art = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                if Files.images.contains(file.pathExtension.lowercased()) { return Eye.thumbnail(file, 400) }
                return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: .init(fileAt: file, size: CGSize(width: 200, height: 200), scale: 2, representationTypes: .thumbnail)).cgImage
            }.value
            if let art, let k = parcels.firstIndex(where: { $0.id == id }) { withAnimation(.easeOut(duration: 0.2)) { parcels[k].image = art } }
        }
        return id
    }
    private static func symbol(_ f: URL) -> String {
        let e = f.pathExtension.lowercased()
        let kind: Kind = e == "epub" ? .book : e == "pdf" ? .pdf : Files.images.contains(e) ? .image : Files.videos.contains(e) ? .video : Files.sounds.contains(e) ? .audio : Files.code.contains(e) ? .code : ["md", "txt", "rtf", "markdown"].contains(e) ? .note : .document
        return kind.symbol
    }
    private func fail(_ box: UUID?) {
        guard let i = parcels.firstIndex(where: { $0.id == box }) else { return }
        withAnimation(.settle) { parcels[i].stage = .lost }
        Task { try? await Task.sleep(for: .seconds(1.5)); withAnimation(.glide) { parcels.removeAll { $0.id == box } } }
    }
    /// La carte touche la grille : elle prend le relais de son double en vol.
    func land(_ id: UUID, home: Bool = true) {
        guard let i = parcels.firstIndex(where: { $0.id == id }) else { return }
        let p = parcels.remove(at: i)
        if let c = p.card { landing.remove(c.id); if !home { swallowed += 1 }; arrived() }
    }
    /// Une carte ne reste jamais invisible, même si la fenêtre se ferme pendant le vol.
    private func watch(_ id: UUID) { Task { try? await Task.sleep(for: .seconds(3)); land(id) } }
    private func rest() { if incoming == 0, store.thinking.isEmpty { load = 0 } }

    /// Une répétition ne touche jamais au presse-papiers de la personne.
    static var board: NSPasteboard {
        #if DEBUG
        if ProcessInfo.processInfo.environment["MIND_SCRIPT"] != nil { return NSPasteboard(name: .init("mind.repetition.\(ProcessInfo.processInfo.processIdentifier)")) }
        #endif
        return .general
    }
    /// Garde ce que contient le presse-papiers. Faux s'il n'y a rien à garder.
    @discardableResult
    func paste(space: String? = nil) -> Bool {
        let board = Self.board, middle = scene().map { seat(0, 1, nil, $0) }
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty { keep(files: urls, space: space); return true }
        if let text = board.string(forType: .string), !text.clean.isEmpty { keep(text: text, space: space, from: middle); return true }
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let d = board.data(forType: type) {
                let png = type == .png ? d : NSBitmapImageRep(data: d)?.representation(using: .png, properties: [:]) ?? d
                keep(image: png, space: space); return true
            }
        }
        announce("Le presse-papiers est vide.", nil)
        return false
    }
    /// Dépôt d'une image, d'une adresse ou d'un texte, depuis un navigateur ou une autre app. Les fichiers, eux, passent par `keep(files:)`.
    func drop(_ providers: [NSItemProvider], space: String? = nil, at point: CGPoint? = nil) {
        let from = point.map { CGRect(x: $0.x - 60, y: $0.y - 60, width: 120, height: 120) }
        for (i, p) in providers.enumerated() where !p.hasItemConformingToTypeIdentifier(UTType.mindCard.identifier) {
            if p.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                let name = p.suggestedName ?? ""
                p.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { d, _ in if let d { Task { @MainActor in self.keep(image: d, title: name, space: space, at: point, seat: i, of: providers.count) } } }
            } else if p.canLoadObject(ofClass: URL.self) {
                _ = p.loadObject(ofClass: URL.self) { url, _ in if let url { Task { @MainActor in self.keep(url: url, space: space, from: from) } } }
            } else if p.canLoadObject(ofClass: String.self) {
                _ = p.loadObject(ofClass: String.self) { s, _ in if let s { Task { @MainActor in self.keep(text: s, space: space, from: from) } } }
            }
        }
    }

    // MARK: Un site entier

    /// Sites en train d'être lus en entier : le nombre de pages déjà gardées.
    private(set) var voyages: [String: Int] = [:]
    @ObservationIgnored private var travellers: [String: Voyage] = [:]
    /// Lit toutes les pages d'un site et les garde avec la carte. Demandé de nouveau pendant la lecture, il s'arrête et garde ce qu'il a.
    func travel(_ id: String) {
        if let v = travellers[id] { v.stop(); return }
        guard let card = store[id], let url = card.url.webURL else { return }
        let v = Voyage(url, media: store.db.media); travellers[id] = v; voyages[id] = 0
        Task {
            await v.run { [weak self] n in self?.voyages[id] = n }
            let blocks = v.leaves.isEmpty ? [] : await v.bound(), n = v.leaves.count
            defer { travellers[id] = nil; withAnimation(.settle) { voyages[id] = nil } }
            guard store[id] != nil else { return }
            guard n > 1 || blocks.reduce(0, { $0 + $1.text.count }) > 600 else { announce("Ce site ne se laisse pas lire.", id); return }
            var body = await store.fetch(id); body.blocks = blocks; body.plain = ""; store.setBody(id, body)
            store.update(id) { c in
                if ![.site, .article].contains(c.kind) || n > 1 { c.kind = .site }
                c.facts["Pages gardées"] = "\(n)"; let time = blocks.reduce(0) { $0 + $1.text.count } / 1200; c.facts["Lecture"] = time > 180 ? nil : "\(max(1, time)) min"
            }
            announce(n > 1 ? "\(n) pages gardées. Le site se lit maintenant sans réseau." : "Une page gardée. Elle se lit maintenant sans réseau.", id)
        }
    }

    // MARK: Compréhension

    func ponder(_ id: String, counted: Bool = false) {
        guard !queue.contains(id) else { return }
        if !counted { load += 1 }
        store.thinking.insert(id); queue.append(id); pump()
    }
    private func pump() {
        // Deux à la fois : assez pour rester vif, sans saturer le modèle ni le réseau.
        while running < 2, !queue.isEmpty {
            let id = queue.removeFirst(); running += 1
            Task {
                await understand(id)
                running -= 1; store.thinking.remove(id); rest(); pump()
            }
        }
    }
    /// Une couverture dont on possède le livre n'apprend rien que le livre ne dise déjà.
    nonisolated private static func depth(_ c: Card) -> Eye.Depth { c.kind.isPicture || [.product, .post, .video, .site].contains(c.kind) ? .whole : [.place, .palette].contains(c.kind) || [.book, .pdf].contains(c.kind) && !c.media.isEmpty ? .colors : .words }
    /// Demande à l'encyclopédie. Vrai si la carte a changé. Sans réponse, elle attend dans la file d'étude ; une œuvre inconnue, elle, n'est plus redemandée.
    private func learn(_ card: inout Card) async -> Bool {
        let before = await Net.misses
        if let l = await Catalog.lore(card), !l.isEmpty { Catalog.apply(l, to: &card); return true }
        if await Net.misses > before { study(); return false }
        card.lists["genres"] = []; return true
    }
    @ObservationIgnored private var studying = false
    /// Reprend sans bruit, une par une, les œuvres dont on ne savait encore rien : rangées par une ancienne version, ou un jour sans réseau.
    func study(after wait: Double = 25) {
        guard !studying, curious else { return }
        studying = true
        Task {
            defer { studying = false }
            var tries: [String: Int] = [:]
            try? await Task.sleep(for: .seconds(wait))
            while let id = store.alive.first(where: { !$0.example && Catalog.told.contains($0.kind) && $0.media.isEmpty && $0.lists["genres"] == nil && $0.phase != .fresh && !$0.title.isEmpty && tries[$0.id, default: 0] < 3 })?.id {
                tries[id, default: 0] += 1
                while store.thinking.contains(id) || !queue.isEmpty { try? await Task.sleep(for: .seconds(2)) }
                await Net.calm()
                guard let old = store[id] else { continue }
                var card = old
                guard await learn(&card) else { try? await Task.sleep(for: .seconds(30)); continue }
                let source = await Task.detached(priority: .utility) { [card] in Tagger.source(card, Corpus()) }.value
                if let r = await Tagger.read(source, vocabulary: store.vocabulary), !r.tags.isEmpty { card.mindTags = store.welcome(r.tags, card) }
                // Seul ce qui vient d'être appris est reporté : le reste a pu changer entre-temps.
                store.update(id) { c in
                    c.lists.merge(card.lists) { _, new in new }; c.facts.merge(card.facts) { mine, _ in mine }
                    if c.text == old.text { c.text = card.text }; if c.author.isEmpty { c.author = card.author }; if c.mindTags == old.mindTags { c.mindTags = card.mindTags }
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
    func resume() { for c in store.alive where c.phase == .fresh && !c.example { ponder(c.id) } }

    private func understand(_ id: String) async {
        guard var card = store[id] else { return }
        let media = store.db.media
        var body = await store.fetch(id)
        let unread = unread.remove(id) != nil
        if !card.url.isEmpty, card.cover.isEmpty || unread, card.kind != .highlight, card.phase == .fresh {
            // Le titre et l'image d'abord, en une seconde. La lecture complète de la page suit.
            let named = card.title, peek = card.cover.isEmpty ? await Links.glimpse(card, media: media) : nil
            if let peek {
                var early = card
                if named.isEmpty { early.title = peek.title }
                if early.author.isEmpty { early.author = peek.author }
                if let k = peek.kind { early.kind = k }
                if let art = peek.art, card.dressed == nil { early.cover = art.file; early.aspect = art.aspect; card.cover = art.file; card.aspect = art.aspect }
                merge(early)
            }
            let (filled, text) = await Links.fill(card, media: media, curious: curious)
            let own = card
            card = filled; card.phase = filled.phase == .failed ? .failed : .fresh; card.settle()
            // Une couverture choisie à la main reste.
            if let mine = own.dressed { card.cover = mine; card.aspect = own.aspect }
            if card.title.isEmpty, let peek { card.title = peek.title }
            // Un site gardé en entier ne se réduit pas à son accueil.
            if !text.isEmpty, !(card.kind == .site && card.isReadable && !body.blocks.isEmpty) { body = text; store.setBody(id, text) }
            merge(card)
        }
        // Un objet se pose sur son socle dès que sa photo est là.
        if card.kind == .product { await pose(id, &card) }
        // Savoir : ce que l'encyclopédie dit de l'œuvre, si aucune étape ne l'a déjà demandé.
        if curious, Catalog.told.contains(card.kind), card.media.isEmpty, card.lists["genres"] == nil, card.phase == .fresh, await learn(&card) { merge(card) }
        // Habiller : un livre, un film ou un album sans visuel le retrouve dans son fichier, puis par son titre.
        if card.cover.isEmpty, card.phase == .fresh, await dress(&card, &body) { store.setBody(id, body); merge(card) }
        // Voir
        let picture = card.cover; var seen = Eye.Sight()
        if !picture.isEmpty, card.colors.isEmpty || store.prints[id] == nil || card.kind == .product && card.objects.isEmpty {
            // Une affiche ou une couverture se lit aussi : la chaîne, l'éditeur, une accroche. Ses formes, elles, ne disent rien de l'œuvre.
            let deep = Self.depth(card)
            let url = store.file(picture)
            let sold = card.kind == .product, sight = await Task.detached(priority: .utility) { var s = Eye.look(url, deep: deep); if sold { s.labels = Eye.object(url, s.labels) }; return s }.value; seen = sight
            if card.kind != .palette, card.kind != .product || card.cutout.isEmpty || card.colors.isEmpty { card.colors = sight.colors }
            // Une vidéo se reconnaît sur toute sa longueur, pas sur une seule image.
            let film = card.kind == .video && !card.media.isEmpty ? store.file(card.media) : nil
            card.objects = if let film { await Task.detached(priority: .utility) { Eye.seen(await Eye.stills(film)) }.value } else if card.kind == .site { [] } else { sight.labels }
            if !sight.print.isEmpty { store.setPrint(id, sight.print) }
            if sight.text.count > 2, card.kind != .site || body.text.isEmpty { body.ocr = sight.text; store.setBody(id, body) }
            merge(card)
        }
        // Lire
        if card.kind == .quote, card.author.isEmpty, curious, let who = await Catalog.quoteAuthor(card.text) { card.author = who }
        // Le début suffit au modèle : inutile de recoller un livre entier pour en lire cinq pages.
        var text = body.opening(9000)
        if text.isEmpty { text = card.text.stripped }
        if card.kind == .site {
            // L'accueil d'un site se résume par sa propre description. Le texte de la page y est surtout menus et consentement.
            text = card.text.stripped.isEmpty ? card.name : card.text.stripped
        }
        let mute = !card.media.isEmpty && [.audio, .video].contains(card.kind) && text.clean.isEmpty
        if await consult(&card, body) {
            // DeepSeek a tout dit d'un coup.
        } else if mute, card.kind == .video {
            card.mindTags = store.welcome(await Tagger.settle(labels: await Mindset.watch(labels: card.objects, title: Files.plain(card.title)), vocabulary: store.vocabulary), card)
        } else if card.kind.isPicture || mute {
            card.mindTags = store.welcome(await Tagger.picture(card.objects, text: body.ocr, vocabulary: store.vocabulary), card)
        } else if card.kind != .palette, !card.name.isEmpty, card.phase != .failed {
            let long = text.count > 280, asked = card, whole = body
            let source = await Task.detached(priority: .utility) { Tagger.source(asked, whole) }.value
            if let r = await Tagger.read(source, vocabulary: store.vocabulary) {
                card.mindTags = store.welcome(r.tags, card)
                // Une fiche de catalogue est déjà un résumé : inutile de la résumer encore.
                if long, !body.opening(400).isEmpty { card.tldr = r.tldr }
            } else if long { card.tldr = Mindset.plain(text).tldr; card.mindTags = store.welcome(await Tagger.plain(source, vocabulary: store.vocabulary), card) }
        }
        await entitle(&card, body, seen)
        if card.phase == .fresh { card.phase = .ready }
        merge(card)
    }
    /// DeepSeek, si la personne l'a choisi : une seule question pour les tags, le résumé et, s'il en manque un, le titre. Faux quand il n'a pas répondu : le modèle du Mac prend la suite.
    private func consult(_ card: inout Card, _ body: Corpus, _ words: [(tag: String, count: Int)]? = nil) async -> Bool {
        // Après « C’est dans ton esprit », qui sinon l'effacerait.
        if let say = DeepSeek.Desk.shared.complaint() { Task { try? await Task.sleep(for: .seconds(3)); announce(say, nil) } }
        let seal = "deepseek " + card.id, last = store.db.pref(seal) ?? ""
        guard sendable(card), DeepSeek.Desk.shared.able else { if !last.isEmpty { store.jot(seal, "") }; return false }
        let asked = card, source = await Task.detached(priority: .utility) { Tagger.source(asked, body) }.value, mark = DeepSeek.mark(source, picture: card.cover)
        // Déjà répondu, pour ce contenu exactement : on ne paie pas deux fois.
        if last == mark, !card.mindTags.isEmpty { return true }
        // Trois mots griffonnés n'ont pas de thème.
        guard card.kind.isPicture || (source.title + " " + source.sample).words.count > 3 else { return false }
        let file = card.facts["Fichier"] ?? "", stem = (file as NSString).deletingPathExtension
        let free = !card.named && !card.kind.isWriting && card.kind != .code && !card.media.isEmpty && (card.title.isEmpty || card.title == Names.title(stem) && Names.rough(stem))
        // La couverture dit le titre et l'auteur quand le fichier ne les donne pas. Sinon, elle n'apprend rien.
        let paper = [.book, .pdf].contains(card.kind) && !card.media.isEmpty, mute = paper && (free || card.author.isEmpty) || card.kind == .video && !card.media.isEmpty, shown = !card.cover.isEmpty && (card.kind.isPicture || mute)
        guard let r = await DeepSeek.read(source, title: card.title, file: file, seen: Glossary.tags(card.objects), opening: body.opening(1500), picture: shown ? store.file(card.cover) : nil, vocabulary: words ?? store.vocabulary), !r.tags.isEmpty || !r.title.isEmpty else { if !last.isEmpty { store.jot(seal, "") }; return false }
        if !r.tags.isEmpty { card.mindTags = store.welcome(Tagger.union(card.kind.isPicture ? Glossary.famous(card.objects) : source.given, r.tags, limit: 8), card) }
        if source.long, !r.summary.isEmpty, !body.opening(400).isEmpty { card.tldr = r.summary }
        if free, !r.title.isEmpty { card.title = r.title }
        // Un livre au titre tiré de son fichier reprend le vrai, si c'est bien du même qu'il s'agit.
        else if paper, !card.named, !r.title.isEmpty, DeepSeek.agrees(r.title, [card.title, file, body.opening(1500), body.ocr].joined(separator: " ")) { card.title = r.title }
        if paper, card.author.isEmpty, !r.author.isEmpty { card.author = r.author }
        store.jot(seal, mark); return true
    }
    /// Une adresse, un disque ou une palette disent déjà tout. Une carte cachée ne quitte pas ce Mac.
    private func sendable(_ card: Card) -> Bool { !card.hidden && !card.example && ![.palette, .place, .album, .song, .playlist].contains(card.kind) && (!card.kind.isPicture || !card.cover.isEmpty) }
    /// Vrai quand DeepSeek a déjà rangé cette carte, telle qu'elle est aujourd'hui.
    private func settled(_ card: Card, _ body: Corpus) async -> Bool {
        guard DeepSeek.Desk.shared.able, sendable(card), !card.mindTags.isEmpty, let last = store.db.pref("deepseek " + card.id), !last.isEmpty else { return false }
        let source = await Task.detached(priority: .utility) { Tagger.source(card, body) }.value; return DeepSeek.mark(source, picture: card.cover) == last
    }
    /// Reprend toute la bibliothèque avec DeepSeek, quand on le demande.
    func reconsider() { guard tidying == nil else { return }; store.jot("tagged", "1"); store.jot("rangement", ""); retag(after: 0, afresh: true) }
    /// Où en est cette reprise.
    private(set) var tidying: (done: Int, all: Int)?
    /// Nommer : un nom lisible est remis au propre, un nom de machine cède la place à ce que la carte montre ou raconte. Un titre choisi par la personne ne bouge jamais.
    private func entitle(_ card: inout Card, _ body: Corpus, _ sight: Eye.Sight = .init()) async {
        guard !card.named, !card.example, !card.kind.isWriting, card.kind != .code, !card.media.isEmpty else { return }
        let stem = ((card.facts["Fichier"] ?? "") as NSString).deletingPathExtension
        if !card.title.isEmpty { if card.title == Names.title(stem), Names.rough(stem) { card.title = await Mindset.polish(card.title) }; return }
        if card.kind.isPicture || card.kind == .video { card.title = await Mindset.depict(labels: card.objects, text: card.kind == .video ? "" : body.ocr, headline: card.kind == .video ? "" : sight.headline, share: sight.share) ?? "" }
        else if card.kind != .audio { card.title = await Mindset.entitle(body.opening(2400).clean.isEmpty ? body.ocr : body.opening(2400)) ?? Names.neat(stem) }
        // Rien de reconnaissable : la couleur, elle, est sûre. Sinon il reste le jour où cela a été fait.
        if card.title.clean.isEmpty, card.kind == .image, !card.colors.isEmpty { card.title = "Image \(Pigment.shade(card.colors))" }
        if card.title.clean.isEmpty { card.title = "\(card.kind == .audio ? "Enregistrement" : card.kind.label) du \(Files.born(store.file(card.media)).formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "fr_FR"))))" }
    }
    /// Les cartes gardées sous un nom de machine reçoivent un vrai titre, une seule fois, sans bruit.
    private func rename() {
        guard store.db.pref("titled") != "1" else { return }
        Task {
            try? await Task.sleep(for: .seconds(6))
            for old in store.alive where !old.example && !old.named && !old.media.isEmpty && !old.kind.isWriting && old.kind != .code && old.facts["Fichier"] == nil && Names.title(old.title) != old.title {
                while store.thinking.contains(old.id) || !queue.isEmpty { try? await Task.sleep(for: .seconds(1)) }
                let body = await store.fetch(old.id)
                guard var card = store[old.id], card.title == old.title, !card.named else { continue }
                card.facts["Fichier"] = [card.title, card.facts["format"] ?? ""].filter { !$0.isEmpty }.joined(separator: "."); card.title = Names.title(card.title)
                // Une image est regardée de nouveau : ses anciens mots-clés étaient souvent devinés.
                var sight = Eye.Sight()
                if card.kind.isPicture {
                    let url = store.file(card.cover); sight = await Task.detached(priority: .utility) { Eye.look(url) }.value
                    card.objects = sight.labels
                    card.mindTags = store.welcome(await Tagger.picture(sight.labels, text: sight.text, vocabulary: store.vocabulary), card)
                }
                await entitle(&card, body, sight)
                store.update(card.id) { if $0.title == old.title, !$0.named { $0.title = card.title; $0.facts["Fichier"] = card.facts["Fichier"]; $0.objects = card.objects; if $0.mindTags == old.mindTags { $0.mindTags = card.mindTags } } }
            }
            store.jot("titled", "1")
        }
    }
    private func dress(_ card: inout Card, _ body: inout Corpus) async -> Bool {
        let media = store.db.media
        if card.media.hasSuffix(".epub") {
            let file = card.media, title = card.title
            let (again, text) = await Task.detached(priority: .userInitiated) { await Files.describe(file, media: media, title: title) }.value
            if !again.cover.isEmpty { card.cover = again.cover; card.aspect = again.aspect; card.colors = [] }
            if body.blocks.isEmpty { body.blocks = text.blocks }
        }
        if card.cover.isEmpty, curious, Catalog.covered.contains(card.kind) { await Catalog.dress(&card, media: media) }
        return !card.cover.isEmpty || !body.blocks.isEmpty
    }
    /// Une photo de boutique, sur fond uni : l'objet est détouré et prend ses propres couleurs. Un décor, lui, reste entier. Le fond se rend d'un clic, et ne se retire plus ensuite.
    private func pose(_ id: String, _ card: inout Card) async {
        guard card.kind == .product, !card.cover.isEmpty, card.facts["brut"] == nil, let now = store[id], now.cutout.isEmpty else { return }
        let face = card.cover, url = store.file(face), media = store.db.media
        let p = await Task.detached(priority: .userInitiated) { Eye.pose(url) }.value
        guard store[id]?.cover == face, let png = p.png, let name = try? Store.keep(png, "png", in: media) else { return }
        _ = await ImageBank.shared.load(name, 900)
        withAnimation(.glide) { store.update(id) { c in c.cutout = name; c.facts["pose"] = String(format: "%.3f", p.aspect); if !p.colors.isEmpty { c.colors = p.colors } } }
        if let c = store[id] { card.cutout = c.cutout; card.colors = c.colors; card.facts["pose"] = c.facts["pose"] }
    }
    /// Une autre vue de l'objet devient sa photo.
    func wear(_ id: String, _ file: String) { guard store[id]?.cover != file else { return }; redress(id, file, Eye.aspect(store.file(file)), quiet: true) }
    /// Les objets rangés avant l'étiquette et le socle les reçoivent une fois, sans bruit.
    private func stage() {
        guard store.db.pref("posed") != "1" else { return }
        Task {
            try? await Task.sleep(for: .seconds(4))
            for old in store.alive where old.kind == .product && !old.example && old.phase != .fresh { var c = old; await pose(old.id, &c) }
            store.jot("posed", "1")
        }
    }
    /// La couverture que la personne vient de choisir. Une nouvelle analyse n'y touchera plus.
    func redress(_ id: String, _ file: String, _ aspect: Double, quiet: Bool = false) {
        guard var card = store[id] else { return }
        store.update(id) { $0.lists["dressed"] = [file] }
        card.cover = file; card.aspect = aspect
        Task { await paint(id, card); if card.kind == .product, let c = store[id] { var c = c; await pose(id, &c) }; if !quiet { announce(card.kind == .product ? "Nouvelle photo." : "Nouvelle couverture.", nil) } }
    }
    /// Retour à la couverture que Mind dessine. Les mots lus sur l'ancienne ne valent plus.
    func undress(_ id: String) {
        withAnimation(.glide) { store.update(id) { $0.cover = ""; $0.cutout = ""; $0.colors = []; $0.lists["dressed"] = nil } }
        store.edit(id) { $0.ocr = "" }
    }
    /// Pose une nouvelle couverture et relit ses couleurs, sans toucher au reste.
    private func paint(_ id: String, _ dressed: Card) async {
        _ = await ImageBank.shared.load(dressed.cover, 900)
        let url = store.file(dressed.cover), sight = await Task.detached(priority: .utility) { Eye.look(url) }.value
        withAnimation(.glide) { store.update(id) { $0.cover = dressed.cover; $0.aspect = dressed.aspect; $0.cutout = ""; $0.facts["pose"] = nil; $0.colors = sight.colors; if $0.author.isEmpty { $0.author = dressed.author }; $0.facts.merge(dressed.facts) { mine, _ in mine } } }
        if !sight.print.isEmpty, Self.depth(dressed) == .whole { store.setPrint(id, sight.print) }
        if Self.depth(dressed) != .colors { store.edit(id) { $0.ocr = sight.text } }
    }
    /// Les livres rangés avant que Mind sache lire tous les EPUB retrouvent leur couverture et leur texte. Une seule fois.
    func mend() {
        // Une bibliothèque neuve n'a rien à reprendre. Ce qui arrivera d'un autre Mac l'a déjà été là-bas.
        guard store.cards.values.contains(where: { !$0.example }) else { for (k, v) in ["mended": "2", "tagged": "4", "titled": "1", "seen": "1", "singles": "1", "posed": "1"] { store.db.setPref(k, v) }; return }
        rename(); part(); stage(); study(after: 8); reread()
        guard store.db.pref("mended") != "2" else { retag(); return }
        let books = store.alive.filter { $0.kind == .book && $0.media.hasSuffix(".epub") }.map(\.id), media = store.db.media
        Task {
            for id in books {
                guard var card = store[id] else { continue }
                var body = await store.fetch(id)
                // Les très longs livres étaient coupés en chemin : leur texte est relu en entier, pour que la recherche y trouve tout.
                let file = media.appending(path: card.media), had = body.blocks.count
                let whole = await Task.detached(priority: .utility) { Volume(file)?.blocks() ?? [] }.value
                if whole.count > had + 20 || had == 0 && !whole.isEmpty { body.blocks = whole; store.setBody(id, body) }
                if card.cover.isEmpty, await dress(&card, &body), !card.cover.isEmpty { await paint(id, card) }
            }
            store.db.setPref("mended", "2")
            retag()
        }
    }
    /// Les tags et les titres trouvés avant que Mind ait ses rayons et son dictionnaire sont repris une seule fois, sans bruit, un par un. Ceux que tu as posés ou choisis ne bougent pas.
    private func retag(after wait: Double = 9, afresh: Bool = false) {
        let last = afresh ? "1" : store.db.pref("tagged") ?? ""; guard last != "4", tidying == nil else { return }
        tidying = (0, 0)
        Task {
            defer { tidying = nil }
            // L'ouverture passe d'abord.
            try? await Task.sleep(for: .seconds(wait))
            var vocabulary = store.ownTags, done = Set((afresh ? "" : store.db.pref("rangement") ?? "").components(separatedBy: " "))
            // Les images d'abord : c'est là que l'on se trompait le plus, et là que l'on va le plus vite.
            // Une bibliothèque déjà reprise n'a plus que ses images à montrer au nouveau regard.
            let list = store.alive.sorted(by: { $0.kind.isPicture && !$1.kind.isPicture }).filter { !$0.example && $0.phase != .fresh && $0.kind != .palette && !done.contains($0.id) && (!["2", "3"].contains(last) || $0.kind.isPicture || $0.kind == .product) }
            for (n, first) in list.enumerated() {
                tidying = (n, list.count)
                while store.thinking.contains(first.id) || !queue.isEmpty { try? await Task.sleep(for: .seconds(1)) }
                // Oubliée, cachée ou renommée entre-temps : c'est la carte d'aujourd'hui qui compte.
                guard let old = store[first.id], old.deleted == nil else { continue }
                let body = await store.fetch(old.id); var card = old, sight = Eye.Sight(), fresh: [String]? = nil
                if await settled(old, body) { done.insert(old.id); continue }
                // Ce qu'un objet montre dit aussi ce qu'il est.
                if card.kind == .product, !card.cover.isEmpty { let url = store.file(card.cover); card.objects = await Task.detached(priority: .utility) { Eye.object(url, Eye.look(url).labels) }.value }
                if card.kind.isPicture, !card.cover.isEmpty {
                    let url = store.file(card.cover); sight = await Task.detached(priority: .utility) { Eye.look(url) }.value
                    card.objects = sight.labels
                    // Un titre que le fichier ne donnait pas avait été imaginé.
                    if !card.named, Names.title(((card.facts["Fichier"] ?? "") as NSString).deletingPathExtension).isEmpty, card.facts["Fichier"] != nil { card.title = "" }
                    fresh = await consult(&card, body, vocabulary) ? card.mindTags : await Tagger.picture(sight.labels, text: body.ocr, vocabulary: vocabulary)
                    if card.title.isEmpty { await entitle(&card, body, sight) }
                } else if await consult(&card, body, vocabulary) { fresh = card.mindTags
                } else if ![.audio, .video].contains(card.kind), !card.mindTags.isEmpty || card.kind == .book || card.kind == .pdf {
                    if !card.media.isEmpty { card.author = Names.person(card.author) }
                    let source = await Task.detached(priority: .utility) { [card] in Tagger.source(card, body) }.value; fresh = await Tagger.read(source, vocabulary: vocabulary)?.tags
                }
                if let tags = fresh.map({ store.welcome($0, old) }) {
                    // Rien n'a changé entre-temps, ou seulement des choses qui ne sont pas les tags.
                    store.update(old.id) { c in
                        if c.mindTags == old.mindTags { c.mindTags = tags }; if c.objects == old.objects { c.objects = card.objects }
                        if !c.named, c.title == old.title, !card.title.isEmpty { c.title = card.title }; if c.author == old.author { c.author = card.author }; if c.tldr == old.tldr { c.tldr = card.tldr }; c.tldr = Tagger.direct(c.tldr)
                    }
                    for t in tags { if let i = vocabulary.firstIndex(where: { $0.tag == t }) { vocabulary[i].count += 1 } else { vocabulary.append((t, 1)) } }
                }
                done.insert(old.id); store.jot("rangement", done.joined(separator: " "))
            }
            store.jot("tagged", "4"); store.jot("rangement", "")
        }
    }

    /// Les images rangées avant que Mind lise les affiches et les petits caractères sont lues une fois. Les lieux et la musique y perdent les tags qu'un modèle avait imaginés.
    private func reread() {
        guard store.db.pref("seen") != "1" else { return }
        Task {
            try? await Task.sleep(for: .seconds(5))
            for old in store.alive where !old.example {
                while store.thinking.contains(old.id) || !queue.isEmpty { try? await Task.sleep(for: .seconds(1)) }
                if [.place, .album, .song, .playlist].contains(old.kind) { store.update(old.id) { $0.mindTags = store.welcome(Tagger.given($0), $0) } }
                guard !old.cover.isEmpty, Self.depth(old) != .colors, old.kind != .site else { continue }
                let url = store.file(old.cover), text = await Task.detached(priority: .utility) { Eye.look(url, deep: .words).text }.value
                if text.count > 2 { store.edit(old.id) { $0.ocr = text } }
            }
            store.jot("seen", "1")
        }
    }

    /// Reporte l'analyse sans écraser ce que la personne a modifié entre-temps.
    private func merge(_ new: Card) {
        store.update(new.id) { c in
            let mine = c
            c = new
            c.memo = mine.memo; c.links = mine.links; c.pinned = mine.pinned; c.done = mine.done; c.wanted = mine.wanted || new.wanted && new.kind == .article && mine.facts["Lecture"] == nil && !mine.done; c.hidden = mine.hidden
            c.deleted = mine.deleted; c.touched = mine.touched; c.progress = mine.progress; c.look = mine.look; c.cutout = mine.cutout
            if mine.named { c.title = mine.title; c.named = true }
            // La couverture et le lien ont pu être choisis pendant l'analyse.
            for k in ["lien", "pose", "brut"] { c.facts[k] = mine.facts[k] }; c.lists["dressed"] = mine.lists["dressed"]
            // Les morceaux entiers se cherchent à part, dès que la carte s'ouvre.
            if new.lists["full"] == nil { c.lists["full"] = mine.lists["full"] }
            if let own = mine.dressed, own != new.cover { c.cover = own; c.aspect = mine.aspect; c.colors = mine.colors }
            c.tags = mine.tags + new.tags.filter { t in !mine.tags.contains { $0.folded == t.folded } }
            if mine.kind.isWriting, new.kind == mine.kind { c.text = mine.text; if !mine.title.isEmpty { c.title = mine.title } }
        }
    }
    /// Les disques d'un seul morceau rangés comme des albums deviennent des singles. Une seule fois : ce que la personne choisit ensuite reste.
    private func part() {
        guard store.db.pref("singles") != "1" else { return }
        let found = store.alive.compactMap { c -> Card? in var one = c; one.settle(); return one == c ? nil : one }
        if !found.isEmpty { store.save(found) }
        store.jot("singles", "1")
    }
    /// Prépare l'écoute d'un album ou d'un single quand sa carte s'ouvre : ses extraits, puis ses morceaux entiers.
    func tune(_ id: String) {
        guard curious, let c = store[id], [.album, .song].contains(c.kind), !c.title.isEmpty, !store.thinking.contains(id), !tuned.contains(id) else { return }
        let bits = Tune.of(c).allSatisfy(\.bit.isEmpty), whole = Tune.of(c).allSatisfy(\.full.isEmpty)
        guard bits || whole else { return }
        tuned.insert(id); tuning.insert(id); Jukebox.shared.expect(id)
        Task {
            defer { tuning.remove(id); Jukebox.shared.arrive(store[id], id) }
            var c = c
            if bits, c.kind == .album {
                if c.facts["apple"] == nil { c.facts["apple"] = await Catalog.itunes("\(c.author) \(c.title)", "album", .album, limit: 8).first { $0.title.folded.contains(c.title.folded.prefix(8)) }?.facts["apple"] }
                await Catalog.enrich(&c)
            } else if bits { c.facts["preview"] = await Catalog.itunes("\(c.author) \(c.title)", "song", .song, limit: 8).first { $0.title.folded.contains(c.title.folded.prefix(8)) }?.facts["preview"] }
            c.settle()
            if whole { await Airwaves.dress(&c); c.settle() }
            guard !Tune.of(c).allSatisfy({ !$0.playable }) else { return }
            store.update(id) { $0.lists.merge(c.lists) { _, new in new }; $0.facts.merge(c.facts) { _, new in new }; $0.settle() }
        }
    }
    /// Garde le texte de la page que l'on regarde : connecté, abonné, bandeau fermé, on y voit ce qu'un programme ne voit pas.
    func take(_ page: WebReader.Page?, for id: String) async -> Bool {
        guard let page, page.textLength > 300, var card = store[id] else { announce("Je ne trouve pas d’article sur cette page.", nil); return false }
        var body = await store.fetch(id); body.plain = ""
        await Links.article(&card, page, &body, store.db.media)
        guard let now = store[id] else { return false }
        if !now.done, now.progress == 0 { card.wanted = true }
        if card.title.isEmpty { card.title = page["title"].unescaped }; if card.author.isEmpty, !page["author"].hasPrefix("http") { card.author = page["author"].unescaped }
        if card.facts["shot"] == "1" { card.facts["shot"] = nil; card.cover = card.gallery.first ?? ""; card.gallery = []; card.colors = [] }
        if card.cover.isEmpty, let art = await Net.image(page["image"], into: store.db.media, base: page.url), art.aspect < 2.6 { card.cover = art.file; card.aspect = art.aspect; card.colors = [] }
        card.phase = .ready
        store.setBody(id, body); store.save(card); announce("L’article est dans ton esprit.", nil); ponder(id)
        return true
    }
    func refresh(_ id: String) {
        store.update(id) { c in
            // Une couverture choisie à la main reste.
            c.phase = .fresh; c.colors = []; c.lists["genres"] = nil; if c.media.isEmpty, c.dressed == nil { c.cover = ""; if c.kind == .product { c.cutout = ""; c.gallery = []; for k in ["pose", "Avant", "Stock"] { c.facts[k] = nil } } }
            if !c.url.isEmpty, !c.kind.isWriting, !c.named { c.title = "" }
        }
        if let c = store[id], !c.url.isEmpty, c.media.isEmpty { unread.insert(id) }
        ponder(id)
    }
}
