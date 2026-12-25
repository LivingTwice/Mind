import SwiftUI

/// Les cartes de la visite. Elles ne sont dans aucune bibliothèque : la visite marche aussi quand les exemples sont partis.
@MainActor private enum Props {
    static let all: [String: Card] = {
        var out: [String: Card] = [:]
        func add(_ id: String, _ k: Kind, _ title: String = "", _ set: (inout Card) -> Void = { _ in }) {
            var c = Card(k, title); c.id = "visite-" + id; c.phase = .ready; set(&c)
            if !c.cover.isEmpty { c.cover = "sample:Samples/" + c.cover; c.aspect = Eye.aspect(Store.locate(c.cover, URL(fileURLWithPath: "/"))) }
            out[id] = c
        }
        add("disque", .album, "Moon Safari") { $0.author = "Air"; $0.colors = ["#F6EFE2", "#E4572E", "#1F3A5F", "#F3B63F"] }
        add("piano", .album, "Gymnopédies") { $0.author = "Erik Satie"; $0.colors = ["#1F4D3F", "#B9D3B0", "#F4EFE1", "#E9A23B"] }
        add("suite", .album, "Clair de lune") { $0.author = "Claude Debussy"; $0.colors = ["#22314F", "#8CA6D9", "#F1EBDD", "#D9B65C"] }
        add("cassette", .playlist, "Dimanche lent") { $0.author = "Moi"; $0.colors = ["#E2725B", "#F1E6D2", "#2B4C7E", "#E9A23B"] }
        add("prince", .book, "Le Petit Prince") { $0.author = "Antoine de Saint-Exupéry"; $0.colors = ["#23315C", "#F2C14E", "#F3EEDF", "#8E7CC3"]; $0.facts = ["Année": "1943", "Genre": "Conte", "Pages": "96", "Langue": "Français"] }
        add("fleurs", .book, "Les Fleurs du mal") { $0.author = "Charles Baudelaire"; $0.colors = ["#5B1F3A", "#D98BA5", "#F2E3D5", "#22314F"]; $0.facts = ["Année": "1857"] }
        add("film", .film, "Perfect Days") { $0.author = "Wim Wenders"; $0.colors = ["#24452F", "#C9A24B", "#EFE6D2", "#1D2B45"]; $0.facts = ["Année": "2023"] }
        add("aube", .quote) { $0.text = "J’ai embrassé l’aube d’été."; $0.author = "Arthur Rimbaud"; $0.colors = ["#E9A23B", "#F6DD9A", "#C96E3B"] }
        add("palette", .palette, "Dunes") { $0.colors = ["#203C38", "#78998E", "#E7D7B5", "#F69B61", "#E95935"] }
        add("idee", .note) { $0.text = "Repeindre le mur en vert"; $0.tags = ["maison"] }
        add("lac", .note) { $0.text = "# Dimanche au lac\n\nPartir avant huit heures, sans rien prévoir d’autre.\n\n- [x] Charger l’appareil photo\n- [ ] Pain, fromage, abricots" }
        add("ouvrage", .manuscript, "Dimanche au lac") { $0.author = "Toi"; $0.colors = ["#2B5D73", "#E8D9B5", "#F0A35E", "#17323F"] }
        add("extrait", .highlight, "L’art de faire moins") { $0.text = "Ce que l’on retire donne du poids à ce qui reste."; $0.colors = ["#7A8F6B", "#DDE3CF"] }
        add("article", .article, "L’art de faire moins") { $0.author = "Carnet d’atelier"; $0.facts = ["Source": "Carnet d’atelier", "Lecture": "2 min"]; $0.cover = Samples.pick("photo-1494438639946") }
        for (id, name, file) in [("lampe", "Lampe", "1494438639946"), ("sommets", "Montagne", "1464822759023"), ("vagues", "Vagues", "1518837695005"), ("plage", "Plage", "1507525428034"), ("route", "Route", "1500530855697"), ("fougeres", "Fougères", "1497250681960"), ("facade", "Architecture", "1487958449943")] {
            add(id, .image, name) { $0.cover = Samples.pick("photo-" + file) }
        }
        return out
    }()
    static func card(_ id: String) -> Card { all[id] ?? Card(.note) }
}

