import SwiftUI
import UniformTypeIdentifiers

struct Root: View {
    @Environment(Model.self) private var model
    @State private var jukebox = Jukebox.shared
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { room in ZStack {
            RoomLight()
            if model.locked { LockView() } else {
                content
                    .allowsHitTesting(model.opened == nil && model.focus == nil && model.trail.isEmpty)
                if let id = model.trail.last { VibeBoard(id: id).id(id).transition(.opacity).zIndex(4).allowsHitTesting(model.opened == nil) }
                if let id = model.opened, let card = model.store[id] { DetailView(card: card).id("detail").zIndex(5) }
                // Deux scènes distinctes : une note qui devient un ouvrage laisse sa place, elle ne reste pas dessous ni dessus.
                if let id = model.focus, model.store[id]?.kind != .manuscript { FocusView(id: id).id("note·" + id).transition(.opacity).zIndex(6) }
                if let id = model.focus, model.store[id]?.kind == .manuscript { Atelier(id: id).id(id).transition(.opacity).zIndex(6.1) }
                PlayerLayer(room: room.size).zIndex(7)
                DropVeil().zIndex(9.2)
                if let p = model.panel { PanelHost(panel: p).zIndex(9) }
                AsideLayer(room: room.size).zIndex(8.5)
                ArrivalLayer().zIndex(9.5)
                ToastView().zIndex(10)
            }
        }.frame(width: room.size.width, height: room.size.height) }
        .ignoresSafeArea()
        .environment(\.calm, reduced)
        .environment(\.noteFace, model.face)
        .onDrop(of: Catch.types, delegate: Catch(model: model))
        .onChange(of: model.store.revision) { model.changed() }
        .onChange(of: model.locked) { _, shut in if shut { Jukebox.shared.stop() } }
        .animation(.glide, value: model.focus)
        .animation(.glide, value: model.panel)
        .tint(Color.flame)
        // Rien n'est sélectionné à l'ouverture : la recherche attend qu'on l'appelle.
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { NSApp.windows.first { $0.identifier?.rawValue.contains("main") == true }.map { $0.initialFirstResponder = $0.contentView; $0.makeFirstResponder(nil) } } }
    }

    private var content: some View {
        ZStack(alignment: .leading) {
            switch model.page {
            case .all, .space: HomeView().transition(.opacity.combined(with: .scale(scale: 0.985)))
            case .spaces: SpacesView().transition(.opacity.combined(with: .scale(scale: 0.985)))
            case .serendipity: SerendipityView().transition(.opacity)
            }
            if model.page != .serendipity { Rail() }
        }
        .animation(.glide, value: model.page)
        .overlay(alignment: .topTrailing) { if model.page != .serendipity { TopNav() } }
        .overlay(alignment: .bottomTrailing) { if model.page != .serendipity, model.selection.isEmpty { CreateButton().padding(.bottom, jukebox.shown ? PlayerDock.height(whole: jukebox.whole, under: false) + 8 : 0).transition(.scale(scale: 0.8).combined(with: .opacity)) } }
        .overlay(alignment: .bottom) { if !model.selection.isEmpty { SelectionBar().transition(.move(edge: .bottom).combined(with: .opacity)) } }
        .animation(.glide, value: model.selection.isEmpty).animation(.glide, value: jukebox.shown).animation(.glide, value: jukebox.whole)
    }
}

/// Le fond prend une trace des couleurs de ce qui est affiché.
struct RoomLight: View {
    @Environment(Model.self) private var model
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let hues = model.results.prefix(24).compactMap { $0.colors.isEmpty ? nil : Tint($0).vivid }.filter { $0.chroma > 0.05 }.prefix(5)
        let dark = scheme == .dark
        ZStack {
            Color.canvas
            if model.glow, hues.count > 1 {
                Ambient(colors: hues.map { $0.lit(dark ? 0.32 : 0.86, chroma: dark ? 0.55 : 0.6).color }, speed: 0.55, still: model.opened != nil || model.moving || model.dropping || !model.keeper.parcels.isEmpty, fade: 1.6)
                    .mask(LinearGradient(stops: [.init(color: .black.opacity(dark ? 0.5 : 0.62), location: 0), .init(color: .black.opacity(0.1), location: 0.42), .init(color: .clear, location: 0.7)], startPoint: .topTrailing, endPoint: .bottomLeading))
                    .animation(.easeInOut(duration: 1.6), value: hues.map(\.hex))
            }
        }
        .ignoresSafeArea()
    }
}

