import SwiftUI
import AppKit
import Carbon.HIToolbox

struct MindApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    var body: some Scene {
        // La fenêtre appartient à AppKit (voir `Stage`). Cette scène ne porte que les menus.
        Settings { EmptyView() }.commands { Orders(model: Delegate.model) }
    }
}

struct Orders: Commands {
    let model: Model
    var body: some Commands {
        CommandGroup(replacing: .appSettings) { Button("Ton profil…") { model.panel = .profile }; Button("Réglages…") { model.panel = .settings }.keyboardShortcut(",") }
        CommandGroup(replacing: .newItem) {
            Button("Nouvelle note") { withAnimation(.glide) { model.opened = nil; if model.page != .all && !model.isSpace { model.page = .all }; model.query = Query(); model.composing = true } }.keyboardShortcut("n")
            Button("Créer…") { model.opened = nil; model.panel = .studio(Making(rawValue: UserDefaults.standard.string(forKey: "making") ?? "") ?? .note) }.keyboardShortcut("n", modifiers: [.command, .option])
            Button("Écrire en grand") { model.opened = nil; model.newNote() }.keyboardShortcut("n", modifiers: [.command, .shift])
            TurnItem(model: model)
            Button("Trouver un livre, un album, un film…") { model.panel = .catalog }.keyboardShortcut("k", modifiers: [.command, .shift])
            Button("Chercher une citation…") { model.panel = .quotes("") }.keyboardShortcut("j", modifiers: [.command, .shift])
            Button("Passages gardés") { model.panel = .harvest(.passages) }.keyboardShortcut("g", modifiers: [.command, .option])
            Button("Tâches") { model.panel = .harvest(.tasks) }.keyboardShortcut("t", modifiers: [.command, .option])
            Divider()
            Button("Garder des fichiers…") { model.pickFiles() }.keyboardShortcut("o")
            Button("Garder le presse-papiers") { model.keeper.paste(space: model.space?.id) }.keyboardShortcut("v", modifiers: [.command, .shift])
            Divider()
            ExportItem(model: model)
        }
        CommandGroup(after: .pasteboard) {
            ForgetItem(model: model)
        }
        CommandGroup(replacing: .textEditing) { Button("Chercher") { search() }.keyboardShortcut("f"); Button("Chercher partout") { search() }.keyboardShortcut("k") }
        CommandMenu("Aller") {
            Button("Tout") { go(.all) }.keyboardShortcut("1"); Button("Espaces") { go(.spaces) }.keyboardShortcut("2"); Button("Sérendipité") { go(.serendipity) }.keyboardShortcut("3")
            Divider()
            ReadItem(model: model); VibeItem(model: model)
            Button("Mode concentration") { if let id = model.opened, [.note, .manuscript].contains(model.store[id]?.kind) { model.close(); model.focus = id } else { model.newNote() } }.keyboardShortcut("f", modifiers: [.command, .shift])
        }
        CommandMenu("Écoute") {
            ListenMenu(model: model)
        }
        CommandGroup(replacing: .appTermination) { LeaveItem(model: model) }
        CommandGroup(replacing: .help) { Button("Visite guidée") { model.panel = .tour }; Button("Raccourcis et astuces") { model.panel = .keys }.keyboardShortcut("/") }
        CommandGroup(after: .sidebar) {
            Button("Cartes plus grandes") { withAnimation(.glide) { model.density = min(380, model.density + 35) } }.keyboardShortcut("+")
            Button("Cartes plus petites") { withAnimation(.glide) { model.density = max(170, model.density - 35) } }.keyboardShortcut("-")
            MinimalItem(model: model)
            Divider()
        }
    }
    private func go(_ p: Model.Page) { withAnimation(.glide) { model.opened = nil; model.panel = nil; model.page = p } }
    private func search() {
        // Dans un livre, on cherche dans le livre.
        if model.reading, let f = model.folio { f.drawer = .search; return }
        withAnimation(.glide) { model.opened = nil; model.panel = nil; model.focus = nil; if model.page != .all && !model.isSpace { model.page = .all }; model.searching = true }
    }
}

