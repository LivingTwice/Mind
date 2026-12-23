import SwiftUI
import MapKit
import UniformTypeIdentifiers

/// Ce que l'on peut composer de zéro.
enum Making: String, CaseIterable, Identifiable {
    case note = "Note", list = "Liste", quote = "Citation", link = "Lien", book = "Livre", film = "Film", album = "Album", recipe = "Recette", place = "Lieu", palette = "Palette", code = "Code"
    var id: String { rawValue }
    var kind: Kind {
        switch self { case .note, .list: .note; case .quote: .quote; case .link: .site; case .book: .book; case .film: .film; case .album: .album; case .recipe: .recipe; case .place: .place; case .palette: .palette; case .code: .code }
    }
    var symbol: String { self == .list ? "checklist" : self == .link ? "link" : kind.symbol }
    var prompt: String {
        switch self {
        case .note, .quote: ""
        case .list: "Titre de la liste"
        case .link: "Colle une adresse"
        case .book: "Un titre, un auteur…"
        case .film: "Un film, une série…"
        case .album: "Un album, un artiste…"
        case .recipe: "Nom de la recette"
        case .place: "Un lieu, une adresse…"
        case .palette: "Nom de la palette"
        case .code: "À quoi sert ce code ?"
        }
    }
    /// Œuvres dont la couverture se choisit parmi celles qui existent.
    var shelf: Bool { [.book, .film, .album].contains(self) }
}

/// Ce qui est tapé dans l'atelier. Les mots tapés et les tags survivent à un changement de nature, jamais ce qu'une fiche avait rempli.
struct Draft: Equatable {
    struct Row: Identifiable, Equatable { var id = UUID(); var text = "" }
    /// Les mots que la personne a tapés elle-même. Eux seuls lancent une recherche : choisir une fiche change le titre et l'auteur, pas les résultats.
    var ask = "", by = ""
    var title = "", author = "", text = "", url = "", source = "", year = "", time = "", people = "", language = ""
    var rows = [Row()]
    var ingredients = "", steps = ""
    var colors = ["#F2643A", "#F7C9A8", "#F3E9DC", "#2C2A3A"]
    var tags: [String] = []
    var cover = "", aspect = 1.0, look = 0
    var series = false
    var listing: Listing?
    /// Vrai quand Mind a posé la couverture de lui-même. Une couverture choisie à la main ne bouge plus.
    var guessed = false, chosen = false
    /// Vrai quand la couverture est une image de la personne.
    var own = false
    var spot: [String: String] = [:]

    func ready(_ m: Making) -> Bool {
        switch m {
        case .note, .quote, .code: !text.clean.isEmpty
        case .list: rows.contains { !$0.text.clean.isEmpty }
        case .link: url.looseURL != nil
        case .palette: !colors.isEmpty
        default: !title.clean.isEmpty
        }
    }
    @MainActor func card(_ m: Making, _ id: String, _ born: Date) -> Card {
        var c = Card(m.kind)
        c.id = id; c.created = born; c.touched = born; c.tags = tags; c.phase = .ready
        func lines(_ s: String) -> [String] { s.components(separatedBy: "\n").map { $0.clean.replacingOccurrences(of: "^([-*•]|\\d+[.)])\\s+", with: "", options: .regularExpression) }.filter { !$0.isEmpty } }
        func fact(_ k: String, _ v: String) { if !v.clean.isEmpty { c.facts[k] = v.clean } }
        switch m {
        case .note: c.text = text.trimmingCharacters(in: .newlines)
        case .list: c.text = (title.clean.isEmpty ? "" : "# \(title.clean)\n\n") + rows.map(\.text.clean).filter { !$0.isEmpty }.map { "- [ ] \($0)" }.joined(separator: "\n")
        case .quote: c.text = text.clean.trimmingCharacters(in: CharacterSet(charactersIn: "«»“”\" \n\u{A0}\u{202F}")); c.author = author.clean; fact("Source", source)
        case .link:
            c.url = url.looseURL?.absoluteString ?? ""; c.title = title.clean; c.cover = cover; c.aspect = aspect; c.phase = .fresh
            if let u = url.looseURL, let k = Links.guess(u) { c.kind = k }
        case .book, .film, .album:
            if m == .film, series { c.kind = .series }
            c.title = title.clean; c.author = author.clean; c.cover = cover; c.aspect = aspect; c.look = look
            if let l = listing { c.url = l.url; c.text = l.text; c.facts = l.facts }
            c.facts["Année"] = nil; fact("Année", year)
            // Gardé trop vite pour que la couverture arrive : Mind continue de la chercher.
            if cover.isEmpty, !chosen { c.phase = .fresh }
        case .recipe:
            c.title = title.clean; c.cover = cover; c.aspect = aspect; fact("Temps", time); fact("Pour", people)
            c.lists = ["ingredients": lines(ingredients), "steps": lines(steps)].filter { !$0.value.isEmpty }
        case .place: c.title = title.clean; c.cover = cover; c.aspect = aspect; c.facts = spot
        case .palette: c.title = title.clean; c.colors = colors
        case .code: c.title = title.clean; c.text = text.trimmingCharacters(in: .newlines); fact("Langage", language.clean.isEmpty ? Keeper.language(text) ?? "Code" : language)
        }
        return c
    }
}

