import AppKit
import CoreText

/// Coupe un paragraphe en lignes comme un typographe : en regardant tout le paragraphe, pas une ligne après l'autre (Knuth et Plass).
enum Breaker {
    struct Line { var from: Int, to: Int, hyphen: Bool, gap: CGFloat, width: CGFloat }
    private struct Spot { var end: Int, next: Int, extra: CGFloat, cost: CGFloat, hyphen: Bool, forced: Bool }
    private struct Node { var spot: Int, line: Int, from: Int, total: CGFloat, back: Int, hyphen: Bool, fit: Int }

    /// La position de chaque signe, mesurée une fois sur le paragraphe entier.
    static func rule(_ s: NSAttributedString) -> [CGFloat] {
        let line = CTLineCreateWithAttributedString(s), n = s.length; var adv = [CGFloat](repeating: 0, count: n + 1)
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let c = CTRunGetGlyphCount(run); var idx = [CFIndex](repeating: 0, count: c), a = [CGSize](repeating: .zero, count: c)
            CTRunGetStringIndices(run, CFRange(location: 0, length: 0), &idx); CTRunGetAdvances(run, CFRange(location: 0, length: 0), &a)
            let range = CTRunGetStringRange(run), stop = range.location + range.length
            for k in 0..<c {
                // Une ligature partage sa largeur entre ses lettres.
                let until = k + 1 < c && idx[k + 1] > idx[k] ? idx[k + 1] : k + 1 == c ? stop : idx[k] + 1, span = max(1, until - idx[k])
                for j in 0..<span where idx[k] + j < n { adv[idx[k] + j] += a[k].width / CGFloat(span) }
            }
        }
        var sum: CGFloat = 0; return adv.map { let v = sum; sum += $0; return v }
    }
    private static func overhang(_ c: unichar) -> CGFloat { switch c { case 45, 0x2010: 0.55; case 46, 44: 0.6; case 0x2019: 0.4; default: 0 } }

    static func lines(_ s: NSAttributedString, width: (Int) -> CGFloat, ragged: Bool, locale: CFLocale?, em: CGFloat) -> [Line] {
        let ns = s.string as NSString, n = ns.length; guard n > 0 else { return [] }
        let x = rule(s), dash = CTLineGetTypographicBounds(CTLineCreateWithAttributedString(NSAttributedString(string: "-", attributes: s.attributes(at: n - 1, effectiveRange: nil))), nil, nil, nil)
        var blanks = [Int](repeating: 0, count: n + 1); for i in 0..<n { blanks[i + 1] = blanks[i] + (ns.character(at: i) == 32 ? 1 : 0) }
        var blank: CGFloat = 0; for i in 0..<n where ns.character(at: i) == 32 { blank = max(blank, x[i + 1] - x[i]) }; if blank == 0 { blank = em * 0.25 }
        func spots(_ cut: Bool) -> [Spot] {
            var out: [Spot] = []
            func letter(_ i: Int) -> Bool { i >= 0 && i < n && Unicode.Scalar(ns.character(at: i)).map { $0.properties.isAlphabetic } == true }
            var i = 0
            while i < n {
                let c = ns.character(at: i)
                if c == 0x2028 { out.append(Spot(end: i, next: i + 1, extra: 0, cost: 0, hyphen: false, forced: true)) }
                else if c == 32 { if i > 0 { out.append(Spot(end: i, next: i + 1, extra: 0, cost: 0, hyphen: false, forced: false)) } }
                else if c == 45 || c == 0x2013 || c == 0x2014 || c == 47, letter(i - 1) || c != 45, letter(i + 1), i > 0 { out.append(Spot(end: i + 1, next: i + 1, extra: 0, cost: 60, hyphen: true, forced: false)) }
                else if cut, let l = locale, letter(i), !letter(i - 1) {
                    var j = i; while letter(j) { j += 1 }
                    let w = ns.substring(with: NSRange(location: i, length: j - i))
                    if j - i >= 5, w.first?.isUppercase == false {
                        var at = CFStringGetHyphenationLocationBeforeIndex(w as CFString, j - i - 2, CFRange(location: 0, length: j - i), 0, l, nil), some: [Int] = []
                        while at != kCFNotFound, at >= 2 { if j - i - at >= 3 { some.append(at) }; at = CFStringGetHyphenationLocationBeforeIndex(w as CFString, at, CFRange(location: 0, length: j - i), 0, l, nil) }
                        for a in some.reversed() { out.append(Spot(end: i + a, next: i + a, extra: dash, cost: a == 2 ? 110 : 65, hyphen: true, forced: false)) }
                    }
                    i = j; continue
                }
                i += 1
            }
            out.append(Spot(end: n, next: n, extra: 0, cost: 0, hyphen: false, forced: true)); return out
        }
        func attempt(_ list: [Spot], _ tolerance: CGFloat, _ last: Bool) -> [Line]? {
            var nodes = [Node(spot: -1, line: 0, from: 0, total: 0, back: -1, hyphen: false, fit: 1)], active = [0]
            for (b, p) in list.enumerated() {
                var best: [Int: Node] = [:], keep: [Int] = [], spare: Node?
                let end = p.end == n
                for a in active {
                    let q = nodes[a]; guard p.end > q.from || p.forced else { keep.append(a); continue }
                    let w = width(q.line), hang = p.end > 0 && !ragged ? (p.extra > 0 ? dash * 0.55 : overhang(ns.character(at: p.end - 1)) * (x[p.end] - x[p.end - 1])) : 0
                    let real = x[p.end] - x[q.from] + p.extra - hang, gaps = CGFloat(blanks[p.end] - blanks[q.from]), room = w - real
                    var r: CGFloat
                    if ragged { r = room < -0.01 ? -9 : p.forced ? 0 : room / (em * 4) }
                    else if p.forced, room >= 0 { r = 0 }
                    else if room >= 0 { r = gaps > 0 ? room / (gaps * blank * 0.5) : room < 0.5 ? 0 : 50 }
                    else { r = gaps > 0 ? room / (gaps * blank * 0.22) : -9 }
                    let bad = 100 * pow(abs(r), 3), fit = r < -0.5 ? 0 : r < 0.5 ? 1 : r < 1.2 ? 2 : 3
                    var cost = pow(10 + bad + p.cost, 2)
                    if p.hyphen, q.hyphen { cost += 9000 }; if end, q.hyphen { cost += 6000 }; if abs(fit - q.fit) > 1 { cost += 4000 }
                    // Une dernière ligne trop courte fait un trou.
                    if end, q.line > 0, x[p.end] - x[q.from] < em * 2.4 { cost += 20000 }
                    let made = Node(spot: b, line: q.line + 1, from: p.next, total: q.total + cost, back: a, hyphen: p.hyphen, fit: fit)
                    if r < -1 { if last, spare == nil || made.total < spare!.total { spare = made }; continue }
                    if !p.forced { keep.append(a) }
                    if r <= tolerance || p.forced || last && r > tolerance && false { if best[made.line].map({ made.total < $0.total }) ?? true { best[made.line] = made } }
                    else if last { var m = made; m.total += 1e9; if spare == nil || m.total < spare!.total { spare = m } }
                }
                active = keep
                if best.isEmpty, active.isEmpty { guard last, let s = spare else { return nil }; best[s.line] = s }
                for m in best.values { nodes.append(m); active.append(nodes.count - 1) }
            }
            guard let e = active.filter({ nodes[$0].spot == list.count - 1 }).min(by: { nodes[$0].total < nodes[$1].total }) else { return nil }
            var out: [Line] = [], at = e
            while nodes[at].back >= 0 {
                let m = nodes[at], q = nodes[m.back], p = list[m.spot]
                let w = width(q.line), hang = p.end > 0 && !ragged ? (p.extra > 0 ? dash * 0.55 : overhang(ns.character(at: p.end - 1)) * (x[p.end] - x[p.end - 1])) : 0
                let real = x[p.end] - x[q.from] + p.extra - hang, gaps = CGFloat(blanks[p.end] - blanks[q.from]), room = w - real
                out.append(Line(from: q.from, to: p.end, hyphen: p.extra > 0, gap: ragged || gaps == 0 || p.forced && room > 0 ? 0 : max(room / gaps, -blank * 0.3), width: real)); at = m.back
            }
            return out.reversed()
        }
        let plain = spots(false)
        if ragged { return attempt(plain, 6, false) ?? attempt(plain, 60, true) ?? [] }
        if let r = attempt(plain, 1.3, false) { return r }
        let cut = locale == nil ? plain : spots(true)
        return attempt(cut, 1.8, false) ?? attempt(cut, 4, false) ?? attempt(cut, 9, true) ?? []
    }
}

