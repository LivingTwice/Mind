import SwiftUI
import UniformTypeIdentifiers

/// Tout ce que l'on a relevé au fil des lectures, rangé par source, et tout ce qu'il reste à faire, où que ce soit écrit.
struct HarvestPanel: View {
    enum Side: String, CaseIterable, Identifiable { case passages = "Passages", tasks = "Tâches"; var id: Self { self } }
    /// Une source, et ce qu'on en a gardé dans l'ordre du texte.
    struct Sheaf: Identifiable { var id: String, name: String, author: String, home: Card?, url: String, cards: [Card] }
    struct Chore: Identifiable { var card: Card, line: Int, depth: Int, text: String, done: Bool, memo: Bool; var id: String { "\(card.id)\(memo ? "m" : "t")\(line)" } }

    @State var side = Side.passages
    @Environment(Model.self) private var model
    @State private var words = ""
    @State private var fresh = ""
    @State private var past = false
    @FocusState private var seeking: Bool
    @FocusState private var adding: Bool

    var body: some View {
        let sheaves = side == .passages ? Self.sheaves(model.store, words) : [], chores = side == .tasks ? Self.chores(model.store, words) : []
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 18) {
                HStack(spacing: 2) {
                    ForEach(Side.allCases) { s in
                        Button { withAnimation(.settle) { side = s }; UserDefaults.standard.set(s.rawValue, forKey: "harvest") } label: {
                            Text(s.rawValue).font(.label(13, side == s ? .semibold : .medium)).foregroundStyle(side == s ? Color.ink : Color.soft).padding(.horizontal, 16).padding(.vertical, 8)
                                .background { if side == s { Capsule().fill(Color.paper).shadow(color: .black.opacity(0.08), radius: 5, y: 1) } }.contentShape(.capsule)
                        }.buttonStyle(.own).accessibilityAddTraits(side == s ? .isSelected : [])
                    }
                }
                .padding(4).background(Color.wash.opacity(0.8), in: .capsule)
                TextField("", text: $words, prompt: Text(side == .passages ? "Chercher un mot, un livre, un auteur…" : "Chercher une tâche…").font(.voice(19)).italic().foregroundStyle(Color.faint)).textFieldStyle(.plain).font(.voice(19)).italic().focused($seeking)
                if side == .passages, !sheaves.isEmpty { export(sheaves) }
            }
            .padding(.leading, 28).padding(.trailing, 30).padding(.top, 28).padding(.bottom, 16)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: side == .passages ? 34 : 26) {
                    if side == .passages { ForEach(sheaves) { SheafView(sheaf: $0) } } else { list(chores) }
                }
                .padding(.horizontal, 34).padding(.top, 18).padding(.bottom, 40)
                if side == .passages ? sheaves.isEmpty : chores.isEmpty { hint }
            }
            .scrollIndicators(.never)
            .mask(VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 14); Color.black })
            foot(sheaves, chores)
        }
        .foregroundStyle(Color.ink).frame(width: 860, height: 660)
        .onAppear { if side == .passages { seeking = true } else { adding = true } }
    }

    // MARK: Les passages

    /// Les passages gardés et les citations, par livre, article ou auteur. La source touchée le plus récemment vient d'abord.
    static func sheaves(_ store: Store, _ words: String = "") -> [Sheaf] {
        var by: [String: Sheaf] = [:]
        for c in store.alive where [.highlight, .quote].contains(c.kind) && !c.example && !c.hidden {
            let home = c.links.lazy.compactMap { store[$0] }.first { !$0.kind.isWriting && $0.deleted == nil }, source = c.kind == .quote ? c.facts["Source"] ?? "" : ""
            let key = home?.id ?? (c.kind == .highlight && !c.url.isEmpty ? c.url : (c.kind == .quote ? "q" + c.author : c.title).folded)
            let name = home?.name ?? (c.kind == .quote ? c.author.nilIfEmpty ?? "Sans auteur" : c.title.nilIfEmpty ?? c.domain.nilIfEmpty ?? "Sans source")
            var s = by[key] ?? Sheaf(id: key, name: name, author: home?.author ?? (c.kind == .quote ? source : c.author), home: home, url: c.url, cards: [])
            s.cards.append(c); by[key] = s
        }
        let want = words.folded.words
        return by.values.compactMap { s in
            var s = s
            if !want.isEmpty { let head = (s.name + " " + s.author).folded; if !want.allSatisfy(head.contains) { s.cards = s.cards.filter { c in let t = (head + " " + c.text + " " + c.memo + " " + c.allTags.joined(separator: " ")).folded; return want.allSatisfy(t.contains) } } }
            guard !s.cards.isEmpty else { return nil }
            s.cards.sort { a, b in let p = Int(a.facts["Page"] ?? "") ?? 0, q = Int(b.facts["Page"] ?? "") ?? 0; return p != q ? p < q : a.created < b.created }; return s
        }
        .sorted { a, b in (a.cards.map(\.created).max() ?? .distantPast, a.id) > (b.cards.map(\.created).max() ?? .distantPast, b.id) }
    }
    /// Le recueil, prêt à être collé ou rangé ailleurs.
    static func markdown(_ list: [Sheaf]) -> String {
        list.map { s in
            let head = "## " + s.name + (s.author.isEmpty || s.author == s.name ? "" : "\n*\(s.author)*") + (s.home?.url.isEmpty ?? s.url.isEmpty ? "" : "\n<\(s.home?.url ?? s.url)>")
            return ([head] + s.cards.map { c in quote(c) }).joined(separator: "\n\n")
        }.joined(separator: "\n\n---\n\n") + "\n"
    }
    static func quote(_ c: Card) -> String {
        c.text.components(separatedBy: "\n").map { $0.clean.isEmpty ? ">" : "> " + $0 }.joined(separator: "\n") + (c.facts["Page"].map { "\n> — page \($0)" } ?? "") + (c.memo.clean.isEmpty ? "" : "\n\n" + c.memo.clean)
    }
    private func export(_ list: [Sheaf]) -> some View {
        Menu {
            Button("Copier le recueil", systemImage: "doc.on.doc") { model.copy(Self.markdown(list)); model.say("Recueil copié.") }
            Button("Exporter en Markdown…", systemImage: "arrow.down.doc") {
                let p = NSSavePanel(); p.nameFieldStringValue = "Passages gardés.md"; p.canCreateDirectories = true; if let t = UTType(filenameExtension: "md") { p.allowedContentTypes = [t] }
                if p.runModal() == .OK, let u = p.url { do { try Data(("# Passages gardés\n\n" + Self.markdown(list)).utf8).write(to: u, options: .atomic); model.say("Recueil exporté.") } catch { model.say("Ce dossier refuse le fichier.") } }
            }
            Divider()
            Button("En faire un ouvrage", systemImage: "text.book.closed") { model.newBook("Passages gardés", form: .essay, leaves: list.map { s in Manuscript.Leaf(.chapter, s.name, s.cards.map(Self.quote).joined(separator: "\n\n")) }) }
        } label: { Image(systemName: "square.and.arrow.up").font(.system(size: 14, weight: .medium)).frame(width: 34, height: 34).contentShape(.circle) }
            .menuStyle(.button).buttonStyle(.pill).menuIndicator(.hidden).fixedSize().foregroundStyle(Color.soft).help("Copier, exporter, en faire un ouvrage")
    }

    // MARK: Les tâches

    /// Chaque case à cocher, dans les notes comme à côté des cartes. Le texte d'un exemple n'est à personne, ce qu'on écrit à côté est à toi.
    static func chores(_ store: Store, _ words: String = "") -> [Chore] {
        let want = words.folded.words
        return store.alive.filter { !$0.hidden && ($0.memo.contains("- [") || !$0.example && $0.kind == .note && $0.text.contains("- [")) }.sorted { ($0.touched, $0.id) > ($1.touched, $1.id) }.flatMap { c -> [Chore] in
            [(c.kind == .note && !c.example ? c.text : "", false), (c.memo, true)].flatMap { t, memo in
                t.components(separatedBy: "\n").enumerated().compactMap { i, row -> Chore? in
                    let lead = row.prefix { $0 == " " || $0 == "\t" }, l = row.dropFirst(lead.count); guard l.count > 6, l.hasPrefix("- [ ] ") || l.hasPrefix("- [x] ") || l.hasPrefix("- [X] ") else { return nil }
                    let said = String(l.dropFirst(6)).stripped.clean; guard !said.isEmpty, want.allSatisfy((said + " " + c.name).folded.contains) else { return nil }
                    return Chore(card: c, line: i, depth: min(3, (lead.contains("\t") ? lead.count * 2 : lead.count) / 2), text: said, done: !l.hasPrefix("- [ ]"), memo: memo)
                }
            }
        }
    }
    @ViewBuilder private func list(_ all: [Chore]) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.flame).frame(width: 20)
            TextField("", text: $fresh, prompt: Text("Une chose à faire, puis Entrée").foregroundStyle(Color.faint)).textFieldStyle(.plain).font(.voice(17)).focused($adding).onSubmit(add)
        }
        .padding(.horizontal, 14).padding(.vertical, 11).background(Color.wash.opacity(0.6), in: .rect(cornerRadius: 14, style: .continuous))
        let shown = all.filter { past || !$0.done }, order = shown.reduce(into: [String]()) { if $0.last != $1.card.id { $0.append($1.card.id) } }
        ForEach(order, id: \.self) { id in
            if let c = model.store[id] {
                VStack(alignment: .leading, spacing: 4) {
                    Button { model.panel = nil; model.open(id) } label: {
                        HStack(spacing: 10) {
                            if !c.kind.isWriting { MiniTile(card: c, box: CGSize(width: 26, height: 30)).frame(width: 28, height: 32) }
                            Text(c.kind == .note && shown.contains { $0.card.id == id && !$0.memo && $0.text == c.name } ? "Note, \(c.touched.gentle)" : c.name).font(.label(12.5, .semibold)).lineLimit(1); Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                        }.foregroundStyle(Color.soft).contentShape(.rect)
                    }.buttonStyle(.word).help("Ouvrir").padding(.bottom, 3)
                    ForEach(shown.filter { $0.card.id == id }) { t in
                        Button { withAnimation(.settle) { model.store.update(id) { if t.memo { $0.memo = $0.memo.togglingTask(t.line) } else { $0.text = $0.text.togglingTask(t.line) } } } } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Image(systemName: t.done ? "checkmark.circle.fill" : "circle").font(.system(size: 16)).foregroundStyle(t.done ? Color.flame : Color.faint).contentTransition(.symbolEffect(.replace))
                                Text(t.text).font(.voice(17)).strikethrough(t.done, color: Color.faint).foregroundStyle(t.done ? Color.faint : Color.ink).multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(.leading, CGFloat(t.depth) * 26).padding(.vertical, 5).contentShape(.rect)
                        }
                        .buttonStyle(.own).accessibilityLabel(t.text).accessibilityValue(t.done ? "faite" : "à faire").transition(.opacity.combined(with: .move(edge: .trailing)))
                    }
                }
            }
        }
    }
    /// Une tâche venue de nulle part rejoint la note « À faire », qui naît avec la première.
    private func add() {
        let t = fresh.clean; guard !t.isEmpty else { return }; fresh = ""; adding = true
        withAnimation(.settle) { model.chore(t) }
    }
    private var hint: some View {
        Text(!words.clean.isEmpty ? "Rien avec ces mots." : side == .passages ? "Surligne un passage dans un article ou un livre : il viendra ici, à côté des autres." : "Rien à faire. Une case se coche ici, où qu’elle soit écrite :\nune note, ou « Ce que j’en pense » à côté d’une image.")
            .font(.voice(17)).italic().foregroundStyle(Color.soft).multilineTextAlignment(.center).lineSpacing(4).frame(maxWidth: 520).frame(maxWidth: .infinity).padding(.top, side == .passages ? 130 : 60)
    }
    @ViewBuilder private func foot(_ sheaves: [Sheaf], _ chores: [Chore]) -> some View {
        let n = sheaves.reduce(0) { $0 + $1.cards.count }, left = chores.filter { !$0.done }.count, done = chores.count - left
        HStack {
            Text(side == .passages ? (n == 0 ? "" : "\(n) passage\(n > 1 ? "s" : ""), \(sheaves.count) source\(sheaves.count > 1 ? "s" : "")") : left == 0 ? (done > 0 ? "Tout est fait" : "") : "\(left) chose\(left > 1 ? "s" : "") à faire")
            Spacer()
            if side == .tasks, done > 0 { Button(past ? "Cacher celles qui sont faites" : "Voir \(done > 1 ? "les \(done) déjà faites" : "celle qui est faite")") { withAnimation(.settle) { past.toggle() } }.buttonStyle(.word) }
        }
        .font(.label(12)).foregroundStyle(Color.soft).padding(.horizontal, 34).frame(height: 44)
    }
}

