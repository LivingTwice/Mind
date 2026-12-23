import Foundation

/// Un texte écrit dans Mind, compris une fois pour toutes : la copie, l'EPUB et le PDF partent d'ici.
enum Prose {
    struct Run: Equatable {
        var text: String, bold = false, italic = false, code = false, strike = false, mark = false, href = ""
        /// Un exposant ou un indice.
        var sup = false, sub = false
        /// Un appel à une source ou un renvoi, tels qu'écrits. L'ouvrage les résout avant de s'imprimer.
        var cite = "", ref = ""
        /// Une note de bas de page, rangée à l'endroit où elle s'appelle.
        var note: [Run]?
        /// Son numéro, une fois l'ouvrage résolu.
        var index = 0
    }
    struct Item: Equatable { enum Mark: Equatable { case bullet, number(Int), task(Bool) }; var depth = 0, mark = Mark.bullet, runs: [Run] = [] }
    enum Piece: Equatable { case heading(Int, [Run]), paragraph([Run]), quote([[Run]]), list([Item]), code(String), image(String, [Run]), rule, table([[[Run]]]), gap
        /// La légende du tableau qui suit, un endroit où mène un renvoi, une entrée de bibliographie ou de glossaire en retrait.
        case caption([Run]), anchor(String), entry([Run]) }

