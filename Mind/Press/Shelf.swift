import SwiftUI

/// Le nom d'un champ, puis sa ligne.
struct DeskField: View {
    var name: String, hint = "", text: Binding<String>, tall = false
    init(_ name: String, _ text: Binding<String>, hint: String = "", tall: Bool = false) { self.name = name; self.text = text; self.hint = hint; self.tall = tall }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(name).font(.label(11.5)).foregroundStyle(Color.soft)
            TextField(hint, text: text, axis: tall ? .vertical : .horizontal).lineLimit(tall ? 2...12 : 1...1).textFieldStyle(.plain).font(tall ? .voice(13.5) : .label(13)).foregroundStyle(Color.ink).padding(.horizontal, 11).padding(.vertical, 8).background(Color.raised.opacity(0.75), in: .rect(cornerRadius: 10, style: .continuous)).accessibilityLabel(name)
        }
    }
}

extension AttributedString {
    /// Une référence telle qu'elle s'imprimera, italiques compris.
    init(ink runs: [Prose.Run], size: CGFloat) {
        self.init(); for r in runs { var a = AttributedString(r.text); var f = Font.system(size: r.sup || r.sub ? size * 0.75 : size, design: .serif); if r.italic { f = f.italic() }; if r.bold { f = f.bold() }; a.font = f; if r.sup { a.baselineOffset = size * 0.3 }; append(a) }
    }
}

// MARK: Les sources

