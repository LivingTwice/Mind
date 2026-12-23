import SwiftUI
import AppKit
import NaturalLanguage

extension NSAttributedString.Key { static let jump = NSAttributedString.Key("mind.jump"), pill = NSAttributedString.Key("mind.pill") }

/// La coupe d'un texte, en proportion de son corps : celle d'une carte de la grille ou celle d'une page où l'on écrit.
struct Cut: Equatable {
    var leading: CGFloat = 0.32, gap: CGFloat = 0.36, heads: [CGFloat] = [1.75, 1.35, 1.12], above: CGFloat = 0.6, list: CGFloat = 1.52
    static let page = Cut(), tile = Cut(leading: 0.215, gap: 0.357, heads: [1.5, 1.214, 1.071], above: 0.15, list: 1.32)
}

/// La manière d'écrire, réglée une fois et retrouvée partout : typographie, ligne au centre, paragraphe seul, orthographe.
struct Manner: Equatable { var typo = true, centred = false, spot = false, spell = true, french: Bool? }

/// Une barre de défilement qui ne prend jamais de place, quels que soient la souris et les réglages du Mac.
final class Scroll: NSScrollView { override var scrollerStyle: NSScroller.Style { get { .overlay } set { super.scrollerStyle = .overlay } } }

/// Écriture vivante : le texte reste du Markdown, les marques s'effacent quand on ne les touche pas.
final class NotePad: NSTextView {
    var cut = Cut.page
    /// Prévient de la hauteur du texte, pour les feuilles qui grandissent avec lui.
    var grown: ((CGFloat) -> Void)? { didSet { measure() } }
    /// Toujours au tour de boucle suivant : mesurer pendant que le texte se compose en brouillerait les lignes.
    private func measure() {
        guard grown != nil, !measuring else { return }
        measuring = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }; measuring = false
            guard let grown, let l = layoutManager, let c = textContainer else { return }
            l.ensureLayout(for: c); grown(ceil(l.usedRect(for: c).height + textContainerInset.height * 2))
        }
    }
    private var measuring = false
    var mono = false, pointSize: CGFloat = 17, face = NoteFace.serif, column: CGFloat = 620, top: CGFloat = 64, margin: CGFloat = 30
    var ink = NSColor(Color.ink)
    var dropImage: ((Data) -> Void)?
    var follow: ((String) -> Void)?
    var submit: (() -> Void)?, focused: ((Bool) -> Void)?
    var manner = Manner() { didSet { guard manner != oldValue else { return }; isContinuousSpellCheckingEnabled = manner.spell && !mono; settle(); needsDisplay = true } }
    private var dirty: NSRange?, lastCaret: Int?, styling = false, codes: [NSRange] = [], tongue: (length: Int, french: Bool)?
    private let flame = NSColor(Color.flame)
    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let inline = re(#"\*\*[^*\n]+\*\*|(?<!\*)\*[^*\n]+\*(?!\*)|~~[^~\n]+~~|==[^=\n]+==|`[^`\n]+`|\[\[[^\]\n]+\]\]|\[[^\]\n]+\]\(https?://[^\s)]+\)|\^\[(?:[^\[\]\n]|\[[^\]\n]*\](?:\([^)\n]*\))?)+\]|\[(?:[^\[\]\n@]*[\s;])?-?@[^\[\]\n]+\](?!\()|\[#(?:fig|tab|sec|chap):[^\]\n]+\]|(?<=\S)\^[^\^\s\[\]]{1,24}\^|(?<=[^\s~])~[^~\s]{1,24}~(?!~)|https?://[^\s)\]]+"#)
    private static let picture = re(#"^!\[[^\]]*\]\(media:([^)]+)\)$"#)
    private var pictures: [String: NSImage] = [:]
    /// Dans un ouvrage, un appel de source et un renvoi se montrent tels qu'ils s'imprimeront. Le curseur les rouvre.
    var label: ((String) -> String?)?
    /// Les numéros ont bougé ailleurs : seules les lignes qui en portent se refont.
    func relabel() {
        guard label != nil, let storage = textStorage, !hasMarkedText() else { return }
        let ns = string as NSString; var at = 0, lines: [Int] = []
        while at < ns.length { let r = ns.range(of: "\\[(#(fig|tab|sec|chap):|[^\\[\\]\\n]*@)[^\\[\\]\\n]+\\]", options: .regularExpression, range: NSRange(location: at, length: ns.length - at)); if r.location == NSNotFound { break }
            let was = storage.attribute(.pill, at: NSMaxRange(r) - 1, effectiveRange: nil) as? String; if was != nil, was != label?(ns.substring(with: r)) { lines.append(r.location) }; at = NSMaxRange(r) }
        for l in lines { style(NSRange(location: l, length: 0)) }
    }

    /// La feuille tient au coin de sa fenêtre : c'est la vue qui défile, jamais elle qui glisse. Ce qui se pose au-dessus peut alors la suivre.
    override func setFrameOrigin(_ p: NSPoint) { super.setFrameOrigin(enclosingScrollView == nil ? p : .zero) }
    override func setFrameSize(_ s: NSSize) {
        super.setFrameSize(s)
        let side = max(margin, (s.width - column) / 2)
        if abs(textContainerInset.width - side) > 0.5 { textContainerInset = NSSize(width: side, height: top) }
        if s.width != wide { wide = s.width; measure() }
        settle()
    }
    /// Écrire au centre demande de la place sous la dernière ligne.
    private func settle() {
        guard let s = enclosingScrollView, grown == nil else { return }
        let room = manner.centred ? s.bounds.height * 0.46 : 0
        if abs(s.contentInsets.bottom - room) > 1 { s.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: room, right: 0) }
    }
    private var wide: CGFloat = 0
    func clear() { string = ""; lastCaret = nil; undoManager?.removeAllActions(withTarget: textStorage as Any); style(); measure() }
    @discardableResult func apply(_ action: Outline.Action, range: NSRange? = nil) -> Bool {
        guard isEditable, !hasMarkedText(), let e = Outline.edit(string, range ?? selectedRange(), action) else { return false }
        window?.makeFirstResponder(self); breakUndoCoalescing()
        insertText(e.replacement, replacementRange: e.range)
        if NSMaxRange(e.selection) <= (string as NSString).length { setSelectedRange(e.selection); scrollRangeToVisible(e.selection) }
        breakUndoCoalescing()
        return true
    }
    override func keyDown(with e: NSEvent) { if let submit, [36, 76].contains(e.keyCode), e.modifierFlags.contains(.command) { submit(); return }; if (delegate as? Writer)?.route(e) == true { return }; super.keyDown(with: e) }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        let held = e.modifierFlags.intersection([.command, .control, .option])
        guard window?.firstResponder === self else { return super.performKeyEquivalent(with: e) }
        if held == .command, let w = delegate as? Writer, submit == nil {
            switch e.charactersIgnoringModifiers?.lowercased() ?? "" {
            case "f" where !e.modifierFlags.contains(.shift): w.hunt(); return true
            case "g" where w.hunting: w.leap(e.modifierFlags.contains(.shift) ? -1 : 1); return true
            default: break
            }
        }
        // Les chiffres par leur touche : sur un clavier français, ils demandent la majuscule.
        if held == [.command, .option], !mono, let n = [18: 1, 19: 2, 20: 3, 29: 0][Int(e.keyCode)] { return apply(.head(n)) }
        guard !mono, held == .command else { return super.performKeyEquivalent(with: e) }
        if let submit, [36, 76].contains(e.keyCode) { submit(); return true }
        let shift = e.modifierFlags.contains(.shift)
        switch (e.charactersIgnoringModifiers?.lowercased() ?? "", shift) {
        case ("b", false): return apply(.wrap("**", "**"))
        case ("i", false): return apply(.wrap("*", "*"))
        case ("e", false): return apply(.wrap("`", "`"))
        case ("h", true): return apply(.wrap("==", "=="))
        case ("x", true): return apply(.wrap("~~", "~~"))
        case ("l", false): (delegate as? Writer)?.tie(); return true
        case ("u", false): return apply(.format(.bullet))
        case ("j", false): return apply(.format(.number))
        case ("t", false): return apply(.format(.task))
        case ("]", false): return apply(.indent)
        case ("[", false): return apply(.outdent)
        default: return super.performKeyEquivalent(with: e)
        }
    }
    // Le composeur laisse la fenêtre recevoir les fichiers : ils deviennent des cartes, pas du texte.
    override func updateDragTypeRegistration() { if submit == nil { super.updateDragTypeRegistration() } }
    override func cancelOperation(_ sender: Any?) { if submit != nil { window?.makeFirstResponder(nil) } else { super.cancelOperation(sender) } }
    override func becomeFirstResponder() -> Bool { let ok = super.becomeFirstResponder(); if ok { focused?(true) }; return ok }
    override func resignFirstResponder() -> Bool { let ok = super.resignFirstResponder(); if ok { focused?(false) }; return ok }
    /// Une phrase choisie, puis un signe : le signe l'entoure.
    private static let pairs: [String: (String, String)] = ["*": ("*", "*"), "_": ("*", "*"), "`": ("`", "`"), "=": ("==", "=="), "~": ("~~", "~~"), "(": ("(", ")"), "[": ("[", "]"), "«": ("«\u{00A0}", "\u{00A0}»")]
    override func insertText(_ s: Any, replacementRange r: NSRange) {
        let typed = (s as? String) ?? (s as? NSAttributedString)?.string ?? "", chosen = selectedRange()
        if !mono, r.location == NSNotFound, chosen.length > 0, !hasMarkedText(), !((string as NSString).substring(with: chosen).contains("\n")) {
            if typed == "\"", manner.typo { apply(french ? .wrap("«\u{00A0}", "\u{00A0}»") : .wrap("“", "”")); return }
            if let p = Self.pairs[typed] { apply(.wrap(p.0, p.1)); return }
        }
        super.insertText(s, replacementRange: r)
        // La typographie se pose d'elle-même. ⌘Z rend le signe tapé.
        if manner.typo, !mono, r.location == NSNotFound || r.length == 0, typed.utf16.count == 1, !hasMarkedText(), !inCode(selectedRange().location), let f = Typo.fix(string as NSString, at: selectedRange().location, typed: typed, french: french) {
            breakUndoCoalescing(); super.insertText(f.text, replacementRange: f.range); breakUndoCoalescing(); return
        }
        // « [] » suivi d'une espace en début de ligne devient une case à cocher.
        guard !mono, typed == " ", !hasMarkedText() else { return }
        let ns = string as NSString, at = selectedRange().location, line = ns.lineRange(for: NSRange(location: max(0, at - 1), length: 0)).location
        let head = ns.substring(with: NSRange(location: line, length: at - line))
        guard head.range(of: "^\\s*(- )?\\[ ?[xX]?\\] $", options: .regularExpression) != nil, !head.hasPrefix("- [ ] "), !head.lowercased().hasPrefix("- [x] ") else { return }
        let done = head.lowercased().contains("x")
        super.insertText(done ? "- [x] " : "- [ ] ", replacementRange: NSRange(location: line, length: at - line))
    }
    /// La langue de ce qui s'écrit, relue de loin en loin.
    var french: Bool {
        if let f = manner.french { return f }
        let n = (string as NSString).length
        if let t = tongue, abs(t.length - n) < 160, t.length > 60 || n < 60 { return t.french }
        let at = max(0, min(selectedRange().location, n) - 700), sample = (string as NSString).substring(with: NSRange(location: at, length: min(900, n - at)))
        var french = Locale.preferredLanguages.first?.hasPrefix("fr") ?? true
        if sample.filter(\.isLetter).count > 40, let l = NLLanguageRecognizer.dominantLanguage(for: sample) { french = l == .french }
        tongue = (n, french); return french
    }
    func inCode(_ at: Int) -> Bool { codes.contains { at > $0.location && at < NSMaxRange($0) } }
    override func insertNewline(_ sender: Any?) {
        defer { if manner.centred { DispatchQueue.main.async { [weak self] in self?.centre() } } }
        if !mono, inCode(selectedRange().location) {
            // Dans du code, la ligne suivante garde son retrait.
            let ns = string as NSString, line = ns.substring(with: ns.lineRange(for: NSRange(location: selectedRange().location, length: 0)))
            super.insertText("\n" + (line.hasPrefix("```") ? "" : String(line.prefix { $0 == " " || $0 == "\t" })), replacementRange: selectedRange()); return
        }
        if !mono, cell(+1, row: true) { return }
        if mono || NSApp.currentEvent?.modifierFlags.contains(.shift) == true || !apply(.enter) { super.insertNewline(sender) }
    }
    override func insertTab(_ sender: Any?) { if mono || inCode(selectedRange().location) { insertText("    ", replacementRange: selectedRange()) } else if !cell(+1), !apply(.indent) { super.insertTab(sender) } }
    override func insertBacktab(_ sender: Any?) { if mono || (!cell(-1) && !apply(.outdent)) { super.insertBacktab(sender) } }
    override func deleteBackward(_ sender: Any?) { if mono || !apply(.backspace) { super.deleteBackward(sender) } }

    // MARK: Tableaux

    /// Lignes du tableau autour du curseur.
    private func table() -> NSRange? {
        let ns = string as NSString, line = ns.lineRange(for: selectedRange())
        guard ns.substring(with: line).hasPrefix("|") else { return nil }
        var a = line.location, b = NSMaxRange(line)
        while a > 0 { let r = ns.lineRange(for: NSRange(location: a - 1, length: 0)); if ns.substring(with: r).hasPrefix("|") { a = r.location } else { break } }
        while b < ns.length { let r = ns.lineRange(for: NSRange(location: b, length: 0)); if ns.substring(with: r).hasPrefix("|") { b = NSMaxRange(r) } else { break } }
        while b > a, ns.character(at: b - 1) == 10 { b -= 1 }
        return NSRange(location: a, length: b - a)
    }
    static func cells(_ line: String) -> [String] { var p = line.clean.components(separatedBy: "|").map(\.clean); if p.first == "" { p.removeFirst() }; if p.last == "" { p.removeLast() }; return p }
    static func align(_ rows: [[String]]) -> [String] {
        let n = rows.map(\.count).max() ?? 1
        let w = (0..<n).map { c in max(3, rows.map { r in c < r.count && !Self.isRule(r) ? r[c].count : 0 }.max() ?? 3) }
        return rows.map { r in "| " + (0..<n).map { c in isRule(r) ? String(repeating: "-", count: w[c]) : (c < r.count ? r[c] : "").padding(toLength: w[c], withPad: " ", startingAt: 0) }.joined(separator: " | ") + " |" }
    }
    static func isRule(_ r: [String]) -> Bool { !r.isEmpty && r.allSatisfy { !$0.isEmpty && $0.allSatisfy { "-:".contains($0) } } }

    /// Tab va de cellule en cellule, Entrée descend. Une rangée se crée au bout du tableau.
    private func cell(_ step: Int, row: Bool = false) -> Bool {
        guard let range = table() else { return false }
        let ns = string as NSString, caret = selectedRange().location
        var rows = ns.substring(with: range).components(separatedBy: "\n").map(Self.cells)
        let before = ns.substring(with: NSRange(location: range.location, length: caret - range.location))
        var y = before.components(separatedBy: "\n").count - 1
        var x = max(0, (before.components(separatedBy: "\n").last ?? "").filter { $0 == "|" }.count - 1)
        let n = rows.map(\.count).max() ?? 1
        if row {
            // Entrée sur une rangée vide : on sort du tableau.
            if y == rows.count - 1, rows[y].allSatisfy(\.isEmpty) { rows.removeLast(); replace(range, Self.align(rows).joined(separator: "\n") + "\n", caret: nil); return true }
            y += 1; x = 0
        } else { x += step; if x >= n { x = 0; y += 1 }; if x < 0 { x = n - 1; y -= 1 } }
        if y >= 0, y < rows.count, Self.isRule(rows[y]) { y += step }
        guard y >= 0 else { return true }
        if y >= rows.count { rows.append(Array(repeating: "", count: n)) }
        let lines = Self.align(rows)
        let lead = lines[0..<y].reduce(0) { $0 + $1.utf16.count + 1 }, parts = lines[y].components(separatedBy: "|")
        let at = lead + parts[0...min(x, parts.count - 1)].reduce(0) { $0 + $1.utf16.count + 1 } + 1
        let content = x < rows[y].count ? rows[y][x].utf16.count : 0
        replace(range, lines.joined(separator: "\n"), caret: NSRange(location: range.location + at, length: content))
        return true
    }
    /// Une retouche venue d'ailleurs que du clavier, que ⌘Z sait défaire.
    func replace(_ r: NSRange, with s: String) { guard NSMaxRange(r) <= (string as NSString).length, shouldChangeText(in: r, replacementString: s) else { return }; textStorage?.replaceCharacters(in: r, with: s); didChangeText() }
    private func replace(_ r: NSRange, _ s: String, caret: NSRange?) {
        if (string as NSString).substring(with: r) != s { insertText(s, replacementRange: r) }
        setSelectedRange(caret ?? NSRange(location: r.location + s.utf16.count, length: 0)); scrollRangeToVisible(selectedRange())
    }

    // MARK: Collage et dépôt

    override func paste(_ sender: Any?) {
        let b = NSPasteboard.general
        if let s = b.string(forType: .string) {
            if s.webURL != nil, selectedRange().length > 0, !mono { apply(.wrap("[", "](\(s.clean))")); return }
            // Venu d'une page ou d'un traitement de texte, un texte garde ses titres, ses listes et ses liens.
            if !mono, !inCode(selectedRange().location), let html = b.string(forType: .html), let rich = Paste.markdown(html) { put(rich); return }
            put(s)
        } else if let d = b.data(forType: .png) ?? b.data(forType: .tiff).flatMap({ NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }) { dropImage?(d) }
    }
    private func put(_ s: String) { breakUndoCoalescing(); super.insertText(s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"), replacementRange: selectedRange()); breakUndoCoalescing() }
    override func pasteAsPlainText(_ sender: Any?) { if let s = NSPasteboard.general.string(forType: .string) { put(s) } }
    /// Une copie emporte sa forme : du Markdown pour un éditeur, du texte mis en forme pour un mail.
    override func writeSelection(to b: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        let s = (string as NSString).substring(with: selectedRange()); guard !s.isEmpty, !mono else { return super.writeSelection(to: b, types: types) }
        b.declareTypes([.string, .html], owner: nil); b.setString(s, forType: .string); b.setString("<meta charset=\"utf-8\">" + Prose.html(s), forType: .html); return true
    }
    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { mono ? super.writablePasteboardTypes : [.string, .html] }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        if let u = (s.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first, let d = try? Data(contentsOf: u), d.imageExtension != nil { dropImage?(d); return true }
        return super.performDragOperation(s)
    }

    // MARK: Mise en forme

    func updateEmphasis() {
        let caret = selectedRange().location
        guard caret != NSNotFound, lastCaret != caret, !styling else { return }
        let ns = string as NSString, previous = lastCaret; lastCaret = caret
        for o in [previous, caret].compactMap({ $0 }) where o <= ns.length { let line = ns.lineRange(for: NSRange(location: o, length: 0)); if Self.inline.firstMatch(in: string, range: line) != nil { style(NSRange(location: o, length: 0)) } }
    }
    override func shouldChangeText(in r: NSRange, replacementString s: String?) -> Bool { if let s { dirty = NSRange(location: r.location, length: s.utf16.count) }; return super.shouldChangeText(in: r, replacementString: s) }
    override func didChangeText() { super.didChangeText(); let d = dirty; dirty = nil; style(d); measure() }

    func style(_ part: NSRange? = nil) {
        guard let storage = textStorage, !styling, !hasMarkedText() else { return }
        styling = true; defer { styling = false }
        let ns = storage.string as NSString
        var part = part
        // Un bloc de code qui s'ouvre ou se ferme change tout ce qui le suit.
        if !mono, !codes.isEmpty || storage.string.contains("```") { let now = Self.fences(ns); if now.count != codes.count || now.last.map({ NSMaxRange($0) == ns.length }) != codes.last.map({ NSMaxRange($0) == ns.length }) { part = nil }; codes = now }
        var span = part.flatMap { NSMaxRange($0) <= ns.length ? ns.lineRange(for: $0) : nil } ?? NSRange(location: 0, length: ns.length)
        for c in codes where NSIntersectionRange(c, span).length > 0 || NSLocationInRange(span.location, c) { span = NSUnionRange(span, c) }
        let font = mono ? NoteFace.mono.ns(pointSize - 3) : face.ns(pointSize), soft = ink.withAlphaComponent(0.55)
        let normal = NSMutableParagraphStyle(); normal.lineSpacing = pointSize * cut.leading; normal.paragraphSpacing = mono ? 0 : pointSize * cut.gap
        let base: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink, .paragraphStyle: normal]
        storage.beginEditing(); storage.setAttributes(base, range: span)
        defer { storage.endEditing(); if selectedRange().length == 0 { typingAttributes = base }; needsDisplay = true }
        if mono { for (r, c) in CodeInk.runs(ns.substring(with: span)) { storage.addAttribute(.foregroundColor, value: c, range: NSRange(location: span.location + r.location, length: r.length)) }; return }
        var i = span.location
        while i < NSMaxRange(span) {
            var end = 0, stop = 0
            ns.getLineStart(nil, end: &end, contentsEnd: &stop, for: NSRange(location: i, length: 0))
            guard end > i else { break }
            if let c = codes.first(where: { NSLocationInRange(i, $0) }) { paint(code: c, in: storage, ns); i = max(end, NSMaxRange(c)); continue }
            let line = NSRange(location: i, length: stop - i); defer { i = end }
            if line.length == 0 { continue }
            let raw = ns.substring(with: line)
            if let m = Self.picture.firstMatch(in: raw, range: NSRange(location: 0, length: line.length)) {
                let p = NSMutableParagraphStyle(), h = height(of: (raw as NSString).substring(with: m.range(at: 1)))
                p.minimumLineHeight = h + 14; p.maximumLineHeight = h + 14; p.paragraphSpacing = 10
                storage.addAttributes([.paragraphStyle: p, .foregroundColor: NSColor.clear, .font: NoteFace.mono.ns(1)], range: line); continue
            }
            if raw.hasPrefix("|") {
                let p = normal.mutableCopy() as! NSMutableParagraphStyle; p.paragraphSpacing = 0; p.lineBreakMode = .byClipping
                let rule = Self.isRule(Self.cells(raw))
                storage.addAttributes([.font: NoteFace.mono.ns(rule ? 4 : pointSize - 3), .foregroundColor: rule ? NSColor.clear : ink, .paragraphStyle: p], range: line)
                for (o, c) in raw.utf16.enumerated() where c == 124 { storage.addAttribute(.foregroundColor, value: NSColor.clear, range: NSRange(location: line.location + o, length: 1)) }
                continue
            }
            // La légende d'un tableau se reconnaît à ses deux points, qui s'effacent.
            if raw.hasPrefix(": "), raw.count > 2, label != nil || i > 0 && ns.character(at: ns.lineRange(for: NSRange(location: i - 1, length: 0)).location) == 124 {
                let here = selectedRange().location, open = here >= line.location && here <= line.location + 2 && window?.firstResponder === self
                storage.addAttributes([.font: NSFontManager.shared.convert(NoteFace.serif.ns(pointSize * 0.94), toHaveTrait: .italicFontMask), .foregroundColor: soft], range: line); if !open { storage.addAttributes([.font: NSFont.systemFont(ofSize: 0.1), .foregroundColor: NSColor.clear], range: NSRange(location: line.location, length: 2)) }
            }
            if raw == "---" { storage.addAttribute(.foregroundColor, value: NSColor.clear, range: line); continue }
            let row = Outline.Row(raw), prefix = NSRange(location: i, length: row.length), content = NSRange(location: i + row.length, length: line.length - row.length)
            if row.style != .paragraph {
                let p = normal.mutableCopy() as! NSMutableParagraphStyle
                p.firstLineHeadIndent = CGFloat(row.depth) * pointSize * 1.36
                let width = pointSize * (row.style == .heading ? 0.02 : row.style == .number ? max(1.6, CGFloat(row.marker.count) * 0.56) : cut.list)
                p.headIndent = p.firstLineHeadIndent + width
                if row.style == .heading { p.paragraphSpacingBefore = i == 0 ? 0 : pointSize * cut.above; p.lineSpacing = 2 }
                storage.addAttribute(.paragraphStyle, value: p, range: line)
                // La marque occupe une colonne étroite et constante. Son dessin est fait à part.
                let tiny = NoteFace.mono.ns(1), advance = (ns.substring(with: prefix) as NSString).size(withAttributes: [.font: tiny]).width
                storage.addAttributes([.foregroundColor: NSColor.clear, .font: tiny, .kern: (width - advance) / CGFloat(max(prefix.length, 1))], range: prefix)
                if row.style == .heading { storage.addAttribute(.font, value: face.ns(pointSize * cut.heads[min(2, max(0, row.marker.filter { $0 == "#" }.count - 1))], .semibold), range: content) }
                else if row.style == .quote { storage.addAttributes([.font: NSFontManager.shared.convert(NoteFace.serif.ns(pointSize * 1.06), toHaveTrait: .italicFontMask), .foregroundColor: soft], range: content) }
                else if row.completed { storage.addAttributes([.strikethroughStyle: 1, .strikethroughColor: soft, .foregroundColor: soft], range: content) }
                if content.length == 0 { p.minimumLineHeight = ceil(pointSize * 1.3); storage.addAttribute(.paragraphStyle, value: p.copy(), range: line) }
            }
            let caret = selectedRange().location
            for m in Self.inline.matches(in: storage.string, range: content) {
                let r = m.range, s = ns.substring(with: r), near = caret >= r.location && caret <= NSMaxRange(r) && window?.firstResponder === self
                func hide(_ at: Int, _ n: Int) { storage.addAttributes([.font: NSFont.systemFont(ofSize: near ? pointSize * 0.7 : 0.1), .foregroundColor: near ? soft : NSColor.clear], range: NSRange(location: at, length: n)) }
                if s.hasPrefix("[[") {
                    let inner = s.dropFirst(2).dropLast(2), bar = inner.firstIndex(of: "|"), id = bar.map { String(inner[inner.index(after: $0)...]) } ?? ""
                    storage.addAttributes([.foregroundColor: flame, .jump: "card:" + (id.isEmpty ? String(inner) : id), .cursor: NSCursor.pointingHand], range: r)
                    hide(r.location, 2); let tail = 2 + (bar == nil ? 0 : id.utf16.count + 1)
                    storage.addAttributes([.font: NSFont.systemFont(ofSize: 0.1), .foregroundColor: NSColor.clear], range: NSRange(location: NSMaxRange(r) - tail, length: tail)); continue
                }
                if s.hasPrefix("[#") || s.hasPrefix("["), !s.hasPrefix("[["), !s.contains("](") {
                    // L'appel tel qu'écrit s'efface ; son dernier signe s'élargit à la mesure de ce qui se lira.
                    guard !(near && caret > r.location && caret < NSMaxRange(r)), let said = label?(s) else { storage.addAttributes([.foregroundColor: flame], range: r); continue }
                    let w = (said as NSString).size(withAttributes: [.font: pill]).width + pointSize * 0.62
                    storage.addAttributes([.font: NSFont.systemFont(ofSize: 0.1), .foregroundColor: NSColor.clear], range: r); storage.addAttributes([.kern: min(w, column - 20), .pill: said], range: NSRange(location: NSMaxRange(r) - 1, length: 1)); continue
                }
                if s.hasPrefix("^"), !s.hasPrefix("^[") || s.hasPrefix("~"), !s.hasPrefix("~~") {
                    storage.addAttributes([.font: face.ns(pointSize * 0.68), .baselineOffset: s.hasPrefix("^") ? pointSize * 0.34 : -pointSize * 0.14], range: NSRange(location: r.location + 1, length: r.length - 2)); hide(r.location, 1); hide(NSMaxRange(r) - 1, 1); continue
                }
                if s.hasPrefix("^[") {
                    // Une note de bas de page se tient en retrait, à sa place dans la phrase.
                    storage.addAttributes([.font: face.ns(pointSize * 0.8), .foregroundColor: flame.withAlphaComponent(0.9), .backgroundColor: flame.withAlphaComponent(0.09)], range: r)
                    hide(r.location, 2); hide(NSMaxRange(r) - 1, 1); if r.location > 0 { storage.addAttribute(.kern, value: pointSize * 0.22, range: NSRange(location: r.location - 1, length: 1)) }; storage.addAttribute(.kern, value: pointSize * 0.14, range: NSRange(location: NSMaxRange(r) - 1, length: 1)); continue
                }
                if s.hasPrefix("http") { storage.addAttributes([.foregroundColor: flame, .jump: s, .cursor: NSCursor.pointingHand], range: r); continue }
                if s.hasPrefix("["), let mid = s.range(of: "](") {
                    let head = s[..<mid.lowerBound].utf16.count
                    storage.addAttributes([.foregroundColor: flame, .jump: String(s[mid.upperBound...].dropLast()), .cursor: NSCursor.pointingHand], range: r)
                    hide(r.location, 1); hide(r.location + head, r.length - head); continue
                }
                let n = ["**", "~~", "=="].contains { s.hasPrefix($0) } ? 2 : 1
                if s.hasPrefix("**") { storage.addAttribute(.font, value: face.ns(pointSize, .bold), range: r) }
                else if s.hasPrefix("*") { storage.addAttribute(.font, value: NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask), range: r) }
                else if s.hasPrefix("~~") { storage.addAttribute(.strikethroughStyle, value: 1, range: r) }
                else if s.hasPrefix("==") { storage.addAttribute(.backgroundColor, value: NSColor(Color(hex: "#F9C846")).withAlphaComponent(0.42), range: r) }
                else { storage.addAttributes([.font: NoteFace.mono.ns(pointSize - 2), .backgroundColor: ink.withAlphaComponent(0.07)], range: r) }
                hide(r.location, n); hide(NSMaxRange(r) - n, n)
            }
        }
    }
    /// Le correcteur ne souligne pas le code d'un appel ou d'un lien, que personne ne voit.
    override func setSpellingState(_ value: Int, range: NSRange) {
        if value != 0, let s = textStorage, range.location < s.length, let f = s.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont, f.pointSize < 1 { return }; super.setSpellingState(value, range: range)
    }
    private var pill: NSFont { face.ns(pointSize * 0.86) }
    /// Les appels et les renvois, dessinés à la place de leur code.
    private func pills(_ dirty: NSRect) {
        guard !mono, label != nil, let storage = textStorage, storage.length > 0, let l = layoutManager, let c = textContainer else { return }
        let o = textContainerOrigin, chars = l.characterRange(forGlyphRange: l.glyphRange(forBoundingRect: dirty.offsetBy(dx: -o.x, dy: -o.y), in: c), actualGlyphRange: nil)
        storage.enumerateAttribute(.pill, in: chars) { v, r, _ in
            guard let said = v as? String else { return }
            let g = l.glyphIndexForCharacter(at: r.location), f = l.lineFragmentRect(forGlyphAt: g, effectiveRange: nil), at = l.location(forGlyphAt: g), size = (said as NSString).size(withAttributes: [.font: pill]), lost = said.hasSuffix("?") || said == "renvoi perdu", tone = lost ? NSColor.systemRed : flame
            let box = NSRect(x: f.minX + at.x + o.x + pointSize * 0.06, y: f.minY + at.y + o.y - pointSize * 0.88, width: size.width + pointSize * 0.5, height: pointSize * 1.2)
            tone.withAlphaComponent(0.1).setFill(); NSBezierPath(roundedRect: box, xRadius: pointSize * 0.3, yRadius: pointSize * 0.3).fill()
            (said as NSString).draw(at: NSPoint(x: box.minX + pointSize * 0.25, y: f.minY + at.y + o.y - pill.ascender), withAttributes: [.font: pill, .foregroundColor: tone])
        }
    }
    /// Les blocs de code, d'une barrière à l'autre.
    static func fences(_ ns: NSString) -> [NSRange] {
        var out: [NSRange] = [], open: Int?, i = 0
        while i < ns.length {
            let line = ns.lineRange(for: NSRange(location: i, length: 0))
            if line.length > 2, ns.character(at: i) == 96, ns.character(at: i + 1) == 96, ns.character(at: i + 2) == 96 { if let o = open { out.append(NSRange(location: o, length: NSMaxRange(line) - o)); open = nil } else { open = i } }
            i = NSMaxRange(line)
        }
        if let o = open { out.append(NSRange(location: o, length: ns.length - o)) }
        return out
    }
    private func paint(code r: NSRange, in storage: NSTextStorage, _ ns: NSString) {
        let p = NSMutableParagraphStyle(); p.lineSpacing = pointSize * 0.2; p.firstLineHeadIndent = pointSize * 0.8; p.headIndent = pointSize * 0.8; p.tailIndent = -pointSize * 0.8
        storage.addAttributes([.font: NoteFace.mono.ns(pointSize - 3), .foregroundColor: ink, .paragraphStyle: p], range: r)
        // Sur papier clair, les mêmes couleurs s'assombrissent. Le ton se lit dans l'apparence de la feuille, pas dans celle du Mac.
        var night = false; effectiveAppearance.performAsCurrentDrawingAppearance { night = ink.brightnessComponentSafe > 0.6 }
        for (q, c) in CodeInk.runs(ns.substring(with: r)) { guard let c = night ? c : CodeInk.day(c) else { continue }; storage.addAttribute(.foregroundColor, value: c, range: NSRange(location: r.location + q.location, length: q.length)) }
        // Les barrières elles-mêmes se font oublier.
        for at in [r.location, ns.lineRange(for: NSRange(location: max(r.location, NSMaxRange(r) - 1), length: 0)).location] { let line = ns.lineRange(for: NSRange(location: at, length: 0)); if ns.substring(with: line).hasPrefix("```") { storage.addAttributes([.font: NoteFace.mono.ns(pointSize * 0.55), .foregroundColor: ink.withAlphaComponent(0.3)], range: line) } }
    }
    private func image(_ file: String) -> NSImage? {
        if let hit = pictures[file] { return hit }
        guard let cg = Eye.thumbnail(Store.locate(file, ImageBank.shared.media), 1400) else { return nil }
        let i = NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2)); pictures[file] = i; return i
    }
    private func height(of file: String) -> CGFloat { guard let i = image(file) else { return 40 }; let w = min(column - 10, max(260, i.size.width)); return min(460, w * i.size.height / max(1, i.size.width)) }

    // MARK: Dessin des marques

    private enum Mark { case row(Outline.Row), picture(String), rule, table(Bool) }
    private func marks(in rect: NSRect, _ visit: (Mark, NSRect, Int) -> Void) {
        guard !mono, let layout = layoutManager, let box = textContainer, !string.isEmpty else { return }
        let ns = string as NSString, o = textContainerOrigin
        let chars = layout.characterRange(forGlyphRange: layout.glyphRange(forBoundingRect: rect.offsetBy(dx: -o.x, dy: -o.y), in: box), actualGlyphRange: nil)
        guard chars.location < ns.length else { return }
        var i = ns.lineRange(for: NSRange(location: chars.location, length: 0)).location
        while i < min(ns.length, NSMaxRange(chars)) {
            let line = ns.lineRange(for: NSRange(location: i, length: 0)); if line.length == 0 { break }
            defer { i = NSMaxRange(line) }
            if inCode(i) || codes.contains(where: { $0.location == i }) { continue }
            let raw = ns.substring(with: line).trimmingCharacters(in: .newlines), f = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: i), effectiveRange: nil).offsetBy(dx: o.x, dy: o.y)
            if let m = Self.picture.firstMatch(in: raw, range: NSRange(location: 0, length: raw.utf16.count)) { visit(.picture((raw as NSString).substring(with: m.range(at: 1))), f, i); continue }
            if raw == "---" { visit(.rule, f, i); continue }
            if raw.hasPrefix("|") { visit(.table(Self.isRule(Self.cells(raw))), f, i); continue }
            let row = Outline.Row(raw); if !row.style.isList, row.style != .quote { continue }
            let used = layout.lineFragmentUsedRect(forGlyphAt: layout.glyphIndexForCharacter(at: i), effectiveRange: nil).offsetBy(dx: o.x, dy: o.y), side = pointSize * 0.98
            let line1 = min(used.height, max(pointSize * 1.3, layout.defaultLineHeight(for: face.ns(pointSize))))
            visit(.row(row), CGRect(x: o.x + box.lineFragmentPadding + CGFloat(row.depth) * pointSize * 1.36, y: used.minY + (line1 - side) / 2, width: side, height: side), i)
        }
    }
    // MARK: Une ligne au centre, un paragraphe à la fois

    /// Le rectangle du curseur, y compris sur la ligne vide qui termine le texte.
    func caretRect() -> NSRect {
        guard let l = layoutManager, let c = textContainer else { return .zero }
        let n = (string as NSString).length, at = min(selectedRange().location, n), o = textContainerOrigin
        if at == n, l.extraLineFragmentTextContainer != nil || n == 0 { let r = l.extraLineFragmentRect; return NSRect(x: r.minX + o.x, y: r.minY + o.y, width: 1, height: max(r.height, pointSize)) }
        var r = l.boundingRect(forGlyphRange: l.glyphRange(forCharacterRange: NSRange(location: max(0, at == n ? at - 1 : at), length: 1), actualCharacterRange: nil), in: c); if at == n { r.origin.x = r.maxX }; r.size.width = 1
        return r.offsetBy(dx: o.x, dy: o.y)
    }
    override func scrollRangeToVisible(_ r: NSRange) { if manner.centred, r.length == 0, NSEvent.pressedMouseButtons == 0 { centre() } else { super.scrollRangeToVisible(r) } }
    func centre() {
        guard manner.centred, let s = enclosingScrollView, NSEvent.pressedMouseButtons == 0 else { return }
        let clip = s.contentView, y = min(max(0, caretRect().midY - s.bounds.height * 0.46), max(0, frame.height + s.contentInsets.bottom - clip.bounds.height))
        guard abs(y - clip.bounds.minY) > 2 else { return }
        NSAnimationContext.runAnimationGroup { a in a.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.16; a.timingFunction = CAMediaTimingFunction(name: .easeOut); clip.animator().setBoundsOrigin(NSPoint(x: 0, y: y)) }
        s.reflectScrolledClipView(clip)
    }
    /// Le paragraphe où l'on écrit garde son encre, les autres s'effacent.
    private func lit() -> NSRect? {
        guard manner.spot, window?.firstResponder === self, let l = layoutManager, let c = textContainer else { return nil }
        let ns = string as NSString, r = ns.paragraphRange(for: selectedRange())
        guard r.length > 0 else { return caretRect() }
        let b = l.boundingRect(forGlyphRange: l.glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: c).offsetBy(dx: 0, dy: textContainerOrigin.y)
        return NSRect(x: 0, y: b.minY, width: bounds.width, height: b.height)
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let r = lit(), let g = NSGraphicsContext.current?.cgContext else { ink(dirtyRect); return }
        for (area, alpha) in [(NSRect(x: 0, y: -100, width: bounds.width, height: r.minY + 100), 0.26), (r, 1), (NSRect(x: 0, y: r.maxY, width: bounds.width, height: max(0, bounds.height + 100 - r.maxY)), 0.26)] {
            let part = area.intersection(dirtyRect); if part.isEmpty { continue }
            g.saveGState(); g.clip(to: part); g.setAlpha(alpha); ink(part); g.restoreGState()
        }
    }
    private func ink(_ dirtyRect: NSRect) {
        // Le fond d'un bloc de code, d'un seul tenant sous toutes ses lignes.
        if !mono, let l = layoutManager, let c = textContainer {
            for r in codes where NSMaxRange(r) <= (string as NSString).length {
                let b = l.boundingRect(forGlyphRange: l.glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: c), box = NSRect(x: textContainerOrigin.x + 5, y: b.minY + textContainerOrigin.y - 2, width: column - 10, height: b.height)
                if box.intersects(dirtyRect) { ink.withAlphaComponent(0.05).setFill(); NSBezierPath(roundedRect: box, xRadius: 10, yRadius: 10).fill() }
            }
        }
        super.draw(dirtyRect); pills(dirtyRect)
        let soft = ink.withAlphaComponent(0.5)
        marks(in: dirtyRect) { mark, box, _ in
            switch mark {
            case .picture(let file):
                guard let i = image(file) else { return }
                let h = height(of: file), w = min(column - 10, h * i.size.width / max(1, i.size.height)), r = NSRect(x: box.minX + 5, y: box.minY + 6, width: w, height: h)
                NSGraphicsContext.saveGraphicsState(); NSBezierPath(roundedRect: r, xRadius: 10, yRadius: 10).addClip(); i.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue]); NSGraphicsContext.restoreGraphicsState()
            case .rule: soft.withAlphaComponent(0.25).setFill(); NSRect(x: box.minX + 5, y: box.midY, width: column - 10, height: 1).fill()
            case .table(let rule): soft.withAlphaComponent(rule ? 0.5 : 0.16).setFill(); NSRect(x: box.minX + 5, y: rule ? box.midY : box.maxY - 1, width: column - 10, height: 1).fill()
            case .row(let row):
                switch row.style {
                case .task:
                    let b = box.insetBy(dx: 0.8, dy: 0.8), path = NSBezierPath(ovalIn: b)
                    if row.completed {
                        flame.setFill(); path.fill(); NSColor.white.setStroke()
                        let t = NSBezierPath(); t.move(to: NSPoint(x: b.minX + b.width * 0.28, y: b.minY + b.height * 0.53)); t.line(to: NSPoint(x: b.minX + b.width * 0.44, y: b.minY + b.height * 0.68)); t.line(to: NSPoint(x: b.minX + b.width * 0.73, y: b.minY + b.height * 0.34)); t.lineWidth = b.width * 0.11; t.lineCapStyle = .round; t.lineJoinStyle = .round; t.stroke()
                    } else { soft.setStroke(); path.lineWidth = 1.4; path.stroke() }
                case .number: ("\(row.number)." as NSString).draw(at: NSPoint(x: box.minX, y: box.minY - 1), withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: pointSize * 0.86, weight: .medium), .foregroundColor: soft])
                case .quote: flame.setFill(); NSBezierPath(roundedRect: NSRect(x: box.minX, y: box.minY - 3, width: 2.5, height: box.height + 6), xRadius: 1.2, yRadius: 1.2).fill()
                default:
                    let d = pointSize * 0.31, b = NSRect(x: box.minX + pointSize * 0.3, y: box.midY - d / 2, width: d, height: d)
                    if row.depth % 2 == 0 { flame.setFill(); NSBezierPath(ovalIn: b).fill() } else { flame.setStroke(); let p = NSBezierPath(ovalIn: b); p.lineWidth = 1.3; p.stroke() }
                }
            }
        }
    }
    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        var hit: Int?
        marks(in: visibleRect) { m, box, i in if case .row(let r) = m, r.style == .task, box.insetBy(dx: -5, dy: -5).contains(p) { hit = i } }
        if let hit { let was = selectedRange(); apply(.toggle, range: NSRange(location: hit, length: 0)); setSelectedRange(was); return }
        let i = characterIndexForInsertion(at: p)
        // Une pastille s'ouvre d'un clic : son code se montre, prêt à recevoir une page.
        if e.clickCount == 1, let l = layoutManager, let c = textContainer, let storage = textStorage, storage.length > 0 {
            let q = NSPoint(x: p.x - textContainerOrigin.x, y: p.y - textContainerOrigin.y), k = l.characterIndexForGlyph(at: l.glyphIndex(for: q, in: c))
            if k < storage.length, storage.attribute(.pill, at: k, effectiveRange: nil) != nil { window?.makeFirstResponder(self); setSelectedRange(NSRange(location: k, length: 0)); return }
        }
        if e.clickCount == 1, i > 0, i < (string as NSString).length, let to = textStorage?.attribute(.jump, at: i, effectiveRange: nil) as? String, textStorage?.attribute(.jump, at: i - 1, effectiveRange: nil) != nil { follow?(to); return }
        super.mouseDown(with: e)
    }
}
private extension NSColor { var brightnessComponentSafe: CGFloat { usingColorSpace(.sRGB)?.brightnessComponent ?? 0 } }
extension CodeInk {
    static func runs(_ s: String) -> [(NSRange, NSColor)] {
        let a = NSAttributedString(paint(s)); var out: [(NSRange, NSColor)] = []
        a.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: a.length)) { v, r, _ in if let c = v as? NSColor { out.append((r, c)) } }
        return out
    }
}
