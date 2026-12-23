import SwiftUI
import UniformTypeIdentifiers

/// Reçoit les dépôts venus d'ailleurs et suit le pointeur tant que l'on hésite.
struct Catch: DropDelegate {
    let model: Model
    /// Du repère de la vue survolée à celui de la fenêtre.
    var place: (CGPoint) -> CGPoint = { $0 }
    static let types: [UTType] = [.fileURL, .image, .url, .plainText]
    /// Les fichiers du geste, demandés au geste lui-même. Jamais au presse-papiers « drag » du système : la pile du Dock et certains navigateurs n'y écrivent pas, et l'on y relirait le dépôt d'avant.
    private static func files(_ info: DropInfo) -> [NSItemProvider] { info.itemProviders(for: [.fileURL]).filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) } }
    private static func open(_ files: [NSItemProvider], _ then: @escaping @MainActor ([URL]) -> Void) {
        final class Basket: @unchecked Sendable { let lock = NSLock(); var files: [Int: URL] = [:] }
        let basket = Basket(), group = DispatchGroup()
        for (i, p) in files.enumerated() {
            group.enter()
            _ = p.loadObject(ofClass: URL.self) { url, _ in if let url, url.isFileURL { basket.lock.withLock { basket.files[i] = url } }; group.leave() }
        }
        group.notify(queue: .main) { MainActor.assumeIsolated { then(basket.files.sorted { $0.key < $1.key }.map(\.value)) } }
    }
    /// Position de la souris dans la fenêtre, pour les vues qui ignorent où elles se trouvent.
    @MainActor static func pointer(_: CGPoint) -> CGPoint {
        guard let w = NSApp.windows.first(where: { $0.identifier?.rawValue == "main" }) else { return .zero }
        let p = w.convertPoint(fromScreen: NSEvent.mouseLocation); return CGPoint(x: p.x, y: w.frame.height - p.y)
    }
    /// Une carte déplacée dans Mind n'est pas un import.
    func validateDrop(info: DropInfo) -> Bool { !info.hasItemsConforming(to: [.mindCard]) }
    func dropEntered(info: DropInfo) {
        model.leaving?.cancel(); model.dragging = nil
        model.dropPoint = place(info.location); model.dropCount = max(1, Self.files(info).count, info.itemProviders(for: Self.types).count)
        let alone = model.dropCount == 1
        model.refacing = alone && info.hasItemsConforming(to: [.image]) && wearer != nil
        model.fitting = alone && info.hasItemsConforming(to: [.epub, .pdf]) && waiting != nil
        withAnimation(.settle) { model.dropping = true }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { let p = place(info.location); withAnimation(.interactiveSpring(duration: 0.2)) { model.dropPoint = p }; return DropProposal(operation: .copy) }
    /// D'une carte à l'autre, on sort puis on rentre : le voile n'en clignote pas.
    func dropExited(info: DropInfo) {
        model.leaving?.cancel()
        model.leaving = Task { [model] in try? await Task.sleep(for: .milliseconds(90)); if !Task.isCancelled { withAnimation(.glide) { model.dropping = false } } }
    }
    func performDrop(info: DropInfo) -> Bool {
        // Lâché sur la fenêtre, tout s'y voit arriver : rien à redire dehors.
        model.leaving?.cancel(); model.silent = Date().addingTimeInterval(20)
        withAnimation(.glide) { model.dropping = false }
        let files = Self.files(info), rest = info.itemProviders(for: Self.types), space = model.space?.id, at = place(info.location), wear = wearer, book = waiting
        guard files.isEmpty else {
            Self.open(files) { [model] urls in
                let one = urls.count == 1 ? urls[0] : nil, ext = one?.pathExtension.lowercased() ?? ""
                if let one, let wear, Files.images.contains(ext) { if let d = try? Data(contentsOf: one) { wear(d) } }
                else if let one, let book, ["epub", "pdf"].contains(ext) { model.fit(book, with: one) }
                else if urls.isEmpty { model.say("Ce fichier n’a pas pu être lu.") }
                else { model.keeper.keep(files: urls, space: space, at: at) }
            }
            return true
        }
        if let wear, rest.count == 1, rest[0].hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            rest[0].loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { d, _ in if let d { Task { @MainActor in wear(d) } } }
        } else { model.keeper.drop(rest, space: space, at: at) }
        return true
    }
}
private extension Catch {
    /// Le livre ouvert, s'il n'a pas encore son fichier.
    var waiting: String? { guard model.panel == nil, let id = model.opened, let c = model.store[id], c.kind == .book, c.media.isEmpty else { return nil }; return id }
    /// Ce qui attend une image : l'atelier d'abord, la carte ouverte ensuite.
    var wearer: ((Data) -> Void)? {
        if let d = model.dresser { return d }
        guard model.panel == nil, let id = model.opened, let c = model.store[id], !c.kind.isWriting, ![.palette, .place].contains(c.kind) else { return nil }
        return { [model] d in model.reface(id, data: d) }
    }
}
/// Une vue qui accueille une carte de Mind. macOS s'arrête à la première vue qui intercepte un geste : tout ce qui n'est pas une carte est donc remis à la fenêtre.
private struct CardCatch: DropDelegate {
    let rest: Catch, aimed: (Bool) -> Void, take: () -> Bool
    private func mine(_ i: DropInfo) -> Bool { i.hasItemsConforming(to: [.mindCard]) }
    func validateDrop(info: DropInfo) -> Bool { true }
    func dropEntered(info: DropInfo) { if mine(info) { aimed(true) } else { rest.dropEntered(info: info) } }
    func dropUpdated(info: DropInfo) -> DropProposal? { mine(info) ? DropProposal(operation: .move) : rest.dropUpdated(info: info) }
    func dropExited(info: DropInfo) { if mine(info) { aimed(false) } else { rest.dropExited(info: info) } }
    func performDrop(info: DropInfo) -> Bool { if mine(info) { aimed(false); return take() }; return rest.performDrop(info: info) }
}
extension View {
    func takesCards(_ model: Model, place: @escaping (CGPoint) -> CGPoint = Catch.pointer, aimed: @escaping (Bool) -> Void, take: @escaping () -> Bool) -> some View {
        onDrop(of: [.mindCard] + Catch.types, delegate: CardCatch(rest: Catch(model: model, place: place), aimed: aimed, take: take))
    }
}

