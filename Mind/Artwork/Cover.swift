import SwiftUI

/// Sujet deviné dans les mots de la carte. Il choisit ce que la couverture dessine.
enum Motif: CaseIterable {
    case sea, mountain, night, city, forest, love, music, tech, food, thought, sun, noir, blocks

    private static let words: [(Motif, [String])] = [
        (.sea, ["mer", "ocean", "vague", "plage", "bateau", "marin", "ile", "eau", "sea", "wave", "island", "port"]),
        (.mountain, ["montagne", "sommet", "alpes", "neige", "randonnee", "cime", "refuge", "mountain", "peak", "hiver"]),
        (.night, ["nuit", "etoile", "etoiles", "espace", "lune", "cosmos", "univers", "reve", "night", "space", "moon", "star", "minuit", "planete"]),
        (.city, ["ville", "paris", "tokyo", "rue", "city", "urbain", "architecture", "batiment", "maison", "new-york", "londres"]),
        (.forest, ["foret", "arbre", "jardin", "plante", "nature", "feuille", "bois", "garden", "forest", "fleur", "fleurs", "botanique", "printemps"]),
        (.love, ["amour", "coeur", "aimer", "love", "romance", "passion", "heart", "baiser", "desir", "famille", "hearts"]),
        (.music, ["musique", "jazz", "son", "rock", "piano", "concert", "music", "electronique", "techno", "rap", "chanson", "ambient"]),
        (.tech, ["code", "data", "logiciel", "algorithme", "machine", "ia", "design", "swift", "technologie", "numerique", "software", "systeme"]),
        (.food, ["cuisine", "recette", "gateau", "pain", "cafe", "vin", "tarte", "food", "citron", "dessert", "restaurant"]),
        (.thought, ["philosophie", "pensee", "esprit", "essai", "psychologie", "conscience", "ame", "silence", "memoire", "mind", "meditations", "sagesse", "divin", "education"]),
        (.sun, ["soleil", "ete", "lumiere", "desert", "sud", "feu", "flame", "flames", "summer", "sun", "orange", "aube", "fire"]),
        (.noir, ["crime", "meurtre", "polar", "ombre", "enquete", "secret", "guerre", "mort", "shadow", "shadows", "dark", "peur"])
    ]
    static func of(_ card: Card) -> Motif {
        var score: [Motif: Int] = [:]
        func add(_ text: String, _ weight: Int) {
            for w in text.folded.words { for (m, list) in words where list.contains(w) || (w.count > 4 && list.contains(String(w.dropLast()))) { score[m, default: 0] += weight } }
        }
        add(card.title, 4); add(card.allTags.joined(separator: " "), 2); add(card.facts["Genre"] ?? "", 2); add(String(card.text.prefix(300)), 1)
        if let best = score.max(by: { ($0.value, "\($1.key)") < ($1.value, "\($0.key)") }) { return best.key }
        if [.album, .song, .playlist, .podcast, .audio].contains(card.kind) { return [.music, .night, .blocks][Int(card.seed % 3)] }
        return [.blocks, .thought, .sun, .tech][Int(card.seed % 4)]
    }
}

/// Dessine un motif dans un rectangle, toujours identique pour une même graine.
struct MotifArt: View {
    let motif: Motif, seed: UInt64, colors: [Color]
    var body: some View {
        Canvas(opaque: true, rendersAsynchronously: false) { ctx, size in Self.draw(motif, &ctx, size, colors, Dice(seed)) }
    }

