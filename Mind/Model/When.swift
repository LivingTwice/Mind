import Foundation

/// Le voyage dans le temps : une date dite comme on la dit, « il y a deux jours », « entre mars et mai », « avant l'été 2024 ».
/// Chaque moment s'écrit en un mot, que la recherche et les espaces relisent : `jour-2`, `2024-12`, `lundi-1`, `ete-2024`, `7j` pour les sept derniers jours, `A..B` d'un moment à l'autre, `<A` avant, `>A` après.
enum When {
    /// Un passage de la phrase qui parle d'une date. `sure` : il ne peut rien vouloir dire d'autre ; « mai » ou « 14 juillet » peuvent aussi être un titre.
    struct Hit: Equatable { var words: Range<Int>, value: String, sure: Bool }
    typealias Moment = (value: String, sure: Bool)

    static let months = ["janvier", "fevrier", "mars", "avril", "mai", "juin", "juillet", "aout", "septembre", "octobre", "novembre", "decembre"]
    private static let monthNames = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"]
    private static let days = ["dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"]
    private static let seasons = ["printemps", "ete", "automne", "hiver"], seasonNames = ["printemps", "été", "automne", "hiver"]
    private static let english: [String: String] = ["january": "janvier", "february": "fevrier", "march": "mars", "april": "avril", "may": "mai", "june": "juin", "july": "juillet", "august": "aout", "september": "septembre", "october": "octobre", "november": "novembre", "december": "decembre",
        "monday": "lundi", "tuesday": "mardi", "wednesday": "mercredi", "thursday": "jeudi", "friday": "vendredi", "saturday": "samedi", "sunday": "dimanche", "today": "aujourdhui", "yesterday": "hier", "day": "jour", "days": "jours", "week": "semaine", "weeks": "semaines", "month": "mois", "months": "mois", "year": "annee", "years": "annees",
        "last": "dernier", "past": "dernier", "this": "ce", "one": "un", "two": "deux", "three": "trois", "four": "quatre", "five": "cinq", "seven": "sept", "ten": "dix", "summer": "ete", "winter": "hiver", "spring": "printemps", "autumn": "automne", "christmas": "noel", "since": "depuis", "before": "avant", "after": "apres", "between": "entre", "and": "et", "weekend": "week-end"]
    private static let short = ["janv": "janvier", "fevr": "fevrier", "fev": "fevrier", "avr": "avril", "juil": "juillet", "sept": "septembre", "oct": "octobre", "nov": "novembre", "dec": "decembre"]
    private static let numbers = ["un": 1, "une": 1, "deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "six": 6, "sept": 7, "huit": 8, "neuf": 9, "dix": 10, "onze": 11, "douze": 12, "quinze": 15, "vingt": 20, "trente": 30, "quarante": 40, "soixante": 60, "cent": 100]

    // MARK: Entendre

    /// Tout ce qui ressemble à une date dans une phrase, de gauche à droite, le passage le plus long d'abord.
    static func hits(_ words: [String], now: Date = Date()) -> [Hit] {
        let w = words.map(plain); var out: [Hit] = [], i = 0
        while i < w.count {
            var found: Hit?
            for n in stride(from: min(11, w.count - i), through: 1, by: -1) { if let m = read(Array(w[i..<i + n]), now: now) { found = Hit(words: i..<i + n, value: m.value, sure: m.sure); break } }
            if let found { out.append(found); i = found.words.upperBound } else { i += 1 }
        }
        return out
    }
    /// Un moment ou une étendue, quand toute la phrase la dit.
    static func read(_ phrase: String, now: Date = Date()) -> Moment? { read(phrase.split(whereSeparator: \.isWhitespace).map { plain(String($0)) }, now: now) }

    private static func plain(_ word: String) -> String {
        var s = word.folded.trimmingCharacters(in: CharacterSet(charactersIn: ",;:!?()\"")); if s.hasSuffix("."), !s.hasSuffix("..") { s.removeLast() }
        if s == "aujourd'hui" { return "aujourdhui" }; if s == "avant-hier" { return "avanthier" }
        return s.hasSuffix("-ci") ? String(s.dropLast(3)) : s
    }
    private static func bare(_ s: String) -> String { for p in ["l'", "d'"] where s.hasPrefix(p) { return String(s.dropFirst(2)) }; return s }
    private static func french(_ s: String) -> String { let b = bare(s); return english[b] ?? short[b] ?? b }

    private static func read(_ raw: [String], now: Date) -> Moment? {
        guard let first = raw.first, !first.isEmpty, raw.contains(where: { hints.contains(french($0)) || $0.contains(where: \.isNumber) }) else { return nil }
        let w = raw.map(french)
        func one(_ r: ArraySlice<String>) -> Moment? { r.isEmpty ? nil : moment(Array(r), now) }
        // « entre mars et mai », « du 3 au 9 mars » : le mois et l'année dits une fois valent pour les deux bouts.
        func pair(_ a: ArraySlice<String>, _ b: ArraySlice<String>) -> Moment? {
            guard let end = one(b) else { return nil }
            var a = Array(a), tail = Array(b)
            while let f = tail.first, articles.contains(f) { tail.removeFirst() }
            if a.last.map({ Int($0) ?? (["1er", "premier"].contains($0) ? 1 : 99) < 32 }) == true, tail.count > 1 { a += tail.dropFirst() }
            else if let y = tail.last, year(y) != nil, !a.contains(where: { year($0) != nil }), a.contains(where: { months.contains($0) || seasons.contains($0) }) { a.append(y) }
            guard let start = one(a[...]), let x = span(start.value, now: now), let z = span(end.value, now: now) else { return nil }
            // « entre novembre et mars » : le premier mois est de l'année d'avant.
            if x.start > z.start { let (p, q) = (start.value, end.value); if months.contains(p), months.contains(q), let back = settle(p, before: z.start, now) { return ("\(back)..\(settle(q, before: .distantFuture, now) ?? q)", true) }; return ("\(q)..\(p)", true) }
            return ("\(start.value)..\(end.value)", true)
        }
        if w.count > 3, let head = w.first {
            if head == "entre", let k = w.firstIndex(of: "et"), k > 1, let m = pair(w[1..<k], w[(k + 1)...]) { return m }
            if ["de", "du", "from"].contains(head), let k = w.firstIndex(where: { ["a", "au", "to", "jusqu'a", "jusqu'au", "jusqu'en"].contains($0) }), k > 1, let m = pair(w[1..<k], w[(k + 1)...]) { return m }
        }
        if w.count > 1 {
            var rest = w[1...]
            switch w[0] {
            case "depuis":
                // « depuis trois jours », « depuis deux semaines ».
                if let n = number(rest.first ?? ""), let u = unit(rest.dropFirst().first ?? ""), rest.count == 2 { return ("\(n)\(u.short)", true) }
                return one(rest).map { ("\($0.value)..", true) }
            case "avant" where rest == ["hier"]: return ("jour-2", true)
            case "avant": return one(rest).map { ("<\($0.value)", true) }
            case "apres": return one(rest).map { (">\($0.value)", true) }
            case "partir" where rest.first == "de" || rest.first == "du": return one(rest.dropFirst()).map { ("\($0.value)..", true) }
            case "a" where rest.first == "partir" && rest.count > 2: rest = rest.dropFirst(2); return one(rest).map { ("\($0.value)..", true) }
            case "jusqu'a", "jusqu'au", "jusqu'en", "jusque", "until": return one(rest).map { ("..\($0.value)", true) }
            default: break
            }
        }
        return one(w[...])
    }
    private static let articles: Set = ["le", "la", "les", "l", "en", "au", "du", "de", "the", "on", "in", "of"]
    private static let hints: Set<String> = Set(months + days + seasons + ["aujourdhui", "hier", "avanthier", "semaine", "semaines", "mois", "annee", "annees", "an", "ans", "jour", "jours", "matin", "week-end", "noel"])
    private static func year(_ s: String) -> Int? { Int(s).flatMap { s.count == 4 && (1900...2099).contains($0) ? $0 : nil } }
    private static func number(_ s: String) -> Int? { (Int(s) ?? numbers[s]).flatMap { (1...999).contains($0) ? $0 : nil } }
    private static func unit(_ s: String) -> (name: String, short: String)? {
        switch s { case "jour", "jours": ("jour", "j"); case "semaine", "semaines": ("semaine", "s"); case "mois": ("mois", "m"); case "an", "ans", "annee", "annees": ("annee", "a"); default: nil }
    }
    private static func dayNumber(_ s: String) -> Int? {
        if s == "1er" || s == "premier" { return 1 }
        var t = s; for e in ["st", "nd", "rd", "th"] where t.hasSuffix(e) { t = String(t.dropLast(2)); break }
        return Int(t).flatMap { (1...31).contains($0) ? $0 : nil }
    }
    private static let gone: Set = ["dernier", "derniere", "derniers", "dernieres", "passe", "passee", "passes", "passees", "precedent", "precedente"]

    private static func moment(_ all: [String], _ now: Date) -> Moment? {
        var w = all; while let f = w.first, articles.contains(f), w.count > 1 { w.removeFirst() }
        guard let a = w.first else { return nil }
        let cal = calendar
        func made(_ y: Int, _ m: Int, _ d: Int) -> String? {
            let c = DateComponents(year: y, month: m, day: d); guard let t = cal.date(from: c), cal.component(.day, from: t) == d, cal.component(.month, from: t) == m else { return nil }
            return String(format: "%04d-%02d-%02d", y, m, d)
        }
        // Un jour sans son année est le dernier qui soit passé.
        func past(_ m: Int, _ d: Int) -> String? { let y = cal.component(.year, from: now); return [y, y - 1, y - 2, y - 3, y - 4].lazy.compactMap { v in made(v, m, d).flatMap { s in span(s, now: now).map { $0.start <= now } == true ? s : nil } }.first }
        func month(_ s: String) -> Int? { months.firstIndex(of: s).map { $0 + 1 } }
        if w.count == 1 {
            // « la semaine » ne dit pas laquelle.
            if all.count > 1, unit(a) != nil { return nil }
            if let v = canon(a, now) { return (v, a == "aujourdhui" || a.contains("..") || a.contains("-") && a.last?.isNumber == true && !(a.first?.isNumber ?? false)) }
            // « 01/04/2025 », « 1/4 », « 04/2025 ».
            let p = a.split(whereSeparator: { "/.".contains($0) }).map(String.init), n = p.compactMap { Int($0) }
            guard p.count > 1, n.count == p.count, a.contains("/") || p.count == 3 else { return nil }
            if n.count == 3, let v = made(p[2].count == 2 ? 2000 + n[2] : n[2], n[1], n[0]), year(String(v.prefix(4))) != nil { return (v, true) }
            if n.count == 2, year(p[1]) != nil, (1...12).contains(n[0]) { return (String(format: "%04d-%02d", n[1], n[0]), true) }
            if n.count == 2, p[1].count < 3, let v = past(n[1], n[0]) { return (v, false) }
            return nil
        }
        // « il y a deux jours », « two days ago ».
        if w.count == 5, w[0] == "il", w[1] == "y", w[2] == "a", let n = number(w[3]), let u = unit(w[4]) { return (ago(n, u.name), true) }
        if w.count == 3, w[2] == "ago", let n = number(w[0]) ?? (w[0] == "a" ? 1 : nil), let u = unit(w[1]) { return (ago(n, u.name), true) }
        if ["ce", "cet", "cette", "ces"].contains(a) {
            var r = Array(w.dropFirst()); if r.last == "ci" { r.removeLast() }
            if a != "ces", r.count == 1 {
                switch r[0] { case "semaine", "mois", "annee": return (r[0], true); case "matin", "jour": return ("aujourdhui", true); case "week-end": return ("week-end", true); default: break }
                if seasons.contains(r[0]) || days.contains(r[0]) || months.contains(r[0]) { return (r[0], true) }
            }
            return r.count == 3 ? lately(r) : nil
        }
        if let v = lately(w) { return v }
        if w.count == 2, gone.contains(w[1]) || a == "dernier" {
            let x = a == "dernier" ? w[1] : a
            if let u = unit(x) { return u.name == "jour" ? nil : ("\(u.name)-1", true) }
            if days.contains(x) || x == "week-end" || seasons.contains(x) { return ("\(x)-1", true) }
            if months.contains(x) { return (x, true) }
        }
        if w.count == 2, a == "derniere" || a == "dernieres" || a == "derniers", let u = unit(w[1]) { return (a.hasSuffix("s") ? ["j": "7j", "s": "4s", "m": "3m", "a": "3a"][u.short]! : "1\(u.short)", true) }
        // « lundi 3 mars » : le nom du jour n'ajoute rien à sa date.
        if days.contains(a), w.count > 2, dayNumber(w[1]) != nil { w.removeFirst() }
        if w.count == 2 || w.count == 3 {
            let y = w.count == 3 ? year(w[2]) : nil; if w.count == 3, y == nil { return nil }
            for (d, m) in [(w[0], w[1]), (w[1], w[0])] { if let d = dayNumber(d), let m = month(m) { return (y.map { made($0, m, d) } ?? past(m, d)).map { ($0, false) } } }
        }
        if w.count == 2, let y = year(w[1]) {
            if let m = month(a) { return (String(format: "%04d-%02d", y, m), false) }
            if seasons.contains(a) || a == "noel" { return ("\(a)-\(y)", false) }
        }
        // « début mars », « fin décembre 2024 », « mi-mai ».
        if w.count < 4, let part = ["debut": 0, "mi": 1, "milieu": 1, "fin": 2][a.hasPrefix("mi-") ? "mi" : a] {
            var r = a.hasPrefix("mi-") ? [String(a.dropFirst(3))] + w.dropFirst() : Array(w.dropFirst()); while let f = r.first, articles.contains(f), r.count > 1 { r.removeFirst() }
            if let m = r.first.flatMap(month), r.count == 1 || r.count == 2 && year(r[1]) != nil, let s = span(r.count == 2 ? String(format: "%@-%02d", r[1], m) : r[0], now: now) {
                let y = cal.component(.year, from: s.start), last = cal.range(of: .day, in: .month, for: s.start)?.count ?? 30, ends = [(1, 10), (11, 20), (21, last)][part]
                return ("\(made(y, m, ends.0)!)..\(made(y, m, ends.1)!)", true)
            }
        }
        return nil
    }
    /// « les trois derniers jours », « ces 2 dernières semaines », « last ten days ».
    private static func lately(_ w: [String]) -> Moment? {
        guard w.count == 3, let u = unit(w[2]) else { return nil }
        if let n = number(w[0]), gone.contains(w[1]) { return ("\(n)\(u.short)", true) }
        if gone.contains(w[0]), let n = number(w[1]) { return ("\(n)\(u.short)", true) }
        return nil
    }
    /// « huit jours » et « quinze jours » sont des semaines.
    private static func ago(_ n: Int, _ unit: String) -> String { unit == "jour" ? n == 8 ? "semaine-1" : n == 15 ? "semaine-2" : n == 1 ? "hier" : "jour-\(n)" : "\(unit)-\(n)" }
    private static func settle(_ month: String, before: Date, _ now: Date) -> String? {
        guard let m = months.firstIndex(of: month) else { return nil }
        var y = calendar.component(.year, from: span(month, now: now)?.start ?? now)
        while let s = span(String(format: "%04d-%02d", y, m + 1), now: now), s.start > before { y -= 1 }
        return String(format: "%04d-%02d", y, m + 1)
    }

    // MARK: Relire

    /// Un moment déjà écrit à notre façon, ou un mot qui en est un.
    private static func canon(_ s: String, _ now: Date) -> String? {
        switch s { case "today", "aujourdhui": return "aujourdhui"; case "yesterday", "hier": return "hier"; case "avanthier": return "jour-2"; case "": return nil; default: break }
        return span(s, now: now) == nil ? nil : s
    }
    private static var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.locale = Locale(identifier: "fr_FR"); c.firstWeekday = 2; c.minimumDaysInFirstWeek = 4; c.timeZone = .current; return c }

