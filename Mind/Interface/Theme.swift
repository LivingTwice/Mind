import SwiftUI
import AppKit

extension Color {
    static func pair(_ light: String, _ dark: String) -> Color {
        let a = NSColor(Color(hex: light)), b = NSColor(Color(hex: dark))
        return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? b : a })
    }
    static let canvas = pair("#EFF0F4", "#121317")
    static let paper = pair("#FFFFFF", "#1D1E25")
    static let raised = pair("#FFFFFF", "#272932")
    static let ink = pair("#1B1C24", "#ECEDF3")
    static let soft = pair("#6B7080", "#9298AA")
    static let faint = pair("#A2A7B8", "#5D6273")
    static let line = pair("#DADDE6", "#2B2D37")
    static let wash = pair("#E5E7EE", "#22242C")
    /// La couleur de Mind, ou celle que la personne a choisie dans son profil.
    static var flame: Color { Accent.shared.color }
}

/// La couleur d'accent. Toute l'app la relit quand elle change.
@Observable final class Accent: @unchecked Sendable {
    static let shared = Accent()
    static let all: [(id: String, name: String, light: String, dark: String)] = [
        ("braise", "Braise", "#F0592B", "#FF7A4D"), ("ambre", "Ambre", "#B8730A", "#DB9430"), ("sauge", "Sauge", "#3B8552", "#4DA568"), ("lagon", "Lagon", "#12808B", "#2A9CA7"), ("ocean", "Océan", "#2F6FD0", "#4E8CF0"),
        ("violette", "Violette", "#6E4FD0", "#8A70F0"), ("pivoine", "Pivoine", "#C2488F", "#DF68A8"), ("rubis", "Rubis", "#C4354A", "#E8556D"), ("encre", "Encre", "#3A3D4C", "#7B83A0")]
    private static let colors = Dictionary(uniqueKeysWithValues: all.map { ($0.id, Color.pair($0.light, $0.dark)) })
    var name = "braise" { didSet { if name != oldValue { color = Self.colors[name] ?? Self.colors["braise"]! } } }
    private(set) var color = Accent.colors["braise"]!
}

extension Font {
    /// La voix : New York, en italique pour ce qui s'adresse à soi.
    static func voice(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: .serif) }
    static func label(_ size: CGFloat = 12, _ weight: Font.Weight = .medium) -> Font { .system(size: size, weight: weight, design: .rounded) }
}

extension Animation {
    static let glide = Animation.spring(duration: 0.52, bounce: 0.16)
    static let settle = Animation.spring(duration: 0.38, bounce: 0.22)
    static let quick = Animation.spring(duration: 0.24, bounce: 0.1)
    static let breeze = Animation.spring(duration: 0.8, bounce: 0.08)
}

/// Où l'objet est montré. Un même dessin sert dans la grille, en grand, sur l'étagère.
enum Setting { case tile, hero, shelf, mini }
struct Pointer: Equatable { var inside = false; var at = CGPoint(x: 0.5, y: 0.5) }

/// Une image tenue en main par la carte qui la montre. Le cache, lui, se vide quand la mémoire manque.
struct Held: Equatable { let file: String, image: CGImage; static func == (a: Held, b: Held) -> Bool { a.file == b.file && a.image === b.image } }

extension EnvironmentValues {
    @Entry var held: Held?
    @Entry var setting = Setting.tile
    @Entry var pointer = Pointer()
    @Entry var calm = false
    @Entry var noteFace = NoteFace.serif
}

enum NoteFace: String, CaseIterable, Identifiable {
    case serif = "New York", sans = "San Francisco", round = "Rounded", mono = "Mono"
    var id: String { rawValue }
    var design: Font.Design { [.serif: .serif, .sans: .default, .round: .rounded, .mono: .monospaced][self]! }
    func ns(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        let d: NSFontDescriptor.SystemDesign = [.serif: .serif, .sans: .default, .round: .rounded, .mono: .monospaced][self]!
        return base.fontDescriptor.withDesign(d).flatMap { NSFont(descriptor: $0, size: size) } ?? base
    }
}

