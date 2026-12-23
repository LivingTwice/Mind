import SwiftUI
import UniformTypeIdentifiers

/// Colonnes calculées une fois, puis seules les cartes proches de l'écran existent.
@MainActor final class Plan {
    var frames: [String: CGRect] = [:]
    var order: [(id: String, rect: CGRect)] = []
    var height: CGFloat = 0
    var column: CGFloat = 250
    var origin = CGPoint.zero
    private var key = 0
    /// Empreinte de la disposition. Elle ne bouge que si une carte bouge vraiment.
    private(set) var stamp = 0
    static let gap: CGFloat = 26

    static func columns(_ width: CGFloat, _ density: Double) -> Int { min(24, max(2, Int((min(width, 12000) + gap) / (density + gap)))) }

    func lay(_ cards: [Card], width: CGFloat, density: Double, face: NoteFace, minimal: Bool, first: CGFloat, revision: Int) {
        var h = Hasher(); h.combine(revision); h.combine(width); h.combine(density); h.combine(face); h.combine(minimal); h.combine(first); h.combine(cards.count); h.combine(cards.first?.id); h.combine(cards.last?.id); h.combine(cards.dropFirst(cards.count / 2).first?.id)
        let k = h.finalize()
        guard k != key else { return }
        key = k
        let n = Self.columns(width, density)
        column = ((width - Self.gap * CGFloat(n - 1)) / CGFloat(n)).rounded(.down)
        var tops = [CGFloat](repeating: 0, count: n)
        if first > 0 { tops[0] = first + Self.gap }
        frames.removeAll(keepingCapacity: true); order.removeAll(keepingCapacity: true)
        var trace = Hasher(); trace.combine(first)
        for c in cards {
            var i = 0
            for j in 1..<n where tops[j] < tops[i] - 1 { i = j }
            let art = TileMetrics.height(c, column, face: face)
            let rect = CGRect(x: CGFloat(i) * (column + Self.gap), y: tops[i], width: column, height: art)
            frames[c.id] = rect; order.append((c.id, rect)); trace.combine(c.id); trace.combine(rect.minX); trace.combine(rect.minY); trace.combine(rect.height)
            tops[i] += art + (TileMetrics.caption(c, minimal: minimal) == nil ? 0 : TileMetrics.captionHeight) + Self.gap
        }
        height = max(0, (tops.max() ?? 0) - Self.gap); stamp = trace.finalize()
    }
    /// Rangs des cartes à portée ; l'ordre suit celui des cartes posées.
    func visible(_ from: CGFloat, _ to: CGFloat) -> [Int] {
        order.indices.filter { order[$0].rect.maxY + 40 > from && order[$0].rect.minY < to }
    }
}

/// Une place à l'écran, tenue sans prévenir personne.
final class Spot { var frame = CGRect.zero }

struct Masonry: View {
    let cards: [Card]
    var width: CGFloat, travel: Travel?, view: CGFloat
    var composer = false
    @Environment(Model.self) private var model
    @Environment(\.noteFace) private var face
    @Environment(\.displayScale) private var scale
    @State private var plan = Plan()
    /// Ce qui vit autour de l'écran, et ce qui se prépare plus loin : une image prête d'avance coûte bien moins qu'une carte vivante.
    private static let near: CGFloat = 340, far: CGFloat = 1500
    @State private var name = UUID().uuidString
    @State private var born = Date()
    /// Vrai une seule fois : à l'ouverture de l'app, tout est là d'emblée. Les pages suivantes entrent en vague.
    private static var curtain = true
    @State private var waves = !Masonry.curtain

