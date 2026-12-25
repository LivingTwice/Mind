import SwiftUI

/// Une ligne de note, prête à dessiner ou à mesurer.
struct NoteLine {
    enum Form: Equatable { case heading(Int), text, bullet, number(String), task(Bool), quote, code, rule, image(String), cells([String]), blank }
    var form: Form, depth: Int, text: String, index: Int

    static func parse(_ raw: String, limit: Int = .max) -> [NoteLine] {
        var out: [NoteLine] = [], fenced = false
        for (i, line) in raw.components(separatedBy: "\n").enumerated() {
            if out.count >= limit { break }
            let indent = line.prefix { $0 == " " || $0 == "\t" }, depth = indent.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) } / 2
            let s = String(line.dropFirst(indent.count))
            func add(_ f: Form, _ t: String) { out.append(NoteLine(form: f, depth: depth, text: t, index: i)) }
            if s.hasPrefix("```") { fenced.toggle(); continue }
            if fenced { out.append(NoteLine(form: .code, depth: 0, text: line, index: i)); continue }
            if s.isEmpty { if out.last?.form != .blank, !out.isEmpty { add(.blank, "") }; continue }
            if s.hasPrefix("|") { let c = NotePad.cells(s); if !NotePad.isRule(c) { add(.cells(c), "") }; continue }
            if s == "---" || s == "***" { add(.rule, "") }
            else if let m = s.matches("^(#{1,3})\\s+(.*)").first { add(.heading(m[1].count), m[2]) }
            else if let m = s.matches("^[-*+] \\[([ xX])\\] (.*)").first { add(.task(m[1] != " "), m[2]) }
            else if let m = s.matches("^[-*+] (.*)").first { add(.bullet, m[1]) }
            else if let m = s.matches("^(\\d+)[.)] (.*)").first { add(.number(m[1] + "."), m[2]) }
            else if s.hasPrefix("> ") { add(.quote, String(s.dropFirst(2))) }
            else if let m = s.matches("^!\\[[^\\]]*\\]\\(media:([^)]+)\\)$").first { add(.image(m[1]), "") }
            else { add(.text, s) }
        }
        while out.last?.form == .blank { out.removeLast() }
        return out
    }
    static func inline(_ s: String) -> AttributedString {
        let linked = s.replacingOccurrences(of: "\\[\\[([^\\]|]+)(\\|[^\\]]*)?\\]\\]", with: "**$1**", options: .regularExpression).replacingOccurrences(of: "==([^=]+)==", with: "\u{E000}$1\u{E001}", options: .regularExpression)
        guard var a = try? AttributedString(markdown: linked, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return AttributedString(s) }
        // Le surligneur n'existe pas en Markdown : deux signes invisibles en gardent la place, le temps de la mise en forme.
        while let from = a.characters.firstIndex(of: "\u{E000}"), let to = a.characters[from...].firstIndex(of: "\u{E001}") {
            a[from..<to].backgroundColor = Color(hex: "#F9C846").opacity(0.42)
            a.characters.remove(at: to); a.characters.remove(at: from)
        }
        return a
    }
    /// Une pensée d'une seule ligne se lit d'un coup d'œil : plus elle est brève, plus elle est grande.
    static func voice(_ lines: [NoteLine]) -> CGFloat {
        guard lines.count == 1, lines[0].form == .text else { return 14 }
        let n = lines[0].text.stripped.count
        return n < 36 ? 21 : n < 90 ? 17.5 : 14
    }
}

struct NoteText: View {
    let text: String
    var scale = 1.0
    var limit = 26
    var toggle: ((Int) -> Void)?
    @Environment(\.noteFace) private var face

