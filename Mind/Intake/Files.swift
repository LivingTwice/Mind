import AppKit
import AVFoundation
import PDFKit
import UniformTypeIdentifiers

/// Décrit un fichier déjà copié dans la bibliothèque.
enum Files {
    static let code: Set = ["swift", "js", "ts", "tsx", "jsx", "py", "rb", "go", "rs", "c", "h", "cpp", "java", "kt", "css", "scss", "html", "json", "yml", "yaml", "sh", "sql", "php", "lua", "toml"]
    static let images: Set = ["jpg", "jpeg", "png", "gif", "webp", "heic", "heif", "tiff", "tif", "bmp", "avif", "svg"]
    static let videos: Set = ["mp4", "mov", "m4v", "webm", "avi", "mkv"]
    static let sounds: Set = ["mp3", "m4a", "aac", "wav", "aiff", "aif", "flac", "caf"]

    static func describe(_ name: String, media: URL, title: String) async -> (Card, Corpus) {
        let url = media.appending(path: name), ext = url.pathExtension.lowercased()
        let stem = (title as NSString).deletingPathExtension
        var c = Card(.document, Names.title(stem)), body = Corpus()
        c.media = name; c.facts["format"] = ext
        // Le nom d'origine reste lisible sur la fiche, et la recherche le connaît.
        if !stem.isEmpty { c.facts["Fichier"] = title }
        switch ext {
        case _ where images.contains(ext):
            c.kind = isScreenshot(url, title) ? .screenshot : .image
            c.cover = name; c.aspect = Eye.aspect(url)
        case _ where videos.contains(ext):
            c.kind = .video
            let asset = AVURLAsset(url: url), generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true; generator.maximumSize = CGSize(width: 1600, height: 1600)
            let length = (try? await asset.load(.duration).seconds) ?? 0
            if length > 0 { c.facts["Durée"] = Catalog.clock(length) }
            // Beaucoup de vidéos s'ouvrent sur du noir ou un carton : l'image se choisit parmi plusieurs, prises sur toute la longueur.
            let best = Eye.poster(await Eye.stills(url)) ?? min(length * 0.1, 3)
            if let frame = try? await generator.image(at: CMTime(seconds: best, preferredTimescale: 600)).image, let data = NSBitmapImageRep(cgImage: frame).representation(using: .jpeg, properties: [.compressionFactor: 0.88]), let cover = try? Store.keep(data, "jpg", in: media) {
                c.cover = cover; c.aspect = Double(frame.width) / Double(max(1, frame.height))
            }
        case _ where sounds.contains(ext):
            c.kind = .audio
            let asset = AVURLAsset(url: url)
            if let s = try? await asset.load(.duration).seconds, s > 0 { c.facts["Durée"] = Catalog.clock(s) }
            for item in (try? await asset.load(.commonMetadata)) ?? [] {
                switch item.commonKey {
                case .commonKeyTitle?: if let s = try? await item.load(.stringValue), !s.clean.isEmpty { c.title = s }
                case .commonKeyArtist?: c.author = (try? await item.load(.stringValue)) ?? ""
                case .commonKeyAlbumName?: c.facts["Album"] = (try? await item.load(.stringValue)) ?? ""
                case .commonKeyArtwork?: if let d = try? await item.load(.dataValue), let e = d.imageExtension, let n = try? Store.keep(d, e, in: media) { c.cover = n; c.aspect = Eye.aspect(media.appending(path: n)) }
                default: break
                }
            }
            c.facts["wave"] = wave(url).map { String(format: "%.2f", $0) }.joined(separator: ",")
        case "pdf":
            c.kind = .pdf
            guard let doc = PDFDocument(url: url) else { break }
            c.facts["Pages"] = "\(doc.pageCount)"
            if let t = (doc.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String)?.clean.replacingOccurrences(of: "(?i)^microsoft (word|powerpoint|excel) - |\\.(docx?|pptx?|xlsx?|indd|pages|pdf|odt|rtf|tex)$", with: "", options: .regularExpression), t.count > 4, !t.contains("\\"), !t.contains("/"), !Names.title(t).isEmpty { c.title = Names.title(t) }
            if c.title.isEmpty { c.title = headline(doc) }
            c.author = Names.person((doc.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String) ?? "")
            var pages: [String] = []
            for i in 0..<min(3, doc.pageCount) {
                guard let page = doc.page(at: i) else { continue }
                let box = page.bounds(for: .cropBox), side = 1300 / max(box.width, box.height)
                let image = page.thumbnail(of: CGSize(width: box.width * side, height: box.height * side), for: .cropBox)
                if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil), let d = NSBitmapImageRep(cgImage: cg).representation(using: .jpeg, properties: [.compressionFactor: 0.86]), let n = try? Store.keep(d, "jpg", in: media) {
                    pages.append(n)
                    if i == 0 { c.aspect = Double(cg.width) / Double(max(1, cg.height)) }
                }
            }
            c.cover = pages.first ?? ""; c.gallery = Array(pages.dropFirst())
            body.plain = String((doc.string ?? "").prefix(600_000))
            // Un document numérisé n'a pas de texte : on lit ses premières pages.
            if body.plain.clean.count < 60 { body.ocr = pages.map { Eye.look(media.appending(path: $0)).text }.joined(separator: "\n") }
        case "epub":
            c.kind = .book; Epub.read(url, media: media, card: &c, body: &body)
        case "md", "markdown", "txt", "text":
            c.kind = .note; c.text = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1)) ?? ""
            c.media = ""; try? FileManager.default.removeItem(at: url)
        case "rtf", "rtfd", "doc", "docx", "odt":
            if let s = try? NSAttributedString(url: url, options: [:], documentAttributes: nil) {
                if ext == "rtf" { c.kind = .note; c.text = s.string } else { body.plain = s.string; c.text = s.string.clean.clipped(600) }
            }
        case _ where code.contains(ext):
            c.kind = .code; c.title = stem; c.text = String(((try? String(contentsOf: url, encoding: .utf8)) ?? "").prefix(60_000)); c.facts["Langage"] = ext
        default: break
        }
        return (c, body)
    }

    /// Un fichier dont rien ne s'ouvre ne devient pas une carte vide. Seuls les formats que macOS lit d'ordinaire sont jugés : un .mkv qu'il ne connaît pas reste gardé.
    static func isBroken(_ url: URL) async -> Bool {
        switch url.pathExtension.lowercased() {
        case "mp4", "mov", "m4v", "mp3", "m4a", "wav", "aiff", "aif": return ((try? await AVURLAsset(url: url).load(.tracks)) ?? []).isEmpty
        case "pdf": return PDFDocument(url: url) == nil
        case "epub": return (try? FileHandle(forReadingFrom: url).read(upToCount: 2)) != Data([0x50, 0x4B])
        default: return false
        }
    }
    /// Demandé au disque : une adresse venue d'un dépôt ne finit pas toujours par « / ». Un paquet (.pages, .rtfd) est un dossier pour lui, un document pour la personne.
    static func isFolder(_ u: URL) -> Bool { (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true && !NSWorkspace.shared.isFilePackage(atPath: u.path) }
    /// Le nom d'un fichier sans ses mentions techniques : durée, définition, numéro d'export.
    static func plain(_ title: String) -> String {
        title.replacingOccurrences(of: "[_.\\-–—]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "(?i)\\b(\\d+m\\d+s?|\\d{3,4}[pi]|[248]k|x?h?26[45]|hevc|\\d+x\\d+|\\d+ ?fps|web ?(rip|dl)|bluray|hdr|export|final|copie|(?=\\w*\\d)[0-9a-f]{4,}|\\d+)\\b", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "(?i)\\b(qu|[ldjsnmc]) (?=[aeiouyhàâéèêëîïôùûœæ])", with: "$1’", options: .regularExpression).clean
    }
    /// Le jour où un fichier a été fait, tel que le disque s'en souvient.
    static func born(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date() }
    static func isScreenshot(_ url: URL, _ name: String) -> Bool {
        if name.range(of: "^(Capture d.écran|Screenshot|Screen Shot|CleanShot)", options: [.regularExpression, .caseInsensitive]) != nil { return true }
        return getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0 || isPhone(url)
    }
    /// Une capture d'iPhone ou d'iPad arrive sous un nom muet : un PNG aux dimensions exactes d'un écran, que nul appareil photo n'a signé.
    private static func isPhone(_ url: URL) -> Bool {
        guard url.pathExtension.lowercased() == "png", let s = CGImageSourceCreateWithURL(url as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return false }
        return (p[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFMake] == nil && screens.contains([min(w, h), max(w, h)])
    }
    private static let screens: Set<[Int]> = [[640, 1136], [750, 1334], [828, 1792], [1080, 2340], [1125, 2436], [1170, 2532], [1179, 2556], [1206, 2622], [1242, 2208], [1242, 2688], [1260, 2736], [1284, 2778], [1290, 2796], [1320, 2868],
                                              [1488, 2266], [1620, 2160], [1640, 2360], [1668, 2224], [1668, 2388], [1668, 2420], [2048, 2732], [2064, 2752]]

    /// Enveloppe sonore en quatre-vingt-seize barres.
    static func wave(_ url: URL, bars: Int = 96) -> [Double] {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else { return [] }
        let step = max(1, file.length / Int64(bars)), size = AVAudioFrameCount(min(step, 4096))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: size) else { return [] }
        var out: [Double] = []
        for i in 0..<bars {
            file.framePosition = min(file.length - 1, Int64(i) * step)
            guard (try? file.read(into: buffer, frameCount: size)) != nil, let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { out.append(0); continue }
            var peak: Float = 0
            for j in stride(from: 0, to: Int(buffer.frameLength), by: 8) { peak = max(peak, abs(data[j])) }
            out.append(Double(peak))
        }
        let top = max(out.max() ?? 1, 0.01)
        return out.map { $0 / top }
    }
}