/// Une carte de la visite, réduite à la place qu'on lui donne.
private struct Prop: View {
    let id: String, w: CGFloat, h: CGFloat
    init(_ id: String, _ w: CGFloat, _ h: CGFloat? = nil) { self.id = id; self.w = w; self.h = h ?? w }
    var body: some View { MiniTile(card: Props.card(id), box: CGSize(width: w, height: h)) }
}

/// Une petite scène : ses temps s'enchaînent, puis elle recommence, ou laisse la place. Sans animations, seul le dernier temps se montre.
private struct Acts<Scene: View>: View {
    let times: [Double], done: () -> Void
    @ViewBuilder let scene: (Int) -> Scene
    @State private var act = 0
    @Environment(\.calm) private var calm
    @Environment(Model.self) private var model
    var body: some View {
        scene(act).task {
            if calm { act = times.count - 1; return }
            while !Task.isCancelled {
                for i in times.indices {
                    // Fenêtre cachée ou recouverte : personne ne regarde, rien ne bouge.
                    while !model.watched, !Task.isCancelled { try? await Task.sleep(for: .seconds(1)) }
                    withAnimation(.glide) { act = i }
                    try? await Task.sleep(for: .seconds(times[i])); if Task.isCancelled { return }
                }
                done()
            }
        }
    }
}

/// Un texte qui s'écrit, comme si quelqu'un le tapait.
private struct Typed: View {
    let text: String
    @State private var n = 0
    @Environment(\.calm) private var calm
    var body: some View {
        Text(String(text.prefix(calm ? text.count : n))).task(id: text) {
            n = 0; while n < text.count, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(36)); n += 1 }
        }
    }
}

/// Le petit mot de Mind quand quelque chose est gardé.
private struct Murmur: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        HStack(spacing: 10) { Mark(size: 17); Text(text).font(.voice(15)).italic().foregroundStyle(Color.ink).fixedSize() }
            .padding(.horizontal, 17).padding(.vertical, 10).background(Color.raised, in: .capsule).shadow(color: .black.opacity(0.16), radius: 14, y: 6)
    }
}
private struct Cursor: View {
    var body: some View { Image(systemName: "cursorarrow").font(.system(size: 25, weight: .medium)).foregroundStyle(.black).background { Image(systemName: "cursorarrow").font(.system(size: 25, weight: .black)).foregroundStyle(.white) }.shadow(color: .black.opacity(0.3), radius: 3, y: 2) }
}
/// Les touches du clavier, enfoncées ensemble.
private struct Caps: View {
    let keys: String, down: Bool
    var body: some View {
        HStack(spacing: 7) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, k in
                Text(String(k)).font(.label(19, .semibold)).foregroundStyle(down ? .white : Color.ink).frame(width: 44, height: 44)
                    .background(down ? Color.flame : Color.raised, in: .rect(cornerRadius: 11, style: .continuous))
                    .shadow(color: .black.opacity(down ? 0.1 : 0.2), radius: down ? 2 : 6, y: down ? 1 : 4).offset(y: down ? 3 : 0)
            }
        }
    }
}

/// La scène d'une étape. Tout y est posé sur une feuille de 600 points, puis réduit à la place disponible.
struct TourScene: View {
    let stop: Stop, pick: Int, done: () -> Void
    static let side: CGFloat = 600
    var body: some View {
        GeometryReader { g in
            ZStack { scene }.frame(width: Self.side, height: Self.side).scaleEffect(min(1.06, g.size.width / Self.side, g.size.height / Self.side)).frame(width: g.size.width, height: g.size.height)
        }
        .allowsHitTesting(false)
    }
    @ViewBuilder private var scene: some View {
        switch stop {
        case .hello: Gathering()
        case .keep: Acts(times: [0.8, 1.3, 1.9, 2.5], done: done) { Keeping(way: pick, act: $0) }
        case .know: Acts(times: [1.3, 1.3, 0.8, 3.4], done: done) { Knowing(way: pick, act: $0) }
        case .find: Acts(times: [0.7, 0.8, 2.9], done: done) { Finding(word: Stop.find.choices[min(pick, 3)].cap, act: $0) }
        case .back:
            switch pick {
            case 0: Acts(times: [1.4, 1.3, 1.1, 2.4], done: done) { Gathered(act: $0) }
            case 1: Acts(times: [1.6, 1.8, 2.2], done: done) { Strolling(act: $0) }
            default: Acts(times: [1.1, 3.6], done: done) { Kindred(act: $0) }
            }
        case .use:
            switch pick {
            case 0: Acts(times: [0.9, 1.3, 2.6], done: done) { Reading(act: $0) }
            case 1: Acts(times: [0.9, 4.2], done: done) { Listening(act: $0) }
            default: Acts(times: [2.4, 2.6], done: done) { Writing(act: $0) }
            }
        case .yours: EmptyView()
        }
    }
}

