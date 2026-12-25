import SwiftUI

struct SpacesView: View {
    @Environment(Model.self) private var model
    @State private var shown = false
    @State private var over: String?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 44) {
                Text("Espaces").font(.voice(46)).italic().foregroundStyle(Color.ink).padding(.top, 70)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210, maximum: 280), spacing: 34)], alignment: .leading, spacing: 46) {
                    ForEach(Array(model.store.spaces.enumerated()), id: \.element.id) { i, s in
                        SpacePile(space: s).opacity(shown ? 1 : 0).offset(y: shown ? 0 : 40).animation(.breeze.delay(Double(i) * 0.05), value: shown)
                            .overlay(alignment: .leading) { if over == s.id { Capsule().fill(Color.flame).frame(width: 3).offset(x: -18) } }
                            .onDrag { model.dragging = s.id; return Model.parcel(s.id) }
                            .takesCards(model, aimed: { over = $0 ? s.id : nil }) {
                                defer { model.dragging = nil }
                                if let d = model.dragging, model.store.spaces.contains(where: { $0.id == d }) { withAnimation(.glide) { model.store.move(space: d, before: s.id) } }
                                return true
                            }
                    }
                    Button { model.panel = .space(Space()) } label: {
                        VStack(spacing: 18) {
                            RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.faint.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [7, 6])).frame(height: 180).overlay(Image(systemName: "plus").font(.system(size: 22, weight: .light)).foregroundStyle(Color.soft))
                            Text("Nouvel espace").font(.label(14)).foregroundStyle(Color.soft)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.word)
                }
                if model.store.spaces.isEmpty { Text("Un espace rassemble des cartes à la main, ou tout seul à partir d’une recherche.").font(.voice(17)).italic().foregroundStyle(Color.soft) }
            }
            .padding(.leading, HomeView.left + 6).padding(.trailing, 60).padding(.bottom, 90)
        }
        .onAppear { shown = true }
    }
}
private struct SpacePile: View {
    let space: Space
    @Environment(Model.self) private var model
    @State private var hover = false
    @State private var cards: [Card] = []
    @State private var aimed = false
    var body: some View {
        Button { withAnimation(.glide) { model.page = .space(space.id) } } label: {
            VStack(spacing: 18) {
                Pile(cards: Array(cards.prefix(3)), box: CGSize(width: 150, height: 150), spread: hover).frame(maxWidth: .infinity).frame(height: 180)
                HStack(spacing: 9) {
                    Circle().strokeBorder(Color(hex: space.color), lineWidth: hover ? 5 : 3).frame(width: 14, height: 14)
                    Text(space.name.isEmpty ? "Sans nom" : space.name).font(.label(14.5, .semibold)).foregroundStyle(Color.ink).lineLimit(1)
                    Text("\(cards.count)").font(.label(12.5)).foregroundStyle(Color.faint)
                    if !space.rule.isEmpty { Image(systemName: "sparkle").font(.system(size: 9)).foregroundStyle(Color.faint).help("Se remplit seul : \(space.rule)") }
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.own).onHover { h in withAnimation(.settle) { hover = h } }
        .task(id: model.store.revision) { cards = model.store.cards(in: space) }
        .ground("space-" + space.id, .space(space.id))
        .accessibilityLabel("Espace \(space.name), \(cards.count) cartes")
    }
}

struct SpaceHeader: View {
    let space: Space
    @Environment(Model.self) private var model
    var body: some View {
        HStack(spacing: 14) {
            Circle().strokeBorder(Color(hex: space.color), lineWidth: 6).frame(width: 26, height: 26)
            Text(space.name).font(.voice(30, .medium)).foregroundStyle(Color.ink)
            Text("\(model.results.count)").font(.label(15)).foregroundStyle(Color.faint)
            Spacer()
            if !space.rule.isEmpty { Text(space.rule).font(.label(12)).foregroundStyle(Color.soft).lineLimit(1).padding(.horizontal, 12).padding(.vertical, 6).background(Color.wash, in: .capsule).help("Les cartes qui correspondent arrivent ici toutes seules") }
            PillButton("Modifier", "slider.horizontal.3") { model.panel = .space(space) }
        }
    }
}

struct SpaceEditor: View {
    @State var space: Space
    @Environment(Model.self) private var model
    @State private var hits: [Card] = []
    @FocusState private var named: Bool
    static let hues = ["#F2643A", "#E9A23B", "#D9C23B", "#5BA66B", "#36A6A8", "#3F7BD6", "#7C62CF", "#D06AA8", "#C2404A", "#6B7080"]
    var body: some View {
        let old = model.store.spaces.contains { $0.id == space.id }
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 14) {
                Circle().strokeBorder(Color(hex: space.color), lineWidth: 6).frame(width: 26, height: 26)
                TextField("Nom de l’espace", text: $space.name).textFieldStyle(.plain).font(.voice(28, .medium)).focused($named).onSubmit(save)
            }
            HStack(spacing: 10) { ForEach(Self.hues, id: \.self) { h in Button { withAnimation(.settle) { space.color = h } } label: { Circle().fill(Color(hex: h)).frame(width: 24, height: 24).overlay(Circle().strokeBorder(.white, lineWidth: space.color == h ? 3 : 0)).shadow(color: .black.opacity(space.color == h ? 0.3 : 0), radius: 3) }.buttonStyle(Pop()) } }
            VStack(alignment: .leading, spacing: 9) {
                Title("Se remplit tout seul avec")
                TextField("bleu, recettes, #voyage, date:2026…", text: $space.rule).textFieldStyle(.plain).font(.label(14)).padding(.horizontal, 14).padding(.vertical, 11).background(Color.wash.opacity(0.8), in: .rect(cornerRadius: 12, style: .continuous))
                Text(space.rule.clean.isEmpty ? "Laisse vide pour choisir les cartes toi-même." : "\(hits.count) carte\(hits.count > 1 ? "s" : "") pour l’instant.").font(.label(12)).foregroundStyle(Color.soft).contentTransition(.numericText())
                if !space.rule.clean.isEmpty { HStack(spacing: 16) { ForEach(hits.prefix(5)) { MiniTile(card: $0, box: CGSize(width: 64, height: 64)).frame(width: 66, height: 66) } }.frame(height: 68).padding(.top, 4) }
            }
            HStack {
                if old { Button("Supprimer") { model.store.remove(space); model.panel = nil; if model.isSpace { model.page = .spaces } }.buttonStyle(.word).font(.label(13)).foregroundStyle(Color.soft) }
                Spacer()
                Button(old ? "Enregistrer" : "Créer", action: save).keyboardShortcut(.defaultAction).buttonStyle(FlameButton()).disabled(space.name.clean.isEmpty)
            }
        }
        .padding(30).frame(width: 500)
        .onAppear { named = space.name.isEmpty }
        .task(id: space.rule) { hits = space.rule.clean.isEmpty ? [] : model.store.search(Query.parse(space.rule)) }
    }
    private func save() {
        guard !space.name.clean.isEmpty else { return }
        space.rule = space.rule.clean
        withAnimation(.glide) { model.store.put(space); model.panel = nil; if model.opened == nil { model.query = Query(); model.page = .space(space.id) } }
    }
}
struct FlameButton: ButtonStyle {
    @Environment(\.isEnabled) private var on
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.label(13.5, .semibold)).foregroundStyle(.white).padding(.horizontal, 20).padding(.vertical, 10).background(Color.flame, in: .capsule).opacity(on ? 1 : 0.4).contentShape(.capsule).shadow(color: Color.flame.opacity(hover && on ? 0.4 : 0), radius: 10, y: 4)
            .scaleEffect(configuration.isPressed ? 0.95 : hover && on ? 1.04 : 1).animation(.quick, value: configuration.isPressed).animation(.settle, value: hover).onHover { hover = $0 }.hand(on)
    }
}

/// Voile et cadre communs aux panneaux.
struct PanelHost: View {
    let panel: Model.Panel
    @Environment(Model.self) private var model
    var body: some View {
        ZStack {
            Color.black.opacity(0.22).onTapGesture { model.panel = nil }
            Group {
                switch panel {
                case .catalog: CatalogView()
                case .settings: SettingsView()
                case .keys: KeysView()
                case .tour: TourView()
                case .profile: ProfileView()
                case .studio(let m): StudioView(making: m)
                case .space(let s): SpaceEditor(space: s)
                case .cover(let c): CoverPanel(id: c).id(c)
                case .door(let c): DoorPanel(id: c).id(c)
                case .quotes(let a): QuotesPanel(author: a).id(a)
                case .harvest(let s): HarvestPanel(side: s).id(s)
                case .export(let l, let n): ExportPanel(ids: l, title: n).id(panel.id)
                }
            }
            .background(Color.canvas, in: .rect(cornerRadius: 28, style: .continuous))
            .clipShape(.rect(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 1))
            .shadow(color: .black.opacity(0.3), radius: 60, y: 30)
            .padding(20).transition(.scale(scale: 0.95).combined(with: .opacity).combined(with: .offset(y: 24)))
        }
        .transition(.opacity)
    }
}
