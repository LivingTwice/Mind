import AppKit
import WebKit

/// Ouvre une page dans une vue isolée, sans cookies, puis en extrait métadonnées, texte et aperçu.
@MainActor
final class WebReader: NSObject, WKNavigationDelegate {
    struct Page {
        var info: [String: Any] = [:]
        var blocks: [Block] = []
        var shot: Data?
        var url: URL
        subscript(_ key: String) -> String { info.string(key) }
        var ld: [[String: Any]] { info["ld"] as? [[String: Any]] ?? [] }
        var textLength: Int { info["text"] as? Int ?? 0 }
        func thing(_ types: String...) -> [String: Any]? {
            ld.first { o in
                let t = (o["@type"] as? [String]) ?? [(o["@type"] as? String) ?? ""]
                return t.contains { x in types.contains { x.caseInsensitiveCompare($0) == .orderedSame } }
            }
        }
    }

    static let script = (Bundle.main.url(forResource: "reader", withExtension: "js", subdirectory: "Extension")).flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "'{}'"
    private var web: WKWebView!
    private var window: NSWindow!
    private var loaded: CheckedContinuation<Bool, Never>?

    /// Ce que le navigateur a lu lui-même, abonnement et connexion compris. Sert une fois.
    static var brought: [String: Page] = [:]
    /// Pages dont le navigateur a promis le texte : il les suit de quelques instants.
    static var promised: [String: Date] = [:]
    static func arrival(_ address: String) async { while let d = promised[address], Date().timeIntervalSince(d) < 4 { try? await Task.sleep(for: .milliseconds(40)) }; promised[address] = nil }
    static func read(_ url: URL, capture: Bool) async -> Page? {
        await arrival(url.absoluteString)
        let mine = brought.removeValue(forKey: url.absoluteString)
        // Un vrai texte déjà lu par la personne vaut mieux que ce que le site montre à un inconnu.
        if let mine, mine.textLength > 900, !capture || mine["type"].contains("article") || mine.thing("Article", "NewsArticle", "BlogPosting", "Report", "ScholarlyArticle", "TechArticle") != nil { return mine }
        let got = await WebReader().run(url, capture)
        if let mine, got == nil || Identity.wall(got!["title"], url.host() ?? "", got!.textLength) || got!.textLength * 2 < mine.textLength { var p = mine; p.shot = got?.shot; return p }
        return got
    }

    private func run(_ url: URL, _ capture: Bool) async -> Page? {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1240, height: 860), configuration: config)
        web.customUserAgent = Net.agent
        web.navigationDelegate = self
        web.appearance = NSAppearance(named: .aqua)
        window = NSWindow(contentRect: web.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = web
        defer { web.stopLoading(); web.navigationDelegate = nil; window.contentView = nil; window.close() }

        let ok = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            loaded = c
            web.load(URLRequest(url: url, timeoutInterval: 18))
            // Certaines pages ne finissent jamais de charger : on lit ce qui est là.
            Task { [weak self] in try? await Task.sleep(for: .seconds(14)); self?.finish(true) }
            // D'autres traînent derrière leurs publicités : dès que le texte ne bouge plus, il est là.
            Task { [weak self] in
                var last = 0, calm = 0
                while let self, loaded != nil {
                    try? await Task.sleep(for: .milliseconds(220)); let n = await measure()
                    calm = n > 1500 && n == last ? calm + 1 : 0; last = n
                    if calm > 3 { finish(true) }
                }
            }
        }
        guard ok else { return nil }
        // Une page se compose encore un instant après son chargement. Vide, elle a droit à plus de patience.
        var last = -1
        for i in 0..<12 { try? await Task.sleep(for: .milliseconds(220)); let n = await measure(); if n == last, n > 240 && i > 1 || i > 7 { break }; last = n }
        guard let raw = try? await web.evaluateJavaScript(Self.script) as? String,
              let info = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any] else { return nil }
        var page = Page(info: info, url: web.url ?? url)
        page.blocks = Self.blocks(info)
        if capture {
            let height = min(3000, max(860, info["height"] as? Double ?? 860))
            web.setFrameSize(NSSize(width: 1240, height: height))
            window.setContentSize(NSSize(width: 1240, height: height))
            try? await Task.sleep(for: .milliseconds(500))
            let shot = WKSnapshotConfiguration()
            shot.snapshotWidth = 900
            if let image = try? await web.takeSnapshot(configuration: shot), let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                page.shot = NSBitmapImageRep(cgImage: cg).representation(using: .jpeg, properties: [.compressionFactor: 0.82])
            }
        }
        return page
    }
    /// Longueur du texte présent, zéro tant que la page n'est pas là.
    private func measure() async -> Int { (try? await web.evaluateJavaScript("location.protocol!='about:'&&document.body&&document.readyState!='loading'?(document.body.textContent||'').length:0") as? Int) ?? 0 }
    static func blocks(_ info: [String: Any]) -> [Block] {
        (info["blocks"] as? [[String: Any]] ?? []).map { b in
            var out = Block(form: Block.Form(rawValue: b.string("form")) ?? .paragraph, text: (b["text"] as? String) ?? "", file: b.string("file"))
            let spans = (b["spans"] as? [[String: Any]] ?? []).compactMap { s -> Block.Span? in guard let at = s["at"] as? Int, let n = s["n"] as? Int, at >= 0, n > 0, at + n <= out.text.utf16.count else { return nil }; return Block.Span(at: at, n: n, s: s.string("s")) }
            if !spans.isEmpty { out.spans = spans }; out.level = b["level"] as? Int
            return out
        }
    }
    /// Lit la page déjà ouverte dans une vue : ce que la personne a sous les yeux, connexion comprise.
    static func peek(_ web: WKWebView) async -> Page? {
        guard let url = web.url, let raw = try? await web.evaluateJavaScript("window.__mindPeek=1;" + script) as? String, let info = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any] else { return nil }
        return Page(info: info, blocks: blocks(info), url: url)
    }
    private func finish(_ ok: Bool) { loaded?.resume(returning: ok); loaded = nil }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(true) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish((error as NSError).code == NSURLErrorCancelled) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(false) }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        ["http", "https", "about", "data", "blob"].contains(action.request.url?.scheme ?? "") ? .allow : .cancel
    }
}