// MARK: Images

/// Vignettes décodées hors du fil principal, avec un cache borné.
final class ImageBank: @unchecked Sendable {
    static let shared = ImageBank()
    var media = URL(fileURLWithPath: "/")
    private let cache = NSCache<NSString, CGImage>()
    private let queue: OperationQueue = { let q = OperationQueue(); q.maxConcurrentOperationCount = 5; q.qualityOfService = .userInitiated; return q }()
    init() { cache.totalCostLimit = 420_000_000 }

    private static func bucket(_ side: CGFloat) -> CGFloat { [220, 480, 900, 1700, 3200].first { $0 >= side } ?? 3200 }
    func cached(_ file: String, _ side: CGFloat) -> CGImage? {
        let b = Self.bucket(side)
        if let hit = cache.object(forKey: "\(file)@\(b)" as NSString) { return hit }
        // Une version voisine évite l'écran vide pendant l'agrandissement.
        for other in [480, 900, 220, 1700] as [CGFloat] where other != b { if let hit = cache.object(forKey: "\(file)@\(other)" as NSString) { return hit } }
        return nil
    }
    func sharp(_ file: String, _ side: CGFloat) -> Bool { cache.object(forKey: "\(file)@\(Self.bucket(side))" as NSString) != nil }
    func load(_ file: String, _ side: CGFloat) async -> CGImage? {
        if sharp(file, side) { return cached(file, side) }
        return await withCheckedContinuation { done in queue.addOperation { [self] in done.resume(returning: decode(file, side)) } }
    }
    /// À appeler hors du fil principal.
    private func decode(_ file: String, _ side: CGFloat) -> CGImage? {
        let b = Self.bucket(side), key = "\(file)@\(b)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let image = attic.fetch(file, b) ?? attic.keep(file, b, Store.locate(file, media)) else { return nil }
        cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }

    // MARK: Planches

    private final class Slot { let image: CGImage; init(_ i: CGImage) { image = i } }
    private final class Key: NSObject { let plate: Plate; init(_ p: Plate) { plate = p }; override var hash: Int { plate.hashValue }; override func isEqual(_ o: Any?) -> Bool { (o as? Key)?.plate == plate } }
    private let plates: NSCache<Key, Slot> = { let c = NSCache<Key, Slot>(); c.totalCostLimit = 360_000_000; return c }()
    func cached(_ p: Plate) -> CGImage? { plates.object(forKey: Key(p))?.image }
    func load(_ p: Plate) async -> CGImage? {
        if let hit = cached(p) { return hit }
        return await withCheckedContinuation { done in queue.addOperation { [self] in done.resume(returning: make(p)) } }
    }
    private func make(_ p: Plate) -> CGImage? {
        if let hit = cached(p) { return hit }
        guard let art = decode(p.file, p.side), let image = p.draw(art) else { return nil }
        plates.setObject(Slot(image), forKey: Key(p), cost: image.bytesPerRow * image.height)
        return image
    }
    /// Prépare tout de suite ce que montrera le premier écran, sur tous les cœurs, sans jamais retenir l'ouverture plus que `limit`.
    func ready(_ list: [Plate], _ pictures: [(file: String, side: CGFloat)], within limit: Double) {
        let group = DispatchGroup(), pool = DispatchQueue.global(qos: .userInteractive)
        for p in list { pool.async(group: group) { _ = self.make(p) } }
        for p in pictures where !p.file.isEmpty { pool.async(group: group) { _ = self.decode(p.file, p.side) } }
        _ = group.wait(timeout: .now() + limit)
    }
    var attic = Attic(folder: nil)
    /// Personne ne regarde : la mémoire revient au Mac. Les vignettes gardées sur le disque reviendront aussitôt.
    func rest() { cache.removeAllObjects(); plates.removeAllObjects() }
}