    private static let marks = try! NSRegularExpression(pattern: #"\^\[((?:[^\[\]]|\[[^\]]*\](?:\([^)]*\))?)+)\]|\[\[([^\]|\n]+)(?:\|[^\]\n]*)?\]\]|\[([^\]\n]+)\]\((https?://[^\s)]+)\)|`([^`\n]+)`|\*\*(?=\S)(.+?\*?)(?<=\S)\*\*|(?<![\*\w])\*(?=[^\s*])([^*\n]*?[^\s*])\*(?![\*\w])|(?<![_\w])_(?=\S)([^_\n]*?\S)_(?![_\w])|~~(?=\S)(.+?)~~|==(?=\S)(.+?)==|(https?://[^\s)\]»”]+[^\s)\]»”.,;:!?…])|\[((?:[^\[\]\n@]*[\s;])?-?@[^\[\]\n]+)\](?!\()|\[#((?:fig|tab|sec|chap):[^\]\n]+)\]|\^([^\^\s\[\]]{1,24})\^|(?<!~)~([^~\s]{1,24})~(?!~)"#)

    static func runs(_ s: String, _ style: Run = Run(text: "")) -> [Run] {
        let ns = s as NSString; var out: [Run] = [], at = 0
        func add(_ t: String, _ change: (inout Run) -> Void = { _ in }) { guard !t.isEmpty else { return }; var r = style; r.text = t; r.note = nil; change(&r); if let l = out.last, l.note == nil, r.note == nil, { var a = l; a.text = ""; var b = r; b.text = ""; return a == b }() { out[out.count - 1].text += t } else { out.append(r) } }
        for m in marks.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            add(ns.substring(with: NSRange(location: at, length: m.range.location - at))); at = NSMaxRange(m.range)
            func g(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i)) }
            func deeper(_ t: String, _ change: (inout Run) -> Void) { var r = style; change(&r); out += runs(t, r) }
            if let t = g(1) { var r = style; r.text = ""; r.note = runs(t.clean); out.append(r) }
            else if let t = g(2) { add(t) }
            else if let t = g(3), let u = g(4) { deeper(t) { $0.href = u } }
            else if let t = g(5) { add(t) { $0.code = true } }
            else if let t = g(6) { deeper(t) { $0.bold = true } }
            else if let t = g(7) ?? g(8) { deeper(t) { $0.italic.toggle() } }
            else if let t = g(9) { deeper(t) { $0.strike = true } }
            else if let t = g(10) { deeper(t) { $0.mark = true } }
            else if let t = g(11) { add(t) { $0.href = t } }
            else if let t = g(12) { if Cite.read(t).isEmpty { add("[" + t + "]") } else { add("[" + t + "]") { $0.cite = t } } }
            else if let t = g(13) { add("[#" + t + "]") { $0.ref = t } }
            else if let t = g(14) { add(t) { $0.sup = true } }
            else if let t = g(15) { add(t) { $0.sub = true } }
        }
        add(ns.substring(from: at))
        return out
    }
    static func plain(_ r: [Run]) -> String { r.filter { $0.note == nil }.map(\.text).joined() }

    /// `gaps` garde les lignes vides : elles séparent les strophes d'un poème.
    static func pieces(_ text: String, gaps: Bool = false) -> [Piece] {
        var out: [Piece] = [], code: [String]?, items: [Item] = [], quotes: [[Run]] = [], rows: [[[Run]]] = []
        func flush() {
            if !items.isEmpty { out.append(.list(items)); items = [] }
            if !quotes.isEmpty { out.append(.quote(quotes)); quotes = [] }
            if !rows.isEmpty { out.append(.table(rows)); rows = [] }
        }
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            if raw.hasPrefix("```") { if let c = code { out.append(.code(c.joined(separator: "\n"))); code = nil } else { flush(); code = [] }; continue }
            if code != nil { code!.append(raw); continue }
            let line = raw.clean
            if line.isEmpty { if !quotes.isEmpty || !rows.isEmpty { flush() }; if gaps, let l = out.last, l != .gap { flush(); out.append(.gap) }; continue }
            if ["---", "***", "* * *", "⁂", "___"].contains(line) { flush(); out.append(.rule); continue }
            if let m = line.matches("^!\\[([^\\]]*)\\]\\(media:([^)]+)\\)$").first { flush(); out.append(.image(m[2], runs(m[1]))); continue }
            if line.hasPrefix("|") {
                if rows.isEmpty { flush() }
                let cells = cells(line); if !cells.allSatisfy({ !$0.isEmpty && $0.allSatisfy { "-:".contains($0) } }) { rows.append(cells.map { runs($0) }) }
                continue
            }
            // « : Légende » sous un tableau, ou juste au-dessus, est la sienne.
            if line.hasPrefix(": "), line.count > 2 { flush(); let c = Piece.caption(runs(String(line.dropFirst(2)).clean)); if case .table? = out.last { out.insert(c, at: out.count - 1) } else { out.append(c) }; continue }
            let row = Outline.Row(raw)
            switch row.style {
            case .heading: flush(); out.append(.heading(min(6, row.marker.filter { $0 == "#" }.count), runs(row.text.clean)))
            case .quote: if quotes.isEmpty { flush() }; quotes.append(runs(row.text.clean))
            case .bullet, .number, .task: if items.isEmpty { flush() }; items.append(Item(depth: row.depth, mark: row.style == .number ? .number(row.number) : row.style == .task ? .task(row.completed) : .bullet, runs: runs(row.text.clean)))
            case .paragraph: flush(); out.append(.paragraph(runs(line)))
            }
        }
        if let c = code { out.append(.code(c.joined(separator: "\n"))) }
        flush()
        // Sans tableau à légender, une ligne qui commence par deux points reste une phrase.
        for i in out.indices { if case .caption(let r) = out[i] { if i + 1 < out.count, case .table = out[i + 1] { continue }; out[i] = .paragraph([Run(text: ": ")] + r) } }
        return out
    }
    static func cells(_ line: String) -> [String] { var p = line.clean.components(separatedBy: "|").map(\.clean); if p.first == "" { p.removeFirst() }; if p.last == "" { p.removeLast() }; return p }

    // MARK: HTML

    static func escape(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;") }
    /// Le HTML d'une copie. Le livre a le sien, plus riche.
    static func html(_ text: String) -> String { pieces(text).map { html($0) }.joined(separator: "\n") }
    static func html(_ runs: [Run], note: ((Run) -> String)? = nil) -> String {
        runs.map { r in
            if let n = r.note { return note?(r) ?? " (\(html(n)))" }
            var s = escape(r.text).replacingOccurrences(of: "\u{2028}", with: "<br/>")
            if r.sup { s = "<sup>\(s)</sup>" }; if r.sub { s = "<sub>\(s)</sub>" }; if r.code { s = "<code>\(s)</code>" }; if r.mark { s = "<mark>\(s)</mark>" }; if r.strike { s = "<s>\(s)</s>" }; if r.italic { s = "<em>\(s)</em>" }; if r.bold { s = "<strong>\(s)</strong>" }
            return r.href.isEmpty ? s : "<a href=\"\(escape(r.href))\">\(s)</a>"
        }.joined()
    }
    static func html(_ p: Piece, image: (String, [Run]) -> String = { _, _ in "" }, note: ((Run) -> String)? = nil) -> String {
        switch p {
        case .heading(let n, let r): "<h\(n)>\(html(r, note: note))</h\(n)>"
        case .paragraph(let r): "<p>\(html(r, note: note))</p>"
        case .quote(let q): "<blockquote>" + q.map { "<p>\(html($0, note: note))</p>" }.joined() + "</blockquote>"
        case .code(let s): "<pre><code>\(escape(s))</code></pre>"
        case .image(let f, let c): image(f, c)
        case .rule: "<hr/>"
        case .gap: ""
        case .anchor(let id): "<a id=\"\(escape(id))\"></a>"
        case .caption(let r): "<p class=\"caption\">\(html(r, note: note))</p>"
        case .entry(let r): "<p class=\"entry\">\(html(r, note: note))</p>"
        case .table(let rows): "<table>" + rows.enumerated().map { i, r in "<tr>" + r.map { i == 0 ? "<th>\(html($0, note: note))</th>" : "<td>\(html($0, note: note))</td>" }.joined() + "</tr>" }.joined() + "</table>"
        case .list(let items): lists(items, note)
        }
    }
    private static func lists(_ items: [Item], _ note: ((Run) -> String)?) -> String {
        // Des listes imbriquées correctes : un niveau s'ouvre dans l'élément qui le précède.
        var s = "", open: [(depth: Int, tag: String)] = []
        for i in items {
            let tag = { if case .number = i.mark { return "ol" }; return "ul" }()
            while let l = open.last, l.depth > i.depth || l.depth == i.depth && l.tag != tag { s += "</li></\(l.tag)>"; open.removeLast() }
            if let l = open.last, l.depth == i.depth { s += "</li>" } else {
                var start = ""; if case .number(let n) = i.mark, n > 1 { start = " start=\"\(n)\"" }
                s += "<\(tag)\(start)>"; open.append((i.depth, tag))
            }
            let box: String = { if case .task(let d) = i.mark { return d ? "☑ " : "☐ " }; return "" }()
            s += "<li>" + box + html(i.runs, note: note)
        }
        while let l = open.popLast() { s += "</li></\(l.tag)>" }
        return s
    }
}

