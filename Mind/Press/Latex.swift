import Foundation

/// L'ouvrage en LaTeX, prêt pour Overleaf ou un gabarit de revue : le texte, la bibliographie BibTeX et les images, dans un dossier zippé.
struct Latex {
    private let v: Edition, b: Manuscript, s: Manuscript.Shape, fr: Bool
    private var names: [String: String] = [:], known: Set<String>

    static func zip(_ v: Edition) -> Data {
        var t = Latex(v), z = Satchel(); let main = t.main(); z.add("ouvrage.tex", main)
        if !v.book.sources.isEmpty { z.add("sources.bib", v.book.sources.map(\.bibtex).joined(separator: "\n\n") + "\n") }
        for (f, n) in t.names.sorted(by: { $0.value < $1.value }) { if let i = t.plate(f) { z.add("images/\(n)", i.data, squeeze: false) } }
        return z.data
    }
    private init(_ v: Edition) { self.v = v; b = v.book; s = v.book.shape; fr = v.french; known = Set(v.book.sources.map(\.id)) }
    /// LaTeX lit le JPEG et le PNG.
    private func plate(_ f: String) -> (data: Data, ext: String)? { guard let i = Negative.web(v.picture(f)) else { return nil }; if i.ext == "jpg" || i.ext == "png" { return (i.data, i.ext) }; return Negative.jpeg(i.data, side: 3000).map { ($0, "jpg") } }
    private mutating func image(_ f: String) -> String? { if let n = names[f] { return n }; guard let i = plate(f) else { return nil }; let n = "figure-\(names.count + 1).\(i.ext)"; names[f] = n; return n }

