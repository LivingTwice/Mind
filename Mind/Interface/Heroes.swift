import SwiftUI
import MapKit

struct QuoteHero: View {
    let card: Card
    @Environment(Model.self) private var model
    @State private var text = ""
    @State private var who = ""
    static func size(_ s: String) -> CGFloat { s.count < 70 ? 44 : s.count < 170 ? 34 : s.count < 340 ? 27 : 21 }
    static func height(_ s: String, _ w: CGFloat) -> CGFloat {
        let p = NSMutableParagraphStyle(); p.lineSpacing = 8
        return max(280, (s as NSString).boundingRect(with: CGSize(width: w - 128, height: 9000), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: NoteFace.serif.ns(size(s)), .paragraphStyle: p]).height + 236)
    }
    static func ground(_ card: Card) -> Color {
        let hue = card.colors.isEmpty ? Lab(hex: Tint.house[Int(card.seed % 8)][0]) : Tint(card).vivid
        return Color.pair(hue.lit(0.945, chroma: min(1, 0.032 / max(0.01, hue.chroma))).hex, hue.lit(0.27, chroma: min(1, 0.04 / max(0.01, hue.chroma))).hex)
    }
    var body: some View {
        let hue = card.colors.isEmpty ? Lab(hex: Tint.house[Int(card.seed % 8)][0]) : Tint(card).vivid
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if card.kind == .highlight { Capsule().fill(hue.lit(0.65).color).frame(width: 46, height: 7).padding(.bottom, 34) }
                else { Text("“").font(.voice(150, .bold)).foregroundStyle(hue.lit(0.64).color).frame(height: 74, alignment: .top).offset(x: -8, y: -22) }
                TextField("La phrase à retenir", text: $text, axis: .vertical).textFieldStyle(.plain).font(.voice(Self.size(text))).lineSpacing(8).foregroundStyle(Color.ink)
                HStack(spacing: 10) {
                    Rectangle().fill(hue.lit(0.6).color).frame(width: 26, height: 2)
                    TextField("Qui l’a dit ?", text: $who).textFieldStyle(.plain).font(.voice(18)).italic().foregroundStyle(Color.soft)
                }
                .padding(.top, 34)
            }
            .padding(64)
        }
        .scrollIndicators(.never)
        .onAppear { text = card.text; who = card.author }
        .onChange(of: card.author) { _, a in if who.isEmpty { who = a } }
        .onChange(of: text) { _, v in model.store.update(card.id) { $0.text = v } }
        .onChange(of: who) { _, v in model.store.update(card.id) { $0.author = v } }
    }
}

struct PostHero: View {
    let card: Card
    var body: some View {
        let t = Tint(card)
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 14) {
                    Circle().fill(LinearGradient(colors: [t.vivid.color, t.colors[1].color], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 48, height: 48).overlay(Text(String(card.author.first ?? "@")).font(.label(20, .bold)).foregroundStyle(.white))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(card.author.isEmpty ? card.domain : card.author).font(.label(16, .semibold)).foregroundStyle(Color.ink)
                        Text(card.facts["Compte"] ?? card.domain).font(.label(13)).foregroundStyle(Color.soft)
                    }
                }
                Text(card.text.isEmpty ? card.name : card.text).font(.system(size: 21)).lineSpacing(6).foregroundStyle(Color.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                if !card.cover.isEmpty { Picture(file: card.cover, side: 700).aspectRatio(max(0.7, card.aspect), contentMode: .fit).clipShape(.rect(cornerRadius: 14, style: .continuous)) }
            }
            .padding(44)
        }
        .scrollIndicators(.never)
    }
}

