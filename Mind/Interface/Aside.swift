import SwiftUI

/// Ce que l'on demande d'un clic droit : une carte, plusieurs, un espace, ou la page elle-même.
struct Aside: Equatable {
    enum About: Equatable { case card(String), cards([String]), space(String), page }
    var about: About, at: CGPoint, id = UUID()
}

/// Un geste possible. Sa lettre le déclenche tant que le menu est ouvert.
@MainActor struct Act: Identifiable {
    var id: String { title }
    let title: String, symbol: String
    var key = "", hint = "", on = false, grave = false, stays = false
    var inner: [Act] = []
    var run: () -> Void = {}
}

extension Model {
    /// Cherche ce qui se trouve sous le pointeur. Rend faux quand le clic droit appartient au texte ou à une autre vue.
    func summon(_ p: CGPoint) -> Bool {
        guard panel == nil, focus == nil, !locked, !reading, !live else { return false }
        let here = grounds.filter { $0.key.hasPrefix("detail") == (opened != nil) && $0.key.hasPrefix("promenade") == (opened == nil && page == .serendipity) }.values.lazy.compactMap { $0(p) }.first
        guard var about = here ?? (opened == nil && p.x > 74 && (page == .all || isSpace) ? .page : nil) else { return false }
        if case .card(let id) = about, selection.contains(id), selection.count > 1 { about = .cards(results.map(\.id).filter(selection.contains)) }
        withAnimation(.quick) { aside = Aside(about: about, at: p) }
        return true
    }
    func dismiss() { withAnimation(.easeOut(duration: 0.12)) { aside = nil } }

    func save(file: String, as name: String) {
        let from = store.file(file), p = NSSavePanel()
        p.nameFieldStringValue = name.replacingOccurrences(of: "/", with: "-").clipped(90) + "." + from.pathExtension
        guard p.runModal() == .OK, let to = p.url else { return }
        do { if FileManager.default.fileExists(atPath: to.path) { try FileManager.default.removeItem(at: to) }; try FileManager.default.copyItem(at: from, to: to); say("Enregistré.") } catch { say("Impossible d’enregistrer ici.") }
    }
    func share(_ items: [Any], at p: CGPoint) {
        guard !items.isEmpty, let v = NSApp.mainWindow?.contentView else { return }
        NSSharingServicePicker(items: items).show(relativeTo: NSRect(x: p.x, y: v.isFlipped ? p.y : v.bounds.height - p.y, width: 1, height: 1), of: v, preferredEdge: .maxY)
    }
}

/// Zone qui répond au clic droit.
struct Ground: ViewModifier {
    @MainActor final class Box { var rect = CGRect.zero }
    let key: String, about: Aside.About
    @Environment(Model.self) private var model
    @State private var box = Box()
    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.rect = $0 }
            .onAppear { lay() }.onChange(of: about) { lay() }.onDisappear { model.grounds[key] = nil }
            .accessibilityAction(named: "Actions") { _ = model.summon(CGPoint(x: box.rect.midX, y: box.rect.midY)) }
    }
    private func lay() { model.grounds[key] = { [box, about] in box.rect.contains($0) ? about : nil } }
}
extension View { func ground(_ key: String, _ about: Aside.About) -> some View { modifier(Ground(key: key, about: about)) } }

// MARK: Ce que l'on peut faire

@MainActor private struct Offer {
    var title = "", under = "", cover: Card?
    var quick: [Act] = [], groups: [[Act]] = [], ids: [String] = []

    init(_ about: Aside.About, _ m: Model, at p: CGPoint) {
        switch about {
        case .card(let id): if let c = m.store[id] { c.deleted == nil ? card(c, m, p) : lost(c, m) }
        case .cards(let list): several(list, m)
        case .space(let id): if let s = m.store.spaces.first(where: { $0.id == id }) { space(s, m) }
        case .page: page(m)
        }
    }

