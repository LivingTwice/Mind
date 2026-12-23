import Foundation

/// Requêtes sans cookies ni identifiants. Aucune donnée personnelle n'est transmise.
enum Net {
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieAcceptPolicy = .never; c.httpShouldSetCookies = false; c.timeoutIntervalForRequest = 15; c.timeoutIntervalForResource = 60
        c.httpAdditionalHeaders = ["User-Agent": agent, "Accept-Language": "fr-FR,fr;q=0.9,en;q=0.6"]
        return URLSession(configuration: c)
    }()
    static let agent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

    /// Les encyclopédies veulent savoir qui les lit.
    static let name = "PersonalLibraryApp/1.0 (macOS; URLSession)"

    static func data(_ url: URL, limit: Int = 80_000_000, from page: String = "") async -> (Data, HTTPURLResponse)? {
        if let host = url.host(), ["wikipedia.org", "wikidata.org", "wikiquote.org", "wikisource.org", "wikimedia.org"].contains(where: host.hasSuffix) { return await Calm.shared.ask(url, limit) }
        // Certaines images ne se donnent qu'à qui vient de leur page.
        var ask = URLRequest(url: url); if !page.isEmpty { ask.setValue(page, forHTTPHeaderField: "Referer") }
        guard ["http", "https"].contains(url.scheme ?? ""), let (d, r) = try? await session.data(for: ask),
              let http = r as? HTTPURLResponse, (200..<300).contains(http.statusCode), d.count < limit else { return nil }
        return (d, http)
    }
    /// Questions restées sans réponse : ne rien trouver et ne pas avoir pu demander sont deux choses.
    static var misses: Int { get async { await Calm.shared.misses } }
    /// Le temps que l'encyclopédie demande encore, en secondes.
    static var pause: Double { get async { max(0, await Calm.shared.rest.timeIntervalSinceNow) } }
    /// Attend que l'encyclopédie accepte de nouveau des questions, sans retenir celles des autres.
    static func calm() async { let wait = await Calm.shared.rest.timeIntervalSinceNow; if wait > 0 { try? await Task.sleep(for: .seconds(min(wait, 180))) } }
    static func json(_ string: String) async -> Any? {
        guard let url = URL(string: string), let (d, _) = await data(url) else { return nil }
        return try? JSONSerialization.jsonObject(with: d)
    }
    /// Une page telle qu'un lecteur l'ouvre. Ne pas exister et ne pas répondre sont deux choses.
    enum Answer: Sendable { case page(String, URL), none, silent }
    static func page(_ address: String) async -> Answer {
        guard let url = URL(string: address), let host = url.host() else { return .none }
        var r = URLRequest(url: url); if host.contains("wiki") { r.setValue(name, forHTTPHeaderField: "User-Agent") }
        for turn in 0..<2 {
            if turn > 0 { try? await Task.sleep(for: .seconds(1.5)) }
            guard !Task.isCancelled, let (d, answer) = try? await session.data(for: r), let http = answer as? HTTPURLResponse else { continue }
            if (200..<300).contains(http.statusCode), d.count < 12_000_000 { return .page(text(d, http), http.url ?? url) }
            if [404, 410].contains(http.statusCode) { return .none }
        }
        return .silent
    }
    /// Les vieux sites n'écrivent pas leurs accents comme les autres.
    private static func text(_ d: Data, _ http: HTTPURLResponse) -> String {
        if ["iso-8859-1", "windows-1252"].contains(http.textEncodingName?.lowercased() ?? ""), let s = String(data: d, encoding: .windowsCP1252) { return s }
        return String(decoding: d, as: UTF8.self)
    }
    /// Certains sites ne cherchent qu'à travers leur formulaire. `latin` : il lit les accents à l'ancienne.
    static func form(_ address: String, _ fields: [String: String], latin: Bool = false) async -> String? {
        guard let url = URL(string: address) else { return nil }
        var r = URLRequest(url: url), c = URLComponents(); c.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
        r.httpMethod = "POST"; r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type"); r.httpBody = Data((latin ? fields.map { "\($0.key)=" + Self.latin($0.value) }.joined(separator: "&") : (c.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")).utf8)
        guard let (d, answer) = try? await session.data(for: r), let http = answer as? HTTPURLResponse, (200..<300).contains(http.statusCode), d.count < 8_000_000 else { return nil }
        return latin ? text(d, http) : String(decoding: d, as: UTF8.self)
    }
    /// Une question posée en JSON, et sa réponse.
    static func ask(_ address: String, _ what: [String: Any], _ heads: [String: String] = [:]) async -> Any? {
        guard let url = URL(string: address), let body = try? JSONSerialization.data(withJSONObject: what) else { return nil }
        var r = URLRequest(url: url); r.httpMethod = "POST"; r.httpBody = body; r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (k, v) in heads { r.setValue(v, forHTTPHeaderField: k) }
        guard let (d, answer) = try? await session.data(for: r), let http = answer as? HTTPURLResponse, (200..<300).contains(http.statusCode), d.count < 8_000_000 else { return nil }
        return try? JSONSerialization.jsonObject(with: d)
    }
    private static func latin(_ s: String) -> String {
        (s.data(using: .windowsCP1252, allowLossyConversion: true) ?? Data()).map { b in
            let c = Character(UnicodeScalar(b)); return b < 128 && (c.isLetter || c.isNumber) ? String(c) : String(format: "%%%02X", b)
        }.joined()
    }
    static func query(_ base: String, _ items: [String: String]) -> String {
        var c = URLComponents(string: base)!
        c.queryItems = (c.queryItems ?? []) + items.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c.string ?? base
    }
    /// Télécharge une image et vérifie qu'elle se décode avant de la garder.
    static func image(_ address: String, into media: URL, base: URL? = nil) async -> (file: String, aspect: Double)? {
        guard let url = URL(string: address, relativeTo: base)?.absoluteURL else { return nil }
        let bytes: Data
        if url.scheme == "data" { guard let d = try? Data(contentsOf: url) else { return nil }; bytes = d }
        else { guard let (d, _) = await data(url, limit: 40_000_000) else { return nil }; bytes = d }
        guard bytes.count > 300 else { return nil }
        let ext = bytes.imageExtension
        guard let ext, let name = try? Store.keep(bytes, ext, in: media) else { return nil }
        let file = media.appending(path: name)
        guard let thumb = Eye.thumbnail(file, 120), thumb.width > 20 else { try? FileManager.default.removeItem(at: file); return nil }
        return (name, Eye.aspect(file))
    }
}

