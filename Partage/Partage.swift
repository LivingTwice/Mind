import AppKit
import UniformTypeIdentifiers

/// « Mind » dans le menu Partager de macOS. L'extension vit dans un bac à sable : elle ne voit que le courrier de Mind,
/// y dépose ce qu'on lui confie, comme le fait le navigateur, réveille l'app si elle dort, et s'efface.
@objc(Partage) final class Partage: NSViewController {
    private let word = NSTextField(labelWithString: "Je garde…")
    override func loadView() {
        let v = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 84))
        let serif = NSFont.systemFont(ofSize: 18).fontDescriptor.withDesign(.serif)?.withSymbolicTraits(.italic)
        word.font = serif.flatMap { NSFont(descriptor: $0, size: 18) } ?? .systemFont(ofSize: 18); word.alignment = .center; word.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(word)
        NSLayoutConstraint.activate([word.centerXAnchor.constraint(equalTo: v.centerXAnchor), word.centerYAnchor.constraint(equalTo: v.centerYAnchor), word.widthAnchor.constraint(lessThanOrEqualTo: v.widthAnchor, constant: -24), v.widthAnchor.constraint(equalToConstant: 260), v.heightAnchor.constraint(equalToConstant: 84)])
        view = v
    }
    override func viewDidAppear() {
        super.viewDidAppear()
        Task { @MainActor in
            let ok = await deposit(); word.stringValue = ok ? "C’est dans ton esprit." : "Rien à garder ici."
            if ok { wake() }
            try? await Task.sleep(for: .milliseconds(ok ? 650 : 1400))
            extensionContext?.completeRequest(returningItems: [])
        }
    }

    /// Le dossier de la personne, pas celui du bac à sable.
    private var box: URL {
        let home = getpwuid(getuid()).flatMap { $0.pointee.pw_dir }.map { String(cString: $0) } ?? NSHomeDirectory()
        #if DEBUG
        // Une copie de contrôle ne dépose jamais rien dans la vraie bibliothèque.
        let nook = "Mind Essai"
        #else
        let nook = "Mind"
        #endif
        return URL(fileURLWithPath: home).appending(path: "Library/Application Support/\(nook)/Courrier", directoryHint: .isDirectory)
    }
    private func deposit() async -> Bool {
        var links: [(URL, String)] = [], words: [String] = []
        let stamp = UUID().uuidString, room = box.appending(path: "Partage-" + stamp, directoryHint: .isDirectory); var kept = 0
        for item in extensionContext?.inputItems as? [NSExtensionItem] ?? [] {
            let title = item.attributedTitle?.string ?? item.attributedContentText?.string ?? ""
            for p in item.attachments ?? [] {
                // Un fichier d'abord, puis un lien, puis du texte : une page partagée porte souvent les trois.
                if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier), let u = await url(p, .fileURL), u.isFileURL { if copy(u, u.lastPathComponent, room) { kept += 1 } }
                else if p.hasItemConformingToTypeIdentifier(UTType.url.identifier), let u = await url(p, .url), !u.isFileURL { links.append((u, title)) }
                else if let t = [UTType.image, .movie, .audio, .pdf, .epub].first(where: { p.hasItemConformingToTypeIdentifier($0.identifier) }) { if await file(p, t, room) { kept += 1 } }
                else if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier), let s = await text(p) { words.append(s) }
                else if p.hasItemConformingToTypeIdentifier(UTType.data.identifier) { if await file(p, .data, room) { kept += 1 } }
            }
            // Certaines apps ne joignent rien : leur texte est dans le corps du partage.
            if (item.attachments ?? []).isEmpty, let s = item.attributedContentText?.string { words.append(s) }
        }
        var ok = kept > 0 && post(["kind": "files", "folder": room.lastPathComponent])
        let said = words.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if links.count == 1, !said.isEmpty, URL(string: said) != links[0].0, said != links[0].1 { return post(["kind": "text", "text": said, "url": links[0].0.absoluteString, "title": links[0].1]) || ok }
        for (u, t) in links { ok = post(["kind": "page", "url": u.absoluteString, "title": t]) || ok }
        if links.isEmpty, !said.isEmpty { ok = post(["kind": "text", "text": said]) || ok }
        return ok
    }
    private func post(_ o: [String: Any]) -> Bool {
        guard let d = try? JSONSerialization.data(withJSONObject: o) else { return false }
        return (try? d.write(to: box.appending(path: String(format: "%.4f-", Date().timeIntervalSince1970) + UUID().uuidString.prefix(6) + ".json"), options: .atomic)) != nil
    }
    private func copy(_ from: URL, _ name: String, _ room: URL) -> Bool {
        let open = from.startAccessingSecurityScopedResource(); defer { if open { from.stopAccessingSecurityScopedResource() } }
        try? FileManager.default.createDirectory(at: room, withIntermediateDirectories: true)
        var to = room.appending(path: name), n = 2
        while FileManager.default.fileExists(atPath: to.path) { to = room.appending(path: "\((name as NSString).deletingPathExtension) \(n).\((name as NSString).pathExtension)"); n += 1 }
        return (try? FileManager.default.copyItem(at: from, to: to)) != nil
    }
    private func url(_ p: NSItemProvider, _ t: UTType) async -> URL? {
        await withCheckedContinuation { done in p.loadItem(forTypeIdentifier: t.identifier) { v, _ in done.resume(returning: v as? URL ?? (v as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }) } }
    }
    private func text(_ p: NSItemProvider) async -> String? {
        await withCheckedContinuation { done in _ = p.loadObject(ofClass: String.self) { s, _ in done.resume(returning: s) } }
    }
    private func file(_ p: NSItemProvider, _ t: UTType, _ room: URL) async -> Bool {
        await withCheckedContinuation { done in
            _ = p.loadFileRepresentation(forTypeIdentifier: t.identifier) { u, _ in
                guard let u else { done.resume(returning: false); return }
                let own = p.suggestedName ?? "", name = own.isEmpty ? u.lastPathComponent : (own as NSString).pathExtension.isEmpty ? own + "." + u.pathExtension : own
                done.resume(returning: self.copy(u, name.replacingOccurrences(of: "/", with: "-"), room))
            }
        }
    }
    /// Mind dort peut-être : elle s'éveille sans se montrer, et relève son courrier.
    private func wake() {
        #if !DEBUG
        let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard app.pathExtension == "app", let id = Bundle(url: app)?.bundleIdentifier, NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else { return }
        let c = NSWorkspace.OpenConfiguration(); c.activates = false; c.hides = true; c.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: app, configuration: c)
        #endif
    }
}
