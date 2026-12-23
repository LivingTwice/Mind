import SwiftUI

/// Une carte au repos n'est qu'une image. La charnière du livre, le caisson de l'affiche et leurs reflets
/// se dessinent une fois, hors du fil principal ; l'objet complet ne s'éveille que sous le pointeur.
struct Plate: Hashable {
    let kind: Kind, file: String, w: CGFloat, h: CGFloat, scale: CGFloat, spine: String, ground: String, seed: UInt64
    /// Place laissée à l'ombre autour de l'objet, en part de sa largeur.
    static let air: CGFloat = 0.18
    var air: CGFloat { (w * Self.air).rounded() }

    #if DEBUG
    /// Pour comparer une planche à l'objet qu'elle représente.
    static let off = ProcessInfo.processInfo.environment["MIND_ALIVE"] != nil
    #else
    static let off = false
    #endif

    init?(_ card: Card, _ size: CGSize, _ scale: CGFloat) {
        guard !Self.off else { return nil }
        guard card.cutout.isEmpty, !card.cover.isEmpty, [.book, .manuscript, .film, .series, .album, .image, .screenshot].contains(card.kind), size.width > 20, size.height > 20 else { return nil }
        let t = Tint(card)
        kind = card.kind; file = card.cover; w = size.width; h = size.height; self.scale = scale
        spine = t.deep.lit(0.3, chroma: 0.7).hex; ground = card.kind.isPicture ? card.colors.first ?? "#D9DBE2" : t.vivid.lit(0.8, chroma: 0.4).hex
        seed = card.kind == .album ? card.seed : 0
    }
    var radius: CGFloat { kind.isPicture ? 12 : max(1.5, w * 0.012) }
    var side: CGFloat { max(w, h) * scale }

