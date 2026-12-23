import AppKit
import UniformTypeIdentifiers

/// Ce qu'une autre app tend à Mind, par un glisser, un collage ou un service : un seul endroit sait le lire.
@MainActor enum Pouch {
    static let types: [NSPasteboard.PasteboardType] = [.fileURL, .URL, .string, .png, .tiff, .init(UTType.jpeg.identifier), .init(UTType.heic.identifier)] + NSFilePromiseReceiver.readableDraggedTypes.map { .init($0) }
    enum Sort: String { case files = "le fichier", image = "l’image", link = "le lien", text = "le texte" }

    /// Devine ce que porte un presse-papiers à ses seules étiquettes. Son contenu n'est lu que si la personne le demande.
    static func sort(_ b: NSPasteboard) -> Sort? {
        let t = b.types ?? []
        // Un mot de passe copié depuis un trousseau se signale : Mind ne le propose jamais.
        if t.contains(where: { ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"].contains($0.rawValue) }) { return nil }
        if t.contains(.fileURL) { return .files }
        if t.contains(.URL) { return .link }
        if t.contains(.string) { return .text }
        return t.contains { UTType($0.rawValue)?.conforms(to: .image) == true } ? .image : nil
    }
    /// Une carte déplacée dans Mind n'est pas un import.
    static func welcomes(_ b: NSPasteboard) -> Bool {
        let t = b.types ?? []; return !t.contains(.init(UTType.mindCard.identifier)) && t.contains { types.contains($0) || UTType($0.rawValue)?.conforms(to: .image) == true }
    }
    /// Garde ce que porte ce presse-papiers. Faux s'il n'y a rien à garder.
    @discardableResult static func take(_ b: NSPasteboard, _ keeper: Keeper, space: String? = nil, tags: [String] = []) -> Bool {
        if let files = b.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty { keeper.keep(files: files, space: space, tags: tags); return true }
        let raw = b.string(forType: .string) ?? "", words = raw.clean, link = b.string(forType: .URL)?.webURL ?? words.webURL
        if !words.isEmpty, words.looseURL == nil { keeper.keep(text: raw, space: space, tags: tags); return true }
        let name = b.string(forType: .init("public.url-name"))?.clean ?? "", image = picture(b)
        func rest() -> Bool {
            if let image { keeper.keep(image: image, page: link.map(\.absoluteString) ?? "", space: space, tags: tags); return true }
            if let link { keeper.keep(url: link, title: name, space: space, tags: tags); return true }
            if !words.isEmpty { keeper.keep(text: raw, space: space, tags: tags); return true }
            return false
        }
        // Photos, Mail ou Safari promettent un fichier qu'ils n'écrivent qu'une fois le geste fini. S'il ne vient pas, on garde ce qui l'accompagnait.
        let promises = b.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
        guard !promises.isEmpty else { return rest() }
        final class Basket: @unchecked Sendable { let lock = NSLock(); var files: [URL] = [], done = false }
        let room = FileManager.default.temporaryDirectory.appending(path: "Depot-" + UUID().uuidString), basket = Basket(), group = DispatchGroup(), line = OperationQueue()
        guard (try? FileManager.default.createDirectory(at: room, withIntermediateDirectories: true)) != nil else { return rest() }
        line.maxConcurrentOperationCount = 1
        for p in promises {
            group.enter(); var first = true
            p.receivePromisedFiles(atDestination: room, options: [:], operationQueue: line) { url, error in
                // Un fichier qui arrive après les autres entre à son tour.
                let late = basket.lock.withLock { () -> Bool in if error == nil, !basket.done { basket.files.append(url) }; return basket.done }
                if late, error == nil { Task { @MainActor in keeper.keep(files: [url], space: space, tags: tags) } }
                if first { first = false; group.leave() }
            }
        }
        group.notify(queue: .main) { MainActor.assumeIsolated {
            let files = basket.lock.withLock { basket.done = true; return basket.files }
            if files.isEmpty { _ = rest() } else { keeper.keep(files: files, space: space, tags: tags) }
        } }
        return true
    }
    /// L'image portée, dans son format d'origine quand il est là.
    private static func picture(_ b: NSPasteboard) -> Data? {
        for t in [UTType.jpeg, .heic, .png] { if let d = b.data(forType: .init(t.identifier)) { return d } }
        return b.data(forType: .tiff).flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }
    }
}

/// Une surface qui reçoit les dépôts, posée sous ce qu'elle montre.
final class DropPad: NSView {
    var over: (Bool) -> Void = { _ in }, take: (NSPasteboard) -> Bool = { _ in false }
    init(_ content: NSView, frame: NSRect) {
        super.init(frame: frame); registerForDraggedTypes(Pouch.types)
        content.frame = bounds; content.autoresizingMask = [.width, .height]; addSubview(content)
    }
    required init?(coder: NSCoder) { nil }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { guard Pouch.welcomes(s.draggingPasteboard) else { return [] }; over(true); return .copy }
    override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { Pouch.welcomes(s.draggingPasteboard) ? .copy : [] }
    override func draggingExited(_ s: NSDraggingInfo?) { over(false) }
    override func draggingEnded(_ s: NSDraggingInfo) { over(false) }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool { over(false); return take(s.draggingPasteboard) }
}

/// Une feuille de verre posée au-dessus des autres apps, sans jamais les faire passer derrière.
final class Pane: NSPanel {
    private let writes: Bool
    var escape: () -> Void = {}
    init(_ size: NSSize, level: NSWindow.Level = .floating, writes: Bool = false) {
        self.writes = writes
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false; self.level = level; isReleasedWhenClosed = false; hidesOnDeactivate = false; animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        // Mind cachée, sa feuille se montre quand même.
        canHide = false
    }
    override var canBecomeKey: Bool { writes }
    override func cancelOperation(_ s: Any?) { escape() }
    /// L'écran où se trouve la souris.
    static var room: NSRect { (NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main)?.visibleFrame ?? .zero }
    /// En haut, au milieu de l'écran où l'on travaille.
    func hang(_ drop: CGFloat) { let r = Self.room; setFrameOrigin(NSPoint(x: r.midX - frame.width / 2, y: r.maxY - frame.height - drop)) }
}
