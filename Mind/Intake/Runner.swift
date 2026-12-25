import AppKit

/// Le point d'entrée. Appelée par un navigateur, l'app n'est qu'un coursier : elle dépose le pli et s'efface.
@main enum Entry {
    static func main() { if Runner.called { Runner.run() } else { MindApp.main() } }
}

/// Le canal entre l'extension et Mind. Le navigateur ne l'ouvre qu'à cette extension : aucune page web ne peut s'en servir.
enum Runner {
    static let name = "io.github.livingtwice.mind", guest = "chrome-extension://bodmoajeppoghjnjnmmmacbjmcfbmcjh/"
    static var called: Bool { CommandLine.arguments.dropFirst().contains(guest) }
    static var box: URL { Store.home.appending(path: "Courrier", directoryHint: .isDirectory) }

    static func run() -> Never {
        let input = FileHandle.standardInput, limit = 60_000_000
        func take(_ n: Int) -> Data? { var d = Data(); while d.count < n { guard let more = try? input.read(upToCount: n - d.count), !more.isEmpty else { return nil }; d += more }; return d }
        func answer(_ ok: Bool, known: Bool = false) { let d = Data("{\"ok\":\(ok),\"known\":\(known)}".utf8); var n = UInt32(d.count); FileHandle.standardOutput.write(withUnsafeBytes(of: &n) { Data($0) } + d) }
        var show = false
        while let head = take(4) {
            let n = Int(head.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
            guard n > 1, n <= limit, let body = take(n), let letter = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else { answer(false); break }
            let kind = letter.string("kind"), known = ["page", "link"].contains(kind) && letter.string("url").webURL.map { Database.holds(Identity.clean($0).absoluteString, in: Store.home) } ?? false
            if kind == "ouvrir" { show = true }
            do {
                try FileManager.default.createDirectory(at: box, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                try body.write(to: box.appending(path: String(format: "%.4f-", Date().timeIntervalSince1970) + UUID().uuidString.prefix(6) + ".json"), options: .atomic); answer(true, known: known)
            } catch { answer(false) }
        }
        // L'app dort : elle se réveille sans se montrer, sauf si on la demande. Une bibliothèque d'essai, elle, n'appelle personne.
        if ProcessInfo.processInfo.environment["MIND_LIBRARY"] == nil, show { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/open"); p.arguments = [Bundle.main.bundlePath]; try? p.run(); p.waitUntilExit() }
        else if ProcessInfo.processInfo.environment["MIND_LIBRARY"] == nil, let id = Bundle.main.bundleIdentifier, NSRunningApplication.runningApplications(withBundleIdentifier: id).filter({ $0.processIdentifier != getpid() }).isEmpty {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/open"); p.arguments = ["-g", "-j", Bundle.main.bundlePath, "--args", "--fond"]; try? p.run(); p.waitUntilExit()
        }
        exit(0)
    }

    // MARK: Les navigateurs

    static let browsers: [(name: String, folder: String)] = [("Chrome", "Google/Chrome"), ("Arc", "Arc/User Data"), ("Brave", "BraveSoftware/Brave-Browser"), ("Edge", "Microsoft Edge"), ("Vivaldi", "Vivaldi"), ("Chromium", "Chromium")]
    /// Se déclare auprès des navigateurs présents. Rend leurs noms.
    @discardableResult static func link(in support: URL = .applicationSupportDirectory) -> [String] {
        guard let exe = Bundle.main.executablePath, let card = try? JSONSerialization.data(withJSONObject: ["name": name, "description": "Garder dans Mind", "path": exe, "type": "stdio", "allowed_origins": [guest]], options: [.prettyPrinted, .sortedKeys]) else { return [] }
        return browsers.filter { b in
            let home = support.appending(path: b.folder); guard Files.isFolder(home) else { return false }
            let place = home.appending(path: "NativeMessagingHosts"), file = place.appending(path: name + ".json")
            if (try? Data(contentsOf: file)) == card { return true }
            do { try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true); try card.write(to: file, options: .atomic); return true } catch { return false }
        }.map(\.name)
    }
    /// La page où chaque navigateur range ses extensions.
    static let shelf = "chrome://extensions"
    /// Le dossier à glisser, puis la page qui l'attend dans le navigateur de tous les jours s'il convient, sinon dans le premier trouvé.
    @MainActor static func unpack() {
        let ids = ["com.google.Chrome", "company.thebrowser.Browser", "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi", "org.chromium.Chromium"], work = NSWorkspace.shared
        let daily = URL(string: "https://example.com").flatMap(work.urlForApplication(toOpen:)).flatMap { Bundle(url: $0)?.bundleIdentifier }
        if let id = ([daily].compactMap { $0 }.filter(ids.contains) + ids).first(where: { work.urlForApplication(withBundleIdentifier: $0) != nil }), let app = work.urlForApplication(withBundleIdentifier: id), let page = URL(string: shelf) { work.open([page], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) }
        if let u = Bundle.main.url(forResource: "Extension", withExtension: nil) { work.activateFileViewerSelecting([u]) }
    }
    static func linked(in support: URL = .applicationSupportDirectory) -> [String] { browsers.filter { FileManager.default.fileExists(atPath: support.appending(path: "\($0.folder)/NativeMessagingHosts/\(name).json").path) }.map(\.name) }
}

/// Relève les plis déposés par les navigateurs, à mesure qu'ils arrivent.
@MainActor final class Mailroom {
    private let model: Model
    private var watch: DispatchSourceFileSystemObject?
    /// Ce qu'est devenu chaque pli : une note écrite ensuite dans la page retrouve ainsi son image ou son passage.
    private var fates: [String: String] = [:]
    init(_ model: Model) { self.model = model }

    func open() {
        try? FileManager.default.createDirectory(at: Runner.box, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // L'app a pu changer de place depuis : le canal la suit.
        if ProcessInfo.processInfo.environment["MIND_LIBRARY"] == nil, !Runner.linked().isEmpty { Runner.link() }
        let fd = Darwin.open(Runner.box.path, O_EVTONLY); guard fd >= 0 else { return }
        let w = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        w.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.collect() } }; w.setCancelHandler { Darwin.close(fd) }; w.resume(); watch = w
        collect()
    }
    func collect() {
        let list = ((try? FileManager.default.contentsOfDirectory(at: Runner.box, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        // Le navigateur ou le menu Partager disent déjà que c'est gardé.
        if !list.isEmpty { model.silent = Date().addingTimeInterval(4) }
        for f in list { let d = try? Data(contentsOf: f); try? FileManager.default.removeItem(at: f); if let d, let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] { deliver(o) } }
    }
    func deliver(_ o: [String: Any]) {
        let keeper = model.keeper, url = o.string("url").webURL, title = o.string("title").clean, mark = o.string("mark")
        func settle(_ id: String?) { if let id, !mark.isEmpty { fates[mark] = id } }
        switch o.string("kind") {
        case "image":
            let from = url?.absoluteString ?? ""
            if let d = Data(base64Encoded: o.string("data")), d.count > 200 { keeper.keep(image: d, title: Self.caption(title), page: from) { settle($0) }; return }
            guard let src = o.string("src").webURL else { return }
            Task { if let (d, _) = await Net.data(src, limit: 40_000_000, from: from), d.imageExtension != nil { keeper.keep(image: d, title: Self.caption(title), page: from) { settle($0) } } else { settle(keeper.keep(url: src)?.id) } }
        case "text":
            let said = o.string("text").trimmingCharacters(in: .whitespacesAndNewlines); guard !said.isEmpty else { return }
            guard let url else { keeper.keep(text: said); return }
            defer { settle(model.store.alive.filter { $0.kind == .highlight && $0.text.clean == said.clean }.max { $0.created < $1.created }?.id) }
            var c = Card(.highlight); c.text = String(said.prefix(20_000)); c.url = Identity.clean(url).absoluteString; c.title = title.isEmpty ? url.host() ?? "" : title
            if !o.string("by").hasPrefix("http") { c.author = o.string("by").clean }
            if let twin = model.store.alive.first(where: { $0.kind == .highlight && $0.url == c.url && $0.text == c.text }) { model.say("Ce passage est déjà gardé.", twin.id); return }
            // La page est déjà gardée : le passage s'y surligne aussi.
            if let home = model.store.alive.first(where: { $0.url == c.url && !$0.kind.isWriting && !$0.example }) { if let id = model.highlight(c.text, in: home), home.title.isEmpty { model.store.update(id) { $0.title = c.title; $0.author = c.author } } } else { keeper.admit(c) }
        // Le menu Partager de macOS dépose ses fichiers dans un dossier du courrier, jamais ailleurs : son nom seul est cru.
        case "files":
            let room = Runner.box.appending(path: URL(fileURLWithPath: o.string("folder")).lastPathComponent, directoryHint: .isDirectory)
            guard room.lastPathComponent.hasPrefix("Partage-"), let l = try? FileManager.default.contentsOfDirectory(at: room, includingPropertiesForKeys: nil, options: .skipsHiddenFiles), !l.isEmpty else { return }
            // Hors du courrier d'abord : un pli relevé ne se relève pas deux fois.
            let away = FileManager.default.temporaryDirectory.appending(path: room.lastPathComponent); guard (try? FileManager.default.moveItem(at: room, to: away)) != nil else { return }
            keeper.keep(files: l.map { away.appending(path: $0.lastPathComponent) }.sorted { $0.lastPathComponent < $1.lastPathComponent })
        case "link": if let url, let c = keeper.keep(url: url) { settle(c.id); if o["whole"] as? Bool == true { keeper.travel(c.id) } }
        // Le texte d'une page déjà gardée, arrivé juste après elle.
        case "suite":
            guard let url else { return }; let key = Identity.clean(url).absoluteString
            if let info = o["page"] as? [String: Any] { WebReader.brought[key] = WebReader.Page(info: info, blocks: WebReader.blocks(info), url: url) }
            WebReader.promised[key] = nil
        // Un mot ajouté depuis la page : les #tags d'un côté, la note de l'autre.
        case "mot":
            guard let c = aim(o) else { return }
            let words = o.string("text").split(whereSeparator: \.isWhitespace).map(String.init), tags = words.filter { $0.hasPrefix("#") && $0.count > 1 }.map { $0.dropFirst().replacingOccurrences(of: "[-_]", with: " ", options: .regularExpression).clean }.filter { !$0.isEmpty }, note = words.filter { !$0.hasPrefix("#") }.joined(separator: " ").clipped(4000)
            // « #Cuisine » rejoint « cuisine » : l'orthographe déjà prise l'emporte.
            let mine = model.store.vocabulary, spelled = tags.map { t in mine.first { $0.tag.folded == t.folded }?.tag ?? t }
            model.store.update(c.id) { c in c.tags += spelled.filter { t in !c.tags.contains { $0.folded == t.folded } }; if !note.isEmpty { c.memo = [c.memo, note].filter { !$0.clean.isEmpty }.joined(separator: "\n") } }
        // Seul ce qui vient d'arriver se reprend ainsi : une vieille carte ne s'oublie que dans Mind.
        case "oubli": if let c = aim(o), Date().timeIntervalSince(c.created) < 300 { model.forget([c.id]) }
        case "page":
            guard let url else { return }; let key = Identity.clean(url).absoluteString
            var tip: [String: String] = [:]; for k in ["title", "image", "by", "isbn", "price", "brand", "sells"] { let v = o.string(k); if !v.clean.isEmpty, v.count < 1200 { tip[k] = v } }
            keeper.tips = [key: tip]
            if let info = o["page"] as? [String: Any] { WebReader.brought[key] = WebReader.Page(info: info, blocks: WebReader.blocks(info), url: url) } else if o["more"] as? Bool == true { WebReader.promised[key] = Date() }
            settle(keeper.keep(url: url)?.id)
        case "ouvrir": if o.string("q").clean.isEmpty { model.front() } else { model.reveal(words: o.string("q")) }
        default: break
        }
    }
    /// La carte dont parle ce mot. Une image ou un passage ne se confond jamais avec la page d'où ils viennent : sans trace d'eux, rien ne bouge.
    private func aim(_ o: [String: Any]) -> Card? { fates[o.string("mark")].flatMap { model.store[$0] } ?? (["image", "text"].contains(o.string("of")) ? nil : o.string("url").webURL.flatMap(card)) }
    private func card(_ url: URL) -> Card? { let key = Identity.clean(url).absoluteString; return model.store.alive.first { $0.url == key && $0.kind != .highlight && !$0.example } }
    /// Un nom de fichier ou une suite de chiffres ne nomme rien.
    private static func caption(_ s: String) -> String { s.count < 3 || s.range(of: "^[\\w-]+\\.(jpe?g|png|webp|gif|avif)$|^[\\d_-]+$", options: [.regularExpression, .caseInsensitive]) != nil ? "" : s.clipped(140) }
}
