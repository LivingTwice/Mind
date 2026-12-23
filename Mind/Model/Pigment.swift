import SwiftUI

/// Couleurs en OKLab : les distances et les mélanges y correspondent à ce que voit l'œil.
struct Lab: Equatable {
    var l, a, b: Double
    var chroma: Double { (a * a + b * b).squareRoot() }
    var hue: Double { atan2(b, a) }
    func distance(_ o: Lab) -> Double { let x = l - o.l, y = a - o.a, z = b - o.b; return (x * x + y * y + z * z).squareRoot() }
    static func mix(_ x: Lab, _ y: Lab, _ t: Double) -> Lab { Lab(l: x.l + (y.l - x.l) * t, a: x.a + (y.a - x.a) * t, b: x.b + (y.b - x.b) * t) }

    init(l: Double, a: Double, b: Double) { self.l = l; self.a = a; self.b = b }
    init(l: Double, c: Double, h: Double) { self.init(l: l, a: c * cos(h), b: c * sin(h)) }
    init(r: Double, g: Double, b bl: Double) {
        func lin(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let r = lin(r), g = lin(g), bb = lin(bl)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * bb)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * bb)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * bb)
        self.init(l: 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                  a: 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                  b: 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }
    init(hex: String) {
        let v = Int(hex.drop { $0 == "#" }, radix: 16) ?? 0x888888
        self.init(r: Double((v >> 16) & 255) / 255, g: Double((v >> 8) & 255) / 255, b: Double(v & 255) / 255)
    }
    var rgb: (Double, Double, Double) {
        let x = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3)
        let y = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3)
        let z = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
        func enc(_ c: Double) -> Double { let c = min(1, max(0, c)); return c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055 }
        return (enc(4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z),
                enc(-1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z),
                enc(-0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z))
    }
    var hex: String { let c = rgb; return String(format: "#%02X%02X%02X", Int((c.0 * 255).rounded()), Int((c.1 * 255).rounded()), Int((c.2 * 255).rounded())) }
    var color: Color { let c = rgb; return Color(.sRGB, red: c.0, green: c.1, blue: c.2) }
    func lit(_ value: Double, chroma factor: Double = 1) -> Lab { Lab(l: value, a: a * factor, b: b * factor) }
}

extension Color {
    init(hex: String) { self = Lab(hex: hex).color }
}

