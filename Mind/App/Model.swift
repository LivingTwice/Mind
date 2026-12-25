import SwiftUI
import Observation
import UniformTypeIdentifiers

/// État de la fenêtre : ce que l'on regarde, ce que l'on cherche, ce qui est ouvert.
@MainActor @Observable
final class Model {
    enum Page: Equatable { case all, spaces, space(String), serendipity }
    enum Panel: Identifiable, Equatable { case catalog, settings, keys, tour, profile, studio(Making), space(Space), cover(String), door(String), quotes(String), harvest(HarvestPanel.Side), export([String], String = ""); var id: String { switch self { case .catalog: "c"; case .studio: "m"; case .settings: "s"; case .keys: "k"; case .tour: "t"; case .profile: "p"; case .space(let s): s.id; case .cover(let c): "v" + c; case .door(let c): "d" + c; case .quotes(let a): "q" + a; case .harvest(let s): "h" + s.rawValue; case .export(let l, let n): "e" + n + (l.first ?? "") + "\(l.count)" } } }
    struct Toast: Equatable, Identifiable { var id = UUID(); var text: String; var card: String?; var undo: [String] = []; var reversible = false }

    @ObservationIgnored let store: Store
    @ObservationIgnored let keeper: Keeper
    @ObservationIgnored let cloud: Cloud
    var profile: Profile { didSet { guard profile != oldValue else { return }; Accent.shared.name = profile.accent; if let d = try? JSONEncoder().encode(profile) { store.jot("profile", String(decoding: d, as: UTF8.self)) }; if !adopting { cloud.touch() } } }

    var page = Page.all { didSet { if page != oldValue { selection = []; if page != .all, !isSpace { query = Query() }; refresh() } } }
    var query = Query() { didSet { if query != oldValue { refresh(); wander() } } }
    var searching = false
    private(set) var results: [Card] = []
    /// Cartes voisines par le sens, seulement quand rien ne correspond, et ce qu'on en dit.
    private(set) var kin: [Card] = []
    private(set) var kinship = ""
    /// Cartes qui ne font que parler de ce que l'on cherche, passage à l'appui.
    private(set) var mentions: [Store.Mention] = []
    var unfolded = false
    /// Ce qu'il faut savoir des résultats : un début de mot, une faute corrigée.
    private(set) var remark: String?
    /// Les autres sens du mot tapé : une couleur, une date.
    private(set) var readings: [Token] = []
    /// La période que la phrase tapée désigne, montrée avant même d'être validée.
    private(set) var when: Token?
    private(set) var seeking = false
    @ObservationIgnored private var finding = Store.Finding()
    @ObservationIgnored private var mended: String?
    /// Le mot à retrouver dans le livre que l'on ouvre.
    @ObservationIgnored private var quest: String?
    var opened: String?
    var focus: String?
    /// Les images dont on suit la vibe, de la première à celle que l'on regarde.
    var trail: [String] = []
    @ObservationIgnored private(set) lazy var vibes = Vibe(store)
    /// Compose le mur de ce qui ressemble à cette image, ou repart d'une autre.
    func vibe(_ id: String) {
        guard let c = store[id], Vibe.visible(c) else { return }
        composing = false; searching = false; selection = []; panel = nil
        if opened != nil { if trail.isEmpty { closeThen { withAnimation(.glide) { self.trail = [id] } }; return }; opened = nil }
        withAnimation(.glide) { if let i = trail.firstIndex(of: id) { trail = Array(trail[...i]) } else { trail.append(id) } }
    }
    func unvibe() { withAnimation(.glide) { if !trail.isEmpty { trail.removeLast() } } }
    var selection: Set<String> = []
    /// Le menu du clic droit, et les zones qui savent y répondre.
    var aside: Aside?
    @ObservationIgnored var grounds: [String: (CGPoint) -> Aside.About?] = [:]
    @ObservationIgnored var asideKey: ((NSEvent) -> Bool)?
    @ObservationIgnored var asideTyping = false
    func selectAll() { withAnimation(.settle) { selection = Set(results.map(\.id)) } }
    var dragging: String?
    var toast: Toast?
    var panel: Panel?
    /// L'onglet des réglages, gardé d'une ouverture à l'autre.
    var tab = "Apparence"
    /// L'étape de la visite. Quittée en route, elle reprend là.
    var stop = Stop.hello
    /// Le geste montré à cette étape.
    var showing = 0
    func tour(to s: Stop, _ i: Int = 0) { withAnimation(.glide) { stop = s; showing = i } }
    func tour(_ by: Int) { if let s = Stop(rawValue: stop.rawValue + by) { tour(to: s) } }
    /// Tout premier lancement : la visite se présente d'elle-même, une seule fois.
    func greet() { if store.db.pref("tour") == "due" { tour(to: .hello); panel = .tour } }
    func toured() { store.jot("tour", "seen") }
    var dropping = false
    /// Où se trouve le pointeur pendant un dépôt, et combien d'éléments il porte.
    var dropPoint = CGPoint.zero
    var dropCount = 1
    /// Vrai quand le geste apporte une image à la carte ouverte : elle en change.
    var refacing = false
    /// Vrai quand le geste apporte son fichier au livre ouvert.
    var fitting = false
    /// L'atelier, quand il attend une image.
    @ObservationIgnored var dresser: ((Data) -> Void)?
    @ObservationIgnored var leaving: Task<Void, Never>?
    /// Cadre du signe de Mind : les cartes qui n'ont pas de place visible y entrent.
    var door = CGRect(x: 23, y: 74, width: 26, height: 26)
    var locked = false
    var composing = false
    /// Hauteur du texte en cours dans la feuille de l'accueil.
    var written: CGFloat = 0
    var stackPick = -1
    /// Tag en cours de renommage dans les réglages. Échap l'abandonne sans fermer le panneau.
    var renaming: String?
    var direction = 1

