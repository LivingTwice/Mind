import SwiftUI

/// Une couverture composée : un gabarit, une palette, un dessin ou une image à soi, un caractère.
struct BookFace: View {
    var title: String, subtitle: String, author: String, publisher: String, face: Manuscript.Face, size: CGSize, image: NSImage?
    static let layouts = ["Pleine page", "Blanche", "Bandeau", "Médaillon", "Grand titre", "Fenêtre", "Moitié", "Filet"]
    static let types: [(name: String, title: String, small: String)] = [("Baskerville", "Baskerville-SemiBold", "Baskerville"), ("Futura", "Futura-Medium", "Futura-Medium"), ("Didot", "Didot-Bold", "Didot"), ("Gill Sans", "GillSans-SemiBold", "GillSans"), ("Hoefler", "HoeflerText-Regular", "HoeflerText-Italic"), ("Avenir", "AvenirNext-Heavy", "AvenirNext-DemiBold")]

    var body: some View {
        let t = Tint.house[face.palette % Tint.house.count].map(Lab.init(hex:)), c = t.map(\.color), w = size.width, h = size.height, k = Self.types[face.type % Self.types.count]
        let ink = t[0].lit(0.24, chroma: 0.8).color, paper = (t.max { $0.l < $1.l } ?? t[2]).color, name = title.clean.isEmpty ? "Sans titre" : title.clean
        // Un long titre se fait plus petit avant de se couper.
        let longest = CGFloat(name.split { $0 == " " || $0 == "-" }.map(\.count).max() ?? 6), fit = min(1.0, 7.5 / max(7.5, longest)) * (name.count > 46 ? 0.72 : name.count > 26 ? 0.86 : 1)
        ZStack {
            switch face.layout % Self.layouts.count {
            case 1:
                Color(hex: "#F6EFDF")
                Rectangle().strokeBorder(ink, lineWidth: w * 0.006).padding(w * 0.055); Rectangle().strokeBorder(c[0], lineWidth: w * 0.004).padding(w * 0.078); Rectangle().strokeBorder(c[0], lineWidth: w * 0.004).padding(w * 0.092)
                VStack(spacing: h * 0.022) {
                    small(author.uppercased(), k.small, w * 0.05, ink).tracking(w * 0.006)
                    big(name, k.title, w * 0.125 * fit, t[0].lit(min(0.46, t[0].l)).color).multilineTextAlignment(.center)
                    small(subtitle, k.small, w * 0.045, ink).italic(); Spacer(); small(publisher.uppercased(), k.small, w * 0.032, ink).tracking(w * 0.004)
                }.padding(.vertical, h * 0.12).padding(.horizontal, w * 0.14)
            case 2:
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: h * 0.012) { big(name, k.title, w * 0.115 * fit, ink); small(subtitle, k.small, w * 0.046, ink.opacity(0.8)); small(author, k.small, w * 0.056, ink) }.padding(w * 0.09).frame(width: w, height: h * 0.4, alignment: .bottomLeading).background(paper)
                    art(c, w, h * 0.6)
                }
            case 3:
                t[0].lit(min(t[0].l, 0.4)).color
                art([c[3], c[1], c[2], c[0]], w * 0.64, w * 0.64).clipShape(Circle())
                VStack(spacing: h * 0.012) { big(name, k.title, w * 0.092 * fit, paper).multilineTextAlignment(.center); small(subtitle, k.small, w * 0.042, paper.opacity(0.85)); Spacer(); small(author, k.small, w * 0.054, paper) }.padding(.vertical, h * 0.08).padding(.horizontal, w * 0.1)
            case 4:
                t[0].color; let on = t[0].l > 0.68 ? t[0].lit(0.2).color : paper
                VStack(alignment: .leading, spacing: h * 0.02) { small(author, k.small, w * 0.058, on); Spacer(); big(name, k.title, w * 0.19 * fit, on).lineSpacing(-w * 0.03); small(subtitle, k.small, w * 0.05, on.opacity(0.85)); Rectangle().fill(t[1].color).frame(width: w * 0.2, height: h * 0.01).padding(.top, h * 0.015) }.padding(w * 0.1).frame(maxWidth: .infinity, alignment: .leading)
            case 5:
                paper
                VStack(spacing: h * 0.022) {
                    big(name, k.title, w * 0.1 * fit, ink).multilineTextAlignment(.center); small(subtitle, k.small, w * 0.042, ink.opacity(0.8))
                    art(c, w * 0.7, h * 0.46).overlay(Rectangle().strokeBorder(ink, lineWidth: w * 0.004)); Spacer(minLength: 0); small(author, k.small, w * 0.055, ink)
                }.padding(.top, h * 0.09).padding(.bottom, h * 0.07).padding(.horizontal, w * 0.1)
            case 6:
                VStack(spacing: 0) {
                    art(c, w, h * 0.5)
                    ZStack { t[0].lit(min(t[0].l, 0.36)).color; VStack(alignment: .leading, spacing: h * 0.014) { big(name, k.title, w * 0.12 * fit, paper); small(subtitle, k.small, w * 0.046, paper.opacity(0.85)); Spacer(minLength: 0); small(author, k.small, w * 0.056, paper) }.padding(w * 0.09).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }.frame(height: h * 0.5)
                }
            case 7:
                paper
                RoundedRectangle(cornerRadius: w * 0.02).strokeBorder(ink.opacity(0.8), lineWidth: w * 0.003).padding(w * 0.07)
                VStack(spacing: h * 0.02) { Spacer(); big(name, k.title, w * 0.09 * fit, ink).multilineTextAlignment(.center); Rectangle().fill(c[0]).frame(width: w * 0.1, height: w * 0.006); small(author, k.small, w * 0.048, ink); Spacer(); Spacer(); art(c, w * 0.16, w * 0.16).clipShape(Circle()) }.padding(.vertical, h * 0.13).padding(.horizontal, w * 0.16)
            default:
                art(c, w, h)
                let motif = Motif.allCases[face.motif % Motif.allCases.count], pale: Set<Motif> = [.sea, .mountain, .city, .forest, .food], on = image != nil ? Color.white : pale.contains(motif) ? ink : t[0].l > 0.72 ? t[0].lit(0.22).color : paper
                if image != nil { LinearGradient(stops: [.init(color: .black.opacity(0.5), location: 0), .init(color: .black.opacity(0.06), location: 0.45), .init(color: .black.opacity(0.5), location: 1)], startPoint: .top, endPoint: .bottom) }
                VStack(alignment: .leading, spacing: h * 0.014) { big(name, k.title, w * 0.14 * fit, on).lineSpacing(-w * 0.015); small(subtitle, k.small, w * 0.05, on.opacity(0.9)); Spacer(); small(author, k.small, w * 0.06, image != nil ? .white : on).padding(.horizontal, image == nil ? w * 0.03 : 0).padding(.vertical, image == nil ? w * 0.014 : 0).background(image != nil || author.isEmpty ? .clear : (on == ink ? paper : ink.opacity(0.9))) }.padding(w * 0.1).frame(maxWidth: .infinity, alignment: .leading)
            }
            Grain().opacity(0.6)
        }
        .frame(width: w, height: h).clipped()
    }
    @ViewBuilder private func art(_ c: [Color], _ w: CGFloat, _ h: CGFloat) -> some View {
        if let image { Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill).frame(width: w, height: h).clipped() }
        else { MotifArt(motif: Motif.allCases[face.motif % Motif.allCases.count], seed: UInt64(truncatingIfNeeded: face.seed) &* 7919 &+ 17, colors: c).frame(width: w, height: h) }
    }
    private func big(_ s: String, _ f: String, _ n: CGFloat, _ c: Color) -> some View { Text(s).font(.custom(f, size: n)).foregroundStyle(c).lineLimit(5).minimumScaleFactor(0.4).fixedSize(horizontal: false, vertical: false) }
    private func small(_ s: String, _ f: String, _ n: CGFloat, _ c: Color) -> some View { Text(s).font(.custom(f, size: n)).foregroundStyle(c).lineLimit(2).minimumScaleFactor(0.5) }
}
