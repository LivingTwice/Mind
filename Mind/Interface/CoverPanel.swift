import SwiftUI
import UniformTypeIdentifiers

/// Changer de couverture : la chercher dans plusieurs catalogues à la fois, ou apporter la sienne.
struct CoverPanel: View {
    let id: String
    @Environment(Model.self) private var model
    @State private var term = ""
    @State private var found: [Cover] = []
    @State private var busy = false
    @State private var fetching = ""
    @State private var worn = ""
    /// L'image d'avant, tant que le panneau est ouvert.
    @State private var before: (file: String, aspect: Double)?
    @FocusState private var focused: Bool

    var body: some View {
        if let card = model.store[id] {
            HStack(spacing: 0) {
                side(card)
                VStack(alignment: .leading, spacing: 18) {
                    TextField("", text: $term, prompt: Text("Un titre, un nom…").font(.voice(28)).italic().foregroundStyle(Color.faint)).textFieldStyle(.plain).font(.voice(28)).italic().focused($focused)
                    Rectangle().fill(Color.line).frame(height: 1)
                    results(card)
                }
                .padding(.horizontal, 30).padding(.top, 30)
            }
            .foregroundStyle(Color.ink).frame(width: 900, height: 620)
            .onAppear {
                term = [card.title.components(separatedBy: CharacterSet(charactersIn: ":(—"))[0].clean, [.book, .album, .song].contains(card.kind) ? card.author.components(separatedBy: CharacterSet(charactersIn: ",&"))[0].clean : ""].filter { !$0.isEmpty }.joined(separator: " ")
                before = (card.cover, card.aspect); model.dresser = { d in model.reface(id, data: d) }; focused = true
            }
            .onDisappear { model.dresser = nil }
            .task(id: term) { await search(card.kind) }
        }
    }
    private func side(_ card: Card) -> some View {
        let w: CGFloat = 176, size = CGSize(width: w, height: min(270, TileMetrics.height(card, w, face: .serif)))
        return VStack(alignment: .leading, spacing: 0) {
            Text("Couverture").font(.voice(26)).italic()
            Spacer(minLength: 12)
            Artwork(card: card, size: size).frame(width: size.width, height: size.height).id(card.cover + "\(card.look)").transition(.scale(scale: 0.94).combined(with: .opacity)).frame(maxWidth: .infinity).allowsHitTesting(false)
            Text(card.name).font(.label(12.5, .semibold)).lineLimit(2).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 16)
            Spacer(minLength: 12)
            VStack(alignment: .leading, spacing: 8) {
                PillButton("Une image à moi…", "photo.badge.plus") { model.pickCover(id) }
                PillButton("Coller une image", "doc.on.clipboard") { paste() }
                if card.kind.isObject, !card.cover.isEmpty { PillButton("Dessinée par Mind", "paintbrush.pointed") { worn = ""; model.keeper.undress(id) } }
                if let b = before, b.file != card.cover, !b.file.isEmpty { PillButton("Reprendre l’ancienne", "arrow.uturn.backward") { worn = ""; model.keeper.redress(id, b.file, b.aspect) } }
            }
            Text("Tu peux aussi en déposer une ici.").font(.label(11.5)).foregroundStyle(Color.faint).padding(.top, 12)
        }
        .padding(26).frame(width: 236).frame(maxHeight: .infinity).background(Color.wash.opacity(0.5))
    }
    private func results(_ card: Card) -> some View {
        let square = [.album, .song, .podcast, .app, .playlist].contains(card.kind), tall = [.book, .manuscript, .film, .series, .game, .pdf].contains(card.kind)
        return ScrollView {
            if found.isEmpty {
                Text(!model.curious ? "Active « Compléter en ligne » dans les réglages pour chercher des couvertures." : busy ? "Je cherche…" : term.clean.count > 1 ? "Rien trouvé. Essaie avec moins de mots." : "Apple, Open Library, IMDb, Deezer, Wikipédia…").font(.voice(16)).italic().foregroundStyle(Color.soft).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 120)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18, alignment: .top), count: tall ? 5 : square ? 4 : 3), alignment: .leading, spacing: 22) {
                ForEach(found) { c in
                    Offer(cover: c, ratio: square ? 1 : tall ? 0.67 : 1.3, on: worn == c.art, busy: fetching == c.art) { take(c) }
                }
            }
            .padding(.vertical, 8).padding(.horizontal, 4)
        }
        .scrollIndicators(.never).padding(.horizontal, -4)
        .overlay(alignment: .topTrailing) { if busy, !found.isEmpty { ProgressView().controlSize(.small).padding(6) } }
    }
    private func search(_ kind: Kind) async {
        let t = term.clean
        guard t.count > 1, model.curious else { found = []; busy = false; return }
        busy = true
        try? await Task.sleep(for: .milliseconds(420)); guard !Task.isCancelled else { return }
        // Les anciens résultats restent à l'écran jusqu'aux premiers nouveaux.
        var fresh = true
        for await more in Covers.search(t, kind) {
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { if fresh { found = more; fresh = false } else { found += more.filter { m in !found.contains { $0.art == m.art } } } }
        }
        guard !Task.isCancelled else { return }
        if fresh { found = [] }; busy = false
    }
    private func take(_ c: Cover) {
        guard fetching != c.art else { return }
        fetching = c.art
        Task {
            let art = await Catalog.picture(c.art, media: model.store.db.media)
            guard fetching == c.art else { return }
            fetching = ""
            guard let art else { withAnimation(.settle) { found.removeAll { $0.art == c.art } }; model.say("Cette couverture ne répond pas."); return }
            worn = c.art; model.keeper.redress(id, art.file, art.aspect)
        }
    }
    private func paste() {
        let b = Keeper.board
        if let u = (b.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first, let d = try? Data(contentsOf: u) { model.reface(id, data: d) }
        else if let d = b.data(forType: .png) { model.reface(id, data: d) }
        else if let d = b.data(forType: .tiff), let png = NSBitmapImageRep(data: d)?.representation(using: .png, properties: [:]) { model.reface(id, data: png) }
        else { model.say("Le presse-papiers ne contient pas d’image.") }
    }
}
private struct Offer: View {
    let cover: Cover, ratio: Double, on: Bool, busy: Bool, go: () -> Void
    @State private var lost = false
    var body: some View {
        // Une adresse qui ne donne aucune image ne laisse pas de case vide.
        if !lost {
            Button(action: go) {
                VStack(alignment: .leading, spacing: 8) {
                    Color.wash.aspectRatio(ratio, contentMode: .fit)
                        .overlay { AsyncImage(url: URL(string: cover.thumb), transaction: .init(animation: .easeOut(duration: 0.25))) { p in if let i = p.image { i.resizable().aspectRatio(contentMode: .fill) } else if p.error != nil { Color.clear.onAppear { lost = true } } else { Color.clear } } }
                        .overlay { if busy { ZStack { Color.black.opacity(0.3); ProgressView().controlSize(.small) } } }
                        .clipShape(.rect(cornerRadius: 6, style: .continuous)).shadow(color: .black.opacity(0.16), radius: 5, y: 3)
                        .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.flame, lineWidth: 2.2).padding(-4.5).opacity(on ? 1 : 0) }
                    VStack(alignment: .leading, spacing: 1) { Text(cover.title.isEmpty ? cover.source : cover.title).font(.label(11.5, .semibold)).foregroundStyle(Color.ink).lineLimit(1); Text(cover.source).font(.label(10.5)).foregroundStyle(Color.soft).lineLimit(1) }
                }
                .contentShape(.rect)
            }
            .buttonStyle(Pop()).help([cover.title, cover.detail, cover.source].filter { !$0.isEmpty }.joined(separator: " · ")).accessibilityLabel(cover.title).accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}
