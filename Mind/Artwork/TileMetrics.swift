import AppKit

/// Hauteurs calculées d'avance : la grille connaît chaque cadre sans rien dessiner, ce qui permet de n'afficher que le visible.
enum TileMetrics {
    static let pad: CGFloat = 18, noteCap: CGFloat = 400, headline: CGFloat = 19, lead: CGFloat = 13.5, masthead: CGFloat = 62, captionHeight: CGFloat = 28
    static func articleArt(_ w: CGFloat) -> CGFloat { w * 0.56 }

    nonisolated(unsafe) private static var cache: [Int: CGFloat] = [:]

    static func height(_ c: Card, _ w: CGFloat, face: NoteFace) -> CGFloat {
        switch c.kind {
        case .image, .screenshot: return w / min(2.4, max(0.52, c.aspect))
        case .video, .game: return w / (c.media.isEmpty ? min(1.78, max(1.2, c.aspect)) : min(2, max(0.56, c.aspect)))
        case .book, .manuscript: return w / (c.cover.isEmpty ? 0.66 : min(0.8, max(0.58, c.aspect)))
        case .film, .series: return w * 1.48
        case .album: return w * 1.075
        case .song, .podcast: return w
        case .playlist: return w * 0.64
        case .palette: return w * 0.72
        case .site: return w * 0.76 + 10
        case .product: return c.cover.isEmpty || !c.cutout.isEmpty ? w * 1.06 : w / min(1.4, max(0.72, c.aspect))
        case .recipe: return w * 1.16
        case .place: return w * 0.8
        case .repo: return max(186, w * 0.82)
        case .app: return w * 0.78
        case .pdf: return w / min(1.7, max(0.66, c.aspect))
        case .audio: return max(120, w * 0.5)
        case .document: return 98
        case .code: return CGFloat(min(16, max(1, c.text.components(separatedBy: "\n").count))) * 18.1 + 54
        case .note, .quote, .highlight, .article, .post:
            var h = Hasher(); h.combine(c.kind); h.combine(c.text); h.combine(c.title); h.combine(c.cover.isEmpty); h.combine(Int(w)); h.combine(face)
            let key = h.finalize()
            if let hit = cache[key] { return hit }
            let value = measure(c, w, face)
            if cache.count > 20_000 { cache.removeAll() }
            cache[key] = value
            return value
        }
    }
    private static func measure(_ c: Card, _ w: CGFloat, _ face: NoteFace) -> CGFloat {
        switch c.kind {
        case .quote, .highlight:
            return 40 + 30 + text(c.text, NoteFace.serif.ns(QuoteArt.fontSize(c.text)), w - 40, 3.5) + 6
        case .article:
            let title = min(text(c.name, NoteFace.serif.ns(headline, .semibold), w - pad * 2, 1.5), 5 * 25)
            let intro = c.cover.isEmpty && !c.lead.isEmpty ? min(text(c.lead, NoteFace.serif.ns(lead), w - pad * 2, 2.5), 5 * 19) + 9 : 0
            return (c.cover.isEmpty ? masthead + 12 : articleArt(w) + 15) + title + intro + 9 + 15 + 18
        case .post:
            let body = min(text(c.text.isEmpty ? c.name : c.text, .systemFont(ofSize: 14.5), w - pad * 2, 3), 14 * 21.5)
            return pad * 2 + 46 + body + (c.cover.isEmpty ? 2 : articleArt(w) + 14)
        default:
            var total: CGFloat = 0
            let lines = NoteLine.parse(c.text, limit: 26), voice = NoteLine.voice(lines), full = w - pad * 2
            for l in lines {
                let width = full - CGFloat(l.depth) * 14
                switch l.form {
                case .heading(let n): total += text(l.text.stripped, face.ns([21, 17, 15][n - 1], .semibold), width, 0) + 2
                case .text: total += text(l.text.stripped, face.ns(voice), width, 3)
                case .bullet: total += text(l.text.stripped, face.ns(14), width - 13, 0)
                case .number: total += text(l.text.stripped, face.ns(14), width - 22, 0)
                case .task: total += max(17, text(l.text.stripped, face.ns(14), width - 24, 0))
                case .quote: total += text(l.text.stripped, face.ns(14), width - 12, 0)
                case .code: total += 15
                case .rule: total += 9
                case .image: total += 120
                case .cells: total += 18
                case .blank: total += 3
                }
                total += 5
                if total > noteCap { break }
            }
            return min(noteCap, max(voice > 14 ? 88 : 64, total - 5 + pad * 2 + 2))
        }
    }
    private static func text(_ s: String, _ font: NSFont, _ w: CGFloat, _ spacing: CGFloat) -> CGFloat {
        let p = NSMutableParagraphStyle(); p.lineSpacing = spacing
        // Un point de marge : SwiftUI coupe parfois un mot plus tôt que TextKit.
        return ceil((s as NSString).boundingRect(with: CGSize(width: w - 1.5, height: 4000), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font, .paragraphStyle: p]).height)
    }

    /// Légende sous la carte, absente quand le titre est déjà dans l'image.
    static func caption(_ c: Card, minimal: Bool) -> String? {
        switch c.kind {
        case .article, .post, .repo, .recipe, .audio, .document: return nil
        case .note, .code: return c.title.clean.isEmpty ? nil : c.title.clean
        case .quote: return c.author.isEmpty ? nil : c.author
        case .highlight: return c.title.clean.isEmpty ? c.author.nilIfEmpty : c.title.clean
        case .image, .screenshot: return minimal ? nil : c.title.clean.nilIfEmpty
        default: return minimal && c.kind.speaksForItself ? nil : c.name
        }
    }
}
extension String { var nilIfEmpty: String? { isEmpty ? nil : self } }