/// L'atelier : on compose à gauche, la carte prend forme à droite, puis s'envole vers la grille.
struct StudioView: View {
    @State var making: Making
    @Environment(Model.self) private var model
    @Environment(\.noteFace) private var face
    @AppStorage("making") private var habit = Making.note.rawValue
    @State private var d = Draft()
    @State private var id = UUID().uuidString
    @State private var born = Date()
    @State private var shown = Card(.note)
    @State private var frame = CGRect.zero
    @State private var space: String?
    @State private var writer = Writer()
    @State private var offers: [Listing] = []
    @State private var places: [MKMapItem] = []
    @State private var busy = false
    @State private var fetching = ""
    /// Visuels enregistrés pendant l'essai : ceux que la carte n'emporte pas s'effacent à la fermeture.
    @State private var trials: Set<String> = []
    @State private var kept = ""
    @FocusState private var focus: Slot?
    private enum Slot: Hashable { case title, other, row(UUID) }

    var body: some View {
        GeometryReader { g in
            HStack(spacing: 0) {
                rail
                VStack(spacing: 0) {
                    ScrollView { form.padding(.horizontal, 34).padding(.top, 34).padding(.bottom, 20).frame(maxWidth: .infinity, alignment: .leading) }.scrollIndicators(.never).id(making)
                    foot
                }
                if g.size.width > 800 { preview }
            }
        }
        .frame(maxWidth: 1000, maxHeight: 640).foregroundStyle(Color.ink)
        .onAppear { space = model.space?.id; prepare(); shown = d.card(making, id, born); start() }
        // Le menu « Créer… » peut demander une autre nature pendant que l'atelier est ouvert.
        .onChange(of: model.panel) { _, p in if case .studio(let m) = p { making = m } }
        .onChange(of: making) { habit = making.rawValue; offers = []; places = []; clear(); prepare(); withAnimation(.glide) { shown = d.card(making, id, born) }; start() }
        // L'aperçu attend une pause : une couverture dessinée ne change pas à chaque lettre.
        .task(id: d) { try? await Task.sleep(for: .milliseconds(140)); guard !Task.isCancelled else { return }; let c = d.card(making, id, born); if c != shown { withAnimation(.settle) { shown = c } } }
        .task(id: "\(making.rawValue)|\(d.ask)|\(d.by)") { await search() }
        .task(id: d.url) { await peek() }
        .onDisappear { model.dresser = nil; NSColorPanel.shared.close(); for f in trials where f != kept { try? FileManager.default.removeItem(at: model.store.file(f)) } }
    }

    // MARK: Colonnes