struct RepoHero: View {
    let card: Card
    var body: some View {
        let tone = Lab(hex: RepoArt.tongues[card.facts["Langage"] ?? ""] ?? Tint.house[Int(card.seed % 8)][0])
        VStack(alignment: .leading, spacing: 12) {
            Canvas { g, s in
                var dice = Dice(card.seed); let cell = s.width / 34, wave = dice.range(0...6)
                for i in 0..<34 { for j in 0..<7 {
                    let v = max(0, sin(Double(i) * 0.42 + wave) * 0.5 + dice.unit() * 0.75 - 0.15)
                    g.fill(Path(roundedRect: CGRect(x: Double(i) * cell + 1.6, y: Double(j) * cell + 1.6, width: cell - 3.2, height: cell - 3.2), cornerRadius: 2.4), with: .color(v < 0.12 ? .white.opacity(0.045) : tone.lit(0.5 + v * 0.3).color.opacity(min(1, 0.25 + v))))
                } }
            }
            .aspectRatio(34 / 7, contentMode: .fit)
            Spacer()
            Text(card.author).font(.system(size: 14, design: .monospaced)).foregroundStyle(.white.opacity(0.5))
            Text(card.name).font(.system(size: 34, weight: .semibold, design: .monospaced)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5)
            Text(card.text).font(.system(size: 17)).lineSpacing(4).foregroundStyle(.white.opacity(0.72)).textSelection(.enabled).lineLimit(5)
            HStack(spacing: 22) {
                if let l = card.facts["Langage"] { HStack(spacing: 7) { Circle().fill(tone.color).frame(width: 10, height: 10); Text(l) } }
                if let s = card.facts["Étoiles"] { Label(s, systemImage: "star") }
                if let s = card.facts["Forks"] { Label(s, systemImage: "arrow.triangle.branch") }
                if let s = card.facts["Licence"] { Text(s) }
            }
            .font(.label(14)).foregroundStyle(.white.opacity(0.7)).padding(.top, 6)
        }
        .padding(38)
    }
}

/// Une recette que l'on suit : ingrédients à cocher, étapes à valider.
struct RecipeHero: View {
    let card: Card
    @State private var got: Set<Int> = []
    @State private var step = 0
    @State private var portions = 1.0
    var body: some View {
        let items = card.lists["ingredients"] ?? [], steps = card.lists["steps"] ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .bottomLeading) {
                    if card.cover.isEmpty { MotifArt(motif: .food, seed: card.seed, colors: Tint.house[Int(card.seed % 8)].map { Color(hex: $0) }) } else { Picture(file: card.cover, side: 900) }
                    LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 12) {
                        Text(card.name).font(.voice(36, .medium)).foregroundStyle(.white)
                        HStack(spacing: 8) { if let t = card.facts["Temps"] { Chip(t, "clock") }; if let p = card.facts["Pour"] { Chip(p, "person.2") } }
                    }
                    .padding(36)
                }
                .frame(height: 300).clipped()
                HStack(alignment: .top, spacing: 38) {
                    if !items.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack { Text("Ingrédients").font(.voice(20)).italic(); Spacer(); Picker("", selection: $portions) { Text("½").tag(0.5); Text("1×").tag(1.0); Text("2×").tag(2.0) }.pickerStyle(.segmented).labelsHidden().fixedSize().controlSize(.small) }
                            ForEach(Array(items.enumerated()), id: \.offset) { i, s in
                                HStack(alignment: .firstTextBaseline, spacing: 11) {
                                    Check(done: got.contains(i), size: 17).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3.5 }
                                    Text(Self.scaled(s, portions)).font(.system(size: 14.5)).strikethrough(got.contains(i)).foregroundStyle(got.contains(i) ? Color.faint : Color.ink).contentTransition(.numericText())
                                }
                                .contentShape(.rect).onTapGesture { withAnimation(.settle) { got.formSymmetricDifference([i]) } }.hand()
                            }
                        }
                        .frame(width: 262)
                    }
                    if !steps.isEmpty {
                        VStack(alignment: .leading, spacing: 20) {
                            Text("Préparation").font(.voice(20)).italic()
                            ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                                HStack(alignment: .firstTextBaseline, spacing: 16) {
                                    Text("\(i + 1)").font(.voice(24, .medium)).foregroundStyle(i == step ? Color.flame : Color.faint).frame(width: 26, alignment: .trailing)
                                    Text(s).font(.voice(16.5)).lineSpacing(5).foregroundStyle(i < step ? Color.faint : Color.ink).fixedSize(horizontal: false, vertical: true)
                                }
                                .contentShape(.rect).onTapGesture { withAnimation(.settle) { step = i == step ? i + 1 : i } }.hand()
                            }
                        }
                    }
                    if items.isEmpty && steps.isEmpty { Text(card.text).font(.voice(17)).lineSpacing(6).textSelection(.enabled) }
                }
                .foregroundStyle(Color.ink).padding(36)
            }
        }
        .scrollIndicators(.never)
    }
    /// Multiplie la quantité placée en tête de l'ingrédient.
    static func scaled(_ s: String, _ k: Double) -> String {
        guard k != 1, let m = s.matches("^(\\d+(?:[.,]\\d+)?)(.*)$").first, let n = Double(m[1].replacingOccurrences(of: ",", with: ".")) else { return s }
        return (n * k).formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "fr_FR"))) + m[2]
    }
}

