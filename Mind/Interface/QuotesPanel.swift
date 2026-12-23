import SwiftUI

/// Chercher une citation : un auteur, un mot ou plusieurs, et tout ce qu'il a dit avec ces mots. Chaque phrase dit d'où elle vient.
struct QuotesPanel: View {
    @State var author = ""
    @Environment(Model.self) private var model
    /// L'auteur choisi, puis ce que l'on sait de lui. Il ne change qu'une fois choisi, pas à chaque lettre.
    @State private var chosen: Voice?
    @State private var known: Voice?
    @State private var words = ""
    @State private var names: [Voice] = []
    @State private var own: [Saying] = []
    @State private var all: [Saying] = []
    @State private var firm: [Found] = []
    @State private var shaky: [Found] = []
    /// Aucune phrase n'a ces mots exacts : ce sont les plus proches.
    @State private var near = false
    @State private var open = false
    @State private var busy = false
    /// Aucune source ne répond pour l'instant.
    @State private var away = false
    @State private var looking = false
    @FocusState private var focus: Field?
    private enum Field { case author, words }
    struct Found: Identifiable { var saying: Saying, marks: [Range<String.Index>]; var id: String { saying.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 26) {
                field("Un auteur", $author, .author).frame(width: 330)
                field("Un mot ou plusieurs", $words, .words)
            }
            .padding(.horizontal, 34).padding(.top, 32)
            ScrollView {
                if !settled || firm.isEmpty { hint.frame(maxWidth: .infinity).padding(.top, shaky.isEmpty || !settled ? 96 : 34).padding(.bottom, 10).padding(.horizontal, 40) }
                if settled {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if near, !firm.isEmpty { Text("Rien avec exactement \(ask.terms.count > 1 ? "ces mots" : "ce mot"). Les plus proches :").font(.voice(15)).italic().foregroundStyle(Color.soft).padding(.horizontal, 12).padding(.bottom, 6) }
                        ForEach(firm) { row($0) }
                        if !shaky.isEmpty {
                            Button { withAnimation(.settle) { open.toggle() } } label: {
                                HStack(spacing: 8) { Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).rotationEffect(.degrees(open || firm.isEmpty ? 90 : 0)); Text(shaky.count > 1 ? "\(shaky.count) phrases qu’on lui prête sans source sûre" : "Une phrase qu’on lui prête sans source sûre").font(.label(12.5, .medium)) }
                                    .foregroundStyle(Color.soft).padding(.horizontal, 12).padding(.vertical, 12).contentShape(.rect)
                            }.buttonStyle(.plain)
                            if open || firm.isEmpty { ForEach(shaky) { row($0) } }
                        }
                    }
                    .padding(.horizontal, 22).padding(.vertical, 14)
                }
            }
            .scrollIndicators(.never).padding(.top, 14)
            .mask(VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 14); Color.black })
            if settled, !all.isEmpty, let chosen {
                HStack(spacing: 10) {
                    let sure = firm.filter(\.saying.sure).count
                    Text(firm.isEmpty ? "" : (firm.count > 1 ? "\(firm.count) citations de \(chosen.name)" : "Une citation de \(chosen.name)") + (sure == 0 ? "" : sure == firm.count ? (sure > 1 ? ", toutes vérifiées" : ", vérifiée") : ", dont \(sure) vérifiée\(sure > 1 ? "s" : "")")).font(.label(12)).foregroundStyle(Color.soft).contentTransition(.numericText())
                    if looking { ProgressView().controlSize(.mini) }
                    Spacer(); Text(sources).font(.label(12)).foregroundStyle(Color.faint)
                }
                .padding(.horizontal, 34).padding(.vertical, 14)
            }
        }
        .foregroundStyle(Color.ink).frame(width: 820, height: 620)
        .onAppear { if author.isEmpty { focus = .author } else { chosen = Voice(name: author); focus = .words } }
        .task(id: author) { await suggest() }
        .task(id: chosen) { await load() }
        .task(id: [known?.id ?? known?.name ?? "", ask.key]) { await widen() }
        .onChange(of: words) { sift() }
    }
    private func row(_ f: Found) -> some View { SayingRow(saying: f.saying, marks: f.marks, kept: kept.contains(f.saying.key)) { keep(f.saying) } }
    private func field(_ ghost: String, _ value: Binding<String>, _ f: Field) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            TextField("", text: value, prompt: Text(ghost).font(.voice(26)).italic().foregroundStyle(Color.faint)).textFieldStyle(.plain).font(.voice(26)).italic().focused($focus, equals: f).accessibilityLabel(ghost)
                .onSubmit { if f == .author { choose(names.first ?? Voice(name: author.clean)) } }
            Rectangle().fill(focus == f ? Color.flame.opacity(0.7) : Color.line).frame(height: 1)
        }
    }
    @ViewBuilder private var hint: some View {
        if !model.curious { note("Active « Compléter en ligne » dans les réglages pour chercher des citations.") }
        else if !settled {
            VStack(spacing: 18) {
                note(names.isEmpty && author.clean.count > 1 ? "Entrée pour chercher ce nom." : author.clean.isEmpty ? "Choisis un auteur, puis un mot : amour, silence, mer…" : "Lequel ?")
                Flow { ForEach(author.clean.isEmpty ? familiar : names, id: \.self) { n in
                    Button { choose(n) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 7) { Text(n.name).font(.label(13, .medium)); if !n.about.isEmpty { Text(n.about.clipped(44)).font(.label(11.5)).foregroundStyle(Color.soft) } }
                            .padding(.horizontal, 14).padding(.vertical, 8).background(Color.wash.opacity(0.85), in: .capsule).contentShape(.capsule)
                    }.buttonStyle(.pill)
                } }.frame(maxWidth: 640)
            }
        }
        else if busy { note(away ? "Les sources ne répondent pas encore. Je réessaie tout seul…" : "Je parcours ses pages…") }
        else if away { VStack(spacing: 16) { note("Aucune source ne répond. Vérifie ta connexion."); PillButton("Réessayer", "arrow.clockwise") { Task { await load() } } } }
        else if looking { note("Je cherche plus loin…") }
        else if all.isEmpty { note("Aucune source ne cite \(chosen?.name ?? author).") }
        else { note(ask.isEmpty ? "Aucune phrase de source sûre." : "Rien de sûr de \(chosen?.name ?? author) avec \(ask.terms.count > 1 ? "ces mots" : "ce mot"). Essaie un synonyme\(ask.terms.count > 1 ? ", ou un mot de moins" : "").") }
    }
    private func note(_ t: String) -> some View { Text(t).font(.voice(17)).italic().foregroundStyle(Color.soft).multilineTextAlignment(.center) }

    private var settled: Bool { chosen.map { author.folded == $0.name.folded } ?? false }
    private var ask: Wording.Ask { Wording.Ask(words) }
    private var sources: String { ["Wikiquote", "Wikisource", "Babelio"].filter { s in all.contains { $0.sources.contains(s) } }.joined(separator: ", ") }
    private var kept: Set<String> { Set(model.store.alive.filter { $0.kind == .quote }.map { Saying(text: $0.text, author: "").key }) }
    /// Les auteurs déjà présents dans la bibliothèque, les plus fréquents d'abord.
    private var familiar: [Voice] {
        let all = model.store.alive.filter { [.book, .quote, .highlight].contains($0.kind) && !$0.example }.flatMap { $0.author.components(separatedBy: CharacterSet(charactersIn: ",&")) }.map(\.clean).filter { $0.count > 3 }
        return Dictionary(grouping: all, by: \.folded).values.sorted { ($0.count, $1[0]) > ($1.count, $0[0]) }.prefix(8).map { Voice(name: $0[0]) }
    }

    private func choose(_ v: Voice) { guard !v.name.isEmpty else { return }; author = v.name; chosen = v; names = []; focus = .words }
    private func suggest() async {
        let t = author.clean
        guard t.count > 2, !settled, model.curious else { names = []; return }
        // Une question par pause, pas une par lettre.
        try? await Task.sleep(for: .milliseconds(420)); guard !Task.isCancelled else { return }
        let found = await Quotes.people(t); guard !Task.isCancelled else { return }
        withAnimation(.settle) { names = found }
    }
    private func load() async {
        known = nil; own = []; all = []; open = false; away = false; busy = false; sift()
        guard let chosen, model.curious else { return }
        busy = true
        let v = await Quotes.know(chosen); guard !Task.isCancelled else { return }
        known = v
        for turn in 0..<4 {
            let found = await Quotes.known(v); guard !Task.isCancelled else { return }
            if let found { own = found; let sum = await Quotes.blend(all + found); guard !Task.isCancelled else { return }; withAnimation(.settle) { all = sum; away = false; busy = false; sift() }; if ask.isEmpty { await check(v) }; return }
            withAnimation(.settle) { away = true }
            try? await Task.sleep(for: .seconds(2 + Double(turn) * 3)); guard !Task.isCancelled else { return }
        }
        withAnimation(.settle) { busy = false }
    }
    /// Une fois les mots posés, chaque source est interrogée pour ces mots-là, et ses réponses s'ajoutent.
    private func widen() async {
        let want = ask
        guard let known, !want.isEmpty, model.curious else { looking = false; return }
        looking = true
        try? await Task.sleep(for: .milliseconds(700)); guard !Task.isCancelled else { return }
        for await found in Quotes.search(known, want) {
            let sum = await Quotes.blend(all + found); guard !Task.isCancelled else { return }
            withAnimation(.settle) { all = sum; sift() }
        }
        await check(known); guard !Task.isCancelled else { return }
        withAnimation(.settle) { looking = false }
    }
    /// Ce que des lecteurs ont recopié est recherché dans les œuvres, en commençant par ce qui est à l'écran.
    private func check(_ v: Voice) async {
        let proven = await Quotes.trace(v, (firm + shaky).map(\.saying)); guard !Task.isCancelled, !proven.isEmpty else { return }
        let sum = await Quotes.blend(all + proven); guard !Task.isCancelled else { return }
        withAnimation(.settle) { all = sum; sift() }
    }
    /// Le mot exact d'abord. Sans lui, les accents oubliés, puis les mots qui commencent ainsi.
    private func sift() {
        let want = ask
        var hits: [Found] = []; near = false
        if want.isEmpty { hits = all.map { Found(saying: $0, marks: []) } }
        else { for reach in Wording.Reach.allCases { hits = all.compactMap { s in s.hit(want, reach).map { Found(saying: $0.saying, marks: $0.marks) } }; near = reach == .start; if !hits.isEmpty { break } } }
        let order = hits.enumerated().sorted { a, b in
            let x = a.element.saying, y = b.element.saying
            return Self.rank(x) != Self.rank(y) ? Self.rank(x) < Self.rank(y) : min(x.times, 9) != min(y.times, 9) ? x.times > y.times : a.offset < b.offset
        }.map(\.element)
        firm = order.filter { $0.saying.proof >= .cited }; shaky = order.filter { $0.saying.proof < .cited }
    }
    /// Ce que l'on cite et qui est prouvé, ce que plusieurs lecteurs ont relevé, les phrases du texte, puis le reste.
    private static func rank(_ s: Saying) -> Int { s.sure && s.picked ? 0 : s.proof == .read ? 2 : s.times > 1 ? 1 : 3 }
    private func keep(_ s: Saying) {
        guard !kept.contains(s.key) else { return }
        var c = Card(.quote); c.text = s.text; c.author = s.author; if !s.place.isEmpty { c.facts["Source"] = s.place }
        // La page est gardée comme lien, pas comme origine : une citation n'est pas une page à relire.
        if !s.page.isEmpty { c.facts["lien"] = s.page }
        model.keeper.admit(c, model.space?.id)
    }
}

