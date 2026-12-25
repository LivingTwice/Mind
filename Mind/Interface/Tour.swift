import SwiftUI

/// Une étape de la visite : ce que l'on peut faire, et ce que l'on y gagne.
enum Stop: Int, CaseIterable, Identifiable {
    case hello, keep, know, find, back, use, yours
    var id: Int { rawValue }

    /// Un geste ou une façon de faire, montré à droite quand on le choisit.
    struct Choice { var cap = ""; var symbol = ""; let name: String; let says: String }

    var name: String { ["Bienvenue", "Garder", "Reconnaître", "Retrouver", "Redécouvrir", "S’en servir", "Chez toi"][rawValue] }
    var title: String {
        switch self {
        case .hello: "Bienvenue dans Mind."
        case .keep: "Garde sans t’arrêter."
        case .know: "Mind comprend ce que c’est."
        case .find: "Cherche comme tu te souviens."
        case .back: "Ce que tu gardes revient."
        case .use: "Lis, écoute, écris. Ici même."
        case .yours: "Tout reste chez toi."
        }
    }
    var lead: String {
        switch self {
        case .hello: "Une photo, un article, un livre, une idée : garde ce qui te plaît. Mind reconnaît ce que c’est, le range, et te le rend quand tu y repenses.\n\nVoici comment, en deux minutes."
        case .keep: "Cinq gestes, depuis n’importe quelle app. Un seul suffit pour commencer."
        case .know: "Titre, auteur, couleurs et tags arrivent seuls, et chaque chose devient un objet : un livre se tient comme un livre."
        case .find: "Tape n’importe où dans la grille. Elle ne montre plus que ce qui répond."
        case .back: "Rien ne dort au fond d’un dossier. Trois façons de retomber dessus sans chercher."
        case .use: "Une carte n’est pas un lien vers ailleurs : elle s’ouvre et l’on s’en sert."
        case .yours: ""
        }
    }
    var gain: String {
        switch self {
        case .hello: "Tu n’as plus à te demander où tu l’as mis."
        case .keep: "Deux secondes, et tu reprends où tu en étais."
        case .know: "Aucun dossier à créer, rien à remplir. Et ce que tu corriges n’est jamais défait."
        case .find: "Une couleur ou un mot suffit. Tu n’as plus à retenir où c’était."
        case .back: "Tes trouvailles se répondent, et te redonnent des idées."
        case .use: "Tu passes de ce que tu gardes à ce que tu en fais, sans changer d’app."
        case .yours: "Tout s’exporte quand tu veux, en fichiers que d’autres apps savent lire."
        }
    }
    var choices: [Choice] {
        switch self {
        case .keep: [
            .init(cap: "⌃⌥M", name: "La barre", says: "Écris, colle ou lâche ce que tu veux. Elle s’ouvre par-dessus l’app où tu es."),
            .init(cap: "Glisser", name: "Le nid", says: "Fais glisser une image, un lien ou un fichier : une place s’ouvre en haut de l’écran."),
            .init(cap: "⌃⌥G", name: "La sélection", says: "Le passage surligné, la page ouverte ou les fichiers choisis. macOS demande ton accord la première fois."),
            .init(cap: "⌃⌥S", name: "Un morceau d’écran", says: "Trace un cadre. Mind lit aussi le texte qui s’y trouve. macOS demande ton accord la première fois."),
            .init(cap: "Un clic", name: "Le navigateur", says: "L’extension garde la page avec son texte, à relire sans réseau. Elle s’installe dans Réglages › Capture.")]
        case .know: [
            .init(symbol: "link", name: "Un lien", says: "Une page de librairie devient le livre, une page de film son affiche, une page de disque la pochette."),
            .init(symbol: "photo", name: "Une photo", says: "« IMG_4031 » prend le nom de ce qu’elle montre. Tout se passe sur le Mac."),
            .init(symbol: "quote.opening", name: "Une phrase", says: "Une phrase et son auteur deviennent une citation. Un texte devient une note.")]
        case .find: [
            .init(cap: "orange", name: "Une couleur", says: "Tout ce qui la porte : images, pochettes, couvertures."),
            .init(cap: "livres", name: "Une sorte de chose", says: "Livres, films, recettes, citations, notes…"),
            .init(cap: "#musique", name: "Un tag", says: "Ceux que Mind a posés, et les tiens."),
            .init(cap: "aube", name: "Un mot", says: "Dans un titre, une phrase, un article, et même écrit dans une image.")]
        case .back: [
            .init(symbol: "circle.dashed", name: "Les espaces", says: "Une recherche devient un espace. Les prochaines cartes qui y répondent s’y rangent seules."),
            .init(symbol: "leaf", name: "Sérendipité", says: "Une promenade parmi ce que tu avais oublié. Tu gardes, ou tu laisses partir."),
            .init(symbol: "sparkles.rectangle.stack", name: "Même vibe", says: "Depuis une image, toutes celles qui partagent son ambiance, ses couleurs ou son sujet.")]
        case .use: [
            .init(symbol: "book", name: "Lire", says: "Les articles sans publicité, les EPUB et les PDF. La page reprend où tu l’as laissée."),
            .init(symbol: "play", name: "Écouter", says: "Un album en entier, sans compte, par le lecteur de YouTube."),
            .init(symbol: "text.cursor", name: "Écrire", says: "Une note se met en forme pendant que tu tapes. Elle peut devenir un livre, un mémoire, une thèse.")]
        default: []
        }
    }
    /// La lumière de la scène.
    var hues: [String] {
        switch self {
        case .hello: ["#F2643A", "#F6A74B", "#A78BEA", "#EE86B7"]
        case .keep: ["#F6A74B", "#F2643A", "#F3D56B", "#EE86B7"]
        case .know: ["#4FA88A", "#8CB7F2", "#F3D56B", "#6CC3B0"]
        case .find: ["#4E8CF0", "#8CB7F2", "#A78BEA", "#6CC3D8"]
        case .back: ["#8A70F0", "#EE86B7", "#A78BEA", "#F6A74B"]
        case .use: ["#D8703F", "#F3D56B", "#EE86B7", "#F6A74B"]
        case .yours: ["#5BA66B", "#8CB7F2", "#F3D56B", "#6CC3B0"]
        }
    }
}