private struct SheafView: View {
    let sheaf: HarvestPanel.Sheaf
    @Environment(Model.self) private var model
    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            Group {
                if let h = sheaf.home { MiniTile(card: h, box: CGSize(width: 62, height: 84)) }
                else { Image(systemName: sheaf.url.isEmpty ? "quote.opening" : "globe").font(.system(size: 19)).foregroundStyle(Color.faint).frame(width: 46, height: 46).background(Color.wash.opacity(0.7), in: .circle) }
            }
            .frame(width: 66, alignment: .top)
            VStack(alignment: .leading, spacing: 14) {
                Button { if let h = sheaf.home { model.panel = nil; model.open(h.id) } else if let u = URL(string: sheaf.url), !sheaf.url.isEmpty { NSWorkspace.shared.open(u) } } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(sheaf.name).font(.voice(21, .medium)).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading)
                        if !sheaf.author.isEmpty, sheaf.author != sheaf.name { Text(sheaf.author).font(.label(12.5)).foregroundStyle(Color.soft) }
                    }.contentShape(.rect)
                }.buttonStyle(.own).disabled(sheaf.home == nil && sheaf.url.isEmpty)
                ForEach(sheaf.cards) { PassageRow(card: $0) }
            }
            Spacer(minLength: 0)
        }
    }
}
private struct PassageRow: View {
    let card: Card
    @Environment(Model.self) private var model
    @State private var hover = false
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Capsule().fill(Color.flame.opacity(hover ? 0.9 : 0.4)).frame(width: 3)
            VStack(alignment: .leading, spacing: 7) {
                Text(card.text).font(.voice(16.5)).lineSpacing(4.5).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                if !card.memo.clean.isEmpty { Text(card.memo.stripped.clean).font(.voice(14.5)).italic().foregroundStyle(Color.soft).lineSpacing(3).fixedSize(horizontal: false, vertical: true) }
                if let p = card.facts["Page"] { Text("Page \(p)").font(.label(11)).foregroundStyle(Color.faint) }
            }
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                dot("doc.on.doc", "Copier") { model.copy(card.text); model.say("Passage copié.") }
                dot("square.and.pencil", "Ouvrir et annoter") { model.panel = nil; model.open(card.id) }
            }
            .opacity(hover ? 1 : 0)
        }
        .fixedSize(horizontal: false, vertical: true).contentShape(.rect).onHover { h in withAnimation(.quick) { hover = h } }
        .contextMenu {
            Button("Copier", systemImage: "doc.on.doc") { model.copy(card.text) }; Button("Ouvrir", systemImage: "arrow.up.left.and.arrow.down.right") { model.panel = nil; model.open(card.id) }
            Button("Oublier", systemImage: "trash") { withAnimation(.settle) { model.forget([card.id]) } }
        }
    }
    private func dot(_ s: String, _ h: String, _ go: @escaping () -> Void) -> some View { Button(action: go) { Image(systemName: s).font(.system(size: 12, weight: .medium)).frame(width: 28, height: 28).contentShape(.circle) }.buttonStyle(.pill).foregroundStyle(Color.soft).help(h).accessibilityLabel(h) }
}

extension Model {
    func chore(_ t: String) {
        let row = "- [ ] " + t
        if let note = store.alive.first(where: { $0.kind == .note && !$0.example && $0.name.folded == "a faire" }) { store.update(note.id) { $0.text = $0.text.clean.isEmpty ? row : $0.text.trimmingCharacters(in: .newlines) + "\n" + row; $0.touched = Date() } }
        else { var c = Card(.note, "À faire"); c.named = true; c.text = row; c.phase = .ready; store.save(c); refresh() }
    }
}