private struct SayingRow: View {
    let saying: Saying, marks: [Range<String.Index>], kept: Bool, keep: () -> Void
    @Environment(Model.self) private var model
    @State private var hover = false
    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text(lit).font(.voice(17.5)).lineSpacing(4).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).opacity(saying.proof < .cited ? 0.72 : 1)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if saying.sure { Image(systemName: "checkmark.seal.fill").font(.system(size: 11.5)).foregroundStyle(Color.flame).accessibilityLabel("Vérifiée") }
                    Text(under).font(.label(12)).foregroundStyle(saying.proof == .wrong ? Color.flame : Color.soft).lineLimit(2)
                }
                .help(saying.why)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 2) {
                if let url = URL(string: saying.page), !saying.page.isEmpty { Button { NSWorkspace.shared.open(url) } label: { Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.soft).frame(width: 32, height: 32) }.help("Voir la source").accessibilityLabel("Voir la source").opacity(hover ? 1 : 0) }
                Button { model.copy("« \(saying.text) »\n\([saying.author, saying.place].filter { !$0.isEmpty }.joined(separator: ", "))") } label: { Image(systemName: "doc.on.doc").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.soft).frame(width: 32, height: 32) }.help("Copier").opacity(hover ? 1 : 0)
                Button(action: keep) { Image(systemName: kept ? "checkmark" : "plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(kept || hover ? Color.flame : Color.soft).contentTransition(.symbolEffect(.replace)).frame(width: 32, height: 32) }.help(kept ? "Déjà dans ta mémoire" : "Garder cette citation").accessibilityLabel(kept ? "Déjà gardée" : "Garder")
            }
            .buttonStyle(.icon)
        }
        .padding(.horizontal, 12).padding(.vertical, 14).background(Color.wash.opacity(hover ? 0.5 : 0), in: .rect(cornerRadius: 14, style: .continuous))
        .onHover { h in withAnimation(.quick) { hover = h } }
    }
    /// L'œuvre, puis ce qui prouve la phrase quand ce n'est pas une référence.
    private var under: String {
        let proof = saying.proof == .read ? "dans le texte" : saying.sure ? "" : saying.proof == .cited ? saying.times > 1 ? "relevée \(saying.times) fois sur Babelio" : "relevée sur Babelio" : saying.why
        return [saying.place, saying.proof == .told ? "" : saying.note, proof].filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }
    /// Les mots cherchés ressortent dans la phrase.
    private var lit: AttributedString {
        var a = AttributedString(saying.text)
        for r in marks { if let lo = AttributedString.Index(r.lowerBound, within: a), let hi = AttributedString.Index(r.upperBound, within: a) { a[lo..<hi].foregroundColor = Color.flame } }
        return a
    }
}
