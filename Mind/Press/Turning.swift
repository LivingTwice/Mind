import SwiftUI
import NaturalLanguage

/// Une note devient un livre, un mémoire, une thèse… et le redevient note si l'on change d'avis.
extension Model {
    /// Donne une forme à une ou plusieurs cartes. Une note seule se transforme sur place ; plusieurs font les chapitres d'un même ouvrage.
    func become(_ ids: [String], _ form: Form) {
        guard let id = ids.first else { return }
        if ids.count > 1 || ![.note, .manuscript].contains(store[id]?.kind) { gather(ids, form); return }
        if opened == id { closeThen { self.turn(id, form) } } else { turn(id, form) }
    }
    private func turn(_ id: String, _ form: Form) {
        // Ce qui est en train d'être tapé se range d'abord.
        NotificationCenter.default.post(name: .parting, object: nil); store.flush()
        guard let was = store[id] else { return }; let body = store.body(id)
        if was.kind == .manuscript {
            if let d = Desk.current, focus == id, d.id == id { d.become(form); return }
            guard var b = body.book, b.form != form else { return }; b.become(form); store.setBody(id, { var x = body; x.book = b; return x }()); store.update(id) { $0.facts["Forme"] = form.label }
            say("« \(was.name.clipped(40)) » est maintenant \(form.one).", id, revert: { [weak self] in self?.reset(was, body) }); return
        }
        let (name, book) = Manuscript.made(form, title: was.title, text: was.text, language: Self.tongue(was.text), memory: body.book)
        var c = was; c.kind = .manuscript; c.title = name; c.named = !name.isEmpty; c.text = book.blurb; c.author = was.author.clean.isEmpty ? profile.name : was.author; c.phase = .ready; c.touched = Date()
        c.facts["Forme"] = form.label; c.facts["Mots"] = book.words.formatted(.number.locale(Locale(identifier: "fr_FR")))
        var x = body; x.book = book; store.save(c); store.setBody(id, x); store.flush()
        withAnimation(.glide) { panel = nil; opened = nil; selection = []; focus = id }; refresh()
        say("« \((name.isEmpty ? was.name : name).clipped(40)) » est devenu\(form == .thesis ? "e" : "") \(form.one).", revert: { [weak self] in self?.reset(was, body) })
    }
    /// L'ouvrage redevient une note, tout son texte à la suite. Sa fiche, ses sources et sa mise en page l'attendent s'il change encore.
    func unmake(_ id: String) {
        if opened == id { closeThen { self.unmake(id) }; return }
        // L'atelier se range d'abord. La carte ne change de nature qu'une fois la scène vide.
        if focus == id { Desk.current?.part(); withAnimation(.glide) { focus = nil }; Task { try? await Task.sleep(for: .milliseconds(420)); self.unmake(id) }; return }
        if let d = Desk.current, d.id == id { d.part(); d.abandon() }
        store.flush(); let body = store.body(id); guard let was = store[id], was.kind == .manuscript, let b = body.book else { return }
        var c = was; let old = b.back(was.title); c.kind = .note; c.text = old.text; c.title = old.title; c.named = !old.title.isEmpty && was.named; c.touched = Date(); for k in ["Forme", "Mots", "Chapitres", "Année", "Éditeur"] { c.facts[k] = nil }
        // La couverture dessinée par Mind n'a plus d'objet. Une image choisie par la personne reste.
        if c.lists["drawn"]?.first == c.cover { c.cover = ""; c.cutout = ""; c.colors = []; c.lists["drawn"] = nil; c.lists["dressed"] = nil }
        var x = body; x.book = b.husk; store.save(c); store.setBody(id, x); store.flush(); refresh()
        say("« \(was.name.clipped(40)) » est redevenu une note.", id, revert: { [weak self] in self?.reset(was, body) })
    }
    private func reset(_ was: Card, _ body: Corpus) {
        if focus == was.id, was.kind != .manuscript { Desk.current?.abandon(); withAnimation(.glide) { focus = nil }; Task { try? await Task.sleep(for: .milliseconds(420)); self.reset(was, body) }; return }
        if let d = Desk.current, d.id == was.id { d.abandon() }
        withAnimation(.glide) { store.save(was) }; store.setBody(was.id, body); store.flush(); refresh()
    }
    /// La langue du texte, parmi celles que l'atelier sait composer.
    static func tongue(_ s: String) -> String {
        guard s.filter(\.isLetter).prefix(40).count == 40, let l = NLLanguageRecognizer.dominantLanguage(for: String(s.prefix(3000)))?.rawValue, ["fr", "en", "es", "de", "it", "pt"].contains(l) else { return "fr" }; return l
    }
}

