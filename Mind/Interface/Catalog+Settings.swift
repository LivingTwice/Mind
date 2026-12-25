import SwiftUI
import LocalAuthentication

struct CatalogView: View {
    @Environment(Model.self) private var model
    @State private var shelf = Catalog.Shelf.books
    @State private var term = ""
    @State private var found: [Listing] = []
    @State private var busy = false
    @State private var kept: Set<String> = []
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 4) {
                ForEach(Catalog.Shelf.allCases) { s in
                    Button { withAnimation(.settle) { shelf = s; found = [] } } label: { Label(s.rawValue, systemImage: s.symbol).font(.label(12.5, shelf == s ? .semibold : .medium)).foregroundStyle(shelf == s ? Color.ink : Color.soft).padding(.horizontal, 13).padding(.vertical, 8).background(shelf == s ? Color.raised : .clear, in: .capsule).contentShape(.capsule) }.buttonStyle(.pill)
                }
            }
            TextField("", text: $term, prompt: Text("Titre, auteur, artiste…").font(.voice(34)).italic().foregroundStyle(Color.faint)).textFieldStyle(.plain).font(.voice(34)).italic().focused($focused)
            Rectangle().fill(Color.line).frame(height: 1)
            ScrollView {
                if found.isEmpty { Text(busy ? "Je cherche…" : term.count > 1 ? "Rien trouvé." : "Mind retrouve la couverture, l’affiche ou la pochette.").font(.voice(16)).italic().foregroundStyle(Color.soft).frame(maxWidth: .infinity).padding(.top, 90) }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 24, alignment: .bottom), count: 5), alignment: .leading, spacing: 28) {
                    ForEach(found) { l in Hit(listing: l, kept: kept.contains(l.id)) { keep(l, $0) } }
                }
                .padding(.vertical, 6)
            }
            .scrollIndicators(.never)
        }
        .padding(30).frame(width: 820, height: 600)
        .onAppear { focused = true }
        .task(id: shelf.rawValue + term) {
            let t = term.clean; guard t.count > 1 else { found = []; busy = false; return }
            busy = true
            try? await Task.sleep(for: .milliseconds(420)); guard !Task.isCancelled else { return }
            let r = await Catalog.search(t, shelf)
            guard !Task.isCancelled else { return }
            withAnimation(.glide) { found = r; busy = false }
        }
    }
    private func keep(_ l: Listing, _ from: CGRect) {
        guard !kept.contains(l.id) else { return }
        withAnimation(.settle) { _ = kept.insert(l.id) }
        let space = model.space?.id, keeper = model.keeper, media = model.store.db.media
        Task {
            // La carte arrive avec sa couverture. Résumé, extraits et tags la complètent ensuite.
            let c = await Catalog.sketch(l, media: media)
            if !c.cover.isEmpty { _ = await ImageBank.shared.load(c.cover, 480) }
            keeper.adopt(c, space: space, from: from)
        }
    }
}
private struct Hit: View {
    let listing: Listing, kept: Bool, go: (CGRect) -> Void
    @State private var hover = false
    @State private var frame = CGRect.zero
    var body: some View {
        let round = [.song, .podcast, .app, .album].contains(listing.kind)
        Button { go(frame) } label: {
            VStack(alignment: .leading, spacing: 9) {
                AsyncImage(url: URL(string: listing.art), transaction: .init(animation: .easeOut(duration: 0.3))) { p in if let i = p.image { i.resizable().aspectRatio(contentMode: .fill) } else { Color.wash } }
                    .aspectRatio(round ? 1 : 0.67, contentMode: .fit).clipShape(.rect(cornerRadius: listing.kind == .app ? 28 : 5, style: .continuous))
                    .overlay { if kept { ZStack { Color.black.opacity(0.35); Check(done: true, size: 38) }.clipShape(.rect(cornerRadius: 5)) } }
                    .floating(hover ? 1.2 : 0.7).scaleEffect(hover ? 1.04 : 1).onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
                VStack(alignment: .leading, spacing: 2) { Text(listing.title).font(.label(12.5, .semibold)).foregroundStyle(Color.ink).lineLimit(2); Text([listing.kind == .song ? "Single" : "", listing.author, listing.facts["Année"] ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.label(11)).foregroundStyle(Color.soft).lineLimit(1) }
            }
        }
        .buttonStyle(.own).onHover { h in withAnimation(.settle) { hover = h } }.help(kept ? "Gardé" : "Garder")
    }
}

struct SettingsView: View {
    @Environment(Model.self) private var model
    @State private var launch = Presence.rooted
    /// Relu quand la personne revient des réglages du Mac.
    @State private var rights = (Grasp.trusted, Grasp.sees)
    @State private var linked = Runner.linked()
    @State private var guided = false
    @State private var secret = ""
    private let tabs = [("Apparence", "circle.lefthalf.filled"), ("Partout", "macwindow.on.rectangle"), ("Capture", "tray.and.arrow.down"), ("Esprit", "sparkles"), ("Tags", "number"), ("iCloud", "icloud"), ("Bibliothèque", "archivebox")]
    private var tab: String { get { model.tab } nonmutating set { model.tab = newValue } }
    var body: some View {
        @Bindable var model = model
        @Bindable var cloud = model.cloud
        @Bindable var desk = DeepSeek.Desk.shared
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Réglages").font(.voice(26)).italic().padding(.bottom, 18).padding(.leading, 12)
                Button { model.panel = .profile } label: {
                    HStack(spacing: 10) {
                        if model.profile.exists { Portrait(profile: model.profile, side: 26); Text(model.profile.first).lineLimit(1) } else { Image(systemName: "person.crop.circle").font(.system(size: 19)).foregroundStyle(Color.soft).frame(width: 26); Text("Créer ton profil").foregroundStyle(Color.soft) }
                        Spacer(minLength: 0)
                    }
                    .font(.label(13.5, .semibold)).padding(.leading, 8).padding(.trailing, 12).padding(.vertical, 6).contentShape(.rect)
                }
                .buttonStyle(.row).padding(.bottom, 8)
                ForEach(tabs, id: \.0) { n, s in
                    Button { withAnimation(.settle) { tab = n } } label: { HStack(spacing: 11) { Image(systemName: s).frame(width: 18); Text(n); Spacer() }.font(.label(13.5, tab == n ? .semibold : .medium)).foregroundStyle(tab == n ? Color.ink : Color.soft).padding(.horizontal, 12).padding(.vertical, 9).background(tab == n ? Color.raised : .clear, in: .rect(cornerRadius: 11, style: .continuous)).contentShape(.rect) }.buttonStyle(.row)
                }
                Spacer()
                Button { model.panel = .tour } label: { HStack(spacing: 11) { Image(systemName: "signpost.right").frame(width: 18); Text("Visite guidée"); Spacer() }.font(.label(13)).foregroundStyle(Color.soft).padding(.horizontal, 12).padding(.vertical, 8).contentShape(.rect) }.buttonStyle(.row).padding(.bottom, 8)
                HStack(spacing: 8) { Mark(size: 15); Text("Mind \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")").font(.label(11.5)).foregroundStyle(Color.faint) }.padding(.leading, 12)
            }
            .padding(24).frame(width: 206).background(Color.wash.opacity(0.5))
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch tab {
                    case "Apparence":
                        line("Thème") { Picker("", selection: $model.look) { Text("Système").tag("system"); Text("Clair").tag("light"); Text("Sombre").tag("dark") }.pickerStyle(.segmented).fixedSize() }
                        line("Taille des cartes") { Slider(value: $model.density, in: 170...380).frame(width: 190).tint(Color.flame) }
                        line("Écriture des notes") { Picker("", selection: $model.face) { ForEach(NoteFace.allCases) { Text($0.rawValue).tag($0) } }.fixedSize() }
                        toggle("Ouvrir en grand", "Mind prend toute la place disponible à chaque ouverture.", $model.wide).onChange(of: model.wide) { _, on in if on, let w = NSApp.windows.first(where: { $0.identifier?.rawValue == "main" }), let room = (w.screen ?? .main)?.visibleFrame { w.setFrameAutosaveName(""); w.setFrame(room, display: true, animate: true) } }
                        toggle("Lumière ambiante", "Les couleurs de tes cartes éclairent le fond.", $model.glow)
                        toggle("Grille minimaliste", "Cache les titres déjà lisibles sur l’image.", $model.minimal)
                        toggle("Son à l’arrivée", "Une note de bois quand une carte rejoint ton esprit.", $model.chime)
                        toggle("Son de Sérendipité", "Une nappe calme pendant la promenade.", $model.sound)
                    case "Partout":
                        toggle("Rester là, fenêtre fermée", "⌘Q ferme la fenêtre et Mind quitte le Dock, mais reste dans la barre des menus. ⌥⌘Q quitte pour de bon.", $model.resident)
                        toggle("S’éveiller avec le Mac", "Sans fenêtre : seulement son icône, en haut de l’écran.", $launch).onChange(of: launch) { _, on in if on != Presence.rooted, !Presence.root(on) { launch = Presence.rooted; model.say("macOS a refusé ce réglage.") } }
                        toggle("Raccourcis partout", "⌃⌥M ouvre la barre, ⌃⌥G garde ce qui est sélectionné, ⌃⌥S un morceau d’écran.", $model.hotkey)
                        toggle("Nid", "Fais glisser quelque chose, dans n’importe quelle app : une place s’ouvre en haut de l’écran.", $model.nest)
                        line("Lire la sélection", rights.0 ? "Autorisé. ⌃⌥G prend le texte choisi dans n’importe quelle app." : "Pour prendre le texte choisi dans une autre app, macOS demande ton accord : Accessibilité. Mind ne lit qu’au moment où tu le demandes.") { right(rights.0) { Grasp.askTrust(); Grasp.settings(.accessibility) } }
                        line("Voir l’écran", rights.1 ? "Autorisé. ⌃⌥S garde le cadre que tu traces." : "Pour garder un morceau d’écran : Enregistrement de l’écran. Rien n’est jamais filmé.") { right(rights.1) { if !CGRequestScreenCaptureAccess() { Grasp.settings(.screen) } } }
                        line("Navigateur et Finder", "La page ouverte et les fichiers choisis. macOS pose la question la première fois, pour chaque app.") { PillButton("Réglages du Mac", "hand.raised") { Grasp.settings(.automation) } }
                        line("Menu Partager et clic droit", "« Mind » dans le menu Partager, « Garder dans Mind » dans les services du Finder. S’ils manquent, active-les ici.") { PillButton("Extensions", "square.and.arrow.up") { if let u = URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences") { NSWorkspace.shared.open(u) } } }
                    case "Capture":
                        line("Fichiers et dossiers", "Images, PDF, EPUB, audio, vidéo, Markdown. Tu peux aussi les déposer sur la fenêtre, le Dock ou la barre des menus.") { PillButton("Choisir…", "folder") { model.panel = nil; model.pickFiles() } }
                        line("Favoris du navigateur", "Un export HTML de favoris, ou un export CSV de mymind.") { PillButton("Importer…", "square.and.arrow.down") { importLinks() } }
                        line("Extension pour Chrome, Edge, Arc et Brave", linked.isEmpty ? "Un clic sur son icône garde la page. Clic droit sur une image, un passage ou un lien : « Envoyer sur Mind ». Une seule installation suffit." : "Reliée à \(linked.formatted(.list(type: .and).locale(Locale(identifier: "fr_FR")))). Un clic garde la page ; clic droit pour une image, un passage ou un lien.") { PillButton(linked.isEmpty ? "Installer" : "Réinstaller", "puzzlepiece.extension") { install() } }
                        if guided {
                            VStack(alignment: .leading, spacing: 11) {
                                step(1, "Dans la page des extensions, active **Mode développeur**, en haut à droite.")
                                step(2, "Glisse le dossier **Extension**, ouvert dans le Finder, sur cette page.")
                                step(3, "Épingle Mind à la barre : l’icône en forme de puzzle, puis l’épingle.")
                                if !linked.isEmpty { Text("Adresse de la page, déjà copiée : \(Runner.shelf)").font(.label(11.5)).foregroundStyle(Color.faint).textSelection(.enabled).padding(.leading, 32) }
                            }
                            .padding(.vertical, 15).transition(.opacity.combined(with: .move(edge: .top)))
                        }
                        line("Signet pour Safari", "Colle-le comme adresse d’un favori. Un clic propose la page à Mind.") { PillButton("Copier", "bookmark") { model.copy("javascript:(()=>{const d=document,m=k=>(d.querySelector(`meta[property='${k}']`)||{}).content||'',i=d.querySelector('#landingImage,#imgBlkFront,#ebooksImgBlkFront');location.href='mind://save?'+new URLSearchParams({url:location.href,title:((d.querySelector('#productTitle')||{}).textContent||m('og:title')||d.title).trim().slice(0,300),image:((i&&i.src)||m('og:image')).slice(0,900),isbn:(d.body.innerText.match(/ISBN-13[^0-9]*([0-9-]{13,17})/)||[])[1]||'',text:String(getSelection()).slice(0,6000)})})()") } }
                    case "Esprit":
                        line("Intelligence locale", Mindset.status) { Circle().fill(Mindset.available ? Color(hex: "#46A866") : Color.faint).frame(width: 10, height: 10) }
                        toggle("DeepSeek pour les titres et les tags", "Plus savant que le modèle du Mac, et facultatif. De courts extraits de tes cartes partent alors chez DeepSeek, avec ta clé et à tes frais. D’après leurs règles, ils sont conservés en Chine et peuvent servir à améliorer leurs modèles. Une carte cachée ne part pas.", $desk.on)
                        if desk.on {
                            line("Clé DeepSeek", desk.phrase, alert: desk.stuck || !desk.kept) {
                                if desk.kept { HStack(spacing: 8) { PillButton("Vérifier", "checkmark") { Task { await desk.check() } }; PillButton("Retirer", "trash") { desk.forget() } } }
                                else {
                                    HStack(spacing: 8) {
                                        SecureField("", text: $secret, prompt: Text("Colle ta clé").foregroundStyle(Color.faint)).textFieldStyle(.plain).font(.system(size: 13)).padding(.horizontal, 12).padding(.vertical, 8).frame(width: 150).background(Color.wash.opacity(0.7), in: .rect(cornerRadius: 9)).onSubmit { if desk.adopt(secret) { secret = "" } }.onChange(of: secret) { old, new in if desk.pasted(old, new) { secret = "" } }
                                        if secret.isEmpty { PillButton("Coller", "doc.on.clipboard") { desk.adopt(NSPasteboard.general.string(forType: .string) ?? "") } } else { PillButton("Garder", "checkmark") { if desk.adopt(secret) { secret = "" } } }
                                    }
                                }
                            }
                            if !desk.kept { line("Pas encore de clé ?", "Elle se crée en une minute sur platform.deepseek.com, avec un peu de crédit.") { PillButton("Ouvrir", "arrow.up.right") { if let u = URL(string: "https://platform.deepseek.com/api_keys") { NSWorkspace.shared.open(u) } } } }
                            toggle("Lui montrer aussi les images", "Une copie réduite de l’image, ou de la couverture d’un livre, part avec la question, sans lieu ni date. Sinon, DeepSeek ne reçoit que les mots lus et reconnus sur ce Mac.", $desk.eyes)
                            if desk.kept { line("Reprendre la bibliothèque", model.keeper.tidying.map { $0.all > 0 ? "Carte \($0.done + 1) sur \($0.all)…" : "Je commence…" } ?? "Demande à DeepSeek les tags de tes cartes, et les titres que tu n’as pas choisis. Celles qu’il a déjà rangées ne sont pas envoyées de nouveau. Tes propres tags ne bougent pas.") { PillButton("Reprendre", "arrow.clockwise") { model.keeper.reconsider() }.disabled(model.keeper.tidying != nil || !desk.able) } }
                        }
                        toggle("Compléter en ligne", "Cherche une fiche, une couverture, une citation, un lien ou une édition libre chez Wikipédia, Apple, Open Library, Goodreads, IMDb, Deezer et quelques autres catalogues publics, et les morceaux entiers d’un album chez YouTube, qui les joue. « Chercher ailleurs » interroge aussi Flickr, Openverse, Wikimedia Commons, le Met, le V&A, le musée de Cleveland et iNaturalist, seulement quand tu le demandes. Seuls les mots que tu cherches, le titre, le sujet, la phrase ou le numéro du livre sont envoyés, jamais tes images.", $model.curious)
                        toggle("Verrouiller à l’ouverture", "Touch ID ou mot de passe du Mac.", $model.lock)
                        line("Cartes cachées", "\(model.store.alive.filter(\.hidden).count) hors de la grille.") { PillButton("Voir", "eye") { model.panel = nil; if model.lock { Lock.ask { show("hidden", "Cartes cachées") } } else { show("hidden", "Cartes cachées") } } }
                    case "Tags":
                        TagManager()
                    case "iCloud":
                        toggle("Synchroniser avec iCloud", "Cartes, fichiers, espaces, profil et goûts passent d’un Mac à l’autre à mesure que tu les changes. Chaque Mac garde tout, et s’en sert aussi hors ligne.", $cloud.on)
                        line("État", cloud.phrase) { Image(systemName: cloud.symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(cloud.state == .calm ? Color(hex: "#46A866") : Color.soft).contentTransition(.symbolEffect(.replace)) }
                        if case .trouble = cloud.state { line("Accès aux fichiers", "Dans Confidentialité et sécurité, autorise Mind à lire iCloud Drive.") { PillButton("Ouvrir", "hand.raised") { if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") { NSWorkspace.shared.open(u) } } } }
                        if cloud.on, let root = Cloud.root { line("Dossier d’échange", "« Mind », dans iCloud Drive. Le supprimer n’efface aucune carte.") { PillButton("Afficher", "folder") { NSWorkspace.shared.activateFileViewerSelecting([root]) } } }
                        line("Autres Macs", cloud.peers.isEmpty ? "Installe Mind sur un Mac relié au même compte iCloud : il se remplira tout seul." : cloud.peers.map { "\($0.name), vu \($0.at.formatted(.relative(presentation: .named).locale(Locale(identifier: "fr_FR"))))" }.joined(separator: "\n")) { EmptyView() }
                    default:
                        line("\(model.store.alive.count) cartes", "Tout est dans un dossier sur ce Mac, et dans ton iCloud si tu le veux. Aucun autre serveur.") { PillButton("Ouvrir le dossier", "folder") { NSWorkspace.shared.activateFileViewerSelecting([Store.home]) } }
                        line("Exporter", "Notes en Markdown, fichiers d’origine et données complètes.") { PillButton("Exporter…", "square.and.arrow.up") { export() } }
                        line("Restaurer", "Depuis un dossier exporté par Mind. Rien n’est effacé.") { PillButton("Choisir…", "clock.arrow.circlepath") { restore() } }
                        line("Corbeille", "\(model.store.cards.values.filter { $0.deleted != nil }.count) cartes oubliées.") { PillButton("Voir", "trash") { model.panel = nil; show("trash", "Corbeille") } }
                        if model.store.hasExamples { line("Exemples", "Les cartes de démonstration.") { PillButton("Retirer", "wand.and.rays") { withAnimation(.glide) { model.store.clearExamples() }; model.panel = nil } } }
                    }
                }
                .padding(32)
            }
            .id(tab) // Chaque onglet s’ouvre en haut de sa page.
        }
        .foregroundStyle(Color.ink).frame(width: 760, height: 540)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in rights = (Grasp.trusted, Grasp.sees); launch = Presence.rooted }
    }
    @ViewBuilder private func right(_ on: Bool, _ ask: @escaping () -> Void) -> some View { if on { Circle().fill(Color(hex: "#46A866")).frame(width: 10, height: 10) } else { PillButton("Autoriser", "hand.raised", action: ask) } }
    private func show(_ state: String, _ label: String) { withAnimation(.glide) { model.page = .all; model.query = Query(tokens: [Token(form: .state, value: state, label: label)]) } }
    private func line<C: View>(_ name: String, _ help: String = "", alert: Bool = false, @ViewBuilder _ control: () -> C) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 4) { Text(name).font(.label(14, .semibold)); if !help.isEmpty { Text(help).font(.label(12)).foregroundStyle(alert ? Color.flame : Color.soft).fixedSize(horizontal: false, vertical: true) } }
                Spacer(minLength: 0); control().labelsHidden().hand()
            }
            .padding(.vertical, 17)
            Rectangle().fill(Color.line.opacity(0.7)).frame(height: 0.7)
        }
    }
    /// Relie Mind aux navigateurs présents, montre le dossier à glisser et ouvre la page qui l'attend.
    private func install() {
        linked = Runner.link(); withAnimation(.settle) { guided = !linked.isEmpty }
        guard !linked.isEmpty else { model.say("Aucun navigateur compatible n’est installé."); return }
        model.copy(Runner.shelf); Runner.unpack()
    }
    private func step(_ n: Int, _ words: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 11) { Text("\(n)").font(.label(11.5, .bold)).foregroundStyle(Color.flame).frame(width: 21, height: 21).background(Color.flame.opacity(0.13), in: .circle); Text(words).font(.label(12.5)).foregroundStyle(Color.ink.opacity(0.85)).fixedSize(horizontal: false, vertical: true) }
    }
    private func toggle(_ name: String, _ help: String, _ value: Binding<Bool>) -> some View { line(name, help) { Toggle(name, isOn: value).toggleStyle(.switch).tint(Color.flame) } }

    private func export() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.prompt = "Exporter ici"
        guard p.runModal() == .OK, let u = p.url else { return }
        let stamp = Date().formatted(.iso8601.year().month().day()), folder = u.appending(path: "Mind \(stamp)")
        do { try Archive.export(model.store, to: folder); model.panel = nil; model.say("Tout est exporté."); NSWorkspace.shared.activateFileViewerSelecting([folder]) } catch { model.say("Export impossible : \(error.localizedDescription)") }
    }
    private func restore() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.prompt = "Restaurer"
        guard p.runModal() == .OK, let u = p.url else { return }
        do { let n = try Archive.restore(model.store, from: u) { if !model.profile.exists { model.profile = $0 } }; model.panel = nil; model.say("\(n) cartes restaurées.") } catch { model.say("Ce dossier n’est pas un export de Mind.") }
    }
    private func importLinks() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.html, .commaSeparatedText]
        guard p.runModal() == .OK, let u = p.url else { return }
        let n = Archive.harvest(model.keeper, from: u); model.panel = nil; model.say(n == 0 ? "Aucun lien trouvé dans ce fichier." : "\(n) liens en route.")
    }
}

@MainActor enum Lock {
    static func ask(_ then: @escaping () -> Void) {
        let c = LAContext()
        c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "ouvrir ton esprit") { ok, _ in if ok { Task { @MainActor in then() } } }
    }
    static func open(_ model: Model) { ask { withAnimation(.breeze) { model.locked = false } } }
}
