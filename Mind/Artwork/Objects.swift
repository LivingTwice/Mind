import SwiftUI

/// Visuel d'une œuvre : son image, ou une couverture composée si elle n'en a pas.
struct Face: View {
    let card: Card, size: CGSize
    var body: some View {
        if card.picture.isEmpty, card.phase == .fresh, !card.example, Catalog.covered.contains(card.kind) { Awaited(card: card, size: size) }
        else if card.picture.isEmpty { DrawnCover(card: card, size: size) }
        else { Picture(file: card.picture, side: max(size.width, size.height), ground: Tint(card).vivid.lit(0.8, chroma: 0.4).color).frame(width: size.width, height: size.height).clipped() }
    }
}

/// La vraie couverture est en route : une toile nue l'attend, plutôt qu'une fausse qu'il faudrait remplacer.
private struct Awaited: View {
    let card: Card, size: CGSize
    @State private var glow = false
    @Environment(\.calm) private var calm
    var body: some View {
        let t = Tint(card), hue = t.vivid
        ZStack {
            LinearGradient(colors: [hue.lit(0.86, chroma: 0.3).color, hue.lit(0.78, chroma: 0.36).color], startPoint: .topLeading, endPoint: .bottomTrailing)
            Grain().opacity(0.8)
            LinearGradient(colors: [.white.opacity(0), .white.opacity(0.4), .white.opacity(0)], startPoint: .leading, endPoint: .trailing).frame(width: size.width * 0.8).rotationEffect(.degrees(18)).offset(x: glow ? size.width * 1.2 : -size.width * 1.2)
            Text(card.title).font(.voice(max(9, size.width * 0.07))).italic().foregroundStyle(hue.lit(0.42, chroma: 0.6).color).multilineTextAlignment(.center).lineLimit(4).padding(size.width * 0.12)
        }
        .frame(width: size.width, height: size.height).clipped()
        .onAppear { if !calm { withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: false)) { glow = true } } }
    }
}

/// Rotation continue qui reprend là où elle s'est arrêtée.
struct Spinning<Content: View>: View {
    var on: Bool
    var speed = 110.0
    @ViewBuilder var content: (Angle) -> Content
    @State private var base = 0.0
    @State private var since: Date?
    @Environment(\.calm) private var calm
    @Environment(\.setting) private var setting
    var body: some View {
        Group {
            // En grand, le disque tourne parfois une heure : le système le fait tourner, Mind n'y touche plus. Dans la grille, le temps d'un survol, SwiftUI suffit.
            if setting == .hero { Turntable(on: on && !calm, speed: speed, content: content(.zero)) }
            else {
                TimelineView(.animation(paused: since == nil)) { t in
                    content(.degrees((base + (since.map { max(0, t.date.timeIntervalSince($0)) } ?? 0) * speed).truncatingRemainder(dividingBy: 360)))
                }
            }
        }
        .onChange(of: on && !calm, initial: true) { _, go in
            if go { since = .now } else if let s = since { base += Date.now.timeIntervalSince(s) * speed; since = nil }
        }
    }
}

