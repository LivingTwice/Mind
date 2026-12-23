import AppKit
import AVFoundation
import Vision
import CoreImage

/// Lecture des images sur l'appareil : couleurs, objets, texte, empreinte, sujet détouré.
enum Eye {
    /// `headline` : la phrase écrite en plus grand. `share` : la place que prend le texte, entre 0 et 1.
    struct Sight { var colors: [String] = []; var labels: [String] = []; var text = ""; var headline = ""; var share = 0.0; var print: [Float] = []; var aspect = 1.0 }

    static func thumbnail(_ url: URL, _ side: CGFloat) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: side
        ] as CFDictionary)
    }
    static func aspect(_ url: URL) -> Double {
        guard let image = thumbnail(url, 200), image.height > 0 else { return 1 }
        return Double(image.width) / Double(image.height)
    }

    /// Les teintes seules, les teintes et les mots, ou tout ce qui se voit.
    enum Depth { case colors, words, whole }
    static func look(_ url: URL, deep: Depth = .whole) -> Sight {
        var out = Sight()
        guard let image = thumbnail(url, 1600) else { return out }
        out.aspect = Double(image.width) / Double(max(1, image.height))
        out.colors = palette(image)
        guard deep != .colors else { return out }
        let lines = read(image, corrected: true)
        out.text = text(url, image, lines)
        (out.headline, out.share) = headline(lines, Double(image.height) / Double(max(1, image.width)))
        guard deep == .whole else { return out }
        let classify = VNClassifyImageRequest(), feature = VNGenerateImageFeaturePrintRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        for request in [classify, feature] as [VNRequest] { try? handler.perform([request]) }
        out.labels = names(classify.results ?? [], image, handler, written: out.share)
        if let f = feature.results?.first, f.elementType == .float {
            out.print = f.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }
        return out
    }

    /// Tout ce qui est écrit sur l'image. Un premier regard d'ensemble, corrigé par le dictionnaire ; un second, mot à mot, pour les marques et les noms qu'il déforme ; puis bande par bande et de plus près, pour les petites lignes du bas d'une affiche ou d'une capture.
    static func text(_ url: URL, _ image: CGImage, _ whole: [Line]) -> String {
        var lines: [String] = [], known = Set<String>()
        func add(_ found: [Line], _ floor: Float) {
            for f in found where f.sure >= floor {
                let words = f.text.folded.words.filter { $0.count > 1 }
                // Une ligne déjà lue, en entier ou par morceaux, n'entre pas deux fois.
                guard !words.isEmpty, !words.allSatisfy(known.contains) else { continue }
                known.formUnion(words); lines.append(f.text)
            }
        }
        add(whole, 0.35); add(read(image, corrected: false), 0.5)
        // Plus grand que la lecture d'ensemble, ou trop petit pour elle : dans les deux cas, les petits caractères lui échappent.
        guard let close = thumbnail(url, 3600), close.width > 90, close.height > 90 else { return lines.joined(separator: "\n") }
        let bands = close.height > close.width * 3 ? 6 : 3, tall = close.height / bands, lap = tall / 6
        for i in 0..<bands {
            let y = max(0, i * tall - lap), h = min(close.height - y, tall + 2 * lap)
            guard let part = close.cropping(to: CGRect(x: 0, y: y, width: close.width, height: h)) else { continue }
            add(read(close.width < 1500 ? enlarged(part, min(2.4, 2200 / Double(close.width))) ?? part : part, corrected: false), 0.5)
        }
        return lines.joined(separator: "\n")
    }
    /// Une ligne lue, sa fiabilité et sa place : origine en bas à gauche, entre 0 et 1.
    struct Line { var text: String, sure: Float, box: CGRect }
    private static func read(_ image: CGImage, corrected: Bool) -> [Line] {
        let r = VNRecognizeTextRequest()
        r.recognitionLevel = .accurate; r.recognitionLanguages = ["fr-FR", "en-US"]; r.automaticallyDetectsLanguage = true; r.usesLanguageCorrection = corrected
        try? VNImageRequestHandler(cgImage: image).perform([r])
        return (r.results ?? []).compactMap { o in o.topCandidates(1).first.map { Line(text: $0.string, sure: o.confidence, box: o.boundingBox) } }
    }
    /// Une affiche, une diapositive ou une page se nomment par ce qui y est écrit en plus grand. Quand tout a la même taille, rien n'est un titre.
    static func headline(_ found: [Line], _ tall: Double) -> (text: String, share: Double) {
        let lines = found.filter { $0.sure >= 0.45 && $0.text.contains(where: \.isLetter) }, share = found.reduce(0) { $0 + $1.box.width * $1.box.height }
        let sizes = lines.map(\.box.height).sorted(); guard let top = lines.filter({ $0.text.filter(\.isLetter).count > 2 }).max(by: { $0.box.height < $1.box.height }) else { return ("", share) }
        guard top.box.height >= 0.026, lines.count < 4 || top.box.height >= sizes[sizes.count / 2] * 1.35 else { return ("", share) }
        // Un titre court sur plusieurs lignes : celles qui ont sa taille et se touchent.
        var group = [top]
        for l in lines.sorted(by: { abs($0.box.midY - top.box.midY) < abs($1.box.midY - top.box.midY) }) where l.box != top.box && l.box.height >= top.box.height * 0.68 {
            if group.contains(where: { g in abs(g.box.midY - l.box.midY) < (g.box.height + l.box.height) * 0.95 && g.box.minX < l.box.maxX + 0.06 && l.box.minX < g.box.maxX + 0.06 }) { group.append(l) }
        }
        group.sort { abs($0.box.midY - $1.box.midY) < top.box.height * 0.5 ? $0.box.minX < $1.box.minX : $0.box.midY > $1.box.midY }
        let t = group.map(\.text.clean).joined(separator: " ").replacingOccurrences(of: "(?<=\\p{L})- (?=\\p{Ll})", with: "", options: .regularExpression)
        return ((3...90).contains(t.count) && t.words.count < 15 && Names.speaks(t) ? t : "", share)
    }
    private static func enlarged(_ image: CGImage, _ k: Double) -> CGImage? {
        let w = Int(Double(image.width) * k), h = Int(Double(image.height) * k)
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high; c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h)); return c.makeImage()
    }

    /// Ce qui est vu, du plus net au moins net, puis combien de personnes et sous quelle lumière. Rien n'est gardé qui ne soit sûr : une image sans étiquette vaut mieux qu'une image mal étiquetée.
    static func names(_ seen: [VNClassificationObservation], _ image: CGImage, _ handler: VNImageRequestHandler, written share: Double) -> [String] {
        var out = Glossary.blend(Glossary.keep(seen.filter { $0.confidence > 0.05 }.map(glimpse)), Lens.near(image)), paper = Glossary.written(out) || share > 0.2
        if paper, share < 0.02 { out.removeAll { ["document", "printed_page"].contains($0) }; paper = Glossary.written(out) }
        // « Personne, adulte » ne dit ni combien, ni comment.
        if out.contains(where: { ["people", "adult", "child", "baby", "teen"].contains($0) }) {
            let faces = VNDetectFaceRectanglesRequest(), bodies = VNGeneratePersonInstanceMaskRequest(); try? handler.perform([faces]); try? handler.perform([bodies])
            let big = (faces.results ?? []).filter { $0.boundingBox.height > 0.16 }.count, all = max(faces.results?.count ?? 0, bodies.results?.first?.allInstances.count ?? 0)
            let who = big == 1 && all < 3 ? "portrait" : big == 2 && all < 4 ? "duo_portrait" : big > 2 ? "group_portrait" : all > 3 ? "group" : all == 2 ? "two_people" : all == 1 ? "one_person" : ""
            if !who.isEmpty { out.removeAll { ["people", "adult"].contains($0) }; if !out.contains(where: { ["child", "baby", "teen", "crowd"].contains($0) }) { out.append(who) } }
            else if out.contains("people") { out.removeAll { $0 == "adult" } }
        }
        // Un éclairage ne se remarque que sur quelqu'un, ou quand il n'y a que lui : un paysage a toujours ses ombres.
        if !paper, share < 0.05, let l = light(image), l != "chiaroscuro" || out.isEmpty || out.contains(where: { Glossary.entry($0)?.nature == .folk }) { out.append(l) }
        return out
    }
    private static func glimpse(_ o: VNClassificationObservation) -> Glossary.Glimpse {
        Glossary.Glimpse(id: o.identifier, trust: o.confidence, sure: o.hasMinimumRecall(0.01, forPrecision: 0.9) ? 9 : o.hasMinimumRecall(0.01, forPrecision: 0.8) ? 8 : o.hasMinimumRecall(0.01, forPrecision: 0.6) ? 6 : 0)
    }
    /// La lumière se mesure, elle ne se devine pas : noir et blanc, clair-obscur, ou tons pastel.
    static func light(_ image: CGImage) -> String? {
        let n = 48; var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let c = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.interpolationQuality = .medium; c.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        var labs: [Lab] = []; labs.reserveCapacity(n * n)
        for i in stride(from: 0, to: px.count, by: 4) where px[i + 3] > 200 { labs.append(Lab(r: Double(px[i]) / 255, g: Double(px[i + 1]) / 255, b: Double(px[i + 2]) / 255)) }
        guard labs.count > n * n / 2 else { return nil }
        let l = labs.map(\.l).sorted(), c1 = labs.map(\.chroma).sorted(), at = { (a: [Double], q: Double) in a[Int(Double(a.count - 1) * q)] }
        let spread = at(l, 0.95) - at(l, 0.05), dark = Double(labs.filter { $0.l < 0.36 }.count) / Double(labs.count), bright = Double(labs.filter { $0.l > 0.72 }.count) / Double(labs.count)
        if at(c1, 0.97) < 0.018, spread > 0.35 { return "black_white" }
        if dark > 0.3, bright > 0.025, bright < 0.45, spread > 0.5 { return "chiaroscuro" }
        if at(l, 0.12) > 0.68, at(c1, 0.5) > 0.025, at(c1, 0.95) < 0.13, spread < 0.32 { return "pastel" }
        return nil
    }

    /// Teintes dominantes par k-moyennes en OKLab, avec une prime aux couleurs vives.
    static func palette(_ image: CGImage, count: Int = 6) -> [String] {
        let side = 56
        var raw = [UInt8](repeating: 0, count: side * side * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: &raw, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        var points: [Lab] = []
        for i in stride(from: 0, to: raw.count, by: 4) where raw[i + 3] > 200 {
            points.append(Lab(r: Double(raw[i]) / 255, g: Double(raw[i + 1]) / 255, b: Double(raw[i + 2]) / 255))
        }
        guard points.count > 20 else { return [] }
        // Graines éloignées les unes des autres pour ne pas perdre les accents.
        var centers = [points[points.count / 2]]
        while centers.count < 9 {
            let far = points.max { p, q in centers.map { $0.distance(p) }.min()! < centers.map { $0.distance(q) }.min()! }!
            if centers.map({ $0.distance(far) }).min()! < 0.03 { break }
            centers.append(far)
        }
        var weight = [Int](repeating: 0, count: centers.count)
        for _ in 0..<9 {
            var sum = [(Double, Double, Double)](repeating: (0, 0, 0), count: centers.count)
            weight = [Int](repeating: 0, count: centers.count)
            for p in points {
                var best = 0, d = Double.infinity
                for (i, c) in centers.enumerated() { let x = c.distance(p); if x < d { d = x; best = i } }
                sum[best].0 += p.l; sum[best].1 += p.a; sum[best].2 += p.b; weight[best] += 1
            }
            for i in centers.indices where weight[i] > 0 { let n = Double(weight[i]); centers[i] = Lab(l: sum[i].0 / n, a: sum[i].1 / n, b: sum[i].2 / n) }
        }
        let ranked = centers.indices.filter { Double(weight[$0]) > Double(points.count) * 0.006 }
            .sorted { Double(weight[$0]) * (1 + centers[$0].chroma * 7) > Double(weight[$1]) * (1 + centers[$1].chroma * 7) }
        var out: [Lab] = []
        for i in ranked where !out.contains(where: { $0.distance(centers[i]) < 0.07 }) { out.append(centers[i]) }
        return out.prefix(count).map(\.hex)
    }

    /// Détoure le sujet principal et l'enregistre en PNG transparent.
    static func cutout(_ url: URL) -> Data? {
        guard let image = thumbnail(url, 1600) else { return nil }
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: image)
        try? handler.perform([request])
        guard let found = request.results?.first, !found.allInstances.isEmpty,
              let buffer = try? found.generateMaskedImage(ofInstances: found.allInstances, from: handler, croppedToInstancesExtent: true) else { return nil }
        let ci = CIImage(cvPixelBuffer: buffer)
        guard let cg = CIContext().createCGImage(ci, from: ci.extent), cg.width > 60, cg.height > 60 else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    }
}