/// Les formes que peut prendre une note.
struct FormPanel: View {
    var now: Form?, plural = false
    var back: (() -> Void)?
    let pick: (Form) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(now == nil ? plural ? "Réunir ces notes en…" : "Faire de cette note…" : "Changer de forme").font(.voice(17)).italic().foregroundStyle(Color.ink).padding(.horizontal, 10).padding(.top, 2).padding(.bottom, 6)
            ForEach(Form.allCases) { f in
                Button { if f != now { pick(f) } } label: {
                    HStack(spacing: 12) {
                        Image(systemName: f.symbol).font(.system(size: 15)).foregroundStyle(Color.flame).frame(width: 24)
                        VStack(alignment: .leading, spacing: 1) { Text(f.one.prefix(1).uppercased() + f.one.dropFirst()).font(.label(13, .semibold)).foregroundStyle(Color.ink); Text(f.why).font(.label(11.5)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true) }
                        Spacer(minLength: 0); if f == now { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.flame) }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7).contentShape(.rect)
                }
                .buttonStyle(.row).accessibilityLabel(f.label).accessibilityHint(f.why).accessibilityAddTraits(f == now ? .isSelected : [])
            }
            if let back { Rectangle().fill(Color.line).frame(height: 1).padding(.vertical, 5).padding(.horizontal, 10); Button(action: back) { HStack(spacing: 12) { Image(systemName: "note.text").font(.system(size: 14)).foregroundStyle(Color.soft).frame(width: 24); Text("Redevenir une note").font(.label(13, .medium)).foregroundStyle(Color.ink); Spacer() }.padding(.horizontal, 10).padding(.vertical, 8).contentShape(.rect) }.buttonStyle(.row) }
            else { Text("Rien ne se perd : on peut changer de forme, ou redevenir une note.").font(.label(11)).foregroundStyle(Color.faint).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 2) }
        }
        .padding(12).frame(width: 316)
    }
}

/// « En faire… » : le bouton qui ouvre ce choix, où qu'il soit posé.
struct TurnButton: View {
    enum Look { case dot, pill }
    let id: String; var look = Look.pill
    @Environment(Model.self) private var model
    @State private var open = false
    var body: some View {
        Group {
            switch look {
            case .pill: PillButton("En faire…", "wand.and.stars") { open = true }
            case .dot: Button { open = true } label: { HStack(spacing: 6) { Image(systemName: "text.book.closed").font(.system(size: 11.5, weight: .semibold)); Text("En faire…").font(.label(12, .semibold)) }.foregroundStyle(Color.ink).padding(.horizontal, 12).frame(height: 30).contentShape(.capsule) }.buttonStyle(.pill).glassEffect(.regular.interactive(), in: .capsule)
            }
        }
        .help("En faire un livre, un essai, un mémoire, une thèse…")
        .popover(isPresented: $open, arrowEdge: .bottom) { FormPanel { f in open = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { model.become([id], f) } } }
    }
}

/// Le même choix, dans la barre des menus.
struct TurnItem: View {
    let model: Model
    var body: some View {
        let id = model.focus ?? model.opened ?? (model.selection.count == 1 ? model.selection.first : nil), c = id.flatMap { model.store[$0] }, many = model.selection.count > 1 && model.opened == nil && model.focus == nil
        Menu(c?.kind == .manuscript ? "Changer de forme" : "En faire") {
            ForEach(Form.allCases) { f in Button(f.one.prefix(1).uppercased() + f.one.dropFirst()) { if many { model.become(Array(model.selection), f) } else if let id { model.become([id], f) } } }
            if let id, c?.kind == .manuscript { Divider(); Button("Redevenir une note") { model.unmake(id) } }
        }
        .disabled(!(many || c?.kind == .note || c?.kind == .manuscript))
    }
}
