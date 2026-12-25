import SwiftUI

struct Flow: Layout {
    var gap: CGFloat = 7
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { arrange(subviews, proposal.width ?? 300).size }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, arrange(subviews, b.width).points) { v.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: ProposedViewSize(width: b.width, height: nil)) }
    }
    private func arrange(_ views: Subviews, _ w: CGFloat) -> (size: CGSize, points: [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, points: [CGPoint] = []
        for v in views {
            var s = v.sizeThatFits(.unspecified); s.width = min(s.width, w)
            if x > 0, x + s.width > w { x = 0; y += row + gap; row = 0 }
            points.append(CGPoint(x: x, y: y)); x += s.width + gap; row = max(row, s.height)
        }
        return (CGSize(width: w, height: y + row), points)
    }
}

/// Tout ce que l'esprit sait d'une carte.
struct SidePanel: View {
    let card: Card
    @Environment(Model.self) private var model
    @State private var title = ""
    @State private var kin: [Card] = []
    /// On écrit à côté de la carte : la feuille remonte au milieu, avec de la place pour ses menus.
    @State private var noting = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { scroll in ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    head
                    if card.kind == .book, card.media.isEmpty { FindBook(card: card).id(card.id) }
                    if card.kind == .product { PriceLine(card: card) }
                    if let p = card.kind.progress { ProgressChoice(card: card, words: p) }
                    if !card.tldr.isEmpty { Gist(text: card.tldr) } else if model.store.thinking.contains(card.id) { Gist(text: "Je regarde ce que c’est…", busy: true) }
                    if [.album, .song].contains(card.kind) { Tracks(card: card) }
                    if !summary.isEmpty { Story(text: summary) { scroll.scrollTo("histoire", anchor: .center) }.id("histoire") }
                    facts
                    TagEditor(card: card)
                    if !card.colors.isEmpty { swatches }
                    note.zIndex(1).id("mémo")
                    LinkedCards(card: card)
                    SpacePicker(card: card)
                    if !kin.isEmpty { vibe }
                    if model.curious, Echoes.able(card) { Elsewhere(cards: [card]) }
                }
                .padding(24).padding(.bottom, noting ? 300 : 0)
                .id(card.id).transition(.opacity.animation(.easeOut(duration: 0.2)))
            }
            .scrollIndicators(.never)
            .onChange(of: noting) { _, on in if on { DispatchQueue.main.async { withAnimation(.glide) { scroll.scrollTo("mémo", anchor: UnitPoint(x: 0.5, y: 0.22)) } } } } }
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.95), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
            footer
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 26, style: .continuous))
        .onAppear(perform: load)
        .onChange(of: card.id) { load() }
        .onChange(of: card.name) { _, t in if t != title.clean { title = t } }
        // Une musique à peine arrivée se prépare dès que Mind a fini de la lire.
        .onChange(of: model.store.thinking.contains(card.id)) { _, busy in if !busy { model.keeper.tune(card.id); gather() } }
    }
    private func load() { if card.kind == .book, card.isReadable { Folio.warm() }; title = card.name; model.keeper.tune(card.id)
        // Chercher les voisines d'un texte attend qu'il soit posé : rien ne retient son ouverture.
        if card.kind.isSheet { let id = card.id; Task { try? await Task.sleep(for: .milliseconds(420)); if id == card.id { withAnimation(.easeOut(duration: 0.25)) { gather() } } } } else { gather() }
    }
    private func gather() { kin = model.store.similar(to: card.id, limit: 6) }

    private var head: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Image(systemName: card.kind.symbol).font(.system(size: 11, weight: .semibold))
                Menu {
                    ForEach(Kind.allCases.filter { $0 != .manuscript }, id: \.self) { k in Button { model.store.update(card.id) { $0.kind = k } } label: { Label(k.label, systemImage: k.symbol) } }
                } label: { Text(card.kind == .manuscript ? card.facts["Forme"] ?? card.kind.label : card.kind.label) }.menuStyle(.button).buttonStyle(.word).menuIndicator(.hidden).fixedSize().help("Changer la nature de la carte")
                Spacer()
                Button(card.created.gentle) { if let t = Query.date(card.created.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())) { model.seek(t) } }.buttonStyle(.word)
                    .help("Gardé le \(card.created.formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute().locale(Locale(identifier: "fr_FR")))). Un clic montre tout ce jour-là.")
            }
            .font(.label(12)).foregroundStyle(Color.soft)
            TextField(card.name, text: $title, axis: .vertical).textFieldStyle(.plain).font(.voice(25, .medium)).lineSpacing(1).foregroundStyle(Color.ink)
                .onChange(of: title) { _, v in let one = v.replacingOccurrences(of: "\n", with: " "); if one != v { title = one }; if let c = model.store[card.id], one != c.name { model.store.update(c.id) { $0.title = one; $0.named = !one.clean.isEmpty } } }
            HStack(spacing: 6) {
                if !card.author.isEmpty, !card.kind.isWriting { Button(card.author) { model.seekText(card.author) }.help("Tout ce qui est de \(card.author)") }
                if !card.author.isEmpty, !card.kind.isWriting, !card.domain.isEmpty { Text("·") }
                if !card.domain.isEmpty { Button(card.domain) { model.seek(Token(form: .site, value: card.domain, label: card.domain)) }.help("Tout ce qui vient de \(card.domain)") }
            }
            .buttonStyle(.word).font(.label(13)).foregroundStyle(Color.soft).lineLimit(1)
            if !card.way.isEmpty || card.isReadable || card.kind == .manuscript || Vibe.visible(card) || !card.kind.isWriting && !card.kind.isPicture && card.kind != .palette {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        if [.pdf, .book].contains(card.kind), card.isReadable { ReadButton(card: card) }
                        if card.kind == .manuscript { WriteButton(card: card); PillButton("Exporter…", "square.and.arrow.up") { model.panel = .export([card.id]) } }
                        if Vibe.visible(card), card.kind.isPicture || card.kind == .palette { PillButton("Même vibe", "sparkles.rectangle.stack") { model.vibe(card.id) } }
                        if [.album, .song].contains(card.kind) { ListenButton(card: card) }
                        if card.kind == .article { PillButton("Lire en grand", "arrow.up.left.and.arrow.down.right") { withAnimation(.glide) { model.reading = true } } }
                        if card.kind == .site, card.isReadable { PillButton("Lire", "text.justifyleft") { withAnimation(.glide) { model.reading = true } } }
                        if let u = URL(string: card.way), !card.way.isEmpty {
                            PillButton(card.kind == .product ? "Voir le \(Goods.gist(card.facts).isEmpty ? "produit" : "logement")" : "Ouvrir", "arrow.up.right") { NSWorkspace.shared.open(u) }
                            if [.site, .product, .post, .repo, .app].contains(card.kind) { PillButton("Aperçu", "macwindow") { withAnimation(.glide) { model.live = true } } }
                        }
                        if !card.kind.isWriting, !card.kind.isPicture, card.kind != .palette {
                            if card.way.isEmpty { PillButton("Ajouter un lien…", "link") { model.panel = .door(card.id) } } else { RailButton("arrow.triangle.branch", "Changer où mène ce lien") { model.panel = .door(card.id) } }
                        }
                        if Vibe.visible(card), !card.kind.isPicture, card.kind != .palette { RailButton("sparkles.rectangle.stack", "Même vibe : ce qui lui ressemble à l’œil") { model.vibe(card.id) } }
                    }
                }
                .padding(.top, 6)
                if card.kind == .site, !card.url.isEmpty { WholeSite(card: card) }
            }
        }
    }
    private var summary: String { [.book, .manuscript, .album, .film, .series, .podcast, .product, .place, .app, .video, .site, .game].contains(card.kind) ? card.text.stripped : "" }

    @ViewBuilder private var facts: some View {
        let hide = Leaflet.unseen.union(card.kind == .product ? ["Prix", "Avant", "Stock", "Marque"] : []), order = ["Prix", "Marque", "Surface", "Pièces", "Chambres", "Salles de bains", "Couleur", "Matière", "Avis", "Année", "Genre", "Diffusion", "Durée", "Pages", "Éditeur"]
        let list = card.facts.filter { !hide.contains($0.key) && !$0.value.isEmpty }.sorted { ($0.key == "Fichier" ? 100 : order.firstIndex(of: $0.key) ?? 99, $0.key) < ($1.key == "Fichier" ? 100 : order.firstIndex(of: $1.key) ?? 99, $1.key) }
        if !list.isEmpty {
            VStack(spacing: 0) {
                ForEach(list, id: \.key) { k, v in
                    HStack(alignment: .firstTextBaseline) { Text(k).foregroundStyle(Color.soft); Spacer(minLength: 20); Text(v).foregroundStyle(Color.ink).lineLimit(k == "Fichier" ? 1 : nil).truncationMode(.middle).multilineTextAlignment(.trailing).textSelection(.enabled).help(k == "Fichier" ? v : "") }.font(.label(12.5)).padding(.vertical, 7)
                    if k != list.last?.key { Rectangle().fill(Color.line.opacity(0.6)).frame(height: 0.7) }
                }
            }
        }
    }
    private var swatches: some View {
        HStack(spacing: 7) {
            ForEach(Array(card.colors.prefix(8).enumerated()), id: \.offset) { _, hex in
                Button { NSEvent.modifierFlags.contains(.option) ? model.copy(hex) : model.seek(.color(hex, Pigment.name(hex))) } label: { Circle().fill(Color(hex: hex)).frame(width: 25, height: 25).overlay(Circle().strokeBorder(Color.ink.opacity(0.1), lineWidth: 1)) }
                    .buttonStyle(Pop()).help("\(hex)  Clic : tout ce qui a cette teinte. ⌥ clic : copier.").contextMenu { Button("Copier \(hex)") { model.copy(hex) } }
            }
        }
    }
    private var note: some View {
        VStack(alignment: .leading, spacing: 8) {
            Title("Ce que j’en pense")
            MemoPad(card: card) { noting = $0 }
        }
    }
    private var vibe: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { model.seek(.like(card)) } label: { HStack { Title("Dans le même esprit"); Spacer(); Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.soft) }.padding(.horizontal, 10).padding(.vertical, 6).contentShape(.rect) }.buttonStyle(.row).padding(.horizontal, -10).padding(.vertical, -6)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 16) {
                ForEach(kin) { c in Button { model.direction = 1; model.open(c.id) } label: { MiniTile(card: c, box: CGSize(width: 92, height: 92)).frame(height: 96) }.buttonStyle(Pop()).help(c.name) }
            }
        }
    }
    private var footer: some View {
        HStack(spacing: 6) {
            RailButton("trash", "Oublier") { let id = card.id; model.close(); Task { try? await Task.sleep(for: .milliseconds(320)); model.forget([id]) } }
            RailButton(card.pinned == nil ? "pin" : "pin.fill", "Garder en tête") { model.pin(card) }
            RailButton(card.hidden ? "eye.slash.fill" : "eye.slash", card.hidden ? "Montrer dans la grille" : "Cacher de la grille") { model.store.update(card.id) { $0.hidden.toggle() } }
            if !card.cover.isEmpty, [.product, .image, .screenshot].contains(card.kind) { RailButton(card.cutout.isEmpty ? "person.and.background.dotted" : "photo", card.cutout.isEmpty ? "Détourer le sujet" : "Rendre le fond") { model.cut(card.id) } }
            if !card.kind.isWriting, !card.kind.isPicture, card.kind != .palette { RailButton("photo.on.rectangle.angled", card.cover.isEmpty ? "Ajouter une couverture" : "Changer la couverture") { model.panel = .cover(card.id) } }
            if card.cover.isEmpty, card.kind.isObject || card.kind == .video { RailButton("paintbrush.pointed", "Redessiner la couverture") { withAnimation(.glide) { model.store.update(card.id) { $0.look += 1 } } } }
            Spacer()
            RailButton("link", "Copier le lien vers la carte") { model.copy(card.link) }
            if let u = share { ShareLink(item: u) { Image(systemName: "square.and.arrow.up").font(.system(size: 15, weight: .medium)).foregroundStyle(Color.soft).frame(width: 34, height: 34) }.buttonStyle(.pill).help("Partager") }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }
    private var share: URL? { card.media.isEmpty ? URL(string: card.way).flatMap { card.way.isEmpty ? nil : $0 } : model.store.file(card.media) }
}

