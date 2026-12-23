import SwiftUI
import UniformTypeIdentifiers

/// Exporter, avec tous les choix sous la main et le résultat sous les yeux.
struct ExportPanel: View {
    let ids: [String]; var title = ""
    @Environment(Model.self) private var model
    @State private var format = Format.pdf
    @State private var finish = Finish()
    @State private var look = Look()
    @State private var ready = false
    @State private var busy = false
    @State private var saved = false
    @State private var cover: Data?
    /// Ce que l'on montre avant d'écrire quoi que ce soit.
    private struct Look: Equatable { var image: NSImage?, text = "", said = "", key = "" }

    private var cards: [Card] { ids.compactMap { model.store[$0] } }
    var body: some View {
        let cards = cards, offers = Cargo.offered(cards)
        HStack(spacing: 0) {
            side(cards)
            VStack(alignment: .leading, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        ForEach(Format.Group.allCases.filter { g in offers.contains { $0.group == g } }.sorted { a, b in offers.firstIndex { $0.group == a }! < offers.firstIndex { $0.group == b }! }, id: \.self) { g in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(g == .image && cards.contains { !$0.kind.isPicture } && offers.first(where: { $0.group == .image }) != .poster ? cards.count > 1 ? "Images et couvertures" : "Couverture" : g.rawValue).font(.label(11.5, .semibold)).foregroundStyle(Color.soft)
                                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) { ForEach(offers.filter { $0.group == g }) { cell($0) } }
                            }
                        }
                    }
                    .padding(.horizontal, 28).padding(.top, 28).padding(.bottom, 18)
                }
                .scrollIndicators(.never)
                Rectangle().fill(Color.line).frame(height: 1)
                options(cards).padding(.horizontal, 28).padding(.vertical, 18)
                Rectangle().fill(Color.line).frame(height: 1)
                foot(cards).padding(.horizontal, 28).padding(.vertical, 16)
            }
        }
        .foregroundStyle(Color.ink).frame(width: 940, height: 690)
        .onAppear { recall(offers) }
        .task(id: "\(format.rawValue)|\(finish)|\(ready)") { if ready { await preview() } }
    }

    // MARK: Ce qui sortira

    private func side(_ cards: [Card]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Exporter").font(.voice(26)).italic()
            Text(name(cards)).font(.label(13, .semibold)).lineLimit(2).padding(.top, 8)
            Text(cards.count == 1 ? cards[0].facts["Forme"].flatMap { cards[0].kind == .manuscript ? $0 : nil } ?? cards[0].kind.label : "\(cards.count) cartes").font(.label(12)).foregroundStyle(Color.soft).padding(.top, 2)
            Spacer(minLength: 16)
            Group {
                if let i = look.image { Image(nsImage: i).resizable().aspectRatio(contentMode: .fit).clipShape(.rect(cornerRadius: 3, style: .continuous)).shadow(color: .black.opacity(0.18), radius: 10, y: 5) }
                else if !look.text.isEmpty { Text(look.text).font(.system(size: 9.5, design: .monospaced)).foregroundStyle(Color.ink.opacity(0.8)).lineSpacing(2).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(12).background(Color.raised, in: .rect(cornerRadius: 8, style: .continuous)).clipped() }
                else if !busy, !look.key.isEmpty { Text("Rien à montrer ici, mais le fichier est prêt.").font(.voice(14)).italic().foregroundStyle(Color.soft).multilineTextAlignment(.center) }
            }
            .frame(maxWidth: .infinity).frame(height: 400).opacity(busy ? 0.55 : 1).animation(.easeOut(duration: 0.18), value: busy).accessibilityLabel("Aperçu").id(look.key).transition(.opacity)
            Spacer(minLength: 16)
            HStack(spacing: 7) { if busy { ProgressView().controlSize(.mini) }; Text(busy && look.said.isEmpty ? "Je prépare l’aperçu…" : look.said).lineLimit(2) }.font(.label(11.5)).foregroundStyle(Color.soft).monospacedDigit().frame(height: 30, alignment: .topLeading)
        }
        .padding(26).frame(width: 326).frame(maxHeight: .infinity).background(Color.wash.opacity(0.5))
    }
    private func cell(_ f: Format) -> some View {
        let on = format == f
        return Button { format = f } label: {
            HStack(spacing: 11) {
                Image(systemName: f.symbol).font(.system(size: 14)).foregroundStyle(on ? Color.flame : Color.soft).frame(width: 22)
                VStack(alignment: .leading, spacing: 1) { Text(f.name).font(.label(13, .semibold)).foregroundStyle(on ? Color.flame : Color.ink).lineLimit(1); Text(f.why).font(.label(11)).foregroundStyle(Color.soft).lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 58, alignment: .leading).background(Color.raised.opacity(on ? 1 : 0.55), in: .rect(cornerRadius: 12, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(on ? Color.flame : .clear, lineWidth: 1.5)).contentShape(.rect)
        }
        .buttonStyle(.own).accessibilityLabel(f.name).accessibilityHint(f.why).accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Les choix

    @ViewBuilder private func options(_ cards: [Card]) -> some View {
        let many = cards.count > 1, work = !many && cards.first?.kind == .manuscript, paged: Set<Format> = [.pdf, .word], picture: Set<Format> = [.png, .jpeg, .heic, .tiff, .album]
        VStack(alignment: .leading, spacing: 11) {
            if many, format.gathers, !format.whole { line("Fichiers") { segments([(true, "Un seul"), (false, "Un par carte")], $finish.one); if finish.one, format.group == .document, format != .rtf, format != .text, format != .markdown { segments([(false, "À la suite"), (true, "Chacune sur sa page")], $finish.apart) } } }
            if work {
                if format == .printing { line("Imprimeur") { flip("Traits de coupe et fond perdu", $finish.crop) } }
                else { Text(format.group == .document ? "La mise en page, le style et la page de titre se règlent dans l’atelier." : format.why).font(.label(12)).foregroundStyle(Color.soft) }
            } else if format.group == .document {
                if paged.contains(format) || format == .rtf {
                    line("Page") {
                        if format != .rtf { Picker("", selection: $finish.trim) { Text("A4").tag("a4"); Text("A5").tag("a5"); Text("Livre, 15,5 × 24").tag("grand"); Text("Poche").tag("poche") }.labelsHidden().fixedSize().accessibilityLabel("Format") }
                        Picker("", selection: $finish.font) { ForEach(Manuscript.Shape.fonts, id: \.self) { Text($0).tag($0) } }.labelsHidden().fixedSize().accessibilityLabel("Caractère")
                        Stepper(value: $finish.size, in: 8...16, step: 0.5) { Text("\(finish.size.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "fr_FR")))) pt").font(.label(12.5)).monospacedDigit() }.accessibilityLabel("Corps")
                    }
                }
                line("Avec") {
                    if cards.contains(where: { !$0.memo.clean.isEmpty }) { flip("Mes notes", $finish.memo) }
                    if cards.contains(where: { !$0.way.isEmpty }) { flip("L’adresse", $finish.link) }
                    if cards.contains(where: { [.article, .site, .book, .pdf].contains($0.kind) }) { flip("Les passages surlignés", $finish.marks) }
                    if cards.contains(where: { !$0.allTags.isEmpty }) { flip("Les tags", $finish.tags) }
                    flip("La date", $finish.date)
                }
            } else if picture.contains(format) {
                line("Taille") { Picker("", selection: $finish.side) { Text("D’origine").tag(0); Text("4K, 3840 px").tag(3840); Text("Grande, 2560 px").tag(2560); Text("Écran, 1600 px").tag(1600); Text("Mail, 1024 px").tag(1024); Text("Vignette, 512 px").tag(512) }.labelsHidden().fixedSize().accessibilityLabel("Taille") ; if [.jpeg, .heic, .album].contains(format) { Text("Qualité").font(.label(12.5)).foregroundStyle(Color.soft).padding(.leading, 8); Slider(value: $finish.quality, in: 0.4...1).frame(width: 130).controlSize(.small).tint(Color.flame).accessibilityLabel("Qualité"); Text("\(Int((finish.quality * 100).rounded())) %").font(.label(12)).monospacedDigit().foregroundStyle(Color.soft) } }
                line("Avec") { if cards.contains(where: { !$0.cutout.isEmpty }), format != .jpeg { flip("Le détourage", $finish.cut) }; if format != .album { flip("Le lieu et l’appareil de prise de vue", $finish.exif) } }
            } else if format == .poster {
                line("Forme") { segments(Poster.ratios.indices.map { ($0, Poster.ratios[$0].name) }, $finish.ratio) }
                line("Fond") { segments(Poster.grounds.indices.map { ($0, Poster.grounds[$0]) }, $finish.ground); segments([(true, "Serif"), (false, "Sans")], $finish.serif) }
            } else if format == .csv { line("Colonnes") { segments([(false, "Point-virgule, Excel français"), (true, "Virgule")], $finish.comma) } }
            else { Text(format.why).font(.label(12)).foregroundStyle(Color.soft) }
        }
        .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
    }
    private func line<V: View>(_ name: String, @ViewBuilder _ v: () -> V) -> some View { HStack(spacing: 14) { Text(name).font(.label(12.5)).foregroundStyle(Color.soft).frame(width: 66, alignment: .leading); v() } }
    private func flip(_ name: String, _ v: Binding<Bool>) -> some View { Toggle(isOn: v) { Text(name).font(.label(12.5)).lineLimit(1).fixedSize() }.toggleStyle(.checkbox).tint(Color.flame) }
    private func segments<T: Hashable>(_ list: [(T, String)], _ v: Binding<T>) -> some View {
        HStack(spacing: 2) { ForEach(list, id: \.0) { t, name in Button { v.wrappedValue = t } label: { Text(name).font(.label(12, v.wrappedValue == t ? .semibold : .medium)).foregroundStyle(v.wrappedValue == t ? Color.ink : Color.soft).lineLimit(1).fixedSize().padding(.horizontal, 11).frame(height: 25).background(v.wrappedValue == t ? Color.raised : .clear, in: .capsule).contentShape(.capsule) }.buttonStyle(.pill).accessibilityAddTraits(v.wrappedValue == t ? .isSelected : []) } }.padding(3).background(Color.wash, in: .capsule)
    }
    private func foot(_ cards: [Card]) -> some View {
        HStack(spacing: 10) {
            if cards.count == 1, cards[0].kind == .manuscript { PillButton("Une copie parmi mes livres", "books.vertical") { shelve(cards[0]) } }
            Spacer()
            if format.copies { PillButton("Copier", "doc.on.doc") { Task { await copy() } } }
            PillButton("Partager…", "square.and.arrow.up") { Task { await share() } }
            Button { Task { await save() } } label: { HStack(spacing: 7) { if saved { ProgressView().controlSize(.mini) }; Text("Exporter…").font(.label(13, .semibold)) }.foregroundStyle(.white).padding(.horizontal, 18).frame(height: 32).background(Color.flame, in: .capsule).contentShape(.capsule) }.buttonStyle(.pill).keyboardShortcut(.defaultAction).disabled(saved)
        }
    }

    // MARK: Faire

    private func name(_ cards: [Card]) -> String { cards.count == 1 ? cards[0].name : title.isEmpty ? model.space?.name ?? "Cartes de Mind" : title }
    private func parcel(_ list: ArraySlice<Card>, _ all: [Card]) -> Cargo {
        Cargo(items: list.map { c in Cargo.Item(card: c, body: model.store.body(c.id), cover: c.kind == .manuscript && all.count == 1 ? cover : nil) }, name: name(all), media: model.store.db.media, finish: finish)
    }
    /// Le premier fichier suffit à l'aperçu ; un document se montre entier tant qu'il reste raisonnable.
    private func preview() async {
        try? await Task.sleep(for: .milliseconds(look.key.isEmpty ? 0 : 140)); guard !Task.isCancelled else { return }
        remember(); let all = cards; guard !all.isEmpty else { return }; busy = true
        let gathered = format.whole || format.gathers && finish.one, some = gathered ? 60 : 1, whole = all.count <= some, f = format
        // Le premier montré est le premier que ce format concerne.
        let first = gathered ? 0 : all.firstIndex { !Cargo.offered([$0]).filter { $0 == f }.isEmpty } ?? 0, p = parcel(all[first ..< min(all.count, first + some)], all)
        let made = await Task.detached(priority: .userInitiated) { () -> (image: NSImage?, text: String, said: String) in
            let files = p.files(f); guard let x = files.first else { return (nil, "", "Rien de cette nature ici.") }; let kb = files.reduce(0) { $0 + $1.weight }.formatted(.byteCount(style: .file).locale(Locale(identifier: "fr_FR")))
            var said = whole ? files.count > 1 ? "\(files.count) fichiers, \(kb)" : kb : gathered ? "Aperçu des \(some) premières cartes" : "\(all.count) cartes, une à une"
            func page(_ d: Data) -> (NSImage?, Int) { guard let s = CGDataProvider(data: d as CFData).flatMap({ CGPDFDocument($0) }), let g = s.page(at: s.numberOfPages > 1 && p.items[0].card.kind == .manuscript && p.items.count == 1 && f == .pdf ? 1 : 1) else { return (nil, 0) }
                let b = g.getBoxRect(.cropBox), k = 900 / max(b.width, b.height), size = CGSize(width: (b.width * k).rounded(), height: (b.height * k).rounded()); guard let c = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return (nil, 0) }
                c.setFillColor(.white); c.fill(CGRect(origin: .zero, size: size)); c.interpolationQuality = .high; c.scaleBy(x: k, y: k); c.translateBy(x: -b.minX, y: -b.minY); c.drawPDFPage(g); return (c.makeImage().map { NSImage(cgImage: $0, size: size) }, s.numberOfPages) }
            switch f {
            case .pdf, .printing, .album: let (i, n) = page(x.data ?? Data()); if n > 0 { said = "\(n) page\(n > 1 ? "s" : ""), " + said }; return (i, "", said)
            // Word, l'EPUB et la page web se montrent par la même composition.
            case .word, .epub, .page, .rtf, .latex: return (page(Setter(p.edition(dressed: f == .epub)).pdf(.reading)).0, "", said)
            case .poster, .png, .jpeg, .heic, .tiff, .original: let d = x.data ?? x.from.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }; return (d.flatMap { NSImage(data: $0) }, "", said + (d.flatMap(Negative.size).map { ", \(Int($0.width)) × \(Int($0.height)) px" } ?? ""))
            case .ase, .clr, .svg, .gpl: return (NSImage(data: p.files(.svg).first?.data ?? Data()), "", said)
            default: return (nil, x.data.map { String(String(decoding: $0.prefix(4000), as: UTF8.self).prefix(1400)) } ?? "", said)
            }
        }.value
        guard !Task.isCancelled else { return }; busy = false; withAnimation(.easeOut(duration: 0.18)) { look = Look(image: made.image, text: made.text, said: made.said, key: "\(format.rawValue)|\(finish)") }
    }
    private func all() async -> [Cargo.File] { let c = cards, p = parcel(c[...], c), f = format; return await Task.detached(priority: .userInitiated) { p.files(f) }.value }
    private func save() async {
        saved = true; defer { saved = false }; let files = await all(); guard let first = files.first else { model.say("Rien à exporter sous cette forme."); return }
        let p = NSSavePanel(); p.canCreateDirectories = true; p.prompt = "Exporter"
        if files.count == 1 { p.nameFieldStringValue = first.name; if let t = UTType(filenameExtension: URL(fileURLWithPath: first.name).pathExtension) { p.allowedContentTypes = [t] } } else { p.nameFieldStringValue = Cargo.safe(name(cards)); p.message = "\(files.count) fichiers, rangés dans un dossier." }
        guard p.runModal() == .OK, let u = p.url else { return }
        do {
            // Un dossier qui existe déjà se complète : rien de ce qui s'y trouve ne s'efface.
            if files.count == 1 { var f = first; f.name = u.lastPathComponent; try Cargo.write([f], in: u.deletingLastPathComponent()) } else { try Cargo.write(files, in: u) }
            model.panel = nil; model.say(files.count == 1 ? "« \(u.lastPathComponent) » est prêt." : "\(files.count) fichiers exportés."); NSWorkspace.shared.activateFileViewerSelecting([u])
        } catch { model.say("Impossible d’écrire ici.") }
    }
    private func copy() async {
        let files = await all(), b = NSPasteboard.general; guard let d = files.first.flatMap({ f in f.data ?? f.from.flatMap { try? Data(contentsOf: $0) } }) else { return }; b.clearContents()
        switch format { case .png, .jpeg, .poster: if let i = NSImage(data: d) { b.writeObjects([i]) }; case .rtf: b.setData(d, forType: .rtf); b.setString(NSAttributedString(rtf: d, documentAttributes: nil)?.string ?? "", forType: .string); default: b.setString(String(decoding: d, as: UTF8.self).replacingOccurrences(of: "\u{FEFF}", with: ""), forType: .string) }
        model.say("Copié.")
    }
    private func share() async {
        let files = await all(); guard !files.isEmpty, let v = NSApp.keyWindow?.contentView ?? NSApp.mainWindow?.contentView else { return }
        let desk = FileManager.default.temporaryDirectory.appending(path: "Mind-\(UUID().uuidString)"); guard (try? Cargo.write(files, in: desk)) != nil else { return }
        let items: [URL] = files.count == 1 ? [desk.appending(path: files[0].name)] : files.filter { !$0.name.hasPrefix("images/") }.map { desk.appending(path: $0.name) }
        let p = v.convert(NSApp.keyWindow?.mouseLocationOutsideOfEventStream ?? .zero, from: nil); NSSharingServicePicker(items: items).show(relativeTo: NSRect(origin: p, size: CGSize(width: 1, height: 1)), of: v, preferredEdge: .minY)
    }
    private func shelve(_ c: Card) {
        guard let b = model.store.body(c.id).book else { return }; let v = Edition(title: c.title, author: c.author, book: b, media: model.store.db.media, cover: cover), id = c.id, name = Cargo.safe(c.name)
        Task { let d = await Task.detached(priority: .userInitiated) { Binder.epub(v, id: id) }.value, u = FileManager.default.temporaryDirectory.appending(path: name + ".epub"); guard (try? d.write(to: u)) != nil else { return }; model.keeper.keep(files: [u]); model.panel = nil; model.say("Une copie rejoint tes livres.") }
    }

    // MARK: Se souvenir

    /// Le dernier choix vaut pour les cartes de même nature.
    private var key: String { "export·" + (cards.count == 1 ? cards[0].kind.rawValue : "plusieurs") }
    private func recall(_ offers: [Format]) {
        let c = cards; if c.count == 1, c[0].kind == .manuscript, let b = model.store.body(c[0].id).book { cover = Desk.cover(b, c[0].title, c[0].author, c[0], model.store.db.media) }
        if let s = model.store.db.pref("export"), let f = try? JSONDecoder().decode(Finish.self, from: Data(s.utf8)) { finish = f }
        format = model.store.db.pref(key).flatMap(Format.init(rawValue:)).flatMap { offers.contains($0) ? $0 : nil } ?? offers.first ?? .text; ready = true
    }
    private func remember() { model.store.jot(key, format.rawValue); if let d = try? JSONEncoder().encode(finish) { model.store.jot("export", String(decoding: d, as: UTF8.self)) } }
}