    var body: some View {
        let first: CGFloat = composer ? model.sheet(view) : 0
        let _ = plan.lay(cards, width: width, density: model.density, face: face, minimal: model.minimal, first: first, revision: model.store.revision)
        let at = CGFloat(travel?.step ?? 0) * Travel.stride
        let shown = travel == nil ? cards : plan.visible(at - Self.near, at + view + Self.near).compactMap { cards.indices.contains($0) ? cards[$0] : nil }
        let thinking = model.store.thinking, picked = model.selection, away = model.opened, coming = model.keeper.landing, wave = waves && Date().timeIntervalSince(born) < 0.3
        ZStack(alignment: .topLeading) {
            if composer {
                ComposerTile(room: model.sheet(view)).frame(width: plan.column, height: first).zIndex(model.composing ? 50 : 0)
            }
            ForEach(shown) { c in
                let r = plan.frames[c.id] ?? .zero
                TileView(card: c, size: r.size, minimal: model.minimal, thinking: thinking.contains(c.id), chosen: picked.contains(c.id), away: away == c.id, coming: coming.contains(c.id), delay: wave ? 0.01 + min(0.22, Double(r.minY) / 5200 + Double(r.minX) / 9000) : 0)
                    .equatable()
                    .offset(x: r.minX, y: r.minY)
                    .transition(.asymmetric(insertion: .scale(scale: 0.9).combined(with: .opacity), removal: .scale(scale: 0.94).combined(with: .opacity)))
            }
        }
        .frame(width: width, height: max(plan.height, first), alignment: .topLeading)
        .animation(.glide, value: plan.stamp)
        .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { plan.origin = $0 }
        .onChange(of: Int(at / 280), initial: true) { prepare(at) }
        .onChange(of: plan.stamp) { prepare(at) }
        .overlay(alignment: .topLeading) {
            // La carte dont parle le menu reste désignée.
            if case .card(let id) = model.aside?.about, let r = plan.frames[id] { RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(Color.flame.opacity(0.85), lineWidth: 2).padding(-6).frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY).allowsHitTesting(false).transition(.opacity) }
        }
        .onAppear { Self.curtain = false; model.grounds[name] = { [plan] p in let q = CGPoint(x: p.x - plan.origin.x, y: p.y - plan.origin.y); return plan.order.first { $0.rect.contains(q) }.map { .card($0.id) } }; model.locators[name] = { [plan] id in plan.frames[id]?.offsetBy(dx: plan.origin.x, dy: plan.origin.y) } }
        .onDisappear { model.locators[name] = nil; model.grounds[name] = nil }
    }
}

extension Masonry {
    /// Les planches et les photos des prochains écrans se dessinent hors du fil principal, avant que leurs cartes n'existent.
    private func prepare(_ at: CGFloat) {
        guard travel != nil else { return }
        for i in plan.visible(at - Self.far, at + view + Self.far) where cards.indices.contains(i) {
            let c = cards[i], size = plan.order[i].rect.size
            if let p = Plate(c, size, scale) { if ImageBank.shared.cached(p) == nil { Task.detached(priority: .utility) { _ = await ImageBank.shared.load(p) } } }
            else if !c.cover.isEmpty { let side = max(size.width, size.height) * scale; if !ImageBank.shared.sharp(c.cover, side) { Task.detached(priority: .utility) { _ = await ImageBank.shared.load(c.cover, side) } } }
        }
    }
}

// MARK: Carte

/// Ne se recompose que si sa propre carte change : le reste de la grille peut vivre sans la déranger.
struct TileView: View, Equatable {
    let card: Card, size: CGSize, minimal: Bool, thinking: Bool, chosen: Bool, away: Bool, coming: Bool
    let delay: Double
    @Environment(Model.self) private var model
    @Environment(\.calm) private var calm
    @Environment(\.displayScale) private var scale
    @State private var hover = false
    @State private var landed: Bool
    @State private var aimed = false
    /// L'objet complet remplace sa planche tant que le pointeur est là, et le temps de se refermer.
    @State private var awake = false
    /// L'image de l'objet éveillé, tenue ici : si le cache se vide entre-temps, elle ne disparaît pas sous le pointeur.
    @State private var held: Held?

    init(card: Card, size: CGSize, minimal: Bool, thinking: Bool, chosen: Bool, away: Bool, coming: Bool, delay: Double) {
        self.card = card; self.size = size; self.minimal = minimal; self.thinking = thinking; self.chosen = chosen; self.away = away; self.coming = coming; self.delay = delay
        _landed = State(initialValue: delay == 0)
    }
    nonisolated static func == (a: TileView, b: TileView) -> Bool { a.size == b.size && a.minimal == b.minimal && a.thinking == b.thinking && a.chosen == b.chosen && a.away == b.away && a.coming == b.coming && a.card == b.card }