    var body: some View {
        let lines = NoteLine.parse(text, limit: limit), voice = NoteLine.voice(lines)
        VStack(alignment: .leading, spacing: 5 * scale) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, l in row(l, voice).padding(.leading, CGFloat(l.depth) * 14 * scale) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func font(_ size: CGFloat, _ w: Font.Weight = .regular) -> Font { .system(size: size * scale, weight: w, design: face.design) }
    @ViewBuilder private func row(_ l: NoteLine, _ voice: CGFloat) -> some View {
        switch l.form {
        case .heading(let n): Text(NoteLine.inline(l.text)).font(font([21, 17, 15][n - 1], .semibold)).foregroundStyle(Color.ink).padding(.top, 2)
        case .text: Text(NoteLine.inline(l.text)).font(font(voice)).foregroundStyle(Color.ink).lineSpacing(3 * scale)
        case .bullet: HStack(alignment: .firstTextBaseline, spacing: 8 * scale) { Circle().fill(Color.flame).frame(width: 4.5 * scale, height: 4.5 * scale).offset(y: -3 * scale); Text(NoteLine.inline(l.text)).font(font(14)).foregroundStyle(Color.ink) }
        case .number(let n): HStack(alignment: .firstTextBaseline, spacing: 6 * scale) { Text(n).font(font(13)).foregroundStyle(Color.soft); Text(NoteLine.inline(l.text)).font(font(14)).foregroundStyle(Color.ink) }
        case .task(let done):
            HStack(alignment: .firstTextBaseline, spacing: 9 * scale) {
                Check(done: done, size: 15 * scale).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 * scale }
                Text(NoteLine.inline(l.text)).font(font(14)).strikethrough(done, color: .faint).foregroundStyle(done ? Color.faint : Color.ink)
            }
            .contentShape(.rect).when(toggle != nil) { v in v.onTapGesture { withAnimation(.settle) { toggle?(l.index) } }.hand() }
        case .quote: Text(NoteLine.inline(l.text)).font(font(14)).italic().foregroundStyle(Color.soft).padding(.leading, 12 * scale).overlay(alignment: .leading) { Capsule().fill(Color.flame).frame(width: 2) }
        case .code: Text(l.text).font(.system(size: 12 * scale, design: .monospaced)).foregroundStyle(Color.ink).lineLimit(1)
        case .rule: Rectangle().fill(Color.line).frame(height: 1).padding(.vertical, 4)
        case .image(let f): Picture(file: f, side: 480).frame(height: 120 * scale).clipShape(.rect(cornerRadius: 8))
        case .cells(let c): HStack(spacing: 8 * scale) { ForEach(Array(c.enumerated()), id: \.offset) { _, t in Text(NoteLine.inline(t)).font(font(12.5)).foregroundStyle(Color.ink).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) } }.frame(height: 18 * scale).overlay(alignment: .bottom) { Rectangle().fill(Color.line).frame(height: 0.7).offset(y: 3) }
        case .blank: Color.clear.frame(height: 3 * scale)
        }
    }
}

struct Check: View {
    var done: Bool, size: CGFloat = 16
    var body: some View {
        ZStack {
            Circle().strokeBorder(done ? Color.clear : Color.faint, lineWidth: 1.4)
            Circle().fill(Color.flame).scaleEffect(done ? 1 : 0.2).opacity(done ? 1 : 0)
            Path { p in p.move(to: CGPoint(x: size * 0.28, y: size * 0.53)); p.addLine(to: CGPoint(x: size * 0.44, y: size * 0.68)); p.addLine(to: CGPoint(x: size * 0.73, y: size * 0.34)) }
                .trim(from: 0, to: done ? 1 : 0).stroke(.white, style: StrokeStyle(lineWidth: size * 0.11, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size).animation(.settle, value: done)
    }
}

struct Sheet<Content: View>: View {
    var size: CGSize
    var ground: Color = .paper
    var radius: CGFloat = 14
    @ViewBuilder var content: Content
    var body: some View {
        content.frame(width: size.width, height: size.height, alignment: .topLeading).background(ground).clipShape(.rect(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.pair("#000000", "#FFFFFF").opacity(0.055), lineWidth: 0.7))
            .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
    }
}

struct NoteArt: View {
    let card: Card, size: CGSize
    var toggle: ((Int) -> Void)?
    var body: some View {
        Sheet(size: size) {
            NoteText(text: card.text, toggle: toggle).padding(TileMetrics.pad).fixedSize(horizontal: false, vertical: true)
                .frame(width: size.width, height: size.height, alignment: .top)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: size.height >= TileMetrics.noteCap ? 0.74 : 1), .init(color: size.height >= TileMetrics.noteCap ? .clear : .black, location: 0.97)], startPoint: .top, endPoint: .bottom))
        }
    }
}

