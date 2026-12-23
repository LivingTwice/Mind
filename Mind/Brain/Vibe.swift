import AppKit
import Accelerate
import Vision

/// Ce qu'une image dégage : ce qu'elle montre, ses couleurs, sa lumière, son grain.
struct Look: Sendable {
    /// Le fichier regardé. Une autre couverture, un autre regard.
    var file = ""
    /// Le sujet, vu par Vision. Vide tant qu'il n'a pas été regardé.
    var print: [Float] = []
    /// Les couleurs, réparties en familles de teinte et de lumière.
    var hues: [Float] = []
    /// L'atmosphère : clarté, contraste, saturation, chaleur, ombres, lumières, netteté, et la clarté des quatre coins.
    var mood: [Float] = []

    private static let tints = 10, lights = 4
    private static var width: Int { (tints + 1) * lights }

    /// Lit les couleurs et l'atmosphère. Quelques millisecondes : une vignette suffit.
    static func glance(_ image: CGImage) -> (hues: [Float], mood: [Float]) {
        let side = 64; var px = [UInt8](repeating: 0, count: side * side * 4)
        guard let c = CGContext(data: &px, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return ([], []) }
        c.interpolationQuality = .medium; c.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        var hues = [Float](repeating: 0, count: width), l = [Float](repeating: 0, count: side * side), n: Float = 0, chroma: Float = 0, warm: Float = 0, green: Float = 0, dark: Float = 0, bright: Float = 0
        for i in 0..<side * side {
            let a = px[i * 4 + 3]; guard a > 100 else { l[i] = -1; continue }
            let p = Lab(r: Double(px[i * 4]) / 255, g: Double(px[i * 4 + 1]) / 255, b: Double(px[i * 4 + 2]) / 255), v = Float(p.l), k = Float(p.chroma)
            l[i] = v; n += 1; chroma += k; warm += Float(p.b); green += Float(p.a); if v < 0.32 { dark += 1 }; if v > 0.86 { bright += 1 }
            pour(p, 1, &hues)
        }
        guard n > 0 else { return ([], []) }
        let seen = l.filter { $0 >= 0 }, mean = vDSP.mean(seen), spread = vDSP.rootMeanSquare(vDSP.add(-mean, seen))
        var edge: Float = 0; for y in 0..<side - 1 { for x in 0..<side - 1 { let v = l[y * side + x], r = l[y * side + x + 1], d = l[(y + 1) * side + x]; if v >= 0, r >= 0, d >= 0 { edge += abs(v - r) + abs(v - d) } } }
        func corner(_ x0: Int, _ y0: Int) -> Float { var s: Float = 0, k: Float = 0; for y in y0..<y0 + side / 2 { for x in x0..<x0 + side / 2 where l[y * side + x] >= 0 { s += l[y * side + x]; k += 1 } }; return k > 0 ? s / k - mean : 0 }
        // Chaque trait est ramené à une même étendue, pour qu'aucun n'écrase les autres.
        let mood = [mean / 0.2, spread / 0.07, chroma / n / 0.045, warm / n / 0.045, green / n / 0.035, dark / n / 0.28, bright / n / 0.28, edge / n / 0.045, corner(0, 0) / 0.2, corner(side / 2, 0) / 0.2, corner(0, side / 2) / 0.2, corner(side / 2, side / 2) / 0.2]
        return (settled(hues), mood)
    }
    /// Une palette n'a que ses teintes, mais elles disent déjà une ambiance.
    static func palette(_ colors: [String]) -> Look {
        var hues = [Float](repeating: 0, count: width); for (i, h) in colors.enumerated() { pour(Lab(hex: h), Float(1 / Double(i + 2)), &hues) }
        var out = Look(); out.hues = settled(hues); return out
    }
    /// Verse une couleur dans ses familles, en débordant sur les voisines : deux bleus proches ne tombent jamais de part et d'autre d'un mur.
    private static func pour(_ p: Lab, _ w: Float, _ into: inout [Float]) {
        let light = min(max(Float(p.l), 0), 0.999) * Float(lights) - 0.5, y0 = Int(light.rounded(.down)), fy = light - Float(y0), vivid = Float(min(1, max(0, (p.chroma - 0.018) / 0.05)))
        let turn = Float((p.hue / (2 * .pi) + 1).truncatingRemainder(dividingBy: 1)) * Float(tints), x0 = Int(turn.rounded(.down)), fx = turn - Float(x0)
        // Une couleur vive marque plus qu'un gris de fond.
        let weight = w * (0.55 + min(1.1, Float(p.chroma) * 7))
        for (y, ky) in [(y0, 1 - fy), (y0 + 1, fy)] { let row = min(max(y, 0), lights - 1) * (tints + 1)
            into[row + tints] += weight * ky * (1 - vivid)
            into[row + x0 % tints] += weight * ky * vivid * (1 - fx); into[row + (x0 + 1) % tints] += weight * ky * vivid * fx }
    }
    private static func settled(_ v: [Float]) -> [Float] { let s = vDSP.sum(v); return s > 0 ? v.map { ($0 / s).squareRoot() } : [] }

