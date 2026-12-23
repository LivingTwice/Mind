import AppKit
import WebKit

/// Garde un site entier : ses pages, lues une à une depuis celle que l'on a gardée, mises bout à bout avec leur sommaire. Elles se relisent ensuite sans réseau, même quand le site aura disparu.
@MainActor final class Voyage {
    struct Leaf { var url: URL, title: String, blocks: [Block], links: [URL] }
    /// Assez pour un blog, une documentation ou un site personnel. Au-delà, ce n'est plus une lecture.
    static let limit = 60
    /// Un site lent s'arrête là où il en est, plutôt que de tourner sans fin.
    static let patience = 150.0
    private let born = Date()
    private var weight = 0
    private var start: URL, root: String
    let media: URL
    private var forbidden: [String] = [], seen: Set<String> = [], queue: [URL] = [], halted = false, taken = 0
    /// Chaque page garde son rang de découverte : le sommaire suit l'ordre du site, pas celui des réponses.
    private var found: [(rank: Int, leaf: Leaf)] = []
    var leaves: [Leaf] { found.sorted { $0.rank < $1.rank }.map(\.leaf) }

    init(_ start: URL, media: URL) { self.start = start; self.media = media; root = Self.scope(start) }
    func stop() { halted = true }

    /// « exemple.fr/docs/debut.html » : le voyage reste dans « /docs/ ». Depuis l'accueil, ou l'accueil d'une langue, il va partout.
    nonisolated static func scope(_ url: URL) -> String {
        let path = url.path().isEmpty ? "/" : url.path()
        if path.range(of: "^/([a-z]{2}([-_][a-zA-Z]{2})?/?)?(index\\.\\w+)?$", options: .regularExpression) != nil { return path.count < 3 || path.hasPrefix("/index") ? "/" : "/" + (path.split(separator: "/").first.map(String.init) ?? "") }
        let last = path.split(separator: "/").last.map(String.init) ?? ""
        // Une adresse qui finit par une barre ou sans extension peut être un dossier : c'est lui, s'il n'est pas déjà une page rangée plus bas.
        if path.hasSuffix("/") && !last.contains(".") { let parts = path.split(separator: "/"); return parts.count < 2 ? path : "/" + parts.dropLast(parts.count > 2 ? 1 : 0).joined(separator: "/") + "/" }
        return String(path[...(path.lastIndex(of: "/") ?? path.startIndex)])
    }
    nonisolated static func host(_ url: URL) -> String { (url.host() ?? "").lowercased().replacingOccurrences(of: "^(www|m)\\.", with: "", options: .regularExpression) }
    /// Deux adresses pour une même page n'en font qu'une.
    nonisolated static func key(_ url: URL) -> String {
        var p = url.path(percentEncoded: false).replacingOccurrences(of: "/index\\.(html?|php)$", with: "/", options: .regularExpression)
        while p.count > 1, p.hasSuffix("/") { p.removeLast() }
        return host(url) + (p.isEmpty ? "/" : p)
    }
    /// Une page à lire : du même site, dans la même partie, et qui n'est ni un fichier, ni un compte, ni un panier, ni une liste d'étiquettes.
    nonisolated static func fits(_ url: URL, home: URL, root: String, forbidden: [String] = []) -> Bool {
        guard ["http", "https"].contains(url.scheme ?? ""), host(url) == host(home), (url.query() ?? "").isEmpty else { return false }
        let p = url.path(percentEncoded: false).lowercased()
        guard p.hasPrefix(root.removingPercentEncoding?.lowercased() ?? root) || key(url) == key(home) else { return false }
        if let e = p.split(separator: "/").last?.split(separator: ".").dropFirst().last, !["html", "htm", "php", "asp", "aspx", "jsp", "xhtml", "md"].contains(e), e.count < 6, e.contains(where: \.isLetter) { return false }
        if p.range(of: "/(login|log-in|signin|sign-in|signup|sign-up|register|connexion|inscription|account|compte|cart|panier|checkout|search|recherche|tag|tags|author|auteur|feed|rss|wp-admin|wp-json|wp-login|cgi-bin|privacy|privacy-policy|terms|cgu|cgv|cookies|mentions-legales|legal|print|share|amp)(/|\\.|$)|/page/\\d+", options: .regularExpression) != nil { return false }
        return !forbidden.contains { p.hasPrefix($0) }
    }
    /// Ce que le site demande aux programmes de laisser de côté.
    nonisolated static func rules(_ robots: String) -> [String] {
        var out: [String] = [], mine = false, heading = false
        for raw in robots.components(separatedBy: .newlines) {
            let l = raw.components(separatedBy: "#")[0].clean, parts = l.split(separator: ":", maxSplits: 1).map { String($0).clean }; guard parts.count == 2 else { continue }
            switch parts[0].lowercased() {
            case "user-agent": if !heading { mine = false }; heading = true; if parts[1] == "*" { mine = true }
            case "disallow": heading = false; if mine, !parts[1].isEmpty, !parts[1].contains("*"), !parts[1].contains("$") { out.append(parts[1].lowercased()) }
            default: heading = false
            }
        }
        return out
    }