/// La grille reste visible, la lumière suit le pointeur : on voit où l'on pose.
struct DropVeil: View {
    @Environment(Model.self) private var model
    var body: some View {
        GeometryReader { g in
            if model.dropping {
                let p = model.dropPoint, n = model.dropCount
                ZStack(alignment: .topLeading) {
                    Color.canvas.opacity(0.62)
                    Circle().fill(AngularGradient(colors: Halo<Circle>.spectrum, center: .center)).frame(width: 330, height: 330).blur(radius: 78).opacity(0.72).position(p)
                    ForEach(0..<3, id: \.self) { i in Ring(delay: Double(i) * 0.55).position(p) }
                    Halo(shape: RoundedRectangle(cornerRadius: 26, style: .continuous), width: 2.5).padding(10)
                    VStack(spacing: 6) {
                        Text(model.refacing ? "Lâche pour changer son image." : model.fitting ? "Lâche pour le lire ici." : "Lâche, c’est retenu.").font(.voice(model.refacing || model.fitting ? 26 : 34)).italic().foregroundStyle(Color.ink)
                        if !model.refacing, !model.fitting { Text(n > 1 ? "\(n) éléments\(place)" : "Un élément\(place)").font(.label(13)).foregroundStyle(Color.soft) }
                    }
                    .padding(.horizontal, 30).padding(.vertical, 18).glassEffect(.regular, in: .capsule)
                    .position(x: g.size.width / 2, y: p.y > g.size.height - 210 ? 110 : g.size.height - 84).animation(.glide, value: p.y > g.size.height - 210)
                }
                .transition(.opacity)
            }
        }
        .ignoresSafeArea().allowsHitTesting(false)
    }
    private var place: String { model.space.map { " pour \($0.name)" } ?? "" }
    private struct Ring: View {
        let delay: Double
        @State private var out = false
        var body: some View {
            Circle().strokeBorder(Color.flame.opacity(out ? 0 : 0.7), lineWidth: out ? 0.6 : 3).frame(width: out ? 260 : 44, height: out ? 260 : 44)
                .onAppear { withAnimation(.easeOut(duration: 1.65).repeatForever(autoreverses: false).delay(delay)) { out = true } }
        }
    }
}

// MARK: Vol