/// La visite : ce que Mind sait faire, montré avec de vraies cartes. Elle s'ouvre seule à la toute première ouverture, puis attend dans le menu Aide.
struct TourView: View {
    @Environment(Model.self) private var model
    @Environment(\.colorScheme) private var scheme
    /// Menée au bout, ou quittée pour essayer quelque chose : inutile de dire où la retrouver.
    @State private var done = false

    var body: some View {
        let stop = model.stop, dark = scheme == .dark
        ZStack {
            HStack(spacing: 0) {
                Color.canvas.frame(minWidth: Self.narrow, maxWidth: Self.column)
                Ambient(colors: stop.hues.map { Lab(hex: $0).lit(dark ? 0.28 : 0.87, chroma: dark ? 0.4 : 0.62).color }, speed: 0.7, fade: 0.9)
            }
            TourPage(stop: stop, leave: leave).id(stop)
                .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.34).delay(0.12)), removal: .opacity.animation(.easeIn(duration: 0.13))))
        }
        // Le chemin reste en place pendant que les étapes passent.
        .overlay(alignment: .bottom) { HStack(spacing: 0) { path(stop).padding(.horizontal, 30).padding(.bottom, 26).frame(minWidth: Self.narrow, maxWidth: Self.column); Color.clear.frame(maxWidth: .infinity, maxHeight: 1) } }
        .overlay(alignment: .topTrailing) { GlassDot("xmark", "Fermer la visite  esc", size: 32) { model.panel = nil }.padding(16) }
        // Aussi grande que la fenêtre le permet, jamais plus.
        .frame(minWidth: 600, idealWidth: 1020, maxWidth: 1020, minHeight: 460, idealHeight: 640, maxHeight: 640)
        .onAppear { model.toured() }
        .onDisappear { if !done, model.panel == nil { model.say("La visite t’attend dans le menu Aide.") } }
    }
    /// La colonne des mots : sa place habituelle, et la plus étroite où les boutons tiennent encore.
    static let column: CGFloat = 400, narrow: CGFloat = 372

    /// Où l'on en est, et comment avancer. Les flèches du clavier font de même.
    private func path(_ stop: Stop) -> some View {
        HStack(spacing: 0) {
            ForEach(Stop.allCases) { s in Bead(stop: s, on: s == stop) { model.tour(to: s) } }
            Spacer(minLength: 6)
            Button(stop == .hello ? "Plus tard" : "Retour") { if stop == .hello { model.panel = nil } else { model.tour(-1) } }
                .buttonStyle(.word).font(.label(13, .semibold)).foregroundStyle(Color.soft).fixedSize().padding(.trailing, 14)
            Button(stop == .hello ? "Commencer" : stop == .yours ? "Entrer" : "Continuer") { if stop == .yours { leave {} } else { model.tour(1) } }
                .buttonStyle(FlameButton()).keyboardShortcut(.defaultAction).fixedSize()
        }
        .padding(.leading, -4)
    }
    private func leave(_ then: () -> Void) { done = true; model.panel = nil; model.tour(to: .hello); then() }
}

