import Foundation
import NaturalLanguage

/// La mémoire des mots. Ce qu'une carte EST (titre, auteur, tags, genre, lieu, note, mots lus sur l'image) répond à la recherche.
/// Ce qu'elle ne fait que raconter (description, résumé, pages) est seulement « mentionné », à part.
final class Recall: @unchecked Sendable {
    enum Place { case title, author, tag, fact, own, site, seen, told }
    private struct Field { var place: Place, weight: Double, words: [Int32] }
    private struct Entry { var fields: [Field], seen: Field? }

    private var entries: [String: Entry] = [:]
    /// Chaque mot connu : tel qu'écrit, sans accents, sa forme du dictionnaire, et les cartes qui le portent.
    private var raws: [String] = [], bares: [String] = [], numbers: [String: Int32] = [:], holders: [Set<String>] = [], shelves: [Character: [Int32]] = [:]
    private var lemmas: [String: String] = [:]
    private let tagger = NLTagger(tagSchemes: [.lemma])

    init(_ cards: [Card] = []) {
        // Découper domine : on le répartit sur les cœurs, puis on range d'une seule main.
        var cut = [[(Place, Double, [[String]])]](repeating: [], count: cards.count)
        cut.withUnsafeMutableBufferPointer { b in
            nonisolated(unsafe) let base = b.baseAddress
            DispatchQueue.concurrentPerform(iterations: cards.count) { base?[$0] = Self.fields(cards[$0]) }
        }
        for (c, f) in zip(cards, cut) { file(c.id, f) }
    }

    // MARK: Ranger

    func put(_ c: Card) { file(c.id, Self.fields(c)) }
    /// Les mots lus sur l'image. Un document numérisé entier compte comme des pages, pas comme une image.
    func see(_ id: String, _ text: String) {
        guard var e = entries[id] else { return }
        for w in e.seen?.words ?? [] where w >= 0 && !e.fields.contains(where: { $0.words.contains(w) }) { holders[Int(w)].remove(id) }
        e.seen = text.isEmpty || text.count > 4000 ? nil : Field(place: .seen, weight: 22, words: row([Self.split(text)], id)); entries[id] = e
    }
    /// Ces mots sont-ils écrits sur l'image, dans la note ou dans la description ?
    func reads(_ id: String, _ text: String) -> Bool {
        guard let e = entries[id] else { return false }
        let have = Set(([e.seen].compactMap { $0 } + e.fields.filter { [.own, .told].contains($0.place) }).flatMap(\.words).filter { $0 >= 0 }.map { bares[Int($0)] })
        return Self.split(text).allSatisfy { have.contains($0.folded) }
    }
    private func file(_ id: String, _ parts: [(Place, Double, [[String]])]) {
        if let old = entries[id] { for f in old.fields { for w in f.words where w >= 0 { holders[Int(w)].remove(id) } } }
        entries[id] = Entry(fields: parts.map { Field(place: $0.0, weight: $0.1, words: row($0.2, id)) }, seen: entries[id]?.seen)
        for w in entries[id]?.seen?.words ?? [] where w >= 0 { holders[Int(w)].insert(id) }
    }
    private func row(_ groups: [[String]], _ id: String) -> [Int32] {
        var out: [Int32] = []
        for g in groups { if !out.isEmpty { out.append(-1) }; for w in g { let n = number(w); holders[Int(n)].insert(id); out.append(n) } }
        return out
    }
    private func number(_ w: String) -> Int32 {
        if let n = numbers[w] { return n }
        let n = Int32(raws.count), bare = w.folded
        raws.append(w); bares.append(bare); holders.append([]); numbers[w] = n; shelves[bare.first ?? "?", default: []].append(n)
        return n
    }

