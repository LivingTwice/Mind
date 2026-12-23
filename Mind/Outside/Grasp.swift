import AppKit
import ApplicationServices

/// Prend ce que la personne a sous les yeux dans une autre app : la page, la sélection, les fichiers, un morceau d'écran.
/// Rien ne se lit sans un geste, et macOS demande son accord avant la première fois.
enum Grasp {
    struct Page: Equatable, Sendable { var url: URL, title: String }
    enum Fault: Error { case refused, silent }

    static let safari: Set = ["com.apple.Safari", "com.apple.SafariTechnologyPreview"]
    static let chromium: Set = ["com.google.Chrome", "com.google.Chrome.canary", "com.brave.Browser", "com.microsoft.edgemac", "company.thebrowser.Browser", "company.thebrowser.dia", "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "org.chromium.Chromium", "ai.perplexity.comet"]
    static let finder = "com.apple.finder"
    static func isBrowser(_ id: String) -> Bool { safari.contains(id) || chromium.contains(id) }

    // MARK: Autorisations

    /// Lire la sélection d'une autre app : Accessibilité.
    static var trusted: Bool { AXIsProcessTrusted() }
    static func askTrust() { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
    /// Photographier l'écran : Enregistrement de l'écran.
    static var sees: Bool { CGPreflightScreenCaptureAccess() }
    /// Vrai si macOS laisse déjà Mind interroger cette app, sans rien demander.
    static func allowed(_ id: String) async -> Bool {
        await Task.detached {
            let target = NSAppleEventDescriptor(bundleIdentifier: id); guard let d = target.aeDesc else { return false }
            return AEDeterminePermissionToAutomateTarget(d, typeWildCard, typeWildCard, false) == noErr
        }.value
    }
    enum Right: String { case accessibility = "Privacy_Accessibility", screen = "Privacy_ScreenCapture", automation = "Privacy_Automation" }
    @MainActor static func settings(_ r: Right) { if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + r.rawValue) { NSWorkspace.shared.open(u) } }

    // MARK: Le navigateur et le Finder

    static func script(page id: String) -> String {
        let spot = safari.contains(id) ? ("URL of front document", "name of front document") : ("URL of active tab of front window", "title of active tab of front window")
        return "tell application id \"\(id)\" to return (\(spot.0)) & linefeed & (\(spot.1))"
    }
    static let chosen = "tell application id \"com.apple.finder\" to set chosen to selection as alias list\nset out to \"\"\nrepeat with f in chosen\nset out to out & POSIX path of f & linefeed\nend repeat\nreturn out"

    static func page(_ id: String) async throws -> Page? { read(page: try await ask(script(page: id))) }
    static func files() async throws -> [URL] { read(files: try await ask(chosen)) }
    static func read(page s: String) -> Page? {
        let l = s.components(separatedBy: "\n"); guard let u = l.first?.webURL else { return nil }
        return Page(url: u, title: l.dropFirst().joined(separator: " ").clean)
    }
    static func read(files s: String) -> [URL] { s.components(separatedBy: "\n").filter { $0.hasPrefix("/") && FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) } }

    /// La question passe par un programme à part : une app qui tarde à répondre ne fige pas Mind.
    private static func ask(_ script: String) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let p = Process(), out = Pipe(), err = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript"); p.arguments = ["-e", script]; p.standardOutput = out; p.standardError = err
            try p.run()
            // Le temps de répondre à la question de macOS, la première fois.
            let late = DispatchWorkItem { p.terminate() }; DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: late)
            let said = out.fileHandleForReading.readDataToEndOfFile(), why = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); p.waitUntilExit(); late.cancel()
            if p.terminationStatus != 0 { throw why.contains("-1743") ? Fault.refused : Fault.silent }
            return String(decoding: said, as: UTF8.self).trimmingCharacters(in: .newlines)
        }.value
    }

    // MARK: La sélection

    /// Le texte choisi dans l'app de devant, tel qu'elle le montre aux lecteurs d'écran.
    static func said(_ pid: pid_t) async -> String {
        await Task.detached(priority: .userInitiated) {
            func ask(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
            let app = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(app, 0.6)
            guard let focus = ask(app, kAXFocusedUIElementAttribute), CFGetTypeID(focus) == AXUIElementGetTypeID() else { return "" }
            return (ask(focus as! AXUIElement, kAXSelectedTextAttribute) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }.value
    }
    /// Quand l'app ne sait pas dire ce qui est choisi, on lui demande de le copier, puis le presse-papiers retrouve ce qu'il portait.
    @MainActor static func copied(_ then: (NSPasteboard) -> Bool) async -> Bool {
        let b = NSPasteboard.general, before = b.changeCount
        let had = (b.pasteboardItems ?? []).map { i -> NSPasteboardItem in let n = NSPasteboardItem(); for t in i.types { if let d = i.data(forType: t) { n.setData(d, forType: t) } }; return n }
        // Les touches du raccourci sont encore enfoncées : ⌃⌥ se mêlerait au ⌘C.
        for _ in 0..<40 { if CGEventSource.flagsState(.combinedSessionState).intersection([.maskControl, .maskAlternate, .maskShift, .maskCommand]).isEmpty { break }; try? await Task.sleep(for: .milliseconds(25)) }
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] { let e = CGEvent(keyboardEventSource: source, virtualKey: 8, keyDown: down); e?.flags = .maskCommand; e?.post(tap: .cgSessionEventTap) }
        for _ in 0..<24 where b.changeCount == before { try? await Task.sleep(for: .milliseconds(25)) }
        guard b.changeCount != before else { return false }
        let ok = then(b)
        b.clearContents(); if !had.isEmpty { b.writeObjects(had) }
        return ok
    }

    // MARK: L'écran

    /// La mire de macOS : un cadre à la main, ou une fenêtre avec Espace. Rien si l'on renonce.
    static func snap() async -> URL? {
        let day = Date().formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) à \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)", timeZone: .current, calendar: .current))
        let to = FileManager.default.temporaryDirectory.appending(path: "Capture d’écran \(day).png")
        return await Task.detached {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-i", "-o", to.path]
            do { try p.run() } catch { return nil }; p.waitUntilExit()
            return FileManager.default.fileExists(atPath: to.path) ? to : nil
        }.value
    }
}

