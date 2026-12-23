import AppKit
import ServiceManagement

/// Ce qui fait que Mind est là même quand on ne la voit pas.
@MainActor enum Presence {
    /// L'app s'éveille avec le Mac, ou pour recevoir un pli : personne n'a demandé sa fenêtre.
    static var discreet: Bool {
        if CommandLine.arguments.contains("--fond") || NSApp.isHidden { return true }
        guard let e = NSAppleEventManager.shared().currentAppleEvent, e.eventID == AEEventID(kAEOpenApplication) else { return false }
        return e.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }
    /// « Quitter » depuis le Dock ferme comme ⌘Q. Tout autre ordre, extinction du Mac ou mise à jour, arrête vraiment.
    static var fromDock: Bool {
        guard let e = NSAppleEventManager.shared().currentAppleEvent, e.eventID == AEEventID(kAEQuitApplication), let pid = e.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value else { return false }
        return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.dock"
    }

    // MARK: À la connexion

    static var rooted: Bool { SMAppService.mainApp.status == .enabled }
    /// Rend vrai si macOS a suivi.
    @discardableResult static func root(_ on: Bool) -> Bool {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {}
        return rooted == on
    }
    /// Une seule fois, et seulement pour la copie installée. Coupé dans les réglages de Mind ou du Mac, cela reste coupé.
    static func settle() {
        let d = UserDefaults.standard, home = Bundle.main.bundleURL.deletingLastPathComponent().path
        guard ProcessInfo.processInfo.environment["MIND_LIBRARY"] == nil, !d.bool(forKey: "rooted"), ["/Applications", NSHomeDirectory() + "/Applications"].contains(home) else { return }
        d.set(true, forKey: "rooted"); if !rooted { root(true) }
    }
}