/// Vignettes gardées sur le disque. Une photo de quarante mégapixels ne se décode qu'une fois dans sa vie.
struct Attic: Sendable {
    let folder: URL?
    init(folder: URL?) { self.folder = folder; if let folder { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) } }
    private func place(_ file: String, _ side: CGFloat) -> URL? { file.hasPrefix("sample:") ? nil : folder?.appending(path: "\(file)@\(Int(side)).jpg") }
    func fetch(_ file: String, _ side: CGFloat) -> CGImage? { place(file, side).flatMap { FileManager.default.fileExists(atPath: $0.path) ? Eye.thumbnail($0, side) : nil } }
    func keep(_ file: String, _ side: CGFloat, _ source: URL) -> CGImage? {
        let start = Date()
        guard let image = Eye.thumbnail(source, side) else { return nil }
        // Seules les images lentes à ouvrir et sans transparence méritent leur copie.
        if Date().timeIntervalSince(start) > 0.03, side <= 1700, [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo), let place = place(file, side) {
            let part = place.appendingPathExtension(UUID().uuidString)
            if let out = CGImageDestinationCreateWithURL(part as CFURL, "public.jpeg" as CFString, 1, nil) {
                CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
                if CGImageDestinationFinalize(out) { try? FileManager.default.moveItem(at: part, to: place) }
                try? FileManager.default.removeItem(at: part)
            }
        }
        return image
    }
    func forget(_ files: [String]) { for f in files { for b in [220, 480, 900, 1700] as [CGFloat] { if let p = place(f, b) { try? FileManager.default.removeItem(at: p) } } } }
}

struct Picture: View {
    let file: String
    var side: CGFloat = 480
    var mode: ContentMode = .fill
    var ground: Color = .wash
    @State private var image: CGImage?
    @Environment(\.displayScale) private var scale
    @Environment(\.held) private var held

    var body: some View {
        let shown = image ?? ImageBank.shared.cached(file, side * scale) ?? (held?.file == file ? held?.image : nil)
        ZStack {
            if mode == .fill { ground }
            if let shown {
                Image(decorative: shown, scale: scale).resizable().interpolation(.high).aspectRatio(contentMode: mode).transition(.opacity)
            }
        }
        .task(id: "\(file)\(Int(side))") {
            guard !file.isEmpty else { return }
            // Demander puis prendre en deux temps laisserait au cache le temps de se vider.
            if ImageBank.shared.sharp(file, side * scale), let hit = ImageBank.shared.cached(file, side * scale) { image = hit; return }
            let had = shown != nil, start = Date()
            guard let fresh = await ImageBank.shared.load(file, side * scale), !Task.isCancelled else { return }
            // Une image prête presque aussitôt se montre sans fondu : le fondu, lui, se verrait.
            if had || Date().timeIntervalSince(start) < 0.09 { image = fresh } else { withAnimation(.easeOut(duration: 0.2)) { image = fresh } }
        }
    }
}

// MARK: Lumière et matière

/// Lumière de la pièce, teintée par ce que l'on regarde.
/// Elle bouge si lentement qu'il suffit de la peindre toutes les deux secondes : le système fond une image dans la suivante, et Mind dort entre les deux.
struct Ambient: View {
    var colors: [Color]
    var speed = 1.0
    var still = false
    /// Le temps que prend un changement de couleurs.
    var fade = 1.0
    @Environment(\.calm) private var calm
    var body: some View {
        Glow(look: GlowView.Look(colors: colors.isEmpty ? [Color.canvas] : colors, speed: speed), still: still || calm, fade: fade)
            .overlay(Grain().opacity(0.5)).allowsHitTesting(false).accessibilityHidden(true)
    }
}
private struct Glow: NSViewRepresentable {
    let look: GlowView.Look, still: Bool, fade: Double
    @Environment(\.self) private var world
    func makeNSView(context: Context) -> GlowView { let v = GlowView(); v.show(look, world, still, 0); return v }
    func updateNSView(_ v: GlowView, context: Context) { v.show(look, world, still, fade) }
    static func dismantleNSView(_ v: GlowView, coordinator: ()) { v.rest() }
}
private final class GlowView: NSView {
    struct Look: Equatable { var colors: [Color], speed: Double }
    private static let stride = 2.0
    private var look = Look(colors: [], speed: 1), tints: [Color.Resolved] = [], world = EnvironmentValues()
    private var still = false, phase = Double.random(in: 0...60), since: Date?, timer: Timer?, watch: NSObjectProtocol?, goal: CGImage?