    private mutating func card(_ c: Card, _ m: Model, _ p: CGPoint) {
        title = c.name; under = [c.kind == .manuscript ? c.facts["Forme"] ?? c.kind.label : c.kind.label, c.author].filter { !$0.isEmpty }.joined(separator: " · "); cover = c; ids = [c.id]
        var vibe: Act?
        let store = m.store, web = c.way.isEmpty ? nil : URL(string: c.way), inside = m.opened == c.id
        // Quatre gestes sous la main : le plus utile d'abord.
        if c.kind == .manuscript { quick.append(Act(title: "Écrire", symbol: "pencil.line", key: "l") { if inside { m.closeThen { m.focus = c.id } } else { m.focus = c.id } }) }
        if c.isReadable { quick.append(Act(title: c.done ? "Relire" : c.progress > 0.01 ? "Reprendre" : "Lire", symbol: "book", key: "l") { if !inside { m.open(c.id) }; withAnimation(.glide) { m.reading = true } }) }
        else if !inside { quick.append(Act(title: "Ouvrir", symbol: "arrow.up.left.and.arrow.down.right", key: "o") { m.open(c.id) }) }
        if let web, ["http", "https"].contains(web.scheme ?? "") { quick.append(Act(title: "Original", symbol: "safari", key: "g") { NSWorkspace.shared.open(web) }) }
        quick.append(Act(title: c.pinned == nil ? "En tête" : "Détacher", symbol: c.pinned == nil ? "pin" : "pin.slash", key: "e") { m.pin(c) })
        quick.append(Act(title: "Proches", symbol: "circle.hexagongrid", key: "p") { m.seek(.like(c)) })
        if Vibe.visible(c) { let a = Act(title: "Même vibe", symbol: "sparkles.rectangle.stack", key: "b") { m.vibe(c.id) }; if c.kind.isPicture || c.kind == .palette { quick.insert(a, at: min(1, quick.count)) } else { vibe = a } }
        let things: [Any] = !c.media.isEmpty ? [store.file(c.media)] : web.map { [$0] } ?? (!c.text.isEmpty ? [c.text] : c.cover.isEmpty ? [] : [store.file(c.cover)])
        let share = Act(title: "Partager", symbol: "square.and.arrow.up", key: "x") { m.share(things, at: p) }, room = quick.count < 4
        if room { quick.append(things.isEmpty ? Act(title: "Copier", symbol: "doc.on.doc") { Self.copy(c, m) } : share) }

        var state: [Act] = []; if let vibe { state.append(vibe) }; while quick.count > 4 { state.insert(quick.removeLast(), at: 0) }
        if c.isReadable, !inside { state.append(Act(title: "Ouvrir la fiche", symbol: "arrow.up.left.and.arrow.down.right", key: "o") { m.open(c.id) }) }
        if let word = c.kind.progress {
            if !c.done { state.append(Act(title: word.todo, symbol: "bookmark", key: "a", on: c.wanted, stays: true) { store.update(c.id) { $0.wanted.toggle() } }) }
            state.append(Act(title: word.done, symbol: "checkmark", key: "v", on: c.done, stays: true) { store.update(c.id) { $0.done.toggle(); if $0.done { $0.wanted = false } } })
        }
        groups.append(state)

        var take: [Act] = []
        if !c.cover.isEmpty || c.kind.isPicture && !c.media.isEmpty { take.append(Act(title: "L’image", symbol: "photo") { m.copyImage(c) }) }
        if !c.text.isEmpty { take.append(Act(title: c.kind == .quote ? "La citation" : "Le texte", symbol: "text.alignleft") { Self.copy(c, m) }) }
        if !c.title.isEmpty { take.append(Act(title: "Le titre", symbol: "textformat") { m.copy([c.title, c.author].filter { !$0.isEmpty }.joined(separator: ", ")) }) }
        if !c.way.isEmpty { take.append(Act(title: "L’adresse", symbol: "link") { m.copy(c.way) }) }
        take.append(Act(title: "Le lien vers la carte", symbol: "point.topleft.down.to.point.bottomright.curvepath") { m.copy(c.link) })
        var out: [Act] = [Act(title: "Copier", symbol: "doc.on.doc", key: "c", inner: take)]
        if !room, !things.isEmpty { out.append(share) }

        if [.book, .pdf, .quote, .highlight].contains(c.kind), let who = c.author.components(separatedBy: CharacterSet(charactersIn: ",&")).first?.clean, who.count > 2 { out.append(Act(title: "Citations de \(who)…", symbol: "quote.opening") { m.panel = .quotes(who) }) }
        var file: [Act] = []
        if !c.media.isEmpty {
            file.append(Act(title: "Ouvrir dans une autre app", symbol: "arrow.up.forward.app") { NSWorkspace.shared.open(store.file(c.media)) })
            file.append(Act(title: "Enregistrer une copie…", symbol: "arrow.down.to.line") { m.save(file: c.media, as: c.name) })
        }
        if c.kind == .note {
            out.append(Act(title: "En faire", symbol: "wand.and.stars", key: "f", inner: Form.allCases.map { f in Act(title: f.one.prefix(1).uppercased() + f.one.dropFirst(), symbol: f.symbol) { m.become([c.id], f) } }))
            let into = store.alive.filter { $0.kind == .manuscript }.sorted { $0.touched > $1.touched }.prefix(6).map { b in Act(title: b.name, symbol: "text.book.closed") { m.append(c, to: b.id) } }
            if !into.isEmpty { out.append(Act(title: "Ajouter à un ouvrage", symbol: "text.book.closed", inner: Array(into))) }
        }
        if c.kind == .manuscript { out.append(Act(title: "Changer de forme", symbol: "wand.and.stars", key: "f", inner: Form.allCases.map { f in Act(title: f.label, symbol: f.symbol, on: c.facts["Forme"] == f.label) { m.become([c.id], f) } } + [Act(title: "Redevenir une note", symbol: "note.text") { m.unmake(c.id) }])) }
        out.append(Act(title: "Exporter…", symbol: "arrow.down.doc", key: "d") { m.panel = .export([c.id]) })
        if c.kind == .book, c.media.isEmpty { out.append(Act(title: "Ajouter le livre pour le lire…", symbol: "book.badge.plus") { m.pickBook(c.id) }) }
        if !c.kind.isPicture, c.kind != .palette, !c.kind.isWriting {
            file.append(Act(title: c.cover.isEmpty ? "Ajouter une couverture…" : "Changer la couverture…", symbol: "photo.badge.plus") { m.panel = .cover(c.id) })
            file.append(Act(title: c.way.isEmpty ? "Ajouter un lien…" : "Changer le lien…", symbol: "link.badge.plus") { m.panel = .door(c.id) })
        }
        if !c.url.isEmpty || !c.media.isEmpty { file.append(Act(title: "Analyser à nouveau", symbol: "sparkles") { m.keeper.refresh(c.id) }) }
        if c.kind == .site, !c.url.isEmpty { file.append(Act(title: m.keeper.voyages[c.id] == nil ? "Garder le site entier" : "Arrêter la lecture du site", symbol: "square.stack.3d.down.right") { m.keeper.travel(c.id) }) }
        file.append(Act(title: "Remonter en tête de liste", symbol: "arrow.up.to.line") { store.update(c.id) { $0.touched = Date() } })
        file.append(Act(title: c.hidden ? "Montrer dans la grille" : "Cacher de la grille", symbol: c.hidden ? "eye" : "eye.slash") { store.update(c.id) { $0.hidden.toggle() }; m.say(c.hidden ? "De nouveau visible." : "Caché. Cherche « privé » pour la revoir.") })
        out.append(Act(title: "Plus", symbol: "ellipsis", inner: file))
        groups.append(out)
        var last: [Act] = []
        if !inside, m.page != .serendipity { last.append(Act(title: "Sélectionner", symbol: "checkmark.circle", key: "s", on: m.selection.contains(c.id)) { m.selection.formSymmetricDifference([c.id]) }) }
        last.append(Act(title: "Oublier", symbol: "trash", key: "\u{7f}", hint: "⌫", grave: true) { if inside { m.close(); Task { try? await Task.sleep(for: .milliseconds(320)); m.forget([c.id]) } } else { m.forget([c.id]) } })
        groups.append(last)
    }
    static func copy(_ c: Card, _ m: Model) {
        if c.text.isEmpty { m.copyImage(c) } else { m.copy(c.kind == .quote ? "« \(c.text) »" + (c.author.isEmpty ? "" : " — \(c.author)") : c.text) }
    }

