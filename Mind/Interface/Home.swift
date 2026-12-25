import SwiftUI
import UniformTypeIdentifiers

/// Position du défilement, tenue hors de la page : seuls l'en-tête et la grille la lisent.
@MainActor @Observable final class Travel {
    var offset = 0.0
    var step = 0
    static let stride: CGFloat = 48
}

struct HomeView: View {
    @Environment(Model.self) private var model
    @State private var travel = Travel()
    @State private var place = ScrollPosition(edge: .top)

    static let left: CGFloat = 84, right: CGFloat = 40

    var body: some View {
        // La largeur vient du cadre, jamais du contenu : sinon la grille empêche la fenêtre de rétrécir.
        GeometryReader { g in page(g.size).frame(width: g.size.width, height: g.size.height, alignment: .topLeading) }
    }
    private func page(_ viewport: CGSize) -> some View {
        let width = max(300, viewport.width - Self.left - Self.right)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Les autres sens du mot se posent sous la barre : la grille leur laisse la place.
                Color.clear.frame(height: model.readings.isEmpty && model.when == nil || !model.searching ? 150 : 188)
                if let s = model.space { SpaceHeader(space: s).padding(.bottom, 22) }
                if model.searching && model.query.text.isEmpty { StackShelf(width: width).padding(.bottom, 26).transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity)) }
                if model.isHome && !model.searching { TopOfMind().padding(.bottom, model.store.pinned.isEmpty && model.dragging == nil ? 0 : 30) }
                if model.store.hasExamples && model.isHome && !model.searching { ExampleBanner().padding(.bottom, 20) }
                if let r = model.remark { Text(r).font(.voice(19)).italic().foregroundStyle(Color.soft).padding(.top, 6).padding(.bottom, 20).transition(.opacity) }
                Masonry(cards: model.results, width: width, travel: travel, view: viewport.height, composer: model.query.isEmpty && !model.searching)
                if !model.mentions.isEmpty { MentionShelf().padding(.top, model.results.isEmpty ? 6 : 38).transition(.opacity) }
                if !model.kin.isEmpty {
                    Text(model.kinship).font(.voice(19)).italic().foregroundStyle(Color.soft).padding(.top, 6).padding(.bottom, 20)
                    Masonry(cards: model.kin, width: width, travel: nil, view: viewport.height, composer: false)
                }
                if model.results.isEmpty && model.kin.isEmpty && model.mentions.isEmpty && !model.seeking && !(model.query.isEmpty && !model.searching) { EmptyResult() }
                Color.clear.frame(height: 120)
            }
            .padding(.leading, Self.left).padding(.trailing, Self.right)
        }
        .scrollPosition($place)
        .scrollIndicators(.automatic)
        .onScrollGeometryChange(for: Double.self) { g in min(110, max(-60, (g.contentOffset.y + g.contentInsets.top).rounded())) } action: { _, y in travel.offset = y }
        .onScrollGeometryChange(for: Int.self) { Int($0.contentOffset.y / Travel.stride) } action: { _, c in travel.step = c; model.moved() }
        .onScrollPhaseChange { _, p in model.gliding = p != .idle }
        .onDisappear { model.gliding = false }
        .onChange(of: model.query) { if travel.offset > 100 { withAnimation(.glide) { place.scrollTo(edge: .top) } } }
        .onChange(of: model.page) { place.scrollTo(edge: .top) }
        // En surimpression : l'en-tête, plus large que l'écran avant réduction, ne doit jamais peser sur la fenêtre.
        .overlay(alignment: .topLeading) { SearchHeader(travel: travel, width: width) }
        .animation(.glide, value: model.searching)
        .animation(.glide, value: model.dragging != nil)
        .task(id: "\(model.page)") { model.refresh() }
    }
}

private struct ExampleBanner: View {
    @Environment(Model.self) private var model
    var body: some View {
        HStack(spacing: 10) {
            Text("Ces cartes sont des exemples.").font(.voice(15)).italic().foregroundStyle(Color.soft)
            Button("Faire la visite") { model.panel = .tour }.buttonStyle(.word).font(.label(12.5, .semibold)).foregroundStyle(Color.flame).padding(.trailing, 6)
            Button("Commencer avec un esprit vide") { withAnimation(.glide) { model.store.clearExamples() } }.buttonStyle(.word).font(.label(12.5, .semibold)).foregroundStyle(Color.flame)
        }
    }
}