    /// Lecture plein cadre, page vivante et fermeture en cours de la carte ouverte.
    var reading = false
    /// Les commandes s'effacent pendant qu'on lit, et reviennent dès qu'on remonte ou qu'on approche du haut.
    var hushed = false
    var live = false
    /// Le livre ouvert en lecture, s'il y en a un.
    var folio: (any Tome)? { didSet { if let f = folio, let q = quest { quest = nil; f.words = q; f.drawer = .search } } }
    var closing = false
    @ObservationIgnored var locators: [String: (String) -> CGRect?] = [:]
    @ObservationIgnored var origin: CGRect?
    @ObservationIgnored private var hunt: Task<Void, Never>?
    @ObservationIgnored private var fade: Task<Void, Never>?
    @ObservationIgnored private var revert: (() -> Void)?

    // Préférences
    var density: Double { didSet { save(density, "density") } }
    var minimal: Bool { didSet { save(minimal, "minimal") } }
    var face: NoteFace { didSet { save(face.rawValue, "noteFace") } }
    var look: String { didSet { save(look, "look"); DispatchQueue.main.async { [self] in applyLook() } } }
    var sound: Bool { didSet { save(sound, "sound") } }
    var glow: Bool { didSet { save(glow, "glow") } }
    /// La fenêtre prend toute la place disponible à chaque ouverture.
    var wide: Bool { didSet { save(wide, "wide") } }
    var lock: Bool { didSet { save(lock, "lock") } }
    var hotkey: Bool { didSet { save(hotkey, "hotkey") } }
    /// Fenêtre fermée, Mind reste dans la barre des menus : la barre, le nid et les raccourcis répondent toujours.
    var resident: Bool { didSet { save(resident, "resident") } }
    /// La petite place qui s'ouvre en haut de l'écran quand on fait glisser quelque chose.
    var nest: Bool { didSet { save(nest, "nest") } }
    /// Montre la fenêtre, d'où qu'on l'appelle.
    @ObservationIgnored var front: () -> Void = {}
    /// Dit au-dessus des autres apps ce que la fenêtre ne peut pas montrer.
    @ObservationIgnored var abroad: (String, String?) -> Void = { _, _ in }
    /// Jusqu'à quand se taire dehors, parce qu'un autre l'a déjà dit ou que la fenêtre le montre.
    @ObservationIgnored var silent = Date.distantPast
    var chime: Bool { didSet { save(chime, "chime") } }
    var curious: Bool { didSet { save(curious, "curious"); keeper.curious = curious } }
    private func save(_ v: Any, _ key: String) { UserDefaults.standard.set(v, forKey: key); if !adopting { cloud.touch() } }
    /// Vrai pendant qu'arrivent les réglages d'un autre Mac : ils ne repartent pas aussitôt.
    @ObservationIgnored private var adopting = false
    /// Les goûts voyagent. Ce qui tient à un Mac reste dessus : taille des cartes, verrou, raccourci, ouverture à la connexion.
    private var traits: [String: Jot] { ["look": .text(look), "noteFace": .text(face.rawValue), "glow": .flag(glow), "minimal": .flag(minimal), "chime": .flag(chime), "sound": .flag(sound), "curious": .flag(curious)] }
    private func adopt(_ f: [String: Jot]) {
        func set<T: Equatable>(_ path: ReferenceWritableKeyPath<Model, T>, _ v: T?) { if let v, v != self[keyPath: path] { self[keyPath: path] = v } }
        set(\.look, f["look"]?.text); set(\.face, f["noteFace"]?.text.flatMap(NoteFace.init)); set(\.glow, f["glow"]?.flag); set(\.minimal, f["minimal"]?.flag)
        set(\.chime, f["chime"]?.flag); set(\.sound, f["sound"]?.flag); set(\.curious, f["curious"]?.flag)
    }