    /// Du premier instant au dernier. Un moment relatif bouge avec le jour : l'espace « cette semaine » se vide et se remplit seul.
    static func span(_ value: String, now: Date = Date()) -> DateInterval? {
        let cal = calendar, s = value
        if s.hasPrefix("<") { return span(String(s.dropFirst()), now: now).map { DateInterval(start: .distantPast, end: $0.start.addingTimeInterval(-0.001)) } }
        if s.hasPrefix(">") { return span(String(s.dropFirst()), now: now).map { DateInterval(start: $0.end, end: .distantFuture) } }
        if let r = s.range(of: "..") {
            let a = String(s[..<r.lowerBound]), b = String(s[r.upperBound...]); guard !(a.isEmpty && b.isEmpty) else { return nil }
            let x = a.isEmpty ? Date.distantPast : span(a, now: now)?.start, y = b.isEmpty ? Date.distantFuture : span(b, now: now)?.end
            guard let x, let y, x <= y else { return nil }
            return DateInterval(start: x, end: y)
        }
        func whole(_ u: Calendar.Component, _ back: Int) -> DateInterval? { cal.date(byAdding: u, value: -back, to: now).flatMap { cal.dateInterval(of: u, for: $0) }.map(shut) }
        // Le dernier instant d'un jour n'est pas le premier du suivant.
        func shut(_ i: DateInterval) -> DateInterval { DateInterval(start: i.start, end: i.end.addingTimeInterval(-0.001)) }
        func days(_ y: Int, _ m: Int, _ d: Int, _ y2: Int, _ m2: Int, _ d2: Int) -> DateInterval? {
            guard let a = cal.date(from: DateComponents(year: y, month: m, day: d)), let b = cal.date(from: DateComponents(year: y2, month: m2, day: d2)), let e = cal.dateInterval(of: .day, for: b)?.end else { return nil }
            return shut(DateInterval(start: a, end: e))
        }
        let p = s.split(separator: "-", omittingEmptySubsequences: false).map(String.init), here = cal.component(.year, from: now)
        if s == "aujourdhui" { return whole(.day, 0) }; if s == "hier" { return whole(.day, 1) }
        if s.hasPrefix("week-end") {
            let back = s == "week-end" ? 0 : s == "week-end-1" ? 1 : -1; guard back >= 0, let week = cal.dateInterval(of: .weekOfYear, for: now), let sat = cal.date(byAdding: .day, value: 5, to: week.start) else { return nil }
            // En semaine, « ce week-end » est celui qui vient de passer : on n'a encore rien gardé dans l'autre.
            guard let from = cal.date(byAdding: .weekOfYear, value: sat > now ? -1 : -back, to: sat), let to = cal.date(byAdding: .day, value: 2, to: from) else { return nil }
            return shut(DateInterval(start: from, end: to))
        }
        // « 7j », « 2s », « 6m », « 1a » : jusqu'à maintenant.
        if let u = s.last, let c: Calendar.Component = ["j": .day, "s": .weekOfYear, "m": .month, "a": .year][u], let n = Int(s.dropLast()), n > 0 {
            guard let from = cal.date(byAdding: c, value: -n, to: now) else { return nil }
            return DateInterval(start: cal.startOfDay(for: c == .day ? cal.date(byAdding: .day, value: 1, to: from)! : from), end: cal.dateInterval(of: .day, for: now)!.end.addingTimeInterval(-0.001))
        }
        guard let head = p.first, p.count < 4 else { return nil }
        let back = p.count == 2 ? Int(p[1]) : p.count == 1 ? 0 : nil
        if let u: Calendar.Component = ["jour": .day, "semaine": .weekOfYear, "mois": .month, "annee": .year][head], let back, back >= 0, back < 1000, !(head == "jour" && p.count == 1) { return whole(u, back) }
        if let d = Self.days.firstIndex(of: head), let back, (0...1).contains(back) {
            var n = (cal.component(.weekday, from: now) - 1 - d + 7) % 7; if n == 0, back == 1 { n = 7 }
            return whole(.day, n)
        }
        if let m = months.firstIndex(of: head), p.count == 1 { let y = here - (m + 1 > cal.component(.month, from: now) ? 1 : 0); return cal.date(from: DateComponents(year: y, month: m + 1)).flatMap { cal.dateInterval(of: .month, for: $0) }.map(shut) }
        // L'hiver porte l'année où il finit.
        func season(_ i: Int, _ y: Int) -> DateInterval? { [days(y, 3, 20, y, 6, 20), days(y, 6, 21, y, 9, 22), days(y, 9, 23, y, 12, 20), days(y - 1, 12, 21, y, 3, 19)][i] }
        if let i = seasons.firstIndex(of: head), let back {
            if back > 1000 { return year(p[1]) == nil ? nil : season(i, back) }
            let gone = [here + 1, here, here - 1, here - 2].compactMap { season(i, $0) }.filter { $0.start <= now }, inside = gone.first.map { $0.end >= now } ?? false
            return back == 0 ? gone.first : back == 1 ? inside ? gone.dropFirst().first : gone.first : nil
        }
        if head == "noel", let back { let y = back > 1000 ? back : { days(here, 12, 25, here, 12, 25)!.start <= now ? here : here - 1 }(); return back == 0 || back > 1000 ? days(y, 12, 24, y, 12, 25) : nil }
        guard year(head) != nil, let y = Int(head) else { return nil }
        let n = p.dropFirst().map { $0.count == 2 ? Int($0) ?? 0 : 0 }; guard n.allSatisfy({ $0 > 0 }), n.first ?? 1 < 13, n.count < 2 || n[1] < 32 else { return nil }
        return cal.date(from: DateComponents(year: y, month: n.first ?? 1, day: n.count > 1 ? n[1] : 1)).flatMap { cal.dateInterval(of: n.count > 1 ? .day : n.count == 1 ? .month : .year, for: $0) }.map(shut)
    }