/// Un menu ne suit ce qui change que s'il est une vue : écrit à même les commandes, il restait tel qu'au lancement.
private struct ListenMenu: View {
    let model: Model
    var body: some View {
        let box = Jukebox.shared, on = box.current != nil
        Button(box.playing ? "Pause" : "Lecture") { box.playing ? box.pause() : box.resume() }.disabled(!on)
        Divider()
        Button("Morceau suivant") { box.next() }.keyboardShortcut(.rightArrow, modifiers: [.command, .option]).disabled(!on || !box.hasNext)
        Button("Morceau précédent") { box.previous() }.keyboardShortcut(.leftArrow, modifiers: [.command, .option]).disabled(!on)
        Button("Avancer de 5 secondes") { box.nudge(5) }.disabled(!on)
        Button("Reculer de 5 secondes") { box.nudge(-5) }.disabled(!on)
        Divider()
        Button("Voir ce qui joue") { model.open(box.owner) }.disabled(!on || model.opened == box.owner)
        Button("Arrêter") { box.stop() }.disabled(!on)
    }
}
private struct ForgetItem: View {
    let model: Model
    var body: some View {
        Button("Oublier") { if let id = model.opened { model.close(); Task { try? await Task.sleep(for: .milliseconds(320)); model.forget([id]) } } else if !model.selection.isEmpty { model.forget(Array(model.selection)) } }.keyboardShortcut(.delete, modifiers: .command).disabled(model.opened == nil && model.selection.isEmpty)
    }
}
private struct ReadItem: View {
    let model: Model
    var body: some View {
        Button("Lire en grand") { withAnimation(.glide) { model.reading.toggle() } }.keyboardShortcut("r", modifiers: [.command, .shift]).disabled(!model.reading && !(model.opened.flatMap { model.store[$0] }.map { $0.kind == .article || $0.isReadable } ?? false))
    }
}
/// Exporter ce que l'on a sous les yeux : la carte ouverte, la sélection, ou l'espace entier.
private struct ExportItem: View {
    let model: Model
    var body: some View {
        let one = model.focus ?? model.opened, whole = one == nil && model.selection.isEmpty, ids = one.map { [$0] } ?? (model.selection.isEmpty ? model.space.map { model.store.cards(in: $0).map(\.id) } ?? [] : model.results.map(\.id).filter(model.selection.contains))
        Button("Exporter…") { NotificationCenter.default.post(name: .parting, object: nil); model.panel = .export(ids, whole ? model.space?.name ?? "" : "") }.keyboardShortcut("e", modifiers: [.command, .shift]).disabled(ids.isEmpty)
    }
}
private struct VibeItem: View {
    let model: Model
    var body: some View {
        let id = model.opened ?? (model.selection.count == 1 ? model.selection.first : nil), c = id.flatMap { model.store[$0] }
        Button("Prendre le texte de l’image") { withAnimation(.settle) { model.wording.toggle() } }.keyboardShortcut("t", modifiers: [.command, .shift]).disabled(model.opened.flatMap { model.store[$0] }.map { !$0.kind.isPicture || model.store.body($0.id).ocr.isEmpty } ?? true)
        Button("Même vibe") { if let id { model.vibe(id) } }.keyboardShortcut("v", modifiers: [.command, .option]).disabled(c.map { !Vibe.visible($0) } ?? true)
    }
}
/// ⌘Q range la fenêtre ; Mind reste dans la barre des menus. Quitter pour de bon demande une touche de plus.
private struct LeaveItem: View {
    let model: Model
    var body: some View {
        if model.resident {
            Button("Fermer, et rester là") { Delegate.shared?.retire() }.keyboardShortcut("q")
            Button("Quitter complètement") { Delegate.shared?.leave() }.keyboardShortcut("q", modifiers: [.command, .option])
        } else { Button("Quitter Mind") { Delegate.shared?.leave() }.keyboardShortcut("q") }
    }
}
private struct MinimalItem: View {
    let model: Model
    var body: some View {
        Button(model.minimal ? "Montrer tous les titres" : "Grille minimaliste") { withAnimation(.glide) { model.minimal.toggle() } }.keyboardShortcut("m", modifiers: [.command, .shift])
    }
}