enum Pigment {
    static let names: [(name: String, words: [String], hex: String)] = [
        ("Rouge", ["rouge", "red", "carmin", "vermillon"], "#D8342B"), ("Orange", ["orange"], "#F08030"),
        ("Jaune", ["jaune", "yellow", "or", "dore"], "#EBC63A"), ("Vert", ["vert", "verte", "green", "olive", "kaki"], "#46925A"),
        ("Turquoise", ["turquoise", "teal", "cyan"], "#38AEB0"), ("Bleu", ["bleu", "bleue", "blue", "marine"], "#2F6BC6"),
        ("Violet", ["violet", "violette", "purple", "mauve", "lilas"], "#8A5AC0"), ("Rose", ["rose", "pink", "fuchsia"], "#EB82AE"),
        ("Brun", ["brun", "marron", "brown", "terre"], "#7E5236"), ("Beige", ["beige", "creme", "sable"], "#E3D3B8"),
        ("Noir", ["noir", "noire", "black", "sombre"], "#17181B"), ("Gris", ["gris", "grise", "grey", "gray"], "#86888C"),
        ("Blanc", ["blanc", "blanche", "white", "clair"], "#F6F6F4")
    ]
    private static let labs = names.map { ($0.name, Lab(hex: $0.hex)) }
    static func name(_ hex: String) -> String {
        let c = Lab(hex: hex)
        // Les teintes peu saturées se lisent d'abord comme des neutres.
        let pool = c.chroma < 0.03 ? labs.filter { ["Noir", "Gris", "Blanc", "Beige"].contains($0.0) } : labs
        return pool.min { c.distance($0.1) < c.distance($1.1) }?.0 ?? ""
    }
    /// « Image bleue » : la première couleur franche, nommée par sa teinte et accordée au féminin.
    static func shade(_ colors: [String]) -> String {
        guard let first = colors.first else { return "" }
        let c = colors.prefix(5).map(Lab.init(hex:)).first { $0.chroma >= 0.04 } ?? Lab(hex: first), warm = (0.6...1.95).contains(c.hue)
        if c.chroma < 0.04 { return c.l < 0.32 ? "noire" : c.l > 0.9 ? "blanche" : "grise" }
        if warm, c.l < 0.5 { return "brune" }
        if warm, c.chroma < 0.07, c.l > 0.75 { return "beige" }
        let hue = labs.prefix(8).min { abs(remainder($0.1.hue - c.hue, 2 * .pi)) < abs(remainder($1.1.hue - c.hue, 2 * .pi)) }?.0 ?? ""
        return hue == "Rose" && c.l < 0.5 ? "rouge" : ["Vert": "verte", "Bleu": "bleue", "Violet": "violette"][hue] ?? hue.lowercased()
    }
    static func named(_ word: String) -> (name: String, hex: String)? {
        names.first { $0.words.contains(word) }.map { ($0.name, $0.hex) }
    }
    /// Vrai accord avec une couleur cherchée, ou rien ; plus c'est petit, plus c'est elle. Noir, blanc, gris et beige se lisent sur ce qui domine :
    /// l'encre d'un titre ne rend pas noire une page blanche. Une teinte franche compte même en accent, si c'est bien la même teinte.
    static func match(_ colors: [String], _ hex: String, all: Bool = false) -> Double? {
        let t = Lab(hex: hex), warm = (-0.4...1.95).contains(t.hue), green = (2.2...3).contains(t.hue)
        return colors.enumerated().compactMap { i, c -> Double? in
            let x = Lab(hex: c), dl = abs(x.l - t.l), late = all ? 0 : Double(i) * 0.03
            if t.chroma < 0.05 {
                let d = (dl * dl + 6.25 * ((x.a - t.a) * (x.a - t.a) + (x.b - t.b) * (x.b - t.b))).squareRoot()
                return (all || i < 2) && d < 0.085 ? d + late : nil
            }
            let turn = abs(remainder(x.hue - t.hue, 2 * .pi))
            guard x.chroma > max(all || i < 2 ? 0.04 : 0.07, 0.35 * t.chroma), turn < (green ? 0.62 : 0.38), dl < (warm ? 0.17 : 0.33), !warm || abs(x.chroma - t.chroma) < 0.095, all || i < 3 || t.chroma > 0.09 else { return nil }
            return turn * 0.2 + dl * 0.3 + late
        }.min()
    }
    static func close(_ colors: [String], to hex: String) -> Double {
        let t = Lab(hex: hex)
        // Une teinte présente en tête de palette compte davantage.
        return colors.enumerated().map { i, c in
            let x = Lab(hex: c)
            var d = x.distance(t)
            if t.chroma > 0.05 && x.chroma < 0.035 { d += 0.2 }
            return d + Double(i) * 0.012
        }.min() ?? 1
    }
}

/// Trio de couleurs dérivé d'une carte, utilisé pour les fonds et les couvertures dessinées.
struct Tint: Equatable {
    var colors: [Lab]
    init(_ card: Card) {
        let own = card.colors.map(Lab.init(hex:))
        if own.count >= 2 { colors = own; return }
        colors = Tint.house[Int(card.seed % UInt64(Tint.house.count))].map(Lab.init(hex:))
        if let one = own.first { colors.insert(one, at: 0) }
    }
    static let house: [[String]] = [
        ["#F2643A", "#F7C9A8", "#2C2A3A", "#F3E9DC"], ["#2B4C7E", "#A9C6E8", "#F1E6D2", "#E2725B"],
        ["#1F4D3F", "#B9D3B0", "#F4EFE1", "#E9A23B"], ["#5B3A8E", "#D5C2F0", "#F6E9F2", "#F08A5D"],
        ["#B3263A", "#F4B8B0", "#FBF1E7", "#23304A"], ["#0F6E84", "#A5DDE0", "#F5F1E4", "#F26B4E"],
        ["#C98A1B", "#F6DD9A", "#FFF8E8", "#3A3226"], ["#33384F", "#AEB6D0", "#EEF0F6", "#E4577A"]
    ]
    /// La couleur la plus vive, pour les accents.
    var vivid: Lab { colors.prefix(6).max { $0.chroma < $1.chroma } ?? colors[0] }
    var deep: Lab { colors.min { $0.l < $1.l } ?? colors[0] }
    var pale: Lab { colors.max { $0.l < $1.l } ?? colors[0] }
}