/// La bibliothèque de l'ouvrage : chaque source dans le style choisi, à citer d'un clic, à compléter d'un autre.
struct SourcesSide: View {
    @Bindable var desk: Desk
    @Environment(Model.self) private var model
    @State private var term = ""
    @State private var cards: [Card] = []
    @State private var seeking = false
    var body: some View {
        if let k = desk.editing, desk.book.sources.contains(where: { $0.id == k }) { SourceForm(desk: desk, key: k) } else { shelf }
    }
    private var shelf: some View {
        let list = found, citer = Citer(desk.book.citing, french: desk.book.french, list: desk.book.sources, order: desk.book.citing.numbered ? (desk.opus?.cited ?? []) : [])
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Style de citation").font(.label(11.5)).foregroundStyle(Color.soft)
                Picker("", selection: $desk.book.citing) { ForEach(Citer.Style.allCases) { Text($0.label).tag($0) } }.labelsHidden().accessibilityLabel("Style de citation")
                Text(desk.book.citing.why).font(.label(11)).foregroundStyle(Color.faint).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                HStack(spacing: 7) { Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.faint); TextField("Auteur, titre, DOI, ISBN…", text: $term).textFieldStyle(.plain).font(.label(13)).onSubmit { if let n = number { fetch(n) } } }.padding(.horizontal, 11).padding(.vertical, 8).background(Color.raised.opacity(0.75), in: .rect(cornerRadius: 10, style: .continuous))
                more
            }
            if let n = number { online(n) }
            if !desk.book.sources.isEmpty {
                VStack(spacing: 7) { ForEach(list) { s in row(s, citer) } }
                if list.isEmpty, cards.isEmpty, number == nil { Text("Rien de ce nom dans cet ouvrage.").font(.label(11.5)).foregroundStyle(Color.faint) }
            } else if term.clean.isEmpty { empty }
            if !cards.isEmpty {
                VStack(alignment: .leading, spacing: 7) { Text("Dans Mind").font(.label(11.5)).foregroundStyle(Color.soft); ForEach(cards) { c in offer(c) } }
            }
            if !term.clean.isEmpty, number == nil { Button { let k = desk.keep(Source(.book, [.title: term.clean])); term = ""; desk.editing = k } label: { Label("Nouvelle source « \(term.clean.clipped(22)) »", systemImage: "square.and.pencil").font(.label(12.5, .semibold)).foregroundStyle(Color.flame).contentShape(.rect) }.buttonStyle(.word) }
            if desk.book.sources.count > 1 {
                VStack(spacing: 10) { flip("Classer la bibliographie par nature", $desk.book.sorted).disabled(desk.book.citing.numbered); flip("Y mettre aussi ce qui n’est pas cité", $desk.book.entire) }.padding(.top, 4)
            }
        }
        .task(id: term) { try? await Task.sleep(for: .milliseconds(term.isEmpty ? 0 : 180)); guard !Task.isCancelled else { return }; look() }
    }
    private var number: References.Number? { References.number(term) }
    /// Dans l'ordre de la bibliographie : ce qu'on voit ici est ce qui s'imprimera.
    private var found: [Source] {
        let all = desk.book.sources, w = term.folded.clean, some = w.isEmpty ? all : all.filter { ($0.id + " " + $0[.author] + " " + $0[.title] + " " + $0[.container] + " " + $0.when).folded.contains(w) }
        return Citer(desk.book.citing == .vancouver || desk.book.citing == .ieee || desk.book.citing == .isoNumbers ? .apa : desk.book.citing, french: desk.book.french, list: some).shelf(some.map(\.id))
    }
    private var empty: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("Aucune source encore").font(.voice(17)).italic().foregroundStyle(Color.ink)
            Text("Cherche un livre ou un article de ta bibliothèque Mind, colle un DOI ou un ISBN, importe un fichier Zotero. Ensuite, tape [@ dans le texte pour citer.").font(.label(12.5)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) { PillButton("Nouvelle", "plus") { desk.editing = desk.keep(Source(.book, [:])) }; PillButton("Importer…", "tray.and.arrow.down") { desk.importSources() } }
        }
        .padding(.vertical, 4)
    }
    private var more: some View {
        Menu {
            Section("Nouvelle source") { ForEach(Source.Kind.allCases, id: \.self) { k in Button { desk.editing = desk.keep(Source(k, [:])) } label: { Label(k.label, systemImage: k.symbol) } } }
            Divider()
            Button("Importer BibTeX ou RIS…", systemImage: "tray.and.arrow.down") { desk.importSources() }
            Menu("Exporter les sources", systemImage: "square.and.arrow.up") { Button("En BibTeX…") { desk.exportSources(ris: false) }; Button("En RIS…") { desk.exportSources(ris: true) } }.disabled(desk.book.sources.isEmpty)
        } label: { Image(systemName: "plus").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.flame).frame(width: 34, height: 34).background(Color.raised.opacity(0.75), in: .rect(cornerRadius: 10, style: .continuous)).contentShape(.rect) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Ajouter, importer, exporter des sources").accessibilityLabel("Ajouter une source")
    }
    @ViewBuilder private func online(_ n: References.Number) -> some View {
        if model.curious {
            Button { fetch(n) } label: { HStack(spacing: 8) { if seeking { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.down.circle").font(.system(size: 14)) }; Text(seeking ? "Je cherche sa fiche…" : "Remplir la fiche depuis ce \(n.said.components(separatedBy: " ")[0])").font(.label(12.5, .semibold)) }.foregroundStyle(Color.flame).contentShape(.rect) }.buttonStyle(.word).disabled(seeking)
        } else { Text("Active « Compléter en ligne » dans les réglages pour remplir une fiche depuis son DOI ou son ISBN.").font(.label(11.5)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true) }
    }
    private func fetch(_ n: References.Number) {
        guard model.curious, !seeking else { return }; seeking = true
        Task { let s = await References.find(n); seeking = false; if let s { let k = desk.keep(s); term = ""; desk.editing = k } else { model.say("Aucune fiche trouvée pour ce numéro.") } }
    }
    private func row(_ s: Source, _ citer: Citer) -> some View {
        let n = desk.opus?.tally[s.id] ?? 0, lacks = s.lacks
        return HStack(alignment: .top, spacing: 9) {
            Image(systemName: s.kind.symbol).font(.system(size: 11)).foregroundStyle(Color.flame).frame(width: 16).padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                if s[.title].isEmpty, s[.author].isEmpty { Text("Fiche à remplir").font(.voice(12.5)).italic().foregroundStyle(Color.soft) } else { Text(AttributedString(ink: citer.entry(s), size: 12)).foregroundStyle(Color.ink).lineLimit(5).fixedSize(horizontal: false, vertical: true) }
                HStack(spacing: 6) { Text(n == 0 ? "Pas encore citée" : n == 1 ? "Citée une fois" : "Citée \(n) fois"); if !lacks.isEmpty { Text("Il manque \(lacks.map { s.kind.name($0).lowercasedFirst }.joined(separator: ", "))").foregroundStyle(Color.flame) } }.font(.label(11)).foregroundStyle(Color.faint).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { desk.cite(s.id) } label: { Image(systemName: "text.insert").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.soft).frame(width: 26, height: 24).contentShape(.rect) }.buttonStyle(.icon).help("Citer ici").accessibilityLabel("Citer \(s.brief)")
        }
        .padding(9).background(Color.raised.opacity(0.55), in: .rect(cornerRadius: 11, style: .continuous)).contentShape(.rect).onTapGesture { desk.editing = s.id }
        .contextMenu { Button("Citer ici") { desk.cite(s.id) }; Button("Ouvrir la fiche") { desk.editing = s.id }; Button("Copier la référence") { model.copy(Citer.text(citer.entry(s))) }; Divider(); Button("Retirer", role: .destructive) { desk.drop(s.id) } }
        .accessibilityElement(children: .contain)
    }
    private func offer(_ c: Card) -> some View {
        Button { let k = desk.keep(Source.from(c)); term = ""; if desk.book.sources.first(where: { $0.id == k })?.lacks.isEmpty == false { desk.editing = k } } label: {
            HStack(spacing: 9) { Image(systemName: c.kind.symbol).font(.system(size: 11)).foregroundStyle(Color.flame).frame(width: 16); VStack(alignment: .leading, spacing: 1) { Text(c.name).font(.label(12.5)).foregroundStyle(Color.ink).lineLimit(1); if !c.author.isEmpty { Text(c.author).font(.label(11)).foregroundStyle(Color.soft).lineLimit(1) } }; Spacer(minLength: 0); Image(systemName: "plus").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.soft) }.padding(9).background(Color.raised.opacity(0.4), in: .rect(cornerRadius: 11, style: .continuous)).contentShape(.rect)
        }.buttonStyle(.row).help("Ajouter aux sources")
    }
    private func look() {
        let taken = Set(desk.book.sources.map(\.card)), able: Set<Kind> = [.book, .article, .site, .film, .series, .video, .pdf, .podcast]
        cards = term.clean.count < 2 ? [] : Array(model.store.search(Query(text: term), in: nil).filter { able.contains($0.kind) && !taken.contains($0.id) && !$0.hidden }.prefix(5))
    }
    private func flip(_ name: String, _ v: Binding<Bool>) -> some View { Toggle(isOn: v) { Text(name).font(.label(12.5)).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading) }.toggleStyle(.switch).controlSize(.mini).tint(Color.flame) }
}