/// Garder toutes les pages d'un site, pour les relire quand il aura disparu. Une ligne discrète, qui compte les pages pendant la lecture.
private struct WholeSite: View {
    let card: Card
    @Environment(Model.self) private var model
    var body: some View {
        let n = model.keeper.voyages[card.id]
        Button { model.keeper.travel(card.id) } label: {
            HStack(spacing: 7) {
                if n != nil { Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.flame).symbolEffect(.variableColor.iterative) } else { Image(systemName: card.isReadable ? "arrow.clockwise" : "square.stack.3d.down.right").font(.system(size: 11, weight: .medium)) }
                Text(n.map { $0 < 2 ? "Je parcours le site…" : "\($0) pages lues… Arrêter là" } ?? (card.isReadable ? "Reprendre le site entier" : "Garder le site entier")).contentTransition(.numericText())
            }
            .font(.label(12.5)).foregroundStyle(Color.soft).padding(.top, 4)
        }
        .buttonStyle(.word).help(n == nil ? "Lit jusqu’à \(Voyage.limit) pages du site et les garde ici, lisibles sans réseau" : "S’arrête et garde les pages déjà lues")
    }
}

struct Title: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.voice(15)).italic().foregroundStyle(Color.soft) }
}
struct PillButton: View {
    var text: String, symbol: String, action: () -> Void
    init(_ text: String, _ symbol: String, action: @escaping () -> Void) { self.text = text; self.symbol = symbol; self.action = action }
    var body: some View {
        Button(action: action) { HStack(spacing: 6) { Image(systemName: symbol).font(.system(size: 11, weight: .bold)); Text(text) }.font(.label(12.5, .semibold)).foregroundStyle(Color.ink).padding(.horizontal, 13).padding(.vertical, 8).background(Color.wash.opacity(0.85), in: .capsule).contentShape(.capsule).fixedSize() }
            .buttonStyle(.pill)
    }
}