    var body: some View {
        VStack(spacing: 0) {
            art
                .frame(width: size.width, height: size.height)
                .overlay { if thinking { Halo(shape: RoundedRectangle(cornerRadius: 14, style: .continuous), width: 2.2).padding(-5).transition(.opacity) } }
                .overlay { if chosen || aimed { RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(Color.flame, lineWidth: 2.5).padding(-6) } }
                .overlay(alignment: .topLeading) { marks }
                .overlay(alignment: .bottomTrailing) { if hover && model.selection.isEmpty { TileActions(card: card).padding(10).transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .bottomTrailing))) } }
                .modifier(Touchdown(landing: coming, radius: card.kind.isObject ? 5 : 14))
                .contentShape(.rect)
                .onTapGesture(perform: tap).hand()
            if let title = TileMetrics.caption(card, minimal: minimal) {
                Text(title).font(.label(12.5)).foregroundStyle(hover ? Color.ink : Color.soft).lineLimit(1).truncationMode(.tail)
                    .frame(width: size.width, height: TileMetrics.captionHeight, alignment: .bottom)
            }
        }
        .opacity(away || coming ? 0 : landed || calm ? 1 : 0)
        .offset(y: landed || calm ? 0 : 34)
        .scaleEffect(chosen ? 0.965 : 1)
        .animation(.settle, value: chosen)
        .zIndex(hover ? 1 : 0)
        .onHover(perform: point)
        .onAppear { if !landed { withAnimation(.glide.delay(delay)) { landed = true } } }
        .onDrag { model.dragging = card.id; return provider }
        .takesCards(model, place: { [id = card.id] p in model.locate(id).map { CGPoint(x: $0.minX + p.x, y: $0.minY + p.y) } ?? Catch.pointer(p) }, aimed: { aimed = $0 }, take: receive)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(card.kind.label), \(card.name)").accessibilityAddTraits(.isButton).accessibilityAction { tap() }
        .accessibilityAction(named: "Actions") { if let r = model.locate(card.id) { _ = model.summon(CGPoint(x: r.midX, y: r.midY)) } }
    }

    @ViewBuilder private var art: some View {
        let plate = Plate(card, size, scale)
        ZStack {
            // La planche reste là, invisible, et garde son image : au départ du pointeur, elle revient sans rien redemander au cache.
            if let plate { Resting(plate: plate).opacity(awake ? 0 : 1).animation(nil, value: awake).transition(.identity) }
            if awake || plate == nil { Artwork(card: card, size: size, toggle: toggle).tilts(card.kind.isObject ? 9 : 4, lift: card.kind.isObject ? 1.03 : 1.014).environment(\.held, held).transition(.identity) }
        }
    }
    private func point(_ inside: Bool) {
        if inside {
            guard !model.rolling else { model.under = (card.id, wake); return }
            wake()
        } else {
            if model.under?.id == card.id { model.under = nil }
            guard hover else { return }
            withAnimation(.quick) { hover = false }
            Task { try? await Task.sleep(for: .milliseconds(750)); if !hover { awake = false; held = nil } }
        }
    }
    private func wake() {
        withAnimation(.quick) { hover = true }
        guard !awake else { return }
        // L'objet ne remplace sa planche qu'une fois son image prête : sinon, un aplat de couleur passerait un instant.
        let side = max(size.width, size.height) * scale
        if card.cover.isEmpty { awake = true; return }
        if ImageBank.shared.sharp(card.cover, side), let hit = ImageBank.shared.cached(card.cover, side) { held = Held(file: card.cover, image: hit); awake = true; return }
        Task { [file = card.cover] in
            let fresh = await ImageBank.shared.load(file, side)
            guard hover else { return }
            held = fresh.map { Held(file: file, image: $0) }; awake = true
        }
    }
    @ViewBuilder private var marks: some View {
        HStack(spacing: 5) {
            if card.done { Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white).frame(width: 20, height: 20).background(Color.flame, in: .circle) }
            if card.phase == .failed { Image(systemName: "wifi.exclamationmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white).frame(width: 20, height: 20).background(.black.opacity(0.55), in: .circle).help("Page hors d’atteinte. Clic droit pour réessayer.") }
            if !card.memo.clean.isEmpty { MemoMark(card: card) }
            if card.hidden { Image(systemName: "eye.slash.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.white).frame(width: 20, height: 20).background(.black.opacity(0.55), in: .circle) }
        }
        .padding(9)
    }
    private func tap() {
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) || flags.contains(.shift) || !model.selection.isEmpty { model.selection.formSymmetricDifference([card.id]) } else { model.open(card.id) }
    }
    private func toggle(_ line: Int) { model.store.update(card.id) { $0.text = $0.text.togglingTask(line) } }

    private var provider: NSItemProvider {
        let p = Model.parcel(card.id)
        let file = card.media.isEmpty ? card.cover : card.media
        if !file.isEmpty {
            let url = model.store.file(file)
            p.registerFileRepresentation(forTypeIdentifier: (UTType(filenameExtension: url.pathExtension) ?? .data).identifier, visibility: .all) { done in done(url, false, nil); return nil }
        } else if let u = URL(string: card.way), !card.way.isEmpty { p.registerObject(u as NSURL, visibility: .all) }
        p.suggestedName = card.name
        return p
    }
    /// Une carte lâchée sur une autre crée un lien.
    private func receive() -> Bool {
        defer { model.dragging = nil }
        guard let other = model.dragging, other != card.id else { return false }
        model.store.update(card.id) { if !$0.links.contains(other) { $0.links.append(other) } }
        model.say("Cartes liées."); return true
    }
}

private struct TileActions: View {
    let card: Card
    @Environment(Model.self) private var model
    var body: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 6) {
                if card.deleted != nil { GlassDot("arrow.uturn.backward", "Restaurer") { model.store.recall([card.id]) } }
                else {
                    if card.phase == .failed { GlassDot("arrow.clockwise", "Réessayer") { model.keeper.refresh(card.id) } }
                    if card.kind == .manuscript { GlassDot("pencil.line", "Écrire") { model.focus = card.id } }
                    if card.isReadable { GlassDot("book", card.progress > 0.01 && !card.done ? "Reprendre la lecture" : "Lire") { model.open(card.id); model.reading = true } }
                    if card.kind.isPicture, Vibe.visible(card) { GlassDot("sparkles.rectangle.stack", "Même vibe") { model.vibe(card.id) } }
                    if let u = URL(string: card.way), !card.way.isEmpty { GlassDot("arrow.up.right", "Ouvrir l’original") { NSWorkspace.shared.open(u) } }
                    GlassDot(card.pinned == nil ? "pin" : "pin.fill", card.pinned == nil ? "Garder en tête" : "Retirer du Top of Mind") { model.pin(card) }
                }
            }
        }
    }
}
/// Une pensée accompagne cette carte : elle se devine, et se lit au survol. Ses tâches se comptent.
private struct MemoMark: View {
    let card: Card
    var body: some View {
        let (done, total) = Card.tasks(in: card.memo)
        HStack(spacing: 4) {
            Image(systemName: total > 0 ? "checklist" : "text.bubble.fill").font(.system(size: 9, weight: .bold))
            if total > 0 { Text("\(done)/\(total)").font(.label(10, .bold)).monospacedDigit() }
        }
        .foregroundStyle(.white).padding(.horizontal, total > 0 ? 7 : 0).frame(minWidth: 20, minHeight: 20).background(total > 0 && done == total ? AnyShapeStyle(Color.flame) : AnyShapeStyle(.black.opacity(0.55)), in: .capsule).help(card.memo.stripped.clean.clipped(400))
    }
}
struct GlassDot: View {
    var symbol: String, help: String, size: CGFloat, action: () -> Void
    init(_ symbol: String, _ help: String, size: CGFloat = 30, action: @escaping () -> Void) { self.symbol = symbol; self.help = help; self.size = size; self.action = action }
    var body: some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(Color.ink).contentTransition(.symbolEffect(.replace)).frame(width: size, height: size).contentShape(.circle) }
            .buttonStyle(.pill).glassEffect(.regular.interactive(), in: .circle).help(help).accessibilityLabel(help)
    }
}