// MARK: Bienvenue

/// Les cartes sortent du signe de Mind et prennent place autour de lui.
private struct Gathering: View {
    @State private var out = false
    @Environment(\.calm) private var calm
    private let places: [(id: String, w: CGFloat, h: CGFloat, x: CGFloat, y: CGFloat, turn: Double)] = [
        ("sommets", 214, 150, 330, 98, 2.5), ("disque", 150, 162, 122, 136, -7), ("prince", 124, 186, 505, 176, 6), ("aube", 158, 170, 106, 330, 4),
        ("palette", 158, 120, 500, 356, -5), ("film", 122, 182, 190, 494, -4), ("lac", 168, 180, 352, 500, 3), ("cassette", 146, 96, 508, 502, 7)]
    var body: some View {
        ZStack {
            ForEach(Array(places.enumerated()), id: \.element.id) { i, p in
                Prop(p.id, p.w, p.h).rotationEffect(.degrees(out ? p.turn : 0)).scaleEffect(out ? 1 : 0.16).opacity(out ? 1 : 0)
                    .position(x: out ? p.x : 304, y: out ? p.y : 296)
                    .animation(calm ? nil : .spring(duration: 0.95, bounce: 0.2).delay(0.2 + Double(i) * 0.075), value: out)
            }
            Mark(size: 118, spin: out && !calm ? 180 : 0).animation(.spring(duration: 1.5, bounce: 0.25), value: out).position(x: 304, y: 296)
        }
        .onAppear { out = true }
    }
}

// MARK: Garder

