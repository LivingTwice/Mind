import SwiftUI
import UniformTypeIdentifiers
import Vision

extension Cloud {
    /// Où en est la synchronisation, en une phrase.
    var phrase: String {
        switch state {
        case .off: "La synchronisation est coupée."
        case .absent: "iCloud Drive n’est pas activé sur ce Mac."
        case .trouble(let t): t + "."
        case .moving(let n): n == 1 ? "Un élément en route." : "\(n) éléments en route."
        case .calm: "Tout est à jour."
        }
    }
    var symbol: String { switch state { case .off, .absent: "icloud.slash"; case .trouble: "exclamationmark.icloud"; case .moving: "arrow.trianglehead.2.clockwise.rotate.90.icloud"; case .calm: "checkmark.icloud" } }
}

extension Profile {
    static let shapes = [("cercle", "Cercle"), ("galet", "Galet"), ("arche", "Arche")]
    static func outline(_ shape: String) -> AnyInsettableShape {
        switch shape { case "galet": .init(RoundedRectangle(cornerRadius: 1000, style: .continuous), ratio: 0.32); case "arche": .init(Gate(), ratio: 0); default: .init(Circle(), ratio: 0) }
    }
    /// Une porte : le haut d'une arche du signe de Mind, un sol à peine arrondi.
    struct Gate: InsettableShape {
        var inset: CGFloat = 0
        func path(in b: CGRect) -> Path { let b = b.insetBy(dx: inset, dy: inset), r = b.width / 2, k = b.width * 0.14; return Path(roundedRect: b, cornerRadii: .init(topLeading: r, bottomLeading: k, bottomTrailing: k, topTrailing: r)) }
        func inset(by a: CGFloat) -> Gate { Gate(inset: inset + a) }
    }
    /// Une forme parmi d'autres, dont le contour se trace aussi. `ratio` : arrondi en part du côté.
    struct AnyInsettableShape: InsettableShape {
        private let draw: @Sendable (CGRect) -> Path
        private var inset: CGFloat = 0
        init<S: InsettableShape>(_ s: S, ratio: CGFloat) { draw = { b in ratio > 0 ? Path(roundedRect: b, cornerRadius: b.width * ratio, style: .continuous) : s.path(in: b) } }
        func path(in b: CGRect) -> Path { draw(b.insetBy(dx: inset, dy: inset)) }
        func inset(by a: CGFloat) -> Self { var c = self; c.inset += a; return c }
    }
    /// Une photo recadrée au carré, autour du visage s'il y en a un.
    nonisolated static func crop(_ data: Data) -> Data? {
        let spot = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString); defer { try? FileManager.default.removeItem(at: spot) }
        guard (try? data.write(to: spot)) != nil, let image = Eye.thumbnail(spot, 2000) else { return nil }
        let w = CGFloat(image.width), h = CGFloat(image.height), short = min(w, h)
        var box = CGRect(x: (w - short) / 2, y: (h - short) / 2, width: short, height: short)
        let faces = VNDetectFaceRectanglesRequest(); try? VNImageRequestHandler(cgImage: image).perform([faces])
        if let f = faces.results?.max(by: { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height })?.boundingBox {
            let side = min(short, max(f.width * w, f.height * h) * 2.3), x = f.midX * w, y = (1 - f.midY) * h
            box = CGRect(x: min(max(0, x - side / 2), w - side), y: min(max(0, y - side * 0.48), h - side), width: side, height: side)
        }
        guard let cut = image.cropping(to: box.integral) else { return nil }
        let out = NSMutableData()
        guard let d = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(d, cut, [kCGImageDestinationLossyCompressionQuality: 0.9, kCGImageDestinationImageMaxPixelSize: 900] as CFDictionary)
        return CGImageDestinationFinalize(d) ? out as Data : nil
    }
}

/// Le portrait : une photo, ou l'initiale sur les couleurs de ce que l'on garde.
struct Portrait: View {
    var profile: Profile, side: CGFloat
    @Environment(Model.self) private var model
    var body: some View {
        let form = Profile.outline(profile.shape), hues = model.store.hues
        ZStack {
            if profile.face.isEmpty {
                MeshGradient(width: 3, height: 3, points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.42, 0.56], [1, 0.5], [0, 1], [0.5, 1], [1, 1]], colors: [0, 0, 1, 3, 0, 1, 3, 2, 2].map { hues[$0 % hues.count].color }, smoothsColors: true)
                Text(profile.initial).font(.voice(side * 0.5, .medium)).foregroundStyle(.white).shadow(color: .black.opacity(0.22), radius: side * 0.03, y: side * 0.01).offset(y: profile.shape == "arche" ? side * 0.03 : 0)
            } else { Picture(file: profile.face, side: max(side, 160)).id(profile.face) }
        }
        .frame(width: side, height: side).clipShape(form).overlay(form.strokeBorder(.white.opacity(0.18), lineWidth: max(0.7, side / 150)))
    }
}