struct Rail: View {
    @Environment(Model.self) private var model
    @State private var spin = 0.0
    var body: some View {
        @Bindable var model = model
        VStack(spacing: 18) {
            Button {
                withAnimation(.spring(duration: 1.1, bounce: 0.3)) { spin += 180 }
                withAnimation(.glide) { model.query = Query(); model.page = .all }
            } label: {
                VStack(spacing: 14) {
                    Mark(size: 26, spin: spin).modifier(Touchdown(beat: model.keeper.swallowed, radius: 13)).onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.door = $0 }
                    Text("mind").font(.label(17, .semibold)).foregroundStyle(Color.soft).fixedSize().rotationEffect(.degrees(90)).frame(width: 20, height: 44)
                }
            }
            .help("Tout voir")
            .padding(.top, 74)
            Spacer()
            RailButton("books.vertical", "Trouver un livre, un album, un film") { model.panel = .catalog }
            RailButton("checklist", "Passages gardés et tâches") { model.panel = .harvest(UserDefaults.standard.string(forKey: "harvest").flatMap(HarvestPanel.Side.init) ?? .passages) }
            RailButton(model.look == "dark" ? "moon.fill" : model.look == "light" ? "sun.max" : "circle.lefthalf.filled", "Apparence") {
                model.look = ["system": "light", "light": "dark", "dark": "system"][model.look] ?? "system"
                model.say(["system": "Apparence du système", "light": "Mode clair", "dark": "Mode sombre"][model.look]!)
            }
            DensityButton()
            RailButton("gearshape", "Réglages") { model.panel = .settings }
            FaceButton()
        }
        .padding(.bottom, 24).frame(width: 72).frame(maxHeight: .infinity)
        .buttonStyle(.word)
    }
}
struct RailButton: View {
    var symbol: String, help: String, action: () -> Void
    @State private var hover = false
    init(_ symbol: String, _ help: String, action: @escaping () -> Void) { self.symbol = symbol; self.help = help; self.action = action }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(hover ? Color.ink : Color.soft).contentTransition(.symbolEffect(.replace))
                .frame(width: 34, height: 34).background(Color.wash.opacity(hover ? 1 : 0), in: .circle).contentShape(.circle)
        }
        .buttonStyle(.own).onHover { h in withAnimation(.quick) { hover = h } }.help(help).accessibilityLabel(help)
    }
}
struct DensityButton: View {
    @Environment(Model.self) private var model
    @State private var shown = false
    var body: some View {
        @Bindable var model = model
        RailButton("square.grid.2x2", "Taille des cartes") { shown.toggle() }
            .popover(isPresented: $shown, arrowEdge: .trailing) {
                HStack(spacing: 12) {
                    Image(systemName: "square.grid.3x3").foregroundStyle(Color.soft)
                    Slider(value: $model.density, in: 170...380).frame(width: 170).tint(Color.flame)
                    Image(systemName: "square").foregroundStyle(Color.soft)
                }
                .padding(16)
            }
    }
}

struct TopNav: View {
    @Environment(Model.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Namespace private var lens
    var body: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 2) {
                item("Tout", on: model.page == .all) { model.page = .all }
                item("Espaces", on: model.page == .spaces || model.isSpace) { model.page = .spaces }
                item("Sérendipité", on: false) { model.page = .serendipity }
            }
            .padding(4).glassEffect(.regular, in: .capsule)
        }
        .id(scheme) // Le verre garde sinon la teinte du jour ou de la nuit précédente.
        .padding(.top, 14).padding(.trailing, 28)
    }
    private func item(_ name: String, on: Bool, _ go: @escaping () -> Void) -> some View {
        Button { withAnimation(.glide) { go() } } label: {
            Text(name).font(.label(13, on ? .semibold : .medium)).foregroundStyle(on ? Color.ink : Color.soft).padding(.horizontal, 14).padding(.vertical, 7).contentShape(.capsule)
                .background { if on { Capsule().fill(Color.raised.opacity(0.9)).shadow(color: .black.opacity(0.08), radius: 4, y: 1).matchedGeometryEffect(id: "lens", in: lens) } }
        }
        .buttonStyle(.pill)
    }
}