/// Un bureau quelconque, une page ouverte, et le geste qui en retient quelque chose.
private struct Keeping: View {
    let way: Int, act: Int
    private var kept: Bool { act == 3 }
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.paper.opacity(0.5)).overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 1)).frame(width: 540, height: 430).position(x: 300, y: 265)
            page.position(x: 300, y: 292)
            tool
            Group {
                if way == 0 { Caps(keys: "⌃⌥M", down: act == 1) } else if way == 2 { Caps(keys: "⌃⌥G", down: act == 2) } else if way == 3 { Caps(keys: "⌃⌥S", down: act == 1) }
            }
            .position(x: 140, y: 518)
            Murmur(Keeper.done).scaleEffect(kept ? 1 : 0.85).opacity(kept ? 1 : 0).position(x: 300, y: kept ? 88 : 66)
            Prop(["idee", "lampe", "extrait", "lampe", "article"][way], 176, 176).rotationEffect(.degrees(kept ? 4 : -6)).scaleEffect(kept ? 1 : 0.3).opacity(kept ? 1 : 0).position(x: 462, y: kept ? 470 : 400)
        }
    }
    private var page: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                ForEach(0..<3, id: \.self) { _ in Circle().fill(Color.line).frame(width: 9, height: 9) }
                Text("carnet-atelier.fr").font(.label(11)).foregroundStyle(Color.soft).frame(maxWidth: .infinity).padding(.vertical, 5).background(Color.wash, in: .capsule).padding(.horizontal, 26)
                Mark(size: 17).padding(5).background { if way == 4 { Circle().fill(Color.flame.opacity(act == 2 ? 0.3 : act == 1 ? 0.12 : 0)) } }.scaleEffect(way == 4 && act == 2 ? 1.25 : 1).opacity(way == 4 ? 1 : 0)
            }
            .padding(.horizontal, 13).frame(height: 40)
            Rectangle().fill(Color.line).frame(height: 0.7)
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 9) {
                    Text("L’art de faire moins").font(.voice(20, .semibold)).foregroundStyle(Color.ink)
                    Text("On croit souvent qu’il faut ajouter. Pourtant la pièce dont on se souvient est celle où l’on a pu respirer.").foregroundStyle(Color.soft)
                    Text("Ce que l’on retire donne du poids à ce qui reste.").foregroundStyle(Color.ink)
                        .background(alignment: .leading) { Rectangle().fill(Color.flame.opacity(0.28)).scaleEffect(x: way == 2 && act > 0 ? 1 : 0, anchor: .leading).padding(.horizontal, -3) }
                    Text("Enlève une chose par jour. Le septième, regarde ce que tu as envie de remettre.").foregroundStyle(Color.soft)
                }
                .font(.voice(12.5)).lineSpacing(3).frame(width: 205, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                Picture(file: Props.card("lampe").cover, side: 320).frame(width: 168, height: 196).clipShape(.rect(cornerRadius: 9, style: .continuous))
            }
            .padding(18).frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(width: 440, height: 290).background(Color.raised, in: .rect(cornerRadius: 15, style: .continuous)).clipShape(.rect(cornerRadius: 15, style: .continuous)).shadow(color: .black.opacity(0.14), radius: 20, y: 10)
    }
    /// La photo, dans la page : c'est elle que l'on glisse ou que l'on encadre.
    private static let shot = CGRect(x: 334, y: 206, width: 168, height: 196)
    @ViewBuilder private var tool: some View {
        let shot = Self.shot, on = act == 1 || act == 2
        switch way {
        case 0:
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Mark(size: 23)
                    if act == 2 { Typed(text: "Repeindre le mur en vert #maison").foregroundStyle(Color.ink) } else { Text("Une idée, un lien, un fichier…").foregroundStyle(Color.faint) }
                    Spacer(minLength: 0)
                }
                .font(.voice(18)).italic()
                if act == 2 {
                    HStack(spacing: 8) { Image(systemName: Kind.note.symbol); Text(Kind.note.label); Text("#maison").foregroundStyle(Color.flame); Spacer(); Text("Garder  ↩").font(.label(12, .semibold)).foregroundStyle(.white).padding(.horizontal, 13).padding(.vertical, 6).background(Color.flame, in: .capsule) }
                        .font(.label(12, .semibold)).foregroundStyle(Color.soft).transition(.opacity)
                }
            }
            .padding(18).frame(width: 410).background(Color.raised, in: .rect(cornerRadius: 22, style: .continuous)).shadow(color: .black.opacity(0.24), radius: 28, y: 14)
            .scaleEffect(on ? 1 : 0.92, anchor: .top).opacity(on ? 1 : 0).position(x: 300, y: act == 3 ? 90 : 142)
        case 1:
            let over = act == 2, place = over ? CGPoint(x: 190, y: 88) : act == 1 ? CGPoint(x: 372, y: 178) : CGPoint(x: shot.midX, y: shot.midY)
            HStack(spacing: 12) { Mark(size: 24, spin: over ? 90 : 0); Text(over ? "Lâche, c’est retenu." : "Pose-le ici").font(.voice(18)).italic().foregroundStyle(Color.ink).contentTransition(.opacity).fixedSize() }
                .padding(.leading, over ? 58 : 0).frame(width: 300, height: 84).background(Color.raised, in: .rect(cornerRadius: 26, style: .continuous))
                .overlay { if over { Halo(shape: RoundedRectangle(cornerRadius: 26, style: .continuous), width: 2.5) } else { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.flame.opacity(0.55), style: StrokeStyle(lineWidth: 1.6, dash: [6, 5])) } }
                .shadow(color: .black.opacity(0.2), radius: 20, y: 9).opacity(on ? 1 : 0).position(x: 300, y: on ? 88 : 48)
            Picture(file: Props.card("lampe").cover, side: 320).frame(width: shot.width, height: shot.height).clipShape(.rect(cornerRadius: 9, style: .continuous)).shadow(color: .black.opacity(on ? 0.3 : 0), radius: 16, y: 9)
                .scaleEffect(over ? 0.3 : act == 1 ? 0.55 : 1).opacity(kept ? 0 : on ? 1 : 0).position(place)
            Cursor().opacity(kept ? 0 : 1).position(x: place.x + 14, y: place.y + 20)
        case 2: Cursor().opacity(act < 2 ? 1 : 0).position(x: act == 0 ? 92 : 232, y: act == 0 ? 330 : 340)
        case 3:
            let r = act == 0 ? CGRect(x: shot.minX - 8, y: shot.minY - 8, width: 4, height: 4) : shot.insetBy(dx: -8, dy: -8)
            Rectangle().fill(Color.flame.opacity(act == 2 ? 0.14 : 0.05)).overlay(Rectangle().strokeBorder(Color.flame, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))).frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY).opacity(on ? 1 : 0)
            Image(systemName: "plus").font(.system(size: 24, weight: .light)).foregroundStyle(Color.ink).position(x: r.maxX, y: r.maxY).opacity(kept ? 0 : 1)
        default: Cursor().opacity(kept ? 0 : 1).position(x: act == 0 ? 400 : 497, y: act == 0 ? 300 : 182)
        }
    }
}

