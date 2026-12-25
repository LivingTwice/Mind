import SwiftUI

/// L'étiquette d'un objet : un bout de carton pendu à un fil, et son prix. Elle se balance quand le pointeur passe.
struct PriceTag: View {
    let card: Card
    var scale: CGFloat = 1
    @Environment(\.pointer) private var pointer
    @Environment(\.calm) private var calm
    var body: some View {
        if let price = card.facts["Prix"], !price.isEmpty {
            let was = card.facts["Avant"] ?? "", gone = card.facts["Stock"] == "Épuisé", thread = 13 * scale
            VStack(spacing: 0) {
                Rectangle().fill(Color(hex: "#8B8478")).frame(width: max(0.8, 0.9 * scale), height: thread + 7 * scale)
                VStack(spacing: 0.5 * scale) {
                    Text(price).font(.label(13.5 * scale, .bold)).monospacedDigit().foregroundStyle(gone ? Color(hex: "#9A948A") : was.isEmpty ? Color(hex: "#1F1C18") : Color(hex: "#D9481C"))
                    if gone { Text("Épuisé").font(.label(9.5 * scale, .semibold)).foregroundStyle(Color(hex: "#9A948A")) }
                    else if !was.isEmpty { Text(was).font(.label(10 * scale, .medium)).strikethrough().monospacedDigit().foregroundStyle(Color(hex: "#9A948A")) }
                }
                .lineLimit(1).fixedSize().padding(.horizontal, 11 * scale).padding(.top, 14 * scale).padding(.bottom, 7 * scale).frame(minWidth: 46 * scale)
                .background { Carton(cut: 9 * scale).fill(Color(hex: "#FDFBF6")).overlay { Carton(cut: 9 * scale).stroke(Color(hex: "#2B2419").opacity(0.09), lineWidth: 0.7) }.shadow(color: .black.opacity(0.2), radius: 5 * scale, y: 3 * scale) }
                .overlay(alignment: .top) { Circle().fill(Color(hex: "#6E675B").opacity(0.75)).frame(width: 5 * scale, height: 5 * scale).overlay { Circle().strokeBorder(Color(hex: "#D8CDB6"), lineWidth: 1.1 * scale) }.padding(.top, 5.5 * scale) }
                .offset(y: -7 * scale)
            }
            .rotationEffect(.degrees(pointer.inside && !calm ? (0.5 - pointer.at.x) * 13 - 3 : 2.2), anchor: .top)
            .animation(.interpolatingSpring(stiffness: 60, damping: 3.4), value: pointer.inside)
            .accessibilityLabel("Prix : \(price)")
        }
    }
}
/// Un rectangle de carton aux deux coins du haut coupés.
private struct Carton: Shape {
    var cut: CGFloat
    func path(in r: CGRect) -> Path {
        let q = min(cut, r.width * 0.3), s = q * 0.38
        return Path { p in
            p.move(to: CGPoint(x: r.minX + q, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX - q, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY + q))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - s)); p.addQuadCurve(to: CGPoint(x: r.maxX - s, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX + s, y: r.maxY)); p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - s), control: CGPoint(x: r.minX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.minY + q)); p.closeSubpath()
        }
    }
}