    private var rail: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Créer").font(.voice(26)).italic().padding(.leading, 12).padding(.bottom, 14)
            ForEach(Making.allCases) { m in
                Button { making = m } label: {
                    HStack(spacing: 11) { Image(systemName: m.symbol).font(.system(size: 13)).foregroundStyle(making == m ? Color.flame : Color.soft).frame(width: 20); Text(m.rawValue); Spacer(minLength: 0) }
                        .font(.label(13.5, making == m ? .semibold : .medium)).foregroundStyle(making == m ? Color.ink : Color.soft).padding(.horizontal, 12).padding(.vertical, 8.5)
                        .background(making == m ? Color.raised : .clear, in: .rect(cornerRadius: 11, style: .continuous)).contentShape(.rect)
                }
                .buttonStyle(.row).accessibilityAddTraits(making == m ? .isSelected : [])
            }
            Spacer(minLength: 10)
            Button { model.panel = nil; model.pickFiles() } label: { HStack(spacing: 11) { Image(systemName: "paperclip").font(.system(size: 13)).frame(width: 20); Text("Un fichier…"); Spacer(minLength: 0) }.font(.label(13.5)).foregroundStyle(Color.soft).padding(.horizontal, 12).padding(.vertical, 8.5).contentShape(.rect) }.buttonStyle(.row)
        }
        .padding(18).padding(.top, 8).frame(width: 178).background(Color.wash.opacity(0.5))
    }
    private var preview: some View {
        let w: CGFloat = making == .film || making == .book ? 208 : 236, size = CGSize(width: w, height: min(430, TileMetrics.height(shown, w, face: face)))
        return VStack(spacing: 18) {
            Spacer(minLength: 0)
            Artwork(card: shown, size: size).frame(width: size.width, height: size.height).tilts(6)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
                .id("\(shown.kind.rawValue)\(shown.cover)\(shown.look)").transition(.scale(scale: 0.93).combined(with: .opacity))
                .allowsHitTesting(making != .palette)
            if let t = TileMetrics.caption(shown, minimal: false) { Text(t).font(.label(12.5)).foregroundStyle(Color.soft).lineLimit(1).frame(maxWidth: w) }
            Spacer(minLength: 0)
        }
        .frame(width: 300).frame(maxHeight: .infinity)
        .background { ZStack { Color.wash.opacity(0.35); RadialGradient(colors: [Tint(shown).vivid.color.opacity(0.2), .clear], center: .center, startRadius: 20, endRadius: 260) }.animation(.easeInOut(duration: 0.6), value: shown.colors) }
    }
    private var foot: some View {
        HStack(alignment: .bottom, spacing: 14) {
            TagField(tags: $d.tags)
            Spacer(minLength: 0)
            if !model.store.spaces.isEmpty {
                Menu {
                    Button("Aucun espace") { space = nil }
                    Divider()
                    ForEach(model.store.spaces) { s in Button(s.name) { space = s.id } }
                } label: { Text(model.store.spaces.first { $0.id == space }?.name ?? "Espace").font(.label(12.5)).foregroundStyle(space == nil ? Color.soft : Color.ink).lineLimit(1).padding(.horizontal, 13).padding(.vertical, 8).background(Color.wash.opacity(0.85), in: .capsule) }
                    .menuStyle(.button).buttonStyle(.pill).menuIndicator(.hidden).fixedSize().help("Ranger dans un espace")
            }
            Button("Garder", action: keep).buttonStyle(FlameButton()).keyboardShortcut(.return, modifiers: .command).disabled(!d.ready(making)).help("⌘↩")
        }
        .padding(.horizontal, 34).padding(.vertical, 18)
        .overlay(alignment: .top) { Rectangle().fill(Color.line.opacity(0.7)).frame(height: 0.7).padding(.horizontal, 34) }
    }

    // MARK: Formulaires

    @ViewBuilder private var form: some View {
        VStack(alignment: .leading, spacing: 24) {
            switch making {
            case .note:
                ZStack(alignment: .topLeading) {
                    if d.text.isEmpty { Text("Écris…").font(.voice(20)).italic().foregroundStyle(Color.faint).padding(.leading, 5).allowsHitTesting(false) }
                    PadView(writer: writer, text: d.text, code: false, face: face, size: 16, column: 9000, top: 0, focus: false, ink: NSColor(Color.ink), margin: 0).frame(minHeight: 380)
                }
                .overlay(alignment: .topLeading) { PromptMenu(writer: writer) }
                Text("« / » pour un titre, une liste, une image. « [[ » pour lier une carte.").font(.label(12)).foregroundStyle(Color.faint)
            case .list:
                headline
                VStack(alignment: .leading, spacing: 11) {
                    ForEach($d.rows) { $r in
                        HStack(spacing: 12) {
                            Check(done: false, size: 18)
                            TextField("", text: $r.text, prompt: Text("Élément").foregroundStyle(Color.faint)).textFieldStyle(.plain).font(.system(size: 15)).focused($focus, equals: .row(r.id))
                                .onSubmit { next(after: r.id) }
                                .onKeyPress(.delete) { guard r.text.isEmpty, d.rows.count > 1 else { return .ignored }; remove(r.id); return .handled }
                        }
                    }
                    Button { next(after: d.rows.last?.id) } label: { HStack(spacing: 12) { Image(systemName: "plus").font(.system(size: 11, weight: .bold)).frame(width: 18); Text("Ajouter").font(.label(13)) }.foregroundStyle(Color.soft).contentShape(.rect) }.buttonStyle(.word)
                }
            case .quote:
                Lines(text: $d.text, prompt: "La phrase à garder…", font: .voice(23), height: 190, bare: true).focused($focus, equals: .title)
                pair(("Qui l’a dite", signed, "Auteur"), ("Où", $d.source, "Livre, film, conversation…"))
                PillButton("Chercher une citation connue…", "text.magnifyingglass") { model.panel = .quotes(d.author.clean) }
            case .link:
                TextField("", text: $d.url, prompt: ghost(making.prompt)).textFieldStyle(.plain).font(.voice(28)).italic().focused($focus, equals: .title).onSubmit(keep)
                rule
                if busy { waiting("Je regarde cette page…") }
                else if !d.url.clean.isEmpty, d.url.looseURL == nil { Text("Cette adresse semble incomplète.").font(.label(13)).foregroundStyle(Color.soft) }
                line("Titre", $d.title, "Trouvé sur la page si tu le laisses vide")
            case .book, .film, .album:
                headline
                if making == .film { Picker("", selection: $d.series) { Text("Film").tag(false); Text("Série").tag(true) }.pickerStyle(.segmented).labelsHidden().fixedSize() }
                pair((making == .book ? "Auteur" : making == .film ? "Réalisation" : "Artiste", signed, "Facultatif"), ("Année", $d.year, "Facultatif"))
                covers
            case .recipe:
                headline
                pair(("Temps", $d.time, "45 min"), ("Pour", $d.people, "4 personnes"))
                VStack(alignment: .leading, spacing: 9) { Title("Ingrédients, un par ligne"); Lines(text: $d.ingredients, prompt: "200 g de farine", font: .system(size: 14.5), height: 108) }
                VStack(alignment: .leading, spacing: 9) { Title("Préparation, une étape par ligne"); Lines(text: $d.steps, prompt: "Mélanger la farine et le beurre.", font: .system(size: 14.5), height: 108) }
                PillButton(d.cover.isEmpty ? "Ajouter une photo…" : "Changer la photo…", "photo") { pick() }
            case .place:
                headline
                if busy, places.isEmpty { waiting("Je cherche…") }
                if !model.curious { Text("Active « Compléter en ligne » dans les réglages pour retrouver un lieu et son plan.").font(.label(13)).foregroundStyle(Color.soft) }
                VStack(alignment: .leading, spacing: 2) { ForEach(Array(places.enumerated()), id: \.offset) { _, p in PlaceRow(item: p, on: d.spot["Adresse"] == address(p)) { settle(p) } } }
            case .palette:
                headline
                PaletteBench(colors: $d.colors)
            case .code:
                headline
                line("Langage", $d.language, "Reconnu tout seul")
                PadView(writer: writer, text: d.text, code: true, face: .mono, size: 16, column: 9000, top: 14, focus: false, ink: NSColor(Color(hex: "#E4E6EF")), margin: 16).frame(height: 260).background(Color(hex: "#17181F"), in: .rect(cornerRadius: 12, style: .continuous))
            }
        }
        .animation(.settle, value: d.rows.count).animation(.settle, value: busy).animation(.settle, value: offers)
    }
    private var headline: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("", text: asked, prompt: ghost(making.prompt)).textFieldStyle(.plain).font(.voice(28)).italic().focused($focus, equals: .title).onSubmit { if making == .list { focus = d.rows.first.map { .row($0.id) } } else if making == .place, d.spot.isEmpty, let p = places.first { settle(p) } }
            rule
        }
    }
    private var asked: Binding<String> { Binding { d.title } set: { v in guard v != d.title else { return }; d.title = v; d.ask = v } }
    private var signed: Binding<String> { Binding { d.author } set: { v in guard v != d.author else { return }; d.author = v; d.by = v } }
    private var rule: some View { Rectangle().fill(focus == .title ? Color.flame.opacity(0.55) : Color.line).frame(height: 1).animation(.quick, value: focus) }
    private func ghost(_ s: String) -> Text { Text(s).font(.voice(28)).italic().foregroundStyle(Color.faint) }
    private func waiting(_ s: String) -> some View { HStack(spacing: 10) { ProgressView().controlSize(.small); Text(s).font(.voice(15)).italic().foregroundStyle(Color.soft) } }
    private func line(_ name: String, _ text: Binding<String>, _ prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Title(name)
            TextField("", text: text, prompt: Text(prompt).foregroundStyle(Color.faint)).textFieldStyle(.plain).font(.system(size: 14.5)).padding(.horizontal, 13).padding(.vertical, 10).background(Color.wash.opacity(0.6), in: .rect(cornerRadius: 11, style: .continuous)).accessibilityLabel(name)
        }
    }
    private func pair(_ a: (String, Binding<String>, String), _ b: (String, Binding<String>, String)) -> some View { HStack(spacing: 14) { line(a.0, a.1, a.2); line(b.0, b.1, b.2) } }

    // MARK: Couvertures

    /// Des résultats, comme dans une recherche : ils ne bougent que si l'on tape. En toucher un remplit la fiche.
    private var covers: some View {
        let ratio = making == .album ? 1.0 : 0.67, w = 98.0, h = w / ratio
        var drawn = d; drawn.cover = ""
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) { Title(making == .album ? "Pochettes" : making == .film ? "Affiches" : "Couvertures"); if busy { ProgressView().controlSize(.mini) } }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: w, maximum: w + 14), spacing: 13, alignment: .top)], alignment: .leading, spacing: 18) {
                ForEach(offers) { l in
                    choice(on: d.listing?.id == l.id && !d.own && (!d.cover.isEmpty || fetching == l.art), l.title, [l.kind == .song ? "Single" : "", l.author, l.facts["Année"] ?? ""].filter { !$0.isEmpty }.joined(separator: " · "), w, h) { d.chosen = true; d.guessed = false; take(l) } art: {
                        AsyncImage(url: URL(string: Cover.small(l.art)), transaction: .init(animation: .easeOut(duration: 0.25))) { p in if let i = p.image { i.resizable().aspectRatio(contentMode: .fill) } else { Color.wash } }
                            .overlay { if fetching == l.art { ZStack { Color.black.opacity(0.3); ProgressView().controlSize(.small) } } }
                    }
                    .transition(.opacity)
                }
                // Celle que Mind dessine. La toucher encore en propose une autre.
                choice(on: d.cover.isEmpty && fetching.isEmpty, "Dessinée par Mind", d.cover.isEmpty ? "Clique pour en changer" : "", w, h) {
                    withAnimation(.settle) { d.chosen = true; if d.cover.isEmpty { d.look += 1 } else { d.cover = ""; d.aspect = 1 } }
                } art: { DrawnCover(card: drawn.card(making, id, born), size: CGSize(width: w * 2.2, height: h * 2.2)).scaleEffect(1 / 2.2).frame(width: w, height: h) }
                choice(on: d.chosen && !d.cover.isEmpty && d.own, "Une image à toi", "Sur ce Mac", w, h, action: pick) { ZStack { Color.wash; Image(systemName: "photo.badge.plus").font(.system(size: 19)).foregroundStyle(Color.soft) } }
            }
            if !model.curious { Text("Active « Compléter en ligne » dans les réglages pour retrouver les vraies couvertures.").font(.label(12)).foregroundStyle(Color.soft) }
            else if d.ask.clean.count > 1, offers.isEmpty, !busy { Text("Rien trouvé pour ces mots. La fiche peut se remplir à la main.").font(.label(12.5)).foregroundStyle(Color.soft) }
        }
    }
    private func choice<A: View>(on: Bool, _ name: String, _ under: String, _ w: Double, _ h: Double, action: @escaping () -> Void, @ViewBuilder art: () -> A) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                art().frame(width: w, height: h).clipShape(.rect(cornerRadius: 6, style: .continuous)).shadow(color: .black.opacity(0.16), radius: 5, y: 3)
                    .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.flame, lineWidth: 2.2).padding(-4.5).opacity(on ? 1 : 0) }
                VStack(alignment: .leading, spacing: 1) { Text(name).font(.label(11.5, .semibold)).foregroundStyle(Color.ink).lineLimit(2, reservesSpace: false); if !under.isEmpty { Text(under).font(.label(10.5)).foregroundStyle(Color.soft).lineLimit(1) } }.multilineTextAlignment(.leading).frame(width: w, alignment: .leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(Pop()).help([name, under].filter { !$0.isEmpty }.joined(separator: " · ")).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
    /// `sure` : reconnue sans que personne n'ait cliqué. Le titre en cours de frappe n'est alors pas touché.
    private func take(_ l: Listing, sure: Bool = false) {
        withAnimation(.settle) {
            if !sure { d.title = l.title } else if l.title.folded == d.title.folded, d.title == d.title.lowercased() { d.title = l.title }
            d.listing = l; d.year = l.facts["Année"] ?? ""; d.series = l.kind == .series; d.author = l.author.isEmpty ? d.by : l.author; d.own = false
            fetching = l.art
        }
        let media = model.store.db.media
        Task {
            let art = await Catalog.picture(l.art, media: media)
            if let art { trials.insert(art.file); _ = await ImageBank.shared.load(art.file, 480) }
            guard fetching == l.art else { return }
            withAnimation(.settle) { fetching = ""; if let art { d.cover = art.file; d.aspect = art.aspect } }
            if art == nil { model.say("Cette couverture ne répond pas.") }
        }
    }
    private func pick() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.image]; p.prompt = "Choisir"
        if p.runModal() == .OK, let u = p.url, let data = try? Data(contentsOf: u) { wear(data) }
    }
    private func wear(_ data: Data) {
        guard let ext = data.imageExtension, let f = try? Store.keep(data, ext, in: model.store.db.media) else { model.say("Ce fichier n’est pas une image."); return }
        trials.insert(f); fetching = ""; d.chosen = true
        withAnimation(.settle) { d.cover = f; d.aspect = Eye.aspect(model.store.file(f)); d.own = true }
    }
    /// Retire l'œuvre choisie, avec ce qu'elle avait rempli. Une image à soi reste.
    private func release() {
        guard let l = d.listing else { return }
        if d.author == l.author { d.author = d.by }
        if d.year == l.facts["Année"] { d.year = "" }
        d.listing = nil; d.guessed = false; fetching = ""
        if !d.own { d.cover = ""; d.aspect = 1; d.chosen = false }
    }
    /// Une autre nature, une autre page : seuls les mots tapés restent.
    private func clear() {
        if d.listing != nil || !d.spot.isEmpty { d.title = d.ask }
        d.author = ""; d.by = ""; d.year = ""; d.series = false
        d.cover = ""; d.aspect = 1; d.listing = nil; d.spot = [:]; d.guessed = false; d.chosen = false; d.own = false; fetching = ""
    }

    // MARK: Recherches

    private func search() async {
        guard making.shelf || making == .place else { return }
        let title = d.ask.clean, author = d.by.clean
        // Les mots changent : la fiche reconnue trop tôt, ou qui n'a plus rien à voir, s'en va.
        if let l = d.listing, d.title == d.ask, d.guessed || !l.title.folded.contains(title.folded) && !title.folded.contains(l.title.folded) || title.isEmpty { withAnimation(.settle) { release() } }
        if making == .place, !d.spot.isEmpty, d.spot["Nom"] != d.title.clean { withAnimation(.settle) { d.spot = [:]; d.cover = ""; d.aspect = 1 } }
        guard title.count > 1, model.curious else { withAnimation(.settle) { offers = [] }; places = []; busy = false; return }
        try? await Task.sleep(for: .milliseconds(420)); guard !Task.isCancelled else { return }
        busy = true
        if making == .place {
            let r = MKLocalSearch.Request(); r.naturalLanguageQuery = title
            let found = (try? await MKLocalSearch(request: r).start())?.mapItems ?? []
            guard !Task.isCancelled else { return }
            withAnimation(.settle) { places = Array(found.prefix(6)) }
            // Le nom exact, en entier : c'est lui, inutile de le faire confirmer.
            if let p = places.first(where: { $0.name?.folded == title.folded }) { settle(p) }
        } else {
            let term = [title, author].filter { !$0.isEmpty }.joined(separator: " ")
            let found = making == .book ? await Catalog.search(term, .books) : making == .film ? await Catalog.films(title, translated: true) : await Catalog.search(term, .music)
            guard !Task.isCancelled else { return }
            withAnimation(.settle) { offers = Array(found.filter { !$0.art.isEmpty }.prefix(24)) }
            // L'œuvre est sûre : sa couverture se pose toute seule.
            if !d.chosen, d.cover.isEmpty, let l = Catalog.sure(found, title, author) { d.guessed = true; take(l, sure: true) }
        }
        busy = false
    }
    private func peek() async {
        guard making == .link, let url = d.url.looseURL else { busy = false; return }
        try? await Task.sleep(for: .milliseconds(450)); guard !Task.isCancelled else { return }
        busy = true
        var probe = Card(.site); probe.url = url.absoluteString
        let seen = await Links.glimpse(probe, media: model.store.db.media)
        if let art = seen?.art { trials.insert(art.file); _ = await ImageBank.shared.load(art.file, 480) }
        guard !Task.isCancelled else { return }
        busy = false
        withAnimation(.settle) { if d.title.isEmpty, let t = seen?.title { d.title = t }; d.cover = seen?.art?.file ?? ""; d.aspect = seen?.art?.aspect ?? 1 }
    }
    private func address(_ p: MKMapItem) -> String { (p.address?.fullAddress ?? "").replacingOccurrences(of: "\n", with: ", ") }
    private func settle(_ p: MKMapItem) {
        let point = p.location.coordinate, name = p.name ?? d.title
        withAnimation(.settle) { d.title = name; d.spot = ["Nom": name.clean, "Adresse": address(p), "lat": "\(point.latitude)", "lon": "\(point.longitude)"].merging(Links.told(p)) { mine, _ in mine } }
        Task { if let art = await Links.map(point, model.store.db.media) { trials.insert(art.file); _ = await ImageBank.shared.load(art.file, 480); if d.spot["lat"] == "\(point.latitude)" { withAnimation(.settle) { d.cover = art.file; d.aspect = art.aspect } } } }
    }

    // MARK: Gestes

    private func start() {
        guard [.note, .code].contains(making) else { DispatchQueue.main.async { focus = .title }; return }
        // La feuille de texte est une vue AppKit : elle prend la main dès qu'elle a rejoint la fenêtre.
        Task { for _ in 0..<12 { if let p = writer.pad, let w = p.window { w.makeFirstResponder(p); return }; try? await Task.sleep(for: .milliseconds(30)) } }
    }
    private func prepare() {
        writer.connect(model)
        writer.change = { d.text = $0 }
        writer.submit = keep
        // Une image lâchée pendant que l'atelier est ouvert habille la carte en préparation.
        model.dresser = making.shelf || making == .recipe ? { wear($0) } : nil
    }
    private func next(after row: UUID?) {
        // Une ligne vide en fin de liste suffit : Entrée n'en empile pas d'autres.
        if let last = d.rows.last, last.text.isEmpty { focus = .row(last.id); return }
        let new = Draft.Row(), at = d.rows.firstIndex { $0.id == row } ?? d.rows.count - 1
        d.rows.insert(new, at: at + 1)
        DispatchQueue.main.async { focus = .row(new.id) }
    }
    private func remove(_ row: UUID) {
        guard let i = d.rows.firstIndex(where: { $0.id == row }) else { return }
        d.rows.remove(at: i); let near = d.rows[max(0, i - 1)].id
        DispatchQueue.main.async { focus = .row(near) }
    }
    private func keep() {
        guard d.ready(making), kept.isEmpty else { return }
        var card = d.card(making, id, born)
        card.facts["Nom"] = nil; card.created = Date(); card.touched = card.created
        kept = card.cover.isEmpty ? "-" : card.cover
        let from = frame.width > 1 ? frame : nil
        model.welcome(space)
        if making == .link { model.keeper.keep(page: card, space: space, from: from) }
        else if d.listing != nil { model.keeper.adopt(card, space: space, from: from) }
        else { model.keeper.admit(card, space, from: from) }
    }
}

