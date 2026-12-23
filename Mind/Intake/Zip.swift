import Foundation
import Compression

/// Lit une archive sans lancer d'autre programme : le sommaire d'abord, puis chaque fichier à la demande.
final class Zip: @unchecked Sendable {
    struct Entry { let offset: Int, packed: Int, size: Int, method: Int }
    private let data: Data
    let entries: [String: Entry]
    /// Un livre honnête ne cache pas un fichier de cette taille.
    private static let limit = 400_000_000

    init?(_ url: URL) {
        guard let d = try? Data(contentsOf: url, options: .mappedIfSafe), d.count > 22 else { return nil }
        data = d
        func u16(_ i: Int) -> Int { Int(d[i]) | Int(d[i + 1]) << 8 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        // La fin du sommaire se cherche à rebours : un commentaire peut la suivre.
        var end = d.count - 22; let floor = max(0, d.count - 66_000)
        while end >= floor, !(d[end] == 0x50 && d[end + 1] == 0x4B && d[end + 2] == 5 && d[end + 3] == 6) { end -= 1 }
        guard end >= floor else { return nil }
        var at = u32(end + 16), found: [String: Entry] = [:]
        for _ in 0..<u16(end + 10) {
            guard at >= 0, at + 46 <= d.count, u32(at) == 0x02014B50 else { break }
            let name = u16(at + 28), extra = u16(at + 30), note = u16(at + 32)
            guard at + 46 + name <= d.count else { break }
            let bytes = d.subdata(in: at + 46..<at + 46 + name), path = String(data: bytes, encoding: .utf8) ?? String(decoding: bytes, as: UTF8.self)
            found[path] = Entry(offset: u32(at + 42), packed: u32(at + 20), size: u32(at + 24), method: u16(at + 10))
            at += 46 + name + extra + note
        }
        guard !found.isEmpty else { return nil }
        entries = found
    }
    /// Retrouve un chemin même si la casse ou l'encodage diffère entre l'index et l'archive.
    private lazy var folded: [String: String] = Dictionary(entries.keys.map { ($0.folded, $0) }) { a, _ in a }
    private let lock = NSLock()
    func path(_ name: String) -> String? {
        if entries[name] != nil { return name }
        return lock.withLock { folded[name.folded] }
    }
    subscript(_ name: String) -> Data? {
        guard let real = path(name), let e = entries[real], e.size > 0, e.size < Self.limit, e.offset + 30 <= data.count, data[e.offset] == 0x50, data[e.offset + 1] == 0x4B else { return nil }
        let skip = 30 + (Int(data[e.offset + 26]) | Int(data[e.offset + 27]) << 8) + (Int(data[e.offset + 28]) | Int(data[e.offset + 29]) << 8), start = e.offset + skip
        guard start + e.packed <= data.count else { return nil }
        if e.method == 0 { return data.subdata(in: start..<start + min(e.packed, e.size)) }
        guard e.method == 8, e.packed > 0 else { return nil }
        var out = Data(count: e.size)
        let n = out.withUnsafeMutableBytes { o in data.withUnsafeBytes { i in
            compression_decode_buffer(o.bindMemory(to: UInt8.self).baseAddress!, e.size, i.bindMemory(to: UInt8.self).baseAddress! + start, e.packed, nil, COMPRESSION_ZLIB)
        } }
        return n > 0 ? out.prefix(n) : nil
    }
}

/// Découpe une page XHTML en paragraphes, en une seule passe sur les octets. Un chapitre entier prend quelques millisecondes.
enum Markup {
    private static let headings: Set = ["h1", "h2", "h3", "h4", "h5", "h6"]
    private static let walls: Set = ["p", "div", "section", "article", "li", "blockquote", "h1", "h2", "h3", "h4", "h5", "h6", "td", "th", "tr", "dt", "dd", "figcaption", "pre", "hr", "body", "table", "ul", "ol", "aside", "header", "footer"]
    private static let mute: Set = ["head", "style", "script", "svg", "math"]

    static func blocks(_ page: Data) -> [Block] {
        var out: [Block] = [], text: [UInt8] = [], form = Block.Form.paragraph, stack: [String] = [], silent = 0, gap = false
        func flush() {
            defer { text.removeAll(keepingCapacity: true); gap = false }
            guard !text.isEmpty else { return }
            let s = String(decoding: text, as: UTF8.self), t = s.contains("&") ? s.unescaped : s.clean
            if t.contains(where: { $0.isLetter || $0.isNumber }) { out.append(Block(form: form, text: t)) }
        }
        func dress() { form = stack.contains(where: headings.contains) ? .heading : stack.contains("blockquote") ? .quote : stack.last(where: { $0 == "li" || $0 == "p" }) == "li" || stack.contains("li") ? .bullet : .paragraph }
        page.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let b = raw.bindMemory(to: UInt8.self), n = b.count
            var i = 0
            while i < n {
                let c = b[i]
                if c != 0x3C {
                    if silent == 0 {
                        if c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 { gap = !text.isEmpty } else { if gap { text.append(0x20); gap = false }; text.append(c) }
                    }
                    i += 1; continue
                }
                // Commentaires, déclarations et sections littérales.
                if i + 3 < n, b[i + 1] == 0x21 {
                    if b[i + 2] == 0x2D { var j = i + 4; while j + 2 < n, !(b[j] == 0x2D && b[j + 1] == 0x2D && b[j + 2] == 0x3E) { j += 1 }; i = j + 3; continue }
                    while i < n, b[i] != 0x3E { i += 1 }; i += 1; continue
                }
                var j = i + 1; let closing = j < n && b[j] == 0x2F; if closing { j += 1 }
                let start = j
                while j < n, b[j] != 0x3E, b[j] != 0x20, b[j] != 0x2F, b[j] != 0x0A, b[j] != 0x09, b[j] != 0x0D { j += 1 }
                let full = String(decoding: b[start..<max(start, j)], as: UTF8.self).lowercased(), name = full.split(separator: ":").last.map(String.init) ?? full
                var quote: UInt8 = 0
                while j < n { let q = b[j]; if quote != 0 { if q == quote { quote = 0 } } else if q == 0x22 || q == 0x27 { quote = q } else if q == 0x3E { break }; j += 1 }
                let single = j > 0 && j < n && b[j - 1] == 0x2F
                i = j + 1
                if mute.contains(name) { if closing { silent = max(0, silent - 1) } else if !single { silent += 1 }; continue }
                if name == "br" { gap = true; continue }
                guard walls.contains(name) else { continue }
                flush()
                if closing { if let k = stack.lastIndex(of: name) { stack.removeSubrange(k...) } } else if !single, name != "hr" { stack.append(name) }
                dress()
            }
        }
        flush()
        return out
    }
}