/// Un objet désiré sur son socle, éclairé par sa propre couleur, son prix pendu au bord.
struct ProductArt: View {
    let card: Card, size: CGSize
    @Environment(\.pointer) private var pointer
    @Environment(\.setting) private var setting
    var body: some View {
        let hue = Tint(card).vivid, c = max(0.01, hue.chroma), w = size.width, h = size.height, big = setting == .hero, k = big ? min(1.7, w / 330) : 1
        let free = !card.cutout.isEmpty, r: CGFloat = big ? 18 : 14
        ZStack {
            if free || card.cover.isEmpty {
                LinearGradient(colors: [hue.lit(0.965, chroma: min(1, 0.014 / c)).color, hue.lit(0.9, chroma: min(1, 0.036 / c)).color], startPoint: .top, endPoint: .bottom)
            }
            if card.cover.isEmpty { Image(systemName: Goods.gist(card.facts).isEmpty ? "bag" : "house").font(.system(size: w * 0.24, weight: .thin)).foregroundStyle(hue.lit(0.45).color) }
            else if free { stand(w, h) }
            else { Picture(file: card.cover, side: max(w, h), ground: .white).scaleEffect(pointer.inside ? 1.04 : 1) }
            Sheen()
        }
        .compositingGroup()
        .frame(width: w, height: h).clipShape(.rect(cornerRadius: r, style: .continuous))
        .overlay(alignment: .topTrailing) { if setting != .mini { PriceTag(card: card, scale: k).padding(.trailing, 15 * k) } }
        .overlay(alignment: .bottomLeading) { let g = Goods.gist(card.facts); if !g.isEmpty, setting != .mini { Chip(g).padding(10 * k) } }
        .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(.black.opacity(0.05), lineWidth: 0.7))
        .shadow(color: .black.opacity(0.08), radius: 8, y: 4)
    }
    /// L'objet détouré, à sa taille et à sa place : son ombre tombe là où il se pose.
    private func stand(_ w: CGFloat, _ h: CGFloat) -> some View {
        let a = CGFloat(Double(card.facts["pose"] ?? "") ?? 1), wide = min(w * 0.8, h * 0.73 * a), tall = wide / max(0.05, a), foot = h * 0.548 + tall / 2, up = pointer.inside
        return ZStack {
            Ellipse().fill(.black.opacity(up ? 0.12 : 0.18)).frame(width: wide * (up ? 0.74 : 0.82), height: max(6, min(wide * 0.075, 26))).blur(radius: up ? 11 : 8).position(x: w / 2, y: foot)
            Picture(file: card.cutout, side: max(wide, tall), mode: .fit).frame(width: wide, height: tall).scaleEffect(up ? 1.03 : 1, anchor: .bottom)
                .shadow(color: .black.opacity(0.14), radius: 9, y: 6).position(x: w / 2, y: foot - tall / 2 - (up ? 6 : 0))
        }
    }
}

/// L'objet en grand, et ses autres vues à portée de clic : celle que l'on touche devient sa photo.
struct ProductHero: View {
    let card: Card, size: CGSize
    @Environment(Model.self) private var model
    var body: some View {
        let views = card.gallery
        Button { if let u = URL(string: card.way), !card.way.isEmpty { NSWorkspace.shared.open(u) } } label: { Artwork(card: card, size: size).contentShape(.rect) }
            .buttonStyle(.own).tilts(4, lift: 1.006).help(card.way.isEmpty ? "" : "Ouvrir chez \(card.facts["Source"] ?? card.domain)")
            .overlay(alignment: .bottom) {
                if views.count > 1 {
                    HStack(spacing: 9) {
                        ForEach(views, id: \.self) { f in
                            Button { model.keeper.wear(card.id, f) } label: {
                                Picture(file: f, side: 48, ground: .white).frame(width: 46, height: 46).clipShape(.rect(cornerRadius: 11, style: .continuous))
                                    .overlay { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(f == card.cover ? Color.flame : Color.ink.opacity(0.1), lineWidth: f == card.cover ? 2 : 0.8) }
                                    .shadow(color: .black.opacity(0.1), radius: 4, y: 2)
                            }
                            .buttonStyle(Pop()).help(f == card.cover ? "La photo de la carte" : "Prendre cette photo")
                        }
                    }
                    .offset(y: 60)
                }
            }
    }
}

/// Le prix, la marque et le stock, en tête de la fiche.
struct PriceLine: View {
    let card: Card
    @Environment(Model.self) private var model
    var body: some View {
        let price = card.facts["Prix"] ?? "", was = card.facts["Avant"] ?? "", stock = card.facts["Stock"] ?? "", brand = card.facts["Marque"] ?? ""
        if !(price + brand + stock).isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                if !brand.isEmpty { Button(brand) { model.seekText(brand) }.buttonStyle(.word).font(.label(13, .semibold)).foregroundStyle(Color.soft).help("Tout ce qui vient de \(brand)") }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    if !price.isEmpty { Text(price).font(.voice(30, .medium)).monospacedDigit().foregroundStyle(Color.ink).textSelection(.enabled) }
                    if !was.isEmpty { Text(was).font(.voice(17)).strikethrough().monospacedDigit().foregroundStyle(Color.faint); if let cut = Self.cut(price, was) { Text(cut).font(.label(12, .bold)).foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 3).background(Color.flame, in: .capsule) } }
                }
                if !stock.isEmpty { HStack(spacing: 6) { Circle().fill(stock == "En stock" ? Color(hex: "#46A866") : stock == "Épuisé" ? Color.faint : Color.flame).frame(width: 7, height: 7); Text(stock) }.font(.label(12.5)).foregroundStyle(Color.soft) }
            }
        }
    }
    static func cut(_ now: String, _ was: String) -> String? {
        guard let a = Goods.amount(now), let b = Goods.amount(was), b > a, a > 0 else { return nil }
        let p = Int(((1 - a / b) * 100).rounded()); return p > 2 ? "−\(p) %" : nil
    }
}