/// Un plateau : ce qu'on y pose reste une vue vivante, seul son calque tourne.
private struct Turntable<Content: View>: NSViewRepresentable {
    let on: Bool, speed: Double, content: Content
    @Environment(\.self) private var world
    func makeNSView(context: Context) -> TurntableView { let v = TurntableView(); updateNSView(v, context: context); return v }
    func updateNSView(_ v: TurntableView, context: Context) { v.lay(AnyView(content.environment(\.self, world))); v.speed = speed; v.turn(on) }
    func sizeThatFits(_ p: ProposedViewSize, nsView v: TurntableView, context: Context) -> CGSize? { v.fit(p) }
}
private final class TurntableView: NSView {
    var speed = 110.0
    private let host = NSHostingView(rootView: AnyView(EmptyView()))
    private var base = 0.0, since: Date?, size = CGSize.zero, watch: NSObjectProtocol?
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; host.sizingOptions = [.intrinsicContentSize]; host.safeAreaRegions = []; addSubview(host) }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override var isFlipped: Bool { true }
    func lay(_ v: AnyView) { host.rootView = v }
    func fit(_ p: ProposedViewSize) -> CGSize { host.fittingSize }
    func turn(_ go: Bool) {
        guard go != (since != nil) else { return }
        if go { since = .now } else if let s = since { base = (base + Date.now.timeIntervalSince(s) * speed).truncatingRemainder(dividingBy: 360); since = nil }
        spin()
    }
    override func layout() { super.layout(); host.frame = bounds; if bounds.size != size { size = bounds.size; spin() } }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window != nil { spin() } }
    /// Autour du centre, quel que soit l'ancrage que choisit AppKit pour ce calque.
    private func pose(_ degrees: Double) -> CATransform3D {
        let x = bounds.width / 2, y = bounds.height / 2, a = layer?.anchorPoint ?? .zero, dx = x - a.x * bounds.width, dy = y - a.y * bounds.height
        return CATransform3DTranslate(CATransform3DRotate(CATransform3DMakeTranslation(dx, dy, 0), degrees * .pi / 180, 0, 0, 1), -dx, -dy, 0)
    }
    private func spin() {
        guard let l = host.layer, bounds.width > 0 else { return }
        let from = base + (since.map { Date.now.timeIntervalSince($0) } ?? 0) * speed
        CATransaction.begin(); CATransaction.setDisableActions(true); l.removeAnimation(forKey: "spin"); l.transform = pose(from); CATransaction.commit()
        guard since != nil else { return }
        let a = CAKeyframeAnimation(keyPath: "transform"), n = 120
        a.values = (0...n).map { NSValue(caTransform3D: pose(from + Double($0) * 360 / Double(n))) }
        a.duration = 360 / speed; a.repeatCount = .infinity; a.calculationMode = .linear; a.isRemovedOnCompletion = false
        l.add(a, forKey: "spin")
    }
}

// MARK: Livre

/// Un panneau à charnière : la face avant jusqu'à la verticale, le verso ensuite.
struct Hinged<Front: View, Back: View>: View, Animatable {
    var angle: Double
    @ViewBuilder var front: Front
    @ViewBuilder var back: Back
    var animatableData: Double { get { angle } set { angle = newValue } }
    var body: some View {
        ZStack { if angle < 90 { front } else { back.scaleEffect(x: -1) } }
            .overlay(Color.black.opacity(angle < 90 ? angle / 90 * 0.28 : (180 - angle) / 90 * 0.3).allowsHitTesting(false))
            .rotation3DEffect(.degrees(-angle), axis: (0, 1, 0), anchor: .leading, perspective: 0.32)
    }
}

struct BookArt: View {
    let card: Card, size: CGSize
    var open = 0.0
    @Environment(\.pointer) private var pointer
    @Environment(\.setting) private var setting

