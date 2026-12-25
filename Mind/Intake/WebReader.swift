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
        /// Une rubrique ou un sommaire est fait de liens. Un article, lui, se lit d'un bout à l'autre.
        var reads: Bool {
            guard url.path().count > 1 else { return false }
            let news = thing("Article", "NewsArticle", "BlogPosting", "TechArticle", "Report", "ScholarlyArticle", "OpinionNewsArticle"), prose = info["prose"] as? Int ?? textLength, tied = info["tied"] as? Double ?? 0
            // Une page qui se dit article sans le prouver doit au moins montrer de vrais paragraphes.
            let said = news != nil || self["type"] == "article" && (info["prose"] as? Int ?? 700) >= 250
            // Un rayon de magasin est long, mais ce ne sont que des étiquettes.
            return (news != nil || shelf < 10) && (said ? textLength > 500 && tied < 0.75 : textLength > 1500 && tied < 0.45 && prose > 700)
        }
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
        // Un magasin montre son vrai prix à qui le visite, et souvent une porte close aux programmes.
        if let mine, mine.goods?.price.isEmpty == false { return mine }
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
        if capture { config.userContentController.addUserScript(WKUserScript(source: Self.awake, injectionTime: .atDocumentStart, forMainFrameOnly: true)) }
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
        if capture, !page.reads, let cg = await portrait(info["height"] as? Double ?? 860) {
            page.shot = NSBitmapImageRep(cgImage: cg).representation(using: .jpeg, properties: [.compressionFactor: 0.84])
        }
        return page
    }
    /// La page se croit regardée : ce qui attend d'être vu pour apparaître apparaît, et les animations sont déjà finies.
    private static let awake = """
    (() => {
      const still = window.matchMedia.bind(window);
      window.matchMedia = q => /prefers-reduced-motion/.test(q) ? { matches: !/no-preference/.test(q), media: q, onchange: null, addListener() {}, removeListener() {}, addEventListener() {}, removeEventListener() {}, dispatchEvent() { return false } } : still(q);
      try { Object.defineProperty(document, 'hidden', { get: () => false }); Object.defineProperty(document, 'visibilityState', { get: () => 'visible' }) } catch {}
      window.requestAnimationFrame = f => setTimeout(() => f(performance.now()), 16); window.cancelAnimationFrame = clearTimeout;
      window.IntersectionObserver = class {
        constructor(f) { this.f = f; this.root = null; this.rootMargin = '0px'; this.thresholds = [0] }
        observe(e) { setTimeout(() => { const r = e.getBoundingClientRect(); try { this.f([{ isIntersecting: true, intersectionRatio: 1, target: e, boundingClientRect: r, intersectionRect: r, rootBounds: r, time: performance.now() }], this) } catch {} }, 30) }
        unobserve() {} disconnect() {} takeRecords() { return [] }
      };
    })();
    """
    /// Trois écrans de la page, pris l'un après l'autre et mis bout à bout : un écran étiré déformerait tout ce qui se règle sur sa hauteur.
    private func portrait(_ whole: Double) async -> CGImage? {
        let wide = 1240.0, tall = 860.0, screens = min(3, max(1, Int((whole / tall).rounded(.up))))
        _ = try? await web.evaluateJavaScript("""
        (() => { const s = document.createElement('style'); s.textContent = '*,*::before,*::after{transition:none!important;scroll-behavior:auto!important}::-webkit-scrollbar{display:none}#onetrust-consent-sdk,#didomi-host,.qc-cmp2-container,#CybotCookiebotDialog,#usercentrics-root,.fc-consent-root,#axeptio_overlay,#tarteaucitronRoot,.cky-consent-container,.cc-window,[id^="sp_message_container"],[class*="cookie-banner" i],[id*="cookie-banner" i],[class*="cookie-consent" i],[id*="cookie-consent" i]{display:none!important}'; document.head.append(s);
          for (const a of document.getAnimations()) { try { a.effect.getTiming().iterations === Infinity ? a.pause() : a.finish() } catch {} }
          for (const i of document.querySelectorAll('img[loading="lazy"]')) i.loading = 'eager'; window.scrollTo(0, document.body.scrollHeight); return 1 })()
        """)
        try? await Task.sleep(for: .milliseconds(450))
        var parts: [(CGImage, Double)] = [], last = -1.0
        for i in 0..<screens {
            // Un en-tête qui suit la lecture ne se montre qu'une fois, tout en haut.
            let hide = i == 1 ? "for (const e of document.querySelectorAll('body *')) { const p = getComputedStyle(e).position; if (p === 'fixed' || p === 'sticky') e.style.setProperty('visibility', 'hidden', 'important') };" : ""
            let y = (try? await web.evaluateJavaScript("(() => { \(hide) window.scrollTo(0, \(Double(i) * tall)); for (const a of document.getAnimations()) { try { if (a.effect.getTiming().iterations !== Infinity) a.finish() } catch {} } return window.scrollY })()") as? Double) ?? 0
            guard y > last else { break }; last = y
            try? await Task.sleep(for: .milliseconds(i == 0 ? 420 : 240))
            let shot = WKSnapshotConfiguration(); shot.snapshotWidth = 1240; shot.afterScreenUpdates = true
            guard let image = try? await web.takeSnapshot(configuration: shot), let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { break }
            parts.append((cg, y))
        }
        guard let first = parts.first else { return nil }; if parts.count == 1 { return first.0 }
        // 1 240 points de large suffisent à lire la page dans sa fenêtre.
        let k = min(1.3, Double(first.0.width) / wide), high = parts.last!.1 + tall
        guard let c = CGContext(data: nil, width: Int(wide * k), height: Int(high * k), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return first.0 }
        c.interpolationQuality = .high; for (i, y) in parts.reversed() { c.draw(i, in: CGRect(x: 0, y: (high - y - tall) * k, width: wide * k, height: tall * k)) }
        return c.makeImage()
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

extension WebReader.Page {
    /// Ce que la page vend, si elle vend quelque chose : ses données publiées d'abord, puis ce qu'elle montre.
    var goods: Goods? {
        let seen = info["goods"] as? [String: Any] ?? [:], sells = seen["sells"] as? Bool == true, shown = seen.string("price"), told = Goods.find(ld)
        // Un essai comparatif parle de produits, il n'en vend pas. Un rayon en montre vingt.
        if !sells, self["type"] == "article" || thing("Article", "NewsArticle", "BlogPosting", "Review", "CollectionPage") != nil && told == nil { return nil }
        let crowd = ld.filter { !Goods.types.isDisjoint(with: Goods.kinds($0)) }.count > 3 && !sells
        // Un rayon aligne les prix ; une fiche en montre quelques-uns, et publie d'ordinaire le sien.
        guard !crowd, told != nil || shelf < 14, told != nil || self["type"].hasPrefix("product") && !self["type"].contains("group") || !self["price"].isEmpty || sells && !shown.isEmpty && url.path().count > 1 else { return nil }
        var g = told.map { Goods($0, page: url.absoluteString) } ?? Goods()
        if g.price.isEmpty { g.price = Goods.money(self["price"], self["currency"].isEmpty ? Goods.symbol(shown) : self["currency"]) }
        if g.price.isEmpty { g.price = Goods.money(shown) }
        if g.was.isEmpty, let old = Goods.amount(seen.string("was")), let now = Goods.amount(g.price), old > now * 1.02, old < now * 12 { g.was = Goods.money(old, Goods.symbol(g.price)) }
        if g.brand.isEmpty { g.brand = self["brand"].isEmpty ? seen.string("brand") : self["brand"] }
        if g.stock.isEmpty { g.stock = Goods.shelf(seen.string("stock")) }
        if g.score.isEmpty, let v = Goods.amount(seen.string("score")), v > 0 { g.score = Goods.mark(v, of: 5, count: Goods.amount(seen.string("votes")).map(Int.init) ?? 0) }
        var known = Set(g.images.map(Goods.plate)); for u in seen["images"] as? [String] ?? [] where known.insert(Goods.plate(u)).inserted { g.images.append(u) }
        return g
    }
    /// Combien de prix la page aligne.
    var shelf: Int { (info["goods"] as? [String: Any])?["shelf"] as? Int ?? 0 }
    /// Une maison ou un appartement à vendre ou à louer.
    var home: Goods? {
        let seen = info["goods"] as? [String: Any] ?? [:], told = Goods.home(ld), known = (url.host() ?? "").range(of: "seloger|bienici|pap\\.fr|logic-immo|immo|zillow|rightmove|redfin|idealista|proprietes", options: .regularExpression) != nil || url.path().contains("immobili")
        guard told != nil || known else { return nil }
        var g = Goods(home: told ?? [:], title: self["title"], words: self["description"] + " \n " + seen.string("intro"))
        if g.price.isEmpty { g.price = Goods.money(self["price"].isEmpty ? seen.string("price") : self["price"], self["currency"]) }
        if g.price.isEmpty, let p = Goods.find(ld) { g.price = Goods(p).price }
        guard g.home["Surface"] != nil || g.home["Pièces"] != nil || g.home["Chambres"] != nil, !g.price.isEmpty || told != nil else { return nil }
        g.name = ""; g.from = false; g.score = ""; g.images += (seen["images"] as? [String] ?? []).filter { !g.images.contains($0) }
        return g
    }
}