    override init(frame: NSRect) {
        super.init(frame: frame); wantsLayer = true
        layer?.contentsGravity = .resize; layer?.magnificationFilter = .linear; layer?.masksToBounds = true
    }
    required init?(coder: NSCoder) { nil }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {}
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        watch.map(NotificationCenter.default.removeObserver); watch = nil
        // Fenêtre cachée, réduite ou recouverte : personne ne regarde, rien ne bouge.
        if let window { watch = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.pace() } } }
        pace()
    }
    private var seen: Bool { window?.occlusionState.contains(.visible) == true }
    private var now: Double { phase + (since.map { min(Self.stride, Date().timeIntervalSince($0)) } ?? 0) * 0.16 * look.speed }

    func show(_ l: Look, _ e: EnvironmentValues, _ s: Bool, _ fade: Double) {
        let fresh = l.colors.map { $0.resolve(in: e) }
        world = e; still = s
        if fresh != tints || l.speed != look.speed {
            let old = tints.isEmpty ? nil : paint(now); phase = now; if since != nil { since = .now }
            look = l; tints = fresh
            melt(from: old, to: paint(phase), fade)
            timer?.invalidate(); timer = nil
            // Le mouvement reprend une fois les nouvelles couleurs posées.
            if since != nil { since = nil; timer = wait(old == nil ? 0 : fade) }
        }
        pace()
    }
    func rest() { timer?.invalidate(); timer = nil; watch.map(NotificationCenter.default.removeObserver); watch = nil; layer?.removeAllAnimations() }
    private func pace() {
        let go = !still && seen && !tints.isEmpty
        if go, timer == nil { timer = wait(0) }
        else if !go, timer != nil {
            timer?.invalidate(); timer = nil
            // La lumière s'arrête où elle en était, et repartira de là.
            if since != nil { phase = now; since = nil; layer?.removeAnimation(forKey: "glow"); set(paint(phase)) }
        }
    }
    private func wait(_ s: Double) -> Timer {
        let t = Timer(timeInterval: max(0.01, s), repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.step() } }
        RunLoop.main.add(t, forMode: .common); return t
    }
    private func step() {
        // Chaque image d'arrivée devient celle de départ : rien n'est peint deux fois, rien ne saute.
        let start = since == nil ? paint(phase) : goal
        if since != nil { phase += Self.stride * 0.16 * look.speed }
        since = .now
        melt(from: start, to: paint(phase + Self.stride * 0.16 * look.speed), Self.stride, .linear)
        timer = wait(Self.stride)
    }
    private func melt(from: CGImage?, to: CGImage?, _ time: Double, _ curve: CAMediaTimingFunctionName = .easeInEaseOut) {
        layer?.removeAnimation(forKey: "glow"); set(to); goal = to
        guard let from, let to, time > 0 else { return }
        let a = CABasicAnimation(keyPath: "contents"); a.fromValue = from; a.toValue = to; a.duration = time; a.timingFunction = CAMediaTimingFunction(name: curve)
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: curve == .linear ? 15 : 30)
        layer?.add(a, forKey: "glow")
    }
    private func set(_ i: CGImage?) { CATransaction.begin(); CATransaction.setDisableActions(true); layer?.contents = i; CATransaction.commit() }

    /// Un dégradé n'a pas de détail : peint tout petit puis agrandi, on ne voit pas la différence.
    private func paint(_ t: Double) -> CGImage? {
        func w(_ base: Double, _ p: Double, _ amp: Double = 0.13) -> Float { Float(base + sin(t + p) * amp) }
        let points: [SIMD2<Float>] = [[0, 0], [w(0.5, 0.4), 0], [1, 0], [0, w(0.5, 1.7)], [w(0.5, 2.6, 0.2), w(0.5, 3.9, 0.2)], [1, w(0.5, 5.1)], [0, 1], [w(0.5, 4.4), 1], [1, 1]]
        let nine = [0, 1, 2, 3, 0, 1, 2, 3, 4].map { Color(tints[$0 % tints.count]) }
        let r = ImageRenderer(content: MeshGradient(width: 3, height: 3, points: points, colors: nine, smoothsColors: true).frame(width: 176, height: 112).environment(\.self, world))
        r.scale = 2; return r.cgImage
    }
}