    /// Lettres et chiffres en minuscules : « L’Occultisme » donne « l » et « occultisme », « cœur » donne « coeur ».
    static func split(_ s: String) -> [String] { plain(s).split { !$0.isLetter && !$0.isNumber }.map(String.init) }
    private static func plain(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased().replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "æ", with: "ae") }

    /// Les détails qui sont des mesures ou des rouages, pas des mots que l'on cherche.
    private static let dull: Set = ["Pages", "Page", "Durée", "Prix", "Avant", "Avis", "Surface", "Pièces", "Chambres", "Salles de bains", "Temps", "Titres", "Lecture", "Étoiles", "Forks", "Épisodes", "Fichier"]
    private static func fields(_ c: Card) -> [(Place, Double, [[String]])] {
        var out: [(Place, Double, [[String]])] = []
        func add(_ p: Place, _ w: Double, _ s: [String]) { let g = s.map(split).filter { !$0.isEmpty }; if !g.isEmpty { out.append((p, w, g)) } }
        add(.title, 100, [c.title]); add(.author, 82, [c.author]); add(.tag, 76, c.tags); add(.tag, 62, c.mindTags)
        add(.fact, 48, c.facts.sorted { $0.key < $1.key }.filter { k, _ in !dull.contains(k) && (k == "format" || k.first?.isUppercase == true) }.map(\.value))
        add(.fact, 44, ["genres", "subjects", "tracks", "ingredients"].flatMap { c.lists[$0] ?? [] })
        let mine = c.kind.isWriting || c.kind == .post
        add(.own, 46, [c.memo] + (mine ? [c.text.stripped] : []))
        add(.site, 40, [c.domain, c.origin].map { $0.split(separator: ".").dropLast().joined(separator: " ") })
        add(.seen, 30, Glossary.said(c.objects))
        add(.told, 12, telling(c))
        return out
    }
    /// Ce que la carte raconte sans que ce soit elle.
    static func telling(_ c: Card) -> [String] { ([c.kind.isWriting || c.kind == .post ? "" : c.text.stripped, c.tldr] + (c.lists["plot"] ?? []) + (c.lists["steps"] ?? []) + [c.facts["Fichier"] ?? ""]).filter { !$0.isEmpty } }

    // MARK: Demander

    struct Term: Equatable, Sendable {
        var raw: String, bare: String, roots: Set<String> = []
        /// Une suite exacte, entre guillemets.
        var run: [String] = []
        /// Entre guillemets, un mot seul se prend à la lettre.
        var strict = false
        /// Un nombre ou une lettre seule ne compte que là où il désigne quelque chose : un titre, une année, un tag.
        var spot: Bool { run.isEmpty && (raw.count == 1 || Int(raw) != nil || Recall.roman[raw] != nil) }
        var accented: Bool { raw != bare }
        var label: String { run.isEmpty ? raw : run.joined(separator: " ") }
    }
    struct Ask: Equatable, Sendable {
        var terms: [Term] = [], whole: [String] = []
        var isEmpty: Bool { terms.isEmpty }
        func without(_ words: Set<String>) -> Ask { Ask(terms: terms.filter { !words.contains($0.bare) }, whole: whole.filter { !words.contains($0) }) }
    }
    static func ask(_ typed: String, _ runs: [String] = []) -> Ask {
        let words = split(typed), full = words.filter { !hollow.contains($0.folded) }
        var a = Ask(whole: words.map(\.folded))
        for w in full.isEmpty && runs.isEmpty ? words : full where !a.terms.contains(where: { $0.raw == w }) {
            a.terms.append(Term(raw: w, bare: w.folded, roots: Set(Wording.Ask(w).terms.first?.roots.map(plain) ?? [w])))
        }
        for r in runs { let g = split(r); if g.count > 1 { a.terms.append(Term(raw: g.joined(separator: " "), bare: g.joined(separator: " ").folded, run: g)) } else if let w = g.first { a.terms.append(Term(raw: w, bare: w.folded, roots: [w], strict: true)) } }
        return a
    }
    /// Mots de liaison : ils ne sont pas exigés, mais comptent quand la phrase entière se retrouve dans un titre.
    private static let hollow: Set = ["le", "la", "les", "l", "un", "une", "des", "du", "de", "d", "au", "aux", "a", "et", "ou", "en", "dans", "sur", "sous", "avec", "pour", "par", "ce", "cet", "cette", "ces", "mon", "ma", "mes", "son", "sa", "ses", "que", "qu", "qui", "quoi", "dont", "est", "ne", "n", "se", "s", "y", "the", "of", "and", "in", "on", "with", "for", "to", "an"]
    /// macOS les prend pour des pluriels : « fois » n'est pas « foi », « Paris » n'est pas « pari ».
    private static let whole: Set = ["fois", "paris", "cours", "foi", "pari", "cour"]
    static let roman = ["i": "1", "ii": "2", "iii": "3", "iv": "4", "v": "5", "vi": "6", "vii": "7", "viii": "8", "ix": "9", "x": "10", "xi": "11", "xii": "12", "xiii": "13", "xiv": "14", "xv": "15"]
    private static let arabic = Dictionary(uniqueKeysWithValues: roman.map { ($1, $0) })
    private static let short = ["vol": "volume", "volume": "vol", "st": "saint", "saint": "st", "ste": "sainte", "sainte": "ste", "dr": "docteur", "docteur": "dr"]

    private func root(_ w: String) -> String {
        if let known = lemmas[w] { return known }
        let r = Self.root(w, tagger); lemmas[w] = r; return r
    }
    private static func root(_ w: String, _ tagger: NLTagger) -> String {
        tagger.string = w; tagger.setLanguage(.french, range: w.startIndex..<w.endIndex)
        let l = tagger.tag(at: w.startIndex, unit: .word, scheme: .lemma).0?.rawValue ?? ""
        // Inconnu du dictionnaire : on ne retire que la marque du pluriel.
        return l.isEmpty ? (w.count > 3 && (w.hasSuffix("s") || w.hasSuffix("x")) && !w.hasSuffix("ss") ? String(w.dropLast()) : w) : plain(l)
    }
    /// Vrai pour un mot du dictionnaire : bien écrit, il n'a pas à être corrigé.
    private func known(_ w: String) -> Bool { tagger.string = w; tagger.setLanguage(.french, range: w.startIndex..<w.endIndex); return !(tagger.tag(at: w.startIndex, unit: .word, scheme: .lemma).0?.rawValue ?? "").isEmpty }

    /// Les mots de la bibliothèque qui répondent à celui-ci, et à quel point.
    private func same(_ t: Term, start: Bool) -> [Int32: Double] {
        var out: [Int32: Double] = [:]
        let roots = t.roots.union([root(t.raw)])
        for n in shelves[t.bare.first ?? "?"] ?? [] {
            let r = raws[Int(n)], b = bares[Int(n)]
            if r == t.raw { out[n] = 1; continue }
            if t.strict { continue }
            // « mere » trouve « mère ». « mère » ne trouve « MERE » que si la carte n'a aucun accent, et « pêche » jamais « péché ».
            if b == t.bare { if !t.accented || r == b && !Self.hollow.contains(r) { out[n] = t.accented ? 0.85 : 0.9 }; continue }
            if !t.spot, !Self.whole.contains(t.bare), !Self.whole.contains(b), b.commonPrefix(with: t.bare).count >= min(3, t.bare.count), abs(b.count - t.bare.count) < 7, roots.contains(root(r)) { out[n] = 0.93; continue }
            if start, b.hasPrefix(t.bare), !t.accented || r.hasPrefix(t.raw) { out[n] = 0.55 }
        }
        if !t.strict { for twin in [Self.roman[t.raw], Self.arabic[t.raw], Self.short[t.bare]] { if let twin, let n = numbers[twin] { out[n] = 0.92 } } }
        for r in t.strict ? [] : roots where r != t.raw && !Self.whole.contains(t.bare) { if let n = numbers[r], out[n] == nil { out[n] = 0.88 } }
        return out
    }

    // MARK: Trouver

    struct Found { var cards: [(id: String, score: Double)] = [], told: [String] = [] }

    /// Tous les mots sont exigés. `start` : le dernier peut n'être qu'un début, tant que la personne écrit encore.
    func find(_ ask: Ask, start: Bool = false, most: Bool = false, only: Set<Place>? = nil, _ among: (String) -> Bool = { _ in true }) -> Found {
        guard !ask.isEmpty else { return Found() }
        // « barj » attend sa suite ; « mer » est déjà un mot, et ne veut pas dire « Mère ».
        let last = ask.terms.lastIndex { $0.run.isEmpty }, start = start && (last.map { ask.terms[$0].raw.count < 3 || !known(ask.terms[$0].raw) } ?? false)
        let senses = ask.terms.enumerated().map { i, t in t.run.isEmpty ? same(t, start: start && i == last && ask.whole.last == t.bare) : same(Term(raw: t.run[0], bare: t.run[0].folded), start: false) }
        let bearers = senses.map { s in s.keys.reduce(into: Set<String>()) { $0.formUnion(holders[Int($1)]) } }
        var pool: Set<String>
        if most { pool = bearers.reduce(into: []) { $0.formUnion($1) } } else { pool = bearers.min { $0.count < $1.count } ?? []; for b in bearers { pool.formIntersection(b) } }
        var out = Found()
        for id in pool where among(id) {
            guard let e = entries[id] else { continue }
            var score = 0.0, strong = 0, met = 0
            let fields = e.seen.map { e.fields + [$0] } ?? e.fields
            for (t, sense) in zip(ask.terms, senses) {
                var best = 0.0, bold = false
                for f in fields where only?.contains(f.place) ?? true {
                    if t.spot, [.told, .seen, .site].contains(f.place) { continue }
                    var q = 0.0
                    if t.run.isEmpty { for w in f.words { if let s = sense[w], s > q, s > 0.6 || ![.told, .seen].contains(f.place) { q = s; if s == 1 { break } } } } else if follows(f.words, t.run.map(\.folded)) { q = 1.1 }
                    if q > 0 { best = max(best, q * f.weight); if f.place != .told { bold = true } }
                }
                if best > 0 { met += 1; score += best; if bold { strong += 1 } }
            }
            guard most ? strong > 0 && strong * 2 >= ask.terms.count : met == ask.terms.count else { continue }
            if strong == 0 { out.told.append(id); continue }
            if let title = e.fields.first(where: { $0.place == .title }) {
                let words = title.words.filter { $0 >= 0 }, bare = words.map { bares[Int($0)] }
                if bare == ask.whole { score += 160 } else if ask.whole.count > 1 || strong == 1, follows(title.words, ask.whole) { score += 50 + (bare.starts(with: ask.whole) ? 25 : 0) }
                let full = words.filter { !Self.hollow.contains(bares[Int($0)]) }, hit = full.filter { w in senses.contains { $0[w] != nil } }
                if !full.isEmpty { score += 30 * Double(hit.count) / Double(full.count) }
            }
            if ask.whole.count > 1, fields.contains(where: { ![.title, .told].contains($0.place) && follows($0.words, ask.whole) }) { score += 35 }
            out.cards.append((id, most ? score + Double(strong) * 200 : score))
        }
        return out
    }
    private func follows(_ words: [Int32], _ run: [String]) -> Bool {
        guard !run.isEmpty, words.count >= run.count else { return false }
        return (0...(words.count - run.count)).contains { i in run.indices.allSatisfy { let w = words[i + $0]; return w >= 0 && bares[Int(w)] == run[$0] } }
    }

    // MARK: Corriger

    /// Un mot que rien ne porte et que le dictionnaire ignore : le plus proche parmi ceux de la bibliothèque.
    func mend(_ ask: Ask) -> (text: String, was: String, now: String)? {
        for t in ask.terms where t.run.isEmpty && !t.strict && t.raw.count > 3 && !t.spot && same(t, start: true).keys.allSatisfy({ holders[Int($0)].isEmpty }) && !known(t.raw) {
            let far = t.bare.count < 8 ? 1 : 2, a = Array(t.bare.utf16), heard = Self.ear(t.bare)
            var best: (Int, Int, Int32)?
            for (i, b) in bares.enumerated() where abs(b.count - t.bare.count) <= 3 && b.count > 3 && !holders[i].isEmpty {
                let d = abs(b.count - t.bare.count) <= far ? Self.distance(a, Array(b.utf16), far) : far + 1
                guard d <= far || heard.count > 3 && Self.ear(b) == heard else { continue }
                let rank = (d, -holders[i].count, Int32(i)); if best.map({ rank < $0 }) ?? true { best = rank }
            }
            guard let best else { continue }
            let now = raws[Int(best.2)]
            return (ask.whole.map { $0 == t.bare ? now : $0 }.joined(separator: " "), t.raw, now)
        }
        return nil
    }
    /// Vrai si chaque mot existe dans la langue : on ne brode pas autour d'un mot qui ne veut rien dire.
    func sensible(_ ask: Ask) -> Bool { ask.terms.allSatisfy { !$0.run.isEmpty || known($0.raw) } }
    /// Un mot tel qu'on l'entend : « rimbo » et « rimbaud », « bodelere » et « baudelaire ».
    static func ear(_ w: String) -> String {
        var s = w
        for (a, b) in [("eau", "o"), ("au", "o"), ("ph", "f"), ("qu", "k"), ("ck", "k"), ("ch", "$"), ("ce", "se"), ("ci", "si"), ("cy", "si"), ("c", "k"), ("$", "ch"), ("gue", "ge"), ("gui", "gi"), ("ai", "e"), ("ei", "e"), ("y", "i"), ("z", "s"), ("w", "v")] { s = s.replacingOccurrences(of: a, with: b) }
        var out = ""; for c in s where c != out.last && (c != "h" || out.last == "c") { out.append(c) }
        while out.count > 3, let l = out.last, "estdxp".contains(l) { out.removeLast() }
        return out
    }
    /// Lettres à changer, ajouter, ôter ou échanger pour passer d'un mot à l'autre.
    static func distance(_ a: [UInt16], _ b: [UInt16], _ limit: Int) -> Int {
        var two: [Int] = [], one = Array(0...b.count)
        for i in 1...max(1, a.count) {
            var row = [i] + [Int](repeating: 0, count: b.count)
            for j in 1...max(1, b.count) {
                row[j] = min(one[j] + 1, row[j - 1] + 1, one[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { row[j] = min(row[j], two[j - 2] + 1) }
            }
            if row.min()! > limit { return limit + 1 }
            two = one; one = row
        }
        return one[b.count]
    }

    // MARK: Citer

    /// Toutes les écritures à chercher dans les pages : celles de la bibliothèque, et les pluriels ordinaires.
    func forms(_ ask: Ask) -> [Trace] {
        ask.terms.map { t in
            guard t.run.isEmpty else { return Trace(raw: t.raw, accented: t.accented, forms: [t.run.map(\.folded).joined(separator: " ")]) }
            guard !t.strict, !t.spot else { return Trace(raw: t.raw, accented: t.accented, forms: [t.bare]) }
            var f: Set = [t.bare]
            for (n, _) in same(t, start: false) { f.insert(bares[Int(n)]) }
            if !Self.whole.contains(t.bare) {
                if t.bare.hasSuffix("s") || t.bare.hasSuffix("x") { let r = root(t.raw).folded; if r + "s" == t.bare || r + "x" == t.bare { f.insert(r) } } else { f.insert(t.bare + "s"); if t.bare.hasSuffix("u") { f.insert(t.bare + "x") } }
            }
            return Trace(raw: t.raw, accented: t.accented, forms: f.sorted())
        }
    }
    /// Un mot demandé, sous toutes ses écritures sans accents.
    struct Trace: Equatable, Sendable {
        var raw: String, accented: Bool, forms: [String]
        /// « coeur » s'écrit aussi « cœur ».
        var spelled: [String] { forms.flatMap { $0.contains("oe") ? [$0, $0.replacingOccurrences(of: "oe", with: "œ")] : [$0] } }
        fileprivate var pattern: String { "(?<![\\p{L}\\p{N}])(?:" + spelled.map { NSRegularExpression.escapedPattern(for: $0).replacingOccurrences(of: " ", with: "[^\\p{L}\\p{N}]+") }.joined(separator: "|") + ")(?![\\p{L}\\p{N}])" }
        /// Qui écrit « pêche » ne veut pas de « péché ».
        fileprivate func suits(_ found: String) -> Bool {
            guard accented else { return true }
            let f = Recall.plain(found), n = min(f.count, raw.count), c = f.commonPrefix(with: raw).count
            return c == n || n > 3 && c >= n - 1
        }
    }
    struct Excerpt: Equatable, Sendable { var text: String, marks: [Range<Int>], count: Int, word: String }

    /// Le passage le plus serré où tous les mots se trouvent, et combien il y en a. `reach` : au-delà, ils n'ont plus de rapport entre eux.
    static func excerpt(_ text: String, _ traces: [Trace], reach: Int = 140) -> Excerpt? {
        let s = text.precomposedStringWithCanonicalMapping, ns = s as NSString
        let bare = s.folding(options: .diacriticInsensitive, locale: nil) as NSString, flat = bare.length == ns.length ? bare : ns
        var spots: [(range: NSRange, term: Int)] = []
        for (i, t) in traces.enumerated() {
            guard let re = try? NSRegularExpression(pattern: t.pattern, options: .caseInsensitive) else { return nil }
            let found = re.matches(in: flat as String, range: NSRange(location: 0, length: flat.length)).filter { t.suits(ns.substring(with: $0.range)) }
            if found.isEmpty { return nil }
            spots += found.map { ($0.range, i) }
        }
        spots.sort { $0.range.location < $1.range.location }
        // Une phrase se cite mieux qu'une ligne de sommaire : ni chiffres, ni titres, ni toutes premières pages.
        func dull(_ a: Int, _ b: Int) -> Int {
            let from = max(0, a - 50), near = ns.substring(with: NSRange(location: from, length: min(ns.length, b + 90) - from)), words = near.split(separator: " ")
            return near.filter(\.isNumber).count * 2 + near.filter(\.isNewline).count * 5 + words.filter { $0.first?.isUppercase == true }.count * 2 + (a < 4000 && ns.length > 40000 ? 10 : 0) - (near.contains(",") ? 2 : 0)
        }
        var best: (from: Int, to: Int)?, worth = Int.max, tried = 0, count = 0, have = [Int](repeating: 0, count: traces.count), left = 0, free = 0
        for right in spots.indices {
            have[spots[right].term] += 1
            while have[spots[left].term] > 1 { have[spots[left].term] -= 1; left += 1 }
            guard have.allSatisfy({ $0 > 0 }) else { continue }
            let a = spots[left].range.location, b = NSMaxRange(spots[right].range); guard b - a <= reach else { continue }
            if a >= free { count += 1; free = b }
            // Les mots serrés d'abord, la belle phrase ensuite. Soixante essais suffisent.
            guard tried < 60 else { continue }; tried += 1
            let w = (traces.count > 1 ? (b - a) * 2 : 0) + dull(a, b); if w < worth { worth = w; best = (a, b) }
        }
        guard let best else { return nil }
        let end = min(best.to, best.from + 260)
        var from = max(0, best.from - 90), to = min(ns.length, max(end + 60, best.from + 150))
        // On coupe entre deux mots.
        if from > 0 { let gap = ns.rangeOfCharacter(from: .whitespacesAndNewlines, range: NSRange(location: from, length: best.from - from)); from = gap.location == NSNotFound ? from : NSMaxRange(gap) }
        if to < ns.length { let gap = ns.rangeOfCharacter(from: .whitespacesAndNewlines, options: .backwards, range: NSRange(location: end, length: to - end)); to = gap.location == NSNotFound ? to : gap.location }
        let piece = (from > 0 ? "…" : "") + ns.substring(with: ns.rangeOfComposedCharacterSequences(for: NSRange(location: from, length: to - from))).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).clean + (to < ns.length ? "…" : "")
        let shown = piece as NSString, plain = piece.folding(options: .diacriticInsensitive, locale: nil) as NSString
        var marks: [Range<Int>] = []
        for t in traces { if let re = try? NSRegularExpression(pattern: t.pattern, options: .caseInsensitive) { for m in re.matches(in: (plain.length == shown.length ? plain : shown) as String, range: NSRange(location: 0, length: shown.length)) where t.suits(shown.substring(with: m.range)) { marks.append(m.range.location..<NSMaxRange(m.range)) } } }
        let first = spots.first { $0.range.location >= best.from }.map { ns.substring(with: $0.range) } ?? traces[0].raw
        return Excerpt(text: piece, marks: marks.sorted { $0.lowerBound < $1.lowerBound }, count: count, word: first)
    }

    /// Dans un livre ouvert : le mot entier, au singulier comme au pluriel (« mer », jamais « Mère »). `whole` à faux : un simple morceau, pour qui n'a pas fini de taper.
    static func finder(_ words: String, whole: Bool) -> (String) -> [NSRange] {
        let raw = plain(words).clean, bits = raw.folded.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard whole, !bits.isEmpty else {
            return { text in
                let s = text as NSString; var out: [NSRange] = [], from = 0
                while from < s.length {
                    let r = s.range(of: words.clean, options: [.caseInsensitive, .diacriticInsensitive], range: NSRange(location: from, length: s.length - from))
                    guard r.location != NSNotFound, r.length > 0 else { break }
                    out.append(r); from = NSMaxRange(r)
                }
                return out
            }
        }
        var forms: Set = [bits.joined(separator: " ")]
        if bits.count == 1, !Self.whole.contains(bits[0]) { let r = root(raw, NLTagger(tagSchemes: [.lemma])).folded; if r + "s" == bits[0] || r + "x" == bits[0] { forms.insert(r) } else { forms.insert(bits[0] + "s"); forms.insert(bits[0] + "x") } }
        let t = Trace(raw: raw, accented: raw != raw.folded, forms: forms.sorted())
        guard let re = try? NSRegularExpression(pattern: t.pattern, options: .caseInsensitive) else { return { _ in [] } }
        return { text in
            let ns = text as NSString, bare = text.folding(options: .diacriticInsensitive, locale: nil) as NSString, flat = bare.length == ns.length ? bare : ns
            return re.matches(in: flat as String, range: NSRange(location: 0, length: flat.length)).map(\.range).filter { t.suits(ns.substring(with: $0)) }
        }
    }
}
