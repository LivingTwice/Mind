import SwiftUI
import AVKit

struct ImageArt: View {
    let card: Card, size: CGSize
    @Environment(\.pointer) private var pointer
    @Environment(\.setting) private var setting
    var body: some View {
        let hover = pointer.inside && setting == .tile, r: CGFloat = setting == .hero ? 10 : 12
        Picture(file: card.picture, side: max(size.width, size.height), mode: card.cutout.isEmpty ? .fill : .fit, ground: Color(hex: card.colors.first ?? "#D9DBE2"))
            // La photo glisse très légèrement à l'opposé du pointeur.
            .scaleEffect(hover ? 1.045 : 1).offset(x: hover ? (0.5 - pointer.at.x) * 9 : 0, y: hover ? (0.5 - pointer.at.y) * 9 : 0)
            .frame(width: size.width, height: size.height).overlay(Sheen())
            .clipShape(.rect(cornerRadius: r, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.7))
            .shadow(color: .black.opacity(hover ? 0.2 : 0.08), radius: hover ? 20 : 7, y: hover ? 11 : 3)
    }
}

struct PaletteArt: View {
    let card: Card, size: CGSize
    var pick: ((String) -> Void)?
    @Environment(\.pointer) private var pointer
    @State private var hot: Int?
    var body: some View {
        let list = card.colors.isEmpty ? ["#CCCCCC"] : card.colors, n = Double(list.count)
        HStack(spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.offset) { i, hex in
                let on = hot == i, l = Lab(hex: hex).l
                Color(hex: hex)
                    .frame(width: size.width * (hot == nil || n == 1 ? 1 / n : on ? 2.4 / (n + 1.4) : 1 / (n + 1.4)))
                    .overlay(alignment: .bottomLeading) {
                        Text(hex).font(.label(11.5, .semibold)).foregroundStyle(l > 0.66 ? .black.opacity(0.72) : .white.opacity(0.92)).fixedSize()
                            .padding(10).opacity(on || n == 1 ? 1 : 0).offset(y: on || n == 1 ? 0 : 6)
                    }
                    .contentShape(.rect).onHover { if $0 { withAnimation(.settle) { hot = i } } }
                    .when(pick != nil) { v in v.onTapGesture { pick?(hex) }.hand() }
            }
        }
        .onHover { if !$0 { withAnimation(.settle) { hot = nil } } }
        .frame(width: size.width, height: size.height).clipShape(.rect(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.7))
        .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
    }
}

/// Une page web dans sa fenêtre. Au survol, elle défile.