/// Grain discret : il évite les bandes dans les dégradés et donne une matière au papier.
struct Grain: View {
    static let tile: CGImage = {
        var dice = Dice(7), px = [UInt8](repeating: 0, count: 128 * 128 * 4)
        for i in stride(from: 0, to: px.count, by: 4) {
            let v = dice.unit(), a = UInt8(abs(v - 0.5) * 26)
            let c: UInt8 = v > 0.5 ? a : 0
            px[i] = c; px[i + 1] = c; px[i + 2] = c; px[i + 3] = a
        }
        let ctx = CGContext(data: &px, width: 128, height: 128, bitsPerComponent: 8, bytesPerRow: 512, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return ctx.makeImage()!
    }()
    var body: some View { Image(decorative: Self.tile, scale: 2).resizable(resizingMode: .tile).allowsHitTesting(false) }
}

/// Reflet qui suit le pointeur sur les surfaces brillantes. Un simple voile blanc : fondu avec l'image (« softLight »), il obligeait le système
/// à relire tout ce qu'il recouvre à chaque mouvement, sur un calque incliné.
struct Sheen: View {
    var strength = 0.32
    @Environment(\.pointer) private var pointer
    var body: some View {
        RadialGradient(colors: [.white.opacity(strength * 0.36), .white.opacity(0)], center: UnitPoint(x: pointer.at.x, y: pointer.at.y - 0.12), startRadius: 0, endRadius: 210)
            .opacity(pointer.inside ? 1 : 0).allowsHitTesting(false)
    }
}

/// Contour irisé qui tourne pendant que Mind réfléchit, et autour des résumés.
struct Halo<S: InsettableShape>: View {
    var shape: S
    var width: CGFloat = 1.6
    var moving = true
    static var spectrum: [Color] { ["#F2643A", "#F6A74B", "#F3D56B", "#8CB7F2", "#A78BEA", "#EE86B7", "#F2643A"].map { Color(hex: $0) } }
    @Environment(\.calm) private var calm
    var body: some View {
        if moving && !calm { Orbiting(shape: shape, width: width).allowsHitTesting(false).accessibilityHidden(true) }
        else { shape.strokeBorder(AngularGradient(colors: Self.spectrum, center: .center, angle: .degrees(210)), lineWidth: width) }
    }
}
/// Le liseré qui tourne appartient à Core Animation : la carte graphique s'en charge, même quand quarante cartes réfléchissent ensemble.
private struct Orbiting<S: InsettableShape>: NSViewRepresentable {
    let shape: S, width: CGFloat
    func makeNSView(context: Context) -> Ring { Ring() }
    func updateNSView(_ v: Ring, context: Context) { v.outline = { [shape, width] b in shape.inset(by: width / 2).path(in: b).cgPath }; v.stroke.lineWidth = width; v.needsLayout = true }
    final class Ring: NSView {
        let stroke = CAShapeLayer(), light = CAGradientLayer()
        var outline: (CGRect) -> CGPath = { CGPath(rect: $0, transform: nil) }
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            stroke.fillColor = nil; stroke.strokeColor = .black
            light.type = .conic; light.startPoint = CGPoint(x: 0.5, y: 0.5); light.endPoint = CGPoint(x: 0.5, y: 0)
            light.colors = Halo<Circle>.spectrum.map { NSColor($0).cgColor }
            layer?.addSublayer(light); layer?.mask = stroke
        }
        required init?(coder: NSCoder) { nil }
        override var isFlipped: Bool { true }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func layout() {
            super.layout()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            let side = hypot(bounds.width, bounds.height)
            stroke.frame = bounds; stroke.path = outline(bounds)
            light.bounds = CGRect(x: 0, y: 0, width: side, height: side); light.position = CGPoint(x: bounds.midX, y: bounds.midY)
            CATransaction.commit()
        }
        // Une vue qui quitte la fenêtre perd ses animations : on relance à chaque retour.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            let turn = CABasicAnimation(keyPath: "transform.rotation.z"); turn.byValue = 2 * Double.pi; turn.duration = 5.1; turn.repeatCount = .infinity; turn.isRemovedOnCompletion = false
            light.add(turn, forKey: "tour")
        }
    }
}

