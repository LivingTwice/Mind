import AppKit

/// Une citation posée sur une image à partager, composée hors écran.
enum Poster {
    static let ratios: [(name: String, w: CGFloat, h: CGFloat)] = [("Carré", 1080, 1080), ("Portrait", 1080, 1350), ("Story", 1080, 1920), ("Paysage", 1600, 900)]
    static let grounds = ["Couleur", "Papier", "Nuit"]
    static func png(_ c: Card, _ f: Finish) -> Data? {
        let r = ratios[min(max(0, f.ratio), ratios.count - 1)], size = CGSize(width: r.w, height: r.h), k: CGFloat = 2, text = c.text.clean; guard !text.isEmpty else { return nil }
        guard let g = CGContext(data: nil, width: Int(r.w * k), height: Int(r.h * k), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let tint = Tint(c), deep = tint.deep, vivid = tint.vivid, ink: NSColor, back: NSColor, soft: NSColor, spark: NSColor
        switch f.ground {
        case 1: back = NSColor(srgbRed: 0.98, green: 0.97, blue: 0.945, alpha: 1); ink = NSColor(srgbRed: 0.12, green: 0.115, blue: 0.11, alpha: 1); spark = NSColor(vivid.lit(0.55).color)
        case 2: back = NSColor(srgbRed: 0.075, green: 0.078, blue: 0.095, alpha: 1); ink = NSColor(srgbRed: 0.94, green: 0.93, blue: 0.9, alpha: 1); spark = NSColor(vivid.lit(0.78).color)
        default: back = NSColor(deep.lit(0.36, chroma: 1).color); ink = .white; spark = NSColor(vivid.lit(0.86, chroma: 0.7).color)
        }
        soft = ink.withAlphaComponent(0.68)
        g.scaleBy(x: k, y: k); let n = NSGraphicsContext(cgContext: g, flipped: false); NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = n; defer { NSGraphicsContext.restoreGraphicsState() }
        back.setFill(); NSRect(origin: .zero, size: size).fill()
        func face(_ z: CGFloat, _ w: NSFont.Weight = .regular) -> NSFont { let s = NSFont.systemFont(ofSize: z, weight: w); return f.serif ? s.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: z) } ?? s : s }
        let edge = min(r.w, r.h) * 0.105, wide = r.w - edge * 2, source = (c.facts["Source"] ?? c.title).clean, who = c.author.clean, under = NSMutableAttributedString(string: who.isEmpty ? source : who, attributes: [.font: NSFont.systemFont(ofSize: 30, weight: .semibold), .foregroundColor: ink]); if !who.isEmpty, !source.isEmpty, source.folded != who.folded { under.append(NSAttributedString(string: "\n" + source, attributes: [.font: NSFont.systemFont(ofSize: 26), .foregroundColor: soft])) }
        let foot = under.length == 0 ? 0 : under.boundingRect(with: NSSize(width: wide, height: 200), options: [.usesLineFragmentOrigin]).height, room = r.h - edge * 2 - foot - 150
        func said(_ z: CGFloat) -> NSAttributedString { let p = NSMutableParagraphStyle(); p.lineHeightMultiple = z > 60 ? 1.06 : 1.16; p.paragraphSpacing = z * 0.4; p.lineBreakStrategy = .pushOut; return NSAttributedString(string: text, attributes: [.font: face(z, f.serif ? .regular : .medium), .foregroundColor: ink, .paragraphStyle: p, .kern: z > 50 ? -z * 0.012 : 0]) }
        // Le plus grand corps qui tienne, sans jamais couper un mot.
        let longest = text.words.max { $0.count < $1.count } ?? ""; var low: CGFloat = 14, high: CGFloat = min(r.w, r.h) * 0.105
        while high - low > 0.5 { let z = (low + high) / 2, b = said(z).boundingRect(with: NSSize(width: wide, height: 1e5), options: [.usesLineFragmentOrigin]); if b.height <= room, (longest as NSString).size(withAttributes: [.font: face(z)]).width <= wide { low = z } else { high = z } }
        let body = said(low), high2 = body.boundingRect(with: NSSize(width: wide, height: 1e5), options: [.usesLineFragmentOrigin]).height
        // Le guillemet et le texte se centrent ensemble au-dessus de la signature.
        let floor = edge + (foot > 0 ? foot + 50 : 0), y = floor + max(0, (r.h - edge - floor - 110 - high2) / 2)
        NSAttributedString(string: "“", attributes: [.font: face(190, .bold), .foregroundColor: spark]).draw(at: NSPoint(x: edge - 12, y: y + high2 - 82))
        body.draw(with: NSRect(x: edge, y: y, width: wide, height: high2 + 4), options: [.usesLineFragmentOrigin])
        if under.length > 0 { under.draw(with: NSRect(x: edge, y: edge, width: wide, height: foot), options: [.usesLineFragmentOrigin]) }
        return g.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }
}