    /// `colors` : fond, clair, papier, accent.
    static func draw(_ motif: Motif, _ g: inout GraphicsContext, _ s: CGSize, _ c: [Color], _ d: Dice) {
        var dice = d
        let w = s.width, h = s.height, m = min(w, h)
        func fill(_ p: Path, _ color: Color, _ a: Double = 1) { g.fill(p, with: .color(color.opacity(a))) }
        func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)) }
        func rect(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat) -> Path { Path(CGRect(x: x, y: y, width: a, height: b)) }
        fill(rect(0, 0, w, h), c[0])
        switch motif {
        case .sea:
            fill(rect(0, 0, w, h), c[2])
            fill(disc(w * dice.range(0.3...0.7), h * 0.36, m * 0.2), c[3])
            for i in 0..<7 {
                let y = h * (0.44 + Double(i) * 0.085), amp = m * dice.range(0.018...0.05), k = dice.range(1.2...2.6), phase = dice.range(0...6.28)
                var p = Path(); p.move(to: CGPoint(x: 0, y: h))
                for x in stride(from: 0.0, through: 1.0, by: 0.02) { p.addLine(to: CGPoint(x: x * w, y: y + sin(x * k * 6.28 + phase) * amp + cos(x * 11 + phase) * amp * 0.3)) }
                p.addLine(to: CGPoint(x: w, y: h)); p.closeSubpath()
                g.fill(p, with: .color(Color(nsColor: NSColor(c[1]).blended(withFraction: Double(i) / 6, of: NSColor(c[0])) ?? NSColor(c[0]))))
            }
        case .mountain:
            fill(rect(0, 0, w, h), c[2])
            fill(disc(w * dice.range(0.55...0.75), h * 0.3, m * 0.12), c[3])
            for i in 0..<4 {
                var x = -0.1, p = Path()
                let base = 0.46 + Double(i) * 0.13
                p.move(to: CGPoint(x: -w * 0.1, y: h))
                while x < 1.15 {
                    p.addLine(to: CGPoint(x: x * w, y: h * (base + dice.range(0.05...0.13)))); x += dice.range(0.1...0.2)
                    p.addLine(to: CGPoint(x: x * w, y: h * (base - dice.range(0.04...0.2) * (1 - Double(i) * 0.18)))); x += dice.range(0.1...0.2)
                }
                p.addLine(to: CGPoint(x: w * 1.2, y: h)); p.closeSubpath()
                g.fill(p, with: .color(Color(nsColor: NSColor(c[1]).blended(withFraction: Double(i) / 3, of: NSColor(c[0])) ?? NSColor(c[0]))))
            }
        case .night:
            for _ in 0..<90 { let r = dice.range(0.002...0.007) * m; fill(disc(w * dice.unit(), h * dice.unit(), r), c[2], dice.range(0.35...1)) }
            let x = w * dice.range(0.35...0.65), y = h * 0.54, r = m * dice.range(0.2...0.28)
            for i in 1...4 { g.stroke(Path(ellipseIn: CGRect(x: x - r * (1 + Double(i) * 0.42), y: y - r * (0.34 + Double(i) * 0.14), width: r * 2 * (1 + Double(i) * 0.42), height: r * 2 * (0.34 + Double(i) * 0.14))), with: .color(c[1].opacity(0.55)), lineWidth: m * 0.004) }
            g.fill(disc(x, y, r), with: .linearGradient(Gradient(colors: [c[3], c[1]]), startPoint: CGPoint(x: x - r, y: y - r), endPoint: CGPoint(x: x + r, y: y + r)))
            fill(disc(x + r * 1.5, y - r * 0.62, r * 0.16), c[2])
        case .city:
            fill(rect(0, 0, w, h), c[2])
            fill(disc(w * dice.range(0.25...0.75), h * 0.38, m * 0.22), c[3])
            for layer in 0..<2 {
                var x = -0.02
                while x < 1 {
                    let bw = dice.range(0.09...0.2), bh = dice.range(0.24...0.6) - Double(1 - layer) * -0.08
                    let box = CGRect(x: x * w, y: h * (1 - bh), width: bw * w, height: h * bh)
                    fill(Path(box), layer == 0 ? c[1] : c[0])
                    if layer == 1 { for wy in stride(from: box.minY + m * 0.04, to: h, by: m * 0.055) { for wx in stride(from: box.minX + m * 0.025, to: box.maxX - m * 0.03, by: m * 0.04) where dice.unit() > 0.55 { fill(rect(wx, wy, m * 0.016, m * 0.026), c[3], 0.95) } } }
                    x += bw + (layer == 0 ? 0 : dice.range(0...0.07))
                }
            }
        case .forest:
            fill(rect(0, 0, w, h), c[2])
            for i in 0..<9 {
                let x = w * (0.04 + Double(i) * 0.115 + dice.range(-0.03...0.03)), top = h * dice.range(0.22...0.55), lean = w * dice.range(-0.08...0.08), color = [c[0], c[1], c[0], c[3]][i % 4]
                var stem = Path(); stem.move(to: CGPoint(x: x, y: h)); stem.addQuadCurve(to: CGPoint(x: x + lean, y: top), control: CGPoint(x: x, y: (h + top) / 2))
                g.stroke(stem, with: .color(color), lineWidth: m * 0.008)
                for k in stride(from: 0.12, to: 1.0, by: 0.11) {
                    let y = h + (top - h) * k, cx = x + lean * k * k, l = m * 0.12 * (1.15 - k * 0.7)
                    for side in [-1.0, 1.0] {
                        var leaf = Path(); leaf.move(to: CGPoint(x: cx, y: y))
                        leaf.addQuadCurve(to: CGPoint(x: cx + side * l, y: y - l * 0.75), control: CGPoint(x: cx + side * l * 0.2, y: y - l * 0.8))
                        leaf.addQuadCurve(to: CGPoint(x: cx, y: y), control: CGPoint(x: cx + side * l * 0.85, y: y + l * 0.05))
                        fill(leaf, color)
                    }
                }
            }
        case .love:
            let r = m * 0.31, y = h * 0.52
            fill(disc(w / 2 - r * 0.55, y, r), c[3]); g.blendMode = .multiply
            fill(disc(w / 2 + r * 0.55, y, r), c[1]); g.blendMode = .normal
            for i in 1...5 { g.stroke(disc(w / 2, y, r * (1.6 + Double(i) * 0.22)), with: .color(c[2].opacity(0.5 - Double(i) * 0.07)), lineWidth: m * 0.004) }
        case .music:
            let lines = 24
            for i in 0..<lines {
                let y = h * (0.22 + 0.6 * Double(i) / Double(lines)); var p = Path()
                let a = dice.range(0.4...1), b = dice.range(0.35...0.65)
                for x in stride(from: 0.12, through: 0.88, by: 0.008) {
                    let e = exp(-pow((x - b) * 5.4, 2)), n = sin(x * 60 + a * 9) * 0.35 + sin(x * 31 + a * 21) * 0.65
                    let q = CGPoint(x: x * w, y: y - e * (0.45 + abs(n)) * a * h * 0.075)
                    x == 0.12 ? p.move(to: q) : p.addLine(to: q)
                }
                var area = p; area.addLine(to: CGPoint(x: w * 0.88, y: y + h * 0.05)); area.addLine(to: CGPoint(x: w * 0.12, y: y + h * 0.05)); area.closeSubpath()
                fill(area, c[0]); g.stroke(p, with: .color(i % 7 == 3 ? c[3] : c[2]), lineWidth: max(0.8, m * 0.005))
            }
        case .tech:
            let n = 15, cell = w / Double(n), fx = dice.range(0.2...0.8), fy = dice.range(0.3...0.7)
            for i in 0..<n { for j in 0..<Int(h / cell) + 1 {
                let x = (Double(i) + 0.5) * cell, y = (Double(j) + 0.5) * cell, q = hypot(x / w - fx, (y / h - fy) * h / w)
                let r = cell * 0.46 * max(0.12, 1 - q * 1.35)
                fill(disc(x, y, r), (i * 7 + j * 3) % 23 == 0 ? c[3] : c[1])
            } }
        case .food:
            fill(rect(0, 0, w, h), c[1])
            for (i, spot) in [(0.33, 0.35, 0.24), (0.72, 0.62, 0.3), (0.2, 0.8, 0.18)].enumerated() {
                let x = w * spot.0, y = h * spot.1, r = m * spot.2, skin = i == 1 ? c[3] : c[0]
                fill(disc(x, y, r), skin); fill(disc(x, y, r * 0.88), c[2])
                for k in 0..<9 {
                    let a = Double(k) / 9 * 6.283 + Double(i); var p = Path(); p.move(to: CGPoint(x: x + cos(a + 0.35) * r * 0.1, y: y + sin(a + 0.35) * r * 0.1))
                    p.addArc(center: CGPoint(x: x, y: y), radius: r * 0.76, startAngle: .radians(a + 0.07), endAngle: .radians(a + 0.63), clockwise: false); p.closeSubpath()
                    fill(p, skin, 0.88)
                }
            }
        case .thought:
            for i in 0..<9 {
                let k = 1 - Double(i) / 9, aw = w * 0.86 * k, x = (w - aw) / 2, top = h * 0.2 + (h * 0.66) * (1 - k) * 0.86
                var p = Path(); p.move(to: CGPoint(x: x, y: h)); p.addLine(to: CGPoint(x: x, y: top + aw / 2))
                p.addArc(center: CGPoint(x: w / 2, y: top + aw / 2), radius: aw / 2, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                p.addLine(to: CGPoint(x: x + aw, y: h)); p.closeSubpath()
                fill(p, [c[1], c[0], c[2], c[0]][i % 4])
            }
            fill(disc(w / 2, h * 0.9, m * 0.035), c[3])
        case .sun:
            let cx = w * 0.5, cy = h * dice.range(0.5...0.62), n = 44
            for i in 0..<n where i % 2 == 0 {
                let a = Double(i) / Double(n) * 6.283, b = Double(i + 1) / Double(n) * 6.283; var p = Path()
                p.move(to: CGPoint(x: cx, y: cy)); p.addLine(to: CGPoint(x: cx + cos(a) * h * 1.2, y: cy + sin(a) * h * 1.2)); p.addLine(to: CGPoint(x: cx + cos(b) * h * 1.2, y: cy + sin(b) * h * 1.2)); p.closeSubpath()
                fill(p, c[1], 0.85)
            }
            fill(disc(cx, cy, m * 0.27), c[0]); fill(disc(cx, cy, m * 0.22), c[3])
        case .noir:
            for i in 0..<12 {
                let y = h * (0.12 + Double(i) * 0.072); var p = Path()
                p.move(to: CGPoint(x: w * 0.08, y: y)); p.addLine(to: CGPoint(x: w * 0.92, y: y - h * 0.09)); p.addLine(to: CGPoint(x: w * 0.92, y: y - h * 0.055)); p.addLine(to: CGPoint(x: w * 0.08, y: y + h * 0.035)); p.closeSubpath()
                fill(p, c[1], 0.9)
            }
            fill(disc(w * 0.5, h * 0.46, m * 0.13), c[0]); var body = Path(); body.move(to: CGPoint(x: w * 0.22, y: h)); body.addQuadCurve(to: CGPoint(x: w * 0.78, y: h), control: CGPoint(x: w * 0.5, y: h * 0.28)); fill(body, c[0])
            fill(rect(0, h * 0.97, w, h * 0.03), c[3])
        case .blocks:
            let n = 4, cell = w / Double(n)
            for i in 0..<n { for j in 0..<Int(ceil(h / cell)) {
                let r = CGRect(x: Double(i) * cell, y: Double(j) * cell, width: cell + 0.5, height: cell + 0.5), a = dice.pick(c), b = dice.pick(c)
                fill(Path(r), a)
                switch dice.next() % 5 {
                case 0: fill(Path(ellipseIn: r), b)
                case 1, 2:
                    let corner = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)][Int(dice.next() % 4)]
                    var p = Path(); p.addArc(center: corner, radius: cell, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
                    g.drawLayer { l in l.clip(to: Path(r)); l.fill(p, with: .color(b)) }
                case 3: var p = Path(); p.move(to: r.origin); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.closeSubpath(); fill(p, b)
                default: break
                }
            } }
        }
    }
}