    private mutating func lost(_ c: Card, _ m: Model) {
        title = c.name; under = "Oubliée"; cover = c
        groups = [[Act(title: "Restaurer", symbol: "arrow.uturn.backward", key: "r") { m.store.recall([c.id]) }], [Act(title: "Effacer définitivement", symbol: "xmark.bin", grave: true) { m.erase([c.id]) }]]
    }

    private mutating func several(_ list: [String], _ m: Model) {
        let cards = list.compactMap { m.store[$0] }; ids = list
        title = "\(cards.count) cartes"; under = Dictionary(grouping: cards, by: \.kind).sorted { $0.value.count > $1.value.count }.prefix(3).map { $0.key.label }.joined(separator: " · ")
        func all(_ change: @escaping (inout Card) -> Void) { m.store.save(cards.map { var c = $0; change(&c); return c }) }
        let undo = { [store = m.store] in store.save(cards) }
        if cards.contains(where: { $0.deleted != nil }) {
            groups = [[Act(title: "Tout restaurer", symbol: "arrow.uturn.backward", key: "r") { m.store.recall(list); m.selection = [] }], [Act(title: "Effacer définitivement", symbol: "xmark.bin", grave: true) { m.erase(list) }]]
            return
        }
        let links = cards.map(\.url).filter { !$0.isEmpty }, words = Set(cards.compactMap { $0.kind.progress?.done })
        quick = [
            Act(title: "Espace", symbol: "circle.dashed", key: "n") { var s = Space(); s.members = list; s.color = Tint(cards[0]).vivid.hex; m.panel = .space(s) },
            Act(title: "Relier", symbol: "point.3.connected.trianglepath.dotted", key: "r") { all { c in for x in list where x != c.id && !c.links.contains(x) { c.links.append(x) } }; m.selection = []; m.say("\(cards.count) cartes reliées entre elles.", revert: undo) }
        ]
        if let w = words.first { quick.append(Act(title: words.count == 1 ? w : "Fait", symbol: "checkmark", key: "v") { all { $0.done = true; $0.wanted = false }; m.selection = []; m.say("C’est noté.", revert: undo) }) }
        if quick.count < 4 { quick.append(Act(title: "Exporter", symbol: "arrow.down.doc", key: "d") { m.panel = .export(list) }) }
        if quick.count < 4 { quick.append(Act(title: "Cacher", symbol: "eye.slash", key: "h") { all { $0.hidden.toggle() }; m.selection = []; m.say("Cherche « privé » pour les revoir.", revert: undo) }) }
        let turn = cards.contains(where: { $0.kind == .note }) ? [Act(title: "En faire", symbol: "wand.and.stars", key: "f", inner: Form.allCases.map { f in Act(title: f.one.prefix(1).uppercased() + f.one.dropFirst(), symbol: f.symbol) { m.become(list, f) } })] : []
        groups = [turn + [Act(title: "Copier les titres", symbol: "textformat") { m.copy(cards.map { [$0.name, $0.author].filter { !$0.isEmpty }.joined(separator: ", ") }.joined(separator: "\n")) }] + (links.isEmpty ? [] : [Act(title: links.count == 1 ? "Copier l’adresse" : "Copier les \(links.count) adresses", symbol: "link") { m.copy(links.joined(separator: "\n")) }]),
                  [Act(title: "Tout désélectionner", symbol: "xmark.circle", hint: "esc") { m.selection = [] }, Act(title: "Oublier les \(cards.count)", symbol: "trash", key: "\u{7f}", hint: "⌫", grave: true) { m.forget(list) }]]
    }