/// La fenêtre principale. Une scène SwiftUI anime sa propre taille avec le contenu et peut boucler
/// quand on la redimensionne pendant une transition : ici, seule la personne décide de la taille.
@MainActor final class Stage: NSObject, NSWindowDelegate {
    let window: NSWindow
    private var full = NSRect.zero
    private let model: Model
    /// La fenêtre vient de se fermer.
    var closed: () -> Void = {}
    private var asleep = false
    init(_ model: Model) {
        self.model = model
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1380, height: 880), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        window.identifier = NSUserInterfaceItemIdentifier("main"); window.title = "Mind"
        window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false; window.isRestorable = false; window.tabbingMode = .disallowed; window.collectionBehavior = [.fullScreenPrimary]
        window.contentMinSize = NSSize(width: 760, height: 560); window.backgroundColor = NSColor(Color.canvas)
        // La fenêtre prend sa taille définitive avant de recevoir son contenu : la grille ne se compose qu'une fois.
        if let room = NSScreen.main?.visibleFrame { window.setContentSize(NSSize(width: min(1380, room.width - 80), height: min(880, room.height - 60))) }
        window.center()
        // Toute la place entre la barre des menus et le Dock. Sinon, la dernière taille choisie.
        if model.wide, let room = NSScreen.main?.visibleFrame { window.setFrame(room, display: false); full = window.frame } else { window.setFrameAutosaveName("Mind") }
        // Le Dock change de taille, l'écran de définition : la fenêtre suit, tant que personne ne l'a retouchée.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated {
            self?.follow(model)
        } }
        dress(model)
        let view = NSHostingView(rootView: Root().environment(model))
        // Dans un conteneur, jamais en contenu direct : sinon SwiftUI anime encore la taille de la fenêtre.
        let room = Floor(frame: NSRect(origin: .zero, size: window.contentView?.bounds.size ?? window.frame.size))
        room.autoresizesSubviews = true; window.contentView = room; window.initialFirstResponder = room
        view.sizingOptions = []; view.frame = room.bounds; view.autoresizingMask = [.width, .height]
        room.addSubview(view); window.delegate = self
    }
    private func follow(_ model: Model) {
        guard model.wide, window.frame == full, let room = (window.screen ?? .main)?.visibleFrame, room != full else { return }
        window.setFrame(room, display: true); full = window.frame
    }
    func show() {
        // Une app sans fenêtre n'a ni menus ni place dans le Dock : elle les retrouve avant de se montrer.
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if NSApp.isHidden { NSApp.unhide(nil) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        guard asleep else { rise(); return }
        // Rouvrir vaut ouvrir : le verrou se pose avant que quoi que ce soit ne se voie.
        asleep = false; if model.lock { model.locked = true }
        DispatchQueue.main.async { [self] in window.contentView?.layoutSubtreeIfNeeded(); rise() }
    }
    /// macOS fait parfois attendre une app discrète qui demande à passer devant : la fenêtre se montre de toute façon, et l'on redemande une fois.
    private func rise() {
        // Une répétition reste derrière : elle ne passe devant que si son essai le demande.
        guard ProcessInfo.processInfo.environment["MIND_SCRIPT"] == nil else { NSApp.activate(); window.makeKeyAndOrderFront(nil); return }
        NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil); window.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [window] in if !NSApp.isActive, window.isVisible { NSRunningApplication.current.activate(options: [.activateAllWindows]); window.makeKeyAndOrderFront(nil) } }
    }
    func windowWillClose(_ n: Notification) {
        asleep = true
        // Ce qui est en train d'être tapé se range, comme à la fermeture de l'app.
        NotificationCenter.default.post(name: .parting, object: nil); model.store.flush()
        DispatchQueue.main.async { [closed] in closed() }
    }

    /// Les visuels du premier écran sont prêts avant que la fenêtre ne se montre : rien n'apparaît en deux temps.
    private func dress(_ model: Model) {
        guard !model.locked, let room = window.contentView?.bounds.size else { return }
        let scale = window.screen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2, plan = Plan()
        plan.lay(model.results, width: max(300, room.width - HomeView.left - HomeView.right), density: model.density, face: model.face, minimal: model.minimal, first: 132, revision: 0)
        var plates: [Plate] = [], pictures: [(file: String, side: CGFloat)] = []
        for (i, p) in plan.order.enumerated() where p.rect.minY < room.height && plates.count + pictures.count < 60 {
            let c = model.results[i]
            if let plate = Plate(c, p.rect.size, scale) { plates.append(plate) } else { pictures.append((c.picture, max(p.rect.width, p.rect.height) * scale)) }
        }
        for c in model.store.pinned { pictures.append((c.picture, 230 * 1.5 * scale)) }
        ImageBank.shared.ready(plates, pictures, within: 0.7)
    }
}
/// Reçoit le premier regard du clavier, pour que la recherche n'ouvre pas ses piles toute seule au lancement.
private final class Floor: NSView { override var acceptsFirstResponder: Bool { true } }

