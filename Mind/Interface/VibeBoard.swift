import SwiftUI
import UniformTypeIdentifiers

/// Même vibe : une image, et tout ce qui dans la mémoire lui ressemble par l'allure. Un mur d'ambiance qui se compose tout seul.
struct VibeBoard: View {
    let id: String
    @Environment(Model.self) private var model
    @Environment(\.colorScheme) private var scheme
    @AppStorage("vibeEar") private var ear = Look.Ear.all
    @State private var wide = false
    @State private var away: Set<String> = []
    @State private var born = Date()
    @State private var hits: [(card: Card, near: Double)] = []
    static let gap: CGFloat = 14

    struct Piece: Identifiable { var id: String, rect: CGRect }

    var body: some View {
        GeometryReader { g in
            if let me = model.store[id] {
                let side: CGFloat = max(34, min(90, g.size.width * 0.045)), width = g.size.width - side * 2
                let shown = hits.filter { !away.contains($0.card.id) && model.store[$0.card.id]?.deleted == nil }
                let wall = Self.lay(me, shown.map(\.card), width)
                ZStack(alignment: .top) {
                    ground(me)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            head(me, shown.count).padding(.bottom, 26)
                            ZStack(alignment: .topLeading) {
                                ForEach(wall.pieces) { p in
                                    let source = p.id == id, c = source ? me : model.store[p.id] ?? me
                                    VibeTile(card: c, size: p.rect.size, source: source, near: source ? 1 : shown.first { $0.card.id == p.id }?.near ?? 0,
                                             delay: Date().timeIntervalSince(born) < 0.6 ? min(0.5, hypot(p.rect.midX, p.rect.midY) / 2600) : 0,
                                             open: { r in model.open(p.id, from: r) }, pivot: { model.vibe(p.id) }, drop: { withAnimation(.glide) { _ = away.insert(p.id) } })
                                        .offset(x: p.rect.minX, y: p.rect.minY)
                                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                                }
                            }
                            .frame(width: width, height: wall.height, alignment: .topLeading)
                            foot(shown.count)
                            if model.curious, !model.vibes.looking { Elsewhere(cards: [me] + shown.prefix(6).map(\.card), wall: width).padding(.top, 16) }
                        }
                        .padding(.horizontal, side).padding(.top, 104).padding(.bottom, 60)
                        .animation(.glide, value: shown.map(\.card.id))
                    }
                    .scrollIndicators(.never)
                    bar(me, shown.map(\.card)).padding(.top, 20)
                }
            }
        }
        .ignoresSafeArea()
        .onAppear { born = Date(); model.vibes.look(from: id); find(false) }
        .onDisappear { model.vibes.rest() }
        .onChange(of: model.vibes.round) { find(true) }.onChange(of: ear) { wide = false; find(true) }.onChange(of: wide) { find(true) }
    }
    private func find(_ moving: Bool) { let list = model.vibes.board(id, ear, wide: wide); if moving { withAnimation(.glide) { hits = list } } else { hits = list } }

    /// Des colonnes serrées. L'image de départ en tient deux, les autres se rangent autour, de la plus proche à la plus lointaine.
    static func lay(_ me: Card, _ cards: [Card], _ width: CGFloat, columns: Int? = nil) -> (pieces: [Piece], height: CGFloat) {
        let n = columns ?? max(3, min(9, Int(width / 238))), w = ((width - gap * CGFloat(n - 1)) / CGFloat(n)).rounded(.down)
        func tall(_ c: Card, _ w: CGFloat) -> CGFloat { (w / (c.kind == .palette ? 1.5 : min(2.2, max(0.56, c.aspect)))).rounded() }
        // Une image haute ne se rogne pas : elle tient alors sur une seule colonne.
        let span = n > 3 && tall(me, w * 2 + gap) <= 700 ? 2 : 1, big = w * CGFloat(span) + gap * CGFloat(span - 1), first = tall(me, big)
        var tops = [CGFloat](repeating: 0, count: n), out = [Piece(id: me.id, rect: CGRect(x: 0, y: 0, width: big, height: first))]
        for i in 0..<span { tops[i] = first + gap }
        for c in cards {
            var i = 0; for j in 1..<n where tops[j] < tops[i] - 1 { i = j }
            let h = tall(c, w); out.append(Piece(id: c.id, rect: CGRect(x: CGFloat(i) * (w + gap), y: tops[i], width: w, height: h))); tops[i] += h + gap
        }
        return (out, max(0, (tops.max() ?? 0) - gap))
    }

    private func ground(_ me: Card) -> some View {
        let dark = scheme == .dark, t = me.colors.isEmpty ? Tint(me).colors : me.colors.prefix(4).map(Lab.init(hex:))
        return ZStack {
            Color.canvas
            LinearGradient(colors: [(t.first ?? Tint(me).vivid).lit(dark ? 0.27 : 0.88, chroma: 0.5).color, .clear], startPoint: .topLeading, endPoint: .center)
            LinearGradient(colors: [(t.dropFirst().first ?? Tint(me).vivid).lit(dark ? 0.23 : 0.9, chroma: 0.45).color, .clear], startPoint: .topTrailing, endPoint: .center).opacity(0.7)
        }
        .contentShape(.rect).animation(.easeInOut(duration: 0.8), value: me.id)
    }
    private func head(_ me: Card, _ n: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Même vibe").font(.voice(40)).italic().foregroundStyle(Color.ink)
            HStack(spacing: 12) {
                if !me.colors.isEmpty { HStack(spacing: -5) { ForEach(Array(me.colors.prefix(5).enumerated()), id: \.offset) { _, h in Circle().fill(Color(hex: h)).frame(width: 18, height: 18).overlay(Circle().strokeBorder(Color.canvas, lineWidth: 1.5)) } } }
                Text(n == 0 ? (model.vibes.looking ? "Je regarde ta mémoire…" : "Rien d’aussi proche pour l’instant.") : n == 1 ? "Une image de ta mémoire va avec celle-ci." : "\(n) images de ta mémoire vont avec celle-ci.").font(.label(13)).foregroundStyle(Color.soft).contentTransition(.numericText())
                if model.vibes.looking { ProgressView(value: Double(model.vibes.seen), total: Double(max(1, model.vibes.total))).tint(Color.flame).frame(width: 90).help("Mind regarde \(model.vibes.total) images pour la première fois.") }
            }
        }
    }
    @ViewBuilder private func foot(_ n: Int) -> some View {
        if !model.vibes.looking {
            VStack(spacing: 12) {
                if n < 3 { Text(ear == .all ? "Plus ta mémoire grandit, plus ce mur se remplit." : "Essaie « Ambiance » pour chercher plus largement.").font(.voice(16)).italic().foregroundStyle(Color.soft) }
                if !wide { PillButton("Chercher plus loin", "circle.dashed") { wide = true } }
            }
            .frame(maxWidth: .infinity).padding(.top, 38)
        }
    }
    private func bar(_ me: Card, _ list: [Card]) -> some View {
        HStack(spacing: 8) {
            GlassDot(model.trail.count > 1 ? "chevron.left" : "xmark", model.trail.count > 1 ? "Revenir à l’image d’avant" : "Fermer  esc", size: 32) { model.unvibe() }
            if model.trail.count > 1 { GlassDot("xmark", "Fermer", size: 32) { withAnimation(.glide) { model.trail = [] } } }
            Spacer()
            HStack(spacing: 2) {
                ForEach(Look.Ear.allCases, id: \.self) { e in
                    Button { ear = e } label: { Text(e.rawValue).font(.label(12.5, ear == e ? .semibold : .medium)).foregroundStyle(ear == e ? Color.ink : Color.soft).padding(.horizontal, 13).frame(height: 26).background(ear == e ? Color.raised.opacity(0.95) : .clear, in: .capsule).contentShape(.capsule) }
                        .buttonStyle(.pill).accessibilityAddTraits(ear == e ? .isSelected : []).help(["Ambiance": "Le sujet, les couleurs et la lumière ensemble", "Couleurs": "Les mêmes teintes, quel que soit le sujet", "Sujet": "La même chose, quelles que soient les couleurs"][e.rawValue]!)
                }
            }
            .padding(3).glassEffect(.regular, in: .capsule)
            Spacer()
            GlassDot("circle.dashed", "En faire un espace", size: 32) { var s = Space(); s.members = [me.id] + list.map(\.id); s.color = Tint(me).vivid.hex; model.panel = .space(s) }.disabled(list.isEmpty)
            Menu {
                Button("Copier la planche") { if let i = Self.sheet(me, list, model.store) { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([NSImage(cgImage: i, size: .zero)]); model.say("Planche copiée.") } }
                Button("Enregistrer la planche…") { save(me, list) }
            } label: { Image(systemName: "square.and.arrow.up").font(.system(size: 12.8, weight: .semibold)).foregroundStyle(Color.ink).frame(width: 32, height: 32).contentShape(.circle) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).glassEffect(.regular.interactive(), in: .circle).fixedSize().help("Copier ou enregistrer la planche").accessibilityLabel("Copier ou enregistrer la planche")
        }
        .padding(.leading, 92).padding(.trailing, 20)
    }
    private func save(_ me: Card, _ list: [Card]) {
        let p = NSSavePanel(); p.nameFieldStringValue = "Même vibe, \(me.name.clipped(50))".replacingOccurrences(of: "[/:]", with: "-", options: .regularExpression) + ".png"; p.allowedContentTypes = [.png]
        guard p.runModal() == .OK, let u = p.url, let i = Self.sheet(me, list, model.store), let d = NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:]) else { return }
        do { try d.write(to: u, options: .atomic); model.say("Planche enregistrée.") } catch { model.say("Impossible d’écrire ici.") }
    }
    private static func full(_ w: (pieces: [Piece], height: CGFloat), _ width: CGFloat) -> CGFloat { w.pieces.reduce(0) { $0 + $1.rect.width * $1.rect.height } / max(1, width * w.height) - max(0, w.height / width - 1.3) * 0.2 }
    /// La planche en une seule image, pour la montrer ailleurs.
    static func sheet(_ me: Card, _ list: [Card], _ store: Store) -> CGImage? {
        let edge: CGFloat = 70, width: CGFloat = 1700, some = Array(list.prefix(40))
        // Autant de colonnes qu'il en faut pour que la planche soit pleine.
        let walls = (3...7).map { lay(me, some, width, columns: $0) }, wall = walls.max { a, b in full(a, width) < full(b, width) }!
        let size = CGSize(width: width + edge * 2, height: wall.height + edge * 2), k: CGFloat = 1.5
        guard let g = CGContext(data: nil, width: Int(size.width * k), height: Int(size.height * k), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        g.scaleBy(x: k, y: k); g.setFillColor(CGColor(srgbRed: 0.965, green: 0.96, blue: 0.95, alpha: 1)); g.fill(CGRect(origin: .zero, size: size)); g.interpolationQuality = .high
        for p in wall.pieces {
            guard let c = store[p.id] else { continue }
            let r = CGRect(x: edge + p.rect.minX, y: size.height - edge - p.rect.maxY, width: p.rect.width, height: p.rect.height)
            g.saveGState(); g.addPath(CGPath(roundedRect: r, cornerWidth: 10, cornerHeight: 10, transform: nil)); g.clip()
            if c.kind == .palette { let w = r.width / CGFloat(max(1, c.colors.count)); for (i, h) in c.colors.enumerated() { g.setFillColor(NSColor(Color(hex: h)).cgColor); g.fill(CGRect(x: r.minX + w * CGFloat(i), y: r.minY, width: w + 1, height: r.height)) } }
            else if let i = Eye.thumbnail(store.file(Vibe.face(c)), max(r.width, r.height) * k * 1.3) { let s = max(r.width / CGFloat(i.width), r.height / CGFloat(i.height)), z = CGSize(width: CGFloat(i.width) * s, height: CGFloat(i.height) * s); g.draw(i, in: CGRect(x: r.midX - z.width / 2, y: r.midY - z.height / 2, width: z.width, height: z.height)) }
            g.restoreGState()
        }
        return g.makeImage()
    }
}