    /// Lit le site, trois pages de front. `tell` reçoit le nombre de pages lues.
    func run(_ tell: @escaping (Int) -> Void) async {
        if let r = URL(string: "/robots.txt", relativeTo: start), let (d, _) = await Net.data(r.absoluteURL, limit: 500_000) { forbidden = Self.rules(String(decoding: d, as: UTF8.self)) }
        let looms = [Loom(), Loom(), Loom()]
        guard let first = await looms[0].weave(start) else { return }
        // Le site a déménagé : on le suit chez lui.
        if Self.host(first.url) != Self.host(start) { start = first.url; root = Self.scope(first.url) }
        seen.insert(Self.key(start)); seen.insert(Self.key(first.url)); found = [(0, first)]; tell(1); push(first.links)
        // Un accueil presque vide de liens : le plan du site les connaît.
        if queue.count < 12 { push(await sitemap()) }
        await withTaskGroup(of: Void.self) { group in
            for loom in looms { group.addTask { await self.work(loom, tell) } }
        }
    }
    private var busy = 0
    private func work(_ loom: Loom, _ tell: @escaping (Int) -> Void) async {
        while !halted, !Task.isCancelled, weight < 1_600_000, Date().timeIntervalSince(born) < Self.patience, found.count + busy < Self.limit {
            guard !queue.isEmpty else { if busy == 0 { return }; try? await Task.sleep(for: .milliseconds(120)); continue }
            let url = queue.removeFirst(); busy += 1; taken += 1; let rank = taken
            let leaf = await loom.weave(url); busy -= 1
            // Une page faite de liens guide le voyage sans rien donner à lire.
            if let leaf, !halted { push(leaf.links); if leaf.blocks.reduce(0, { $0 + $1.text.count }) > 220, !found.contains(where: { $0.leaf.blocks == leaf.blocks }) { found.append((rank, leaf)); weight += leaf.blocks.reduce(0) { $0 + $1.text.count }; tell(found.count) } }
            try? await Task.sleep(for: .milliseconds(120)) // On entre en visiteur, pas en foule.
        }
    }
    private func push(_ links: [URL]) { for u in links where queue.count < 400 && Self.fits(u, home: start, root: root, forbidden: forbidden) && seen.insert(Self.key(u)).inserted { queue.append(u) } }
    private func sitemap() async -> [URL] {
        guard let u = URL(string: "/sitemap.xml", relativeTo: start)?.absoluteURL, let (d, _) = await Net.data(u, limit: 8_000_000) else { return [] }
        func locs(_ d: Data) -> [URL] { String(decoding: d, as: UTF8.self).matches("<loc>\\s*(?:<!\\[CDATA\\[)?\\s*(https?://[^<\\]\\s]+)").prefix(600).compactMap { URL(string: $0[1].unescaped) } }
        var out = locs(d); let maps = out.filter { $0.pathExtension == "xml" }; out.removeAll { $0.pathExtension == "xml" || $0.pathExtension == "gz" }
        for m in maps.prefix(3) where out.count < 200 { if let (d, _) = await Net.data(m, limit: 8_000_000) { out += locs(d) } }
        return out
    }