    init(_ store: Store) {
        self.store = store
        keeper = Keeper(store); cloud = Cloud(store)
        profile = store.db.pref("profile").flatMap { try? JSONDecoder().decode(Profile.self, from: Data($0.utf8)) } ?? Profile()
        let d = UserDefaults.standard
        d.register(defaults: ["density": 250.0, "minimal": false, "sound": true, "glow": true, "hotkey": true, "curious": true, "chime": true, "wide": true, "resident": true, "nest": true])
        density = d.double(forKey: "density"); minimal = d.bool(forKey: "minimal")
        face = NoteFace(rawValue: d.string(forKey: "noteFace") ?? "") ?? .serif
        look = d.string(forKey: "look") ?? "system"; sound = d.bool(forKey: "sound"); glow = d.bool(forKey: "glow")
        lock = d.bool(forKey: "lock"); hotkey = d.bool(forKey: "hotkey"); curious = d.bool(forKey: "curious")
        chime = d.bool(forKey: "chime"); wide = d.bool(forKey: "wide"); resident = d.bool(forKey: "resident"); nest = d.bool(forKey: "nest")
        keeper.curious = curious
        keeper.scene = { [weak self] in
            guard let self, opened == nil, focus == nil, !locked, page != .serendipity, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                  let w = NSApp.windows.first(where: { $0.identifier?.rawValue == "main" }), w.isVisible, !w.isMiniaturized, w.occlusionState.contains(.visible) || rehearsing else { return nil }
            return w.contentView?.bounds.size
        }
        keeper.arrived = { [weak self] in Chime.shared.land(audible: self?.chime == true) }
        Jukebox.shared.trouble = { [weak self] in self?.say("Rien ne vient. Vérifie ta connexion.") }
        Jukebox.shared.learn = { [weak self] id, i, full in self?.store.update(id) { c in if c.lists["full"]?.indices.contains(i) == true { c.lists["full"]![i] = full } } }
        keeper.announce = { [weak self] text, card in
            guard let self else { return }; say(text, card)
            if Date() > silent, !(NSApp.isActive && NSApp.windows.contains { $0.identifier?.rawValue == "main" && $0.isVisible && !$0.isMiniaturized }) { abroad(text, card) }
        }
        Accent.shared.name = profile.accent
        cloud.traits = { [weak self] in (self?.traits ?? [:], self?.profile ?? Profile()) }
        cloud.adopt = { [weak self] f, p in
            guard let self else { return }; adopting = true; defer { adopting = false }
            withAnimation(.glide) { if let f { self.adopt(f) }; if let p, p != self.profile { self.profile = p } }
        }
        locked = lock
        refresh()
        store.ready = { [weak self] in guard let self, !query.isEmpty else { return }; refresh(); wander() }
    }
    /// Le jour et la nuit se fondent l'un dans l'autre. Au tour de boucle suivant, pour ne jamais couper une transition en cours.
    func applyLook() {
        if let layer = NSApp.windows.first(where: { $0.identifier?.rawValue == "main" && $0.isVisible })?.contentView?.layer {
            let fade = CATransition(); fade.type = .fade; fade.duration = 0.5; fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(fade, forKey: "look")
        }
        NSApp.appearance = look == "light" ? NSAppearance(named: .aqua) : look == "dark" ? NSAppearance(named: .darkAqua) : nil
    }

