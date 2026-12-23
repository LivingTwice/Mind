import SwiftUI

/// Tous les tags au même endroit : un clic montre les cartes, le crayon renomme ou fusionne, la croix retire et peut s'annuler.
struct TagManager: View {
    @Environment(Model.self) private var model
    @State private var filter = ""
    var body: some View {
        let all = model.store.tagCounts, w = filter.folded.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        let shown = w.isEmpty ? all : all.filter { $0.tag.folded.contains(w) }
        VStack(alignment: .leading, spacing: 0) {
            if all.isEmpty {
                VStack(spacing: 10) {
                    Text("Aucun tag pour l’instant.").font(.voice(22)).italic().foregroundStyle(Color.ink)
                    Text("Mind en propose dès qu’une carte arrive, et tu peux ajouter les tiens.").font(.label(12.5)).foregroundStyle(Color.soft)
                }
                .frame(maxWidth: .infinity).padding(.top, 150)
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.faint)
                    TextField("Filtrer", text: $filter).textFieldStyle(.plain).font(.label(13.5))
                    Text(w.isEmpty ? "\(all.count) tag\(all.count > 1 ? "s" : "")" : "\(shown.count) sur \(all.count)").font(.label(12)).foregroundStyle(Color.faint).contentTransition(.numericText())
                }
                .padding(.horizontal, 14).frame(height: 38).background(Color.wash.opacity(0.8), in: .rect(cornerRadius: 12, style: .continuous)).padding(.bottom, 12)
                if shown.isEmpty { Text("Aucun tag ne contient « \(filter.clean) ».").font(.voice(16)).italic().foregroundStyle(Color.soft).padding(.top, 24).frame(maxWidth: .infinity) }
                LazyVStack(spacing: 2) { ForEach(shown, id: \.tag.folded) { t in TagRow(tag: t.tag, count: t.count).transition(.opacity) } }
            }
        }
        .onDisappear { model.renaming = nil }
    }
}

private struct TagRow: View {
    let tag: String, count: Int
    @Environment(Model.self) private var model
    @State private var hover = false
    @State private var name = ""
    @FocusState private var typing: Bool

    var body: some View {
        let editing = model.renaming == tag.folded
        HStack(spacing: 10) {
            if editing {
                Text("#").foregroundStyle(Color.flame)
                TextField("Nouveau nom", text: $name).textFieldStyle(.plain).focused($typing).onSubmit(save)
                    .onAppear { name = tag; DispatchQueue.main.async { typing = true } }
                if let twin { Text("Fusionne avec #\(twin.tag)").font(.label(12)).foregroundStyle(Color.flame).lineLimit(1).transition(.opacity) }
                Button("Annuler") { stop() }.foregroundStyle(Color.soft)
                Button(twin == nil ? "Renommer" : "Fusionner", action: save).foregroundStyle(valid ? .white : Color.faint).padding(.horizontal, 13).frame(height: 27).background(valid ? Color.flame : Color.wash, in: .capsule).disabled(!valid)
            } else {
                Button { model.visit(tag: tag) } label: {
                    HStack(spacing: 9) {
                        Text("#\(tag)").foregroundStyle(Color.ink).lineLimit(1)
                        Text("\(count)").font(.label(12)).foregroundStyle(Color.faint)
                        Spacer(minLength: 0)
                        if hover { Text(count > 1 ? "Voir les \(count) cartes" : "Voir la carte").font(.label(12)).foregroundStyle(Color.soft).transition(.opacity) }
                    }
                    .frame(maxHeight: .infinity).contentShape(.rect)
                }
                .buttonStyle(.own).accessibilityLabel("Tag \(tag), \(count) cartes")
                action("pencil", "Renommer ou fusionner") { withAnimation(.quick) { model.renaming = tag.folded } }
                action("xmark", "Retirer de toutes les cartes") { model.drop(tag: tag) }
            }
        }
        .buttonStyle(.word).font(.label(13.5)).padding(.leading, 12).padding(.trailing, 7).frame(height: 40)
        .background(editing ? Color.raised : Color.wash.opacity(hover ? 0.9 : 0), in: .rect(cornerRadius: 11, style: .continuous))
        .overlay { if editing { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.flame.opacity(0.6), lineWidth: 1.4) } }
        .onHover { h in withAnimation(.quick) { hover = h } }
        .animation(.quick, value: twin?.tag)
    }
    private func action(_ symbol: String, _ help: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: symbol).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(hover ? Color.ink : Color.faint).frame(width: 28, height: 28).background(Color.raised.opacity(hover ? 1 : 0), in: .circle).contentShape(.circle) }.buttonStyle(.pill).help(help).accessibilityLabel(help)
    }
    private var wanted: String { name.replacingOccurrences(of: "#", with: "").clean }
    private var valid: Bool { !wanted.isEmpty && wanted != tag }
    /// Un autre tag porte déjà ce nom : renommer les réunit.
    private var twin: (tag: String, count: Int)? { wanted.isEmpty || wanted.folded == tag.folded || model.renaming != tag.folded ? nil : model.store.tagCounts.first { $0.tag.folded == wanted.folded } }
    private func save() { if valid { model.rename(tag: tag, to: twin?.tag ?? wanted) } else { stop() } }
    private func stop() { withAnimation(.quick) { model.renaming = nil } }
}