/// Le geste principal d'un livre : l'ouvrir, ou le reprendre où on l'a laissé.
struct ReadButton: View {
    let card: Card
    @Environment(Model.self) private var model
    var body: some View {
        let going = card.progress > 0.01 && !card.done
        Button { withAnimation(.glide) { model.reading = true } } label: {
            HStack(spacing: 7) { Image(systemName: "book.fill").font(.system(size: 11, weight: .bold)); Text(going ? "Reprendre à \(Int((card.progress * 100).rounded())) %" : card.done ? "Relire" : "Lire") }
                .font(.label(12.5, .semibold)).foregroundStyle(.white).padding(.horizontal, 15).padding(.vertical, 8).background(Color.flame, in: .capsule).contentShape(.capsule).fixedSize()
        }
        .buttonStyle(Pop()).help("Lire  ↩")
    }
}

/// Le geste principal d'un manuscrit : reprendre la plume.
struct WriteButton: View {
    let card: Card
    @Environment(Model.self) private var model
    var body: some View {
        Button { let id = card.id; model.closeThen { model.focus = id } } label: { HStack(spacing: 7) { Image(systemName: "pencil.line").font(.system(size: 11, weight: .bold)); Text("Écrire") }.font(.label(12.5, .semibold)).foregroundStyle(.white).padding(.horizontal, 15).padding(.vertical, 8).background(Color.flame, in: .capsule).contentShape(.capsule).fixedSize() }.buttonStyle(Pop()).help("Écrire  ↩")
    }
}