    var isSpace: Bool { if case .space = page { true } else { false } }
    var space: Space? { if case .space(let id) = page { store.spaces.first { $0.id == id } } else { nil } }
    var isHome: Bool { page == .all && query.isEmpty }

    /// Vrai pendant un défilement rapide : le fond animé attend.
    private(set) var moving = false
    @ObservationIgnored private var settle: Task<Void, Never>?
    /// Tant que la page file, aucune carte ne s'éveille sous le pointeur : celle qui s'y trouve à l'arrêt s'éveillera seule.
    @ObservationIgnored private(set) var rolling = false
    @ObservationIgnored var under: (id: String, wake: () -> Void)?
    /// Vrai entre le premier et le dernier mouvement des doigts ou de la molette, élan compris.
    @ObservationIgnored var gliding = false { didSet { if gliding { moved() } } }
    @ObservationIgnored private var last = ContinuousClock.now
    func moved() {
        last = .now; rolling = true
        guard settle == nil else { return }
        moving = true
        settle = Task {
            while gliding || ContinuousClock.now - last < .milliseconds(110) { try? await Task.sleep(for: .milliseconds(40)) }
            rolling = false; under?.wake(); under = nil
            // Le fond animé attend un peu plus : on défile souvent par petits coups.
            while !rolling, ContinuousClock.now - last < .milliseconds(420) { try? await Task.sleep(for: .milliseconds(60)) }
            settle = nil
            if rolling { moved() } else { moving = false }
        }
    }

