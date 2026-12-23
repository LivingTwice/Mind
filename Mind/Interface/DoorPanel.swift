import SwiftUI

/// Choisir où mène une carte, sans toucher ni à sa fiche ni à sa couverture.
struct DoorPanel: View {
    let id: String
    @Environment(Model.self) private var model
    @State private var typed = ""
    @State private var doors: [Door] = []
    @State private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        if let card = model.store[id] {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Où mène cette carte").font(.voice(26)).italic()
                    Text(card.name).font(.label(13)).foregroundStyle(Color.soft).lineLimit(1)
                }
                HStack(spacing: 10) {
                    TextField("", text: $typed, prompt: Text("Colle une adresse…").foregroundStyle(Color.faint)).textFieldStyle(.plain).font(.system(size: 14.5)).focused($focused).onSubmit { write(card) }
                        .padding(.horizontal, 14).padding(.vertical, 11).background(Color.wash.opacity(0.7), in: .rect(cornerRadius: 12, style: .continuous)).accessibilityLabel("Adresse")
                    Button("Valider") { write(card) }.buttonStyle(FlameButton()).disabled(typed.looseURL == nil || typed.clean == card.way)
                }
                if !doors.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 9) { Title("Ou choisis un site"); if busy { ProgressView().controlSize(.mini) } }
                        VStack(spacing: 2) { ForEach(doors) { d in DoorRow(door: d, on: card.way == d.url) { set(card, d.url, d.name) } } }
                    }
                }
                if let own = card.facts["lien"], !own.isEmpty, !card.url.isEmpty {
                    PillButton("Revenir au lien d’origine", "arrow.uturn.backward") { set(card, "", URL(string: card.url)?.host()?.replacingOccurrences(of: "www.", with: "") ?? "") }.help(card.url)
                }
            }
            .padding(30).foregroundStyle(Color.ink).frame(width: 560)
            .onAppear { typed = card.way; doors = Doors.plain(card); focused = true }
            .task {
                guard model.curious else { return }
                busy = true
                for await d in Doors.exact(card) { withAnimation(.settle) { if let i = doors.firstIndex(where: { $0.name == d.name }) { doors[i] = d } else { doors.append(d) } } }
                busy = false
            }
        }
    }
    private func write(_ card: Card) {
        guard let u = typed.looseURL else { model.say("Cette adresse semble incomplète."); return }
        set(card, u.absoluteString, u.host()?.replacingOccurrences(of: "www.", with: "") ?? "")
    }
    private func set(_ card: Card, _ url: String, _ name: String) {
        model.store.update(card.id) { $0.facts["lien"] = url.isEmpty || url == $0.url ? nil : url }
        model.panel = nil; model.say(name.isEmpty ? "Lien changé." : "Cette carte mène maintenant à \(name).")
    }
}
private struct DoorRow: View {
    let door: Door, on: Bool, go: () -> Void
    @State private var hover = false
    var body: some View {
        HStack(spacing: 0) {
            Button(action: go) {
                HStack(spacing: 13) {
                    Image(systemName: on ? "checkmark.circle.fill" : door.exact ? "arrow.right.circle" : "magnifyingglass").font(.system(size: 17, weight: .light)).foregroundStyle(on || hover ? Color.flame : Color.soft).frame(width: 22)
                    Text(door.name).font(.label(13.5, .semibold)); Text(on ? "Lien actuel" : door.exact ? "La page exacte" : "La recherche de ce titre").font(.label(12)).foregroundStyle(Color.soft)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12).padding(.vertical, 9).contentShape(.rect)
            }
            .buttonStyle(.own).accessibilityLabel("\(door.name), \(door.exact ? "la page exacte" : "la recherche de ce titre")")
            Button { if let u = URL(string: door.url) { NSWorkspace.shared.open(u) } } label: { Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.soft).frame(width: 30, height: 30) }.buttonStyle(.icon).help("Aller voir, sans rien changer").padding(.trailing, 5)
        }
        .background(Color.wash.opacity(on ? 0.9 : hover ? 0.5 : 0), in: .rect(cornerRadius: 12, style: .continuous)).padding(.horizontal, -12)
        .onHover { h in withAnimation(.quick) { hover = h } }
    }
}