/// Compose les pages : justification, césures, notes, lettrines, titres courants, folios, table.
final class Setter {
    enum Ink { case line(CTLine, CGFloat, CGFloat), rule(CGRect, CGFloat), image(CGImage, CGRect), dots(CGFloat, CGFloat, CGFloat) }
    struct Link { var rect: CGRect, to: String }
    /// Une tranche horizontale de la page. `stay` la tient à la suivante, `soft` disparaît en haut de page.
    struct Row { var h: CGFloat, ink: [Ink] = [], links: [Link] = [], notes: [Int] = [], stay = false, soft = false, anchors: [String] = [] }
    struct Page { var ink: [Ink] = [], links: [Link] = [], number = 0, folio = "", leaf = "", opening = false, blank = false, bare = false, anchors: [(id: String, y: CGFloat)] = [] }
    struct Entry { var id: String, title: String, number: String, page: Int, part: Bool, after = false, depth = 1, folio = "" }

    let v: Edition, opus: Opus, shape: Manuscript.Shape, size: CGFloat, lead: CGFloat, w: CGFloat, h: CGFloat, inner: CGFloat, outer: CGFloat, top: CGFloat, full: CGFloat, depth: CGFloat
    /// La largeur d'une ligne : celle de la page, ou d'une colonne.
    private(set) var measure: CGFloat
    let locale: CFLocale?, abroad: CFLocale?
    private(set) var pages: [Page] = [], entries: [Entry] = []
    private static let black = CGColor(gray: 0, alpha: 1), grey = CGColor(gray: 0.35, alpha: 1)
    private static let href = NSAttributedString.Key("mind.href"), call = NSAttributedString.Key("mind.note"), struck = NSAttributedString.Key("mind.struck")
    private var form: Form { v.book.form }
    private var gutter: CGFloat { size * 2 }

    init(_ v: Edition) {
        self.v = v; opus = Opus(v); shape = v.book.shape
        let t = Manuscript.Shape.trims.first { $0.id == v.book.shape.trim } ?? Manuscript.Shape.trims[1], mm = 72 / 25.4
        w = t.w * mm; h = t.h * mm; size = shape.size; let step = (size * shape.lead * 4).rounded() / 4; lead = step
        if shape.margin > 0 {
            // Des marges imposées se respectent au millimètre ; la reliure prend sa part du côté du dos.
            inner = (shape.margin + shape.bind) * mm; outer = shape.margin * mm; full = w - inner - outer; top = shape.margin * mm
            depth = ((h - 2 * shape.margin * mm) / step).rounded(.down) * step
        } else {
            // Une ligne se lit bien entre cinquante et soixante-dix signes : les marges s'ouvrent sur les grands formats.
            let ideal = size * 29.5; var text = w * (w > 380 ? 0.72 : 0.755); text = min(text, w > 500 ? max(ideal, w * 0.6) : max(ideal, w * 0.68)); full = text
            inner = shape.duplex ? (w - text) * 0.47 : (w - text) / 2; outer = w - text - inner
            let head = h * 0.105 + (shape.heads ? step * 0.3 : 0), foot = h * 0.125
            depth = ((h - head - foot) / step).rounded(.down) * step; top = head
        }
        measure = full
        func tongue(_ code: String) -> CFLocale? { let l = CFLocaleCreate(nil, CFLocaleIdentifier(rawValue: code as CFString)); return v.book.shape.hyphens && CFStringIsHyphenationAvailableForLocale(l) ? l : nil }
        locale = tongue(v.book.language); abroad = tongue(v.french ? "en" : "fr")
    }
    /// La marge de gauche d'une page.
    private func left(_ number: Int) -> CGFloat { !shape.duplex || number % 2 == 1 ? inner : outer }

    // MARK: Caractères