    /// Pendant un gros import, la grille se réarrange par petits groupes plutôt qu'à chaque arrivée.
    func changed() {
        guard keeper.incoming > 4 else { late?.cancel(); late = nil; refresh(glide: true); return }
        if late == nil { late = Task { try? await Task.sleep(for: .milliseconds(240)); if !Task.isCancelled { late = nil; refresh(glide: true) } } }
    }
    @ObservationIgnored private var late: Task<Void, Never>?
    func refresh(glide: Bool = false) {
        // Le dernier mot peut n'être qu'un début, tant qu'aucune espace ne le ferme.
        let typing = query.text.last.map { !$0.isWhitespace && $0 != "\"" && $0 != "»" } ?? false
        finding = store.seek(mended.map { Query(tokens: query.tokens, text: $0) } ?? query, in: space, typing: typing)
        // Une écriture qui ne change rien à l'écran ne réveille personne.
        let found = finding.cards
        if found != results { if glide, found.map(\.id) != results.map(\.id) { withAnimation(.glide) { results = found } } else { results = found } }
        if readings != finding.readings { readings = finding.readings }
        if when != finding.when { withAnimation(.settle) { when = finding.when } }
        if let id = opened, store[id] == nil { opened = nil }
    }
    /// Après une pause dans la frappe : les passages qui en parlent, puis, si rien n'existe, une correction ou des idées voisines.
    private func wander() {
        hunt?.cancel()
        if !kin.isEmpty { kin = [] }; if !mentions.isEmpty { mentions = [] }; if remark != nil { remark = nil }; if unfolded { unfolded = false }
        if mended != nil { mended = nil; refresh() }
        guard !finding.ask.isEmpty else { seeking = false; return }
        seeking = true
        hunt = Task {
            defer { if !Task.isCancelled { seeking = false } }
            try? await Task.sleep(for: .milliseconds(140)); guard !Task.isCancelled else { return }
            var heard = await store.mentions(finding); guard !Task.isCancelled else { return }
            if !heard.isEmpty || !results.isEmpty { withAnimation(.glide) { mentions = heard; seeking = false } }
            try? await Task.sleep(for: .milliseconds(360)); guard !Task.isCancelled else { return }
            let typed = query.text.clean
            if finding.start { withAnimation(.glide) { remark = "Rien d’exact pour « \(typed) ». Ce qui commence ainsi :" }; return }
            guard results.isEmpty, heard.isEmpty else { return }
            if let fix = store.mend(finding) {
                mended = fix.text; withAnimation(.glide) { refresh() }
                heard = await store.mentions(finding); guard !Task.isCancelled else { return }
                if results.isEmpty && heard.isEmpty { mended = nil; refresh() } else { withAnimation(.glide) { mentions = heard; remark = "Rien pour « \(fix.was) ». Voici « \(fix.now) » :" }; return }
            }
            let some = store.partly(finding)
            if !some.isEmpty { withAnimation(.glide) { kin = some; kinship = "Rien ne réunit tous ces mots. Au plus près :" }; return }
            guard store.sensible(finding) else { return }
            var near = store.akin(finding.ask.terms.flatMap { Lexicon.near($0.raw) }, finding)
            if near.isEmpty { let family = await Mindset.family(typed); guard !Task.isCancelled else { return }; near = store.akin(family, finding) }
            if !near.isEmpty { withAnimation(.glide) { kin = Array(near.prefix(12)); kinship = "Rien d’exact. Dans le même esprit :" } }
        }
    }
    /// Entrée : ce que l'on a tapé devient un jeton et l'on continue à creuser. Ce qui est montré ne change jamais, sauf une catégorie qui en remplace une autre.
    func commit() {
        let parsed = Query.parse(query.text), shown = Set(results.map(\.id))
        var next = query
        for t in parsed.tokens { next.add(t) }
        next.text = parsed.text
        let words = parsed.text.split(separator: " ").map(String.init)
        if mended == nil, !parsed.text.contains("||") {
            // « chats décembre 2024 » : la date devient un jeton, les chats restent à creuser.
            for d in Query.dates(parsed.text) {
                var q = next; q.text = d.rest; q.add(d.token)
                if shown.isEmpty || Set(store.search(q, in: space).map(\.id)) == shown { next = q; break }
            }
        }
        if next.text == parsed.text, words.count == 1, mended == nil {
            for t in [Query.lone(words[0]), store.tagCounts.first { $0.tag.folded == words[0].folded }.map { .tag($0.tag) }].compactMap({ $0 }) {
                var q = next; q.text = ""; q.add(t)
                if shown.isEmpty || Set(store.search(q, in: space).map(\.id)) == shown { next = q; break }
            }
        }
        guard next != query else { return }
        withAnimation(.settle) { query = next }
    }
    func seek(_ token: Token) {
        withAnimation(.glide) { opened = nil; if !isSpace { page = .all }; query = Query(tokens: [token]) }
    }

    func say(_ text: String, _ card: String? = nil, undo: [String] = [], revert: (() -> Void)? = nil) {
        self.revert = revert
        withAnimation(.glide) { toast = Toast(text: text, card: card, undo: undo, reversible: revert != nil || !undo.isEmpty) }
        fade?.cancel()
        fade = Task { try? await Task.sleep(for: .seconds(undo.isEmpty && revert == nil ? 2.8 : 6)); if !Task.isCancelled { withAnimation(.glide) { toast = nil } } }
    }
    func forget(_ ids: [String]) {
        store.forget(ids); selection = []
        withAnimation(.glide) { refresh() }
        say(ids.count == 1 ? "Oublié." : "\(ids.count) cartes oubliées.", undo: ids)
    }
    func undo() {
        guard let t = toast, t.reversible else { return }
        if let revert { withAnimation(.glide) { revert() } } else { store.recall(t.undo) }
        revert = nil
        withAnimation(.glide) { refresh(); toast = nil }
    }

    // MARK: Tags