/// Une page dans sa fenêtre. La barre prend la teinte du haut de la page, comme si le site l'avait dessinée.
struct SiteArt: View {
    let card: Card, size: CGSize
    @Environment(\.pointer) private var pointer
    @Environment(\.setting) private var setting
    var body: some View {
        let bar: CGFloat = setting == .mini ? 8 : 28, w = size.width, view = size.height - bar, t = Tint(card)
        let tall = w / max(0.1, card.aspect), travel = max(0, tall - view), go = pointer.inside && setting != .mini
        VStack(spacing: 0) {
            SiteBar(card: card, height: bar, bare: setting == .mini)
            Group {
                if card.cover.isEmpty { blank(t) }
                else if card.facts["shot"] == nil { Picture(file: card.cover, side: w).frame(width: w, height: view).clipped() }
                else {
                    Picture(file: card.cover, side: tall).frame(width: w, height: tall).offset(y: go ? -travel : 0)
                        .animation(go ? .easeInOut(duration: min(9, 1.4 + travel / 150)).delay(0.25) : .spring(duration: 0.7), value: go)
                        .frame(width: w, height: view, alignment: .top).clipped()
                }
            }
        }
        .frame(width: w, height: size.height).background(Color.paper).clipShape(.rect(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.pair("#000000", "#FFFFFF").opacity(0.09), lineWidth: 0.7))
        .shadow(color: .black.opacity(0.08), radius: 9, y: 4)
    }
    private func blank(_ t: Tint) -> some View {
        ZStack {
            LinearGradient(colors: [t.colors[0].lit(0.72).color, t.colors[1].lit(0.84).color], startPoint: .topLeading, endPoint: .bottomTrailing)
            Text(String(card.domain.first ?? "•").uppercased()).font(.voice(size.width * 0.34, .medium)).foregroundStyle(.white.opacity(0.92))
        }
    }
}
/// La barre : trois pastilles, l'icône et l'adresse du site.
struct SiteBar: View {
    let card: Card, height: CGFloat
    var bare = false, large = false
    var body: some View {
        let tint = card.facts["teinte"], dark = tint.map { Lab(hex: $0).l < 0.6 }
        let ground = tint.map { Color(hex: $0) } ?? .pair("#F7F8FA", "#262831"), ink = dark.map { $0 ? Color.white : Color(hex: "#1B1C24") } ?? .ink, dot: CGFloat = large ? 10 : 6.5
        HStack(spacing: large ? 7 : 5) {
            if !bare {
                ForEach(0..<3, id: \.self) { _ in Circle().fill(ink.opacity(0.2)).frame(width: dot, height: dot) }
                HStack(spacing: large ? 7 : 5) { Badge(card: card, side: large ? 16 : 12); Text(card.domain).font(.label(large ? 12.5 : 10.5, .medium)).foregroundStyle(ink.opacity(0.68)).lineLimit(1) }
                    .frame(maxWidth: .infinity).padding(.trailing, large ? 44 : 30)
            }
        }
        .padding(.horizontal, large ? 16 : 11).frame(height: height).background(ground).overlay(alignment: .bottom) { if !bare { Rectangle().fill(ink.opacity(0.07)).frame(height: 0.7) } }
    }
}
/// L'icône du site, quand la carte la connaît.
struct Badge: View {
    let card: Card
    var side: CGFloat = 14
    var body: some View {
        if let i = Self.image(card) { Image(decorative: i, scale: 1).resizable().interpolation(.high).frame(width: side, height: side).clipShape(.rect(cornerRadius: side * 0.22, style: .continuous)) }
    }
    @MainActor private static var known: [String: CGImage] = [:]
    @MainActor static func image(_ c: Card) -> CGImage? {
        guard let s = c.facts["icone"] else { return nil }; if let hit = known[s] { return hit }
        guard let d = Data(base64Encoded: s), let src = CGImageSourceCreateWithData(d as CFData, nil), let i = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        if known.count > 600 { known.removeAll() }; known[s] = i; return i
    }
}
/// Le site ouvert : sa page se fait défiler à la main, d'un bout à l'autre de la capture. Un clic la rend vivante.
struct SiteHero: View {
    let card: Card, size: CGSize
    var live: () -> Void
    @State private var at = 0.0
    var body: some View {
        let bar: CGFloat = 40, tall = size.width / max(0.1, card.aspect)
        if card.facts["shot"] == nil || card.cover.isEmpty { Button(action: live) { SiteArt(card: card, size: size).contentShape(.rect) }.buttonStyle(.own).tilts(3, lift: 1.01) }
        else {
            VStack(spacing: 0) {
                SiteBar(card: card, height: bar, large: true)
                ScrollView {
                    Button(action: live) { Picture(file: card.cover, side: max(size.width, tall)).frame(width: size.width, height: tall).contentShape(.rect) }.buttonStyle(.own).help("Ouvrir la page vivante, ici")
                    // La capture s'arrête là ; le site, lui, continue.
                    Button(action: live) { HStack(spacing: 8) { Text("Continuer sur le site"); Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.flame) }.font(.label(13.5, .semibold)).foregroundStyle(Color.ink).frame(maxWidth: .infinity).frame(height: 64).contentShape(.rect) }.buttonStyle(.word)
                }
                .scrollIndicators(.automatic).background(Color.paper)
            }
            .frame(width: size.width, height: size.height).clipShape(.rect(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.pair("#000000", "#FFFFFF").opacity(0.1), lineWidth: 0.7)).shadow(color: .black.opacity(0.16), radius: 26, y: 14)
        }
    }
}

struct Chip: View {
    var text: String, symbol: String?
    init(_ text: String, _ symbol: String? = nil) { self.text = text; self.symbol = symbol }
    var body: some View {
        HStack(spacing: 4) { if let symbol { Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold)) }; Text(text).font(.label(11.5, .semibold)) }
            .foregroundStyle(Color(hex: "#1B1C24")).padding(.horizontal, 9).padding(.vertical, 5).background(.white.opacity(0.92), in: .capsule).shadow(color: .black.opacity(0.12), radius: 4, y: 2)
    }
}