/// Un livre dont on n'a que la fiche : son fichier, ou une édition libre quand l'œuvre est à tout le monde.
struct FindBook: View {
    let card: Card
    @Environment(Model.self) private var model
    @State private var free: Catalog.Free?
    @State private var busy = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let f = free {
                HStack(alignment: .firstTextBaseline, spacing: 8) { Image(systemName: "gift").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.flame); Text("Cette œuvre est libre de droits. Tu peux la lire ici, entière.").font(.voice(14.5)).lineSpacing(3).foregroundStyle(Color.ink) }
                HStack(spacing: 8) {
                    Button { borrow(f) } label: {
                        HStack(spacing: 7) { if busy { ProgressView().controlSize(.mini).tint(.white) } else { Image(systemName: "book.fill").font(.system(size: 11, weight: .bold)) }; Text(busy ? "Je vais la chercher" : "Lire l’œuvre") }
                            .font(.label(12.5, .semibold)).foregroundStyle(.white).padding(.horizontal, 15).padding(.vertical, 8).background(Color.flame, in: .capsule).contentShape(.capsule).fixedSize()
                    }
                    .buttonStyle(Pop()).disabled(busy).help("Projet Gutenberg, \(f.french ? "en français" : "en langue originale ou traduite"), \(ByteCountFormatter.string(fromByteCount: Int64(f.size), countStyle: .file))")
                    PillButton("J’ai le fichier…", "folder") { model.pickBook(card.id) }
                }
                Text("Projet Gutenberg · \(f.french ? "en français" : "en anglais") · \(ByteCountFormatter.string(fromByteCount: Int64(f.size), countStyle: .file))").font(.label(11)).foregroundStyle(Color.soft)
            } else { PillButton("Ajouter le livre pour le lire ici…", "book") { model.pickBook(card.id) }.help("Un EPUB ou un PDF. Tu peux aussi le glisser sur cette fiche.") }
        }
        .animation(.glide, value: free)
        .task { if model.curious, !card.example { free = await Catalog.free(card.name, card.author) } }
    }
    private func borrow(_ f: Catalog.Free) {
        busy = true
        Task { let done = await model.keeper.borrow(f, for: card.id); busy = false; if done, model.opened == card.id { withAnimation(.glide) { model.reading = true } } }
    }
}