/// Une image du mur. Un clic l'ouvre ; au survol, on peut repartir d'elle.
private struct VibeTile: View {
    let card: Card, size: CGSize, source: Bool, near: Double, delay: Double
    let open: (CGRect?) -> Void, pivot: () -> Void, drop: () -> Void
    @Environment(Model.self) private var model
    @Environment(\.calm) private var calm
    @State private var hover = false
    @State private var up = false
    @State private var spot = Spot()
    var body: some View {
        Button { open(spot.frame) } label: {
            Group {
                if card.kind == .palette { HStack(spacing: 0) { ForEach(Array(card.colors.enumerated()), id: \.offset) { _, h in Color(hex: h) } } } else { Picture(file: Vibe.face(card), side: max(size.width, size.height)) }
            }
            .frame(width: size.width, height: size.height).clipShape(.rect(cornerRadius: source ? 16 : 12, style: .continuous))
            .overlay { if hover, !source { LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom).clipShape(.rect(cornerRadius: 12, style: .continuous)).transition(.opacity) } }
            .overlay(alignment: .bottomLeading) { if hover, !source { Text(card.name).font(.label(12, .semibold)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading).padding(12).padding(.trailing, 34).transition(.opacity) } }
            .contentShape(.rect)
        }
        .buttonStyle(.own)
        .overlay { if source { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.flame, lineWidth: 2).padding(-5).allowsHitTesting(false) } }
        .overlay(alignment: .topTrailing) { if hover, !source { GlassDot("xmark", "Retirer de la planche", size: 26, action: drop).padding(8).transition(.opacity) } }
        .overlay(alignment: .bottomTrailing) { if hover, !source { GlassDot("sparkles.rectangle.stack", "Même vibe que celle-ci", size: 28, action: pivot).padding(8).transition(.opacity) } }
        .shadow(color: .black.opacity(hover ? 0.24 : 0.1), radius: hover ? 18 : 7, y: hover ? 9 : 3)
        .scaleEffect(up || calm ? (hover && !source ? 1.02 : 1) : 0.86).opacity(up ? 1 : 0)
        .onAppear { withAnimation(calm ? .easeOut(duration: 0.2) : .glide.delay(delay)) { up = true } }
        .onHover { h in withAnimation(.quick) { hover = h } }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { [spot] in spot.frame = $0 }
        .ground("vibe-\(card.id)", .card(card.id)).zIndex(hover ? 2 : source ? 1 : 0)
        .accessibilityLabel(source ? "\(card.name), l’image de départ" : card.name)
    }
}