struct RecipeArt: View {
    let card: Card, size: CGSize
    @Environment(\.pointer) private var pointer
    var body: some View {
        let w = size.width, h = size.height
        ZStack(alignment: .bottomLeading) {
            Group {
                if card.cover.isEmpty { MotifArt(motif: .food, seed: card.seed, colors: Tint.house[Int(card.seed % 8)].map { Color(hex: $0) }) } else { Picture(file: card.cover, side: max(w, h)) }
            }
            .scaleEffect(pointer.inside ? 1.05 : 1).frame(width: w, height: h)
            LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.72), location: 1)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 10) {
                Text(card.name).font(.voice(21, .medium)).foregroundStyle(.white).lineLimit(3).shadow(color: .black.opacity(0.3), radius: 6)
                HStack(spacing: 6) {
                    if let t = card.facts["Temps"] { Chip(t, "clock") }
                    if let n = card.lists["ingredients"]?.count, n > 0 { Chip("\(n) ingrédients") }
                }
            }
            .padding(16)
            Sheen()
        }
        .frame(width: w, height: h).clipShape(.rect(cornerRadius: 14, style: .continuous)).shadow(color: .black.opacity(0.1), radius: 9, y: 4)
    }
}

struct PlaceArt: View {
    let card: Card, size: CGSize
    @Environment(\.pointer) private var pointer
    var body: some View {
        let w = size.width, h = size.height
        ZStack {
            if card.cover.isEmpty { DrawnMap(seed: card.seed) } else { Picture(file: card.cover, side: w).scaleEffect(pointer.inside ? 1.12 : 1).animation(.spring(duration: 1.1), value: pointer.inside) }
            VStack(spacing: 0) {
                Circle().fill(Color.flame).frame(width: 26, height: 26).overlay(Circle().fill(.white).frame(width: 9)).overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
                Rectangle().fill(Color.flame).frame(width: 2.5, height: 11)
            }
            .shadow(color: .black.opacity(0.25), radius: 4, y: 3).offset(y: pointer.inside ? -28 : -18).animation(.spring(duration: 0.5, bounce: 0.55), value: pointer.inside)
            Ellipse().fill(.black.opacity(0.25)).frame(width: pointer.inside ? 9 : 13, height: 4).blur(radius: 1.5)
        }
        .frame(width: w, height: h).clipShape(.rect(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.black.opacity(0.06), lineWidth: 0.7)).shadow(color: .black.opacity(0.08), radius: 8, y: 4)
    }
}
/// Plan imaginaire, pour un lieu sans coordonnées.
private struct DrawnMap: View {
    let seed: UInt64
    var body: some View {
        Canvas { g, s in
            var d = Dice(seed)
            g.fill(Path(CGRect(origin: .zero, size: s)), with: .color(Color(hex: "#E9EBE4")))
            var river = Path(); river.move(to: CGPoint(x: -10, y: s.height * d.range(0.2...0.8))); river.addCurve(to: CGPoint(x: s.width + 10, y: s.height * d.range(0.2...0.8)), control1: CGPoint(x: s.width * 0.3, y: s.height * d.unit()), control2: CGPoint(x: s.width * 0.7, y: s.height * d.unit()))
            g.stroke(river, with: .color(Color(hex: "#A9CFE8")), lineWidth: s.width * 0.09)
            for _ in 0..<3 { g.fill(Path(roundedRect: CGRect(x: s.width * d.unit(), y: s.height * d.unit(), width: s.width * 0.2, height: s.width * 0.16), cornerRadius: 8), with: .color(Color(hex: "#C7DDB5"))) }
            for i in 0..<11 {
                var p = Path(); let a = d.range(-0.3...0.3), y = s.height * Double(i) / 6 - s.height * 0.3
                if i % 2 == 0 { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: s.width, y: y + s.height * a)) } else { let x = s.width * Double(i) / 10; p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x + s.width * a, y: s.height)) }
                g.stroke(p, with: .color(.white), lineWidth: i % 3 == 0 ? 7 : 3.5)
            }
        }
    }
}