// MARK: Reconnaître

/// Ce que l'on donne, brut, puis ce que Mind en fait.
private struct Knowing: View {
    let way: Int, act: Int
    private var given: (symbol: String, text: String) { [("link", "babelio.com/livres/le-petit-prince"), ("doc", "IMG_4031.jpg"), ("text.alignleft", "J’ai embrassé l’aube d’été. — Arthur Rimbaud")][min(way, 2)] }
    private var found: (card: String, name: String, by: String, facts: [String], colors: [String], tags: [String]) {
        switch way {
        case 0: ("prince", "Le Petit Prince", "Antoine de Saint-Exupéry", ["Conte, 1943", "96 pages"], ["#23315C", "#F2C14E", "#F3EEDF", "#8E7CC3"], ["littérature", "enfance", "étoiles"])
        case 1: ("sommets", "Montagne", "", ["Le nom d’origine reste", "dans la fiche"], ["#4C5B6B", "#A9B6BF", "#D9A679", "#2A3138"], ["montagne", "brume", "nature"])
        default: ("aube", "Citation", "Arthur Rimbaud", [], ["#E9A23B", "#F6DD9A", "#C96E3B"], ["poésie", "été", "aube"])
        }
    }
    var body: some View {
        let g = given, f = found, here = act >= 2, told = act >= 3
        ZStack {
            HStack(spacing: 11) { Image(systemName: g.symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.soft); Text(g.text).font(.system(size: 15, design: .monospaced)).foregroundStyle(Color.ink).lineLimit(1).fixedSize() }
                .padding(.horizontal, 20).padding(.vertical, 13).background(Color.raised, in: .capsule)
                .overlay { if act == 1 { Halo(shape: Capsule(), width: 2.4) } }.shadow(color: .black.opacity(0.13), radius: 14, y: 6)
                .scaleEffect(here ? 0.86 : 1).opacity(here ? 0.7 : 1).position(x: 300, y: here ? 78 : 270)
            Text("Mind lit…").font(.voice(18)).italic().foregroundStyle(Color.ink.opacity(0.7)).opacity(act == 1 ? 1 : 0).position(x: 300, y: 330)
            Prop(f.card, 262, 340).scaleEffect(here ? 1 : 0.4).opacity(here ? 1 : 0).position(x: told ? 192 : 300, y: here ? 326 : 280)
            VStack(alignment: .leading, spacing: 13) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(f.name).font(.voice(25, .medium)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                    if !f.by.isEmpty { Text(f.by).font(.label(14)).foregroundStyle(Color.ink.opacity(0.7)).fixedSize(horizontal: false, vertical: true) }
                }
                if !f.facts.isEmpty { VStack(alignment: .leading, spacing: 3) { ForEach(f.facts, id: \.self) { Text($0).font(.label(13)).foregroundStyle(Color.ink.opacity(0.7)) } } }
                HStack(spacing: 7) { ForEach(f.colors, id: \.self) { Circle().fill(Color(hex: $0)).frame(width: 21, height: 21).overlay(Circle().strokeBorder(.white.opacity(0.5), lineWidth: 1)) } }
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(f.tags.enumerated()), id: \.element) { i, t in
                        HStack(spacing: 1) { Text("#").foregroundStyle(Color.flame); Text(t).foregroundStyle(Color.ink) }.font(.label(13.5, .semibold)).padding(.horizontal, 12).padding(.vertical, 6).background(Color.raised, in: .capsule)
                            .opacity(told ? 1 : 0).offset(x: told ? 0 : -14).animation(.settle.delay(told ? 0.25 + Double(i) * 0.16 : 0), value: told)
                    }
                }
            }
            .frame(width: 222, alignment: .leading).opacity(told ? 1 : 0).offset(x: told ? 0 : -20).position(x: 460, y: 326)
        }
    }
}