    // MARK: Dire

    static func label(_ value: String) -> String { let s = phrase(value, alone: true); return s.prefix(1).uppercased() + s.dropFirst() }
    /// `alone` : « 1er avril 2025 », sinon « le 1er avril 2025 », pour suivre « avant » ou « depuis ».
    private static func phrase(_ value: String, alone: Bool) -> String {
        if value.hasPrefix("<") { return "avant " + phrase(String(value.dropFirst()), alone: false) }
        if value.hasPrefix(">") { return "après " + phrase(String(value.dropFirst()), alone: false) }
        if let r = value.range(of: "..") {
            let a = String(value[..<r.lowerBound]), b = String(value[r.upperBound...])
            if b.isEmpty { return "depuis " + phrase(a, alone: false) }; if a.isEmpty { return "jusqu’à " + phrase(b, alone: false) }
            return "\(phrase(a, alone: true)) → \(phrase(b, alone: true))"
        }
        if let u = value.last, let n = Int(value.dropLast()), let w = ["j": ("jours", "dernier jour"), "s": ("semaines", "dernière semaine"), "m": ("mois", "dernier mois"), "a": ("années", "dernière année")][u] {
            let one = n == 1, f = "sa".contains(u); return one ? w.1 : "\(n) derni\(f ? "ères" : "ers") \(w.0)"
        }
        let p = value.split(separator: "-").map(String.init), n = p.count > 1 ? Int(p[1]) ?? 0 : 0
        switch value {
        case "aujourdhui": return "aujourd’hui"; case "hier": return "hier"; case "jour-2": return "avant-hier"
        case "semaine": return "cette semaine"; case "semaine-1": return "la semaine dernière"
        case "mois": return "ce mois-ci"; case "mois-1": return "le mois dernier"
        case "annee": return "cette année"; case "annee-1": return "l’année dernière"
        case "week-end": return alone ? "week-end" : "ce week-end"; case "week-end-1": return "le week-end dernier"
        default: break
        }
        switch p.first ?? "" {
        case "jour": return "il y a \(n) jours"; case "semaine": return "il y a \(n) semaines"; case "mois": return "il y a \(n) mois"; case "annee": return "il y a \(n) ans"
        case let d where days.contains(d): return n == 1 ? d + " dernier" : d
        case let m where months.contains(m): return monthNames[months.firstIndex(of: m)!]
        case let t where seasons.contains(t):
            let i = seasons.firstIndex(of: t)!, name = seasonNames[i], the = i == 0 ? "le " : "l’"
            return (alone ? "" : the) + name + (n > 1000 ? i == 3 ? " \(n - 1)-\(n)" : " \(n)" : n == 1 ? " dernier" : "")
        case "noel": return "Noël" + (n > 1000 ? " \(n)" : "")
        default: break
        }
        guard p.count > 1, (1...12).contains(n) else { return value }
        guard p.count > 2, let d = Int(p[2]) else { return "\(monthNames[n - 1]) \(p[0])" }
        return (alone ? "" : "le ") + "\(d == 1 ? "1er" : "\(d)") \(monthNames[n - 1]) \(p[0])"
    }
    /// Les jours exacts : « du 14 au 20 décembre 2026 ».
    static func exact(_ value: String, now: Date = Date()) -> String {
        guard let s = span(value, now: now) else { return "" }
        let cal = calendar, a = cal.dateComponents([.year, .month, .day], from: s.start), b = cal.dateComponents([.year, .month, .day], from: s.end)
        func day(_ c: DateComponents, _ month: Bool = true, _ year: Bool = true) -> String { (c.day == 1 ? "1er" : "\(c.day!)") + (month ? " \(monthNames[c.month! - 1])" : "") + (year ? " \(c.year!)" : "") }
        if s.start == .distantPast { return "jusqu’au " + day(b) }; if s.end == .distantFuture { return "depuis le " + day(a) }
        if a == b { return "\(days[cal.component(.weekday, from: s.start) - 1]) \(day(a))" }
        return "du \(day(a, a.month != b.month || a.year != b.year, a.year != b.year)) au \(day(b))"
    }
}