/// Ce que l'on colle depuis une page, un mail ou un traitement de texte garde sa forme, en Markdown.
enum Paste {
    private struct Style: Equatable { var bold = false, italic = false, code = false, strike = false, mark = false, href = "" }
    static func markdown(_ html: String) -> String? {
        // Un éditeur de code colle des couleurs, pas une mise en forme.
        if html.range(of: "vscode|font-family:[^;\"]*(Menlo|Monaco|Consolas|monospace)[^;\"]*;[^>]*white-space:\\s*pre", options: [.regularExpression, .caseInsensitive]) != nil { return nil }
        let s = Array(html.unicodeScalars), n = s.count
        var out: [String] = [], runs: [(String, Style)] = [], stack: [(tag: String, style: Style)] = [], style = Style(), lists: [(ordered: Bool, n: Int)] = [], quote = 0, head = 0, pre = 0, mute = 0, mark = "", cells: [String]?, first = false, rich = false, text = "", gap = false
        func push() { guard !text.isEmpty else { return }; text = text.decoded; if let l = runs.last, l.1 == style { runs[runs.count - 1].0 += text } else { runs.append((text, style)) }; text = "" }
        func inline() -> String {
            push(); defer { runs = []; gap = false }
            return runs.map { t, st in
                if st == Style() || t.clean.isEmpty { return t }
                rich = true
                let lead = String(t.prefix { $0.isWhitespace }), trail = String(t.reversed().prefix { $0.isWhitespace }.reversed()); var m = t.clean
                if st.code { m = "`\(m)`" } else { if st.mark { m = "==\(m)==" }; if st.strike { m = "~~\(m)~~" }; if st.italic { m = "*\(m)*" }; if st.bold, head == 0 { m = "**\(m)**" } }
                if !st.href.isEmpty { m = m == st.href ? m : "[\(m)](\(st.href))" }
                return lead + m + trail
            }.joined()
        }
        func flush() {
            if pre > 0 { return }
            let t = inline().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return }
            if cells != nil { cells![cells!.count - 1] += (cells!.last!.isEmpty ? "" : " ") + t.replacingOccurrences(of: "\n", with: " "); return }
            let lead = head > 0 ? String(repeating: "#", count: head) + " " : !mark.isEmpty ? String(repeating: "  ", count: max(0, lists.count - 1)) + mark : quote > 0 ? "> " : ""
            if !lead.isEmpty { rich = true }
            out += t.components(separatedBy: "\n").enumerated().map { i, l in (i == 0 || quote > 0 ? lead : "") + l.clean }.filter { !$0.clean.isEmpty }
            mark = ""
        }
        func attribute(_ tag: String, _ name: String) -> String { tag.first("\\b\(name)\\s*=\\s*\"([^\"]*)\"") ?? tag.first("\\b\(name)\\s*=\\s*'([^']*)'") ?? "" }
        let walls: Set = ["p", "div", "section", "article", "li", "ul", "ol", "blockquote", "h1", "h2", "h3", "h4", "h5", "h6", "tr", "td", "th", "table", "pre", "hr", "figure", "figcaption", "header", "footer", "main", "dt", "dd"], single: Set = ["br", "hr", "img", "input", "meta", "link", "col", "wbr"]
        var i = 0
        while i < n {
            if s[i] == "<" {
                if i + 3 < n, s[i + 1] == "!" { if s[i + 2] == "-" { while i + 2 < n, !(s[i] == "-" && s[i + 1] == "-" && s[i + 2] == ">") { i += 1 }; i += 3 } else { while i < n, s[i] != ">" { i += 1 }; i += 1 }; continue }
                var j = i + 1, q: Unicode.Scalar?; while j < n { if let k = q { if s[j] == k { q = nil } } else if s[j] == "\"" || s[j] == "'" { q = s[j] } else if s[j] == ">" { break }; j += 1 }
                var body = String.UnicodeScalarView(); body.append(contentsOf: s[(i + 1)..<min(j, n)]); let raw = String(body); i = j + 1
                let closing = raw.hasPrefix("/"), name = String(raw.drop { $0 == "/" }.prefix { $0.isLetter || $0.isNumber }).lowercased()
                if ["style", "script", "head", "title", "svg"].contains(name) { mute = max(0, mute + (closing ? -1 : raw.hasSuffix("/") ? 0 : 1)); continue }
                if mute > 0 || name.isEmpty { continue }
                if name == "br" { push(); if pre > 0 || cells == nil { text = "\n"; push() }; gap = false; continue }
                if walls.contains(name), !(name == "p" && !mark.isEmpty && runs.isEmpty && text.isEmpty) { flush() }
                if name == "hr" { out.append("---"); rich = true; continue }
                if name == "input", attribute(raw, "type") == "checkbox" { mark = raw.contains("checked") ? "- [x] " : "- [ ] "; continue }
                if single.contains(name) { continue }
                push()
                if closing {
                    guard let k = stack.lastIndex(where: { $0.tag == name }) else { continue }
                    for t in stack[k...].reversed() {
                        switch t.tag {
                        case "ul", "ol": if !lists.isEmpty { lists.removeLast() }; mark = ""
                        case "li": mark = ""
                        case "blockquote": quote -= 1
                        case "h1", "h2", "h3", "h4", "h5", "h6": head = 0
                        case "pre": pre -= 1; if pre == 0 { let c = runs.map(\.0).joined().trimmingCharacters(in: .newlines); runs = []; if !c.isEmpty { out += ["```", c, "```"]; rich = true } }
                        case "tr": if let c = cells, !c.isEmpty { out.append("| " + c.map { $0.replacingOccurrences(of: "|", with: "/") }.joined(separator: " | ") + " |"); if first { out.append("|" + String(repeating: " --- |", count: c.count)); first = false }; rich = true }; cells = nil
                        default: break
                        }
                        style = t.style
                    }
                    stack.removeSubrange(k...)
                } else {
                    stack.append((name, style))
                    switch name {
                    case "b", "strong": style.bold = true
                    case "i", "em", "cite": style.italic = true
                    case "code", "tt", "kbd": if pre == 0 { style.code = true }
                    case "s", "del", "strike": style.strike = true
                    case "mark": style.mark = true
                    case "a": let h = attribute(raw, "href").unescaped; style.href = h.webURL == nil ? "" : h
                    case "ul", "ol": lists.append((name == "ol", 0)); mark = ""
                    case "li": if lists.isEmpty { lists.append((false, 0)) }; lists[lists.count - 1].n += 1; mark = lists.last!.ordered ? "\(lists.last!.n). " : "- "; if raw.contains("aria-checked=\"true\"") { mark = "- [x] " } else if raw.contains("aria-checked=\"false\"") { mark = "- [ ] " }
                    case "blockquote": quote += 1
                    case "h1", "h2", "h3", "h4", "h5", "h6": head = min(3, Int(name.dropFirst()) ?? 1)
                    case "pre": pre += 1; runs = []
                    case "table": first = true
                    case "tr": cells = []
                    case "td", "th": cells = (cells ?? []) + [""]
                    default: break
                    }
                    let css = attribute(raw, "style").lowercased()
                    if !css.isEmpty {
                        if let w = css.first("font-weight:\\s*([a-z0-9]+)") { style.bold = ["bold", "bolder", "600", "700", "800", "900"].contains(w) }
                        if let w = css.first("font-style:\\s*([a-z]+)") { style.italic = w == "italic" || w == "oblique" }
                        if css.contains("line-through") { style.strike = true }
                    }
                }
                continue
            }
            if mute == 0 {
                let c = s[i]
                if pre > 0 { text.unicodeScalars.append(c) }
                else if c == " " || c == "\n" || c == "\t" || c == "\r" { gap = true }
                else { if gap { gap = false; if !(runs.isEmpty && text.isEmpty) || !text.isEmpty { text += " " } }; text.unicodeScalars.append(c) }
            }
            i += 1
        }
        flush()
        let whole = out.joined(separator: "\n")
        return rich && !whole.clean.isEmpty ? whole : nil
    }
}