extension Store {
    /// Quatre couleurs qui résument tout ce qui est gardé : les teintes les plus fréquentes, assez profondes pour porter une lettre blanche.
    var hues: [Lab] {
        var bins: [Int: (n: Int, l: Lab)] = [:]
        for c in cards.values where c.deleted == nil && !c.colors.isEmpty {
            let v = Tint(c).vivid; guard v.chroma > 0.05 else { continue }
            let k = Int((v.hue + .pi) / (2 * .pi) * 10), old = bins[k]
            bins[k] = (n: (old?.n ?? 0) + 1, l: old.map { $0.l.chroma >= v.chroma ? $0.l : v } ?? v)
        }
        let best = bins.sorted { ($0.value.n, $0.key) > ($1.value.n, $1.key) }.prefix(4).map { b in b.value.l.lit(min(0.66, max(0.5, b.value.l.l)), chroma: min(1, 0.16 / max(0.01, b.value.l.chroma))) }
        // Rangées par teinte : deux voisines se fondent sans virer au brun.
        return best.count > 1 ? best.sorted { $0.hue < $1.hue } : ["#E9683C", "#D9489A", "#6E4FD0", "#E9A23B"].map(Lab.init(hex:))
    }
}

/// Le profil : un nom, une phrase, un visage, une couleur. Tout s'enregistre à mesure, et suit la personne sur ses autres Macs.
struct ProfileView: View {
    @Environment(Model.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var draft = Profile()
    @State private var over = false
    @FocusState private var naming: Bool
    var body: some View {
        let known = model.profile.exists, dark = scheme == .dark
        HStack(spacing: 0) {
            VStack(spacing: 20) {
                Spacer(minLength: 0)
                Button(action: choose) {
                    Portrait(profile: draft, side: 164)
                        .overlay { Profile.outline(draft.shape).fill(.black.opacity(over ? 0.34 : 0)); if over { Image(systemName: "camera.fill").font(.system(size: 24, weight: .medium)).foregroundStyle(.white).transition(.opacity) } }
                        .shadow(color: .black.opacity(0.2), radius: 26, y: 14).contentShape(Profile.outline(draft.shape))
                }
                .buttonStyle(.own).onHover { h in withAnimation(.quick) { over = h } }.help("Choisir une photo, ou en déposer une ici").accessibilityLabel("Choisir une photo")
                HStack(spacing: 4) {
                    ForEach(Profile.shapes, id: \.0) { id, name in
                        Button { withAnimation(.settle) { draft.shape = id } } label: {
                            Profile.outline(id).strokeBorder(draft.shape == id ? Color.ink : Color.ink.opacity(0.4), lineWidth: draft.shape == id ? 2.4 : 1.6).frame(width: 18, height: 18).frame(width: 34, height: 34).contentShape(.circle)
                        }
                        .buttonStyle(.word).help(name).accessibilityLabel(name)
                    }
                }
                Button("Retirer la photo") { withAnimation(.glide) { draft.face = "" } }.buttonStyle(.word).font(.label(12)).foregroundStyle(Color.soft).opacity(draft.face.isEmpty ? 0 : 1).disabled(draft.face.isEmpty)
                Spacer(minLength: 0)
            }
            .frame(width: 270).frame(maxHeight: .infinity)
            .background { Ambient(colors: model.store.hues.prefix(2).map { $0.lit(dark ? 0.3 : 0.87, chroma: dark ? 0.5 : 0.42).color }, speed: 0.5) }
            VStack(alignment: .leading, spacing: 0) {
                TextField("Ton nom", text: $draft.name).textFieldStyle(.plain).font(.voice(34, .medium)).focused($naming).onSubmit(finish)
                TextField("Une phrase qui te ressemble", text: $draft.line).textFieldStyle(.plain).font(.voice(17)).italic().foregroundStyle(Color.soft).onSubmit(finish).padding(.top, 6)
                Title("Ta couleur").padding(.top, 30)
                HStack(spacing: 11) {
                    ForEach(Accent.all, id: \.id) { a in
                        Button { withAnimation(.settle) { draft.accent = a.id } } label: {
                            Circle().fill(Color.pair(a.light, a.dark)).frame(width: 22, height: 22).padding(4).overlay(Circle().strokeBorder(Color.ink.opacity(draft.accent == a.id ? 0.75 : 0), lineWidth: 1.6)).contentShape(.circle)
                        }
                        .buttonStyle(.word).help(a.name).accessibilityLabel(a.name)
                    }
                }
                .padding(.top, 10).padding(.leading, -4)
                Title("Ton esprit").padding(.top, 30)
                Text(sum).font(.label(14)).lineSpacing(4).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                let tags = model.store.ownTags.prefix(4)
                if !tags.isEmpty {
                    HStack(spacing: 14) { ForEach(tags, id: \.tag) { t in Button { model.panel = nil; withAnimation(.glide) { model.page = .all; model.query = Query.parse("#" + t.tag) } } label: { Text("#" + t.tag).font(.label(13, .semibold)).foregroundStyle(Color.flame).lineLimit(1) }.buttonStyle(.word).help("Voir ces cartes") } }.padding(.top, 10)
                }
                Spacer(minLength: 24)
                HStack(spacing: 18) {
                    Button { model.tab = "iCloud"; model.panel = .settings } label: { HStack(spacing: 7) { Image(systemName: model.cloud.symbol); Text(model.cloud.phrase) }.font(.label(12.5)).foregroundStyle(Color.soft).contentShape(.rect) }.buttonStyle(.word).help("Réglages d’iCloud")
                    Spacer(minLength: 0)
                    if known { Button("Effacer", action: erase).buttonStyle(.word).font(.label(13)).foregroundStyle(Color.soft).help("Effacer le profil. Tes cartes restent.") }
                    Button(known ? "Terminé" : "Créer", action: finish).keyboardShortcut(.defaultAction).buttonStyle(FlameButton()).disabled(draft.name.clean.isEmpty)
                }
            }
            .padding(.horizontal, 36).padding(.top, 38).padding(.bottom, 28)
        }
        .foregroundStyle(Color.ink).frame(width: 760, height: 470)
        .onAppear {
            draft = model.profile
            if !known { draft.name = NSFullUserName().split(separator: " ").first.map(String.init) ?? ""; naming = true }
            model.dresser = { wear($0) }
        }
        .onChange(of: draft) { _, d in Accent.shared.name = d.accent; if model.profile.exists, !d.name.clean.isEmpty { model.profile = d } }
        .onChange(of: model.profile) { _, p in if p != draft, p.exists { withAnimation(.glide) { draft = p } } }
        .onDisappear { model.dresser = nil; Accent.shared.name = model.profile.accent }
    }
    /// « 214 cartes et 6 espaces depuis le 3 mars 2026. Surtout des livres, des images et des notes. »
    private var sum: String {
        let all = model.store.alive.filter { !$0.example }, rooms = model.store.spaces.filter { !$0.id.hasPrefix("example-") }.count
        guard let first = all.map(\.created).min() else { return "Encore vide. Ta première carte ouvrira le bal." }
        let day = first.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "fr_FR")))
        let kinds = Dictionary(grouping: all, by: \.kind).sorted { ($0.value.count, $0.key.rawValue) > ($1.value.count, $1.key.rawValue) }.prefix(3).map { $0.key == .pdf ? "PDF" : $0.key.plural.lowercased() }
        let list = kinds.count > 1 ? kinds.dropLast().joined(separator: ", ") + " et " + kinds.last! : kinds.first ?? ""
        return "\(all.count) carte\(all.count > 1 ? "s" : "")\(rooms > 0 ? " et \(rooms) espace\(rooms > 1 ? "s" : "")" : "") depuis le \(day).\nLe plus souvent : \(list)."
    }
    private func choose() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.image]; p.prompt = "Choisir"
        if p.runModal() == .OK, let u = p.url, let d = try? Data(contentsOf: u) { wear(d) }
    }
    private func wear(_ data: Data) {
        let media = model.store.db.media
        Task {
            guard let name = await Task.detached(operation: { Profile.crop(data).flatMap { try? Store.keep($0, "jpg", in: media) } }).value else { model.say("Cette image ne s’ouvre pas."); return }
            withAnimation(.glide) { draft.face = name }
        }
    }
    private func finish() {
        guard !draft.name.clean.isEmpty else { return }
        if !model.profile.exists { draft.since = Date(); model.say("Bonjour \(draft.first).") }
        model.profile = draft; model.panel = nil
    }
    private func erase() {
        let old = model.profile
        model.panel = nil; withAnimation(.glide) { model.profile = Profile() }
        model.say("Profil effacé. Tes cartes restent.") { model.profile = old }
    }
}

/// Le visage dans la marge. Sans profil, une invitation à en créer un.
struct FaceButton: View {
    @Environment(Model.self) private var model
    @State private var hover = false
    var body: some View {
        if model.profile.exists {
            Button { model.panel = .profile } label: { Portrait(profile: model.profile, side: 30).scaleEffect(hover ? 1.1 : 1).frame(width: 34, height: 34).contentShape(.circle) }
                .buttonStyle(.own).onHover { h in withAnimation(.settle) { hover = h } }.help(model.profile.name).accessibilityLabel("Ton profil")
        } else { RailButton("person.crop.circle", "Créer ton profil") { model.panel = .profile } }
    }
}