/// Lancer en cloche d'un cadre à l'autre. La cible peut bouger en route : la grille se réorganise à chaque arrivée.
private struct Toss: ViewModifier, Animatable {
    var t: Double
    let from: CGRect
    var to: CGRect
    let lean: Double
    var animatableData: AnimatablePair<Double, CGRect.AnimatableData> {
        get { AnimatablePair(t, to.animatableData) }
        set { t = newValue.first; to.animatableData = newValue.second }
    }
    func body(content: Content) -> some View {
        let k = CGFloat(t), arc = CGFloat(sin(.pi * min(1, max(0, t)))), a = CGPoint(x: from.midX, y: from.midY), b = CGPoint(x: to.midX, y: to.midY)
        let peak = CGPoint(x: a.x + (b.x - a.x) * 0.3, y: max(40, min(a.y, b.y) - 70)), w = max(1, to.width)
        let x = (1 - k) * (1 - k) * a.x + 2 * (1 - k) * k * peak.x + k * k * b.x, y = (1 - k) * (1 - k) * a.y + 2 * (1 - k) * k * peak.y + k * k * b.y
        content.frame(width: to.width, height: to.height)
            .scaleEffect(max(0.01, (from.width + (w - from.width) * k) / w * (1 + arc * 0.07)))
            .rotationEffect(.degrees(lean * Double(1 - k) + Double(arc) * (b.x < a.x ? -7 : 7)))
            .shadow(color: .black.opacity(0.22 * Double(arc)), radius: 30 * arc, y: 26 * arc)
            .position(x: x, y: y)
    }
}

struct ArrivalLayer: View {
    @Environment(Model.self) private var model
    var body: some View {
        GeometryReader { g in
            ForEach(Array(model.keeper.parcels.enumerated()), id: \.element.id) { i, p in
                ParcelView(parcel: p, room: g.size, lean: i % 2 == 0 ? -4 : 4).zIndex(Double(i))
            }
        }
        .ignoresSafeArea().allowsHitTesting(false)
    }
}