struct QuoteArt: View {
    let card: Card, size: CGSize
    static func fontSize(_ text: String) -> CGFloat { text.count < 70 ? 25 : text.count < 170 ? 20.5 : text.count < 340 ? 17 : 15 }
    var body: some View {
        let t = Tint(card), hue = card.colors.isEmpty ? Lab(hex: Tint.house[Int(card.seed % 8)][0]) : t.vivid
        let ground = Color.pair(hue.lit(0.945, chroma: min(1, 0.032 / max(0.01, hue.chroma))).hex, hue.lit(0.27, chroma: min(1, 0.04 / max(0.01, hue.chroma))).hex)
        let mark = Color.pair(hue.lit(0.62).hex, hue.lit(0.72).hex)
        Sheet(size: size, ground: ground) {
            VStack(alignment: .leading, spacing: 0) {
                if card.kind == .highlight {
                    Capsule().fill(mark).frame(width: 26, height: 4).padding(.top, 6).frame(height: 30, alignment: .top)
                } else {
                    Text("“").font(.voice(64, .bold)).foregroundStyle(mark).frame(height: 30, alignment: .top).offset(x: -3, y: -8)
                }
                Text(card.text).font(.voice(Self.fontSize(card.text))).lineSpacing(3.5).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(20)
        }
    }
}

extension Card {
    /// Le chapeau d'un article : ce qu'en dit la page, si ce n'est pas son titre redit.
    var lead: String { let t = text.stripped; return t.count > 40 && !t.folded.hasPrefix(name.folded) ? t.clipped(320) : "" }
}
struct ArticleArt: View {
    let card: Card, size: CGSize
    var body: some View {
        let art = card.cover.isEmpty ? 0 : TileMetrics.articleArt(size.width)
        Sheet(size: size) {
            VStack(alignment: .leading, spacing: 0) {
                if art > 0 { Picture(file: card.cover, side: size.width).frame(width: size.width, height: art).clipped().overlay(Sheen()) }
                else {
                    // Sans image, l'article devient une une de journal.
                    VStack(spacing: 5) {
                        Text(card.facts["Source"] ?? card.domain).font(.custom("BodoniSvtyTwoITCTT-Bold", size: 22)).lineLimit(1).minimumScaleFactor(0.6)
                        Rectangle().frame(height: 1); Rectangle().frame(height: 0.5)
                    }
                    .foregroundStyle(Color.ink).padding(.horizontal, TileMetrics.pad).padding(.top, 16).frame(height: TileMetrics.masthead, alignment: .top)
                }
                VStack(alignment: .leading, spacing: 9) {
                    Text(card.name).font(.voice(TileMetrics.headline, .semibold)).lineSpacing(1.5).foregroundStyle(Color.ink).lineLimit(5)
                    // Rien à voir ? Les premiers mots donnent envie de lire.
                    if art == 0, !card.lead.isEmpty { Text(card.lead).font(.voice(TileMetrics.lead)).lineSpacing(2.5).foregroundStyle(Color.ink.opacity(0.72)).lineLimit(5) }
                    HStack(spacing: 6) {
                        if art > 0 { Badge(card: card, side: 14) }
                        Text(art > 0 ? (card.facts["Source"] ?? card.domain) : (card.author.isEmpty ? card.domain : card.author)).lineLimit(1)
                        if let t = card.facts["Lecture"] { Text("·"); Text(t).fixedSize() }
                        if card.done { Image(systemName: "checkmark").foregroundStyle(Color.flame) } else if card.wanted { Image(systemName: "bookmark.fill").font(.system(size: 9)).foregroundStyle(Color.flame) }
                    }
                    .font(.label(11.5)).foregroundStyle(Color.soft)
                }
                .padding(.horizontal, TileMetrics.pad).padding(.top, art > 0 ? 15 : 12)
                Spacer(minLength: 0)
            }
            .overlay(alignment: .bottom) { if card.progress > 0.02 && !card.done { GeometryReader { g in Capsule().fill(Color.flame).frame(width: g.size.width * card.progress, height: 3) }.frame(height: 3) } }
        }
    }
}

struct PostArt: View {
    let card: Card, size: CGSize
    var body: some View {
        let t = Tint(card), art = card.cover.isEmpty ? 0 : TileMetrics.articleArt(size.width)
        Sheet(size: size) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Circle().fill(LinearGradient(colors: [t.vivid.color, t.colors[1].color], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 34, height: 34)
                        .overlay(Text(String(card.author.first ?? "@")).font(.label(15, .bold)).foregroundStyle(.white))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(card.author.isEmpty ? card.domain : card.author).font(.label(13, .semibold)).foregroundStyle(Color.ink).lineLimit(1)
                        Text(card.facts["Compte"] ?? card.facts["Source"] ?? card.domain).font(.label(11)).foregroundStyle(Color.soft).lineLimit(1)
                    }
                }
                .frame(height: 34).padding(.bottom, 12)
                Text(card.text.isEmpty ? card.name : card.text).font(.system(size: 14.5)).lineSpacing(3).foregroundStyle(Color.ink).lineLimit(14)
                if art > 0 { Spacer(minLength: 12); Picture(file: card.cover, side: size.width).frame(width: size.width - TileMetrics.pad * 2, height: art).clipShape(.rect(cornerRadius: 9, style: .continuous)) }
                Spacer(minLength: 0)
            }
            .padding(TileMetrics.pad)
        }
    }
}