/// Ce que l'œuvre raconte : quelques lignes, le texte entier quand on le demande, et de nouveau quelques lignes.
struct Story: View {
    let text: String
    /// Replié, le texte ramène le regard là où il commençait.
    var closed: () -> Void = {}
    @State private var open = false
    @State private var whole: CGFloat = 0
    @State private var brief: CGFloat = 0
    var body: some View {
        // Une ou deux lignes de plus ne valent pas un bouton : le texte se montre en entier.
        let long = whole > brief * 1.3, short = whole == 0 || long && !open
        VStack(alignment: .leading, spacing: 10) {
            page(short ? 7 : nil).textSelection(.enabled)
                .background(alignment: .topLeading) {
                    ZStack(alignment: .topLeading) {
                        page(nil).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { whole = $0 }
                        page(7).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { brief = $0 }
                    }
                    .hidden().accessibilityHidden(true)
                }
            if long {
                Button { withAnimation(.glide) { open.toggle(); if !open { closed() } } } label: {
                    HStack(spacing: 6) { Text(open ? "Replier" : "Lire la suite"); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(open ? 180 : 0)) }
                        .font(.label(12.5, .semibold)).foregroundStyle(Color.flame).padding(.vertical, 3).contentShape(.rect)
                }
                .buttonStyle(.word)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    /// La hauteur vient toujours du texte lui-même : ce qui suit descend d'autant.
    private func page(_ lines: Int?) -> some View { Text(text).font(.voice(14.5)).lineSpacing(4).foregroundStyle(Color.ink.opacity(0.85)).lineLimit(lines).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
}

/// Le résumé, écrit par le modèle local.
struct Gist: View {
    let text: String
    var busy = false
    @State private var shown = 0.0
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) { Mark(size: 13); Text(busy ? "Un instant" : "En bref").font(.label(11.5, .semibold)).foregroundStyle(Color.soft) }
            Text(text).font(.voice(15)).lineSpacing(4).foregroundStyle(Color.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(16)
        .background(Color.paper.opacity(0.75), in: .rect(cornerRadius: 16, style: .continuous))
        .overlay(Halo(shape: RoundedRectangle(cornerRadius: 16, style: .continuous), width: 1.6, moving: busy))
    }
}

struct ProgressChoice: View {
    let card: Card, words: (todo: String, done: String)
    @Environment(Model.self) private var model
    var body: some View {
        HStack(spacing: 8) {
            pick(words.todo, "bookmark", on: card.wanted && !card.done) { $0.wanted.toggle(); $0.done = false }
            pick(words.done, "checkmark", on: card.done) { $0.done.toggle(); if $0.done { $0.wanted = false } }
        }
    }
    private func pick(_ name: String, _ symbol: String, on: Bool, _ change: @escaping (inout Card) -> Void) -> some View {
        Button { withAnimation(.settle) { model.store.update(card.id, change) } } label: {
            HStack(spacing: 6) { Image(systemName: on ? symbol + (symbol == "bookmark" ? ".fill" : "") : symbol).contentTransition(.symbolEffect(.replace)); Text(name) }
                .font(.label(12.5, .semibold)).foregroundStyle(on ? .white : Color.soft).frame(maxWidth: .infinity).frame(height: 34).background(on ? Color.flame : Color.wash.opacity(0.7), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.pill)
    }
}

struct TagEditor: View {
    let card: Card
    @Environment(Model.self) private var model
    @State private var typed = ""
    @FocusState private var focused: Bool
    var body: some View {
        let auto = card.mindTags.filter { t in !card.tags.contains { $0.folded == t.folded } }
        VStack(alignment: .leading, spacing: 10) {
            Title("Tags")
            Flow {
                ForEach(card.tags, id: \.self) { t in TagPill(text: t, mine: true, go: { model.seek(.tag(t)) }) { model.store.update(card.id) { $0.tags.removeAll { $0 == t } } } }
                ForEach(auto, id: \.self) { t in TagPill(text: t, mine: false, go: { model.seek(.tag(t)) }) { model.store.update(card.id) { $0.mindTags.removeAll { $0 == t }; $0.lists["nope", default: []].append(t.folded) } } }
                TextField("Ajouter", text: $typed).textFieldStyle(.plain).font(.label(12.5)).foregroundStyle(Color.ink).focused($focused).frame(width: 96, height: 16).padding(.horizontal, 12).padding(.vertical, 6).overlay(Capsule().strokeBorder(focused ? Color.flame : Color.ink.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: focused ? [] : [4, 3]))).onSubmit { add(typed) }
                    .onChange(of: typed) { _, v in if v.hasSuffix(",") { add(String(v.dropLast())) } }
            }
            if focused {
                let ideas = suggestions
                if !ideas.isEmpty { Flow { ForEach(ideas, id: \.self) { t in Button { add(t) } label: { Text("+ \(t)").font(.label(12)).foregroundStyle(Color.flame).padding(.horizontal, 10).padding(.vertical, 5).background(Color.flame.opacity(0.1), in: .capsule) }.buttonStyle(.word) } }.transition(.opacity) }
            }
        }
        .animation(.settle, value: card.allTags).animation(.quick, value: focused)
    }
    private var suggestions: [String] {
        let have = Set(card.allTags.map(\.folded)), w = typed.folded.clean
        if w.isEmpty { // Ce que portent déjà les cartes proches.
            var counts: [String: Int] = [:]
            for c in model.store.similar(to: card.id, limit: 10) { for t in c.tags where !have.contains(t.folded) { counts[t, default: 0] += 1 } }
            return counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(5).map(\.key)
        }
        return model.store.tagCounts.filter { $0.tag.folded.contains(w) && !have.contains($0.tag.folded) }.prefix(6).map(\.tag)
    }
    private func add(_ raw: String) {
        let t = raw.replacingOccurrences(of: "#", with: "").clean
        typed = ""
        guard !t.isEmpty else { return }
        model.store.update(card.id) { c in if !c.tags.contains(where: { $0.folded == t.folded }) { c.tags.append(t) } }
    }
}
struct TagPill: View {
    let text: String, mine: Bool
    /// Sans suite, l'étiquette ne fait que se retirer.
    var go: (() -> Void)?
    let drop: () -> Void
    @State private var hover = false
    var body: some View {
        HStack(spacing: 5) {
            Text(text).lineLimit(1)
            if hover { Button(action: drop) { Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold)) }.buttonStyle(.icon).transition(.scale.combined(with: .opacity)).help("Retirer") }
        }
        .font(.label(12.5)).foregroundStyle(mine ? Color.ink : Color.soft).padding(.horizontal, 12).padding(.vertical, 6)
        .background(mine ? Color.paper.opacity(0.9) : Color.wash.opacity(0.65), in: .capsule).overlay { Capsule().fill(Color.ink.opacity(hover && go != nil ? 0.05 : 0)).allowsHitTesting(false) }.contentShape(.capsule).onTapGesture { go?() }.hand(go != nil).accessibilityElement(children: .contain).accessibilityLabel(text).accessibilityAddTraits(go == nil ? [] : .isButton)
        .onHover { h in withAnimation(.quick) { hover = h } }.help(mine ? "Ton tag" : "Tag trouvé par Mind")
    }
}