// MARK: Retrouver

/// La grille pendant que l'on tape : ce qui répond se rassemble, le reste s'efface.
private struct Finding: View {
    let word: String, act: Int
    static let wall = ["vagues", "prince", "palette", "disque", "aube", "fougeres", "piano", "fleurs", "cassette"]
    /// Ce que la vraie recherche rend pour ces mots, essais à l'appui.
    static let answers: [String: [String]] = ["orange": ["palette", "cassette", "disque", "aube", "piano"], "livres": ["prince", "fleurs"], "#musique": ["disque", "cassette", "piano"], "aube": ["aube"]]
    var body: some View {
        let hits = act == 2 ? Self.answers[word] ?? [] : Self.wall
        ZStack {
            HStack(spacing: 2) {
                if act == 0 { Text("Chercher dans ma mémoire…").foregroundStyle(Color.ink.opacity(0.35)) } else { Typed(text: word).foregroundStyle(Color.ink); Rectangle().fill(Color.flame).frame(width: 2.5, height: 34) }
                Spacer(minLength: 0)
            }
            .font(.voice(36)).italic().frame(width: 500, height: 46).position(x: 300, y: 72)
            Rectangle().fill(act == 0 ? Color.ink.opacity(0.14) : Color.flame.opacity(0.6)).frame(width: 500, height: 1).position(x: 300, y: 104)
            ForEach(Array(Self.wall.enumerated()), id: \.element) { i, id in
                let at = hits.firstIndex(of: id), seen = at != nil, k = at ?? i, n = min(3, hits.count - k / 3 * 3)
                Prop(id, 142, 142).scaleEffect(act == 2 ? (seen ? 1.16 : 0.7) : 1).opacity(seen ? 1 : 0)
                    .position(x: act == 2 && seen ? 300 + (CGFloat(k % 3) - CGFloat(n - 1) / 2) * 180 : 132 + CGFloat(i % 3) * 168, y: act == 2 && seen ? 222 + CGFloat(k / 3) * 178 : 190 + CGFloat(i / 3) * 158)
            }
            Text("\(hits.count) carte\(hits.count > 1 ? "s" : "")").font(.voice(19)).italic().foregroundStyle(Color.ink.opacity(0.65)).opacity(act == 2 ? 1 : 0).position(x: 300, y: hits.count > 3 ? 526 : 350)
        }
    }
}

// MARK: Redécouvrir