    private mutating func space(_ s: Space, _ m: Model) {
        let n = m.store.cards(in: s).count
        title = s.name.isEmpty ? "Sans nom" : s.name; under = "\(n) carte\(n > 1 ? "s" : "")" + (s.rule.isEmpty ? "" : " · se remplit seul")
        groups = [[Act(title: "Ouvrir", symbol: "arrow.up.left.and.arrow.down.right", key: "o") { withAnimation(.glide) { m.page = .space(s.id) } }, Act(title: "Modifier…", symbol: "slider.horizontal.3", key: "m") { m.panel = .space(s) }, Act(title: "Exporter…", symbol: "arrow.down.doc", key: "d") { m.panel = .export(m.store.cards(in: s).map(\.id), s.name) }],
                  [Act(title: "Supprimer l’espace", symbol: "trash", grave: true) { let index = m.store.spaces.firstIndex { $0.id == s.id }; withAnimation(.glide) { m.store.remove(s) }; m.say("Espace supprimé. Ses cartes restent.", revert: { [store = m.store] in store.restore(s, at: index) }) }]]
    }

    private mutating func page(_ m: Model) {
        title = m.space?.name ?? "Garder quelque chose"
        quick = [
            Act(title: "Note", symbol: "square.and.pencil", key: "n") { withAnimation(.glide) { m.query = Query(); m.composing = true } },
            Act(title: "Créer", symbol: "plus", key: "c") { m.panel = .studio(Making(rawValue: UserDefaults.standard.string(forKey: "making") ?? "") ?? .note) },
            Act(title: "Trouver", symbol: "books.vertical", key: "t") { m.panel = .catalog },
            Act(title: "Fichiers", symbol: "paperclip", key: "f") { m.pickFiles() }
        ]
        let board = NSPasteboard.general, full = board.types?.isEmpty == false
        var top: [Act] = []
        if full { top.append(Act(title: "Garder le presse-papiers", symbol: "doc.on.clipboard", key: "v", hint: "⌘V") { m.keeper.paste(space: m.space?.id) }) }
        if !m.results.isEmpty { top.append(Act(title: "Tout sélectionner", symbol: "checkmark.circle", key: "a", hint: "⌘A") { m.selectAll() }) }
        groups = [top, [
            Act(title: "Cartes plus grandes", symbol: "plus.magnifyingglass", key: "+", hint: "⌘ +", stays: true) { withAnimation(.glide) { m.density = min(380, m.density + 35) } },
            Act(title: "Cartes plus petites", symbol: "minus.magnifyingglass", key: "-", hint: "⌘ −", stays: true) { withAnimation(.glide) { m.density = max(170, m.density - 35) } },
            Act(title: "Titres sous les cartes", symbol: "textformat", on: !m.minimal, stays: true) { withAnimation(.glide) { m.minimal.toggle() } }
        ]]
        if let s = m.space { groups.append([Act(title: "Modifier l’espace…", symbol: "slider.horizontal.3", key: "m") { m.panel = .space(s) }]) }
    }
}