    var body: some View {
        let w = size.width, h = size.height, r = max(1.5, w * 0.012)
        let angle = open > 0 ? open * 156 : (pointer.inside && setting == .tile ? 20 : 0)
        ZStack(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: r, bottomTrailingRadius: r * 1.6, topTrailingRadius: r * 1.6)
                .fill(Tint(card).deep.lit(0.3, chroma: 0.7).color).frame(width: w, height: h)
                .shadow(color: .black.opacity(0.28), radius: w * 0.05, x: w * 0.018, y: h * 0.03).shadow(color: .black.opacity(0.16), radius: 2, y: 1)
            pages(w, h)
            Hinged(angle: angle) { cover(w, h, r) } back: { endpaper(w, h, r) }.frame(width: w, height: h)
        }
        .frame(width: w, height: h)
    }
    private func pages(_ w: CGFloat, _ h: CGFloat) -> some View {
        ZStack {
            Color(hex: "#F7F2E7")
            TitlePage(card: card, width: w).opacity(angleVisible ? 1 : 0)
            HStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(0.2), .clear], startPoint: .leading, endPoint: .trailing).frame(width: w * 0.09)
                Spacer()
                // La tranche : une pile de feuilles, pas un aplat.
                HStack(spacing: 0) { ForEach(0..<4, id: \.self) { i in Rectangle().fill(Color.black.opacity(0.05 + Double(i) * 0.03)).frame(width: 0.5); Color.clear.frame(width: w * 0.005) } }
            }
        }
        .frame(width: w * 0.972, height: h * 0.974).clipShape(.rect(bottomTrailingRadius: 2, topTrailingRadius: 2))
    }
    private var angleVisible: Bool { open > 0 || pointer.inside }

    private func cover(_ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> some View {
        Face(card: card, size: size)
            .overlay {
                LinearGradient(stops: [.init(color: .black.opacity(0.28), location: 0), .init(color: .white.opacity(0.3), location: 0.016), .init(color: .black.opacity(0.05), location: 0.034),
                                       .init(color: .black.opacity(0.24), location: 0.05), .init(color: .white.opacity(0.14), location: 0.066), .init(color: .clear, location: 0.1)], startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.white.opacity(0.14), .clear, .black.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Sheen(strength: 0.7)
            }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: r, bottomTrailingRadius: r * 1.6, topTrailingRadius: r * 1.6))
            .overlay(UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: r, bottomTrailingRadius: r * 1.6, topTrailingRadius: r * 1.6).strokeBorder(.white.opacity(0.16), lineWidth: 0.7))
    }
    private func endpaper(_ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> some View {
        let t = Tint(card)
        return MotifArt(motif: .thought, seed: card.seed, colors: [t.vivid.lit(0.62, chroma: 0.8).color, t.vivid.lit(0.7, chroma: 0.7).color, t.vivid.lit(0.66, chroma: 0.75).color, t.pale.color])
            .overlay(LinearGradient(colors: [.black.opacity(0.22), .clear], startPoint: .trailing, endPoint: .center))
            .clipShape(.rect(cornerRadius: r))
    }
}

/// Page de titre, composée comme dans un vrai livre.
private struct TitlePage: View {
    let card: Card, width: CGFloat
    var body: some View {
        VStack(spacing: width * 0.03) {
            Text(card.author).font(.voice(width * 0.05)).lineLimit(1).minimumScaleFactor(0.6)
            Spacer().frame(height: width * 0.1)
            Text(card.name).font(.voice(width * 0.1, .medium)).lineLimit(4).minimumScaleFactor(0.4)
            if let genre = card.facts["Genre"] { Text(genre).font(.voice(width * 0.046)).italic().opacity(0.7).lineLimit(1) }
            Spacer()
            ForEach(["Pages", "Éditeur", "Année", "Langue"], id: \.self) { k in
                if let v = card.facts[k], !v.isEmpty { Text(k == "Pages" ? "\(v) pages" : v).font(.voice(width * 0.04)).lineLimit(1).minimumScaleFactor(0.6) }
            }
        }
        .foregroundStyle(Color(hex: "#2B2620")).multilineTextAlignment(.center)
        .padding(.vertical, width * 0.14).padding(.horizontal, width * 0.12)
    }
}

// MARK: Musique

