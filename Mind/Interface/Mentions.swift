import SwiftUI

/// Ce qui ne porte pas le mot cherché mais en parle, passage à l'appui. Replié tant que la grille répond déjà.
struct MentionShelf: View {
    @Environment(Model.self) private var model
    @State private var all = false
    private var open: Bool { model.unfolded || model.results.isEmpty }

    var body: some View {
        let list = model.mentions, few = 8
        VStack(alignment: .leading, spacing: 0) {
            if model.results.isEmpty {
                Text(title(list)).font(.voice(19)).italic().foregroundStyle(Color.soft).padding(.bottom, 14)
            } else {
                Button { withAnimation(.glide) { model.unfolded.toggle() } } label: {
                    HStack(spacing: 9) {
                        Text(title(list)).font(.voice(19)).italic()
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).rotationEffect(.degrees(open ? 90 : 0))
                    }
                    .foregroundStyle(Color.soft).contentShape(.rect)
                }
                .buttonStyle(.word).padding(.bottom, open ? 14 : 0).accessibilityHint(open ? "Replier" : "Voir les passages")
            }
            if open {
                ForEach(all ? list : Array(list.prefix(few))) { m in MentionRow(mention: m) }
                if !all, list.count > few { Button("Voir les \(list.count - few) autres") { withAnimation(.glide) { all = true } }.buttonStyle(.word).font(.label(12.5, .semibold)).foregroundStyle(Color.flame).padding(.top, 12).padding(.leading, 14) }
            }
        }
        .frame(maxWidth: 760, alignment: .leading)
        .onChange(of: model.query) { all = false }
    }
    private func title(_ list: [Store.Mention]) -> String {
        let n = list.count, books = list.allSatisfy { $0.card.kind == .book }, what = books ? (n > 1 ? "livres" : "livre") : (n > 1 ? "cartes" : "carte")
        if model.results.isEmpty { return (model.query.text.words.count > 1 ? "Aucune carte à ce nom" : "Aucun titre, auteur ni tag") + ", mais \(n) \(what) en parle\(n > 1 ? "nt" : "") :" }
        return "\(n) \(books ? (n > 1 ? "autres livres" : "autre livre") : (n > 1 ? "autres cartes" : "autre carte")) en parle\(n > 1 ? "nt" : "")"
    }
}

private struct MentionRow: View {
    let mention: Store.Mention
    @Environment(Model.self) private var model
    @State private var frame = CGRect.zero
    var body: some View {
        let c = mention.card, n = mention.excerpt.count
        Button { model.open(mention, from: frame) } label: {
            HStack(alignment: .top, spacing: 16) {
                MiniTile(card: c, box: CGSize(width: 40, height: 56)).frame(width: 42, height: 58)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(c.name).font(.label(13, .semibold)).foregroundStyle(Color.ink).lineLimit(1)
                        if !c.author.isEmpty { Text(c.author).font(.label(12)).foregroundStyle(Color.soft).lineLimit(1).layoutPriority(-1) }
                    }
                    Text(quote).font(.voice(15.5)).foregroundStyle(Color.ink.opacity(0.86)).lineSpacing(2.5).lineLimit(3).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Text(mention.pages ? "\(n) passage\(n > 1 ? "s" : "")" : "Dans sa description").font(.label(11.5)).foregroundStyle(Color.soft)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 12).contentShape(.rect)
        }
        .buttonStyle(.row).padding(.horizontal, -14).onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        .help(mention.pages && c.isReadable ? "Ouvrir sur ces passages" : "Ouvrir")
    }
    private var quote: AttributedString {
        var s = AttributedString(mention.excerpt.text)
        for m in mention.excerpt.marks { if let r = Range(NSRange(m), in: s) { s[r].foregroundColor = Color.flame } }
        return s
    }
}