final class Delegate: NSObject, NSApplicationDelegate {
    @MainActor static let model: Model = {
        do {
            let store = try Store()
            ImageBank.shared.media = store.db.media
            let nook = ProcessInfo.processInfo.environment["MIND_LIBRARY"].map { URL(fileURLWithPath: $0) } ?? URL.cachesDirectory.appending(path: Bundle.main.bundleIdentifier ?? "Mind")
            ImageBank.shared.attic = Attic(folder: nook.appending(path: "Vignettes"))
            Archive.migrate(store)
            return Model(store)
        } catch {
            let a = NSAlert(); a.messageText = "Mind ne peut pas ouvrir sa bibliothèque."; a.informativeText = "\(error.localizedDescription)\n\nRien n’a été modifié. Dossier : \(Store.home.path)"; a.runModal(); exit(1)
        }
    }()
    @MainActor private var model: Model { Self.model }
    private var item: NSStatusItem?
    private var hotkeys: [EventHotKeyRef] = []
    private var keys: Any?
    private var drags: Any?
    private var rights: Any?
    @MainActor private lazy var quick = QuickPanel(model)
    @MainActor private lazy var stage: Stage = { built = true; let s = Stage(model); s.closed = { [weak self] in self?.settle() }; return s }()
    @MainActor private lazy var mail = Mailroom(model)
    @MainActor private(set) lazy var whisper = Whisper()
    @MainActor private lazy var reach = Reach(model, whisper, mail)
    @MainActor private(set) lazy var nest = Nest { [weak self] b in self?.take(b) ?? false }
    /// Éveillée sans bruit, Mind n'a pas encore composé sa fenêtre.
    private var built = false
    private var signal: DispatchSourceSignal?
    /// Vrai quand la personne quitte pour de bon.
    private var leaving = false