struct Vinyl: View {
    let card: Card, diameter: CGFloat
    var turning = false
    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Color(hex: "#101013"), Color(hex: "#1D1D22")], center: .center, startRadius: diameter * 0.3, endRadius: diameter * 0.5))
            Canvas { g, s in
                let c = CGPoint(x: s.width / 2, y: s.height / 2), R = s.width / 2
                var r = R * 0.38
                var dice = Dice(card.seed)
                while r < R * 0.97 {
                    g.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(dice.range(0.02...0.085))), lineWidth: 0.6)
                    r += R * (dice.unit() > 0.93 ? 0.024 : 0.0105)
                }
            }
            // Les reflets restent fixes pendant que le disque tourne, comme sous une lampe.
            Circle().fill(AngularGradient(stops: [.init(color: .clear, location: 0), .init(color: .white.opacity(0.26), location: 0.07), .init(color: .clear, location: 0.15), .init(color: .clear, location: 0.5), .init(color: .white.opacity(0.18), location: 0.57), .init(color: .clear, location: 0.66), .init(color: .clear, location: 1)], center: .center, angle: .degrees(-62)))
            Spinning(on: turning) { angle in
                Group { if card.picture.isEmpty { Circle().fill(Tint(card).vivid.color) } else { Picture(file: card.picture, side: diameter * 0.4) } }
                    .frame(width: diameter * 0.34, height: diameter * 0.34).clipShape(Circle()).rotationEffect(angle)
            }
            Circle().strokeBorder(.white.opacity(0.17), lineWidth: max(0.7, diameter * 0.003))
            Circle().strokeBorder(.black.opacity(0.5), lineWidth: 1).frame(width: diameter * 0.34)
            Circle().fill(Color.canvas).frame(width: diameter * 0.028)
        }
        .frame(width: diameter, height: diameter)
    }
}

struct RecordArt: View {
    let card: Card, size: CGSize
    var open = 0.0
    var playing = false
    @Environment(\.pointer) private var pointer
    @Environment(\.setting) private var setting
    var body: some View {
        let w = size.width, hover = pointer.inside && setting == .tile
        let peek = setting == .mini ? 0.0 : w * (hover ? 0.2 : 0.075)
        ZStack(alignment: .bottom) {
            Vinyl(card: card, diameter: w * 0.93, turning: hover || playing)
                .shadow(color: .black.opacity(0.3), radius: w * 0.02, y: w * 0.01)
                .offset(x: open * w * 0.5, y: open > 0 ? -w * 0.035 : -(w * 0.07 - w * 0.0) - peek + w * 0.035)
            sleeve(w)
        }
        .frame(width: w, height: size.height, alignment: .bottom)
    }
    private func sleeve(_ w: CGFloat) -> some View {
        Face(card: card, size: CGSize(width: w, height: w))
            .overlay {
                LinearGradient(stops: [.init(color: .black.opacity(0.22), location: 0), .init(color: .white.opacity(0.2), location: 0.012), .init(color: .clear, location: 0.03), .init(color: .clear, location: 0.98), .init(color: .black.opacity(0.14), location: 1)], startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.white.opacity(0.1), .clear], startPoint: .top, endPoint: .center)
                Sheen(strength: 0.6)
            }
            .clipShape(.rect(cornerRadius: max(1.5, w * 0.008)))
            .shadow(color: .black.opacity(0.26), radius: w * 0.05, y: w * 0.035).shadow(color: .black.opacity(0.16), radius: 1.5, y: 1)
    }
}