/// Vidéo locale jouée au survol, sans l'ouvrir.
struct VideoArt: View {
    let card: Card, size: CGSize
    @Environment(\.pointer) private var pointer
    @Environment(\.setting) private var setting
    var body: some View {
        let w = size.width, h = size.height, hover = pointer.inside && setting == .tile
        ZStack {
            if card.cover.isEmpty { MotifArt(motif: Motif.of(card), seed: card.seed, colors: Tint(card).colors.prefix(4).map(\.color) + [.white]) } else { Picture(file: card.cover, side: w, ground: .black).scaleEffect(hover ? 1.04 : 1) }
            if hover, !card.media.isEmpty { Loop(url: Store.locate(card.media, ImageBank.shared.media)).transition(.opacity) }
            LinearGradient(colors: [.clear, .black.opacity(0.3)], startPoint: .center, endPoint: .bottom)
            if setting != .mini, card.media.isEmpty || !hover {
                Image(systemName: "play.fill").font(.system(size: max(12, w * 0.062))).foregroundStyle(.white).offset(x: 1.5)
                    .frame(width: max(30, w * 0.18), height: max(30, w * 0.18)).background(.ultraThinMaterial, in: .circle).environment(\.colorScheme, .dark)
                    .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.8)).scaleEffect(hover ? 1.14 : 1)
            }
            Sheen()
        }
        .frame(width: w, height: h).clipShape(.rect(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .bottomTrailing) { if setting != .mini, let d = card.facts["Durée"] { Text(d).font(.label(11, .semibold)).foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 3).background(.black.opacity(0.55), in: .capsule).padding(9) } }
        .shadow(color: .black.opacity(0.12), radius: 9, y: 4)
    }
}
struct Loop: NSViewRepresentable {
    let url: URL
    final class Host: NSView {
        let player = AVQueuePlayer(); var looper: AVPlayerLooper?
        override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; let l = AVPlayerLayer(player: player); l.videoGravity = .resizeAspectFill; layer = l; player.isMuted = true }
        required init?(coder: NSCoder) { nil }
    }
    func makeNSView(context: Context) -> Host { let h = Host(); h.looper = AVPlayerLooper(player: h.player, templateItem: AVPlayerItem(url: url)); h.player.play(); return h }
    func updateNSView(_ v: Host, context: Context) {}
    static func dismantleNSView(_ v: Host, coordinator: ()) { v.player.pause() }
}

/// Les mêmes barres, quand elles dansent : le système les balance, sans réveiller Mind à chaque image.
private struct DancingBars: NSViewRepresentable {
    let levels: [Double], color: Color, progress: Double
    @Environment(\.self) private var world
    func makeNSView(context: Context) -> BarsView { let v = BarsView(); updateNSView(v, context: context); return v }
    func updateNSView(_ v: BarsView, context: Context) { v.show(levels, color.resolve(in: world).cgColor, progress) }
}
private final class BarsView: NSView {
    private var levels: [Double] = [], tint: CGColor?, progress = 0.0, bars: [CALayer] = [], size = CGSize.zero
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    func show(_ l: [Double], _ c: CGColor, _ p: Double) {
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        if l.count != bars.count { bars.forEach { $0.removeFromSuperlayer() }; bars = l.map { _ in CALayer() }; bars.forEach { layer?.addSublayer($0) } }
        if tint != c { tint = c; bars.forEach { $0.backgroundColor = c } }
        progress = p; for (i, b) in bars.enumerated() { let o = WaveBars.shade(i, bars.count, p); if b.opacity != o { b.opacity = o } }
        if l != levels { levels = l; sway() }
    }
    override func layout() { super.layout(); if bounds.size != size { size = bounds.size; sway() } }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window != nil { sway() } }
    private func sway() {
        guard bounds.width > 0 else { return }
        let step = bounds.width / Double(max(1, bars.count)), H = bounds.height, period = 2 * Double.pi / 5, frames = 24
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        for (i, b) in bars.enumerated() {
            func tall(_ t: Double) -> Double { max(step * 0.6, H * min(1, levels[i] * (1 + sin(t * 5 + Double(i) * 0.55) * 0.28))) }
            b.cornerRadius = step * 0.3; b.position = CGPoint(x: (Double(i) + 0.5) * step, y: H / 2); b.bounds = CGRect(x: 0, y: 0, width: step * 0.6, height: tall(0))
            let a = CAKeyframeAnimation(keyPath: "bounds.size.height"); a.values = (0...frames).map { tall(Double($0) / Double(frames) * period) }
            a.duration = period; a.repeatCount = .infinity; a.isRemovedOnCompletion = false; a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            b.add(a, forKey: "sway")
        }
    }
}