    /// Depuis les réglages : ferme le panneau et montre toutes les cartes qui portent ce tag.
    func visit(tag: String) { withAnimation(.glide) { panel = nil; opened = nil; page = .all; query = Query(tokens: [.tag(tag)]) } }
    func rename(tag: String, to new: String) {
        let before = withAnimation(.settle) { renaming = nil; return store.rename(tag: tag, to: new) }
        say("#\(tag) devient #\(new).", revert: { [store] in store.retag(before) })
    }
    func drop(tag: String) {
        let before = withAnimation(.settle) { store.rename(tag: tag, to: "") }
        say("#\(tag) retiré de \(before.count) carte\(before.count > 1 ? "s" : "").", revert: { [store] in store.retag(before) })
    }
    func open(_ id: String, from rect: CGRect? = nil) {
        guard store[id] != nil else { return }
        composing = false; searching = false; reading = false; live = false; closing = false
        if opened != nil { withAnimation(.glide) { opened = id }; return }
        origin = rect ?? locate(id); opened = id
    }
    /// Ouvre une carte qui en parle. Un livre s'ouvre en lecture, sur tous ses passages.
    /// Les mots cherchés, sous toutes leurs formes : une image sait alors où les montrer.
    var sought: [Recall.Trace] { finding.ask.isEmpty ? [] : store.forms(finding) }
    @ObservationIgnored var seen = 0
    /// Le texte de l'image ouverte se choisit à la souris.
    var wording = false
    func open(_ m: Store.Mention, from rect: CGRect?) {
        let book = m.pages && [.book, .pdf].contains(m.card.kind) && [".epub", ".pdf"].contains { m.card.media.hasSuffix($0) }
        quest = book ? m.excerpt.word : nil; open(m.card.id, from: rect); if m.pages, m.card.isReadable { reading = true }
    }
    /// Où se trouve la carte à l'écran, pour l'y ramener à la fermeture.
    func locate(_ id: String) -> CGRect? { locators.values.lazy.compactMap { $0(id) }.first }
    func close() { if reading || live { withAnimation(.glide) { reading = false; live = false } } else { closing = true } }
    func step(_ by: Int) {
        guard let id = opened, let i = results.firstIndex(where: { $0.id == id }), results.indices.contains(i + by) else { return }
        direction = by
        withAnimation(.glide) { reading = false; live = false; opened = results[i + by].id }
    }
    func seekText(_ s: String) { seek(Token(form: .text, value: s, label: s)) }
    func closeThen(_ next: @escaping () -> Void) {
        close()
        Task { try? await Task.sleep(for: .milliseconds(420)); withAnimation(.glide) { next() } }
    }
    /// Un passage surligné vit dans l'article et devient aussi une carte.
    @discardableResult func highlight(_ raw: String, in card: Card, page: Int? = nil) -> String? {
        let text = raw.clean
        guard text.count > 1 else { return nil }
        if let had = store.passage(text, of: card.id) { return had.id }
        store.edit(card.id) { if !$0.marks.contains(text) { $0.marks.append(text) } }
        var h = Card(.highlight); h.text = text; h.title = card.name; h.author = card.author; h.url = card.url; h.links = [card.id]; h.colors = card.colors; h.phase = .ready; h.example = card.example
        if let page { h.facts["Page"] = "\(page)" }
        keeper.admit(h, space?.id, true)
        say("Passage gardé.", h.id); return h.id
    }
    func unhighlight(_ text: String, in card: Card) {
        store.edit(card.id) { $0.marks.removeAll { $0 == text } }
        store.forget(store.alive.filter { $0.kind == .highlight && $0.links.contains(card.id) && $0.text == text }.map(\.id))
    }
    func pin(_ card: Card) {
        if card.pinned != nil { withAnimation(.glide) { store.update(card.id) { $0.pinned = nil } }; return }
        guard store.pinned.count < Store.shelf else { say("Huit choses en tête, c’est déjà beaucoup."); return }
        withAnimation(.glide) { store.pin(card.id) }
    }
    func copy(_ text: String) {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string); say("Copié.")
    }
    func copyImage(_ card: Card) {
        let file = card.cutout.isEmpty ? (card.kind.isPicture && !card.media.isEmpty ? card.media : card.cover) : card.cutout
        guard !file.isEmpty, let image = NSImage(contentsOf: store.file(file)) else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([image]); say("Image copiée.")
    }
    func pickFiles() {
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.canChooseDirectories = true; p.message = "Choisis ce que tu veux garder"; p.prompt = "Garder"
        let take: (NSApplication.ModalResponse) -> Void = { [self] r in
            guard r == .OK else { return }
            // La feuille se replie d'abord : les fichiers entrent sur une scène dégagée.
            Task { try? await Task.sleep(for: .milliseconds(260)); keeper.keep(files: p.urls, space: space?.id) }
        }
        if let w = NSApp.windows.first(where: { $0.identifier?.rawValue == "main" && $0.isVisible }) { p.beginSheetModal(for: w, completionHandler: take) } else { take(p.runModal()) }
    }
    /// Vrai quand la fenêtre se voit : une scène animée attend sinon.
    var watched: Bool { rehearsing || NSApp.windows.contains { $0.identifier?.rawValue == "main" && $0.occlusionState.contains(.visible) } }
    /// Une répétition scriptée tourne souvent derrière d'autres fenêtres : elle montre quand même les arrivées.
    private var rehearsing: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["MIND_SCRIPT"] != nil
        #else
        false
        #endif
    }
    /// Ferme l'atelier et montre la grille où la nouvelle carte va se poser.
    func welcome(_ target: String?) {
        withAnimation(.glide) {
            panel = nil; opened = nil; searching = false
            if space == nil || space?.id != target { page = .all }
            query = Query()
        }
    }
    /// Choisit une image sur le disque pour la donner à une carte.
    func pickCover(_ id: String) { let p = NSOpenPanel(); p.allowedContentTypes = [.image]; p.prompt = "Choisir"; if p.runModal() == .OK, let u = p.url { reface(id, with: u) } }
    /// Choisit le fichier d'un livre dont on n'avait que la fiche, puis l'ouvre.
    func pickBook(_ id: String) {
        let p = NSOpenPanel(); p.allowedContentTypes = [.epub, .pdf]; p.prompt = "Lire"; p.message = "Choisis l’EPUB ou le PDF de ce livre"
        if p.runModal() == .OK, let u = p.url { fit(id, with: u) }
    }
    func fit(_ id: String, with file: URL) { Task { if await keeper.attach(file, to: id), opened == id { withAnimation(.glide) { reading = true } } } }
    /// Ce qu'emporte une carte que l'on déplace. Le type privé la distingue d'un import.
    static func parcel(_ id: String) -> NSItemProvider {
        let p = NSItemProvider(object: id as NSString)
        p.registerDataRepresentation(forTypeIdentifier: UTType.mindCard.identifier, visibility: .ownProcess) { done in done(Data(id.utf8), nil); return nil }
        return p
    }
    /// Remplace le visuel d'une carte.
    func reface(_ id: String, with url: URL) { if let d = try? Data(contentsOf: url) { reface(id, data: d) } }
    func reface(_ id: String, data: Data) {
        guard let ext = data.imageExtension, let name = try? Store.keep(data, ext, in: store.db.media) else { say("Ce fichier n’est pas une image."); return }
        guard store[id]?.kind.isPicture == true else { keeper.redress(id, name, Eye.aspect(store.file(name))); return }
        store.update(id) { $0.cover = name; $0.cutout = ""; $0.colors = []; $0.aspect = Eye.aspect(store.file(name)); $0.media = name }
        keeper.ponder(id); say("Nouveau visage.")
    }
    func cut(_ id: String) {
        guard let c = store[id], !c.cover.isEmpty else { return }
        if !c.cutout.isEmpty { withAnimation(.glide) { store.update(id) { $0.cutout = ""; if $0.kind == .product { $0.facts["brut"] = "1"; $0.facts["pose"] = nil } } }; return }
        let url = store.file(c.cover), media = store.db.media
        Task {
            let data = await Task.detached { Eye.cutout(url) }.value
            guard let data, let name = try? Store.keep(data, "png", in: media) else { say("Aucun sujet net à détourer."); return }
            let shape = Eye.aspect(store.file(name)); withAnimation(.glide) { store.update(id) { $0.cutout = name; if $0.kind == .product { $0.facts["brut"] = nil; $0.facts["pose"] = String(format: "%.3f", shape) } } }
        }
    }
    /// Le seul geste sans retour : il se confirme toujours.
    func erase(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        let a = NSAlert(); a.alertStyle = .warning
        a.messageText = ids.count > 1 ? "Effacer ces \(ids.count) cartes pour de bon ?" : "Effacer « \((store[ids[0]]?.name ?? "cette carte").clipped(60)) » pour de bon ?"
        a.informativeText = ids.count > 1 ? "Leurs fichiers partent avec elles. Rien ne pourra les ramener." : "Ses fichiers partent avec elle. Rien ne pourra la ramener."
        a.addButton(withTitle: "Effacer").hasDestructiveAction = true; a.addButton(withTitle: "Garder").keyEquivalent = "\u{1b}"
        a.buttons[0].keyEquivalent = ""
        guard a.runModal() == .alertFirstButtonReturn else { return }
        store.erase(ids); selection.subtract(ids)
    }
    func newNote(_ text: String = "") {
        var c = Card(.note); c.text = text; c.phase = .ready
        store.save(c); if let space { store.assign(c.id, to: space.id, true) }
        refresh(); focus = c.id
    }
    /// Un ouvrage à écrire. Il s'ouvre sur sa première page.
    func newBook(_ title: String = "", author: String? = nil, tags: [String] = [], in room: String? = nil, form: Form = .book, leaves: [Manuscript.Leaf] = []) {
        var c = Card(.manuscript, title); c.phase = .ready; c.author = author ?? profile.name; c.tags = tags; c.named = !title.isEmpty; c.facts["Forme"] = form.label
        let b = leaves.isEmpty && form == .book ? Manuscript.fresh() : Manuscript(form, leaves: leaves, language: Self.tongue(leaves.map(\.text).joined(separator: "\n")))
        store.save(c); store.setBody(c.id, Corpus(book: b)); store.flush(); if let s = room ?? space?.id { store.assign(c.id, to: s, true) }
        panel = nil; opened = nil; refresh(); focus = c.id
    }
    /// Des notes deviennent les chapitres d'un même ouvrage, dans l'ordre où elles sont nées. Les notes, elles, restent.
    func gather(_ ids: [String], _ form: Form = .book) {
        let list = ids.compactMap { store[$0] }.filter { [.note, .quote, .highlight].contains($0.kind) }.sorted { $0.created < $1.created }; guard !list.isEmpty else { return }
        let go = { self.selection = []; self.newBook(form: form, leaves: list.map { Self.chapter($0) }) }; if opened != nil { closeThen(go) } else { go() }
    }
    static func chapter(_ c: Card) -> Manuscript.Leaf {
        var lines = c.text.components(separatedBy: "\n"), title = c.title.clean
        if title.isEmpty, let f = lines.first, Outline.Row(f).style == .heading { title = Outline.Row(f).text.stripped.clean; lines.removeFirst() }
        return Manuscript.Leaf(.chapter, title, lines.joined(separator: "\n").trimmingCharacters(in: .newlines))
    }
    func append(_ c: Card, to book: String) { let l = Self.chapter(c); if let d = Desk.current, d.id == book, focus == book { d.insert([l]); return }; store.edit(book) { var b = $0.book ?? .fresh(); b.add(.chapter, l.title, l.text, after: b.live.last { $0.role.body }?.id); $0.book = b }; say("Ajouté à « \((store[book]?.name ?? "").clipped(40)) ».", book) }
    /// Depuis une autre app : la fenêtre se montre, sur cette carte ou sur ce que l'on cherche.
    func reveal(_ id: String) { front(); panel = nil; focus = nil; open(id) }
    func reveal(words: String) { front(); withAnimation(.glide) { opened = nil; panel = nil; focus = nil; page = .all; query = Query(text: words) } }
    /// Entrée des liens mind:// — une page web ne peut que proposer, jamais enregistrer seule.
    func handle(_ url: URL, suggest: (String) -> Void) {
        guard url.scheme == "mind" else { return }
        let items = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { a, _ in a }
        switch url.host() {
        case "card": if store[url.lastPathComponent] != nil { front(); open(url.lastPathComponent) }
        case "search": reveal(words: items["q"] ?? "")
        case "save":
            // Le navigateur a la vraie page sous les yeux, même quand le site se ferme aux programmes : ce qu'il y a lu complète la fiche.
            if let u = items["url"]?.webURL { keeper.tips = [Identity.clean(u).absoluteString: items.filter { ["title", "image", "by", "isbn", "price", "brand", "sells"].contains($0.key) && !$0.value.clean.isEmpty && $0.value.count < 1200 }] }
            suggest([items["text"], items["url"]].compactMap { $0?.clean }.first { !$0.isEmpty }.map { t in items["text"]?.clean.isEmpty == false && items["url"] != nil ? "« \(t.clipped(4000)) »\n\(items["url"]!)" : t } ?? "")
        default: break
        }
    }
}