struct DiscArt: View {
    let card: Card, size: CGSize
    var playing = false
    @Environment(\.pointer) private var pointer
    @Environment(\.setting) private var setting
    var body: some View {
        let d = min(size.width, size.height), hover = pointer.inside
        ZStack {
            Circle().fill(Color(hex: "#D9DCE3"))
            Spinning(on: playing || (hover && setting == .tile), speed: 150) { a in Face(card: card, size: CGSize(width: d * 0.965, height: d * 0.965)).clipShape(Circle()).rotationEffect(a) }
            // Irisation : elle glisse avec le pointeur, comme un disque qu'on incline.
            Circle().fill(AngularGradient(colors: [.clear, .red.opacity(0.5), .yellow.opacity(0.55), .green.opacity(0.5), .cyan.opacity(0.55), .blue.opacity(0.45), .purple.opacity(0.4), .clear, .clear, .white.opacity(0.4), .clear, .cyan.opacity(0.4), .yellow.opacity(0.4), .pink.opacity(0.4), .clear, .clear], center: .center, angle: .degrees(-70 + (pointer.at.x - 0.5) * 150)))
                .blendMode(.screen).opacity(hover ? 0.95 : 0.55)
            Circle().strokeBorder(.white.opacity(0.5), lineWidth: d * 0.006)
            Circle().fill(.white.opacity(0.35)).frame(width: d * 0.3).overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1))
            Circle().fill(Color(hex: "#C9CDD6")).frame(width: d * 0.2)
            Circle().fill(Color.canvas).frame(width: d * 0.11).overlay(Circle().strokeBorder(.black.opacity(0.15), lineWidth: 0.7))
        }
        .frame(width: d, height: d).shadow(color: .black.opacity(0.24), radius: d * 0.045, y: d * 0.03)
        .frame(width: size.width, height: size.height)
    }
}

struct CassetteArt: View {
    let card: Card, size: CGSize
    var playing = false
    @Environment(\.pointer) private var pointer
    var body: some View {
        let w = size.width, h = size.height, t = Tint(card), shell = t.vivid.lit(min(0.62, max(0.4, t.vivid.l))), k = w / 100
        ZStack {
            RoundedRectangle(cornerRadius: 4.5 * k).fill(LinearGradient(colors: [shell.lit(shell.l + 0.09).color, shell.color, shell.lit(shell.l - 0.07).color], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 4.5 * k).strokeBorder(.white.opacity(0.28), lineWidth: 0.35 * k))
            // Étiquette
            VStack(spacing: 0) {
                Text(card.name).font(.custom("Noteworthy-Bold", size: 7 * k)).lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(Color(hex: "#26304A")).padding(.horizontal, 5 * k).frame(maxWidth: .infinity, minHeight: 13 * k)
                Rectangle().fill(Color(hex: "#26304A").opacity(0.25)).frame(height: 0.3 * k).padding(.horizontal, 5 * k)
                Spacer(minLength: 0)
                HStack(spacing: 0) { ForEach(Array(t.colors.prefix(4).enumerated()), id: \.offset) { $0.element.color } }.frame(height: 6 * k)
            }
            .frame(width: 86 * k, height: h * 0.64).background(Color(hex: "#F7F3E8")).clipShape(.rect(cornerRadius: 2 * k)).offset(y: -h * 0.075)
            // Fenêtre et bobines
            RoundedRectangle(cornerRadius: 8 * k).fill(Color(hex: "#1B1C22")).frame(width: 52 * k, height: 16 * k).overlay {
                HStack(spacing: 14 * k) { reel(k); reel(k) }
                RoundedRectangle(cornerRadius: 1.5 * k).fill(.white.opacity(0.1)).frame(width: 13 * k, height: 8 * k)
            }
            .overlay(RoundedRectangle(cornerRadius: 8 * k).strokeBorder(.black.opacity(0.4), lineWidth: 0.4 * k)).offset(y: -h * 0.02)
            // Trapèze du bas
            Path { p in p.move(to: CGPoint(x: 22 * k, y: h)); p.addLine(to: CGPoint(x: 26 * k, y: h * 0.86)); p.addLine(to: CGPoint(x: 74 * k, y: h * 0.86)); p.addLine(to: CGPoint(x: 78 * k, y: h)) }.fill(.black.opacity(0.14))
            ForEach(0..<4, id: \.self) { i in Circle().fill(.black.opacity(0.28)).frame(width: 2.4 * k).position(x: i % 2 == 0 ? 4.5 * k : w - 4.5 * k, y: i < 2 ? 4.5 * k : h - 4.5 * k) }
            Sheen(strength: 0.6).clipShape(.rect(cornerRadius: 4.5 * k))
        }
        .frame(width: w, height: h).shadow(color: .black.opacity(0.24), radius: 5 * k, y: 3.4 * k)
    }
    private func reel(_ k: CGFloat) -> some View {
        Spinning(on: playing || pointer.inside, speed: 90) { a in
            ZStack {
                Circle().fill(Color(hex: "#EDEBE4"))
                ForEach(0..<6, id: \.self) { i in Capsule().fill(Color(hex: "#1B1C22")).frame(width: 1.1 * k, height: 2.6 * k).offset(y: -3.1 * k).rotationEffect(.degrees(Double(i) * 60)) }
                Circle().fill(Color(hex: "#1B1C22")).frame(width: 3.4 * k)
            }
            .frame(width: 11 * k, height: 11 * k).rotationEffect(a)
        }
    }
}

