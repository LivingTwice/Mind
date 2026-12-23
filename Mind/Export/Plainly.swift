import AppKit

/// Un ouvrage ou une note en texte brut et en texte enrichi.
enum Plainly {
    private static func head(_ o: Opus) -> [String] {
        o.frontispiece.compactMap { l in switch l { case .house(let s), .small(let s), .mention(let s), .title(let s), .subtitle(let s), .author(let s), .plain(let s), .heading(let s): s.stripped; case .person(let a, let b): b.isEmpty ? a : a + ", " + b; case .gap: nil } }
    }
    static func text(_ v: Edition) -> String {
        let o = Opus(v), w = Weaver(o: o), all = Weaver.pages(o); var out: [String] = [], notes: [String] = []
        func said(_ r: [Prose.Run]) -> String { r.map { x in if let n = x.note { notes.append(said(n)); return "[\(notes.count)]" }; return x.text + (x.href.isEmpty || x.href.hasPrefix("#") || x.href == x.text ? "" : " (\(x.href))") }.joined() }
        let top = head(o); if !top.isEmpty { out.append(top.joined(separator: "\n")) }
        for c in all {
            if c.leaf.role.titled, !(all.count == 1 && c.plain.isEmpty) { out.append("\n" + w.name(c).uppercased(with: Locale(identifier: v.french ? "fr_FR" : "en_US"))) }
            for p in c.pieces { switch p {
                case .heading(_, let r): out.append("\n" + said(r).replacingOccurrences(of: "\u{2002}", with: " ")); case .paragraph(let r), .caption(let r), .entry(let r): out.append(said(r)); case .quote(let q): out.append(q.map { "    " + said($0) }.joined(separator: "\n"))
                case .list(let l): out.append(l.map { i in String(repeating: "  ", count: i.depth) + { switch i.mark { case .bullet: "• "; case .number(let n): "\(n). "; case .task(let d): d ? "☑ " : "☐ " } }() + said(i.runs) }.joined(separator: "\n"))
                case .code(let s): out.append(s); case .image(_, let r): if !r.isEmpty { out.append("[\(said(r))]") }; case .rule: out.append("* * *"); case .table(let t): out.append(t.map { $0.map(said).joined(separator: "\t") }.joined(separator: "\n")); case .gap: out.append(""); case .anchor: break } }
        }
        if !notes.isEmpty { out.append("\n" + notes.enumerated().map { "[\($0 + 1)] \($1)" }.joined(separator: "\n")) }
        return out.joined(separator: "\n\n").replacingOccurrences(of: "\n{3,}", with: "\n\n\n", options: .regularExpression).trimmingCharacters(in: .newlines) + "\n"
    }

