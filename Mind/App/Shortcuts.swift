import AppIntents
import SwiftUI

/// Mind dans l'app Raccourcis et dans Spotlight : garder, chercher, sans rien ouvrir d'autre.
struct KeepThis: AppIntent {
    static let title: LocalizedStringResource = "Garder dans Mind"
    static let description = IntentDescription("Garde un texte, un lien ou une liste de liens. Mind en tire la bonne carte.")
    @Parameter(title: "Texte ou lien", inputOptions: String.IntentInputOptions(multiline: true)) var text: String
    @Parameter(title: "Tags", description: "Séparés par des virgules.", default: "") var tags: String
    static var parameterSummary: some ParameterSummary { Summary("Garder \(\.$text) dans Mind") { \.$tags } }
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let c = Delegate.model.keeper.keep(text: text, tags: tags.components(separatedBy: ",").map(\.clean).filter { !$0.isEmpty })
        return .result(value: c?.link ?? "")
    }
}
struct KeepFiles: AppIntent {
    static let title: LocalizedStringResource = "Garder des fichiers dans Mind"
    static let description = IntentDescription("Images, PDF, EPUB, audio, vidéo, Markdown.")
    @Parameter(title: "Fichiers") var files: [IntentFile]
    static var parameterSummary: some ParameterSummary { Summary("Garder \(\.$files) dans Mind") }
    @MainActor func perform() async throws -> some IntentResult {
        // Raccourcis prête ses fichiers le temps de l'action : on en prend une copie, sous leur nom.
        let room = FileManager.default.temporaryDirectory.appending(path: "Raccourcis-" + UUID().uuidString); try FileManager.default.createDirectory(at: room, withIntermediateDirectories: true)
        var got: [URL] = []; for f in files { let to = room.appending(path: (f.filename as NSString).lastPathComponent); try f.data.write(to: to); got.append(to) }
        Delegate.model.keeper.keep(files: got); return .result()
    }
}
struct SearchMind: AppIntent {
    static let title: LocalizedStringResource = "Chercher dans Mind"
    static let description = IntentDescription("Ouvre Mind sur ce que tu cherches.")
    static let openAppWhenRun = true
    @Parameter(title: "Recherche") var words: String
    static var parameterSummary: some ParameterSummary { Summary("Chercher \(\.$words) dans Mind") }
    @MainActor func perform() async throws -> some IntentResult {
        Delegate.model.reveal(words: words); return .result()
    }
}
/// Pour Spotlight, le centre de contrôle ou une touche de souris : tout ce qui sait lancer un raccourci ouvre la barre.
struct OpenBar: AppIntent {
    static let title: LocalizedStringResource = "Ouvrir la barre de Mind"
    static let description = IntentDescription("Écrire, coller ou lâcher quelque chose, sans quitter ce que tu fais.")
    @MainActor func perform() async throws -> some IntentResult { Delegate.shared?.bar(); return .result() }
}
struct KeepScreen: AppIntent {
    static let title: LocalizedStringResource = "Garder un morceau d’écran dans Mind"
    static let description = IntentDescription("Choisis un cadre ou une fenêtre : Mind le garde et en lit le texte.")
    @MainActor func perform() async throws -> some IntentResult { Delegate.shared?.snap(); return .result() }
}
struct MindShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: KeepThis(), phrases: ["Garder dans \(.applicationName)"], shortTitle: "Garder", systemImageName: "tray.and.arrow.down")
        AppShortcut(intent: OpenBar(), phrases: ["Ouvrir la barre de \(.applicationName)"], shortTitle: "Ouvrir la barre", systemImageName: "rectangle.and.pencil.and.ellipsis")
        AppShortcut(intent: KeepScreen(), phrases: ["Garder un morceau d’écran dans \(.applicationName)"], shortTitle: "Morceau d’écran", systemImageName: "viewfinder")
        AppShortcut(intent: SearchMind(), phrases: ["Chercher dans \(.applicationName)"], shortTitle: "Chercher", systemImageName: "magnifyingglass")
    }
}