/// Une recherche devient un espace, et la carte suivante s'y range toute seule.
private struct Gathered: View {
    let act: Int
    var body: some View {
        let tied = act >= 1, cards = ["disque", "cassette", "piano"]
        ZStack {
            HStack(spacing: 8) { Text("#").foregroundStyle(Color.flame); Text("musique").foregroundStyle(Color.ink) }.font(.label(19, .medium)).padding(.horizontal, 18).frame(height: 44).background(Color.raised, in: .capsule).shadow(color: .black.opacity(0.1), radius: 10, y: 4)
                .scaleEffect(tied ? 0.8 : 1).opacity(tied ? 0 : 1).position(x: 300, y: tied ? 190 : 118)
            ForEach(Array(cards.enumerated().reversed()), id: \.element) { i, id in
                let side = [0.0, 1, -1][i]
                Prop(id, 190, 190).rotationEffect(.degrees(tied ? side * 9 : 0), anchor: .bottom).scaleEffect(tied ? 1.05 : 0.84)
                    .position(x: 300 + (tied ? side * 46 : [-184.0, 0, 184][i]), y: tied ? 286 : 300)
            }
            Prop("suite", 176, 188).rotationEffect(.degrees(act == 2 ? -7 : 0)).scaleEffect(act == 3 ? 1.1 : 0.9).opacity(act >= 2 ? 1 : 0).position(x: act == 2 ? 470 : 300, y: act < 2 ? 40 : act == 2 ? 112 : 284)
            HStack(spacing: 11) {
                Circle().strokeBorder(Color(hex: "#E9A23B"), lineWidth: 4).frame(width: 18, height: 18)
                Text("À écouter").font(.voice(25, .medium)).foregroundStyle(Color.ink)
                Text(act == 3 ? "4" : "3").font(.label(17)).foregroundStyle(Color.ink.opacity(0.5)).contentTransition(.numericText())
            }
            .opacity(tied ? 1 : 0).position(x: 300, y: tied ? 452 : 430)
            Text("Un disque de plus. Tu n’as rien rangé.").font(.voice(16)).italic().foregroundStyle(Color.ink.opacity(0.65)).opacity(act == 3 ? 1 : 0).position(x: 300, y: 492)
        }
    }
}

/// Trois cartes oubliées passent : l'une est gardée, l'autre s'en va.
private struct Strolling: View {
    let act: Int
    var body: some View {
        ZStack {
            Prop("fougeres", 300, 330).scaleEffect(act == 2 ? 1 : 0.7).opacity(act == 2 ? 1 : 0.45).blur(radius: act == 2 ? 0 : 7).rotationEffect(.degrees(act == 2 ? 0 : -8)).position(x: act == 2 ? 300 : 168, y: 262)
            Prop("aube", 270, 300).scaleEffect(act == 1 ? 1 : 0.72).opacity(act == 0 ? 0.45 : act == 1 ? 1 : 0).blur(radius: act == 0 ? 7 : act == 1 ? 0 : 18).rotationEffect(.degrees(act == 0 ? 8 : act == 1 ? 0 : -16)).position(x: act == 0 ? 432 : act == 1 ? 300 : 150, y: act == 2 ? 460 : 262)
            Prop("route", 340, 330).scaleEffect(act == 0 ? 1 : 0.8).opacity(act == 0 ? 1 : 0).position(x: 300, y: act == 0 ? 262 : -60)
            Text(["Gardé il y a sept mois", "Gardé l’hiver dernier", "Gardé il y a un an"][min(act, 2)]).font(.voice(17)).italic().foregroundStyle(Color.ink.opacity(0.7)).contentTransition(.opacity).position(x: 300, y: 462)
            HStack(spacing: 16) { choice("Laisser partir", "leaf", act == 2); choice("Garder", "heart", act == 1) }.position(x: 300, y: 518)
        }
    }
    private func choice(_ name: String, _ symbol: String, _ on: Bool) -> some View {
        HStack(spacing: 9) { Image(systemName: on ? symbol + ".fill" : symbol).font(.system(size: 14, weight: .semibold)); Text(name) }.font(.label(14, .semibold)).foregroundStyle(on ? .white : Color.ink)
            .padding(.horizontal, 20).padding(.vertical, 12).background(on ? Color.flame : Color.raised, in: .capsule).shadow(color: .black.opacity(0.1), radius: 10, y: 4)
    }
}

/// Une image au centre, et celles que « Même vibe » lui trouve vraiment parmi les exemples.
private struct Kindred: View {
    let act: Int
    private let near: [(id: String, x: CGFloat, y: CGFloat, w: CGFloat)] = [("plage", 142, 142, 206), ("sommets", 446, 136, 214), ("route", 136, 446, 200), ("facade", 458, 456, 204)]
    var body: some View {
        ZStack {
            ForEach(Array(near.enumerated()), id: \.element.id) { i, n in
                Prop(n.id, n.w, n.w).scaleEffect(act == 1 ? 1 : 0.5).opacity(act == 1 ? 1 : 0).position(x: act == 1 ? n.x : 300, y: act == 1 ? n.y : 296)
                    .animation(.glide.delay(act == 1 ? Double(i) * 0.11 : 0), value: act)
            }
            Prop("vagues", 246, 246).scaleEffect(act == 1 ? 0.92 : 1.2).position(x: 300, y: 296)
            HStack(spacing: 8) { Image(systemName: "sparkles.rectangle.stack").foregroundStyle(Color.flame); Text("Même vibe") }.font(.label(14, .semibold)).foregroundStyle(Color.ink).padding(.horizontal, 17).padding(.vertical, 10).background(Color.raised, in: .capsule).shadow(color: .black.opacity(0.14), radius: 12, y: 5).position(x: 300, y: act == 1 ? 296 : 440)
        }
    }
}