// MARK: Le menu

struct AsideLayer: View {
    let room: CGSize
    @Environment(Model.self) private var model
    var body: some View {
        if let a = model.aside {
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.001).contentShape(.rect).onTapGesture { model.dismiss() }
                AsideView(aside: a, room: room).id(a.id)
            }
            .frame(width: room.width, height: room.height, alignment: .topLeading)
        }
    }
}

private struct AsideView: View {
    let aside: Aside, room: CGSize
    @Environment(Model.self) private var model
    @State private var size = CGSize(width: 268, height: 360)
    @State private var lit: String?
    @State private var open: String?
    @State private var typed = ""
    @FocusState private var tagging: Bool

    var body: some View {
        let offer = Offer(aside.about, model, at: aside.at)
        // S'ouvre du côté où il y a la place, et ne sort jamais de la fenêtre.
        let left = aside.at.x + 6 + size.width > room.width - 10, up = aside.at.y + size.height > room.height - 10
        let x = max(10, left ? aside.at.x - 6 - size.width : aside.at.x + 6), y = max(10, min(aside.at.y - 8, room.height - size.height - 10))
        VStack(alignment: .leading, spacing: 0) {
            head(offer)
            if !offer.quick.isEmpty { HStack(spacing: 5) { ForEach(offer.quick) { a in Dab(act: a, first: a.id == offer.quick.first?.id, lit: lit == a.id) { go(a) }.onHover { if $0 { lit = a.id } } } }.padding(.horizontal, 8).padding(.bottom, 8) }
            if !offer.ids.isEmpty { filing(offer.ids) }
            ForEach(Array(offer.groups.filter { !$0.isEmpty }.enumerated()), id: \.offset) { _, g in
                seam
                VStack(spacing: 0) {
                    ForEach(g) { a in
                        line(a)
                        if open == a.id { VStack(spacing: 0) { ForEach(a.inner) { line($0, deep: true) } }.transition(.opacity.combined(with: .offset(y: -6))) }
                    }
                }
                .padding(.horizontal, 6).padding(.vertical, 5)
            }
        }
        .frame(width: 268)
        .background(Color.raised.opacity(0.72)).clipShape(.rect(cornerRadius: 20, style: .continuous))
        .glassEffect(.regular, in: .rect(cornerRadius: 20, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.line.opacity(0.7), lineWidth: 0.7) }
        .shadow(color: .black.opacity(0.18), radius: 30, y: 16)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .onHover { if !$0 { lit = nil } }
        .transition(.scale(scale: 0.9, anchor: UnitPoint(x: left ? 1 : 0, y: up ? 0.8 : 0.05)).combined(with: .opacity))
        .offset(x: x, y: y)
        .animation(.quick, value: open)
        .onAppear { model.asideKey = key }.onDisappear { model.asideKey = nil; model.asideTyping = false }.onChange(of: tagging) { _, on in model.asideTyping = on }
        .accessibilityElement(children: .contain).accessibilityLabel("Actions").accessibilityAddTraits(.isModal)
    }
    private var seam: some View { Rectangle().fill(Color.line.opacity(0.75)).frame(height: 0.7).padding(.horizontal, 14) }