struct SpacePicker: View {
    let card: Card
    @Environment(Model.self) private var model
    var body: some View {
        let mine = model.store.spaces(of: card.id)
        VStack(alignment: .leading, spacing: 10) {
            Title("Espaces")
            Flow {
                ForEach(mine) { s in
                    Button { model.closeThen { model.page = .space(s.id) } } label: { HStack(spacing: 7) { Circle().strokeBorder(Color(hex: s.color), lineWidth: 2.5).frame(width: 11, height: 11); Text(s.name) }.font(.label(12.5)).foregroundStyle(Color.ink).padding(.horizontal, 12).padding(.vertical, 6).background(Color.paper.opacity(0.9), in: .capsule) }.buttonStyle(.word)
                        .contextMenu { Button("Retirer de cet espace") { model.store.assign(card.id, to: s.id, false) } }
                }
                Menu {
                    ForEach(model.store.spaces.filter { s in !mine.contains(s) }) { s in Button(s.name) { withAnimation(.settle) { model.store.assign(card.id, to: s.id, true) } } }
                    Divider()
                    Button("Nouvel espace…") { var s = Space(); s.members = [card.id]; s.color = Tint(card).vivid.hex; model.panel = .space(s) }
                } label: { Text("+ Ranger").font(.label(12.5)).foregroundStyle(Color.soft).padding(.horizontal, 12).padding(.vertical, 6).overlay(Capsule().strokeBorder(Color.line, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))) }
                    .menuStyle(.button).buttonStyle(.pill).menuIndicator(.hidden).fixedSize()
            }
        }
    }
}