// MARK: Vidéos

extension Eye {
    struct Still { var at: Double, image: CGImage }
    /// Quelques images d'une vidéo, du début à la fin. Réduites : elles servent à choisir et à reconnaître, pas à montrer.
    static func stills(_ url: URL, _ count: Int = 9) async -> [Still] {
        let asset = AVURLAsset(url: url), film = AVAssetImageGenerator(asset: asset)
        film.appliesPreferredTrackTransform = true; film.maximumSize = CGSize(width: 640, height: 640)
        guard let length = try? await asset.load(.duration).seconds, length.isFinite, length > 0 else { return [] }
        var out: [Still] = []
        for i in 0..<count {
            let t = length * (0.05 + 0.9 * Double(i) / Double(count - 1))
            // Une vidéo courte ou peu découpée rend plusieurs fois la même image.
            guard let r = try? await film.image(at: CMTime(seconds: t, preferredTimescale: 600)), !out.contains(where: { $0.at == r.actualTime.seconds }) else { continue }
            out.append(Still(at: r.actualTime.seconds, image: r.image))
        }
        return out
    }
    /// L'instant qui annonce le mieux la vidéo : ni noir, ni vide, ni quelconque. À mérite égal, le plus proche du début, qui ne dévoile rien.
    static func poster(_ stills: [Still]) -> Double? {
        let end = max(0.1, stills.last?.at ?? 0)
        return stills.map { s -> (at: Double, score: Double) in
            let look = VNCalculateImageAestheticsScoresRequest(); try? VNImageRequestHandler(cgImage: s.image).perform([look])
            let (light, relief) = relief(s.image), dull = light < 0.1 || light > 0.94 || relief < 0.06
            return (s.at, Double(look.results?.first?.overallScore ?? 0) + relief * 0.6 - s.at / end * 0.25 - (look.results?.first?.isUtility == true ? 0.3 : 0) - (dull ? 2 : 0))
        }.max { $0.score < $1.score }?.at
    }
    /// Clarté moyenne et contraste, entre 0 et 1.
    private static func relief(_ image: CGImage) -> (light: Double, relief: Double) {
        let n = 32; var px = [UInt8](repeating: 0, count: n * n)
        guard let c = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return (0.5, 0.2) }
        c.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        let v = px.map { Double($0) / 255 }, m = v.reduce(0, +) / Double(v.count)
        return (m, (v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(v.count)).squareRoot())
    }
    #if DEBUG
    static func relief(ofFile url: URL) -> (light: Double, relief: Double) { thumbnail(url, 400).map(relief) ?? (0, 0) }
    #endif
    /// Ce qui revient d'une image à l'autre. Vu une seule fois sur neuf, un objet est souvent une erreur.
    static func seen(_ stills: [Still]) -> [String] {
        var tally: [String: (times: Int, trust: Float)] = [:]
        for s in stills {
            let classify = VNClassifyImageRequest(); try? VNImageRequestHandler(cgImage: s.image).perform([classify])
            for l in classify.results ?? [] where l.hasMinimumRecall(0.01, forPrecision: 0.8) && Glossary.word(l.identifier) != nil { let o = tally[l.identifier] ?? (0, 0); tally[l.identifier] = (o.times + 1, o.trust + l.confidence) }
        }
        return tally.filter { $0.value.times > 1 || stills.count < 4 }.sorted { ($0.value.times, $0.value.trust, $1.key) > ($1.value.times, $1.value.trust, $0.key) }.prefix(10).map { $0.key.replacingOccurrences(of: "_", with: " ") }
    }
}
