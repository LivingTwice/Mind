import Accelerate
import CoreGraphics
import CoreML
import Foundation

/// Le regard de Mind : un modèle ouvert (SigLIP 2, de Google) qui dit combien une image s'accorde avec chacun des mots du dictionnaire. Tout se passe sur ce Mac, rien n'en sort.
enum Lens {
    /// L'accord de l'image avec chaque mot. Vide si le modèle manque : Mind s'en remet alors à l'œil du système.
    static func near(_ image: CGImage) -> [String: Float] {
        guard let (model, words) = Shelf.shared.take() else { return [:] }
        // L'image entière, tassée en carré, puis son centre à l'échelle : l'un voit la scène, l'autre le sujet.
        let w = CGFloat(image.width), h = CGFloat(image.height), s = min(w, h), long = max(w, h) / max(1, s) > 1.12
        let looks = [image] + (long ? [image.cropping(to: CGRect(x: (w - s) / 2, y: (h - s) / 2, width: s, height: s))].compactMap { $0 } : [])
        let seen = looks.compactMap { sight($0, model) }; guard let first = seen.first else { return [:] }
        var v = [Float](repeating: 0, count: first.count); for x in seen { vDSP_vadd(v, 1, x, 1, &v, 1, vDSP_Length(v.count)) }
        var size: Float = 0; vDSP_svesq(v, 1, &size, vDSP_Length(v.count)); size = max(size.squareRoot(), .leastNonzeroMagnitude); vDSP_vsdiv(v, 1, &size, &v, 1, vDSP_Length(v.count))
        return words.near(v)
    }
    private static func sight(_ image: CGImage, _ model: MLModel) -> [Float]? {
        let n = 256; var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let c = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let x = try? MLMultiArray(shape: [1, 3, 256, 256], dataType: .float32) else { return nil }
        // Un logo détouré se regarde sur du blanc.
        c.interpolationQuality = .high; c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: n, height: n)); c.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        let p = x.dataPointer.assumingMemoryBound(to: Float.self), area = n * n
        for i in 0..<area { for k in 0..<3 { p[k * area + i] = Float(px[i * 4 + k]) / 127.5 - 1 } }
        guard let out = try? model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["pixel_values": x])).featureValue(for: "image_embeds")?.multiArrayValue else { return nil }
        return (0..<out.count).map { out[$0].floatValue }
    }
    /// Les mots du dictionnaire, tels que le modèle les comprend. Appris une fois : voir Outils/regard.
    struct Words: Sendable {
        let names: [String], size: Int, grid: [Float]
        init?(_ data: Data) {
            guard let end = data.firstIndex(of: 10) else { return nil }
            names = String(decoding: data[..<end], as: UTF8.self).components(separatedBy: " ")
            let raw = Data(data[(end + 1)...]), count = raw.count / 2; guard !names.isEmpty, count > 0, count % names.count == 0 else { return nil }
            size = count / names.count; grid = raw.withUnsafeBytes { b in (0..<count).map { Float(b.loadUnaligned(fromByteOffset: $0 * 2, as: Float16.self)) } }
        }
        func near(_ v: [Float]) -> [String: Float] {
            guard v.count == size else { return [:] }
            var out = [Float](repeating: 0, count: names.count); vDSP_mmul(grid, 1, v, 1, &out, 1, vDSP_Length(names.count), 1, vDSP_Length(size))
            return Dictionary(zip(names, out)) { a, _ in a }
        }
    }
    /// Garde le modèle ouvert tant qu'on s'en sert, et rend sa mémoire une minute après la dernière image.
    private final class Shelf: @unchecked Sendable {
        static let shared = Shelf()
        private let lock = NSLock(); private var kept: (MLModel, Words)?, used = Date.distantPast, watching = false
        func take() -> (MLModel, Words)? {
            lock.lock(); defer { lock.unlock() }
            used = Date()
            if kept == nil, let m = Bundle.main.url(forResource: "Regard", withExtension: "mlmodelc"), let w = Bundle.main.url(forResource: "Regard", withExtension: "mots"), let data = try? Data(contentsOf: w), let words = Words(data) {
                let how = MLModelConfiguration(); how.computeUnits = .cpuAndNeuralEngine
                kept = (try? MLModel(contentsOf: m, configuration: how)).map { ($0, words) }
            }
            if kept != nil, !watching { watching = true; watch() }
            return kept
        }
        private func watch() {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 60) { [self] in
                lock.lock(); defer { lock.unlock() }
                if Date().timeIntervalSince(used) > 55 { kept = nil; watching = false } else { watch() }
            }
        }
    }
}
