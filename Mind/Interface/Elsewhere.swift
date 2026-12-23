import SwiftUI

/// Chercher ailleurs : quelques trouvailles du dehors, sous ce que ta mémoire connaît déjà. Rien ne part et rien ne s'affiche tant qu'on ne le demande pas.
struct Elsewhere: View {
    let cards: [Card]
    /// La largeur du mur « Même vibe ». Zéro dans la fiche.
    var wall: CGFloat = 0
    @Environment(Model.self) private var model
    @State private var found: [Echo] = []
    @State private var asked = false
    @State private var busy = false
    @State private var silent = false
    @State private var taking: Set<String> = []
    @State private var kept: Set<String> = []
    @State private var work: Task<Void, Never>?
    private var gap: CGFloat { wall > 0 ? VibeBoard.gap : pictures ? 8 : 14 }

    var body: some View {
        VStack(alignment: wall > 0 ? .center : .leading, spacing: wall > 0 ? 22 : 14) {
            if !asked {
                Button(action: search) {
                    HStack(spacing: 7) { Image(systemName: "binoculars").font(.system(size: 11, weight: .semibold)); Text("Chercher ailleurs").font(.label(12.5, .medium)) }
                        .foregroundStyle(Color.soft).padding(.horizontal, 10).padding(.vertical, 6).contentShape(.capsule)
                }
                .buttonStyle(.row).padding(.leading, wall > 0 ? 0 : -10).help(hint)
            } else {
                HStack(spacing: 8) {
                    Text("Ailleurs").font(.voice(wall > 0 ? 24 : 15)).italic().foregroundStyle(wall > 0 ? Color.ink : Color.soft)
                    if busy { ProgressView().controlSize(.mini) }
                    Spacer()
                    Button { work?.cancel(); withAnimation(.glide) { asked = false; busy = false; found = [] } } label: { Image(systemName: "xmark").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Color.faint).frame(width: 24, height: 24).contentShape(.circle) }.buttonStyle(.pill).help("Ranger").accessibilityLabel("Ranger les trouvailles")
                }
                if found.isEmpty { Text(busy ? "Je regarde au-dehors…" : silent ? "Wikipédia ne répond pas. Réessaie dans un moment." : "Rien trouvé qui lui ressemble.").font(.voice(wall > 0 ? 16 : 14)).italic().foregroundStyle(Color.faint).frame(maxWidth: .infinity, alignment: wall > 0 ? .center : .leading) }
                else { grid; Text(credit).font(.label(10.5)).foregroundStyle(Color.faint).frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
        .frame(maxWidth: .infinity, alignment: wall > 0 ? .center : .leading)
        .onDisappear { work?.cancel() }
    }
    private var pictures: Bool { wall > 0 || [.image, .screenshot, .palette].contains(cards.first?.kind ?? .image) }
    private var hint: String { pictures ? "Des images proches, hors de ta mémoire. Seuls quelques mots partent, jamais ton image." : "Des œuvres proches, hors de ta mémoire. Seuls le titre et le sujet partent." }
    private var credit: String { let names = found.map(\.source).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }; return names.formatted(.list(type: .and).locale(Locale(identifier: "fr_FR"))) + ". Un clic garde." }

    @ViewBuilder private var grid: some View {
        if pictures {
            // Dans la fiche, trois colonnes ; sur le mur, autant que les siennes.
            let wall = wall > 0 ? wall : 322, n = max(3, min(9, Int(wall / 238))), w = ((wall - gap * CGFloat(n - 1)) / CGFloat(n)).rounded(.down)
            HStack(alignment: .top, spacing: gap) {
                ForEach(Array(columns(n, wall > 330 ? 28 : 15).enumerated()), id: \.offset) { _, list in VStack(spacing: gap) { ForEach(list) { e in tile(e, CGSize(width: w, height: (w / min(2.2, max(0.56, e.aspect))).rounded())) } }.frame(width: w) }
            }
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: 3), spacing: 16) {
                ForEach(found.prefix(12)) { e in let a = min(1.9, max(0.56, e.aspect)); tile(e, a > 1 ? CGSize(width: 92, height: (92 / a).rounded()) : CGSize(width: (92 * a).rounded(), height: 92)).frame(height: 96) }
            }
        }
    }
    private func tile(_ e: Echo, _ size: CGSize) -> some View { EchoTile(echo: e, size: size, wide: wall > 0, busy: taking.contains(e.id), kept: kept.contains(e.id)) { take(e, $0) }.transition(.scale(scale: 0.92).combined(with: .opacity)) }
    /// La plus proche d'abord, dans la colonne la plus courte.
    private func columns(_ n: Int, _ most: Int) -> [[Echo]] {
        var out = [[Echo]](repeating: [], count: n), tall = [Double](repeating: 0, count: n)
        for e in found.prefix(most) { let i = tall.indices.min { tall[$0] < tall[$1] - 0.01 } ?? 0; out[i].append(e); tall[i] += 1 / min(2.2, max(0.56, e.aspect)) }
        return out
    }
    private func search() {
        withAnimation(.glide) { asked = true; busy = true }
        let store = model.store, some = cards, files = cards.map { Vibe.visible($0) && $0.kind != .palette ? store.file(Vibe.face($0)) : nil }, seen = cards.map { model.vibes.look($0.id) }, picturing = pictures
        work = Task {
            let seed = await Task.detached(priority: .userInitiated) { () -> Echoes.Seed in
                var s = Echoes.Seed(cards: some); guard picturing else { return s }
                // Une couverture n'a pas encore été décrite : on la regarde maintenant.
                if s.cards[0].objects.isEmpty, let f = files[0] { let l = Eye.look(f); s.cards[0].objects = l.labels; if s.cards[0].colors.isEmpty { s.cards[0].colors = l.colors } }
                for (i, c) in some.enumerated() {
                    if let l = seen[i], !l.print.isEmpty || c.kind == .palette { s.looks.append(l) }
                    else if c.kind == .palette { s.looks.append(Look.palette(c.colors)) }
                    else if let f = files[i], let image = Eye.thumbnail(f, 448) { var l = Look(); (l.hues, l.mood) = Look.glance(image); l.print = Look.gaze(image); s.looks.append(l) }
                }
                return s
            }.value
            let own = Set(store.alive.flatMap { [$0.url, $0.facts["lien"] ?? "", Catalog.covered.contains($0.kind) ? $0.title.folded : ""] })
            let misses = await Net.misses, list = await Echoes.like(seed, pictures: picturing).filter { !own.contains($0.id) && !($0.listing.kind != .image && own.contains($0.listing.title.folded)) }
            let after = await Net.misses; guard !Task.isCancelled else { return }
            withAnimation(.glide) { found = list; silent = list.isEmpty && after > misses; busy = false }
        }
    }
    private func take(_ e: Echo, _ from: CGRect?) {
        guard !taking.contains(e.id), !kept.contains(e.id) else { return }
        taking.insert(e.id)
        Task { let ok = await model.keeper.welcome(e, from: from); taking.remove(e.id); if ok { withAnimation(.settle) { _ = kept.insert(e.id) } } else { withAnimation(.glide) { found.removeAll { $0.id == e.id } }; model.say("Cette image ne répond plus.") } }
    }
}