struct WaveBars: View {
    let levels: [Double], color: Color
    var progress = 0.0, dance = false
    var body: some View {
        if dance { DancingBars(levels: levels, color: color, progress: progress) } else {
            Canvas { g, s in
                let n = levels.count, step = s.width / Double(max(1, n))
                for (i, v) in levels.enumerated() {
                    let h = max(step * 0.6, s.height * min(1, v))
                    let r = CGRect(x: Double(i) * step + step * 0.2, y: (s.height - h) / 2, width: step * 0.6, height: h)
                    g.fill(Path(roundedRect: r, cornerRadius: step * 0.3), with: .color(color.opacity(Double(Self.shade(i, n, progress)))))
                }
            }
        }
    }
    fileprivate static func shade(_ i: Int, _ n: Int, _ progress: Double) -> Float { progress > 0 && Double(i) / Double(n) > progress ? 0.3 : 1 }
    static func levels(_ card: Card, _ n: Int) -> [Double] {
        let real = (card.facts["wave"] ?? "").split(separator: ",").compactMap { Double($0) }
        if real.count > 8 { return (0..<n).map { real[$0 * real.count / n] } }
        var d = Dice(card.seed)
        return (0..<n).map { i -> Double in
            let sway: Double = abs(sin(Double(i) * 0.33 + d.unit())), force: Double = d.range(0.4...1)
            return 0.2 + 0.8 * sway * force
        }
    }
}
struct AudioArt: View {
    let card: Card, size: CGSize
    @Environment(\.pointer) private var pointer
    @Environment(\.setting) private var setting
    var body: some View {
        let t = Tint(card), hue = t.vivid
        Sheet(size: size, ground: hue.lit(0.3, chroma: 0.75).color) {
            VStack(alignment: .leading, spacing: 10) {
                if setting != .mini {
                    HStack(spacing: 10) {
                        if !card.cover.isEmpty { Picture(file: card.cover, side: 60).frame(width: 40, height: 40).clipShape(.rect(cornerRadius: 7)) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(card.name).font(.label(14, .semibold)).foregroundStyle(.white).lineLimit(1)
                            Text([card.author, card.facts["Durée"] ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.label(11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                        }
                    }
                }
                WaveBars(levels: WaveBars.levels(card, 44), color: hue.lit(0.82).color, dance: pointer.inside)
            }
            .padding(setting == .mini ? 6 : 18)
        }
    }
}

struct AppArt: View {
    let card: Card, size: CGSize
    @Environment(\.pointer) private var pointer
    var body: some View {
        let t = Tint(card), side = min(size.width, size.height) * 0.52
        ZStack {
            LinearGradient(colors: [t.vivid.lit(0.9, chroma: 0.5).color, t.vivid.lit(0.74, chroma: 0.75).color], startPoint: .topLeading, endPoint: .bottomTrailing)
            Face(card: card, size: CGSize(width: side, height: side)).overlay(Sheen(strength: 0.8)).clipShape(.rect(cornerRadius: side * 0.235, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: side * 0.235, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 0.8))
                .shadow(color: t.vivid.lit(0.35).color.opacity(0.45), radius: side * 0.13, y: side * 0.1).scaleEffect(pointer.inside ? 1.07 : 1)
        }
        .frame(width: size.width, height: size.height).clipShape(.rect(cornerRadius: 14, style: .continuous)).shadow(color: .black.opacity(0.07), radius: 8, y: 4)
    }
}

/// Aiguillage unique : la même carte se dessine partout de la même façon.
struct Artwork: View {
    let card: Card, size: CGSize
    var open = 0.0, playing = false
    var toggle: ((Int) -> Void)?
    var pick: ((String) -> Void)?
    var body: some View {
        switch card.kind {
        case .note: NoteArt(card: card, size: size, toggle: toggle)
        case .quote, .highlight: QuoteArt(card: card, size: size)
        case .image, .screenshot: ImageArt(card: card, size: size)
        case .palette: PaletteArt(card: card, size: size, pick: pick)
        case .article: ArticleArt(card: card, size: size)
        case .site: SiteArt(card: card, size: size)
        case .recipe: RecipeArt(card: card, size: size)
        case .product: ProductArt(card: card, size: size)
        case .place: PlaceArt(card: card, size: size)
        case .post: PostArt(card: card, size: size)
        case .book, .manuscript: BookArt(card: card, size: size, open: open)
        case .album: RecordArt(card: card, size: size, open: open, playing: playing)
        case .song: DiscArt(card: card, size: size, playing: playing)
        case .playlist: CassetteArt(card: card, size: size, playing: playing)
        case .podcast: PodcastArt(card: card, size: size)
        case .film, .series: FilmArt(card: card, size: size)
        case .video, .game: VideoArt(card: card, size: size)
        case .repo: RepoArt(card: card, size: size)
        case .code: CodeArt(card: card, size: size)
        case .app: AppArt(card: card, size: size)
        case .pdf: SheafArt(card: card, size: size)
        case .audio: AudioArt(card: card, size: size)
        case .document: DocumentArt(card: card, size: size)
        }
    }
}