private struct EmptyResult: View {
    @Environment(Model.self) private var model
    var body: some View {
        VStack(spacing: 14) {
            Mark(size: 54).opacity(0.9)
            Text(model.query.tokens.contains { $0.value == "trash" } ? "Rien d’oublié." : model.query.text.looseURL != nil ? "Un lien à garder ?" : "Rien de tel dans ton esprit.").font(.voice(28)).italic().foregroundStyle(Color.ink)
            Text(model.query.text.looseURL != nil ? "La touche Entrée suffit : Mind lit la page et en tire la bonne carte." : "Essaie une couleur, un objet, une ambiance, ou « il y a deux semaines ».").font(.label(13.5)).foregroundStyle(Color.soft)
        }
        .frame(maxWidth: .infinity).padding(.top, 90)
    }
}

// MARK: Recherche

struct SearchHeader: View {
    var travel: Travel, width: CGFloat
    @Environment(Model.self) private var model
    @FocusState private var focused: Bool
    @State private var pick = -1

    var body: some View {
        @Bindable var model = model
        // 0 en haut de page, 1 quand l'en-tête s'est replié en barre.
        let scroll = travel.offset, p = min(1, max(0, scroll / 96)), pull = min(0, scroll)
        ZStack(alignment: .topLeading) {
            // Replié, l'en-tête devient une capsule de verre posée sur les cartes.
            LinearGradient(colors: [Color.canvas.opacity(0.9), Color.canvas.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 92).opacity(p).allowsHitTesting(false)
            Color.clear.frame(width: width * 0.62, height: 42).glassEffect(.regular, in: .capsule).offset(x: HomeView.left - 16, y: 8).opacity(max(0, p * 2.4 - 1.4)).contentShape(.capsule).onTapGesture { focused = true }.allowsHitTesting(p > 0.8)
            HStack(spacing: 10) {
                ForEach(model.query.tokens) { t in TokenPill(token: t) { withAnimation(.settle) { model.query.tokens.removeAll { $0.id == t.id } } }.transition(.scale(scale: 0.6).combined(with: .opacity)) }
                TextField("", text: $model.query.text)
                    .background(alignment: .leading) { if model.query.text.isEmpty { Text(model.query.tokens.isEmpty ? prompt : "Creuser…").font(.voice(46)).italic().foregroundStyle(Color.faint).fixedSize().allowsHitTesting(false) } }
                    .textFieldStyle(.plain).font(.voice(46)).italic().foregroundStyle(Color.ink).focused($focused).tint(Color.flame)
                    .onSubmit { if pick >= 0 { choose() } else if let u = model.query.text.webURL { take(u) } else { model.commit() } }
                    .onKeyPress(.escape) { leave(); return .handled }
                    .onKeyPress(.downArrow) { pick = max(0, pick); return .handled }
                    .onKeyPress(.upArrow) { pick = -1; return .handled }
                    .onKeyPress(.leftArrow) { guard pick >= 0 else { return .ignored }; pick = max(0, pick - 1); return .handled }
                    .onKeyPress(.rightArrow) { guard pick >= 0 else { return .ignored }; pick = min(model.store.stacks.count - 1, pick + 1); return .handled }
                    .onKeyPress(.delete) { guard model.query.text.isEmpty, !model.query.tokens.isEmpty else { return .ignored }; withAnimation(.settle) { _ = model.query.tokens.removeLast() }; return .handled }
                    .accessibilityLabel("Chercher")
                if !model.query.isEmpty {
                    if model.page == .all, model.query.text.looseURL == nil { SaveSpaceButton().transition(.opacity) }
                    Button(action: leave) { Image(systemName: "xmark").font(.system(size: 17, weight: .medium)).foregroundStyle(Color.soft).frame(width: 34, height: 34).background(Color.wash, in: .circle) }.buttonStyle(.word).help("Effacer la recherche").transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: width / (1 - 0.5 * p) * (1 - 0.41 * p), height: 60, alignment: .leading)
            .scaleEffect(1 - 0.5 * p, anchor: .topLeading)
            .offset(x: HomeView.left, y: 72 - 58 * p - pull * 0.35)
            Rectangle().fill(focused ? Color.flame.opacity(0.55) : Color.line).frame(width: width, height: 1).offset(x: HomeView.left, y: 136 - pull * 0.35).opacity(1 - p * 1.6)
            if let u = model.query.text.looseURL {
                LinkOffer(url: u) { take(u, whole: $0) }.offset(x: HomeView.left, y: p > 0.5 ? 66 : 146).transition(.opacity)
            } else if focused && !(suggestions.isEmpty && model.readings.isEmpty && model.when == nil) && !model.query.text.isEmpty {
                HStack(spacing: 8) { if let t = model.when { Button { withAnimation(.settle) { model.commit() } } label: { TimeLabel(token: t) }.buttonStyle(.word).help("Entrée en fait une étiquette") }; ForEach(model.readings) { t in Button { withAnimation(.settle) { var q = model.query; q.text = ""; q.add(t); model.query = q } } label: { ReadingLabel(token: t) }.buttonStyle(.word).help("Chercher plutôt ainsi") }; ForEach(suggestions, id: \.self) { t in Button { withAnimation(.settle) { var q = model.query; q.text = ""; q.add(.tag(t)); model.query = q } } label: { Text("#\(t)").font(.label(12.5)).foregroundStyle(Color.ink).padding(.horizontal, 12).padding(.vertical, 6).glassEffect(.regular.interactive(), in: .capsule) }.buttonStyle(.word) } }
                    .offset(x: HomeView.left, y: p > 0.5 ? 66 : 146).transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .onChange(of: focused) { _, f in withAnimation(.glide) { model.searching = f }; if !f { pick = -1 } }
        .onChange(of: model.searching) { _, s in if s != focused { focused = s } }
        .onChange(of: pick) { _, i in model.stackPick = i }
        .animation(.settle, value: suggestions)
    }
    private var prompt: String { model.space.map { "Chercher dans \($0.name)…" } ?? "Chercher dans ma mémoire…" }
    private var suggestions: [String] {
        let w = model.query.text.folded.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard w.count > 1 else { return [] }
        return model.store.tagCounts.filter { $0.tag.folded.hasPrefix(w) }.prefix(6).map(\.tag)
    }
    /// Une adresse collée dans la recherche se garde d'une touche : la barre redevient libre aussitôt.
    private func take(_ u: URL, whole: Bool = false) {
        let c = model.keeper.keep(url: u, space: model.space?.id); leave()
        if whole, let c { model.keeper.travel(c.id) }
    }
    private func choose() { let s = model.store.stacks; if s.indices.contains(pick) { withAnimation(.glide) { model.query.add(.kind(s[pick].kind)) } }; pick = -1 }
    private func leave() { withAnimation(.glide) { model.query = Query() }; focused = false }
}

/// Ce qu'une adresse collée deviendra, avant même de la garder.
private struct LinkOffer: View {
    let url: URL
    var take: (Bool) -> Void
    @Environment(Model.self) private var model
    var body: some View {
        let kind = Links.guess(url), address = Identity.clean(url).absoluteString, old = model.store.alive.first { $0.url == address && $0.kind != .highlight && !$0.example }
        HStack(spacing: 8) {
            if let old {
                Button { model.query = Query(); model.open(old.id) } label: { label("checkmark", "Déjà gardé : \(old.name.clipped(48))") }.buttonStyle(.word).help("Ouvrir la carte")
            } else {
                Button { take(false) } label: { label((kind ?? .site).symbol, kind.map { "Garder · \($0.label)" } ?? "Garder ce lien", "↩") }.buttonStyle(.word).help("Mind lit la page et en tire la bonne carte")
                if kind == nil { Button { take(true) } label: { label("square.stack.3d.down.right", "Garder le site entier") }.buttonStyle(.word).help("Lit jusqu’à \(Voyage.limit) pages de ce site et les garde, lisibles sans réseau") }
            }
        }
    }
    private func label(_ symbol: String, _ text: String, _ key: String = "") -> some View {
        HStack(spacing: 7) { Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.flame); Text(text).lineLimit(1); if !key.isEmpty { Text(key).foregroundStyle(Color.faint) } }
            .font(.label(12.5)).foregroundStyle(Color.ink).padding(.horizontal, 13).padding(.vertical, 7).glassEffect(.regular.interactive(), in: .capsule)
    }
}

private struct SaveSpaceButton: View {
    @Environment(Model.self) private var model
    var body: some View {
        Button {
            var s = Space(); s.rule = model.query.rule; s.name = model.query.tokens.first?.label ?? model.query.text.capitalized
            s.color = model.results.first.map { Tint($0).vivid.hex } ?? s.color
            model.panel = .space(s)
        } label: {
            HStack(spacing: 7) { Circle().strokeBorder(Color.flame, lineWidth: 2.5).frame(width: 13, height: 13); Text("Créer un espace").font(.label(14, .semibold)) }
                .foregroundStyle(Color.ink).padding(.horizontal, 15).frame(height: 36).background(Color.wash, in: .capsule).fixedSize()
        }
        .buttonStyle(.word).help("Garder cette recherche : les prochaines cartes s’y rangeront seules")
    }
}

/// Un autre sens du mot tapé, proposé sans être imposé.
private struct ReadingLabel: View {
    let token: Token
    var body: some View {
        HStack(spacing: 6) {
            if token.form == .color { Circle().fill(Color(hex: token.value)).frame(width: 11, height: 11).overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: 0.5)) } else if token.form == .date { Image(systemName: "calendar").font(.system(size: 11)).foregroundStyle(Color.flame) }
            Text(token.form == .color ? "Couleur \(token.label.lowercased())" : token.form == .date ? "Gardé : \(token.label.lowercased())" : token.label).font(.label(12.5)).foregroundStyle(Color.ink)
        }
        .padding(.horizontal, 12).padding(.vertical, 6).glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// Le ciel du voyage dans le temps : de l'aube orangée au soir violet, les deux couleurs de la marque.
struct Dusk: View {
    var body: some View { LinearGradient(colors: [Color(hex: "#F59A4F"), Color(hex: "#EC6F5E"), Color(hex: "#A15FC4"), Color(hex: "#6A4BD0")], startPoint: .leading, endPoint: .trailing) }
}
/// La période comprise pendant la frappe, avec ses jours exacts.
private struct TimeLabel: View {
    let token: Token
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90").font(.system(size: 11, weight: .semibold)); Text(token.label).fontWeight(.semibold)
            if case let e = When.exact(token.value), !e.isEmpty, e.folded != token.label.folded { Text(e).opacity(0.85) }; Text("↩").opacity(0.75)
        }
        .font(.label(12.5)).foregroundStyle(.white).lineLimit(1).padding(.horizontal, 13).padding(.vertical, 7).background { Dusk().clipShape(.capsule) }.accessibilityElement(children: .combine)
    }
}

struct TokenPill: View {
    let token: Token
    var remove: () -> Void
    @State private var hover = false
    /// Une date voyage dans le temps : son étiquette porte un ciel.
    private var sky: Bool { token.form == .date && !token.not }
    var body: some View {
        HStack(spacing: 8) {
            switch token.form {
            case .color: Circle().fill(Color(hex: token.value)).frame(width: 18, height: 18).overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: 1))
            case .kind: Image(systemName: Kind(rawValue: token.value)?.symbol ?? "music.note").font(.system(size: 16, weight: .medium)).foregroundStyle(Color.flame)
            case .tag: Text("#").foregroundStyle(Color.flame)
            case .date: Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90").font(.system(size: 15, weight: .semibold)).foregroundStyle(sky ? .white : Color.flame)
            case .like: Mark(size: 18)
            case .object: Image(systemName: "eye").font(.system(size: 14, weight: .medium)).foregroundStyle(Color.flame)
            case .words: Image(systemName: "text.viewfinder").font(.system(size: 15, weight: .medium)).foregroundStyle(Color.flame)
            case .format: Image(systemName: "doc").font(.system(size: 14, weight: .medium)).foregroundStyle(Color.flame)
            default: EmptyView()
            }
            Text((token.not ? "sans " : "") + token.label).lineLimit(1)
            if hover { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(sky ? .white.opacity(0.85) : Color.soft).transition(.scale.combined(with: .opacity)) }
        }
        .font(.label(19, .medium)).foregroundStyle(sky ? .white : Color.ink).fixedSize().padding(.horizontal, 16).frame(height: 42)
        .background { if sky { Dusk().clipShape(.capsule).shadow(color: Color(hex: "#A15FC4").opacity(0.28), radius: 10, y: 4) } else { Capsule().fill(Color.paper) } }.overlay(Capsule().strokeBorder(sky ? .white.opacity(0.25) : Color.line, lineWidth: 1))
        .onHover { h in withAnimation(.quick) { hover = h } }.onTapGesture(perform: remove).hand().accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).help(token.form == .date ? "\(When.exact(token.value).prefix(1).uppercased())\(When.exact(token.value).dropFirst()). Un clic la retire." : "Retirer")
    }
}