/// Les gestes qui partent d'une autre app et finissent en carte.
@MainActor final class Reach {
    private let model: Model, whisper: Whisper, mail: Mailroom
    init(_ m: Model, _ w: Whisper, _ mail: Mailroom) { model = m; whisper = w; self.mail = mail }

    /// Garde ce qui est choisi dans l'app de devant : des fichiers, un passage et sa page, ou un texte.
    func seize(_ app: NSRunningApplication? = NSWorkspace.shared.frontmostApplication) {
        guard let app, let id = app.bundleIdentifier, app.processIdentifier != getpid() else { whisper.say("Choisis d’abord quelque chose dans une autre app."); return }
        Task {
            if id == Grasp.finder { await files(); return }
            let web = Grasp.isBrowser(id)
            guard Grasp.trusted || web else { trust(); return }
            var words = Grasp.trusted ? await Grasp.said(app.processIdentifier) : ""
            if web {
                if words.isEmpty, Grasp.trusted { _ = await Grasp.copied { b in words = b.string(forType: .string)?.clean ?? ""; return true } }
                await page(id, app.localizedName ?? "Le navigateur", words); return
            }
            if !words.isEmpty { model.keeper.keep(text: words); return }
            let keeper = model.keeper
            if !(await Grasp.copied { Pouch.take($0, keeper) }) { whisper.say("Rien n’est sélectionné dans \(app.localizedName ?? "cette app").") }
        }
    }
    /// Les fichiers choisis dans le Finder.
    func files() async {
        do { let l = try await Grasp.files(); if l.isEmpty { whisper.say("Rien n’est sélectionné dans le Finder.") } else { model.keeper.keep(files: l) } }
        catch { refuse("le Finder", error) }
    }
    /// La page de devant, ou le passage que l'on y a choisi.
    func page(_ id: String, _ name: String, _ words: String = "") async {
        do {
            guard let p = try await Grasp.page(id) else { whisper.say("\(name) ne montre aucune page à garder."); return }
            if words.isEmpty { model.keeper.keep(url: p.url, title: p.title) } else { mail.deliver(["kind": "text", "text": words, "url": p.url.absoluteString, "title": p.title]) }
        } catch { refuse(name, error) }
    }
    func snap() {
        // La première demande ouvre la question de macOS. Refusée une fois, elle ne revient plus : on montre où changer d'avis.
        guard Grasp.sees || CGRequestScreenCaptureAccess() else { whisper.say("Pour garder un morceau d’écran, macOS doit autoriser Mind à le voir.", [.init(name: "Autoriser") { Grasp.settings(.screen) }], for: 9); return }
        Task { if let u = await Grasp.snap() { model.keeper.keep(files: [u]) } }
    }
    func trust() { whisper.say("Pour lire ce que tu choisis ailleurs, Mind a besoin de l’Accessibilité.", [.init(name: "Autoriser") { Grasp.askTrust(); Grasp.settings(.accessibility) }], for: 9) }
    private func refuse(_ name: String, _ e: Error) {
        if case Grasp.Fault.refused = e { whisper.say("macOS ne laisse pas Mind interroger \(name).", [.init(name: "Autoriser") { Grasp.settings(.automation) }], for: 9) } else { whisper.say("\(name.prefix(1).uppercased() + name.dropFirst()) n’a rien à donner.") }
    }
}