    static func rtf(_ v: Edition) -> Data {
        let a = rich(v); return (try? a.data(from: NSRange(location: 0, length: a.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf, .title: v.title, .author: v.author, .paperSize: NSSize(width: 595, height: 842), .leftMargin: 71, .rightMargin: 71, .topMargin: 71, .bottomMargin: 71])) ?? Data()
    }
    static func rich(_ v: Edition) -> NSAttributedString {
        let o = Opus(v), w = Weaver(o: o), all = Weaver.pages(o), size = CGFloat(v.book.shape.size) + 1, out = NSMutableAttributedString(); var notes: [[Prose.Run]] = []
        func font(_ z: CGFloat, _ bold: Bool = false, _ italic: Bool = false, mono: Bool = false) -> NSFont {
            let f = mono ? NSFont(name: "Menlo", size: z * 0.88) ?? .userFixedPitchFont(ofSize: z)! : NSFont(name: v.book.shape.font, size: z) ?? NSFont(name: "Times New Roman", size: z)!; var t: NSFontTraitMask = []; if bold { t.insert(.boldFontMask) }; if italic { t.insert(.italicFontMask) }; return t.isEmpty ? f : NSFontManager.shared.convert(f, toHaveTrait: t)
        }
        func para(_ before: CGFloat = 0, _ after: CGFloat = 0, indent: CGFloat = 0, hang: CGFloat = 0) -> NSMutableParagraphStyle { let p = NSMutableParagraphStyle(); p.lineHeightMultiple = 1.25; p.paragraphSpacingBefore = before; p.paragraphSpacing = after; p.firstLineHeadIndent = indent; p.headIndent = indent + hang; if hang > 0 { p.tabStops = [NSTextTab(textAlignment: .left, location: indent + hang)] }; return p }
        func put(_ r: [Prose.Run], _ z: CGFloat, _ p: NSParagraphStyle, bold: Bool = false, italic: Bool = false, lead: String = "", grey: Bool = false) {
            let start = out.length; out.append(NSAttributedString(string: lead, attributes: [.font: font(z, bold, italic)]))
            for x in r {
                if let n = x.note { notes.append(n); out.append(NSAttributedString(string: "\(notes.count)", attributes: [.font: font(z * 0.7), .superscript: 1])); continue }
                var a: [NSAttributedString.Key: Any] = [.font: font(x.sup || x.sub ? z * 0.7 : z, bold || x.bold, italic != x.italic, mono: x.code)]; if x.sup { a[.superscript] = 1 }; if x.sub { a[.superscript] = -1 }; if x.strike { a[.strikethroughStyle] = 1 }; if x.mark { a[.backgroundColor] = NSColor(srgbRed: 1, green: 0.93, blue: 0.6, alpha: 1) }; if let u = URL(string: x.href), x.href.hasPrefix("http") { a[.link] = u }
                out.append(NSAttributedString(string: x.text, attributes: a))
            }
            out.append(NSAttributedString(string: "\n", attributes: [.font: font(z)])); let all = NSRange(location: start, length: out.length - start); out.addAttribute(.paragraphStyle, value: p, range: all); if grey { out.addAttribute(.foregroundColor, value: NSColor(white: 0.42, alpha: 1), range: all) }
        }
        for l in o.frontispiece { switch l {
            case .title(let s): put(Prose.runs(s), size * 1.9, para(0, size * 0.4), bold: true); case .subtitle(let s): put(Prose.runs(s), size * 1.25, para(0, size * 0.4), italic: true); case .author(let s): put([.init(text: s)], size * 1.08, para(0, size * 0.3)); case .small(let s), .plain(let s), .house(let s), .mention(let s), .heading(let s): put(Prose.runs(s), size * 0.9, para(0, size * 0.3), grey: true)
            case .person(let a, let b): put([.init(text: b.isEmpty ? a : a + ", " + b)], size * 0.95, para(0, size * 0.2)); case .gap: break } }
        if out.length > 0 { put([], size, para()) }
        for c in all {
            if c.leaf.role.titled, !(all.count == 1 && c.plain.isEmpty) { put([.init(text: w.name(c))], size * 1.5, para(size * 2, size * 0.8), bold: true) }
            for p in c.pieces { switch p {
                case .heading(let n, let r): put(r, size * [1.3, 1.15, 1.05][min(2, max(0, n - 2))], para(size * 1.2, size * 0.4), bold: true); case .paragraph(let r): put(r, size, para(0, size * 0.65)); case .entry(let r): put(r, size, para(0, size * 0.5, hang: size * 1.8)); case .caption(let r): put(r, size * 0.9, para(size * 0.4, size * 0.3), italic: true)
                case .quote(let q): for r in q { put(r, size, para(0, size * 0.5, indent: size * 2)) }; case .code(let s): put([{ var r = Prose.Run(text: s.replacingOccurrences(of: "\n", with: "\u{2028}")); r.code = true; return r }()], size, para(size * 0.3, size * 0.8, indent: size))
                case .list(let l): for i in l { let mark = switch i.mark { case .bullet: "•"; case .number(let n): "\(n)."; case .task(let d): d ? "☑" : "☐" }; put(i.runs, size, para(0, size * 0.25, indent: CGFloat(i.depth) * size * 1.6, hang: size * 1.6), lead: mark + "\t") }; put([], size * 0.4, para())
                case .rule: let q = para(size * 0.6, size * 0.6); q.alignment = .center; put([.init(text: "* * *")], size, q); case .image(_, let r): if !r.isEmpty { put(r, size * 0.9, para(0, size * 0.6), italic: true) }
                case .table(let rows):
                    let t = NSTextTable(); t.numberOfColumns = rows.map(\.count).max() ?? 1; t.collapsesBorders = true
                    for (i, row) in rows.enumerated() { for k in 0..<t.numberOfColumns { let b = NSTextTableBlock(table: t, startingRow: i, rowSpan: 1, startingColumn: k, columnSpan: 1); b.setWidth(0.5, type: .absoluteValueType, for: .border); b.setBorderColor(NSColor(white: 0.7, alpha: 1)); b.setWidth(4, type: .absoluteValueType, for: .padding); let q = NSMutableParagraphStyle(); q.textBlocks = [b]; put(k < row.count ? row[k] : [], size * 0.92, q, bold: i == 0) } }
                    put([], size * 0.4, para())
                case .gap, .anchor: break } }
        }
        if !notes.isEmpty { put([], size, para()); for (i, n) in notes.enumerated() { put(n, size * 0.88, para(0, size * 0.25, hang: size * 1.6), lead: "\(i + 1).\t") } }
        return out
    }
}