    /// Le regard profond : ce que l'image représente.
    static func gaze(_ image: CGImage) -> [Float] {
        let r = VNGenerateImageFeaturePrintRequest(); try? VNImageRequestHandler(cgImage: image).perform([r])
        guard let f = r.results?.first, f.elementType == .float else { return [] }
        return f.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    // MARK: Ressemblance

    enum Ear: String, CaseIterable { case all = "Ambiance", hues = "Couleurs", subject = "Sujet" }
    func tint(_ o: Look) -> Double? { hues.isEmpty || hues.count != o.hues.count ? nil : Double(vDSP.dot(hues, o.hues)) }
    func air(_ o: Look) -> Double? { mood.isEmpty || mood.count != o.mood.count ? nil : exp(-Double(vDSP.distanceSquared(mood, o.mood)) / 14) }
    /// De 0, rien à voir, à 1, le même sujet. La distance de Vision va d'environ 0,2 entre deux vues d'une même chose à 1,2 entre deux inconnues.
    func matter(_ o: Look) -> Double? { print.isEmpty || print.count != o.print.count ? nil : min(1, max(0, (1.12 - Double(vDSP.distanceSquared(print, o.print).squareRoot())) / 0.72)) }

    /// À quel point deux images vont ensemble sur un même mur.
    func near(_ o: Look, _ ear: Ear) -> Double {
        // Partager un gris de fond est banal : la ressemblance des couleurs ne compte qu'au-delà de l'ordinaire.
        let t = tint(o).map { pow(max(0, ($0 - 0.35) / 0.65), 1.5) }, a = air(o), m = matter(o)
        func blend(_ list: [(Double?, Double)]) -> Double { let on = list.compactMap { v, w in v.map { ($0, w) } }, s = on.reduce(0) { $0 + $1.1 }; return s > 0 ? on.reduce(0) { $0 + $1.0 * $1.1 } / s * (0.55 + 0.45 * s / list.reduce(0) { $0 + $1.1 }) : 0 }
        switch ear {
        case .all: return blend([(m, 0.42), (t, 0.36), (a, 0.22)])
        case .hues: return blend([(t, 0.82), (a, 0.18)])
        case .subject: return blend([(m, 0.9), (a, 0.1)])
        }
    }
}

/// Le regard posé sur toute la bibliothèque, gardé d'une fois sur l'autre.
@MainActor @Observable final class Vibe {
    @ObservationIgnored private let store: Store
    @ObservationIgnored private var looks: [String: Look] = [:]
    @ObservationIgnored private var read = false
    @ObservationIgnored private var work: Task<Void, Never>?
    /// Combien d'images ont été regardées sur celles qui restaient à voir.
    private(set) var seen = 0
    private(set) var total = 0
    /// Avance à chaque lot regardé, pour que la planche se précise d'elle-même.
    private(set) var round = 0
    var looking: Bool { total > 0 && seen < total }

    init(_ store: Store) { self.store = store }