    func draw(_ art: CGImage) -> CGImage? {
        let full = CGSize(width: w + air * 2, height: h + air * 2)
        guard let space = CGColorSpace(name: CGColorSpace.displayP3),
              let g = CGContext(data: nil, width: Int(full.width * scale), height: Int(full.height * scale), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        // Origine en haut à gauche de l'objet, comme dans SwiftUI.
        g.scaleBy(x: scale, y: scale); g.translateBy(x: air, y: full.height - air); g.scaleBy(x: 1, y: -1)
        g.interpolationQuality = .high
        switch kind {
        case .book, .manuscript: book(g, art)
        case .film, .series: film(g, art)
        case .album: record(g, art)
        default: photo(g, art)
        }
        return g.makeImage()
    }

    // MARK: Matières

    private func ink(_ white: CGFloat, _ a: CGFloat) -> CGColor { CGColor(srgbRed: white, green: white, blue: white, alpha: a) }
    private func paint(_ hex: String, _ a: CGFloat = 1) -> CGColor { let c = Lab(hex: hex).rgb; return CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: a) }
    private func shadow(_ g: CGContext, _ a: CGFloat, _ r: CGFloat, x: CGFloat = 0, y: CGFloat, _ path: CGPath, _ fill: CGColor) {
        g.saveGState()
        // Les ombres se règlent en pixels et ignorent la transformation du dessin.
        g.setShadow(offset: CGSize(width: x * scale, height: -y * scale), blur: r * 2 * scale, color: ink(0, a)); g.setFillColor(fill); g.addPath(path); g.fillPath()
        g.restoreGState()
    }
    private func cover(_ g: CGContext, _ art: CGImage, _ box: CGRect) {
        let k = max(box.width / CGFloat(art.width), box.height / CGFloat(art.height)), s = CGSize(width: CGFloat(art.width) * k, height: CGFloat(art.height) * k)
        g.saveGState(); g.clip(to: box); g.translateBy(x: box.midX, y: box.midY); g.scaleBy(x: 1, y: -1)
        g.draw(art, in: CGRect(x: -s.width / 2, y: -s.height / 2, width: s.width, height: s.height)); g.restoreGState()
    }
    private func slope(_ g: CGContext, _ stops: [(CGColor, CGFloat)], _ from: CGPoint, _ to: CGPoint) {
        guard let c = CGGradient(colorsSpace: nil, colors: stops.map(\.0) as CFArray, locations: stops.map(\.1)) else { return }
        g.drawLinearGradient(c, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    private func edge(_ g: CGContext, _ path: CGPath, _ color: CGColor, _ width: CGFloat) {
        // Un liseré intérieur : le tracé est deux fois plus large, la moitié extérieure est masquée.
        g.saveGState(); g.addPath(path); g.clip(); g.addPath(path); g.setStrokeColor(color); g.setLineWidth(width * 2); g.strokePath(); g.restoreGState()
    }

    private func book(_ g: CGContext, _ art: CGImage) {
        let box = CGRect(x: 0, y: 0, width: w, height: h), r = radius
        let path = UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: r, bottomTrailingRadius: r * 1.6, topTrailingRadius: r * 1.6).path(in: box).cgPath
        shadow(g, 0.16, 2, y: 1, path, paint(spine)); shadow(g, 0.28, w * 0.05, x: w * 0.018, y: h * 0.03, path, paint(spine))
        g.saveGState(); g.addPath(path); g.clip()
        g.setFillColor(paint(ground)); g.fill(box); cover(g, art, box)
        slope(g, [(ink(0, 0.28), 0), (ink(1, 0.3), 0.016), (ink(0, 0.05), 0.034), (ink(0, 0.24), 0.05), (ink(1, 0.14), 0.066), (ink(1, 0), 0.1)], .zero, CGPoint(x: w, y: 0))
        slope(g, [(ink(1, 0.14), 0), (ink(1, 0), 0.5), (ink(0, 0), 0.5), (ink(0, 0.08), 1)], .zero, CGPoint(x: w, y: h))
        g.restoreGState()
        edge(g, path, ink(1, 0.16), 0.7)
    }
    private func photo(_ g: CGContext, _ art: CGImage) {
        let box = CGRect(x: 0, y: 0, width: w, height: h), path = RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: box).cgPath
        // Une image transparente garde sa découpe : pas de fond, pas d'ombre pleine derrière elle.
        shadow(g, 0.08, 7, y: 3, path, paint(ground))
        g.saveGState(); g.addPath(path); g.clip(); g.setFillColor(paint(ground)); g.fill(box); cover(g, art, box); g.restoreGState()
        edge(g, path, ink(1, 0.12), 0.7)
    }
    private func film(_ g: CGContext, _ art: CGImage) {
        let box = CGRect(x: 0, y: 0, width: w, height: h), rim = max(2.5, w * 0.026), inner = box.insetBy(dx: rim, dy: rim)
        let path = CGPath(roundedRect: box, cornerWidth: rim * 1.5, cornerHeight: rim * 1.5, transform: nil), glass = CGPath(roundedRect: inner, cornerWidth: rim * 0.5, cornerHeight: rim * 0.5, transform: nil)
        shadow(g, 0.3, w * 0.045, y: w * 0.03, path, paint("#121318"))
        g.saveGState(); g.addPath(path); g.clip(); slope(g, [(paint("#34363E"), 0), (paint("#121318"), 0.5), (paint("#23252C"), 1)], .zero, CGPoint(x: w, y: h)); g.restoreGState()
        edge(g, path, ink(1, 0.16), 0.7)
        g.saveGState(); g.addPath(glass); g.clip()
        g.setFillColor(paint(ground)); g.fill(inner); cover(g, art, inner)
        if let c = CGGradient(colorsSpace: nil, colors: [ink(0, 0), ink(0, 0), ink(0, 0.2)] as CFArray, locations: [0, 0.5, 1]) { let m = CGPoint(x: inner.midX, y: inner.midY); g.drawRadialGradient(c, startCenter: m, startRadius: 0, endCenter: m, endRadius: h * 0.72, options: [.drawsAfterEndLocation]) }
        slope(g, [(ink(1, 0.16), 0), (ink(1, 0.03), 0.34), (ink(1, 0), 0.345)], inner.origin, CGPoint(x: inner.maxX, y: inner.maxY))
        g.setFillColor(ink(0, 0.035)); g.fill(inner)
        g.restoreGState()
        if kind == .series {
            let size = max(9, w * 0.045), base = NSFont.systemFont(ofSize: size, weight: .semibold), font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
            let word = NSAttributedString(string: kind.label, attributes: [.font: font, .foregroundColor: NSColor.white]), s = word.size()
            let pill = CGRect(x: w - rim * 2.4 - s.width - w * 0.07, y: rim * 2.4, width: s.width + w * 0.07, height: s.height + w * 0.028)
            g.addPath(CGPath(roundedRect: pill, cornerWidth: pill.height / 2, cornerHeight: pill.height / 2, transform: nil)); g.setFillColor(ink(0, 0.55)); g.fillPath()
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true)
            word.draw(at: CGPoint(x: pill.minX + w * 0.035, y: pill.minY + w * 0.014)); NSGraphicsContext.restoreGraphicsState()
        }
    }
    private func record(_ g: CGContext, _ art: CGImage) {
        // Du disque, on ne voit qu'un croissant au-dessus de la pochette.
        let d = w * 0.93, disc = CGRect(x: (w - d) / 2, y: h - d - w * 0.11, width: d, height: d), c = CGPoint(x: disc.midX, y: disc.midY), R = d / 2
        shadow(g, 0.3, w * 0.02, y: w * 0.01, CGPath(ellipseIn: disc, transform: nil), paint("#1D1D22"))
        var dice = Dice(seed), r = R * 0.38
        while r < R * 0.97 {
            let a = dice.range(0.02...0.085)
            if r > R * 0.8 { g.setStrokeColor(ink(1, a)); g.setLineWidth(0.6); g.strokeEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) }
            r += R * (dice.unit() > 0.93 ? 0.024 : 0.0105)
        }
        edge(g, CGPath(ellipseIn: disc, transform: nil), ink(1, 0.17), max(0.7, d * 0.003))
        let box = CGRect(x: 0, y: h - w, width: w, height: w), k = max(1.5, w * 0.008), path = CGPath(roundedRect: box, cornerWidth: k, cornerHeight: k, transform: nil)
        shadow(g, 0.16, 1.5, y: 1, path, paint(ground)); shadow(g, 0.26, w * 0.05, y: w * 0.035, path, paint(ground))
        g.saveGState(); g.addPath(path); g.clip()
        g.setFillColor(paint(ground)); g.fill(box); cover(g, art, box)
        slope(g, [(ink(0, 0.22), 0), (ink(1, 0.2), 0.012), (ink(1, 0), 0.03), (ink(0, 0), 0.98), (ink(0, 0.14), 1)], CGPoint(x: 0, y: 0), CGPoint(x: w, y: 0))
        slope(g, [(ink(1, 0.1), 0), (ink(1, 0), 1)], CGPoint(x: 0, y: box.minY), CGPoint(x: 0, y: box.midY))
        g.restoreGState()
    }
}