    static func escape(_ s: String) -> String {
        var o = ""; for c in s { switch c { case "\\": o += "\\textbackslash{}"; case "&", "%", "$", "#", "_", "{", "}": o += "\\\(c)"; case "~": o += "\\textasciitilde{}"; case "^": o += "\\textasciicircum{}"; case "\u{A0}": o += "~"; case "\u{202F}": o += "\\,"; case "\u{2002}": o += "\\enspace "; case "\u{2028}": o += "\\\\ "; case "☐": o += "$\\square$"; case "☑", "✓": o += "$\\checkmark$"; default: o.append(c) } }; return o
    }
    private func key(_ s: String) -> String { s.replacingOccurrences(of: "[^A-Za-z0-9:-]", with: "-", options: .regularExpression) }
    private func ink(_ r: [Prose.Run], fragile: Bool = false) -> String {
        r.map { x in
            if let n = x.note { return fragile ? "\\protect\\footnote{\(ink(n))}" : "\\footnote{\(ink(n))}" }
            if !x.cite.isEmpty {
                let c = Cite.read(x.cite).filter { known.contains($0.key) }; guard !c.isEmpty else { return Self.escape(x.text) }
                func at(_ k: Cite) -> String { k.lead.isEmpty ? k.place.isEmpty ? "" : "[\(Self.escape(k.place))]" : "[\(Self.escape(k.lead))][\(Self.escape(k.place))]" }
                if c.count == 1 { return (c[0].mute ? "\\autocite*" : "\\autocite") + at(c[0]) + "{\(c[0].key)}" }
                return "\\autocites" + c.map { "[\(Self.escape($0.lead))][\(Self.escape($0.place))]{\($0.key)}" }.joined()
            }
            if !x.ref.isEmpty { let p = x.ref.split(separator: ":", maxSplits: 1).map(String.init); return "\\ref{\(p[0]):\(p[0] == "fig" ? key(p[1]) : key(p[1]))}".withKind(p[0], fr) }
            var t = Self.escape(x.text)
            if x.code { t = "\\texttt{\(t)}" }; if x.sup { t = "\\textsuperscript{\(t)}" }; if x.sub { t = "\\textsubscript{\(t)}" }; if x.mark { t = "\\hl{\(t)}" }; if x.strike { t = "\\sout{\(t)}" }; if x.italic { t = "\\emph{\(t)}" }; if x.bold { t = "\\textbf{\(t)}" }
            return x.href.isEmpty ? t : x.href == x.text ? "\\url{\(x.href.replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "#", with: "\\#"))}" : "\\href{\(x.href.replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "#", with: "\\#"))}{\(t)}"
        }.joined()
    }
    private mutating func body(_ l: Manuscript.Leaf, paper: Bool) -> String {
        let poem = s.style == "poesie" || !l.role.titled; var out = "", caption = ""
        let all = Prose.pieces(l.text, gaps: poem), low = all.compactMap { if case .heading(let n, _) = $0 { return n }; return nil }.min() ?? 1
        for p in all {
            switch p {
            case .heading(let n, let r): let d = min(3, n - low), name = (paper ? ["subsection", "subsubsection", "paragraph", "subparagraph"] : ["section", "subsection", "subsubsection", "paragraph"])[d]; out += "\\\(name){\(ink(r, fragile: true))}\\label{sec:\(key(Opus.slug(Prose.plain(r))))}\n\n"
            case .paragraph(let r), .entry(let r): out += ink(r) + (poem ? "\\\\\n" : "\n\n")
            case .gap: out += "\n\\medskip\n\n"
            case .quote(let q): out += "\\begin{quote}\n" + q.map { ink($0) }.joined(separator: "\n\n") + "\n\\end{quote}\n\n"
            case .code(let t): out += "\\begin{verbatim}\n\(t)\n\\end{verbatim}\n\n"
            case .rule: out += "\\begin{center}\(s.ornament.isEmpty ? "\\vspace{\\baselineskip}" : "* * *")\\end{center}\n\n"
            case .image(let f, let r): if let n = image(f) { out += "\\begin{figure}[htbp]\n  \\centering\n  \\includegraphics[width=\\linewidth,height=0.7\\textheight,keepaspectratio]{images/\(n)}\n" + (r.isEmpty ? "" : "  \\caption{\(ink(r, fragile: true))}\n") + "  \\label{fig:\(key(f))}\n\\end{figure}\n\n" }
            case .caption(let r): caption = "  \\caption{\(ink(r, fragile: true))}\n  \\label{tab:\(key(Opus.slug(Prose.plain(r))))}\n"
            case .table(let t):
                let cols = max(1, t.map(\.count).max() ?? 1), long = (0..<cols).map { j in t.map { $0.indices.contains(j) ? Prose.plain($0[j]).count : 0 }.max() ?? 0 }
                let spec = long.map { $0 > 22 ? "X" : "l" }.joined(), wide = spec.contains("X")
                func row(_ r: [[Prose.Run]], _ bold: Bool) -> String { "    " + (0..<cols).map { j in r.indices.contains(j) ? bold ? "\\textbf{\(ink(r[j]))}" : ink(r[j]) : "" }.joined(separator: " & ") + " \\\\\n" }
                out += "\\begin{table}[htbp]\n  \\centering\n\(caption)  \\begin{\(wide ? "tabularx}{\\linewidth" : "tabular")}{\(spec)}\n    \\toprule\n" + (t.first.map { row($0, true) + "    \\midrule\n" } ?? "") + t.dropFirst().map { row($0, false) }.joined() + "    \\bottomrule\n  \\end{\(wide ? "tabularx" : "tabular")}\n\\end{table}\n\n"; caption = ""
            case .list(let items):
                var open: [(Int, String)] = []
                for i in items {
                    let tag: String = { if case .number = i.mark { return "enumerate" }; return "itemize" }()
                    while let o = open.last, o.0 > i.depth || o.0 == i.depth && o.1 != tag { out += String(repeating: "  ", count: o.0) + "\\end{\(o.1)}\n"; open.removeLast() }
                    if open.last?.0 != i.depth { out += String(repeating: "  ", count: i.depth) + "\\begin{\(tag)}\n"; open.append((i.depth, tag)) }
                    out += String(repeating: "  ", count: i.depth + 1) + "\\item" + { if case .task(let d) = i.mark { return d ? "[$\\checkmark$]" : "[$\\square$]" }; return "" }() + " \(ink(i.runs))\n"
                }
                while let o = open.popLast() { out += String(repeating: "  ", count: o.0) + "\\end{\(o.1)}\n" }; out += "\n"
            case .anchor: break
            }
        }
        return out
    }
    private var style: String {
        switch b.citing {
        case .french: "style=verbose-trad2"; case .apa: "style=apa"; case .mla: "style=mla"; case .chicago: "style=chicago-authordate"; case .chicagoNotes: "style=chicago-notes"; case .harvard: "style=authoryear-comp"; case .iso: "style=iso-authoryear"; case .isoNumbers: "style=iso-numeric"; case .vancouver: "style=vancouver"; case .ieee: "style=ieee"
        }
    }
    private mutating func main() -> String {
        let paper = s.flow, live = b.live.filter { !$0.text.clean.isEmpty || !$0.title.clean.isEmpty || $0.role == .part }, e = Self.escape, trim = Manuscript.Shape.trims.first { $0.id == s.trim } ?? Manuscript.Shape.trims[1], mm = s.margin > 0 ? s.margin : 20, size = s.size < 10.5 ? 10 : s.size < 11.5 ? 11 : 12
        var o = "% Écrit avec Mind. À compiler avec XeLaTeX ou LuaLaTeX, puis Biber, puis deux fois encore.\n\\documentclass[\(size)pt\(s.duplex && !paper ? ",twoside" : ",oneside")\(paper && s.columns > 1 ? ",twocolumn" : "")]{\(paper ? "article" : "book")}\n"
        o += "\\usepackage[paperwidth=\(Int(trim.w))mm,paperheight=\(Int(trim.h))mm,top=\(Int(mm))mm,bottom=\(Int(mm))mm,inner=\(Int(mm))mm,outer=\(Int(mm))mm,bindingoffset=\(Int(s.bind))mm]{geometry}\n\\usepackage{fontspec}\n\\usepackage[\(b.language.hasPrefix("fr") ? "english,french" : "french,english")]{babel}\n\\usepackage{csquotes}\n\\usepackage{microtype}\n\\usepackage{graphicx,booktabs,tabularx,amssymb}\n\\usepackage{setspace}\n\\usepackage[normalem]{ulem}\n\\usepackage{soul}\n"
        if !b.sources.isEmpty { o += "\\usepackage[backend=biber,\(style)]{biblatex}\n\\addbibresource{sources.bib}\n" }
        o += "\\usepackage[hidelinks]{hyperref}\n\\setstretch{\(String(format: "%.2f", max(1, s.lead / 1.2)))}\n"
        if s.numbering.isEmpty { o += "\\setcounter{secnumdepth}{\(paper ? 0 : 0)}\n" } else { o += "\\setcounter{secnumdepth}{3}\n" }; o += "\\setcounter{tocdepth}{\(max(0, s.depth - 1))}\n"
        if s.numbering == "lettres" { o += "\\renewcommand{\\thesection}{\\Roman{section}}\n\\renewcommand{\\thesubsection}{\\Alph{subsection}}\n\\renewcommand{\\thesubsubsection}{\\arabic{subsubsection}}\n" }
        o += "\n\\title{\(ink(Prose.runs(v.name)))\(b.subtitle.clean.isEmpty ? "" : "\\\\ \\large \(ink(Prose.runs(b.subtitle.clean)))")}\n\\author{\(([v.author.clean] + (paper ? b.list("affiliation") : [])).filter { !$0.isEmpty }.map(e).joined(separator: "\\\\ "))}\n\\date{\(e(b.slot("date").isEmpty ? b.year.clean : b.slot("date")))}\n\n\\begin{document}\n"
        if paper || !b.form.scholarly { o += "\\maketitle\n\n" }
        else {
            o += "\\begin{titlepage}\n\\centering\n"
            for l in Opus(v).frontispiece { switch l { case .house(let t): o += "{\\large\\bfseries \(e(t))\\par}\n"; case .small(let t), .plain(let t): o += "{\(e(t))\\par}\n"; case .mention(let t): o += "{\\Large\\scshape \(e(t))\\par}\n"; case .title(let t): o += "\\rule{\\linewidth}{0.4pt}\\par\\medskip\n{\\LARGE\\bfseries \(ink(Prose.runs(t)))\\par}\n" + (b.subtitle.clean.isEmpty ? "\\medskip\\rule{\\linewidth}{0.4pt}\\par\n" : ""); case .subtitle(let t): o += "{\\large\\itshape \(ink(Prose.runs(t)))\\par}\n\\medskip\\rule{\\linewidth}{0.4pt}\\par\n"; case .author(let t): o += "{\\Large \(e(t))\\par}\n"; case .heading(let t): o += "\\smallskip{\\small\\scshape \(e(t))\\par}\n"; case .person(let a, let c): o += "{\\textbf{\(e(a))}\(c.isEmpty ? "" : ", " + e(c))\\par}\n"; case .gap: o += "\\vfill\n" } }
            o += "\\end{titlepage}\n\n"
        }
        if !paper { o += "\\frontmatter\n\n" }
        var stage = 0, tables = false
        func lists() -> String { var t = ""; if s.toc != 0 { t += "\\tableofcontents\n" }; if s.figures { t += "\\listoffigures\n" }; if s.tables { t += "\\listoftables\n" }; return t.isEmpty ? "" : t + "\n" }
        let shelf = b.sources.isEmpty ? "" : (b.entire ? "\\nocite{*}\n" : "") + "\\printbibliography[heading=bibintoc]\n\n"; var shelved = false
        for l in live {
            let r = b.form.rank(l.role), t = l.title.clean.isEmpty ? l.role == .chapter || l.role == .interlude ? "" : l.role.printed(fr) : l.title.clean, name = ink(Prose.runs(t), fragile: true), keys = "\\label{chap:\(key(l.id))}"
            if r > 5, !tables, !paper { tables = true; o += lists() }
            if r >= 10, stage == 0 { stage = 1; if !paper { o += "\\mainmatter\n\n" } }
            if r > 30, !shelved { shelved = true; o += shelf }
            if l.role == .appendix, stage < 2 { stage = 2; o += "\\appendix\n\n" }
            switch l.role {
            case .abstract where paper, .foreign where paper: o += "\\begin{abstract}\(l.role == .foreign ? "\\selectlanguage{\(fr ? "english" : "french")}" : "")\n" + body(l, paper: true).clean + "\n\\end{abstract}\n\n"
            case .dedication, .epigraph: o += "\\cleardoublepage\n\\vspace*{0.3\\textheight}\n\\begin{flushright}\n\\itshape\n" + body(l, paper: paper) + "\\end{flushright}\n\n"
            case .part: o += "\\part{\(name)}\(keys)\n\n" + body(l, paper: paper)
            case .chapter, .appendix: o += (paper ? "\\section{\(name)}\(keys)\n\n" : s.numbered || l.role == .appendix ? "\\chapter{\(name)}\(keys)\n\n" : "\\chapter*{\(name)}\(keys)\\addcontentsline{toc}{chapter}{\(name)}\n\n") + body(l, paper: paper)
            default: let k = paper ? "section" : "chapter"; o += (name.isEmpty ? "" : "\\\(k)*{\(name)}\(keys)\\addcontentsline{toc}{\(k)}{\(name)}\n\n") + (l.role == .foreign ? "\\begin{otherlanguage}{\(fr ? "english" : "french")}\n" : "") + body(l, paper: paper) + (l.role == .foreign ? "\\end{otherlanguage}\n\n" : "")
            }
        }
        if !shelved { o += shelf }
        return o + "\\end{document}\n"
    }
}
private extension String {
    /// « figure 3 », « section 2.1 » : LaTeX ne donne que le chiffre.
    func withKind(_ k: String, _ fr: Bool) -> String { (["fig": "figure", "tab": fr ? "tableau" : "table", "sec": "section", "chap": fr ? "chapitre" : "chapter"][k] ?? "") + "~" + self }
}