struct CodeArt: View {
    let card: Card, size: CGSize
    var body: some View {
        Sheet(size: size, ground: Color(hex: "#17181F")) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    ForEach(["#FF6058", "#FFBD2E", "#28CA42"], id: \.self) { Circle().fill(Color(hex: $0)).frame(width: 8, height: 8) }
                    Spacer()
                    Text(card.facts["Langage"] ?? "").font(.system(size: 10.5, weight: .medium, design: .monospaced)).foregroundStyle(.white.opacity(0.4))
                }
                .frame(height: 10)
                Text(CodeInk.paint(card.text.components(separatedBy: "\n").prefix(16).joined(separator: "\n"))).font(.system(size: 11.5, design: .monospaced)).lineSpacing(4).fixedSize()
                    .frame(width: size.width - 32, alignment: .leading)
            }
            .padding(16)
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.86), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
        }
        .environment(\.colorScheme, .dark)
    }
}
/// Coloration syntaxique sobre, suffisante pour reconnaître un extrait d'un coup d'œil.
enum CodeInk {
    private static let rules: [(NSRegularExpression, String)] = [
        ("\\b(func|let|var|if|else|for|while|return|import|struct|class|enum|case|switch|guard|in|def|from|const|function|async|await|try|catch|throw|new|public|private|static|extension|protocol|some|self|this|true|false|nil|null|None|lambda|with|as|is|type|interface|export|default)\\b", "#F08BB4"),
        ("\\b\\d+(\\.\\d+)?\\b", "#F6B36B"), ("\\b[A-Z][A-Za-z0-9]+\\b", "#8CC7F2"), ("\\b[a-z_][A-Za-z0-9_]*(?=\\()", "#B7A5F0"),
        ("\"[^\"\\n]*\"|'[^'\\n]*'|`[^`\\n]*`", "#A6D98B"), ("(//|#(?!\\w{6})).*", "#6F7488")
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }
    static func paint(_ s: String) -> AttributedString {
        let m = NSMutableAttributedString(string: s, attributes: [.foregroundColor: NSColor(Color(hex: "#E4E6EF"))])
        for (re, hex) in rules { for r in re.matches(in: s, range: NSRange(location: 0, length: m.length)) { m.addAttribute(.foregroundColor, value: NSColor(Color(hex: hex)), range: r.range) } }
        return AttributedString(m)
    }
    /// La même encre, pour une page claire. Rien pour le texte simple : il garde celle de la page.
    static func day(_ c: NSColor) -> NSColor? { guard let s = c.usingColorSpace(.sRGB) else { return nil }; return days.first { abs($0.r - s.redComponent) + abs($0.g - s.greenComponent) + abs($0.b - s.blueComponent) < 0.02 }?.ink }
    private static let days: [(r: CGFloat, g: CGFloat, b: CGFloat, ink: NSColor)] = [("#F6B36B", "#A2560B"), ("#8CC7F2", "#1C6BA3"), ("#B7A5F0", "#6146B5"), ("#A6D98B", "#3A7A20"), ("#6F7488", "#7E8394"), ("#F08BB4", "#B32C54")].compactMap { a, b in
        NSColor(Color(hex: a)).usingColorSpace(.sRGB).map { ($0.redComponent, $0.greenComponent, $0.blueComponent, NSColor(Color(hex: b))) }
    }
}