struct LinkedCards: View {
    let card: Card
    @Environment(Model.self) private var model
    @State private var searching = false
    @State private var text = ""
    var body: some View {
        let store = model.store, back = store.backlinks(card.id)
        let out = (card.links.compactMap { store[$0] } + NoteLinks.targets(card.text, store)).filter { $0.deleted == nil }
        let list = (out + back).reduce(into: [Card]()) { a, c in if c.id != card.id, !a.contains(where: { $0.id == c.id }) { a.append(c) } }
        VStack(alignment: .leading, spacing: 10) {
            HStack { Title("Liens"); Spacer(); RailButton(searching ? "xmark" : "plus", "Relier à une autre carte") { withAnimation(.settle) { searching.toggle(); text = "" } } }
            if searching {
                TextField("Chercher une carte à relier", text: $text).textFieldStyle(.plain).font(.label(13)).padding(.horizontal, 12).padding(.vertical, 8).background(Color.wash.opacity(0.7), in: .capsule)
                ForEach(store.seek(Query(text: text), typing: true).cards.filter { $0.id != card.id }.prefix(5)) { c in row(c) { store.update(card.id) { if !$0.links.contains(c.id) { $0.links.append(c.id) } }; withAnimation(.settle) { searching = false } } }
            } else {
                ForEach(list) { c in row(c) { model.open(c.id) }.contextMenu { Button("Délier") { store.update(card.id) { $0.links.removeAll { $0 == c.id } }; store.update(c.id) { $0.links.removeAll { $0 == card.id } } } } }
            }
        }
    }
    private func row(_ c: Card, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 12) {
                MiniTile(card: c, box: CGSize(width: 36, height: 36)).frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 2) { Text(c.name).font(.label(13)).foregroundStyle(Color.ink).lineLimit(1); Text(c.kind.label).font(.label(11)).foregroundStyle(Color.soft) }
                Spacer()
            }
            .padding(.horizontal, 10).padding(.vertical, 5).contentShape(.rect)
        }
        .buttonStyle(.row).padding(.horizontal, -10).padding(.vertical, -5)
    }
}

/// Liens [[titre]] écrits dans une note.
enum NoteLinks {
    @MainActor static func targets(_ text: String, _ store: Store) -> [Card] {
        let names = text.matches("\\[\\[([^\\]|]+)(?:\\|([^\\]]+))?\\]\\]")
        guard !names.isEmpty else { return [] }
        return names.compactMap { m in store[m[2]] ?? find(m[1], store) }
    }
    @MainActor static func find(_ name: String, _ store: Store) -> Card? { let n = name.folded.clean; return store.alive.first { $0.name.folded == n } }
}