    private func font(_ size: CGFloat, bold: Bool = false, italic: Bool = false, family: String? = nil) -> CTFont {
        let name = family ?? shape.font, key = "\(name)|\(size)|\(bold)|\(italic)"
        lock.lock(); defer { lock.unlock() }
        if let f = fonts[key] { return f }
        var f = CTFontCreateWithName((family ?? shape.font) as CFString, size, nil)
        let d = CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: name] as CFDictionary); f = CTFontCreateWithFontDescriptor(d, size, nil)
        var t: CTFontSymbolicTraits = []; if bold { t.insert(.boldTrait) }; if italic { t.insert(.italicTrait) }
        if !t.isEmpty { f = CTFontCreateCopyWithSymbolicTraits(f, size, nil, t, [.boldTrait, .italicTrait]) ?? CTFontCreateCopyWithSymbolicTraits(f, size, nil, italic ? .italicTrait : .boldTrait, [.boldTrait, .italicTrait]) ?? f }
        fonts[key] = f; return f
    }
    private var fonts: [String: CTFont] = [:], lock = NSLock()
    private func text(_ s: String, _ f: CTFont, _ color: CGColor = Setter.black, track: CGFloat = 0) -> NSMutableAttributedString {
        var a: [NSAttributedString.Key: Any] = [.init(kCTFontAttributeName as String): f, .init(kCTForegroundColorAttributeName as String): color, .init(kCTLigatureAttributeName as String): track > 0 ? 0 : 1]
        if track != 0 { a[.init(kCTKernAttributeName as String)] = track }
        let out = NSMutableAttributedString(string: s, attributes: a)
        // Certains caractères n'ont pas d'espace insécable ou fine : celle d'un autre, à la bonne chasse, évite un trou dans la ligne.
        for (i, u) in s.utf16.enumerated() where u == 0xA0 || u == 0x202F || u == 0x2002 || u == 0x2003 { var c = u, g: CGGlyph = 0; if !CTFontGetGlyphsForCharacters(f, &c, &g, 1) || u == 0xA0 && g != 0 && CTFontGetAdvancesForGlyphs(f, .horizontal, &g, nil, 1) > Double(CTFontGetSize(f)) * 0.36 { out.addAttribute(.init(kCTFontAttributeName as String), value: font(CTFontGetSize(f), family: "Times New Roman"), range: NSRange(location: i, length: 1)) } }
        return out
    }
    /// Des petites capitales : des capitales réduites, un peu espacées.
    private func caps(_ s: String, _ size: CGFloat, color: CGColor = Setter.black, family: String? = nil, bold: Bool = false) -> NSMutableAttributedString { text(s.uppercased(with: Locale(identifier: v.book.language)), font(size, bold: bold, family: family), color, track: size * 0.13) }
    private struct Notes { var list: [NSAttributedString] = [] }
    private func rich(_ runs: [Prose.Run], _ size: CGFloat, italic: Bool = false, bold: Bool = false, family: String? = nil, notes: inout Notes) -> NSMutableAttributedString {
        let out = NSMutableAttributedString()
        for r in runs {
            if let n = r.note {
                var none = Notes(); let i = r.index > 0 ? r.index : notes.list.count + 1
                let body = text("\(i).\u{00A0}", font(size * 0.8)); body.append(rich(n, size * 0.8, notes: &none)); notes.list.append(body)
                let c = text("\(i)", font(size * 0.64)); c.addAttributes([.init(kCTBaselineOffsetAttributeName as String): size * 0.36, Self.call: notes.list.count - 1], range: NSRange(location: 0, length: c.length)); out.append(c); continue
            }
            let z = r.sup || r.sub ? size * 0.66 : size, f = r.code ? font(z * 0.84, family: "Menlo") : font(z, bold: bold || r.bold, italic: italic != r.italic, family: family)
            // Les guillemets français se tiennent à une espace fine de leur texte.
            let t = text(r.text.replacingOccurrences(of: "«\u{00A0}", with: "«\u{202F}").replacingOccurrences(of: "\u{00A0}»", with: "\u{202F}»"), f); let all = NSRange(location: 0, length: t.length)
            if r.sup || r.sub { t.addAttribute(.init(kCTBaselineOffsetAttributeName as String), value: r.sup ? size * 0.34 : -size * 0.14, range: all) }
            if !r.href.isEmpty { t.addAttribute(Self.href, value: r.href, range: all) }; if r.strike { t.addAttribute(Self.struck, value: true, range: all) }
            out.append(t)
        }
        return out
    }

    // MARK: Paragraphes

    /// Pose une ligne : ses blancs s'ouvrent ou se serrent pour tomber juste.
    private func pose(_ s: NSAttributedString, _ l: Breaker.Line, x: CGFloat, base: CGFloat, into r: inout Row) {
        let part = NSMutableAttributedString(attributedString: s.attributedSubstring(from: NSRange(location: l.from, length: l.to - l.from)))
        if l.hyphen, part.length > 0 { part.append(NSAttributedString(string: "-", attributes: part.attributes(at: part.length - 1, effectiveRange: nil).filter { $0.key != Self.call })) }
        if l.gap != 0 { let ns = part.string as NSString; for i in 0..<ns.length where ns.character(at: i) == 32 { let had = part.attribute(.init(kCTKernAttributeName as String), at: i, effectiveRange: nil) as? CGFloat ?? 0; part.addAttribute(.init(kCTKernAttributeName as String), value: had + l.gap, range: NSRange(location: i, length: 1)) } }
        let line = CTLineCreateWithAttributedString(part); r.ink.append(.line(line, x, base))
        part.enumerateAttributes(in: NSRange(location: 0, length: part.length)) { a, q, _ in
            guard a[Self.href] != nil || a[Self.call] != nil || a[Self.struck] != nil else { return }
            let from = CTLineGetOffsetForStringIndex(line, q.location, nil), to = CTLineGetOffsetForStringIndex(line, NSMaxRange(q), nil)
            if let u = a[Self.href] as? String { r.links.append(Link(rect: CGRect(x: x + from, y: base - size * 0.8, width: to - from, height: size * 1.05), to: u)) }
            if let n = a[Self.call] as? Int { r.notes.append(n) }
            if a[Self.struck] != nil { r.ink.append(.rule(CGRect(x: x + from, y: base - size * 0.26, width: to - from, height: 0.5), 0)) }
        }
    }
    enum Side { case justified, left, centre, right }
    private func set(_ s: NSAttributedString, side: Side = .justified, x: CGFloat = 0, width: CGFloat? = nil, indent: CGFloat = 0, step: CGFloat? = nil, orphans: Bool = true, balance: Bool = false, cap: (lines: Int, w: CGFloat)? = nil, em: CGFloat? = nil, hang: CGFloat = 0, foreign: Bool = false) -> [Row] {
        let full = width ?? measure, step = step ?? lead, free = shape.ragged || side != .justified, body = NSMutableAttributedString(attributedString: s)
        while body.length > 0, body.string.last == " " { body.deleteCharacters(in: NSRange(location: body.length - 1, length: 1)) }
        func shift(_ i: Int) -> CGFloat { (cap.map { i < $0.lines ? $0.w : 0 } ?? 0) + (i == 0 ? indent : hang) }
        var lines = Breaker.lines(body, width: { full - shift($0) }, ragged: free, locale: free ? nil : foreign ? abroad : locale, em: em ?? size)
        // Un titre sur plusieurs lignes se partage également.
        if balance, lines.count > 1, lines.count < 5 {
            var low = full * 0.3, high = full
            for _ in 0..<9 { let mid = (low + high) / 2, got = Breaker.lines(body, width: { _ in mid }, ragged: true, locale: nil, em: em ?? size); if got.count <= lines.count, !got.contains(where: { $0.width > mid + 0.5 }) { high = mid; lines = got } else { low = mid } }
        }
        return lines.enumerated().map { i, l in
            var r = Row(h: step), at = x + shift(i)
            if side == .centre { at = x + (full - l.width) / 2 } else if side == .right { at = x + full - l.width }
            pose(body, l, x: at, base: step * 0.5 + (em ?? size) * 0.34, into: &r)
            if orphans, lines.count > 1 { r.stay = i == 0 || i == lines.count - 2 }
            return r
        }
    }
    private func space(_ n: CGFloat, soft: Bool = true, stay: Bool = false) -> Row { Row(h: lead * n, stay: stay, soft: soft) }

    // MARK: Un morceau de l'ouvrage

    private struct Slice { var leaf: Manuscript.Leaf, rows: [Row], notes: [[Row]] }
    private var modern: Bool { shape.style == "moderne" || shape.style == "rapport" }
    private var strict: Bool { ["academique", "revue", "rapport"].contains(shape.style) }
    private var aside: Bool { modern || strict || shape.style == "essai" }
    private var sans: String? { modern ? "Avenir Next" : nil }

    /// L'ouverture : le numéro, le titre, et le blanc qui les entoure.
    private func opening(_ c: Opus.Chunk) -> [Row] {
        let l = c.leaf; guard l.role.titled else { return [] }
        let counts = [.chapter, .appendix].contains(l.role) && shape.numbered, n = Int(c.number), words = c.title, silent = c.plain.isEmpty, own = !l.title.clean.isEmpty
        // « Annexe A » sans autre titre ne se dit pas deux fois.
        let label = counts && (l.role == .chapter || own) ? c.label : ""
        var head: [Row] = [], used: CGFloat = 0, none = Notes()
        func add(_ r: [Row]) { head += r.map { var r = $0; r.stay = true; r.soft = false; return r } }
        func gap(_ k: CGFloat) { add([space(k, soft: false, stay: true)]) }
        func huge(_ s: String) { let f = font(size * 5.2, family: "Avenir Next"), d = CTFontCreateCopyWithAttributes(f, size * 5.2, nil, CTFontDescriptorCreateWithNameAndSize("AvenirNext-UltraLight" as CFString, size * 5.2)); add([{ var r = Row(h: lead * 4); r.ink = [.line(CTLineCreateWithAttributedString(text(s, d)), -size * 0.3, lead * 3.6)]; return r }()]) }
        switch shape.style {
        case "moderne":
            gap(1); if !label.isEmpty { huge(c.number) }
            if !silent { add(set(rich(words, size * 1.75, bold: true, family: "Avenir Next", notes: &none), side: .left, step: lead * 1.5, balance: true, em: size * 1.75)) }
        case "essai":
            gap(2); if !label.isEmpty { add(set(caps(label, size * 0.76, color: Self.grey), side: .left)); gap(0.5) }
            if !silent { add(set(rich(words, size * 1.95, bold: true, notes: &none), side: .left, step: lead * 1.75, balance: true, em: size * 1.95)); add([{ var r = Row(h: lead); r.ink = [.rule(CGRect(x: 0, y: lead * 0.6, width: size * 4, height: 0.8), 0)]; return r }()]) }
        case "litteraire":
            gap(4); if !label.isEmpty { add(set(text(c.number, font(size * 1.5)), side: .centre, step: lead * 1.5, em: size * 1.5)) }
            if !silent { if !label.isEmpty { gap(0.5) }; add(set(rich(words, size * 1.5, italic: true, notes: &none), side: .centre, step: lead * 1.5, balance: true, em: size * 1.5)) }
        case "poesie":
            gap(2); if !silent { add(set(rich(words, size * 1.35, italic: true, notes: &none), side: .left, step: lead * 1.5, em: size * 1.35)) }
        case "academique":
            if !label.isEmpty { add(set(text(label, font(size * 1.1), Self.grey), side: .left)); if !silent { gap(0.25) } }
            if !silent { add(set(rich(words, size * 1.6, bold: true, notes: &none), side: .left, step: size * 1.6 * 1.28, balance: false, em: size * 1.6)) }
            let sum = head.reduce(0) { $0 + $1.h } / lead; gap(max(1, (sum + 1.2).rounded(.up) - sum)); return head
        case "rapport":
            let big = shape.flow ? 1.4 : 1.9, mark = label.isEmpty ? "" : l.role == .appendix ? label + (v.french ? "\u{A0}: " : ": ") : c.number + "\u{2003}"
            if !silent || !mark.isEmpty { add(set(rich([Prose.Run(text: silent ? label : mark)].filter { !$0.text.isEmpty } + words, size * big, bold: true, family: "Avenir Next", notes: &none), side: .left, step: size * big * 1.25, em: size * big)) }
            let sum = head.reduce(0) { $0 + $1.h } / lead; gap(max(1, (sum + 1).rounded(.up) - sum)); return head
        case "revue":
            // Une section de revue suit la précédente : son titre tient sur sa ligne.
            let mark = label.isEmpty ? "" : l.role == .appendix ? label + (v.french ? "\u{A0}: " : ": ") : c.number + ".\u{2002}"
            if !silent || !mark.isEmpty { add([space(0.75, soft: true, stay: true)].map { var r = $0; r.soft = true; return r }); head[0].soft = true; add(set(rich([Prose.Run(text: silent ? label : mark)].filter { !$0.text.isEmpty } + words, size * 1.15, bold: true, notes: &none), side: .left, em: size * 1.15)); gap(0.25) }
            return head
        default:
            gap(3); if !label.isEmpty { add(set(caps(l.role == .chapter ? "\(form.unit(v.french)) " + (n == 1 && v.french && form.unit() == "Chapitre" ? "premier" : Manuscript.roman(n ?? 1)) : label, size * 0.82, color: Self.grey), side: .centre)); if !silent { gap(1) } }
            if !silent { add(set(rich(words, size * 1.85, notes: &none), side: .centre, step: lead * 1.75, balance: true, em: size * 1.85)) }
        }
        guard !head.isEmpty, !label.isEmpty || !silent else { return [space(shape.style == "poesie" ? 2 : 5, soft: false, stay: true)] }
        used = head.reduce(0) { $0 + $1.h } / lead
        // Le texte commence toujours sur la même ligne de la grille, d'un chapitre à l'autre.
        let rest = max(shape.style == "poesie" ? 1 : 2, (shape.style == "poesie" ? 5 : 9) - used); add([space(used + rest - (used + rest).rounded(.up) + rest, soft: false, stay: true)])
        let sum = head.reduce(0) { $0 + $1.h } / lead, up = sum.rounded(.up) - sum; if up > 0.01 { add([space(up, soft: false, stay: true)]) }
        return head
    }
    /// Un intertitre : son poids dit son rang.
    private func title(_ n: Int, _ r: [Prose.Run], _ notes: inout Notes) -> [Row] {
        if strict {
            let big: CGFloat = shape.style == "revue" ? (n <= 2 ? 1.02 : 1) : n <= 1 ? 1.35 : n == 2 ? shape.flow ? 1.15 : 1.22 : n == 3 ? 1.08 : 1, s = rich(r, size * big, italic: n > 3 && !modern || shape.style == "revue" && n == 3, bold: n <= 4, family: sans, notes: &notes)
            return [space(n <= 2 ? 0.5 : 0.25, soft: false, stay: true)] + set(s, side: .left, em: size * big) + [space(n <= 2 ? 0.5 : 0.25, soft: false, stay: true)]
        }
        let big = n <= 1 ? 1.3 : n == 2 ? 1.12 : 1.0, s = rich(r, size * big, italic: n > 2 && !modern, bold: n <= 2 || modern, notes: &notes)
        return [space(0.5, soft: false, stay: true)] + set(s, side: aside ? .left : n <= 2 ? .centre : .left, em: size * big) + [space(0.5, soft: false, stay: true)]
    }
    private func slice(_ c: Opus.Chunk) -> Slice {
        let l = c.leaf, foreign = !c.language.isEmpty
        var rows = l.role == .part ? [] : opening(c), notes = Notes(), first = true, plain = true, marks: [String] = []
        let quiet = l.role == .dedication || l.role == .epigraph || l.role == .part, poem = shape.style == "poesie" || quiet
        for p in c.pieces {
            let from = rows.count
            switch p {
            case .anchor(let id): marks.append(id); continue
            case .gap: rows.append(space(1))
            case .heading(let n, let r):
                if !rows.isEmpty { rows.append(space(shape.style == "revue" ? 0.5 : 1)) }
                rows += title(n, r, &notes).map { var r = $0; r.stay = true; return r }; plain = true
            case .paragraph(let r):
                let s = rich(r, size, italic: quiet, notes: &notes); guard s.length > 0 else { continue }
                if quiet { let sign = l.role == .epigraph && s.string.hasPrefix("—"); rows += set(sign ? rich(r, size * 0.9, notes: &notes) : s, side: l.role == .part ? .centre : .right, x: measure * 0.3, width: measure * 0.7, orphans: false); break }
                if shape.airy, !first, !plain { rows.append(space(strict ? 0.5 : 1)) }
                if first, shape.drop, !poem, !c.made, let c = lettrine(s) { rows += c } else { rows += set(s, indent: poem || plain || shape.airy ? 0 : size * 1.35, foreign: foreign) }
                plain = false
            case .entry(let r):
                // Une référence, un terme : la première ligne dépasse, les autres se retirent.
                let k = [.glossary, .abbreviations].contains(l.role) ? size * 1.6 : size * 1.9, tight = (lead * (lead > size * 1.45 ? 0.8 : 1) * 4).rounded() / 4
                rows += set(rich(r, size, notes: &notes), side: shape.ragged || r.contains { !$0.href.isEmpty } ? .left : .justified, step: tight, hang: k, foreign: foreign); rows.append(space(0.3)); plain = true
            case .quote(let list):
                let long = strict ? 0.92 : 0.95
                rows.append(space(0.5, soft: false)); for q in list { rows += set(rich(q, size * long, notes: &notes), x: size * 1.6, width: measure - size * 3.2, step: strict && lead > size * 1.45 ? (lead * 0.78 * 4).rounded() / 4 : nil, em: size * long, foreign: foreign) }; rows.append(space(0.5, soft: false)); plain = true
            case .list(let items):
                rows.append(space(0.5, soft: false))
                for i in items {
                    let sign: String = { switch i.mark { case .bullet: i.depth % 2 == 0 ? "•" : "–"; case .number(let n): "\(n)."; case .task(let d): d ? "✓" : "○" } }()
                    let x = size * (1.7 + CGFloat(i.depth) * 1.5); var r = set(rich(i.runs, size, notes: &notes), x: x, width: measure - x, foreign: foreign)
                    if !r.isEmpty { let m = CTLineCreateWithAttributedString(text(sign, font(size))), mw = CTLineGetTypographicBounds(m, nil, nil, nil); r[0].ink.insert(.line(m, x - size * 0.55 - mw, lead * 0.5 + size * 0.34), at: 0) }
                    rows += r
                }
                rows.append(space(0.5, soft: false)); plain = true
            case .code(let s):
                rows.append(space(0.5, soft: false))
                for t in s.components(separatedBy: "\n") { var r = Row(h: lead); let a = text(t.isEmpty ? " " : t, font(size * 0.78, family: "Menlo")), got = Breaker.lines(a, width: { _ in self.measure - self.size * 2 }, ragged: true, locale: nil, em: size); for (j, l) in (got.isEmpty ? [Breaker.Line(from: 0, to: a.length, hyphen: false, gap: 0, width: 0)] : got).enumerated() { if j > 0 { rows.append(r); r = Row(h: lead) }; pose(a, l, x: size * (j > 0 ? 2 : 1), base: lead * 0.5 + size * 0.3, into: &r) }; rows.append(r) }
                rows.append(space(0.5, soft: false)); plain = true
            case .rule:
                rows.append(space(1)); if !shape.ornament.isEmpty { var r = set(text(shape.ornament, font(size * (shape.ornament.count > 1 ? 0.8 : 1.15))), side: .centre); if !r.isEmpty { r[0].stay = false }; if let g = rows.last, g.soft { rows[rows.count - 1].stay = true }; rows += r; rows.append(space(1)) }; plain = true
            case .image(let f, let c):
                guard let src = CGImageSourceCreateWithURL(v.picture(f) as CFURL, nil), let i = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 2400] as CFDictionary) else { continue }
                let ratio = CGFloat(i.height) / CGFloat(i.width), note = c.isEmpty ? [] : set(rich(c, size * 0.84, italic: !strict, notes: &notes), side: .centre, x: size, width: measure - size * 2, step: small, em: size * 0.84)
                var iw = min(measure, CGFloat(i.width) * 0.6), ih = iw * ratio; let most = depth * 0.82 - CGFloat(note.count) * lead; if ih > most { ih = most; iw = ih / ratio }
                rows.append(space(0.5, soft: false)); var r = Row(h: ((ih + lead * 0.3) / lead).rounded(.up) * lead, stay: !note.isEmpty); r.ink = [.image(i, CGRect(x: (measure - iw) / 2, y: (r.h - ih) / 2, width: iw, height: ih))]; rows.append(r)
                rows += note.map { var n = $0; n.stay = true; return n }; if !note.isEmpty { rows[rows.count - 1].stay = false }; rows.append(space(0.5, soft: false)); plain = true
            case .caption(let r): rows.append(space(0.75, soft: false, stay: true)); rows += set(rich(r, size * 0.84, italic: !strict, notes: &notes), side: .centre, x: size, width: measure - size * 2, step: small, em: size * 0.84).map { var n = $0; n.stay = true; return n }; plain = true
            case .table(let t): rows += grid(t, &notes, named: { if case .rule? = rows.last?.ink.last { return false }; return rows.last?.stay == true && rows.last?.ink.isEmpty == false }()); plain = true
            }
            if !marks.isEmpty, rows.count > from { let k = rows[from...].firstIndex { !$0.ink.isEmpty } ?? from; rows[k].anchors += marks; marks = [] }
            first = false
        }
        // Ramène chaque bloc sur la grille : deux pages en vis-à-vis alignent leurs lignes.
        return Slice(leaf: l, rows: rows, notes: notes.list.map { set($0, step: small, em: size * 0.8, foreign: foreign) })
    }
    /// L'interligne des notes et des légendes.
    private var small: CGFloat { (min(lead * 0.8, size * 1.12) * 4).rounded() / 4 }
    /// Un tableau : chaque colonne prend la place que demande son texte, un filet sous l'en-tête, un autre pour finir.
    private func grid(_ t: [[[Prose.Run]]], _ notes: inout Notes, named: Bool) -> [Row] {
        let cols = max(1, t.map(\.count).max() ?? 1), pad = size * 0.8, cell = size * 0.88; var rows: [Row] = named ? [space(0.25, soft: false, stay: true)] : [space(1)], none = Notes()
        // La largeur voulue, et celle du plus long mot, sous laquelle rien ne tient.
        var want = [CGFloat](repeating: 0, count: cols), least = want, figures = [Bool](repeating: t.count > 1, count: cols)
        for (k, line) in t.enumerated() { for (j, c) in line.enumerated() {
            let a = rich(c, cell, bold: k == 0, notes: &none), s = a.string; want[j] = max(want[j], CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(a), nil, nil, nil)) + pad)
            let long = s.components(separatedBy: " ").max { $0.count < $1.count } ?? ""; least[j] = max(least[j], CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(text(long, font(cell, bold: k == 0))), nil, nil, nil)) + pad)
            if k > 0, !s.clean.isEmpty, s.clean.range(of: "^[-−+]?[0-9][0-9\\s\u{A0}\u{202F}.,]*\\s?[%€$°]?$", options: .regularExpression) == nil { figures[j] = false }
        } }
        let sum = want.reduce(0, +), room = measure - least.reduce(0, +), extra = zip(want, least).map { max(0, $0 - $1) }, more = extra.reduce(0, +)
        let wide: [CGFloat] = sum <= measure ? want.map { $0 + (measure - sum) / CGFloat(cols) } : room > 0 && more > 0 ? zip(least, extra).map { $0 + $1 / more * room } : [CGFloat](repeating: measure / CGFloat(cols), count: cols)
        rows.append({ var r = Row(h: lead * 0.2, stay: true); r.ink = [.rule(CGRect(x: 0, y: 0, width: measure, height: 0.7), 0)]; return r }())
        for (k, line) in t.enumerated() {
            var x: CGFloat = 0; let step = strict ? (cell * 1.25 * 4).rounded() / 4 : lead
            let cells = line.enumerated().map { j, c in defer { x += wide[j] }; return set(rich(c, cell, bold: k == 0, notes: &notes), side: figures[j] ? .right : .left, x: x, width: wide[j] - pad, step: step, orphans: false, em: cell) }, deep = cells.map(\.count).max() ?? 0; if deep == 0 { continue }
            var r = Row(h: step * CGFloat(deep) + (strict ? lead * 0.15 : 0), stay: k == 0 || k == t.count - 2)
            for c in cells { for (j, o) in c.enumerated() { let dy = CGFloat(j) * step; r.notes += o.notes; r.links += o.links.map { Link(rect: $0.rect.offsetBy(dx: 0, dy: dy), to: $0.to) }; r.ink += o.ink.map { switch $0 { case .line(let l, let x, let y): .line(l, x, y + dy); case .rule(let q, let g): .rule(q.offsetBy(dx: 0, dy: dy), g); default: $0 } } } }
            let last = k == t.count - 1; r.ink.append(.rule(CGRect(x: 0, y: r.h - 0.5, width: measure, height: k == 0 || last ? 0.7 : 0.3), k == 0 || last ? 0 : 0.6)); rows.append(r)
        }
        return rows + [space(1)]
    }
    /// La grande lettre qui ouvre un chapitre, sur trois lignes, son sommet aligné sur celui des capitales.
    private func lettrine(_ s: NSAttributedString) -> [Row]? {
        guard let c = s.string.first, c.isLetter, s.length > 1 else { return nil }
        let f = font(size), n = String(c).utf16.count, tall = lead * 2 + CTFontGetCapHeight(f), big = size * tall / max(1, CTFontGetCapHeight(f))
        let face = font(big), cap = CTLineCreateWithAttributedString(text(String(c).uppercased(), face)), box = CTLineGetBoundsWithOptions(cap, .useGlyphPathBounds)
        let rest = NSMutableAttributedString(attributedString: s.attributedSubstring(from: NSRange(location: n, length: s.length - n))), ns = rest.string as NSString
        // Le reste du premier mot suit en petites capitales.
        var k = 0; while k < ns.length, Unicode.Scalar(ns.character(at: k)).map({ $0.properties.isAlphabetic || $0 == "’" || $0 == "'" }) == true { k += 1 }
        if k > 0, k < 16 { rest.replaceCharacters(in: NSRange(location: 0, length: k), with: text(ns.substring(to: k).uppercased(with: Locale(identifier: v.book.language)), font(size * 0.84), track: size * 0.05)) }
        var rows = set(rest, cap: (3, box.maxX - box.minX + size * ("LAÀÂ".contains(Character(String(c).uppercased())) ? 0.12 : "PTFVWY".contains(Character(String(c).uppercased())) ? 0.2 : 0.32))); guard rows.count >= 3 else { return nil }
        rows[0].ink.insert(.line(cap, -box.minX, lead * 2.5 + size * 0.34), at: 0); rows[0].stay = true; rows[1].stay = true; return rows
    }

    // MARK: Pages

    /// `tall` : la hauteur offerte à chaque page, ou à chaque colonne.
    private func fill(_ s: Slice, opening: Bool, tall: ((Int) -> CGFloat)? = nil) -> [Page] {
        let bar = lead * 0.7; var out: [Page] = [], y: CGFloat = 0, page = Page(leaf: s.leaf.id, opening: opening), foot: [Row] = [], carry: [Row] = [], i = 0, empty = true
        var depth: CGFloat { tall?(out.count) ?? self.depth }
        func footed() -> CGFloat { foot.isEmpty ? 0 : bar + foot.reduce(0) { $0 + $1.h } }
        func shut() {
            if !foot.isEmpty {
                var at = depth - foot.reduce(0) { $0 + $1.h }; page.ink.append(.rule(CGRect(x: 0, y: at - bar * 0.5, width: measure * 0.18, height: 0.4), 0))
                for r in foot { put(r, at, &page); at += r.h }
            }
            out.append(page); page = Page(leaf: s.leaf.id); y = 0; foot = carry; carry = []; empty = true
        }
        func put(_ r: Row, _ y: CGFloat, _ p: inout Page) { Self.put(r, y, &p) }
        func deep(_ r: Row) -> CGFloat { r.notes.reduce(0) { $0 + (s.notes[safe: $1]?.reduce(0) { $0 + $1.h } ?? 0) } }
        while i < s.rows.count {
            if empty, s.rows[i].soft { if !s.rows[i].anchors.isEmpty, i + 1 < s.rows.count { page.anchors += s.rows[i].anchors.map { ($0, 0) } }; i += 1; continue }
            var j = i; while j < s.rows.count - 1, s.rows[j].stay { j += 1 }
            let group = Array(s.rows[i...j]), high = group.reduce(0) { $0 + $1.h }, extra = group.reduce(0) { $0 + deep($1) }, need = extra > 0 ? extra + (foot.isEmpty ? bar : 0) : 0
            if y + high + footed() + need <= depth + 0.5 || empty && high <= depth {
                for r in group {
                    put(r, y, &page); y += r.h
                    for n in r.notes { for q in s.notes[safe: n] ?? [] { if y + footed() + q.h + (foot.isEmpty ? bar : 0) <= depth + 0.5, carry.isEmpty { foot.append(q) } else { carry.append(q) } } }
                }
                empty = false; i = j + 1
            } else if empty {
                // Un bloc plus haut que la page se partage, ligne par ligne.
                for r in group { if y + r.h + footed() > depth + 0.5, !empty { shut() }; put(r, y, &page); y += r.h; empty = false; for n in r.notes { foot += s.notes[safe: n] ?? [] } }
                i = j + 1
            } else { shut() }
        }
        if !empty || out.isEmpty { shut() }
        while !foot.isEmpty { shut() }
        return out
    }
    private static func put(_ r: Row, _ y: CGFloat, _ p: inout Page, dx: CGFloat = 0) {
        for k in r.ink { switch k { case .line(let l, let x, let b): p.ink.append(.line(l, x + dx, y + b)); case .rule(let q, let g): p.ink.append(.rule(q.offsetBy(dx: dx, dy: y), g)); case .image(let m, let q): p.ink.append(.image(m, q.offsetBy(dx: dx, dy: y))); case .dots(let a, let b, let c): p.ink.append(.dots(a + dx, b + dx, y + c)) } }
        p.links += r.links.map { Link(rect: $0.rect.offsetBy(dx: dx, dy: y), to: $0.to) }; p.anchors += r.anchors.map { ($0, y) }
    }
    /// Une page posée à la main : titre, dédicace, partie.
    private func plate(_ id: String, _ rows: [Row], at y: CGFloat) -> Page { var p = Page(leaf: id); p.bare = true; var at = y; for r in rows { Self.put(r, at, &p); at += r.h }; return p }
    private func blank() -> Page { var p = Page(); p.blank = true; p.bare = true; return p }

    /// Les pages de titre d'un livre : faux-titre, titre, mentions.
    private func titles() -> [Page] {
        guard !form.scholarly else { return form == .paper ? [] : [front()] + (shape.duplex ? [blank()] : []) }
        var none = Notes(); let name = v.name, side: Side = aside ? .left : .centre
        let half = plate("", set(modern ? text(name, font(size * 1.1, bold: true, family: sans)) : caps(name, size * 0.95), side: side, orphans: false), at: lead * 7)
        let big = min(size * 3, max(size * 1.9, measure / CGFloat(max(6, name.split(separator: " ").map(\.count).max() ?? 6)) * 1.5))
        var rows = set(modern ? text(name, font(big, bold: true, family: sans)) : rich(Prose.runs(name), big, bold: shape.style == "essai", notes: &none), side: side, step: big * 1.16, orphans: false, balance: true, em: big)
        if !v.book.subtitle.clean.isEmpty { rows.append(space(0.7)); rows += set(rich(Prose.runs(v.book.subtitle.clean), size * 1.25, italic: !modern, notes: &none), side: side, step: lead * 1.2, orphans: false, em: size * 1.25) }
        var t = plate("", rows, at: depth * 0.3)
        if !v.author.clean.isEmpty { let a = plate("", set(modern ? text(v.author.clean, font(size * 1.1, family: sans)) : caps(v.author.clean, size * 1.02), side: side, orphans: false), at: lead * 2); t.ink += a.ink }
        let foot = [v.book.publisher.clean, v.book.year.clean].filter { !$0.isEmpty }
        if !foot.isEmpty { t.ink += plate("", foot.flatMap { set(modern ? text($0, font(size * 0.95, family: sans)) : text($0, font(size)), side: side, orphans: false) }, at: depth - lead * CGFloat(foot.count)).ink }
        let year = v.book.year.clean.isEmpty ? "\(Calendar.current.component(.year, from: Date()))" : v.book.year.clean
        let own = v.french ? "Tous droits réservés." : "All rights reserved."
        let legal = [v.author.clean.isEmpty ? "© \(year)" : "© \(v.author.clean), \(year)", v.book.rights.clean.isEmpty ? own : v.book.rights.clean, v.book.isbn.clean.isEmpty ? "" : "ISBN\u{00A0}: \(v.book.isbn.clean)", v.french ? "Composé en \(shape.font)." : "Set in \(shape.font)."].filter { !$0.isEmpty }
        let fine = legal.flatMap { set(rich(Prose.runs($0), size * 0.78, notes: &none), side: .left, width: measure * 0.8, step: lead * 0.85, orphans: false, em: size * 0.78) }
        return shape.duplex ? [half, blank(), t, plate("", fine, at: depth - fine.reduce(0) { $0 + $1.h })] : [t, plate("", fine, at: depth - fine.reduce(0) { $0 + $1.h })]
    }
    /// La page de titre d'un travail : établissement, diplôme, titre, auteur, direction, jury. Elle se resserre d'elle-même pour tenir.
    private func front() -> Page {
        var none = Notes(); let left = shape.style == "rapport", side: Side = left ? .left : .centre, base = min(12, size), step = (base * 1.35 * 4).rounded() / 4
        func line(_ s: String, _ z: CGFloat, bold: Bool = false, italic: Bool = false, _ c: CGColor = Setter.black) -> [Row] { set(rich(Prose.runs(s), z, italic: italic, bold: bold, family: sans, notes: &none).inked(c), side: side, step: max(step, z * 1.25), orphans: false, balance: !left, em: z) }
        func lay(_ k: CGFloat) -> [Row] {
            opus.frontispiece.flatMap { l -> [Row] in
                switch l {
                case .house(let s): return line(s, base * 1.25, bold: true)
                case .small(let s): return line(s, base * 0.95, Self.grey)
                case .mention(let s): return set(caps(s, base * 1.35, family: sans, bold: true), side: side, step: step * 1.4, orphans: false, em: base * 1.35)
                case .title(let s):
                    let z = min(base * 2.3, max(base * 1.6, base * 2.3 * (s.count > 110 ? 0.72 : s.count > 60 ? 0.85 : 1))), rows = line(s, z, bold: true)
                    // Le titre d'un mémoire se tient entre deux filets.
                    return left ? rows : [bar(), space2(0.4)] + rows + (v.book.subtitle.clean.isEmpty ? [space2(0.5), bar()] : [])
                case .subtitle(let s): return left ? line(s, base * 1.3, Self.grey) : [space2(0.2)] + line(s, base * 1.2, italic: true) + [space2(0.5), bar()]
                case .author(let s): return line(s, base * 1.3, bold: true)
                case .plain(let s): return line(s, base)
                case .heading(let s): return [space2(0.5)] + set(caps(s, base * 0.8, color: Self.grey, family: sans), side: side, step: step, orphans: false, em: base * 0.8)
                case .person(let a, let b): return line("**\(a)**" + (b.isEmpty ? "" : ", " + b), base)
                case .gap(let n): return [space2(n * k)]
                }
            }
        }
        func bar() -> Row { var r = Row(h: 1); r.ink = [.rule(CGRect(x: 0, y: 0, width: measure, height: 0.7), 0)]; return r }
        func space2(_ n: CGFloat) -> Row { Row(h: step * n) }
        // Les blancs s'ouvrent jusqu'à remplir la page, ou se ferment quand le jury est long.
        let tight = lay(0).reduce(0) { $0 + $1.h }, gaps = opus.frontispiece.reduce(0.0) { if case .gap(let n) = $1 { return $0 + n }; return $0 }, k = gaps > 0 ? max(0.4, min(4.5, (depth - tight - step) / (step * gaps))) : 1
        return plate("", lay(k), at: 0)
    }
    /// Le titre, les auteurs et l'affiliation d'un article, en tête de sa première page.
    private func masthead() -> [Row] {
        var none = Notes(); let side: Side = shape.columns > 1 || shape.style == "academique" ? .centre : .left
        func line(_ s: String, _ z: CGFloat, bold: Bool = false, italic: Bool = false, _ c: CGColor = Setter.black) -> [Row] { set(rich(Prose.runs(s), z, italic: italic, bold: bold, family: sans, notes: &none).inked(c), side: side, step: max(lead, z * 1.22), orphans: false, balance: side == .centre, em: z) }
        var rows: [Row] = []
        for l in opus.frontispiece { switch l {
            case .title(let s): rows += line(s, size * 1.85, bold: true); case .subtitle(let s): rows += line(s, size * 1.25, italic: true); case .author(let s): rows.append(space(0.5, soft: false)); rows += line(s, size * 1.1, bold: true)
            case .small(let s), .plain(let s): rows += line(s, size * 0.9, Self.grey); default: break } }
        return rows + [space(0.75, soft: false)]
    }

    /// Une table : des titres, des pointillés, des pages. `deepest` borne les niveaux montrés.
    private func table(_ name: String, _ list: [Entry], id: String) -> [Page] {
        var c = Opus.Chunk(leaf: Manuscript.Leaf(.foreword, name), title: [Prose.Run(text: name)]); c.leaf.id = id; c.made = true
        let wide = size * (list.contains { $0.depth == 1 && $0.number.count > 1 } ? 1.9 : 1.4), many = list.contains { $0.depth > 1 }, tight = strict || many ? (size * 1.42 * 4).rounded() / 4 : lead
        var rows = opening(c), none = Notes(); if !strict, let l = rows.last { rows[rows.count - 1] = { var r = l; r.h = max(0, r.h - lead * 3); return r }() }
        for e in list {
            if e.part || e.after && list.contains(where: \.part) && list.first(where: \.after)?.id == e.id { rows.append(space(1)) } else if many, e.depth == 1 { rows.append(space(0.35)) }
            // Le numéro tient sa colonne : un titre long revient à la ligne sous lui-même.
            let inset = e.depth > 1 ? wide * 0.9 + CGFloat(e.depth - 2) * size * 1.5 : 0, room = CTLineGetTypographicBounds(CTLineCreateWithAttributedString(text(e.number, font(size))), nil, nil, nil)
            let col = inset + (e.number.isEmpty ? 0 : max(e.depth == 1 ? wide : size * (1.3 + CGFloat(e.depth) * 0.55), room + size * 0.6)), z = e.depth > 1 ? size * 0.96 : size
            var r = set(e.part ? caps(e.title, size * 0.82) : rich(Prose.runs(e.title), z, bold: strict && e.depth == 1, notes: &none), side: .left, x: col, width: measure - size * 3 - col, step: tight, orphans: false); guard !r.isEmpty else { continue }
            let base = tight * 0.5 + size * 0.34
            if !e.number.isEmpty { r[0].ink.insert(.line(CTLineCreateWithAttributedString(text(e.number, font(z, bold: strict && e.depth == 1))), inset, base), at: 0) }
            let n = CTLineCreateWithAttributedString(text(e.folio.isEmpty ? "\(e.page)" : e.folio, font(z))), nw = CTLineGetTypographicBounds(n, nil, nil, nil)
            var last = r[r.count - 1]; var end: CGFloat = 0; if case .line(let t, let x, _)? = last.ink.last(where: { if case .line = $0 { return true }; return false }) { end = x + CTLineGetTypographicBounds(t, nil, nil, nil) }
            last.ink.append(.line(n, measure - nw, base)); if shape.style != "moderne" { last.ink.append(.dots(end + size * 0.6, measure - nw - size * 0.5, base)) }; r[r.count - 1] = last
            for k in r.indices { r[k].links = [Link(rect: CGRect(x: 0, y: 0, width: measure, height: r[k].h), to: "#" + e.id)]; r[k].stay = k < r.count - 1 || e.part }
            rows += r
        }
        return fill(Slice(leaf: c.leaf, rows: rows, notes: []), opening: true)
    }

    /// Compose l'ouvrage entier.
    func compose() {
        let live = opus.settled(), whole = full
        if shape.flow { run(live); return }
        var done = [Slice?](repeating: nil, count: live.count); let gate = NSLock()
        DispatchQueue.concurrentPerform(iterations: live.count) { i in let s = slice(live[i]); gate.lock(); done[i] = s; gate.unlock() }
        let slices = done.compactMap { $0 }, fr = v.french, door = form.scholarly ? 5 : 1
        struct Tables { var short: [Page] = [], long: [Page] = [], figures: [Page] = [], tables: [Page] = [] }
        func assemble(_ t: Tables) -> [Page] {
            var out = titles(), sung = false
            func right() { if shape.duplex, out.count % 2 == 1 { out.append(blank()) } }
            func lists() { guard !sung else { return }; sung = true; for p in [shape.toc == 1 ? t.long : t.short, t.figures, t.tables] where !p.isEmpty { right(); out += p } }
            var opened = false
            for (k, s) in slices.enumerated() {
                let l = s.leaf, c = live[k], rank = form.rank(l.role)
                if rank > door { lists() }
                // Les chiffres arabes commencent sur une page de droite.
                if !opened, rank >= 10 { opened = true; if shape.roman { right() }; start = out.count }
                switch l.role {
                case .dedication, .epigraph: right(); let high = s.rows.reduce(0) { $0 + $1.h }; out.append(plate(l.id, s.rows, at: max(0, min(depth * 0.32, depth - high))))
                case .part:
                    right(); let named = l.title.clean; var none = Notes()
                    var rows = set(modern ? text(c.label, font(size * 1.05, family: "Avenir Next"), Self.grey) : caps(c.label, size * 0.9, color: Self.grey), side: aside ? .left : .centre, orphans: false)
                    if !named.isEmpty { rows.append(space(1)); rows += set(modern ? text(named, font(size * 2.3, bold: true, family: "Avenir Next")) : rich(Prose.runs(named), size * 2.2, bold: strict, notes: &none), side: aside ? .left : .centre, step: size * 2.2 * 1.25, orphans: false, balance: true, em: size * 2.2) }
                    if !s.rows.isEmpty { rows.append(space(2)); rows += s.rows }
                    out.append(plate(l.id, rows, at: depth * 0.28)); if shape.duplex { out.append(blank()) }
                default:
                    if shape.recto || l.role == .foreword && !form.scholarly { right() }
                    out += fill(s, opening: true)
                }
            }
            lists(); if !opened { start = 0 }
            for p in [shape.toc > 1 ? t.long : []] where !p.isEmpty { right(); out += p }
            if shape.duplex, out.count % 2 == 1 { out.append(blank()) }
            for i in out.indices { out[i].number = i + 1; out[i].folio = shape.roman && start > 0 ? i < start ? Manuscript.roman(i + 1).lowercased() : "\(i + 1 - start)" : "\(i + 1)" }
            return out
        }
        // Les tables connaissent leurs pages au second passage : leur longueur, elle, ne dépend pas des chiffres.
        measure = whole; var all = assemble(Tables()), list = index(all, live), plates = (figures(all, opus.figures), figures(all, opus.tables))
        let wants = shape.toc != 0 && list.count > 1, figs = shape.figures && !opus.figures.isEmpty, tabs = shape.tables && !opus.tables.isEmpty
        if wants || figs || tabs {
            for _ in 0..<2 {
                var t = Tables()
                if wants { t.long = table(fr ? "Table des matières" : "Contents", list.filter { $0.depth <= max(1, shape.depth) }, id: "table"); if shape.toc == 3 { t.short = table(fr ? "Sommaire" : "Outline", list.filter { $0.depth == 1 }, id: "sommaire") } }
                if figs { t.figures = table(fr ? "Table des figures" : "List of figures", plates.0, id: "figures") }; if tabs { t.tables = table(fr ? "Liste des tableaux" : "List of tables", plates.1, id: "tableaux") }
                all = assemble(t); list = index(all, live); plates = (figures(all, opus.figures), figures(all, opus.tables))
            }
        }
        pages = all; entries = list
    }
    /// La première page du corps, quand les seuils se comptent à part.
    private var start = 0
    /// Chaque titre et sa page.
    private func index(_ all: [Page], _ live: [Opus.Chunk]) -> [Entry] {
        var at: [String: Page] = [:], first: [String: Page] = [:]; for p in all { for a in p.anchors where at[a.id] == nil { at[a.id] = p }; if !p.leaf.isEmpty, first[p.leaf] == nil { first[p.leaf] = p } }
        return live.flatMap { c -> [Entry] in
            guard c.leaf.role.titled, let p = first[c.leaf.id] ?? at[c.id] else { return [] }
            let part = c.leaf.role == .part, own = !c.leaf.title.clean.isEmpty, name = part ? own ? form.scholarly ? "\(c.label)\u{A0}: \(c.leaf.title.clean)" : c.leaf.title.clean : c.label : own ? (c.leaf.role == .appendix ? c.label + "\u{A0}: " : "") + c.leaf.title.clean : c.label
            let head = Entry(id: c.leaf.id, title: name, number: c.leaf.role == .chapter && shape.numbered && own ? c.number : "", page: p.number, part: part, after: form.rank(c.leaf.role) >= 12, depth: 1, folio: p.folio)
            return [head] + c.heads.map { h in let p = at[h.id]; return Entry(id: h.id, title: h.runs.filter { $0.note == nil && $0.cite.isEmpty }.map(\.text).joined(), number: h.number, page: p?.number ?? 0, part: false, after: head.after, depth: h.depth + 1, folio: p?.folio ?? "") }
        }
    }
    private func figures(_ all: [Page], _ list: [Opus.Plate]) -> [Entry] {
        var at: [String: Page] = [:]; for p in all { for a in p.anchors where at[a.id] == nil { at[a.id] = p } }
        return list.map { Entry(id: $0.id, title: $0.label + "\u{A0}– " + $0.runs.filter { $0.note == nil }.map(\.text).joined(), number: "", page: at[$0.id]?.number ?? 0, part: false, folio: at[$0.id]?.folio ?? "") }
    }
    /// Un article : le titre en tête, le résumé, puis les sections à la suite, sur une ou deux colonnes.
    private func run(_ live: [Opus.Chunk]) {
        let two = shape.columns > 1, whole = full, wide = two ? (whole - gutter) / 2 : whole; measure = whole
        var top: [Row] = shape.style == "poesie" ? [] : masthead(), notes: [[Row]] = []
        /// Le résumé se lit en retrait, d'un corps plus petit, avec son nom en tête de ligne.
        for c in live where [.abstract, .foreign].contains(c.leaf.role) {
            let pad = two ? 0 : size * 1.6; top.append(space(0.5, soft: false)); var none = Notes()
            for (k, p) in c.pieces.enumerated() { if case .paragraph(let r) = p { top += set(rich((k == 0 ? [Prose.Run(text: c.plain + ". ", bold: true)] : []) + r, size * 0.92, notes: &none), x: pad, width: whole - pad * 2, step: (size * 1.18 * 4).rounded() / 4, orphans: false, em: size * 0.92, foreign: !c.language.isEmpty) } }
        }
        top.append(space(1, soft: false)); if two { top.append({ var r = Row(h: lead * 0.5); r.ink = [.rule(CGRect(x: 0, y: 0, width: whole, height: 0.5), 0.3)]; return r }()) }
        measure = wide; var body: [Row] = [], spare = Notes()
        for c in live where ![.abstract, .foreign].contains(c.leaf.role) {
            var s: Slice
            if c.leaf.role == .part { s = Slice(leaf: c.leaf, rows: title(1, [Prose.Run(text: c.label + (c.leaf.title.clean.isEmpty ? "" : "\u{A0}: "))] + (c.leaf.title.clean.isEmpty ? [] : c.title), &spare) + slice(c).rows, notes: []) } else { s = slice(c) }
            // Une carte ou un chapitre qui suit le précédent sur la même page s'en détache nettement.
            if !body.isEmpty, shape.style != "revue", c.leaf.role.titled { body.append(space(2)) }
            // Les notes se comptent d'un seul tenant.
            s.rows = s.rows.map { var r = $0; r.notes = r.notes.map { $0 + notes.count }; return r }; notes += s.notes
            if let i = s.rows.firstIndex(where: { !$0.ink.isEmpty }) { s.rows[i].anchors.insert("@" + c.leaf.id, at: 0) }; body += s.rows
        }
        let first = live.first?.leaf ?? Manuscript.Leaf(), high = min(top.reduce(0) { $0 + $1.h }, depth * 0.8), columns = two
            ? fill(Slice(leaf: first, rows: body, notes: notes), opening: false) { $0 < 2 ? self.depth - high : self.depth }
            : fill(Slice(leaf: first, rows: body, notes: notes), opening: false) { $0 == 0 ? self.depth - high : self.depth }
        var out: [Page] = [], leaf = first.id
        for i in stride(from: 0, to: max(1, columns.count), by: two ? 2 : 1) {
            var p = Page(leaf: leaf); p.opening = i == 0; let dy = i == 0 ? high : 0
            if i == 0 { var y: CGFloat = 0; for r in top { Self.put(r, y, &p); y += r.h } }
            for k in 0..<(two ? 2 : 1) where i + k < columns.count { let c = columns[i + k]; Self.put(Row(h: 0, ink: c.ink, links: c.links), dy, &p, dx: CGFloat(k) * (wide + gutter)); p.anchors += c.anchors.map { ($0.id, $0.y + dy) } }
            // La page appartient à la première section qui s'y ouvre, sinon à celle qui s'y poursuit.
            let opened = p.anchors.filter { $0.id.hasPrefix("@") }.map { String($0.id.dropFirst()) }; if i > 0 || opened.count > 0 { p.leaf = opened.first ?? leaf }; leaf = opened.last ?? leaf
            p.number = out.count + 1; p.folio = "\(p.number)"; out.append(p)
        }
        measure = whole
        for i in out.indices { out[i].anchors = out[i].anchors.map { $0.id.hasPrefix("@") ? ("chap-" + $0.id.dropFirst(), $0.y) : $0 } }
        pages = out
        entries = live.filter { ![.abstract, .foreign].contains($0.leaf.role) }.flatMap { c in index(out.map { var p = $0; if !p.anchors.contains(where: { $0.id == c.id }) { p.leaf = "" } else { p.leaf = c.leaf.id }; return p }, [c]) }
    }

    // MARK: Impression

    enum Copy { case reading, printing }
    /// L'ouvrage en PDF. À lire : la couverture, les liens et le plan. Pour l'imprimeur : l'intérieur seul, avec ses traits de coupe si on les veut.
    func pdf(_ copy: Copy, marks: Bool = false) -> Data {
        if pages.isEmpty { compose() }
        let edge: CGFloat = marks ? 24 : 0, data = NSMutableData(); var box = CGRect(x: 0, y: 0, width: w + edge * 2, height: h + edge * 2), trim = CGRect(x: edge, y: edge, width: w, height: h)
        let info: [CFString: Any] = [kCGPDFContextTitle: v.name, kCGPDFContextAuthor: v.author, kCGPDFContextCreator: "Mind", kCGPDFContextSubject: v.book.subtitle, kCGPDFContextKeywords: v.book.slot("mots"), kCGPDFContextTrimBox: Data(bytes: &trim, count: MemoryLayout<CGRect>.size)]
        guard let to = CGDataConsumer(data: data), let g = CGContext(consumer: to, mediaBox: &box, info as CFDictionary) else { return Data() }
        let page = [kCGPDFContextTrimBox: Data(bytes: &trim, count: MemoryLayout<CGRect>.size)] as CFDictionary, reading = copy == .reading; var shift = 0
        if reading, let c = v.cover, let src = CGImageSourceCreateWithData(c as CFData, nil), let i = CGImageSourceCreateImageAtIndex(src, 0, nil) {
            g.beginPDFPage(nil); let r = max(w / CGFloat(i.width), h / CGFloat(i.height)), iw = CGFloat(i.width) * r, ih = CGFloat(i.height) * r; g.clip(to: box); g.draw(i, in: CGRect(x: (w - iw) / 2, y: (h - ih) / 2, width: iw, height: ih)); g.endPDFPage()
            shift = 1; if shape.duplex { g.beginPDFPage(nil); g.endPDFPage(); shift = 2 }
        }
        var set = Set<String>()
        for p in pages {
            g.beginPDFPage(page); if marks { crop(g, edge); g.translateBy(x: edge, y: edge) }; draw(p, g)
            func land(_ id: String, _ y: CGFloat) { if set.insert(id).inserted { g.addDestination(id as CFString, at: CGPoint(x: edge, y: y + edge)) } }
            if !p.leaf.isEmpty { land(p.leaf, h); land("chap-" + p.leaf, h) }
            for a in p.anchors { land(a.id, min(h, h - top - a.y + lead)); if a.id.hasPrefix("chap-") { land(String(a.id.dropFirst(5)), min(h, h - top - a.y + lead)) } }
            let x = left(p.number)
            for l in p.links { let r = CGRect(x: x + l.rect.minX, y: h - top - l.rect.maxY, width: l.rect.width, height: l.rect.height); if l.to.hasPrefix("#") { g.setDestination(String(l.to.dropFirst()) as CFString, for: r) } else if let u = URL(string: l.to) { g.setURL(u as CFURL, for: r) } }
            g.endPDFPage()
        }
        // Le plan, dans la marge du lecteur de PDF : les chapitres se rangent sous leur partie, les sections sous leur chapitre.
        final class Node { var dict: [CFString: Any]; var kids: [Node] = []; init(_ d: [CFString: Any]) { dict = d }; var made: [CFString: Any] { var d = dict; if !kids.isEmpty { d[kCGPDFOutlineChildren] = kids.map(\.made) }; return d } }
        var tree: [Node] = [], part: Node?, stack: [(Int, Node)] = []
        for e in entries where e.page > 0 && e.depth <= 4 {
            let n = Node([kCGPDFOutlineTitle: (e.number.isEmpty ? "" : e.number + (e.number.hasSuffix(".") || e.number.hasSuffix(")") || e.depth > 1 ? " " : ". ")) + Prose.plain(Prose.runs(e.title)), kCGPDFOutlineDestination: e.page + shift])
            if e.part { tree.append(n); part = n; stack = [] }
            else if e.depth == 1 { if let part, !e.after { part.kids.append(n) } else { tree.append(n); part = nil }; stack = [(1, n)] }
            else { while let l = stack.last, l.0 >= e.depth { stack.removeLast() }; if let l = stack.last { l.1.kids.append(n) } else { tree.append(n) }; stack.append((e.depth, n)) }
        }
        if !tree.isEmpty { CGPDFContextSetOutline(g, [kCGPDFOutlineChildren: tree.map(\.made)] as CFDictionary) }
        g.closePDF(); return data as Data
    }
    /// Les traits de coupe, hors de la page finie.
    private func crop(_ g: CGContext, _ e: CGFloat) {
        g.setStrokeColor(gray: 0, alpha: 1); g.setLineWidth(0.25)
        for x in [e, e + w] { for (a, b) in [(0, e - 7), (h + e + 7, h + e * 2)] { g.move(to: CGPoint(x: x, y: a)); g.addLine(to: CGPoint(x: x, y: b)) } }
        for y in [e, e + h] { for (a, b) in [(0, e - 7), (w + e + 7, w + e * 2)] { g.move(to: CGPoint(x: a, y: y)); g.addLine(to: CGPoint(x: b, y: y)) } }; g.strokePath()
    }
    func draw(_ p: Page, _ g: CGContext) {
        let x = left(p.number), floor = h - top; g.textMatrix = .identity
        func write(_ l: CTLine, _ a: CGFloat, _ b: CGFloat) { g.textPosition = CGPoint(x: a, y: b); CTLineDraw(l, g) }
        for k in p.ink {
            switch k {
            case .line(let l, let a, let b): write(l, x + a, floor - b)
            case .rule(let r, let shade): g.setFillColor(gray: shade, alpha: 1); g.fill(CGRect(x: x + r.minX, y: floor - r.maxY, width: r.width, height: r.height))
            case .image(let i, let r): g.interpolationQuality = .high; g.draw(i, in: CGRect(x: x + r.minX, y: floor - r.maxY, width: r.width, height: r.height))
            case .dots(let a, let b, let c): let dot = CTLineCreateWithAttributedString(text(".", font(size * 0.9), Self.grey)); var at = (a / (size * 0.62)).rounded(.up) * size * 0.62; while at < b - size * 0.2 { write(dot, x + at, floor - c); at += size * 0.62 }
            }
        }
        guard !p.bare else { return }
        let odd = !shape.duplex || p.number % 2 == 1, small = size * (modern ? 0.76 : 0.86)
        let folio = CTLineCreateWithAttributedString(text(p.folio.isEmpty ? "\(p.number)" : p.folio, font(small, family: sans))), fw = CTLineGetTypographicBounds(folio, nil, nil, nil), low = shape.margin > 0 ? max(18, floor - depth - lead * 1.6) : floor - depth - lead * 1.75
        if aside, shape.style != "academique" { write(folio, odd ? x + full - fw : x, low) } else { write(folio, x + (full - fw) / 2, low) }
        if shape.heads, !p.opening {
            let c = opus.chunks.first { $0.leaf.id == p.leaf }, made = ["table": v.french ? "Table des matières" : "Contents", "sommaire": v.french ? "Sommaire" : "Outline", "figures": v.french ? "Table des figures" : "List of figures", "tableaux": v.french ? "Liste des tableaux" : "List of tables"][p.leaf]
            let name = odd && !shape.flow ? made ?? c.map { $0.plain.isEmpty ? $0.label : $0.plain } ?? "" : v.title.clean.isEmpty ? v.author : v.title.clean; guard !name.isEmpty else { return }
            var s = modern ? text(name, font(small, family: sans), Self.grey) : text(name, font(small, italic: true), Self.grey), line = CTLineCreateWithAttributedString(s), lw = CTLineGetTypographicBounds(line, nil, nil, nil)
            if lw > full * 0.86 { s = NSMutableAttributedString(attributedString: s); line = CTLineCreateTruncatedLine(line, full * 0.86, .end, CTLineCreateWithAttributedString(text("…", font(small, italic: !modern), Self.grey))) ?? line; lw = CTLineGetTypographicBounds(line, nil, nil, nil) }
            write(line, aside ? (odd ? x + full - lw : x) : x + (full - lw) / 2, floor + (shape.margin > 0 ? min(lead * 0.95, top * 0.35) : lead * 0.95))
        }
    }
}
private extension NSMutableAttributedString { func inked(_ c: CGColor) -> NSMutableAttributedString { addAttribute(.init(kCTForegroundColorAttributeName as String), value: c, range: NSRange(location: 0, length: length)); return self } }