struct PodcastArt: View {
    let card: Card, size: CGSize
    @Environment(\.pointer) private var pointer
    @Environment(\.setting) private var setting
    var body: some View {
        let w = size.width, inside = w * 0.8, t = Tint(card), on = pointer.inside || setting == .hero
        ZStack {
            // Des ondes s'échappent de la pochette quand on s'en approche.
            ForEach(1..<4, id: \.self) { i in
                RoundedRectangle(cornerRadius: inside * (0.2 + Double(i) * 0.035)).strokeBorder(t.vivid.color.opacity(on ? 0.5 - Double(i) * 0.12 : 0.0), lineWidth: 1.6)
                    .frame(width: inside * (on ? 1 + Double(i) * 0.08 : 0.96), height: inside * (on ? 1 + Double(i) * 0.08 : 0.96))
                    .animation(.spring(duration: 0.6, bounce: 0.4).delay(Double(i) * 0.05), value: on)
            }
            Face(card: card, size: CGSize(width: inside, height: inside)).overlay(Sheen(strength: 0.6)).clipShape(.rect(cornerRadius: inside * 0.18, style: .continuous))
                .shadow(color: .black.opacity(0.24), radius: w * 0.04, y: w * 0.03)
        }
        .frame(width: w, height: size.height)
    }
}

// MARK: Cinéma