struct ToastView: View {
    @Environment(Model.self) private var model
    var body: some View {
        VStack(spacing: 10) {
            Spacer()
            WorkPill()
            if let t = model.toast {
                HStack(spacing: 12) {
                    Mark(size: 18)
                    Text(t.text).font(.voice(16)).italic().foregroundStyle(Color.ink)
                    if t.reversible { Button("Annuler") { model.undo() }.buttonStyle(.word).font(.label(13, .semibold)).foregroundStyle(Color.flame) }
                    else if let id = t.card, model.opened == nil { Button("Ouvrir") { model.toast = nil; model.open(id) }.buttonStyle(.word).font(.label(13, .semibold)).foregroundStyle(Color.flame) }
                }
                .padding(.horizontal, 20).padding(.vertical, 12).glassEffect(.regular, in: .capsule).id(t.id)
                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.9)), removal: .opacity.combined(with: .scale(scale: 0.94))))
            }
        }
        // Au-dessus de ce qui occupe déjà le bas : les choix de la promenade, la barre de sélection.
        .padding(.bottom, model.focus != nil ? 78 : model.opened == nil && model.page == .serendipity ? 138 : model.opened == nil && !model.selection.isEmpty ? 92 : 26)
    }
}

struct SelectionBar: View {
    @Environment(Model.self) private var model
    @State private var tag = ""
    var body: some View {
        let ids = Array(model.selection)
        HStack(spacing: 14) {
            Text("\(ids.count) sélectionnée\(ids.count > 1 ? "s" : "")").font(.label(13, .semibold)).foregroundStyle(Color.ink)
            TextField("Ajouter un tag", text: $tag).textFieldStyle(.plain).font(.label(13)).frame(width: 120)
                .onSubmit { let t = tag.clean; if !t.isEmpty { model.store.save(ids.compactMap { model.store[$0] }.map { c in var c = c; if !c.tags.contains(where: { $0.folded == t.folded }) { c.tags.append(t) }; return c }); model.say("#\(t) ajouté") }; tag = "" }
            Menu { ForEach(model.store.spaces) { s in Button(s.name) { for id in ids { model.store.assign(id, to: s.id, true) }; model.say("Ajouté à \(s.name)"); model.selection = [] } } } label: { Image(systemName: "circle.dashed") }.menuStyle(.button).menuIndicator(.hidden).fixedSize().help("Ajouter à un espace")
            if model.query.tokens.contains(where: { $0.value == "trash" }) {
                Button { model.store.recall(ids); model.selection = [] } label: { Image(systemName: "arrow.uturn.backward") }.help("Restaurer")
                Button { model.erase(ids) } label: { Image(systemName: "xmark.bin") }.help("Effacer définitivement")
            } else {
                Button { model.store.save(ids.compactMap { model.store[$0] }.map { var c = $0; c.hidden.toggle(); return c }); model.selection = [] } label: { Image(systemName: "eye.slash") }.help("Cacher ou montrer")
                Button { model.forget(ids) } label: { Image(systemName: "trash") }.help("Oublier")
            }
            if ids.contains(where: { model.store[$0]?.kind == .note }) { Menu { ForEach(Form.allCases) { f in Button { model.become(ids, f) } label: { Label(f.label, systemImage: f.symbol) } } } label: { Image(systemName: "text.book.closed") }.menuStyle(.button).menuIndicator(.hidden).fixedSize().help("En faire un livre, un mémoire…") }
            Button { model.panel = .export(ids) } label: { Image(systemName: "square.and.arrow.up") }.help("Exporter  ⇧⌘E")
            Button { model.selection = [] } label: { Image(systemName: "xmark") }.help("Désélectionner")
        }
        .buttonStyle(.icon).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.ink)
        .padding(.horizontal, 20).padding(.vertical, 13).glassEffect(.regular, in: .capsule).padding(.bottom, 24)
    }
}

struct LockView: View {
    @Environment(Model.self) private var model
    var body: some View {
        ZStack {
            Ambient(colors: Halo<Circle>.spectrum.map { $0.opacity(0.5) }, speed: 0.6)
            VStack(spacing: 22) {
                Mark(size: 74)
                Text("Pour tes yeux seulement.").font(.voice(34)).italic().foregroundStyle(Color.ink)
                Button("Déverrouiller") { Lock.open(model) }.buttonStyle(.glassProminent).tint(Color.flame).controlSize(.large).hand()
            }
        }
        .ignoresSafeArea().task { Lock.open(model) }
    }
}