    /// L'image par laquelle une carte se laisse voir.
    static func face(_ c: Card) -> String { !c.cover.isEmpty ? c.cover : c.kind.isPicture ? c.media : "" }
    static func visible(_ c: Card) -> Bool { !face(c).isEmpty && ![.video, .audio].contains(c.cover.isEmpty ? c.kind : .image) || c.kind == .palette && !c.colors.isEmpty }
    private var pool: [Card] { store.alive.filter { !$0.hidden && Self.visible($0) } }
    private func fresh(_ c: Card) -> Bool { c.kind == .palette ? looks[c.id]?.file == c.colors.joined() : looks[c.id].map { $0.file == Self.face(c) && !$0.print.isEmpty } ?? false }

    /// Regarde ce qui ne l'a pas encore été, la source d'abord, puis ce qui lui ressemble déjà par ses couleurs.
    func look(from id: String) {
        if !read { looks = store.db.looks(); read = true }
        for c in pool where c.kind == .palette && !fresh(c) { var l = Look.palette(c.colors); l.file = c.colors.joined(); looks[c.id] = l }
        let todo = pool.filter { !fresh($0) }.sorted { ($0.id == id ? 1 : 0, $0.touched) > ($1.id == id ? 1 : 0, $1.touched) }
        work?.cancel(); total = todo.count; seen = 0; round += 1
        guard !todo.isEmpty else { return }
        let jobs = todo.map { (id: $0.id, file: Self.face($0), print: $0.kind.isSeen && $0.lists["dressed"] == nil ? store.prints[$0.id] : nil) }, media = store.db.media, db = store.db
        work = Task { [weak self] in
            // D'abord les couleurs de tout le monde, en un instant ; ensuite les sujets.
            var told = Date()
            for deep in [false, true] {
                var at = 0
                while at < jobs.count {
                    if Task.isCancelled { return }
                    let lot = Array(jobs[at..<min(jobs.count, at + (deep ? 4 : 40))]); at += lot.count
                    let known = lot.map { self?.looks[$0.id] }
                    let found = await withTaskGroup(of: (Int, Look?).self) { g in
                        for (i, j) in lot.enumerated() { g.addTask(priority: .userInitiated) {
                            var l = known[i]?.file == j.file ? known[i]! : Look(); if l.file == j.file, deep ? !l.print.isEmpty : !l.hues.isEmpty { return (i, nil) }
                            guard let image = Eye.thumbnail(Store.locate(j.file, media), deep ? 448 : 160) else { return (i, nil) }
                            l.file = j.file; if l.hues.isEmpty { (l.hues, l.mood) = Look.glance(image) }
                            if let p = j.print { l.print = p } else if deep { l.print = Look.gaze(image) }
                            return (i, l)
                        } }
                        var out: [(Int, Look)] = []; for await (i, l) in g { if let l { out.append((i, l)) } }; return out
                    }
                    guard let self, !Task.isCancelled else { return }
                    for (i, l) in found { self.looks[lot[i].id] = l }
                    if deep { let keep = found.map { (lot[$0.0].id, $0.1) }; Task.detached(priority: .utility) { for (id, l) in keep where !l.print.isEmpty { try? db.setLook(id, l) } }; self.seen = at }
                    // Le mur se précise par paliers : à chaque image, il ne tiendrait pas en place.
                    if at >= jobs.count && (deep || jobs.count > 150) || deep && Date().timeIntervalSince(told) > 0.9 { told = Date(); self.round += 1 }
                }
            }
        }
    }
    func rest() { work?.cancel(); total = 0; seen = 0 }

    /// Ce qui va avec cette image, du plus proche au plus lointain. S'arrête là où la ressemblance se perd.
    func board(_ id: String, _ ear: Look.Ear, wide: Bool = false) -> [(card: Card, near: Double)] {
        guard let me = looks[id] else { return [] }
        let all = pool.filter { $0.id != id }.compactMap { c in looks[c.id].map { (card: c, near: me.near($0, ear)) } }.sorted { ($0.near, $0.card.id) > ($1.near, $1.card.id) }
        guard let best = all.first?.near else { return [] }
        // Le seuil suit la bibliothèque : exigeant quand elle est riche, plus ouvert quand elle débute, jamais au point de tout confondre.
        let floor = max(wide ? 0.14 : 0.24, best * (wide ? 0.25 : 0.46))
        return Array(all.prefix { $0.near >= floor }.prefix(wide ? 120 : 60))
    }
    func look(_ id: String) -> Look? { looks[id] }
}