    private func head(_ o: Offer) -> some View {
        HStack(spacing: 11) {
            if let c = o.cover { MiniTile(card: c, box: CGSize(width: 34, height: 40)).frame(width: 34, height: 40) }
            VStack(alignment: .leading, spacing: 2) {
                Text(o.title).font(.voice(16)).italic().foregroundStyle(Color.ink).lineLimit(o.cover == nil ? 1 : 2)
                if !o.under.isEmpty { Text(o.under).font(.label(11)).foregroundStyle(Color.soft).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.top, 13).padding(.bottom, 11)
    }

    /// Ranger sans quitter le menu : un tag se tape, un espace se touche.
    @ViewBuilder private func filing(_ ids: [String]) -> some View {
        let cards = ids.compactMap { model.store[$0] }, spaces = model.store.spaces
        seam
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Image(systemName: "number").font(.system(size: 12, weight: .medium)).foregroundStyle(tagging ? Color.flame : Color.soft).frame(width: 18)
                TextField("Ajouter un tag", text: $typed).textFieldStyle(.plain).font(.label(13)).foregroundStyle(Color.ink).focused($tagging).onSubmit { add(typed, cards) }
                if !tagging { Text("T").font(.label(11)).foregroundStyle(Color.faint) }
            }
            .frame(height: 22).contentShape(.rect).onTapGesture { tagging = true }
            if tagging {
                let ideas = ideas(cards)
                if !ideas.isEmpty { Flow { ForEach(ideas, id: \.self) { t in Button { add(t, cards) } label: { Text(t).font(.label(11.5)).foregroundStyle(Color.flame).lineLimit(1).padding(.horizontal, 9).padding(.vertical, 4).background(Color.flame.opacity(0.1), in: .capsule).contentShape(.capsule) }.buttonStyle(.word) } }.padding(.leading, 27) }
            }
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "circle.dashed").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.soft).frame(width: 18, height: 20)
                Flow {
                    ForEach(spaces) { s in let on = ids.allSatisfy(model.store.members(of: s).contains); SpaceDot(space: s, on: on) { for id in ids { model.store.assign(id, to: s.id, !on) } } }
                    Button { model.dismiss(); var s = Space(); s.members = ids; if let c = cards.first { s.color = Tint(c).vivid.hex }; model.panel = .space(s) } label: { HStack(spacing: 4) { Image(systemName: "plus").font(.system(size: 9, weight: .bold)); if spaces.isEmpty { Text("Nouvel espace") } }.font(.label(11.5)).foregroundStyle(Color.soft).padding(.horizontal, 8).frame(height: 21).background(Color.ink.opacity(0.05), in: .capsule).contentShape(.capsule) }.buttonStyle(.word).help("Nouvel espace")
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
    }
    private func ideas(_ cards: [Card]) -> [String] {
        let have = Set(cards.flatMap { $0.tags.map(\.folded) }), w = typed.folded.clean
        if w.isEmpty { return Array((cards.first?.mindTags ?? []).filter { !have.contains($0.folded) }.prefix(4)) }
        return model.store.tagCounts.filter { $0.tag.folded.contains(w) && !have.contains($0.tag.folded) }.prefix(5).map(\.tag)
    }
    private func add(_ raw: String, _ cards: [Card]) {
        let t = raw.replacingOccurrences(of: "#", with: "").clean; typed = ""
        guard !t.isEmpty else { model.dismiss(); return }
        withAnimation(.quick) { model.store.save(cards.compactMap { model.store[$0.id] }.map { c in var c = c; if !c.tags.contains(where: { $0.folded == t.folded }) { c.tags.append(t) }; return c }) }
        model.say("#\(t) ajouté.")
    }