/// Les piles que l'esprit forme tout seul, visibles dès que l'on touche la recherche.
struct StackShelf: View {
    var width: CGFloat
    @Environment(Model.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ScrollView(.horizontal) {
                HStack(alignment: .bottom, spacing: 26) {
                    ForEach(Array(model.store.stacks.enumerated()), id: \.element.kind) { i, s in
                        PileButton(cards: Array(s.cards.prefix(3)), title: s.kind.plural, count: s.cards.count, hot: model.stackPick == i) { withAnimation(.glide) { model.query.add(.kind(s.kind)) } }
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 6).padding(.top, 20).padding(.bottom, 6)
            }
            .scrollIndicators(.never).scrollClipDisabled()
            HStack(spacing: 11) {
                ForEach(Pigment.names, id: \.name) { p in
                    Button { withAnimation(.glide) { model.query.add(.color(p.hex, p.name)) } } label: { Circle().fill(Color(hex: p.hex)).frame(width: 22, height: 22).overlay(Circle().strokeBorder(Color.ink.opacity(0.1), lineWidth: 1)) }.buttonStyle(Pop()).help(p.name).accessibilityLabel(p.name)
                }
                Rectangle().fill(Color.line).frame(width: 1, height: 18).padding(.horizontal, 6)
                ForEach(model.store.tagCounts.prefix(max(3, Int(width - 420) / 110)), id: \.tag) { t in
                    Button { withAnimation(.glide) { model.query.add(.tag(t.tag)) } } label: { Text("#\(t.tag)").font(.label(12.5)).foregroundStyle(Color.soft).lineLimit(1) }.buttonStyle(Pop())
                }
            }
            // Remonter le temps : seulement les moments où l'on a gardé quelque chose.
            if case let times = model.store.moments, !times.isEmpty {
                HStack(spacing: 16) {
                    Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.faint)
                    ForEach(times) { t in Button { withAnimation(.glide) { model.query.add(t) } } label: { Text(t.label).font(.label(12.5)).foregroundStyle(Color.soft).lineLimit(1) }.buttonStyle(Pop()).help(When.exact(t.value)) }
                }
                .padding(.top, -8)
            }
        }
    }
}
struct Pop: ButtonStyle {
    @State private var hover = false
    @Environment(\.isEnabled) private var on
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(.rect).scaleEffect(configuration.isPressed ? 0.92 : hover && on ? 1.12 : 1).animation(.settle, value: hover).animation(.quick, value: configuration.isPressed).onHover { hover = $0 }.hand(on)
    }
}