// MARK: Nouvelle note

struct ComposerTile: View {
    /// La place que la grille lui donne. Au-delà, le texte défile et s'estompe.
    var room: CGFloat = 132
    @Environment(Model.self) private var model
    @Environment(\.noteFace) private var face
    @AppStorage("draft") private var draft = ""
    @Environment(\.colorScheme) private var scheme
    @State private var writer = Writer()
    @State private var hover = false
    /// Dans une boîte : la place change à chaque pixel défilé, sans que la case ait à se redessiner.
    @State private var spot = Spot()
    /// Ce que prennent la marge du haut et la rangée de boutons.
    static let above: CGFloat = 16, below: CGFloat = 50

    var body: some View {
        let on = model.composing, over = model.written > room - Self.above - Self.below + 1
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                if draft.isEmpty { Text(on ? "Une idée, un lien, une liste…" : "Nouvelle note").font(.voice(on ? 14 : 20)).italic().foregroundStyle(Color.faint).padding(.leading, 5).padding(.top, 2).allowsHitTesting(false) }
                // Même feuille vivante que les notes, à la mesure de la carte qu'elle deviendra : listes, cases, « / » et « [[ ».
                PadView(writer: writer, text: draft, code: false, face: face, size: 14, column: 9000, top: 2, focus: false, ink: NSColor(Color.ink), margin: 0, cut: .tile, grown: { h in if model.written != h { withAnimation(model.written == 0 ? nil : .settle) { model.written = h } } })
                    .mask(alignment: .bottom) { VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .black.opacity(over ? 0 : 1)], startPoint: .top, endPoint: .bottom).frame(height: on ? 18 : 44) } }
            }
            .overlay(alignment: .topLeading) { if on { PromptMenu(writer: writer) } }
            .padding(.horizontal, 13).padding(.top, Self.above).zIndex(2)
            HStack(spacing: 10) {
                if on {
                    Button { let t = draft; empty(); model.newNote(t) } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }.help("Écrire en grand")
                    Text("⌘↩").font(.label(11)).foregroundStyle(Color.faint)
                    Spacer()
                    keepButton
                } else {
                    Button { model.keeper.paste(space: model.space?.id) } label: { Image(systemName: "doc.on.clipboard") }.help("Garder le presse-papiers  ⇧⌘V")
                    Button { model.pickFiles() } label: { Image(systemName: "paperclip") }.help("Choisir des fichiers  ⌘O")
                    Spacer()
                    // Un brouillon laissé là se termine d'un geste.
                    if draft.clean.isEmpty { Button { model.panel = .studio(Making(rawValue: UserDefaults.standard.string(forKey: "making") ?? "") ?? .book) } label: { Image(systemName: "plus").foregroundStyle(hover ? Color.flame : Color.faint).rotationEffect(.degrees(hover ? 90 : 0)).contentShape(.rect) }.help("Créer autre chose  ⌥⌘N") }
                    else { keepButton }
                }
            }
            .buttonStyle(.icon).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.soft).padding(.horizontal, 18).frame(height: Self.below)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.paper, in: .rect(cornerRadius: 14, style: .continuous))
        .overlay { if on { Halo(shape: RoundedRectangle(cornerRadius: 14, style: .continuous), width: 1.8) } else { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.line.opacity(0.7), lineWidth: 0.8) } }
        .shadow(color: .black.opacity(on ? 0.14 : 0.05), radius: on ? 26 : 6, y: on ? 14 : 2)
        .onHover { h in withAnimation(.settle) { hover = h } }
        .onTapGesture { focus(true) }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { spot.frame = $0 }
        .onAppear(perform: setUp)
        .onChange(of: model.composing) { _, c in if c != isFocused { focus(c) } }
    }
    private var keepButton: some View {
        Button(action: keep) { Text("Garder").font(.label(12.5, .semibold)).foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 6).background(Color.flame, in: .capsule) }.buttonStyle(.word).disabled(draft.clean.isEmpty).opacity(draft.clean.isEmpty ? 0.4 : 1).help("Garder  ⌘↩")
    }
    private var isFocused: Bool { writer.pad.map { $0.window?.firstResponder === $0 } ?? false }
    private func focus(_ on: Bool) { guard let p = writer.pad else { return }; p.window?.makeFirstResponder(on ? p : nil) }
    private func empty() { draft = ""; writer.pad?.clear(); focus(false) }
    private func setUp() {
        writer.change = { draft = $0 }
        writer.connect(model)
        writer.submit = keep
        writer.focused = { f in DispatchQueue.main.async {
            // Refermée, la feuille revient à sa première ligne ; rouverte, elle reprend là où l'on s'était arrêté.
            if !f { writer.pad?.scroll(.zero) } else if let p = writer.pad { p.scrollRangeToVisible(p.selectedRange()) }
            if model.composing != f { withAnimation(.glide) { model.composing = f } }
        } }
        if model.composing { focus(true) }
    }
    private func keep() {
        guard !draft.clean.isEmpty else { return }
        let t = draft
        empty()
        model.keeper.keep(text: t, space: model.space?.id, from: spot.frame.width > 1 ? spot.frame : nil)
    }
}
extension Model {
    /// La hauteur de la feuille de l'accueil : celle de son texte, entre deux bornes. Refermée, elle n'en montre que le début.
    func sheet(_ view: CGFloat) -> CGFloat {
        let full = written + ComposerTile.above + ComposerTile.below
        return composing ? min(max(188, full + 14), max(300, min(620, view * 0.72))) : min(max(132, full), 236)
    }
}