struct RepoArt: View {
    let card: Card, size: CGSize
    @Environment(\.pointer) private var pointer
    static let tongues = ["Swift": "#F05138", "TypeScript": "#3178C6", "JavaScript": "#F1E05A", "Python": "#4B8BBE", "Rust": "#DEA584", "Go": "#00ADD8", "C++": "#F34B7D", "C": "#8A8F9C", "Ruby": "#CC342D", "Java": "#B07219", "Kotlin": "#A97BFF", "HTML": "#E34C26", "CSS": "#663399", "Shell": "#89E051", "Metal": "#8F14E9"]
    var body: some View {
        let tone = Lab(hex: Self.tongues[card.facts["Langage"] ?? ""] ?? Tint.house[Int(card.seed % 8)][0])
        Sheet(size: size, ground: Color(hex: "#15161D")) {
            ZStack(alignment: .topLeading) {
                // Un champ de commits, propre à chaque dépôt.
                Canvas { g, s in
                    var dice = Dice(card.seed); let cell = s.width / 22, wave = dice.range(0...6)
                    for i in 0..<22 { for j in 0..<6 {
                        let v = max(0, sin(Double(i) * 0.42 + wave) * 0.5 + dice.unit() * 0.75 - 0.15)
                        g.fill(Path(roundedRect: CGRect(x: Double(i) * cell + 1.2, y: Double(j) * cell + 1.2, width: cell - 2.4, height: cell - 2.4), cornerRadius: 1.8), with: .color(v < 0.12 ? .white.opacity(0.045) : tone.lit(0.5 + v * 0.3).color.opacity(min(1, 0.25 + v))))
                    } }
                }
                .frame(height: (size.width - 32) / 22 * 6)
                VStack(alignment: .leading, spacing: 5) {
                    Spacer()
                    Text(card.author.isEmpty ? card.domain : card.author).font(.system(size: 11, design: .monospaced)).foregroundStyle(.white.opacity(0.5))
                    Text(card.name).font(.system(size: 18, weight: .semibold, design: .monospaced)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                    if !card.text.isEmpty { Text(card.text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65)).lineLimit(2).lineSpacing(1.5) }
                    HStack(spacing: 12) {
                        if let l = card.facts["Langage"] { HStack(spacing: 5) { Circle().fill(tone.color).frame(width: 8, height: 8); Text(l) } }
                        if let s = card.facts["Étoiles"], let n = Int(s) { Label(n.formatted(.number.notation(.compactName).locale(Locale(identifier: "en"))), systemImage: "star").labelStyle(.titleAndIcon) }
                    }
                    .font(.label(11)).foregroundStyle(.white.opacity(0.6)).padding(.top, 4)
                }
            }
            .padding(16)
        }
    }
}

struct DocumentArt: View {
    let card: Card, size: CGSize
    var body: some View {
        let t = Tint(card)
        Sheet(size: size) {
            HStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 6).fill(LinearGradient(colors: [t.vivid.lit(0.7).color, t.vivid.lit(0.56).color], startPoint: .top, endPoint: .bottom)).frame(width: 46, height: 58)
                    .overlay(Text((card.facts["format"] ?? "doc").uppercased()).font(.label(11, .bold)).foregroundStyle(.white))
                VStack(alignment: .leading, spacing: 4) {
                    Text(card.name).font(.label(14, .semibold)).foregroundStyle(Color.ink).lineLimit(2)
                    Text(card.kind.label).font(.label(11.5)).foregroundStyle(Color.soft)
                }
            }
            .padding(18).frame(maxHeight: .infinity)
        }
    }
}