struct PileButton: View {
    let cards: [Card], title: String, count: Int
    var hot = false
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            VStack(spacing: 11) {
                Pile(cards: cards, box: CGSize(width: 84, height: 84), spread: hover || hot)
                HStack(spacing: 5) { Text(title).foregroundStyle(hot || hover ? Color.ink : Color.soft); Text("\(count)").foregroundStyle(Color.faint) }.font(.label(12.5)).fixedSize()
            }
            // Tout le tas répond, pas seulement sa légende : les objets du dessus laissent passer les clics.
            .padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 6).contentShape(.rect).padding(.horizontal, -12).padding(.top, -14).padding(.bottom, -6)
        }
        .buttonStyle(.own).onHover { h in withAnimation(.settle) { hover = h } }.animation(.settle, value: hot)
    }
}

/// Trois cartes en éventail. Elles s'ouvrent quand on approche.
struct Pile: View {
    let cards: [Card], box: CGSize
    var spread = false
    var body: some View {
        ZStack {
            if cards.isEmpty { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.line, style: StrokeStyle(lineWidth: 1.4, dash: [5, 4])) }
            ForEach(Array(cards.enumerated().reversed()), id: \.element.id) { i, c in
                let side = [0.0, 1, -1][min(2, i)]
                MiniTile(card: c, box: box)
                    .rotationEffect(.degrees(side * (spread ? 11 : 4.5)), anchor: .bottom)
                    .offset(x: side * (spread ? box.width * 0.24 : box.width * 0.035), y: i == 0 ? (spread ? -box.height * 0.07 : 0) : 2)
                    .scaleEffect(i == 0 ? 1 : 0.95)
            }
        }
        .frame(width: box.width, height: box.height)
    }
}

/// Une carte entière réduite pour tenir dans une boîte, sans recomposer son contenu.
struct MiniTile: View {
    let card: Card, box: CGSize
    @Environment(\.noteFace) private var face
    @Environment(\.displayScale) private var scale
    var body: some View {
        let w: CGFloat = 230, natural = TileMetrics.height(card, w, face: face), h = card.kind.isObject || card.kind.isPicture ? natural : min(natural, w * max(1.05, box.height / box.width))
        let k = min(box.width / w, box.height / h)
        Group {
            if let plate = Plate(card, CGSize(width: w, height: h), scale * max(0.25, k)) { Resting(plate: plate) }
            else { Artwork(card: card, size: CGSize(width: w, height: h)).environment(\.setting, .shelf).environment(\.pointer, Pointer()) }
        }
            .frame(width: w, height: h, alignment: .top).scaleEffect(k).frame(width: w * k, height: h * k).allowsHitTesting(false)
    }
}