/// Une trouvaille. Un clic la garde ; le menu ouvre sa page d'origine.
private struct EchoTile: View {
    let echo: Echo, size: CGSize, wide: Bool, busy: Bool, kept: Bool, take: (CGRect?) -> Void
    @State private var hover = false
    @State private var spot = Spot()
    private var corner: CGFloat { wide ? 12 : echo.listing.kind == .image ? 8 : 5 }
    private var name: String { [echo.listing.title, echo.listing.kind == .image ? echo.maker : echo.listing.author.isEmpty ? echo.listing.detail : echo.listing.author, echo.licence].filter { !$0.isEmpty }.joined(separator: " · ") }
    var body: some View {
        Button { take(spot.frame) } label: {
            Group { if let i = echo.image { Image(decorative: i, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: .fill) } else { Color.wash } }
                .frame(width: size.width, height: size.height).clipShape(.rect(cornerRadius: corner, style: .continuous))
                .overlay { if wide, hover, !kept { LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom).clipShape(.rect(cornerRadius: corner, style: .continuous)).transition(.opacity) } }
                .overlay(alignment: .bottomLeading) { if wide, hover, !kept { Text(name).font(.label(12, .semibold)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading).padding(12).padding(.trailing, 30).transition(.opacity) } }
                .overlay(alignment: .bottomTrailing) {
                    if hover || busy || kept {
                        ZStack { Circle().fill(kept ? Color.flame : .black.opacity(0.62)); if busy { ProgressView().controlSize(.mini).tint(.white) } else { Image(systemName: kept ? "checkmark" : "plus").font(.system(size: wide ? 11 : 9, weight: .bold)).foregroundStyle(.white) } }
                            .frame(width: wide ? 26 : 20, height: wide ? 26 : 20).padding(wide ? 9 : 5).transition(.scale.combined(with: .opacity))
                    }
                }
                .shadow(color: .black.opacity(hover ? 0.22 : 0.1), radius: hover ? 12 : 5, y: hover ? 6 : 2).contentShape(.rect)
        }
        .buttonStyle(.own).opacity(kept ? 0.72 : 1)
        .onHover { h in withAnimation(.quick) { hover = h } }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { [spot] in spot.frame = $0 }
        .help(kept ? "Dans ton esprit" : name)
        .contextMenu {
            if !kept { Button("Garder") { take(spot.frame) } }
            if let u = echo.listing.url.webURL { Button("Voir la page d’origine") { NSWorkspace.shared.open(u) }; Button("Copier l’adresse") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(u.absoluteString, forType: .string) } }
        }
        .accessibilityLabel(kept ? "\(echo.listing.title), gardé" : "Garder \(echo.listing.title)")
    }
}