/// La planche d'une carte au repos. Prête d'avance, elle s'affiche dès la première image.
struct Resting: View {
    let plate: Plate
    @State private var image: CGImage?
    var body: some View {
        let shown = ImageBank.shared.cached(plate) ?? image
        ZStack {
            if let shown {
                Image(decorative: shown, scale: plate.scale).resizable().interpolation(.high)
                    .frame(width: plate.w * (1 + Plate.air * 2), height: plate.h + plate.w * Plate.air * 2).transition(.opacity)
            } else { RoundedRectangle(cornerRadius: plate.radius).fill(Color(hex: plate.ground)) }
        }
        .frame(width: plate.w, height: plate.h)
        .task(id: plate) {
            if let hit = ImageBank.shared.cached(plate) { image = hit; return }
            // Pendant un redimensionnement, l'ancienne planche s'étire en attendant que la taille se fixe.
            let had = image != nil, start = Date()
            if had { try? await Task.sleep(for: .milliseconds(140)); if Task.isCancelled { return } }
            guard let fresh = await ImageBank.shared.load(plate), !Task.isCancelled else { return }
            if had || Date().timeIntervalSince(start) < 0.09 { image = fresh } else { withAnimation(.easeOut(duration: 0.18)) { image = fresh } }
        }
    }
}