/// Une perle du chemin. Elle grossit sous le pointeur : à sa taille de repos, elle serait difficile à viser.
private struct Bead: View {
    let stop: Stop, on: Bool, go: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: go) {
            Capsule().fill(on ? Color.flame : Color.ink.opacity(hover ? 0.55 : 0.17)).frame(width: on ? (hover ? 23 : 20) : hover ? 10 : 7, height: hover ? 10 : 7)
                .frame(width: on ? 27 : 14, height: 26).contentShape(.rect)
        }
        .buttonStyle(.own).onHover { h in withAnimation(.quick) { hover = h } }.animation(.settle, value: on)
        .help(stop.name).accessibilityLabel("\(stop.name), étape \(stop.rawValue + 1) sur \(Stop.allCases.count)").accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct TourPage: View {
    let stop: Stop, leave: (() -> Void) -> Void
    @Environment(Model.self) private var model
    private var pick: Int { get { model.showing } nonmutating set { model.showing = newValue } }
    /// La visite passe d'un geste au suivant, jusqu'à ce que la personne en choisisse un.
    @State private var led = true

    var body: some View {
        HStack(spacing: 0) {
            words.frame(minWidth: TourView.narrow, maxWidth: TourView.column, maxHeight: .infinity, alignment: .topLeading)
            Group {
                if stop == .yours { TourDeeds(leave: leave) }
                else {
                    TourScene(stop: stop, pick: pick) { if led, stop.choices.count > 1 { withAnimation(.settle) { pick = (pick + 1) % stop.choices.count } } }
                        .id(pick).transition(.opacity.animation(.easeInOut(duration: 0.28))).accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(stop.title).font(.voice(31, .medium)).italic().foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if !stop.lead.isEmpty { Text(stop.lead).font(.label(stop == .hello ? 15 : 13.5)).foregroundStyle(Color.soft).lineSpacing(3.5).fixedSize(horizontal: false, vertical: true).padding(.top, 12) }
            if !stop.choices.isEmpty { VStack(spacing: 2) { ForEach(Array(stop.choices.enumerated()), id: \.offset) { i, c in row(c, i) } }.padding(.top, 16).padding(.horizontal, -11) }
            if stop == .yours { facts.padding(.top, 18) }
            Spacer(minLength: 14)
            VStack(alignment: .leading, spacing: 4) {
                Text("Ce que tu y gagnes").font(.voice(14)).italic().foregroundStyle(Color.flame)
                Text(stop.gain).font(.label(13.5, .semibold)).foregroundStyle(Color.ink).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, 30).padding(.top, 34).padding(.bottom, 82)
    }
    private func row(_ c: Stop.Choice, _ i: Int) -> some View {
        let on = pick == i, wide: CGFloat = stop == .keep || stop == .find ? 74 : 26
        return Button { led = false; withAnimation(.settle) { pick = i } } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 11) {
                    Group {
                        if c.symbol.isEmpty { Text(c.cap).font(.label(12, .semibold)).lineLimit(1).fixedSize().padding(.horizontal, 8).padding(.vertical, 4).background(Color.wash, in: .rect(cornerRadius: 7, style: .continuous)) }
                        else { Image(systemName: c.symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(on ? Color.flame : Color.soft) }
                    }
                    .frame(width: wide, alignment: .leading)
                    Text(c.name).font(.label(13.5, .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(on ? Color.ink : Color.ink.opacity(0.72))
                if on { Text(c.says).font(.label(12.5)).foregroundStyle(Color.soft).lineSpacing(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).transition(.opacity) }
            }
            .padding(.horizontal, 11).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
            .background(on ? Color.raised : .clear, in: .rect(cornerRadius: 11, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(.row).accessibilityLabel("\(c.cap) \(c.name). \(c.says)".clean).accessibilityAddTraits(on ? .isSelected : [])
    }
    /// Ce que devient ce que l'on confie à Mind, sans rien arrondir.
    private var facts: some View {
        VStack(alignment: .leading, spacing: 14) {
            fact("macbook", "Sur ton Mac", "Tes cartes s’ouvrent sans réseau. Ton iCloud les porte sur tes autres Macs, sauf si tu le coupes.")
            fact("gift", "Gratuit, sans compte", "Ni abonnement, ni publicité. Le code est public.")
            fact("network", "Internet, quand il le faut", "Pour lire une page que tu gardes ou compléter une fiche. Réglages › Esprit dit ce qui part.")
            fact("menubar.arrow.up.rectangle", "Toujours là", "⌘Q ferme la fenêtre. Mind attend dans la barre des menus.")
        }
    }
    private func fact(_ symbol: String, _ name: String, _ says: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 13) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.flame).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) { Text(name).font(.label(13.5, .semibold)).foregroundStyle(Color.ink); Text(says).font(.label(12.5)).foregroundStyle(Color.soft).lineSpacing(2).fixedSize(horizontal: false, vertical: true) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// La dernière étape ne montre plus : elle fait. Chaque ligne quitte la visite pour le vrai geste.
private struct TourDeeds: View {
    let leave: (() -> Void) -> Void
    @Environment(Model.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Et maintenant ?").font(.voice(27)).italic().foregroundStyle(Color.ink).padding(.bottom, 8)
            deed("plus", "Garde une première chose", "Un lien, une phrase, une image, dans la barre.") { Delegate.shared?.bar() }
            if !model.store.alive.isEmpty { deed("magnifyingglass", "Cherche « orange »", model.store.hasExamples ? "Parmi les cartes d’exemple." : "Parmi tes cartes.") { withAnimation(.glide) { model.opened = nil; model.page = .all; model.query = Query(); model.searching = true; model.query.text = "orange" } } }
            deed("puzzlepiece.extension", "Relie ton navigateur", "Dans Chrome, Edge, Arc ou Brave, un clic garde la page.") { model.tab = "Capture"; model.panel = .settings }
            if model.store.hasExamples { deed("wand.and.rays", "Commence avec un esprit vide", "Les cartes d’exemple s’en vont.") { withAnimation(.glide) { model.store.clearExamples() } } }
        }
        .frame(maxWidth: 380).padding(.horizontal, 28)
    }
    private func deed(_ symbol: String, _ name: String, _ says: String, _ go: @escaping () -> Void) -> some View {
        Button { leave(go) } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.flame).frame(width: 38, height: 38).background(Color.flame.opacity(0.12), in: .circle)
                VStack(alignment: .leading, spacing: 2) { Text(name).font(.label(14, .semibold)).foregroundStyle(Color.ink); Text(says).font(.label(12.5)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true) }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.faint)
            }
            .multilineTextAlignment(.leading).padding(14).background(Color.raised, in: .rect(cornerRadius: 11, style: .continuous)).shadow(color: .black.opacity(0.08), radius: 9, y: 4)
        }
        .buttonStyle(.row)
    }
}