/// Affiche dans son caisson lumineux. Il s'allume quand on s'en approche.
struct FilmArt: View {
    let card: Card, size: CGSize
    @Environment(\.pointer) private var pointer
    @Environment(\.setting) private var setting
    var body: some View {
        let w = size.width, h = size.height, edge = max(2.5, w * 0.026), lit = pointer.inside || setting == .hero, t = Tint(card)
        ZStack {
            RoundedRectangle(cornerRadius: edge * 1.5).fill(LinearGradient(colors: [Color(hex: "#34363E"), Color(hex: "#121318"), Color(hex: "#23252C")], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: edge * 1.5).strokeBorder(.white.opacity(0.16), lineWidth: 0.7))
                .shadow(color: t.vivid.lit(0.62).color.opacity(lit ? 0.6 : 0), radius: w * 0.13)
                .shadow(color: .black.opacity(0.3), radius: w * 0.045, y: w * 0.03)
            Face(card: card, size: CGSize(width: w - edge * 2, height: h - edge * 2))
                .overlay {
                    // Éteint, un voile assombrit les bords. Au survol il s'efface pendant que la lumière monte du centre : deux fondus, jamais un saut.
                    RadialGradient(colors: [.clear, .clear, .black.opacity(0.2)], center: .center, startRadius: 0, endRadius: h * 0.72).opacity(lit ? 0.5 : 1)
                    RadialGradient(colors: [.white.opacity(0.05), .white.opacity(0.01)], center: .center, startRadius: 0, endRadius: h * 0.72).opacity(lit ? 1 : 0)
                    LinearGradient(stops: [.init(color: .white.opacity(0.16), location: 0), .init(color: .white.opacity(0.03), location: 0.34), .init(color: .clear, location: 0.345)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Sheen(strength: 0.5)
                }
                .overlay(Color.black.opacity(0.035))
                .clipShape(.rect(cornerRadius: edge * 0.5))
            if card.kind == .series {
                Text(card.kind.label).font(.label(max(9, w * 0.045), .semibold)).foregroundStyle(.white).padding(.horizontal, w * 0.035).padding(.vertical, w * 0.014).background(.black.opacity(0.55), in: .capsule)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(edge * 2.4)
            }
        }
        .frame(width: w, height: h)
    }
}
// MARK: Papier

/// Un PDF est une liasse. Les pages suivantes s'écartent au survol.
struct SheafArt: View {
    let card: Card, size: CGSize
    @Environment(\.pointer) private var pointer
    @Environment(\.setting) private var setting
    var body: some View {
        let inset = size.width * 0.05, w = size.width - inset * 2, h = size.height - inset * 1.4, out = pointer.inside && setting == .tile
        ZStack {
            ForEach(Array((1...2).reversed()), id: \.self) { i in
                Group { if card.gallery.count >= i { Picture(file: card.gallery[i - 1], side: w, ground: .white) } else { Color.white } }
                    .frame(width: w, height: h).clipShape(.rect(cornerRadius: 3)).overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.black.opacity(0.08), lineWidth: 0.6))
                    .rotationEffect(.degrees(Double(i) * (out ? 5.5 : 1.6)), anchor: .bottomLeading).offset(x: out ? Double(i) * w * 0.035 : 0)
                    .shadow(color: .black.opacity(0.1), radius: 3, y: 1.5)
            }
            Group { if card.cover.isEmpty { DrawnPage(card: card) } else { Picture(file: card.cover, side: max(w, h), ground: .white) } }
                .frame(width: w, height: h).overlay(Sheen(strength: 0.35))
                .overlay(alignment: .bottomTrailing) {
                    // Coin corné : on reconnaît un document au premier regard.
                    let f = w * 0.11
                    ZStack {
                        Path { p in p.move(to: CGPoint(x: f, y: 0)); p.addLine(to: CGPoint(x: f, y: f)); p.addLine(to: CGPoint(x: 0, y: f)) }.fill(Color.canvas)
                        Path { p in p.move(to: CGPoint(x: f, y: 0)); p.addLine(to: CGPoint(x: 0, y: f)); p.addLine(to: .zero) }.fill(LinearGradient(colors: [Color(hex: "#F1F1F1"), Color(hex: "#CFCFD3")], startPoint: .topLeading, endPoint: .bottomTrailing)).shadow(color: .black.opacity(0.2), radius: 2, x: -1, y: -1)
                    }
                    .frame(width: f, height: f)
                }
                .clipShape(.rect(cornerRadius: 3)).overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.black.opacity(0.07), lineWidth: 0.6))
                .shadow(color: .black.opacity(0.2), radius: w * 0.035, y: w * 0.022)
            if setting != .mini {
                Text("PDF").font(.label(max(9, w * 0.045), .bold)).foregroundStyle(.white).padding(.horizontal, w * 0.035).padding(.vertical, w * 0.016).background(Color(hex: "#E0452F"), in: .rect(cornerRadius: w * 0.02))
                    .shadow(color: .black.opacity(0.2), radius: 3, y: 1).frame(width: w, height: h, alignment: .bottomLeading).offset(x: -w * 0.03, y: -h * 0.06)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}
private struct DrawnPage: View {
    let card: Card
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            VStack(alignment: .leading, spacing: w * 0.035) {
                Text(card.name).font(.voice(w * 0.085, .semibold)).foregroundStyle(Color(hex: "#22242B")).lineLimit(4)
                ForEach(0..<14, id: \.self) { i in Capsule().fill(Color(hex: "#D8DAE1")).frame(width: w * (i % 5 == 4 ? 0.5 : 0.78), height: w * 0.014) }
            }
            .padding(w * 0.11)
        }
        .background(.white)
    }
}