private struct ParcelView: View {
    let parcel: Parcel, room: CGSize, lean: Double
    @State private var aim: Task<Void, Never>?
    @Environment(Model.self) private var model
    @State private var shown = false
    @State private var t = 0.0
    @State private var goal: CGRect?
    @State private var home = true
    @Environment(\.displayScale) private var scale

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let card = parcel.card, let goal = goal ?? (bare ? parcel.origin : nil) {
                ZStack {
                    if let plate = Plate(card, goal.size, scale) { Resting(plate: plate) } else { Artwork(card: card, size: goal.size).environment(\.pointer, Pointer()) }
                    if parcel.image != nil || !parcel.name.isEmpty { sleeve.modifier(Melt(t: t)) }
                }
                .opacity(home ? 1 : max(0, 1.5 - t * 1.6))
                .modifier(Toss(t: t, from: parcel.origin, to: goal, lean: bare ? 0 : lean))
            } else {
                waiting.position(x: parcel.origin.midX, y: parcel.origin.midY)
            }
        }
        .onAppear { withAnimation(.spring(duration: 0.5, bounce: 0.38)) { shown = true } }
        .task(id: parcel.card?.id) { if let c = parcel.card { await fly(c) } }
        // Une autre carte vient de prendre la première place : celle-ci vise sa nouvelle case.
        .onChange(of: model.store.revision) { guard t > 0, home, let id = parcel.card?.id else { return }; aim?.cancel(); aim = Task { try? await Task.sleep(for: .milliseconds(30)); if !Task.isCancelled, let r = model.locate(id), r != goal { withAnimation(.glide) { goal = r } } } }
        .transition(.identity)
    }

    /// Une carte composée dans Mind : elle part de son propre aperçu, sans pochette provisoire.
    private var bare: Bool { parcel.image == nil && parcel.name.isEmpty }
    private var waiting: some View {
        let lost = parcel.stage == .lost, wide = parcel.image.map { Double($0.width) / Double(max(1, $0.height)) } ?? 0.78, side = parcel.origin.width
        let w = wide > 1 ? side : side * max(0.55, wide), h = wide > 1 ? side / min(2, wide) : side
        return VStack(spacing: 11) {
            sleeve.frame(width: w, height: h)
                .overlay { if !lost { Halo(shape: RoundedRectangle(cornerRadius: 14, style: .continuous), width: 2.4).padding(-6) } }
                .overlay(alignment: .topTrailing) { if lost { Image(systemName: "exclamationmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(.white).frame(width: 24, height: 24).background(Color.flame, in: .circle).offset(x: 9, y: -9) } }
                .floating(1.1).rotationEffect(.degrees(lean))
                .phaseAnimator([0.0, -5]) { v, y in v.offset(y: y) } animation: { _ in .easeInOut(duration: 0.8) }
            Text(lost ? "Illisible" : Names.title((parcel.name as NSString).deletingPathExtension)).font(.label(11.5)).foregroundStyle(Color.ink).lineLimit(1).truncationMode(.middle).frame(maxWidth: side).opacity(parcel.name.isEmpty ? 0 : 1)
        }
        .saturation(lost ? 0.2 : 1).scaleEffect(shown ? 1 : 0.3).opacity(shown ? 1 : 0)
    }
    @ViewBuilder private var sleeve: some View {
        ZStack {
            Color.paper
            if let i = parcel.image { Image(decorative: i, scale: 2).resizable().aspectRatio(contentMode: .fill) }
            else { Image(systemName: parcel.symbol).font(.system(size: 30, weight: .light)).foregroundStyle(Color.soft) }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity).clipShape(.rect(cornerRadius: 9, style: .continuous))
    }

    private func fly(_ card: Card) async {
        // Assez longtemps pour être vu, jamais assez pour faire attendre.
        let lived = Date().timeIntervalSince(parcel.born)
        if !parcel.name.isEmpty || parcel.image != nil, lived < 0.55 { try? await Task.sleep(for: .seconds(0.55 - lived)) }
        try? await Task.sleep(for: .milliseconds(50))
        // La grille vient parfois de changer de page : elle a quelques instants pour donner sa place à la carte.
        var slot = model.panel == nil ? model.locate(card.id) : nil
        for _ in 0..<10 where slot == nil && model.panel == nil { try? await Task.sleep(for: .milliseconds(40)); slot = model.locate(card.id) }
        if let slot, slot.width > 1, slot.minY < room.height - 30, slot.maxY > 60 { goal = slot; home = true }
        else { let ratio = 0.8; goal = CGRect(x: model.door.midX - 20, y: model.door.midY - 20 / ratio, width: 40, height: 40 / ratio); home = false }
        try? await Task.sleep(for: .milliseconds(16))
        withAnimation(.spring(duration: 0.66, bounce: 0.13)) { t = 1 } completion: { model.keeper.land(parcel.id, home: home) }
    }
}
private struct Melt: ViewModifier, Animatable {
    var t: Double
    var animatableData: Double { get { t } set { t = newValue } }
    func body(content: Content) -> some View { content.opacity(max(0, 1 - t * 3.4)) }
}

/// Le choc de l'arrivée : la carte rebondit à peine, une onde s'en échappe.
struct Touchdown: ViewModifier {
    var landing = false
    /// Pour une vue qui reçoit plusieurs cartes : elle réagit à chaque battement.
    var beat = 0
    var radius: CGFloat = 14
    @State private var hits = 0
    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: 1.0, trigger: hits) { v, s in v.scaleEffect(s) } keyframes: { _ in
                KeyframeTrack { CubicKeyframe(0.955, duration: 0.09); SpringKeyframe(1.018, duration: 0.17); SpringKeyframe(1, duration: 0.34, spring: .bouncy) }
            }
            .background { if hits > 0 { Wave(radius: radius).id(hits) } }
            .onChange(of: landing) { was, now in if was, !now { hits += 1 } }
            .onChange(of: beat) { hits += 1 }
    }
    private struct Wave: View {
        let radius: CGFloat
        @State private var out = false
        var body: some View {
            // Tracée une fois, puis seulement agrandie : rien à redessiner pendant l'onde.
            Halo(shape: RoundedRectangle(cornerRadius: radius + 2, style: .continuous), width: 3.5, moving: false).padding(-3).scaleEffect(out ? 1.16 : 1).opacity(out ? 0 : 0.95)
                .onAppear { withAnimation(.easeOut(duration: 0.7)) { out = true } }.allowsHitTesting(false)
        }
    }
}

/// Avancement d'un gros import. Discret, et absent en dessous de quatre éléments.
struct WorkPill: View {
    @Environment(Model.self) private var model
    var body: some View {
        let left = model.keeper.incoming + model.store.thinking.count, total = max(model.keeper.load, left), done = total - left
        ZStack {
            if total > 3, left > 0 {
                HStack(spacing: 11) {
                    ZStack {
                        Circle().stroke(Color.line, lineWidth: 3)
                        Circle().trim(from: 0, to: max(0.03, Double(done) / Double(total))).stroke(AngularGradient(colors: Halo<Circle>.spectrum, center: .center), style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                    }
                    .frame(width: 18, height: 18)
                    Text(model.keeper.incoming > 0 ? "Je range" : "Je découvre").font(.voice(15)).italic().foregroundStyle(Color.ink)
                    Text("\(min(total, done + 1)) sur \(total)").font(.label(12.5)).monospacedDigit().foregroundStyle(Color.soft).contentTransition(.numericText(value: Double(done)))
                }
                .padding(.horizontal, 18).padding(.vertical, 11).glassEffect(.regular, in: .capsule).transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.settle, value: done).animation(.glide, value: total > 3 && left > 0)
    }
}