/// Couverture composée quand une œuvre arrive sans image.
struct DrawnCover: View {
    let card: Card
    let size: CGSize

    private var seed: UInt64 { card.seed &+ UInt64(card.look) &* 7919 }
    private var tones: [Lab] {
        let set = Tint.house[Int(seed % UInt64(Tint.house.count))].map(Lab.init(hex:))
        return card.colors.count >= 4 && card.look == 0 ? Array(card.colors.prefix(4).map(Lab.init(hex:))) : set
    }
    var body: some View {
        let t = tones, c = t.map(\.color), motif = Motif.of(card), w = size.width, h = size.height
        // Les motifs clairs portent leur titre à l'encre, les autres au papier.
        let pale: Set<Motif> = [.sea, .mountain, .city, .forest, .food]
        // Un ciel de nuit, lui, veut un titre clair.
        let onArt = pale.contains(motif) ? (t[motif == .food ? 1 : 2].l < 0.5 ? t[3].lit(0.95, chroma: 0.5) : t[0].lit(0.24)).color : (t[0].l > 0.72 ? t[0].lit(0.22).color : c[2])
        ZStack {
            switch card.kind {
            case .album, .song, .playlist, .podcast, .audio:
                MotifArt(motif: motif, seed: seed, colors: c)
                VStack(alignment: .leading, spacing: w * 0.012) {
                    Text(card.name).font(.custom("AvenirNext-Bold", size: w * 0.085)).lineLimit(2).minimumScaleFactor(0.5)
                    if !card.author.isEmpty { Text(card.author).font(.custom("AvenirNext-Medium", size: w * 0.05)).lineLimit(1) }
                }
                .foregroundStyle(onArt).padding(w * 0.07).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            case .film, .series:
                MotifArt(motif: motif, seed: seed, colors: c)
                LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: .center, endPoint: .bottom)
                VStack(spacing: h * 0.014) {
                    Spacer()
                    Text(card.name.uppercased()).font(.custom("AvenirNextCondensed-Heavy", size: w * 0.17)).lineSpacing(-w * 0.03).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.45)
                    if !card.author.isEmpty { Text("un film de \(card.author)").font(.custom("AvenirNextCondensed-Medium", size: w * 0.06)).lineLimit(1).minimumScaleFactor(0.6) }
                }
                .foregroundStyle(.white).padding(w * 0.08)
            default: book(motif, c, t, onArt, w, h)
            }
            Grain().opacity(0.7)
        }
        .frame(width: w, height: h).clipped()
    }

    @ViewBuilder private func book(_ motif: Motif, _ c: [Color], _ t: [Lab], _ onArt: Color, _ w: CGFloat, _ h: CGFloat) -> some View {
        let ink = t[0].lit(0.26, chroma: 0.8).color
        switch Int((seed / 13) % 4) {
        case 0:
            // Pleine page, grand titre en tête.
            MotifArt(motif: motif, seed: seed, colors: c)
            VStack(alignment: .leading) {
                Text(card.name).font(.custom("Futura-Medium", size: w * 0.125)).lineSpacing(-w * 0.02).lineLimit(4).minimumScaleFactor(0.45)
                Spacer()
                Text(card.author).font(.custom("Futura-Medium", size: w * 0.055)).lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.horizontal, w * 0.03).padding(.vertical, w * 0.014).background(card.author.isEmpty ? .clear : c[2]).foregroundStyle(t[2].l < 0.5 ? t[3].lit(0.95, chroma: 0.5).color : ink)
            }
            .foregroundStyle(onArt).padding(w * 0.1).padding(.leading, w * 0.03).frame(maxWidth: .infinity, alignment: .leading)
        case 1:
            // Blanche à la française : filets, titre rouge, beaucoup de papier.
            Color(hex: "#F6EFDF")
            Rectangle().strokeBorder(ink, lineWidth: w * 0.006).padding(w * 0.055)
            Rectangle().strokeBorder(Color(hex: "#B3261E"), lineWidth: w * 0.004).padding(w * 0.078)
            Rectangle().strokeBorder(Color(hex: "#B3261E"), lineWidth: w * 0.004).padding(w * 0.092)
            VStack(spacing: h * 0.03) {
                Text(card.author.uppercased()).font(.custom("BodoniSvtyTwoITCTT-Book", size: w * 0.06)).tracking(w * 0.004).foregroundStyle(ink)
                Text(card.name).font(.custom("BodoniSvtyTwoITCTT-Bold", size: w * 0.135)).lineSpacing(-w * 0.02).foregroundStyle(Color(hex: "#B3261E")).lineLimit(5).minimumScaleFactor(0.45)
                Spacer()
                MotifArt(motif: motif, seed: seed, colors: c).clipShape(Circle()).frame(width: w * 0.2, height: w * 0.2)
            }
            .multilineTextAlignment(.center).padding(.vertical, h * 0.13).padding(.horizontal, w * 0.14)
        case 2:
            // Bandeau de titre au-dessus d'une image encadrée.
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: h * 0.01) {
                    Text(card.name).font(.custom("Baskerville-SemiBold", size: w * 0.115)).lineSpacing(-w * 0.012).lineLimit(3).minimumScaleFactor(0.45)
                    Text(card.author).font(.custom("Baskerville-Italic", size: w * 0.066)).lineLimit(1).minimumScaleFactor(0.6)
                }
                .foregroundStyle(ink).padding(w * 0.09).padding(.leading, w * 0.03).frame(width: w, height: h * 0.36, alignment: .bottomLeading).background(c[2])
                MotifArt(motif: motif, seed: seed, colors: c)
            }
        default:
            // Toile unie, médaillon, petit titre doré.
            t[0].lit(min(t[0].l, 0.42)).color
            MotifArt(motif: motif, seed: seed, colors: [c[3], c[1], c[2], c[0]]).clipShape(Circle()).frame(width: w * 0.62, height: w * 0.62)
            VStack {
                Text(card.name).font(.custom("GillSans", size: w * 0.088)).lineLimit(3).minimumScaleFactor(0.5).multilineTextAlignment(.center)
                Spacer()
                Text(card.author).font(.custom("GillSans", size: w * 0.055)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .foregroundStyle(t[2].lit(0.93).color).padding(.vertical, h * 0.08).padding(.horizontal, w * 0.1)
        }
    }
}