// MARK: Pièces

/// Plusieurs lignes, avec un texte d'attente.
private struct Lines: View {
    @Binding var text: String
    let prompt: String, font: Font, height: CGFloat
    var bare = false
    var body: some View {
        TextEditor(text: $text).font(font).scrollContentBackground(.hidden).scrollIndicators(.never).lineSpacing(3)
            .background(alignment: .topLeading) { if text.isEmpty { Text(prompt).font(font).italic(bare).foregroundStyle(Color.faint).padding(.leading, 5).allowsHitTesting(false) } }
            .padding(bare ? 0 : 11).frame(height: height).background(Color.wash.opacity(bare ? 0 : 0.6), in: .rect(cornerRadius: 12, style: .continuous)).padding(.leading, bare ? -5 : 0)
    }
}

private struct PlaceRow: View {
    let item: MKMapItem, on: Bool, go: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: go) {
            HStack(spacing: 13) {
                Image(systemName: on ? "mappin.circle.fill" : "mappin.circle").font(.system(size: 20, weight: .light)).foregroundStyle(on || hover ? Color.flame : Color.soft)
                VStack(alignment: .leading, spacing: 2) { Text(item.name ?? "").font(.label(13.5, .semibold)); Text((item.address?.fullAddress ?? "").replacingOccurrences(of: "\n", with: ", ")).font(.label(12)).foregroundStyle(Color.soft) }.lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 9).background(Color.wash.opacity(on ? 0.9 : hover ? 0.5 : 0), in: .rect(cornerRadius: 12, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(.own).padding(.horizontal, -12).onHover { h in withAnimation(.quick) { hover = h } }
    }
}

struct TagField: View {
    @Binding var tags: [String]
    @Environment(Model.self) private var model
    @State private var typed = ""
    var body: some View {
        let w = typed.folded.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        let ideas = w.isEmpty ? [] : model.store.tagCounts.map(\.tag).filter { t in t.folded.hasPrefix(w) && !tags.contains { $0.folded == t.folded } }.prefix(3)
        Flow {
            ForEach(tags, id: \.self) { t in TagPill(text: t, mine: true) { withAnimation(.settle) { tags.removeAll { $0 == t } } } }
            TextField("", text: $typed, prompt: Text("+ Tag").foregroundStyle(Color.soft)).textFieldStyle(.plain).font(.label(12.5)).frame(width: 90, height: 16).padding(.horizontal, 12).padding(.vertical, 7).overlay(Capsule().strokeBorder(Color.line, style: StrokeStyle(lineWidth: 1, dash: typed.isEmpty ? [4, 3] : [])))
                .onSubmit { add(typed) }.onChange(of: typed) { _, v in if v.hasSuffix(",") { add(String(v.dropLast())) } }
            ForEach(Array(ideas), id: \.self) { t in Button { add(t) } label: { Text(t).font(.label(12)).foregroundStyle(Color.flame).padding(.horizontal, 10).padding(.vertical, 6).background(Color.flame.opacity(0.1), in: .capsule) }.buttonStyle(.word) }
        }
        .onDisappear { typed = "" }
    }
    private func add(_ raw: String) {
        let t = raw.replacingOccurrences(of: "#", with: "").clean; typed = ""
        if !t.isEmpty, !tags.contains(where: { $0.folded == t.folded }) { withAnimation(.settle) { tags.append(t) } }
    }
}

/// Les couleurs se tapent, se choisissent dans la roue, se prélèvent à l'écran ou se tirent d'une image.
private struct PaletteBench: View {
    @Binding var colors: [String]
    @State private var hot: Int?
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                ForEach(Array(colors.enumerated()), id: \.offset) { i, hex in
                    VStack(spacing: 8) {
                        Button { Wheel.shared.open(hex) { new in if colors.indices.contains(i) { colors[i] = new } } } label: { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(hex: hex)).overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.ink.opacity(0.08), lineWidth: 0.8)).frame(height: 104) }.buttonStyle(.word).help("Changer cette couleur")
                            .overlay(alignment: .topTrailing) { if hot == i, colors.count > 1 { Button { withAnimation(.settle) { _ = colors.remove(at: i) } } label: { Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold)).foregroundStyle(Color.ink).frame(width: 20, height: 20).background(Color.paper, in: .circle) }.buttonStyle(.word).padding(7).help("Retirer") } }
                        HexField(hex: hex) { new in if colors.indices.contains(i) { withAnimation(.settle) { colors[i] = new } } }
                    }
                    .onHover { h in withAnimation(.quick) { hot = h ? i : hot == i ? nil : hot } }
                }
            }
            Flow {
                if colors.count < 8 { PillButton("Ajouter", "plus") { var l = Lab(hex: colors.last ?? "#F2643A"); l = Lab(l: min(0.9, max(0.3, l.l > 0.6 ? l.l - 0.18 : l.l + 0.18)), c: max(0.07, l.chroma), h: l.hue + 0.7); withAnimation(.settle) { colors.append(l.hex) } } }
                PillButton("Pipette", "eyedropper") { NSColorSampler().show { c in if let c, let h = Wheel.hex(c) { DispatchQueue.main.async { withAnimation(.settle) { if colors.count < 8 { colors.append(h) } else { colors[colors.count - 1] = h } } } } } }
                PillButton("Depuis une image…", "photo") { let p = NSOpenPanel(); p.allowedContentTypes = [.image]; p.prompt = "Choisir"; if p.runModal() == .OK, let u = p.url { Task { let found = await Task.detached { Eye.look(u, deep: .colors).colors }.value; if !found.isEmpty { withAnimation(.settle) { colors = Array(found.prefix(6)) } } } } }
                PillButton("Au hasard", "dice") { withAnimation(.settle) { colors = Tint.house.filter { $0 != colors }.randomElement() ?? colors } }
            }
        }
    }
}
private struct HexField: View {
    let hex: String, set: (String) -> Void
    @State private var typed = ""
    var body: some View {
        TextField("", text: $typed).textFieldStyle(.plain).font(.label(11.5)).foregroundStyle(Color.soft).multilineTextAlignment(.center)
            .onAppear { typed = hex }.onChange(of: hex) { typed = hex }.onSubmit(check).onChange(of: typed) { if typed.count == 7 { check() } }
    }
    private func check() { let t = typed.clean, h = (t.hasPrefix("#") ? t : "#" + t).hexCodes; if let one = h?.first { if one != hex { set(one) } } }
}
/// La roue des couleurs de macOS.
private final class Wheel: NSObject {
    static let shared = Wheel()
    private var pick: (String) -> Void = { _ in }
    static func hex(_ c: NSColor) -> String? { c.usingColorSpace(.sRGB).map { Lab(r: $0.redComponent, g: $0.greenComponent, b: $0.blueComponent).hex } }
    @MainActor func open(_ hex: String, _ pick: @escaping (String) -> Void) {
        let p = NSColorPanel.shared
        p.setTarget(nil); p.showsAlpha = false; p.color = NSColor(Color(hex: hex)); self.pick = pick
        p.setTarget(self); p.setAction(#selector(changed)); p.orderFront(nil)
    }
    @MainActor @objc private func changed(_ p: NSColorPanel) { if let h = Self.hex(p.color) { pick(h) } }
}

/// Toujours à portée, en bas de la fenêtre.
struct CreateButton: View {
    @Environment(Model.self) private var model
    @AppStorage("making") private var habit = Making.note.rawValue
    @State private var hover = false
    var body: some View {
        Button { model.panel = .studio(Making(rawValue: habit) ?? .note) } label: {
            HStack(spacing: 9) {
                Image(systemName: "plus").font(.system(size: 15, weight: .bold)).rotationEffect(.degrees(hover ? 90 : 0))
                Text("Créer").font(.label(14, .semibold))
            }
            .foregroundStyle(.white).padding(.leading, 17).padding(.trailing, 21).frame(height: 44).background(Color.flame, in: .capsule).contentShape(.capsule)
            .shadow(color: Color.flame.opacity(hover ? 0.45 : 0.25), radius: hover ? 18 : 10, y: hover ? 8 : 5).scaleEffect(hover ? 1.04 : 1)
        }
        .buttonStyle(.own).onHover { h in withAnimation(.settle) { hover = h } }.help("Créer une carte  ⌥⌘N").padding(.trailing, 32).padding(.bottom, 28)
    }
}