    /// Les pages bout à bout : le titre de chacune, puis son texte, un rang plus bas. Leurs images viennent aussi, dans une juste mesure.
    func bound() async -> [Block] {
        let all = leaves, site = all.compactMap { $0.title.isEmpty ? nil : $0.title }
        // « Accueil | Mon site », « Contact | Mon site » : ce qui se répète d'une page à l'autre n'en nomme aucune.
        func tail(_ t: String) -> String? { t.range(of: "\\s+[|—–·-]\\s+[^|—–·]{2,60}$", options: .regularExpression).map { String(t[$0]) } }
        let common = Dictionary(grouping: site.compactMap(tail), by: \.self).filter { $0.value.count > 1 && $0.value.count * 2 > site.count }.keys
        var out: [Block] = [], wanted: [(Int, String, URL)] = []
        for (i, l) in all.enumerated() {
            var name = l.title; if let t = tail(name), common.contains(t) { name = String(name.dropLast(t.count)).clean }
            if name.isEmpty { name = Identity.slug(l.url) }; if name.isEmpty { name = i == 0 ? "Accueil" : l.url.path(percentEncoded: false) }
            out.append(Block(form: .heading, text: name, spans: [Block.Span(at: 0, n: name.utf16.count, s: l.url.absoluteString)], level: 2))
            let top = l.blocks.compactMap { $0.form == .heading ? $0.level : nil }.min() ?? 2
            for var b in l.blocks where !(b.form == .heading && b.text.folded == name.folded) {
                if b.form == .heading { b.level = min(6, 3 + max(0, (b.level ?? top) - top)) }
                if b.form == .image { guard wanted.count < 160 else { continue }; wanted.append((out.count, b.file, l.url)) }
                out.append(b)
            }
        }
        var kept: [Int: String] = [:]; let media = media
        await withTaskGroup(of: (Int, String?).self) { group in
            var line = wanted[...]
            func next() { if let (i, f, base) = line.popFirst() { group.addTask { (i, await Net.image(f, into: media, base: base)?.file) } } }
            for _ in 0..<5 { next() }
            for await (i, f) in group { if let f { kept[i] = f }; next() }
        }
        return out.enumerated().compactMap { i, b in guard b.form == .image else { return b }; guard let f = kept[i] else { return nil }; var b = b; b.file = f; return b }
    }
}

/// Lit une page sans la montrer : son texte seul, sans images, ni styles, ni scripts. Une page qui se compose toute seule est ouverte pour de bon.
@MainActor private final class Loom: NSObject, WKNavigationDelegate {
    private static var rules: WKContentRuleList?
    private var web: WKWebView?, loaded: CheckedContinuation<Void, Never>?

    func weave(_ url: URL) async -> Voyage.Leaf? {
        guard let (data, answer) = await Net.data(url, limit: 8_000_000), answer.mimeType?.contains("html") == true else { return nil }
        let end = answer.url ?? url
        if let leaf = await dry(Volume.text(data), end), leaf.blocks.reduce(0, { $0 + $1.text.count }) > 160 || leaf.links.count > 8 { return leaf }
        guard let p = await WebReader.read(url, capture: false), !Identity.wall(p["title"], url.host() ?? "", p.textLength) else { return nil }
        return .init(url: p.url, title: title(p.info), blocks: p.blocks, links: links(p.info))
    }
    private func title(_ info: [String: Any]) -> String { let h = info.string("heading"); return (h.count > 1 && h.count < 140 ? h : info.string("title").isEmpty ? info.string("page") : info.string("title")).unescaped.replacingOccurrences(of: "\\s*[¶#§]\\s*$", with: "", options: .regularExpression) }
    private func links(_ info: [String: Any]) -> [URL] { (info["links"] as? [String] ?? []).compactMap { URL(string: $0.components(separatedBy: "#")[0]) } }
    private func dry(_ html: String, _ url: URL) async -> Voyage.Leaf? {
        if Self.rules == nil { Self.rules = try? await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "mind.texte", encodedContentRuleList: "[{\"trigger\":{\"url-filter\":\".*\",\"resource-type\":[\"image\",\"style-sheet\",\"script\",\"font\",\"media\",\"raw\",\"svg-document\",\"popup\",\"websocket\",\"other\"]},\"action\":{\"type\":\"block\"}},{\"trigger\":{\"url-filter\":\".*\",\"load-type\":[\"third-party\"]},\"action\":{\"type\":\"block\"}}]") }
        let w: WKWebView
        if let web { w = web } else {
            let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent(); c.defaultWebpagePreferences.allowsContentJavaScript = false; if let r = Self.rules { c.userContentController.add(r) } else { return nil }
            w = WKWebView(frame: NSRect(x: 0, y: 0, width: 1240, height: 860), configuration: c); w.navigationDelegate = self; web = w
        }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            loaded = c; w.loadHTMLString(html, baseURL: url)
            Task { [weak self] in try? await Task.sleep(for: .seconds(6)); self?.finish() }
        }
        guard let raw = try? await w.evaluateJavaScript("window.__mindDry=1;" + WebReader.script) as? String, let info = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any] else { return nil }
        return .init(url: url, title: title(info), blocks: WebReader.blocks(info), links: links(info))
    }
    private func finish() { loaded?.resume(); loaded = nil }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { finish() }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { finish() }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { finish() }
}