/// Le signe de Mind : deux arches qui font un « m », et dessous, ce qu'elles gardent. `spin` fait faire un tour au souvenir.
struct Mark: View {
    var size: CGFloat = 28
    var spin = 0.0
    var body: some View {
        let u = size / 800, r = 200 * u, t = 122 * u, tall = 522 * u, x = (size - (4 * r - t)) / 2, y = (size - tall) / 2
        ZStack(alignment: .topLeading) {
            Arch(thick: t).fill(LinearGradient(colors: [Color(hex: "#FF9A52"), Color(hex: "#EC3F27")], startPoint: .top, endPoint: .bottom)).frame(width: 2 * r, height: tall).offset(x: x, y: y)
            Arch(thick: t).fill(LinearGradient(colors: [Color(hex: "#FFC46B"), Color(hex: "#FF9A52")], startPoint: .top, endPoint: .bottom).opacity(0.86)).frame(width: 2 * r, height: tall).offset(x: x + 2 * r - t, y: y)
            Circle().fill(LinearGradient(colors: [Color.pair("#A77BFF", "#D9C4FF"), Color.pair("#6A3FE0", "#9A6BFF")], startPoint: .top, endPoint: .bottom)).frame(width: 128 * u, height: 128 * u)
                .modifier(Orbit(angle: spin * 2, radius: tall - r - 64 * u)).position(x: x + 3 * r - t, y: y + r)
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
    private struct Orbit: ViewModifier, Animatable {
        var angle: Double, radius: CGFloat
        var animatableData: Double { get { angle } set { angle = newValue } }
        func body(content: Content) -> some View { let a = angle * .pi / 180; content.offset(x: -CGFloat(sin(a)) * radius, y: CGFloat(cos(a)) * radius) }
    }
    /// Un « n » épais aux bouts ronds.
    struct Arch: Shape {
        var thick: CGFloat
        func path(in b: CGRect) -> Path {
            let h = thick / 2, r = b.width / 2 - h
            var p = Path()
            p.move(to: CGPoint(x: b.minX + h, y: b.maxY - h)); p.addLine(to: CGPoint(x: b.minX + h, y: b.minY + b.width / 2))
            p.addArc(center: CGPoint(x: b.midX, y: b.minY + b.width / 2), radius: r, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            p.addLine(to: CGPoint(x: b.maxX - h, y: b.maxY - h))
            return p.strokedPath(StrokeStyle(lineWidth: thick, lineCap: .round))
        }
    }
}

extension View {
    /// Suit le pointeur et incline l'objet vers lui.
    func tilts(_ amount: Double = 7, lift: CGFloat = 1.018) -> some View { modifier(Tilt(amount: amount, lift: lift)) }
    func floating(_ depth: CGFloat = 1) -> some View {
        shadow(color: .black.opacity(0.1), radius: 2 * depth, y: 1 * depth).shadow(color: .black.opacity(0.13), radius: 16 * depth, y: 9 * depth)
    }
    @ViewBuilder func when<T: View>(_ on: Bool, _ change: (Self) -> T) -> some View { if on { change(self) } else { self } }
}

// MARK: Toucher

/// Tout ce qui se clique le dit : la main remplace le curseur, la forme répond au survol, puis au clic. Aucun bouton ne garde le style nu de SwiftUI.
struct Tact: ButtonStyle {
    enum Form {
        /// Un symbole nu : une pastille naît autour de lui, et toute la pastille se clique.
        case icon
        /// Un mot, une étiquette, une pastille de couleur : un léger élan.
        case word
        /// Une pastille déjà dessinée : elle se teinte, toute sa surface se clique.
        case pill
        /// Une rangée : un fond se pose dessous.
        case row
        /// L'objet a déjà son propre survol. Restent la main et l'enfoncement.
        case own
    }
    let form: Form
    func makeBody(configuration: Configuration) -> some View { Face(form: form, label: configuration.label, down: configuration.isPressed) }

    private struct Face: View {
        let form: Form, label: Configuration.Label, down: Bool
        @State private var over = false
        @Environment(\.isEnabled) private var on
        var body: some View {
            let hot = over && on
            Group {
                switch form {
                case .icon:
                    // La pastille déborde sans pousser ses voisines.
                    label.padding(7).background { Capsule().fill(Color.ink.opacity(down ? 0.16 : hot ? 0.08 : 0)) }.contentShape(.capsule).padding(-7)
                case .row:
                    label.overlay { RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.ink.opacity(down ? 0.09 : hot ? 0.05 : 0)).allowsHitTesting(false) }.contentShape(.rect)
                case .pill: label.overlay { Capsule().fill(Color.ink.opacity(down ? 0.15 : hot ? 0.07 : 0)).allowsHitTesting(false) }.contentShape(.capsule)
                case .word, .own: label.contentShape(.rect)
                }
            }
            .brightness(form == .word && hot ? -0.03 : 0)
            .scaleEffect(down ? (form == .row || form == .own ? 0.98 : 0.94) : hot && form == .word ? 1.05 : hot && form == .icon ? 1.08 : 1)
            .animation(.settle, value: hot).animation(.quick, value: down)
            .onHover { over = $0 }
            .hand(on)
        }
    }
}
/// La main sur ce qui se clique. macOS oublie parfois la zone d'un bouton qui se redessine sous le pointeur, et un champ de texte voisin y laisse sa barre : la main est donc redite à chaque mouvement.
private struct Hand: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        content.pointerStyle(on ? .link : nil).onContinuousHover { p in
            guard on else { return }
            if case .active = p { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
        }
    }
}
extension View { func hand(_ on: Bool = true) -> some View { modifier(Hand(on: on)) } }

extension ButtonStyle where Self == Tact {
    static var icon: Tact { Tact(form: .icon) }
    static var word: Tact { Tact(form: .word) }
    static var pill: Tact { Tact(form: .pill) }
    static var row: Tact { Tact(form: .row) }
    static var own: Tact { Tact(form: .own) }
}

struct Tilt: ViewModifier {
    var amount: Double, lift: CGFloat
    @State private var pointer = Pointer()
    @State private var size = CGSize(width: 1, height: 1)
    @Environment(\.calm) private var calm
    func body(content: Content) -> some View {
        let on = pointer.inside && !calm, x = pointer.at.x - 0.5, y = pointer.at.y - 0.5
        content
            .environment(\.pointer, pointer)
            .rotation3DEffect(.degrees(on ? amount * x * 2 : 0), axis: (0, 1, 0), perspective: 0.45)
            .rotation3DEffect(.degrees(on ? -amount * y * 1.6 : 0), axis: (1, 0, 0), perspective: 0.45)
            .scaleEffect(on ? lift : 1)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    let next = Pointer(inside: true, at: CGPoint(x: min(1, max(0, p.x / max(1, size.width))), y: min(1, max(0, p.y / max(1, size.height)))))
                    withAnimation(pointer.inside ? .interactiveSpring(duration: 0.18) : .settle) { pointer = next }
                case .ended: withAnimation(.spring(duration: 0.6, bounce: 0.3)) { pointer = Pointer() }
                }
            }
    }
}