// MARK: Top of Mind

struct TopOfMind: View {
    @Environment(Model.self) private var model
    @State private var over: String?
    @State private var aimed = false
    private let h: CGFloat = 128

    var body: some View {
        let row = model.store.pinned
        if !row.isEmpty || model.dragging != nil {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text("Top of Mind").font(.voice(17)).italic().foregroundStyle(Color.soft)
                    if row.count > Store.shelf - 2 { Text("\(row.count) sur \(Store.shelf)").font(.label(11)).foregroundStyle(Color.faint) }
                }
                ScrollView(.horizontal) {
                    HStack(alignment: .bottom, spacing: 24) {
                        ForEach(row) { c in
                            ShelfItem(card: c, height: h)
                                .overlay(alignment: .leading) { if over == c.id { Capsule().fill(Color.flame).frame(width: 3).offset(x: -13.5).transition(.scale(scale: 0.3).combined(with: .opacity)) } }
                                .onDrag { model.dragging = c.id; return Model.parcel(c.id) }
                                .takesCards(model, aimed: { t in withAnimation(.quick) { over = t ? c.id : over == c.id ? nil : over } }) { put(before: c.id) }
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }
                        if model.dragging != nil, row.count < Store.shelf {
                            RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(aimed ? Color.flame : Color.line, style: StrokeStyle(lineWidth: 1.6, dash: [6, 5])).frame(width: 104, height: h)
                                .overlay(Image(systemName: "pin").font(.system(size: 17)).foregroundStyle(aimed ? Color.flame : Color.faint)).contentShape(.rect)
                                .takesCards(model, aimed: { aimed = $0 }) { put(before: nil) }.transition(.scale(scale: 0.8).combined(with: .opacity))
                        }
                    }
                    .padding(.horizontal, 4).padding(.vertical, 12)
                }
                .scrollIndicators(.never).scrollClipDisabled().padding(.vertical, -10)
            }
            .animation(.glide, value: row.map(\.id))
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
    private func put(before other: String?) -> Bool {
        defer { model.dragging = nil; over = nil }
        guard let id = model.dragging, id != other else { return false }
        guard model.store[id]?.pinned != nil || model.store.pinned.count < Store.shelf else { model.say("Huit choses en tête, c’est déjà beaucoup."); return true }
        withAnimation(.glide) { model.store.pin(id, before: other) }
        return true
    }
}

/// Une carte posée sur l'étagère, à hauteur constante.
struct ShelfItem: View {
    let card: Card, height: CGFloat
    @Environment(Model.self) private var model
    @Environment(\.noteFace) private var face
    @State private var spot = Spot()
    /// La largeur à laquelle elle se dessine avant d'être réduite.
    static let width: CGFloat = 230
    var body: some View {
        let w = Self.width, natural = TileMetrics.height(card, w, face: face), full = card.kind.isWriting ? min(natural, 250) : natural
        let k = min(height / full, 190 / w)
        Artwork(card: card, size: CGSize(width: w, height: full)).environment(\.setting, .shelf).tilts(8, lift: 1.05)
            .frame(width: w, height: full).scaleEffect(k).frame(width: w * k, height: full * k)
            .opacity(model.opened == card.id ? 0 : 1)
            .contentShape(.rect).onTapGesture { model.open(card.id, from: spot.frame) }.hand()
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { spot.frame = $0 }
            .ground("shelf-" + card.id, .card(card.id)).help(card.name).accessibilityElement(children: .ignore).accessibilityLabel("\(card.kind.label), \(card.name)").accessibilityAddTraits(.isButton).accessibilityAction { model.open(card.id, from: spot.frame) }
    }
}