/// La fiche d'une source. Sa référence se compose sous les yeux à mesure qu'elle se remplit.
private struct SourceForm: View {
    @Bindable var desk: Desk
    let key: String
    @Environment(Model.self) private var model
    @State private var name = ""
    var body: some View {
        if let i = desk.book.sources.firstIndex(where: { $0.id == key }) {
            let s = desk.book.sources[i], citer = Citer(desk.book.citing, french: desk.book.french, list: desk.book.sources, order: desk.book.citing.numbered ? [key] : [])
            VStack(alignment: .leading, spacing: 13) {
                Button { finish() } label: { HStack(spacing: 6) { Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold)); Text("Toutes les sources") }.font(.label(12.5, .semibold)).foregroundStyle(Color.flame).contentShape(.rect) }.buttonStyle(.word)
                VStack(alignment: .leading, spacing: 8) {
                    if s[.title].isEmpty, s[.author].isEmpty { Text("La référence s’écrira ici.").font(.voice(13)).italic().foregroundStyle(Color.faint) } else { Text(AttributedString(ink: citer.entry(s), size: 13)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
                    if let l = desk.label("[@\(key)]") { HStack(spacing: 6) { Text(desk.book.citing.noted ? "En note" : "Dans le texte").foregroundStyle(Color.faint); Text(desk.book.citing.noted ? Self.noted(citer, key) : l).foregroundStyle(Color.soft).lineLimit(3) }.font(.label(11)) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(12).background(Color.raised, in: .rect(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 5) { Text("Nature").font(.label(11.5)).foregroundStyle(Color.soft); Picker("", selection: $desk.book.sources[i].kind) { ForEach(Source.Kind.allCases, id: \.self) { Text($0.label).tag($0) } }.labelsHidden().accessibilityLabel("Nature") }
                ForEach(rows(s.kind), id: \.self) { pair in
                    HStack(alignment: .top, spacing: 10) { ForEach(pair, id: \.self) { f in DeskField(s.kind.name(f) + (s.lacks.contains(f) ? " ·" : ""), field(i, f), hint: f.hint) } }
                }
                DeskField("Pour toi, jamais imprimé", $desk.book.sources[i].note, hint: "Ce que tu en retiens", tall: true)
                HStack(alignment: .bottom, spacing: 10) { DeskField("Clé", $name).onSubmit { rekey() }; Text("[@\(key)]").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Color.faint).padding(.bottom, 9).textSelection(.enabled) }
                HStack(spacing: 8) {
                    PillButton("Citer ici", "text.insert") { rekey(); desk.cite(name.isEmpty ? key : name) }
                    if !s.card.isEmpty, model.store[s.card] != nil { PillButton("Sa carte", "arrow.up.right") { let c = s.card; model.focus = nil; model.open(c) } }
                }
                .padding(.top, 4)
                Button(role: .destructive) { desk.editing = nil; desk.drop(key) } label: { Text("Retirer cette source").font(.label(12)).foregroundStyle(Color.soft).contentShape(.rect) }.buttonStyle(.word)
            }
            .onAppear { name = key }.onChange(of: key) { name = key }
            .onDisappear { if let s = desk.book.sources.first(where: { $0.id == key }), s[.title].isEmpty, s[.author].isEmpty, s.data.isEmpty { desk.book.sources.removeAll { $0.id == key } } }
        }
    }
    private static func noted(_ c: Citer, _ k: String) -> String { var t = Citer.Trail(); return Citer.text(c.note([Cite(key: k)], &t)) }
    /// La valeur telle qu'elle est tapée, espaces compris.
    private func field(_ i: Int, _ f: Source.Field) -> Binding<String> { Binding(get: { desk.book.sources.indices.contains(i) ? desk.book.sources[i].data[f.rawValue] ?? "" : "" }, set: { v in guard desk.book.sources.indices.contains(i) else { return }; desk.book.sources[i].data[f.rawValue] = v.isEmpty ? nil : v }) }
    /// Les champs brefs vont par deux.
    private func rows(_ k: Source.Kind) -> [[Source.Field]] { var out: [[Source.Field]] = []; for f in k.fields { if f.short, let l = out.last, l.count == 1, l[0].short { out[out.count - 1].append(f) } else { out.append([f]) } }; return out }
    /// Une clé donnée d'office suit l'auteur et l'année tant que rien ne la cite.
    private func finish() {
        rekey(); let now = name.isEmpty ? key : name
        if now == key, key.hasPrefix("source"), (desk.opus?.tally[key] ?? 0) == 0, let i = desk.book.sources.firstIndex(where: { $0.id == key }), !desk.book.sources[i].when.isEmpty || !desk.book.sources[i][.author].isEmpty { let others = desk.book.sources.filter { $0.id != key }; desk.book.sources[i].id = desk.book.sources[i].key(among: others) }
        desk.editing = nil
    }
    private func rekey() { let k = name.clean; guard !k.isEmpty, k != key else { return }; desk.rename(key, k); if desk.book.sources.contains(where: { $0.id == k }) { desk.editing = k } }
}

// MARK: Relire avant de rendre

/// Ce qui cloche encore : une référence incomplète, un renvoi perdu, une page de titre à remplir.
struct CheckSide: View {
    @Bindable var desk: Desk
    var body: some View {
        let list = desk.issues, grave = list.filter(\.grave), rest = list.filter { !$0.grave }
        VStack(alignment: .leading, spacing: 18) {
            if desk.opus == nil { ProgressView().controlSize(.small) }
            else if list.isEmpty { VStack(alignment: .leading, spacing: 8) { Image(systemName: "checkmark.seal").font(.system(size: 24, weight: .light)).foregroundStyle(Color.flame); Text("Rien à signaler").font(.voice(19)).italic().foregroundStyle(Color.ink); Text("Les renvois mènent quelque part, les sources sont complètes, la page de titre est remplie.").font(.label(12.5)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true) } }
            if !grave.isEmpty { group("À corriger", grave) }; if !rest.isEmpty { group("À regarder", rest) }
            VStack(alignment: .leading, spacing: 9) {
                Text("L’appareil").font(.label(11.5)).foregroundStyle(Color.soft)
                if let o = desk.opus {
                    stat("Sources citées", "\(o.cited.filter { k in desk.book.sources.contains { $0.id == k } }.count) sur \(desk.book.sources.count)"); stat("Notes", "\(o.chunks.reduce(0) { $0 + Self.notes($1) })"); if desk.book.shape.captions > 0 { stat("Figures", "\(o.figures.count)"); stat("Tableaux", "\(o.tables.count)") }
                }
                Text(desk.form.usual).font(.label(11.5)).foregroundStyle(Color.faint).fixedSize(horizontal: false, vertical: true).padding(.top, 3)
            }
        }
    }
    private static func notes(_ c: Opus.Chunk) -> Int { var n = 0; for p in c.pieces { p.each { n += $0.filter { $0.note != nil }.count } }; return n }
    private func stat(_ a: String, _ b: String) -> some View { HStack { Text(a).foregroundStyle(Color.soft); Spacer(); Text(b).monospacedDigit().foregroundStyle(Color.ink) }.font(.label(12.5)) }
    private func group(_ name: String, _ list: [Opus.Issue]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(name).font(.label(11.5)).foregroundStyle(Color.soft)
            ForEach(list) { i in
                Button { if !i.source.isEmpty { desk.editing = i.source; desk.side = .sources } else if !i.leaf.isEmpty { desk.go(i.leaf); desk.mode = .write } else { desk.side = .sheet } } label: {
                    HStack(alignment: .top, spacing: 9) { Circle().fill(i.grave ? Color.flame : Color.faint).frame(width: 6, height: 6).padding(.top, 6); Text(i.text).font(.label(12.5)).foregroundStyle(Color.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0); Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.faint).padding(.top, 4) }.padding(10).background(Color.raised.opacity(0.55), in: .rect(cornerRadius: 11, style: .continuous)).contentShape(.rect)
                }.buttonStyle(.row)
            }
        }
    }
}