// MARK: S'en servir

private struct Reading: View {
    let act: Int
    var body: some View {
        let w: CGFloat = 222, h = w / 0.66, open = act > 0
        ZStack {
            BookArt(card: Props.card("prince"), size: CGSize(width: w, height: h), open: open ? 1 : 0).environment(\.setting, .hero).position(x: open ? 404 : 300, y: 270)
            HStack(spacing: 8) { Image(systemName: "book.fill").font(.system(size: 12, weight: .bold)); Text(act == 2 ? "Reprendre à 42 %" : "Lire").contentTransition(.numericText()) }
                .font(.label(14, .semibold)).foregroundStyle(.white).padding(.horizontal, 20).padding(.vertical, 11).background(Color.flame, in: .capsule).position(x: 300, y: 512)
        }
    }
}
private struct Listening: View {
    let act: Int
    var body: some View {
        let w: CGFloat = 262, on = act == 1
        ZStack {
            RecordArt(card: Props.card("disque"), size: CGSize(width: w, height: w * 1.075), open: on ? 1 : 0, playing: on).environment(\.setting, .hero).position(x: on ? 236 : 300, y: 250)
            HStack(spacing: 14) {
                Image(systemName: on ? "pause.fill" : "play.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(.white).contentTransition(.symbolEffect(.replace)).frame(width: 40, height: 40).background(Color.flame, in: .circle)
                VStack(alignment: .leading, spacing: 7) {
                    Text("La femme d’argent").font(.label(14, .semibold)).foregroundStyle(Color.ink)
                    Capsule().fill(Color.ink.opacity(0.12)).frame(width: 236, height: 4).overlay(alignment: .leading) { Capsule().fill(Color.flame).frame(width: on ? 128 : 6).animation(on ? .linear(duration: 4.2) : .quick, value: on) }
                }
            }
            .padding(.leading, 12).padding(.trailing, 22).padding(.vertical, 11).background(Color.raised, in: .capsule).shadow(color: .black.opacity(0.13), radius: 14, y: 6).position(x: 300, y: 492)
        }
    }
}
/// La note, puis l'ouvrage qu'elle devient.
private struct Writing: View {
    let act: Int
    var body: some View {
        let book = act == 1
        ZStack {
            Prop("lac", 330, 300).rotationEffect(.degrees(book ? -7 : 0)).scaleEffect(book ? 0.72 : 1).opacity(book ? 0.55 : 1).position(x: book ? 168 : 300, y: 262)
            Prop("ouvrage", 222, 330).scaleEffect(book ? 1 : 0.6).opacity(book ? 1 : 0).position(x: book ? 372 : 330, y: 262)
            HStack(spacing: 6) {
                ForEach([(false, "Note"), (true, "Livre")], id: \.1) { mine, name in Text(name).font(.label(14, .semibold)).foregroundStyle(mine == book ? .white : Color.soft).padding(.horizontal, 20).padding(.vertical, 10).background(mine == book ? Color.flame : .clear, in: .capsule) }
            }
            .padding(5).background(Color.raised, in: .capsule).shadow(color: .black.opacity(0.12), radius: 12, y: 5).position(x: 300, y: 508)
        }
    }
}

#if DEBUG
extension TourScene {
    /// Les réponses montrées pendant la visite, pour les comparer à celles de la vraie recherche.
    static var promises: [(word: String, names: Set<String>)] { Finding.answers.map { w, ids in (w, Set(ids.map { Props.card($0).name })) } }
    static var wall: Set<String> { Set(Finding.wall.map { Props.card($0).name }) }
}
#endif