struct PlaceHero: View {
    let card: Card, size: CGSize
    var body: some View {
        if let a = card.facts["lat"].flatMap(Double.init), let b = card.facts["lon"].flatMap(Double.init) {
            let spot = CLLocationCoordinate2D(latitude: a, longitude: b)
            Map(initialPosition: .camera(MapCamera(centerCoordinate: spot, distance: 1800, heading: 0, pitch: 48))) { Marker(card.name, coordinate: spot).tint(Color.flame) }
                .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .including([.cafe, .restaurant, .museum, .park, .bakery, .publicTransport])))
                .frame(width: size.width, height: size.height).clipShape(.rect(cornerRadius: 18, style: .continuous)).floating(1.6)
        } else { Artwork(card: card, size: size) }
    }
}

struct AudioHero: View {
    let card: Card
    @Environment(Model.self) private var model
    @State private var box = Jukebox.shared
    var body: some View {
        let hue = Tint(card).vivid, mine = box.owner == card.id
        VStack(alignment: .leading, spacing: 26) {
            HStack(spacing: 18) {
                Button { box.toggle(card) } label: { Image(systemName: mine && box.playing ? "pause.fill" : "play.fill").font(.system(size: 22)).contentTransition(.symbolEffect(.replace)).foregroundStyle(hue.lit(0.3).color).frame(width: 58, height: 58).background(.white, in: .circle) }.buttonStyle(Pop())
                VStack(alignment: .leading, spacing: 4) {
                    Text(card.name).font(.voice(24, .medium)).foregroundStyle(.white).lineLimit(1)
                    Text(card.author.isEmpty ? "Enregistrement" : card.author).font(.label(13)).foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                Text(mine ? Catalog.clock(box.time) : card.facts["Durée"] ?? "").font(.label(14)).monospacedDigit().foregroundStyle(.white.opacity(0.7))
            }
            GeometryReader { g in
                WaveBars(levels: WaveBars.levels(card, 88), color: hue.lit(0.84).color, progress: mine ? max(0.001, box.progress) : 0, dance: mine && box.playing)
                    .contentShape(.rect).gesture(DragGesture(minimumDistance: 0).onChanged { v in if !mine { box.toggle(card) }; box.seek(v.location.x / g.size.width) })
            }
        }
        .padding(40)
    }
}

struct NoteHero: View {
    let card: Card
    @Environment(Model.self) private var model
    var body: some View {
        NoteEditor(id: card.id, code: card.kind == .code)
            .overlay(alignment: .topTrailing) {
                if card.kind == .note { HStack(spacing: 8) { TurnButton(id: card.id, look: .dot); GlassDot("arrow.up.left.and.arrow.down.right", "Mode concentration  ⇧⌘F", size: 30) { let id = card.id; model.close(); model.focus = id } }.padding(14) }
            }
    }
}