    func applicationDidFinishLaunching(_ n: Notification) {
        // Le Dock demande son icône au registre des apps : celle qui s'ouvre s'y déclare, pour qu'aucune ancienne copie ne réponde à sa place.
        #if !DEBUG
        LSRegisterURL(Bundle.main.bundleURL as CFURL, true)
        #endif
        model.applyLook()
        Samples.install(model.store)
        Self.shared = self; quick.reach = reach
        model.front = { [weak self] in self?.stage.show() }
        model.abroad = { [weak self] text, card in self?.tell(text, card) }
        // Réveillée avec le Mac, ou par un pli : elle s'installe en haut de l'écran et ne montre rien d'autre.
        model.refresh(); if Presence.discreet, model.resident { NSApp.setActivationPolicy(.accessory); NSApp.unhideWithoutActivation() } else { stage.show() }
        model.keeper.resume(); model.keeper.mend()
        model.cloud.start(); mail.open()
        // Le ménage attend que tout soit affiché.
        Task { try? await Task.sleep(for: .seconds(4)); model.store.sweep() }
        NSApp.servicesProvider = self; NSUpdateDynamicServices()
        statusItem(); listen(); watchKeys()
        // Pendant une répétition, le nid ne suit pas la vraie souris.
        if ProcessInfo.processInfo.environment["MIND_SCRIPT"] == nil { perch(); obey(); model.greet(); if model.resident { Presence.settle() } } else { whisper.mute = true }
        #if DEBUG
        Rehearsal.begin(model, quick)
        #endif
    }
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows seen: Bool) -> Bool { MainActor.assumeIsolated { stage.show() }; return false }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { false }
    /// Le dernier changement part avant la fermeture.
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            if model.resident, !leaving, Presence.fromDock { retire(); return .terminateCancel }
            NotificationCenter.default.post(name: .parting, object: nil)
            guard model.cloud.waiting else { return .terminateNow }
            Task { @MainActor in await model.cloud.settle(within: 3); a.reply(toApplicationShouldTerminate: true) }
            // Quoi qu'il arrive, l'app se ferme.
            let end = Timer(timeInterval: 4, repeats: false) { _ in a.reply(toApplicationShouldTerminate: true) }
            for mode in [RunLoop.Mode.modalPanel, .common] { RunLoop.main.add(end, forMode: mode) }
            return .terminateLater
        }
    }
    func applicationWillTerminate(_ n: Notification) { model.store.flush() }

    // MARK: Présence

    /// Ferme tout ce qui se voit. La barre, le nid, les raccourcis et la synchronisation continuent.
    @MainActor func retire() {
        quick.hide(); guard built else { return }; Jukebox.shared.stop()
        if stage.window.isVisible || stage.window.isMiniaturized { stage.window.close() } else { settle() }
    }
    @MainActor func leave() { leaving = true; NSApp.terminate(nil) }
    /// La fenêtre est fermée : Mind quitte le Dock et rend la place à l'app d'avant.
    @MainActor private func settle() {
        guard model.resident, !stage.window.isVisible, !leaving else { return }
        NSApp.hide(nil); NSApp.setActivationPolicy(.accessory)
        Task { try? await Task.sleep(for: .seconds(20)); if !stage.window.isVisible { ImageBank.shared.rest() } }
        // Les deux premières fois, elle dit où la retrouver.
        let d = UserDefaults.standard, n = d.integer(forKey: "farewell"); guard n < 2 else { return }
        d.set(n + 1, forKey: "farewell"); whisper.say(model.hotkey ? "Mind reste là. ⌃⌥M pour garder quelque chose." : "Mind reste là, dans la barre des menus.", for: 6)
    }
    /// On lui demande de partir (une nouvelle version s'installe) : elle range d'abord ce qu'elle écrit. Bloquée, elle part quand même.
    @MainActor private func obey() {
        Darwin.signal(SIGTERM, SIG_IGN); let s = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
        s.setEventHandler { [weak self] in DispatchQueue.global().asyncAfter(deadline: .now() + 9) { exit(0) }; Task { @MainActor in self?.leave() } }; s.resume(); signal = s
    }
    /// Suit le réglage du nid.
    @MainActor private func perch() {
        withObservationTracking { nest.on = model.nest } onChange: { [weak self] in Task { @MainActor in self?.perch() } }
    }
    /// Ce que Mind dit quand sa fenêtre n'est pas devant.
    @MainActor private func tell(_ text: String, _ card: String?) {
        guard let card, let c = model.store[card] else { whisper.say(text); return }
        var deeds = [Whisper.Deed(name: "Ouvrir") { [model] in model.reveal(card) }]
        if text == Keeper.done, Date().timeIntervalSince(c.created) < 60 { deeds.append(.init(name: "Annuler") { [model, whisper] in model.forget([card]); whisper.say("Oublié.") }) }
        whisper.say(text, deeds)
    }
    func applicationDidResignActive(_ n: Notification) { model.store.flush() }

    // MARK: Entrées

    func application(_ a: NSApplication, open urls: [URL]) { receive(urls) }
    @MainActor func receive(_ urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        if !files.isEmpty { model.keeper.keep(files: files) }
        for u in urls where !u.isFileURL {
            // Une page ne peut rien enregistrer seule : elle remplit la feuille, l'humain valide.
            model.handle(u) { text in quick.show(text) }
        }
    }
    @objc @MainActor func keepInMind(_ board: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        take(board)
    }

    @MainActor private func statusItem() {
        let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength); item = i
        guard let b = i.button else { return }
        let icon = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            // Les deux arches du « m » et le souvenir qu'elles gardent.
            NSColor.black.setStroke(); NSColor.black.setFill()
            for x in [2.6, 7.9] { let p = NSBezierPath(); p.lineWidth = 2.1; p.lineCapStyle = .round; p.move(to: NSPoint(x: x, y: 4.4)); p.line(to: NSPoint(x: x, y: 10.6)); p.appendArc(withCenter: NSPoint(x: x + 2.65, y: 10.6), radius: 2.65, startAngle: 180, endAngle: 0, clockwise: true); p.line(to: NSPoint(x: x + 5.3, y: 4.4)); p.stroke() }
            NSBezierPath(ovalIn: NSRect(x: 9.45, y: 3.35, width: 2.2, height: 2.2)).fill()
            return true
        }
        icon.isTemplate = true; b.image = icon; b.toolTip = "Mind"
        let net = DropButton(frame: b.bounds); net.autoresizingMask = [.width, .height]
        net.click = { [weak self] in self?.quick.toggle() }
        net.menuItems = { [weak self] in self?.menu() ?? NSMenu() }
        net.drop = { [weak self] board in self?.take(board) ?? false }
        b.addSubview(net)
    }
    @discardableResult @MainActor private func take(_ board: NSPasteboard) -> Bool { Pouch.take(board, model.keeper) }
    @MainActor private func menu() -> NSMenu {
        let m = NSMenu()
        func add(_ title: String, _ action: Selector, _ key: String = "", on: Bool = true) { let i = NSMenuItem(title: title, action: on ? action : nil, keyEquivalent: model.hotkey ? key : ""); i.keyEquivalentModifierMask = [.control, .option]; i.target = self; m.addItem(i) }
        add("Ouvrir Mind", #selector(front)); add("Écrire ou coller ici…", #selector(bar), "m"); m.addItem(.separator())
        add("Garder ce qui est sélectionné", #selector(seize), "g"); add("Garder un morceau d’écran", #selector(snap), "s"); add("Garder le presse-papiers", #selector(clipboard)); m.addItem(.separator())
        add("Réglages…", #selector(settings)); add("Quitter complètement", #selector(quit)); return m
    }
    @objc @MainActor func front() { stage.show() }
    @objc @MainActor func bar() { quick.show() }
    @objc @MainActor func seize() { reach.seize() }
    @objc @MainActor func snap() { quick.hide(); reach.snap() }
    @objc @MainActor func clipboard() { if !take(Keeper.board) { whisper.say("Le presse-papiers est vide.") } }
    @objc @MainActor func settings() { stage.show(); model.tab = "Partout"; model.panel = .settings }
    @objc @MainActor func quit() { leave() }

    /// Raccourcis globaux, sans aucune autorisation d'accessibilité.
    @MainActor private func listen() {
        withObservationTracking { _ = model.hotkey } onChange: { [weak self] in Task { @MainActor in self?.listen() } }
        hotkeys.forEach { UnregisterEventHotKey($0) }; hotkeys = []
        guard model.hotkey else { return }
        if !Self.wired {
            Self.wired = true
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, e, _ in
                var id = EventHotKeyID(); GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                let n = id.id; Task { @MainActor in guard let d = Delegate.shared else { return }; switch n { case 2: d.seize(); case 3: d.snap(); default: d.quick.toggle() } }; return noErr
            }, 1, &spec, nil, nil)
        }
        for (i, key) in [kVK_ANSI_M, kVK_ANSI_G, kVK_ANSI_S].enumerated() {
            var ref: EventHotKeyRef?
            if RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x4D494E44, id: UInt32(i + 1)), GetApplicationEventTarget(), 0, &ref) == noErr, let ref { hotkeys.append(ref) }
        }
    }
    @MainActor private static var wired = false
    @MainActor static weak var shared: Delegate?

    /// Échap remonte d'un cran, les flèches feuillettent, une lettre lance la recherche.
    @MainActor private func watchKeys() {
        // Un glisser abandonné hors de la fenêtre ne prévient personne : le premier mouvement libre le termine.
        drags = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown]) { [model] e in if model.dragging != nil { withAnimation(.glide) { model.dragging = nil } }; return e }
        rights = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown, .scrollWheel]) { [model] e in
            guard let w = e.window, !(w is NSPanel), let v = w.contentView, w.identifier?.rawValue.contains("main") == true else { return e }
            let at = v.convert(e.locationInWindow, from: nil), p = CGPoint(x: at.x, y: v.isFlipped ? at.y : v.bounds.height - at.y)
            // Le menu se referme dès que la page bouge.
            if e.type == .scrollWheel { if model.aside != nil, abs(e.scrollingDeltaY) > 1.5 { model.dismiss() }; return e }
            guard e.type == .rightMouseDown || e.modifierFlags.contains(.control) else { return e }
            // Un champ de texte garde son propre menu : orthographe, dictionnaire, coller.
            if model.aside == nil { var under = v.superview?.hitTest(e.locationInWindow); while let u = under { if u is NSText || u is NSTextField { return e }; under = u.superview } }
            return model.summon(p) ? nil : e
        }
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [model] e in
            guard let w = e.window, !(w is NSPanel) else { return e }
            if model.aside != nil {
                if e.keyCode == 53 { model.dismiss(); return nil }
                if model.asideTyping || !e.modifierFlags.intersection([.command, .control]).isEmpty { return e }
                _ = model.asideKey?(e); return nil
            }
            let writing = w.firstResponder is NSTextView, plain = e.modifierFlags.intersection([.command, .control, .option]).isEmpty
            if e.keyCode == 53 {
                if let pad = w.firstResponder as? NotePad, (pad.delegate as? Writer)?.prompt != nil { return e }
                if let writer = Writer.current, writer.hunting { writer.quit(); return nil }
                if model.panel != nil { if model.renaming != nil { withAnimation(.quick) { model.renaming = nil } } else { model.panel = nil }; return nil }
                if model.focus != nil { model.focus = nil; return nil }
                if model.reading, let f = model.folio, f.bubble != nil || f.note != nil || f.drawer != nil { if f.bubble != nil || f.note != nil { f.unselect(); f.note = nil } else { w.makeFirstResponder(nil); f.drawer = nil }; return nil }
                if model.wording { withAnimation(.settle) { model.wording = false }; return nil }
                if model.opened != nil { if writing, !model.reading { w.makeFirstResponder(nil) } else { model.close() }; return nil }
                if writing { return e }
                if !model.trail.isEmpty { model.unvibe(); return nil }
                if !model.selection.isEmpty { model.selection = []; return nil }
                if model.page == .serendipity || model.isSpace { withAnimation(.glide) { model.page = model.isSpace ? .spaces : .all }; return nil }
                if !model.query.isEmpty { withAnimation(.glide) { model.query = Query() }; return nil }
                return e
            }
            // ⌘V hors d'un champ garde le presse-papiers : coller, c'est retenir.
            if !writing, e.modifierFlags.intersection([.command, .control, .option, .shift]) == .command, e.charactersIgnoringModifiers == "v", model.panel == nil, model.focus == nil, model.opened == nil, !model.locked, model.page != .serendipity { model.keeper.paste(space: model.space?.id); return nil }
            if !writing, e.modifierFlags.intersection([.command, .control, .option, .shift]) == .command, e.charactersIgnoringModifiers == "a", model.panel == nil, model.focus == nil, model.opened == nil, !model.locked, model.page == .all || model.isSpace { model.selectAll(); return nil }
            // La musique : l'espace la suspend, ⌥ et une flèche s'y déplacent.
            if !writing, model.panel == nil, !model.locked, Jukebox.shared.current != nil {
                let box = Jukebox.shared, mods = e.modifierFlags.intersection([.command, .control, .option, .shift])
                if mods == .option, e.keyCode == 123 || e.keyCode == 124 { box.nudge(e.keyCode == 123 ? -5 : 5); return nil }
                // Dans un livre, l'espace tourne la page ; sur une autre carte, il la referme.
                if mods.isEmpty, e.keyCode == 49, model.focus == nil, !model.reading, model.opened == nil || model.opened == box.owner { box.playing ? box.pause() : box.resume(); return nil }
            }
            // Pendant la visite, les flèches passent d'une étape à l'autre.
            if model.panel == .tour, plain, !model.locked, e.keyCode == 123 || e.keyCode == 124 { model.tour(e.keyCode == 123 ? -1 : 1); return nil }
            guard !writing, plain, model.panel == nil, model.focus == nil, !model.locked else { return e }
            if model.reading, let f = model.folio {
                switch e.keyCode {
                case 123, 116, 126: f.turn(-1); return nil
                case 124, 121, 125, 49: f.turn(e.modifierFlags.contains(.shift) && e.keyCode == 49 ? -1 : 1); return nil
                case 115: f.jump(0); return nil
                case 119: f.jump(1); return nil
                case 51: f.back(); return nil
                default: if e.charactersIgnoringModifiers?.lowercased() == "t" { f.drawer = f.drawer == .contents ? nil : .contents; return nil }; return e
                }
            }
            if model.opened != nil {
                if e.keyCode == 36, !model.reading, let c = model.opened.flatMap({ model.store[$0] }), c.isReadable || c.kind == .manuscript { if c.kind == .manuscript { model.closeThen { model.focus = c.id } } else { withAnimation(.glide) { model.reading = true } }; return nil }
                switch e.keyCode { case 123: model.step(-1); return nil; case 124: model.step(1); return nil; case 49: model.close(); return nil; default: return e }
            }
            if model.page == .all || model.isSpace {
                if e.keyCode == 36 { model.searching = true; return nil }
                if let c = e.characters, c.count == 1, c.first!.isLetter || c.first! == "#" { model.searching = true; model.query.text += c; return nil }
            }
            return e
        }
    }
}

/// Bouton de la barre des menus qui accepte aussi les dépôts.
final class DropButton: NSView {
    var click: () -> Void = {}, menuItems: () -> NSMenu = { NSMenu() }, drop: (NSPasteboard) -> Bool = { _ in false }
    override init(frame: NSRect) { super.init(frame: frame); registerForDraggedTypes(Pouch.types) }
    required init?(coder: NSCoder) { nil }
    override func mouseDown(with e: NSEvent) { click() }
    override func rightMouseDown(with e: NSEvent) { NSMenu.popUpContextMenu(menuItems(), with: e, for: self) }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { Pouch.welcomes(s.draggingPasteboard) ? .copy : [] }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool { drop(s.draggingPasteboard) }
}