    private func line(_ a: Act, deep: Bool = false) -> some View {
        let on = lit == a.id
        return Button { go(a) } label: {
            HStack(spacing: 9) {
                Image(systemName: a.symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(a.grave ? Color.red : on || a.on ? Color.flame : Color.soft).frame(width: 18)
                Text(a.title).font(.label(13)).foregroundStyle(a.grave ? Color.red : Color.ink).lineLimit(1)
                Spacer(minLength: 6)
                if a.on { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.flame) }
                if !a.inner.isEmpty { Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.faint).rotationEffect(.degrees(open == a.id ? 90 : 0)) }
                else if !a.hint.isEmpty || !a.key.isEmpty { Text(a.hint.isEmpty ? a.key.uppercased() : a.hint).font(.label(11)).foregroundStyle(Color.faint) }
            }
            .padding(.leading, deep ? 26 : 8).padding(.trailing, 9).frame(height: 29)
            .background(on ? (a.grave ? Color.red.opacity(0.1) : Color.ink.opacity(0.065)) : .clear, in: .rect(cornerRadius: 9, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(.own).onHover { if $0 { lit = a.id } }.accessibilityAddTraits(a.on ? .isSelected : [])
    }

    private func go(_ a: Act) {
        if !a.inner.isEmpty { withAnimation(.quick) { open = open == a.id ? nil : a.id }; return }
        if a.stays { withAnimation(.quick) { a.run() }; return }
        model.dismiss(); a.run()
    }
    /// Flèches, Entrée, ou la lettre du geste.
    private func key(_ e: NSEvent) -> Bool {
        let o = Offer(aside.about, model, at: aside.at), rows = o.groups.flatMap { $0 }.flatMap { a in open == a.id ? [a] + a.inner : [a] }, all = o.quick + rows
        let i = all.firstIndex { $0.id == lit }
        switch e.keyCode {
        case 125: lit = all[i.map { $0 < o.quick.count ? min(o.quick.count, all.count - 1) : min($0 + 1, all.count - 1) } ?? 0].id
        case 126: lit = i.map { $0 <= o.quick.count ? all.first?.id : all[$0 - 1].id } ?? all.last?.id
        case 124: if let i, i < o.quick.count - 1 { lit = all[i + 1].id } else if let i, !all[i].inner.isEmpty, open != all[i].id { go(all[i]) } else if i == nil { lit = all.first?.id }
        case 123: if let i, i > 0, i < o.quick.count { lit = all[i - 1].id } else if let up = rows.first(where: { a in a.id == open }) { open = nil; lit = up.id }
        case 36, 76, 49: if let i { go(all[i]) }
        default:
            guard let c = e.charactersIgnoringModifiers?.lowercased(), !c.isEmpty else { return false }
            if c == "t", !o.ids.isEmpty { tagging = true; return true }
            guard let a = all.first(where: { $0.key == c }) else { return false }
            lit = a.id; go(a)
        }
        return true
    }
}

/// Un geste en évidence : l'icône et son nom.
private struct Dab: View {
    let act: Act, first: Bool, lit: Bool, go: () -> Void
    var body: some View {
        Button(action: go) {
            VStack(spacing: 5) {
                Image(systemName: act.symbol).font(.system(size: 15, weight: .medium)).frame(height: 18)
                Text(act.title).font(.label(10.5)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(first ? .white : lit ? Color.ink : Color.soft)
            .frame(maxWidth: .infinity).frame(height: 52)
            .background(first ? AnyShapeStyle(Color.flame.opacity(lit ? 1 : 0.92)) : AnyShapeStyle(Color.ink.opacity(lit ? 0.1 : 0.045)), in: .rect(cornerRadius: 13, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(.own).animation(.quick, value: lit).help(act.title + (act.key.isEmpty ? "" : "  \(act.key.uppercased())"))
    }
}
private struct SpaceDot: View {
    let space: Space, on: Bool, go: () -> Void
    @State private var hover = false
    var body: some View {
        let tint = Color(hex: space.color)
        Button(action: go) {
            HStack(spacing: 5) {
                Circle().strokeBorder(tint, lineWidth: on ? 5 : 2).frame(width: 9, height: 9)
                Text(space.name.isEmpty ? "Sans nom" : space.name).font(.label(11.5)).foregroundStyle(on ? Color.ink : Color.soft).lineLimit(1)
            }
            .padding(.horizontal, 8).frame(maxWidth: 150).fixedSize().frame(height: 21).background(on ? tint.opacity(hover ? 0.34 : 0.18) : Color.ink.opacity(hover ? 0.09 : 0.045), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.own).onHover { h in withAnimation(.quick) { hover = h } }.help(on ? "Retirer de cet espace" : "Ranger dans cet espace").accessibilityAddTraits(on ? .isSelected : [])
    }
}