/// Wikipédia demande aux programmes de se présenter comme tels et de ne poser qu'une question à la fois. Quand elle dit d'attendre, on attend.
private actor Calm {
    static let shared = Calm()
    private var last: Task<Void, Never>?
    private(set) var rest = Date.distantPast, misses = 0
    func ask(_ url: URL, _ limit: Int) async -> (Data, HTTPURLResponse)? {
        let before = last, turn = Task { () -> (Data, HTTPURLResponse)? in await before?.value; let r = await self.send(url, limit); if r == nil { self.misses += 1 }; return r }
        last = Task { _ = await turn.value }
        return await turn.value
    }
    private func send(_ url: URL, _ limit: Int) async -> (Data, HTTPURLResponse)? {
        for _ in 0..<2 {
            let wait = rest.timeIntervalSinceNow
            if wait > 6 { return nil }
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            var r = URLRequest(url: url); r.setValue(Net.name, forHTTPHeaderField: "User-Agent")
            guard let (d, answer) = try? await Net.session.data(for: r), let http = answer as? HTTPURLResponse else { return nil }
            if http.statusCode == 429 || http.statusCode == 503 { rest = Date().addingTimeInterval(http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 3); continue }
            return (200..<300).contains(http.statusCode) && d.count < limit ? (d, http) : nil
        }
        return nil
    }
}

extension Data {
    var imageExtension: String? {
        let b = [UInt8](prefix(16))
        guard b.count > 12 else { return nil }
        if b.starts(with: [0xFF, 0xD8]) { return "jpg" }
        if b.starts(with: [0x89, 0x50]) { return "png" }
        if b.starts(with: [0x47, 0x49, 0x46]) { return "gif" }
        if b[8...11].elementsEqual([0x57, 0x45, 0x42, 0x50]) { return "webp" }
        if b[4...7].elementsEqual([0x66, 0x74, 0x79, 0x70]) { return b[8] == 0x61 ? "avif" : "heic" }
        if b.starts(with: [0x4D, 0x4D]) || b.starts(with: [0x49, 0x49]) { return "tiff" }
        if String(decoding: prefix(300), as: UTF8.self).contains("<svg") { return "svg" }
        return nil
    }
}

extension Dictionary where Key == String, Value == Any {
    func string(_ key: String) -> String { (self[key] as? String)?.clean ?? (self[key] as? NSNumber)?.stringValue ?? "" }
}
