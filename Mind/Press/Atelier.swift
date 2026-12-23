import SwiftUI

/// L'atelier du livre : le plan à gauche, la page au milieu, ce qui l'entoure à droite.
struct Atelier: View {
    let id: String
    @Environment(Model.self) private var model
    @State private var desk: Desk?
    var body: some View {
        ZStack {
            Color.canvas
            if let desk { AtelierRoom(desk: desk) }
        }
        .ignoresSafeArea()
        .onAppear { if desk == nil { desk = Desk(id, model) } }
        .onDisappear { desk?.leave() }
        .onReceive(NotificationCenter.default.publisher(for: .parting)) { _ in desk?.part() }
        .onChange(of: model.store[id]?.facts) { if let desk { Task { await desk.refresh() } } }
    }
}

private struct AtelierRoom: View {
    @Bindable var desk: Desk
    @Environment(Model.self) private var model
    var body: some View {
        GeometryReader { g in
            let slim = g.size.width < 1080
            HStack(spacing: 0) {
                if desk.plan { PlanColumn(desk: desk).frame(width: 262).transition(.move(edge: .leading).combined(with: .opacity)) }
                ZStack {
                    switch desk.mode {
                    case .write: ChapterPage(desk: desk, bar: slim && desk.side != nil).transition(.opacity)
                    case .browse: BrowsePage(desk: desk).transition(.opacity)
                    case .face: FacePage(desk: desk).transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(desk.mode == .write ? Color.paper : Color.canvas).clipShape(.rect(cornerRadius: desk.plan || desk.side != nil ? 18 : 0, style: .continuous)).shadow(color: .black.opacity(desk.mode == .write && (desk.plan || desk.side != nil) ? 0.07 : 0), radius: 14, y: 3)
                .padding(.vertical, desk.plan || desk.side != nil ? 10 : 0).padding(.leading, desk.plan || desk.side == nil ? 0 : 10).padding(.trailing, desk.side != nil || !desk.plan ? 0 : 10)
                if desk.side != nil || desk.mode == .face { SideColumn(desk: desk).frame(width: 306).transition(.move(edge: .trailing).combined(with: .opacity)) }
            }
            .overlay(alignment: .top) { bar.padding(.top, 20) }
        }
        .animation(.glide, value: desk.plan).animation(.glide, value: desk.side).animation(.glide, value: desk.mode)
        .background { keys }
    }
    private var bar: some View {
        HStack(alignment: .top, spacing: 8) {
            GlassDot("arrow.down.right.and.arrow.up.left", "Ranger  esc", size: 32) { model.focus = nil }
            GlassDot("sidebar.left", desk.plan ? "Cacher le plan" : "Montrer le plan", size: 32) { desk.plan.toggle() }
            Spacer()
            HStack(spacing: 2) {
                ForEach([Desk.Mode.write, .browse, .face], id: \.self) { m in
                    Button { desk.mode = m } label: { Text(m.rawValue).font(.label(12.5, desk.mode == m ? .semibold : .medium)).foregroundStyle(desk.mode == m ? Color.ink : Color.soft).padding(.horizontal, 13).frame(height: 26).background(desk.mode == m ? Color.raised.opacity(0.95) : .clear, in: .capsule).contentShape(.capsule) }.buttonStyle(.pill).accessibilityAddTraits(desk.mode == m ? .isSelected : [])
                }
            }
            .padding(3).glassEffect(.regular, in: .capsule)
            Spacer()
            GlassDot("square.and.arrow.up", "Exporter \(desk.form.the)  ⇧⌘E", size: 32) { export() }
            HStack(spacing: 2) {
                ForEach(Desk.Side.allCases, id: \.self) { s in
                    Button { desk.side = desk.side == s ? nil : s; if s == .shape, desk.side == s { desk.mode = .browse } } label: { Image(systemName: s.symbol).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(desk.side == s ? Color.flame : Color.ink).frame(width: 30, height: 26).contentShape(.capsule).overlay(alignment: .topTrailing) { if s == .check, desk.issues.contains(where: \.grave) { Circle().fill(Color.flame).frame(width: 5, height: 5).offset(x: -5, y: 4) } } }.buttonStyle(.pill).help(s.rawValue).accessibilityLabel(s.rawValue)
                }
            }
            .padding(3).glassEffect(.regular, in: .capsule)
        }
        .padding(.leading, 92).padding(.trailing, 20)
    }
    private func export() { desk.part(); model.panel = .export([desk.id]) }
    /// Les raccourcis de l'atelier.
    private var keys: some View {
        Group {
            Button("") { desk.add(.chapter) }.keyboardShortcut(.return, modifiers: [.command, .shift])
            Button("") { desk.step(1) }.keyboardShortcut(.downArrow, modifiers: [.command, .control]); Button("") { desk.step(-1) }.keyboardShortcut(.upArrow, modifiers: [.command, .control])
            Button("") { export() }.keyboardShortcut("e", modifiers: [.command, .shift]); Button("") { desk.mode = desk.mode == .browse ? .write : .browse }.keyboardShortcut("p", modifiers: [.command, .shift])
            Button("") { desk.plan.toggle() }.keyboardShortcut("s", modifiers: [.command, .control])
        }
        .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
    }
}

// MARK: Le plan

private struct PlanColumn: View {
    @Bindable var desk: Desk
    @State private var held: (id: String, by: CGFloat, from: Int)?
    @State private var drawer = false
    @State private var turning = false
    private let row: CGFloat = 36
    var body: some View {
        let list = desk.book.live, gone = desk.book.leaves.filter { $0.gone != nil }
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Button { turning = true } label: { HStack(spacing: 5) { Image(systemName: desk.form.symbol).font(.system(size: 10.5, weight: .semibold)); Text(desk.form.label); Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)) }.font(.label(12, .semibold)).foregroundStyle(Color.flame).contentShape(.rect) }
                    .buttonStyle(.word).padding(.bottom, 5).help("Changer de forme").accessibilityLabel("Forme : \(desk.form.label)")
                    .popover(isPresented: $turning, arrowEdge: .bottom) { FormPanel(now: desk.form, back: { turning = false; let id = desk.id; DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { desk.model.unmake(id) } }) { f in turning = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { desk.become(f) } } }
                TextField("Titre \(desk.form.of)", text: $desk.title, axis: .vertical).font(.voice(21, .medium)).lineLimit(3)
                TextField("Par qui ?", text: $desk.author).font(.voice(14)).italic().foregroundStyle(Color.soft)
            }
            .textFieldStyle(.plain).foregroundStyle(Color.ink).padding(.horizontal, 20).padding(.top, 70).padding(.bottom, 14)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, l in
                        line(l, i, list).frame(height: row).offset(y: held?.id == l.id ? (held!.by - CGFloat(i - held!.from) * row) : 0).zIndex(held?.id == l.id ? 2 : 0)
                            .gesture(DragGesture(minimumDistance: 6, coordinateSpace: .global).onChanged { v in drag(l, i, v.translation.height) }.onEnded { _ in withAnimation(.settle) { held = nil } })
                    }
                    if !gone.isEmpty {
                        Button { withAnimation(.settle) { drawer.toggle() } } label: { HStack(spacing: 7) { Image(systemName: "archivebox").font(.system(size: 11)); Text("Au tiroir (\(gone.count))"); Spacer(); Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(drawer ? 90 : 0)) }.font(.label(12)).foregroundStyle(Color.soft).padding(.horizontal, 12).frame(height: 30).contentShape(.rect) }.buttonStyle(.row).padding(.top, 10)
                        if drawer { ForEach(gone) { l in HStack(spacing: 6) { Text(l.title.clean.isEmpty ? l.text.stripped.clipped(30).isEmpty ? l.role.label : l.text.stripped.clipped(30) : l.title).lineLimit(1); Spacer(); Button { desk.restore(l.id) } label: { Image(systemName: "arrow.uturn.backward") }.help("Remettre à sa place"); Button { desk.burn(l.id) } label: { Image(systemName: "xmark") }.help("Effacer pour de bon") }.buttonStyle(.icon).font(.label(12)).foregroundStyle(Color.soft).padding(.horizontal, 12).frame(height: 28) } }
                    }
                }
                .padding(.horizontal, 10).padding(.bottom, 12)
            }
            .scrollIndicators(.never)
            foot
        }
    }
    private func drag(_ l: Manuscript.Leaf, _ i: Int, _ y: CGFloat) {
        if held?.id != l.id { held = (l.id, 0, i) }; held!.by = y
        let list = desk.book.live, to = min(max(0, held!.from + Int((y / row).rounded())), list.count - 1); if to != i { desk.shift(l.id, to - i > 0 ? 1 : -1) }
    }
    private func line(_ l: Manuscript.Leaf, _ i: Int, _ list: [Manuscript.Leaf]) -> some View {
        let on = desk.book.here == l.id && desk.mode != .face, part = l.role == .part, inside = l.role.body && !part && list[..<i].contains { $0.role == .part }, n = desk.counts[l.id] ?? 0
        return Button { desk.go(l.id) } label: {
            HStack(spacing: 9) {
                Group { if l.role == .chapter { Text("\(desk.book.number(l.id) ?? 0)").font(.voice(13)).monospacedDigit() } else if l.role == .appendix { Text(desk.book.letter(l.id) ?? "A").font(.voice(13)) } else { Image(systemName: l.role.symbol).font(.system(size: 11)) } }.foregroundStyle(on ? Color.flame : Color.faint).frame(width: 20)
                Text(desk.book.name(l)).font(part ? .label(12.5, .semibold) : .label(13, on ? .semibold : .medium)).foregroundStyle(on ? Color.ink : part ? Color.ink : Color.soft).lineLimit(1)
                Spacer(minLength: 4)
                if l.done { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.flame) } else if n > 0 { Text(n < 1000 ? "\(n)" : (Double(n) / 1000).formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "fr_FR"))) + "k").font(.label(11)).foregroundStyle(Color.faint).monospacedDigit() }
            }
            .padding(.leading, inside ? 18 : 6).padding(.trailing, 10).frame(maxWidth: .infinity).frame(height: 33)
            .background(on ? Color.raised : held?.id == l.id ? Color.raised.opacity(0.9) : .clear, in: .rect(cornerRadius: 10, style: .continuous)).shadow(color: .black.opacity(held?.id == l.id ? 0.14 : 0), radius: 8, y: 3).contentShape(.rect)
        }
        .buttonStyle(.row).accessibilityLabel(desk.book.name(l))
        .contextMenu {
            Button(l.done ? "Reprendre l’écriture" : "Marquer comme terminé") { desk.alter(l.id) { $0.done.toggle() } }
            Divider()
            Button("Monter") { desk.shift(l.id, -1) }; Button("Descendre") { desk.shift(l.id, 1) }
            Menu("En faire") {
                ForEach([Manuscript.Leaf.Role.chapter, .part, .interlude], id: \.self) { r in Button(desk.form.name(r)) { recast(l, r) } }; Divider()
                ForEach((desk.form.before + desk.form.after).filter { r in r != l.role && (r.many || !list.contains { $0.role == r }) }, id: \.self) { r in Button(desk.form.name(r)) { recast(l, r) } }
            }
            if l.role.body, i > 0, list[i - 1].role.body { Button("Rattacher au précédent") { desk.merge(l.id) } }
            Divider()
            Button("Retirer \(desk.form.of)", role: .destructive) { desk.remove(l.id) }
        }
    }
    /// Un morceau change de rôle, et va donc à la place de ce rôle.
    private func recast(_ l: Manuscript.Leaf, _ r: Manuscript.Leaf.Role) { desk.alter(l.id) { $0.role = r }; var b = desk.book; b.settle(only: l.id); withAnimation(.settle) { desk.book = b } }
    private var foot: some View {
        HStack(spacing: 10) {
            Menu {
                Button("\(desk.form.unit())  ⇧⌘↩") { desk.add(.chapter) }; Button("Partie") { desk.add(.part) }; Button(desk.form.name(.interlude)) { desk.add(.interlude) }
                Divider()
                Section("Avant") { ForEach(desk.form.before, id: \.self) { r in Button(r.label) { desk.add(r) } } }
                Section("Après") { ForEach(desk.form.after, id: \.self) { r in Button(r.label) { desk.add(r) } } }
                Divider()
                Button("Importer un texte…") { desk.importText() }
            } label: { HStack(spacing: 6) { Image(systemName: "plus").font(.system(size: 11, weight: .bold)); Text("Ajouter") }.font(.label(12.5, .semibold)).foregroundStyle(Color.flame).contentShape(.rect) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("Ajouter \(desk.form.to)")
            Spacer()
            Button { desk.side = desk.side == .path ? nil : .path } label: {
                HStack(spacing: 7) {
                    if desk.book.goal > 0 { ZStack { Circle().stroke(Color.line, lineWidth: 2.5); Circle().trim(from: 0, to: min(1, Double(desk.words) / Double(desk.book.goal))).stroke(Color.flame, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90)) }.frame(width: 14, height: 14) }
                    Text("\(desk.words.formatted(.number.locale(Locale(identifier: "fr_FR")))) mots").font(.label(12)).foregroundStyle(Color.soft).monospacedDigit().contentTransition(.numericText())
                }.contentShape(.rect)
            }.buttonStyle(.word).help("Le chemin parcouru")
        }
        .padding(.horizontal, 20).frame(height: 50)
    }
}

// MARK: Écrire un chapitre

private struct ChapterPage: View {
    @Bindable var desk: Desk
    var bar = false
    @Environment(Model.self) private var model
    @Environment(\.noteFace) private var face
    @State private var habit = Habit()
    @State private var high: CGFloat = 60
    @State private var fitting = false
    @State private var telling = false
    @FocusState private var naming: Bool
    var body: some View {
        let l = desk.leaf, writer = desk.writer, size = 19 + habit.scale, wide = 640 * habit.span, top: CGFloat = l.role.titled ? 118 + high + 26 : 170
        ZStack(alignment: .topLeading) {
            PadView(writer: writer, text: desk.text(l), code: false, face: face, size: size, column: wide, top: top, focus: !l.role.titled || !l.text.isEmpty, ink: NSColor(Color.ink), cut: cut, manner: manner).id("\(l.id)\(ObjectIdentifier(writer).hashValue)")
            VStack(alignment: .leading, spacing: 8) {
                Text(l.role == .chapter ? "\(desk.form.unit()) \(desk.book.number(l.id) ?? 1)" : l.role == .appendix ? "Annexe \(desk.book.letter(l.id) ?? "A")" : l.role == .part ? Manuscript.ordinal(desk.book.part(l.id) ?? 1) + " partie" : l.role.label).font(.label(12, .semibold)).foregroundStyle(Color.flame)
                if l.role.titled {
                    TextField(l.role.many ? "Un titre, si tu veux" : l.role.label, text: Binding(get: { l.title }, set: { v in let s = v.replacingOccurrences(of: "\n", with: ""); desk.alter(l.id) { $0.title = s }; if s != v { write() } }), axis: .vertical)
                        .textFieldStyle(.plain).font(.system(size: 34, weight: .semibold, design: face.design)).foregroundStyle(Color.ink).focused($naming).onSubmit { write() }
                }
            }
            .frame(width: wide - 10, alignment: .leading).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { high = $0 }
            .frame(maxWidth: .infinity).padding(.top, 104).offset(y: -writer.scroll)
            if desk.text(l).isEmpty { Text(l.role.prompt).font(.system(size: size, design: face.design)).italic().foregroundStyle(Color.faint).frame(width: wide - 10, alignment: .leading).frame(maxWidth: .infinity).padding(.top, top).offset(y: -writer.scroll).allowsHitTesting(false) }
            LinearGradient(colors: [Color.paper, Color.paper.opacity(0.92), Color.paper.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 66).allowsHitTesting(false)
            PromptMenu(writer: writer); GripBar(writer: writer)
            tools
            FindBar(writer: writer).padding(.top, 62)
        }
        .onAppear { wire() }.onChange(of: desk.book.here) { wire() }.onChange(of: ObjectIdentifier(desk.writer)) { wire() }
    }
    private var cut: Cut { var c = habit.cut; c.leading += 0.08; return c }
    private var manner: Manner { var m = habit.manner; m.french = desk.book.language.hasPrefix("fr"); return m }
    private func write() { naming = false; DispatchQueue.main.async { if let p = desk.writer.pad { p.window?.makeFirstResponder(p) } } }
    private func wire() {
        let w = desk.writer, leaf = desk.book.here, desk = desk
        w.connect(model); w.change = { desk.type($0, in: leaf) }
        w.follow = { to in if to.hasPrefix("card:") { let k = String(to.dropFirst(5)); if let c = model.store[k] ?? NoteLinks.find(k, model.store) { model.focus = nil; model.open(c.id) } } else if let u = URL(string: to) { NSWorkspace.shared.open(u) } }
        w.note = true; w.sources = { [weak desk] q in desk?.sources(matching: q) ?? [] }; w.targets = { [weak desk] q in desk?.targets(matching: q) ?? [] }
        DispatchQueue.main.async { w.pad?.label = { [weak desk] in desk?.label($0) }; w.pad?.style() }
        if desk.leaf.role.many, desk.leaf.title.isEmpty, desk.leaf.text.isEmpty { DispatchQueue.main.async { naming = true } }
    }
    private var tools: some View {
        VStack { Spacer()
            HStack(spacing: 2) {
                tool("bold", "Gras  ⌘B") { $0.apply(.wrap("**", "**")) }; tool("italic", "Italique  ⌘I") { $0.apply(.wrap("*", "*")) }
                tool("textformat.size", "Intertitre  ⌥⌘2") { $0.apply(.head(2)) }; tool("quote.opening", "Citation") { $0.apply(.format(.quote)) }
                if !desk.form.scholarly { Button { desk.writer.line("---\n") } label: { icon("asterisk") }.help("Changement de scène").accessibilityLabel("Changement de scène") }
                if desk.form != .poems { Button { start("[@") } label: { icon("quote.bubble") }.help("Citer une source  [@").accessibilityLabel("Citer une source") }
                if desk.form.scholarly { Button { start("[#") } label: { icon("arrow.turn.down.right") }.help("Renvoyer à une figure, un tableau, une section  [#").accessibilityLabel("Renvoi"); Button { desk.writer.pad.map { $0.window?.makeFirstResponder($0) }; desk.writer.table() } label: { icon("tablecells") }.help("Tableau. Une ligne « : Légende » dessous le nomme.").accessibilityLabel("Tableau") }
                Button { desk.writer.footnote() } label: { icon("textformat.superscript") }.help("Note de bas de page").accessibilityLabel("Note de bas de page")
                Button { desk.writer.pickImage() } label: { icon("photo") }.help("Image").accessibilityLabel("Image")
                Rectangle().fill(Color.line).frame(width: 1, height: 16).padding(.horizontal, 3)
                Button { fitting = true } label: { icon("textformat") }.help("Confort d’écriture").accessibilityLabel("Confort d’écriture").popover(isPresented: $fitting, arrowEdge: .bottom) { HabitPanel(habit: habit) }
                Button { desk.writer.hunt() } label: { icon("magnifyingglass") }.help("Chercher dans le chapitre  ⌘F").accessibilityLabel("Chercher dans le chapitre  ⌘F")
                Menu {
                    Button("Exposant") { desk.writer.pad.map { p in p.window?.makeFirstResponder(p); p.apply(.wrap("^", "^")) } }; Button("Indice") { desk.writer.pad.map { p in p.window?.makeFirstResponder(p); p.apply(.wrap("~", "~")) } }
                    if desk.form.scholarly { Button("Changement de scène") { desk.writer.line("---\n") } }
                    Divider()
                    Button("Couper \(desk.form.unit() == "Chapitre" ? "le chapitre" : desk.form.unit() == "Section" ? "la section" : "le poème") ici") { desk.split(at: desk.writer.pad?.selectedRange().location ?? 0) }
                    Button("Reprendre la typographie") { desk.polish() }
                    Button(Speaker.shared.on ? "Arrêter la voix" : "Écouter le chapitre") { desk.commit(); Speaker.shared.source = nil; Speaker.shared.text = desk.leaf.text.stripped; Speaker.shared.toggle() }
                    Divider()
                    Button(desk.leaf.done ? "Reprendre l’écriture" : "Marquer comme terminé") { desk.alter(desk.leaf.id) { $0.done.toggle() } }
                } label: { icon("ellipsis") }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Plus")
                Button { desk.commit(); telling = true } label: { Text("\((desk.counts[desk.leaf.id] ?? 0).formatted()) mots").font(.label(11.5)).foregroundStyle(Color.faint).monospacedDigit().padding(.horizontal, 9).frame(height: 30).contentShape(.capsule) }.help("Mots, signes, temps de lecture").popover(isPresented: $telling, arrowEdge: .bottom) { TellPanel(text: desk.leaf.text) }
            }
            .buttonStyle(.pill).padding(.horizontal, 7).padding(.vertical, 4).glassEffect(.regular, in: .capsule).frame(maxWidth: .infinity).padding(.bottom, 18)
        }
    }
    private func start(_ s: String) { if let p = desk.writer.pad { p.window?.makeFirstResponder(p); let at = p.selectedRange().location, ns = p.string as NSString; p.insertText((at > 0 && ![32, 10, 0xA0, 40].contains(ns.character(at: at - 1)) ? " " : "") + s, replacementRange: p.selectedRange()) } }
    private func icon(_ s: String) -> some View { Image(systemName: s).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink.opacity(0.75)).frame(width: 31, height: 30).contentShape(.circle) }
    private func tool(_ s: String, _ h: String, _ go: @escaping (NotePad) -> Void) -> some View { Button { if let p = desk.writer.pad { p.window?.makeFirstResponder(p); go(p) } } label: { icon(s) }.help(h).accessibilityLabel(h) }
}

// MARK: Feuilleter les vraies pages

/// Les pages telles qu'elles seront imprimées : même composition, mêmes coupures.
private struct BrowsePage: View {
    @Bindable var desk: Desk
    @State private var setter: Setter?
    @State private var way = 1.0
    @State private var busy = false
    @FocusState private var focused: Bool
    var body: some View {
        GeometryReader { g in
            let r = desk.proportion, h = min(g.size.height - 170, (g.size.width - 120) / (solo ? 1 : 2) / r), w = h * r, n = setter?.pages.count ?? 0, last = last
            ZStack {
                if let s = setter {
                    HStack(spacing: 0) {
                        if desk.spread == 0 { Color.clear.frame(width: w / 2, height: h); cover(w, h); Color.clear.frame(width: w / 2, height: h) }
                        else if solo { sheet(s, desk.spread, w, h, left: nil) }
                        else { sheet(s, 2 * (desk.spread - 1), w, h, left: true); sheet(s, 2 * (desk.spread - 1) + 1, w, h, left: false) }
                    }
                    .id(desk.spread).transition(.asymmetric(insertion: .offset(x: 26 * way).combined(with: .opacity), removal: .offset(x: -26 * way).combined(with: .opacity)))
                    HStack(spacing: 0) { Color.clear.contentShape(.rect).onTapGesture { turn(-1, last) }; Color.clear.contentShape(.rect).onTapGesture { turn(1, last) } }.frame(width: solo ? w : w * 2, height: h)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.top, 34).padding(.bottom, 30)
            .overlay(alignment: .bottom) { if n > 0 { foot(n, last).padding(.bottom, 18) } }
        }
        .focusable().focusEffectDisabled().focused($focused)
        .onKeyPress(.leftArrow) { turn(-1, last); return .handled }.onKeyPress(.rightArrow) { turn(1, last); return .handled }
        .onAppear { focused = true }
        .task(id: Key(book: desk.book, title: desk.title, author: desk.author)) { await compose() }
        .onChange(of: desk.book.here) { find() }
    }
    /// Un travail imprimé d'un seul côté se lit page à page. Un livre s'ouvre sur sa double page.
    private var solo: Bool { !desk.book.shape.duplex }
    private var last: Int { let n = setter?.pages.count ?? 0; return solo ? n : n / 2 + 1 }
    private var start: Int { desk.covered ? 0 : 1 }
    private struct Key: Equatable { var book: Manuscript, title: String, author: String; static func == (a: Key, b: Key) -> Bool { var x = a.book, y = b.book; x.here = ""; y.here = ""; x.log = [:]; y.log = [:]; return x == y && a.title == b.title && a.author == b.author } }
    private func compose() async {
        let first = setter == nil; if !first { try? await Task.sleep(for: .milliseconds(160)); if Task.isCancelled { return } }
        busy = true; let v = desk.volume(); let made = await Task.detached(priority: .userInitiated) { let s = Setter(v); s.compose(); return s }.value; busy = false
        guard !Task.isCancelled else { return }; setter = made; if first { find(animated: false) } else { desk.spread = max(start, min(desk.spread, last)) }
    }
    private func find(animated: Bool = true) { guard let s = setter, let p = s.pages.first(where: { $0.leaf == desk.book.here }) else { desk.spread = max(start, min(desk.spread, last)); return }; let to = solo ? p.number : p.number / 2 + 1; way = to >= desk.spread ? 1 : -1; if animated { withAnimation(.settle) { desk.spread = to } } else { desk.spread = to } }
    private func turn(_ by: Int, _ last: Int) { let to = min(max(start, desk.spread + by), last); guard to != desk.spread else { return }; way = Double(by.signum()); withAnimation(.settle) { desk.spread = to } }
    @ViewBuilder private func cover(_ w: CGFloat, _ h: CGFloat) -> some View { DeskCover(desk: desk, size: CGSize(width: w, height: h)).clipShape(.rect(cornerRadius: 3)).shadow(color: .black.opacity(0.25), radius: 20, y: 10) }
    /// Une page de papier. Le fond reste clair la nuit : c'est du papier.
    @ViewBuilder private func sheet(_ s: Setter, _ number: Int, _ w: CGFloat, _ h: CGFloat, left: Bool?) -> some View {
        if number < 1 || number > s.pages.count { Color.clear.frame(width: w, height: h) } else {
            let p = s.pages[number - 1]
            Canvas(opaque: true) { c, z in
                c.fill(Path(CGRect(origin: .zero, size: z)), with: .color(Color(hex: "#FFFEFA")))
                c.withCGContext { g in g.translateBy(x: 0, y: z.height); g.scaleBy(x: z.width / s.w, y: -z.height / s.h); s.draw(p, g) }
            }
            .frame(width: w, height: h)
            .overlay { if let left { LinearGradient(stops: [.init(color: .black.opacity(0.13), location: 0), .init(color: .black.opacity(0.03), location: 0.05), .init(color: .clear, location: 0.12)], startPoint: left ? .trailing : .leading, endPoint: left ? .leading : .trailing) } }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: left == false ? 0 : 3, bottomLeadingRadius: left == false ? 0 : 3, bottomTrailingRadius: left == true ? 0 : 3, topTrailingRadius: left == true ? 0 : 3)).shadow(color: .black.opacity(0.16), radius: 16, x: left == nil ? 0 : left == true ? -4 : 4, y: 9)
            .accessibilityLabel("Page \(number)")
        }
    }
    private func foot(_ n: Int, _ last: Int) -> some View {
        let a = 2 * (desk.spread - 1), b = a + 1
        return HStack(spacing: 12) {
            Button { turn(-1, last) } label: { Image(systemName: "chevron.left").frame(width: 28, height: 28).contentShape(.circle) }.disabled(desk.spread <= start).help("Page précédente  ←")
            Slider(value: Binding(get: { Double(desk.spread) }, set: { let to = Int($0.rounded()); if to != desk.spread { way = to > desk.spread ? 1 : -1; desk.spread = to } }), in: Double(start)...Double(max(start + 1, last))).controlSize(.mini).tint(Color.flame).frame(width: 210).accessibilityLabel("Feuilleter")
            Button { turn(1, last) } label: { Image(systemName: "chevron.right").frame(width: 28, height: 28).contentShape(.circle) }.disabled(desk.spread == last).help("Page suivante  →")
            Text(desk.spread == 0 ? "Couverture" : solo ? "Page \(desk.spread) sur \(n)" : a < 1 ? "Page 1 sur \(n)" : b > n ? "Page \(a) sur \(n)" : "Pages \(a) et \(b) sur \(n)").monospacedDigit().frame(width: 138, alignment: .leading)
        }
        .buttonStyle(.pill).font(.label(12)).foregroundStyle(Color.ink).padding(.leading, 6).padding(.trailing, 12).padding(.vertical, 4).glassEffect(.regular, in: .capsule)
    }
}

/// La couverture telle qu'elle sortira.
struct DeskCover: View {
    let desk: Desk, size: CGSize
    var body: some View {
        if let f = desk.book.face { BookFace(title: desk.title, subtitle: desk.book.subtitle, author: desk.author, publisher: desk.book.publisher, face: f, size: size, image: f.image.isEmpty ? nil : ImageShelf.shared.image(desk.model.store.file(f.image))) }
        else if var c = desk.model.store[desk.id] { let _ = { c.title = desk.title; c.author = desk.author }(); Face(card: c, size: size) }
    }
}
/// L'image d'une couverture ne se relit pas du disque à chaque trait.
@MainActor private final class ImageShelf { static let shared = ImageShelf(); private var last: (URL, NSImage?)?; func image(_ u: URL) -> NSImage? { if let l = last, l.0 == u { return l.1 }; let i = NSImage(contentsOf: u); last = (u, i); return i } }

// MARK: La couverture

private struct FacePage: View {
    @Bindable var desk: Desk
    var body: some View {
        GeometryReader { g in
            let h = min(g.size.height - 170, (g.size.width - 90) / desk.proportion), w = h * desk.proportion
            DeskCover(desk: desk, size: CGSize(width: w, height: h)).clipShape(.rect(cornerRadius: 4, style: .continuous)).shadow(color: .black.opacity(0.28), radius: 30, y: 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.top, 34)
        }
        .onAppear { if desk.book.face == nil, desk.model.store[desk.id]?.dressed == nil { var f = Manuscript.Face(); let s = Int(desk.id.stableHash % 997); f.palette = s % Tint.house.count; f.layout = s % BookFace.layouts.count; f.motif = s % Motif.allCases.count; f.seed = s; desk.book.face = f } }
    }
}

// MARK: À droite

private struct SideColumn: View {
    @Bindable var desk: Desk
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(desk.mode == .face ? "Couverture" : desk.side?.rawValue ?? "").font(.voice(20)).italic().foregroundStyle(Color.ink).padding(.horizontal, 20).padding(.top, 70).padding(.bottom, 12)
            ScrollView {
                Group {
                    if desk.mode == .face { FaceSide(desk: desk) } else {
                        switch desk.side { case .notes: NotesSide(desk: desk).id(desk.book.here); case .sources: SourcesSide(desk: desk); case .sheet: SheetSide(desk: desk); case .shape: ShapeSide(desk: desk); case .check: CheckSide(desk: desk); case .path: PathSide(desk: desk); case nil: EmptyView() }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.bottom, 30)
            }
            .scrollIndicators(.never)
        }
    }
}
/// Le carnet du chapitre, et la mémoire de Mind à portée de main.
private struct NotesSide: View {
    @Bindable var desk: Desk
    @Environment(Model.self) private var model
    @State private var term = ""
    @State private var found: [Card] = []
    var body: some View {
        let l = desk.leaf
        VStack(alignment: .leading, spacing: 20) {
            DeskField("Pour cette page, jamais imprimé", Binding(get: { l.notes }, set: { v in desk.alter(l.id) { $0.notes = v } }), hint: desk.form.scholarly ? "Pistes, lectures à faire, à vérifier…" : "Idées, personnages, à vérifier…", tall: true)
            VStack(alignment: .leading, spacing: 9) {
                Text("Depuis Mind").font(.label(11.5)).foregroundStyle(Color.soft)
                HStack(spacing: 7) { Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.faint); TextField("Une citation, une note, une image…", text: $term).textFieldStyle(.plain).font(.label(13)) }.padding(.horizontal, 11).padding(.vertical, 8).background(Color.raised.opacity(0.75), in: .rect(cornerRadius: 10, style: .continuous))
                ForEach(found) { c in
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: c.kind.symbol).font(.system(size: 11)).foregroundStyle(Color.flame).frame(width: 16).padding(.top, 2)
                        VStack(alignment: .leading, spacing: 2) { Text(c.kind.isWriting ? c.text.stripped.clipped(150) : c.name).font(c.kind.isWriting ? .voice(12.5) : .label(12.5)).foregroundStyle(Color.ink).lineLimit(4); if !c.author.isEmpty { Text(c.author).font(.label(11)).foregroundStyle(Color.soft).lineLimit(1) } }.frame(maxWidth: .infinity, alignment: .leading)
                        Button { insert(c) } label: { Image(systemName: "text.insert").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.soft).frame(width: 26, height: 24).contentShape(.rect) }.buttonStyle(.icon).help("Insérer dans le chapitre").accessibilityLabel("Insérer \(c.name)")
                    }
                    .padding(9).background(Color.raised.opacity(0.5), in: .rect(cornerRadius: 11, style: .continuous))
                }
                if found.isEmpty { Text(term.clean.isEmpty ? "Tes citations, passages et notes s’insèrent d’un clic." : "Rien de ce nom.").font(.label(11.5)).foregroundStyle(Color.faint) }
            }
        }
        .task(id: term) { try? await Task.sleep(for: .milliseconds(term.isEmpty ? 0 : 160)); guard !Task.isCancelled else { return }; look() }
    }
    private func look() {
        let usable = { (c: Card) in c.id != desk.id && c.kind != .manuscript && (c.kind.isWriting && !c.text.clean.isEmpty || c.kind.isPicture) }
        if term.clean.isEmpty { found = Array(model.store.alive.filter { [.quote, .highlight].contains($0.kind) && !$0.example && !$0.hidden }.sorted { $0.created > $1.created }.prefix(4)) }
        else { found = Array(model.store.search(Query(text: term), in: nil).filter(usable).prefix(12)) }
    }
    private func insert(_ c: Card) {
        guard desk.mode == .write, desk.writer.pad != nil else { desk.mode = .write; return }
        if c.kind.isPicture { let f = c.media.isEmpty ? c.cover : c.media; if let n = try? Store.keep(copy: model.store.file(f), in: model.store.db.media) { desk.writer.line("![](media:\(n))\n") }; return }
        if c.kind == .note || c.kind == .code { desk.writer.line(c.text + "\n"); return }
        // Dans un travail qui cite, le passage apporte sa source avec lui.
        if desk.form.scholarly || desk.form == .essay || !desk.book.sources.isEmpty {
            let origin = c.kind == .highlight ? c.links.compactMap { model.store[$0] }.first { ![.highlight, .quote, .note].contains($0.kind) } : nil, s = Source.from(origin ?? c)
            if !s[.title].isEmpty { let k = desk.keep(s), at = (c.facts["Page"] ?? "").clean; desk.writer.line("> " + c.text.clean.replacingOccurrences(of: "\n", with: "\n> ") + " [@\(k)\(at.isEmpty ? "" : ", p. " + at)]\n"); return }
        }
        // Sinon le passage se cite, et son auteur descend en note.
        let who = [c.author, c.kind == .highlight ? c.title : c.facts["Source"] ?? ""].filter { !$0.clean.isEmpty }.joined(separator: ", ")
        desk.writer.line("> " + c.text.clean.replacingOccurrences(of: "\n", with: "\n> ") + (who.isEmpty ? "" : "^[\(who.replacingOccurrences(of: "[\\[\\]]", with: "", options: .regularExpression)).]") + "\n")
    }
}

private struct SheetSide: View {
    @Bindable var desk: Desk
    var body: some View {
        let f = desk.form
        VStack(alignment: .leading, spacing: 13) {
            DeskField("Titre", $desk.title); DeskField("Sous-titre", $desk.book.subtitle, hint: f.scholarly ? "Facultatif" : "Roman, essai, recueil…"); DeskField(f == .paper ? "Auteurs" : "Auteur", $desk.author)
            ForEach(f.slots) { s in DeskField(s.name, Binding(get: { desk.book.sheet[s.id] ?? "" }, set: { v in desk.book.sheet[s.id] = v.isEmpty ? nil : v }), hint: s.hint, tall: s.tall) }
            if !f.scholarly {
                HStack(spacing: 10) { DeskField("Éditeur", $desk.book.publisher, hint: "Facultatif"); DeskField("Année", $desk.book.year, hint: "\(Calendar.current.component(.year, from: Date()))").frame(width: 78) }
                DeskField("ISBN", $desk.book.isbn, hint: "Facultatif")
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Langue").font(.label(11.5)).foregroundStyle(Color.soft)
                Picker("", selection: $desk.book.language) { ForEach([("fr", "Français"), ("en", "Anglais"), ("es", "Espagnol"), ("de", "Allemand"), ("it", "Italien"), ("pt", "Portugais")], id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden().accessibilityLabel("Langue")
                Text("Elle règle les césures, les guillemets, la voix et les mots de la bibliographie.").font(.label(11)).foregroundStyle(Color.faint).fixedSize(horizontal: false, vertical: true)
            }
            if !f.scholarly { DeskField("Droits", $desk.book.rights, hint: "Tous droits réservés."); DeskField("Quatrième de couverture", $desk.book.blurb, hint: "Ce que l’on lit avant d’ouvrir le livre.", tall: true) }
            else { Text("Tout cela compose la page de titre. Une ligne vide n’y paraît pas.").font(.label(11)).foregroundStyle(Color.faint).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

private struct ShapeSide: View {
    @Bindable var desk: Desk
    @State private var others = false
    var body: some View {
        let s = $desk.book.shape, h = desk.book.shape, own = desk.form.styles.compactMap { k in Manuscript.Shape.styles.first { $0.id == k } }, rest = Manuscript.Shape.styles.filter { !desk.form.styles.contains($0.id) }, scholarly = desk.form.scholarly
        VStack(alignment: .leading, spacing: 18) {
            VStack(spacing: 6) {
                ForEach(own, id: \.id) { style($0.id, $0.name, $0.why) }
                if !rest.isEmpty {
                    if others || rest.contains(where: { $0.id == h.style }) { ForEach(rest, id: \.id) { style($0.id, $0.name, $0.why) } }
                    else { Button { withAnimation(.settle) { others = true } } label: { Text("Autres styles").font(.label(12, .medium)).foregroundStyle(Color.soft).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 5).contentShape(.rect) }.buttonStyle(.word) }
                }
            }
            row("Format") { Picker("", selection: s.trim) { ForEach(Manuscript.Shape.trims, id: \.id) { t in Text("\(t.name), \((t.w / 10).formatted()) × \((t.h / 10).formatted()) cm").tag(t.id) } } }
            row("Caractère") { Picker("", selection: s.font) { ForEach(Manuscript.Shape.fonts, id: \.self) { Text($0).tag($0) } } }
            slider("Corps", h.size.formatted(.number.precision(.fractionLength(0...1))) + " pt", s.size, 9...14, 0.5)
            // L'usage compte en interlignes de traitement de texte : 1,5 y vaut une fois et demie l'interligne simple.
            slider("Interligne", scholarly ? (h.lead / 1.15).formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "fr_FR"))) + " dans Word" : h.lead.formatted(.number.precision(.fractionLength(2))), s.lead, scholarly ? 1.15...2.35 : 1.15...1.7, scholarly ? 0.0575 : 0.03)

            head("Marges")
            slider("Marges", h.margin == 0 ? "Calculées" : "\((h.margin / 10).formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "fr_FR")))) cm", Binding(get: { h.margin == 0 ? 10 : h.margin }, set: { v in desk.book.shape.margin = v <= 10 ? 0 : v }), 10...40, 1)
            if h.margin > 0 { slider("Reliure, en plus côté dos", "\((h.bind / 10).formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "fr_FR")))) cm", s.bind, 0...20, 1) }
            flip("Recto verso", s.duplex); if !h.flow { flip("\(desk.form.unit())s en page de droite", s.recto).disabled(!h.duplex) }

            head("Titres")
            flip("Numéroter les \(desk.form.unit().lowercased())s", s.numbered)
            row("Numéros des sections") { Picker("", selection: s.numbering) { Text("Aucun").tag(""); Text("1.1, 1.1.1").tag("decimal"); Text("I. A. 1. a)").tag("lettres") } }
            flip("Titres courants", s.heads); if !h.flow { flip("Seuils en chiffres romains", s.roman) }

            head("Tables")
            row("Table des matières") { Picker("", selection: s.toc) { Text("Aucune").tag(0); Text("Au début").tag(1); Text("À la fin").tag(2); Text("Sommaire au début, table à la fin").tag(3) } }
            if h.toc != 0 { row("Jusqu’aux") { Picker("", selection: s.depth) { Text("\(desk.form.unit())s").tag(1); Text("Sections, 1.1").tag(2); Text("Sous-sections, 1.1.1").tag(3); Text("Quatrième niveau").tag(4) } } }

            head("Notes, figures, tableaux")
            row("Notes") { Picker("", selection: s.notes) { Text("En bas de page").tag(0); Text("À la fin du chapitre").tag(1); Text("À la fin de l’ouvrage").tag(2) } }
            flip("Notes numérotées à la suite", s.running)
            row("Légendes") { Picker("", selection: s.captions) { Text("Sans numéro").tag(0); Text("Figure 1, 2, 3").tag(1); Text("Figure 1.1, par chapitre").tag(2) } }
            if h.captions > 0, !h.flow { flip("Table des figures", s.figures); flip("Liste des tableaux", s.tables) }

            head("Texte")
            if !scholarly || h.flow { flip("Sections à la suite, sans changer de page", s.flow) }
            if h.flow { flip("Sur deux colonnes", Binding(get: { h.columns > 1 }, set: { desk.book.shape.columns = $0 ? 2 : 1 })) }
            if !h.flow, !scholarly { flip("Lettrine", s.drop) }
            flip("Césures", s.hyphens); flip("Aligner à gauche seulement", s.ragged); flip("Paragraphes espacés, sans alinéa", s.airy)
            row("Entre deux scènes") { Picker("", selection: s.ornament) { ForEach(Manuscript.Shape.ornaments, id: \.self) { Text($0.isEmpty ? "Un blanc" : $0).tag($0) } } }
            Button { let f = desk.form; withAnimation(.settle) { desk.book.shape = .usual(f) } } label: { Text("Revenir à l’usage pour \(desk.form.one)").font(.label(12)).foregroundStyle(Color.soft).contentShape(.rect) }.buttonStyle(.word)
        }
    }
    private func style(_ id: String, _ name: String, _ why: String) -> some View {
        let on = desk.book.shape.style == id
        return Button { desk.book.shape.adopt(id) } label: {
            VStack(alignment: .leading, spacing: 2) { Text(name).font(.label(13, .semibold)).foregroundStyle(on ? Color.flame : Color.ink); Text(why).font(.label(11.5)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true) }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 9).background(Color.raised.opacity(on ? 1 : 0.55), in: .rect(cornerRadius: 11, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(on ? Color.flame : .clear, lineWidth: 1.5)).contentShape(.rect)
        }.buttonStyle(.own)
    }
    private func head(_ name: String) -> some View { Text(name).font(.voice(16)).italic().foregroundStyle(Color.ink).padding(.top, 6) }
    private func row<V: View>(_ name: String, @ViewBuilder _ v: () -> V) -> some View { VStack(alignment: .leading, spacing: 5) { Text(name).font(.label(11.5)).foregroundStyle(Color.soft); v().labelsHidden().accessibilityLabel(name) } }
    private func slider(_ name: String, _ said: String, _ v: Binding<Double>, _ r: ClosedRange<Double>, _ step: Double) -> some View { VStack(alignment: .leading, spacing: 4) { HStack { Text(name); Spacer(); Text(said).monospacedDigit() }.font(.label(11.5)).foregroundStyle(Color.soft); Slider(value: Binding(get: { v.wrappedValue }, set: { v.wrappedValue = ($0 / step).rounded() * step }), in: r).controlSize(.small).tint(Color.flame).accessibilityLabel(name) } }
    private func flip(_ name: String, _ v: Binding<Bool>) -> some View { Toggle(isOn: v) { Text(name).font(.label(12.5)).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading) }.toggleStyle(.switch).controlSize(.mini).tint(Color.flame) }
}

private struct FaceSide: View {
    @Bindable var desk: Desk
    @Environment(Model.self) private var model
    var body: some View {
        let f = desk.book.face ?? Manuscript.Face()
        VStack(alignment: .leading, spacing: 18) {
            group("Gabarit") { LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) { ForEach(BookFace.layouts.indices, id: \.self) { i in let w: CGFloat = 58, on = f.layout == i
                Button { set { $0.layout = i } } label: { var g = f; let _ = { g.layout = i }(); BookFace(title: desk.title, subtitle: "", author: desk.author, publisher: "", face: g, size: CGSize(width: w, height: w / desk.proportion), image: f.image.isEmpty ? nil : ImageShelf.shared.image(model.store.file(f.image))).clipShape(.rect(cornerRadius: 4)).overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(on ? Color.flame : Color.line, lineWidth: on ? 2 : 0.7)) }.buttonStyle(Pop()).help(BookFace.layouts[i]).accessibilityLabel(BookFace.layouts[i]) } } }
            group("Couleurs") { HStack(spacing: 8) { ForEach(Tint.house.indices, id: \.self) { i in Button { set { $0.palette = i } } label: { Circle().fill(AngularGradient(stops: Tint.house[i].enumerated().flatMap { j, h in [Gradient.Stop(color: Color(hex: h), location: Double(j) / 4), Gradient.Stop(color: Color(hex: h), location: Double(j + 1) / 4)] }, center: .center)).frame(width: 25, height: 25).overlay(Circle().strokeBorder(f.palette == i ? Color.flame : Color.line, lineWidth: f.palette == i ? 2.5 : 0.7)) }.buttonStyle(Pop()).accessibilityLabel("Palette \(i + 1)") } } }
            group("Caractère") { Picker("", selection: Binding(get: { f.type }, set: { v in set { $0.type = v } })) { ForEach(BookFace.types.indices, id: \.self) { Text(BookFace.types[$0].name).tag($0) } }.labelsHidden().accessibilityLabel("Caractère de la couverture") }
            group("Image") {
                VStack(alignment: .leading, spacing: 8) {
                    if f.image.isEmpty { HStack(spacing: 8) { PillButton("Autre motif", "circle.hexagongrid") { set { $0.motif = ($0.motif + 1) % Motif.allCases.count } }; PillButton("Redessiner", "arrow.triangle.2.circlepath") { set { $0.seed += 1 } } } }
                    PillButton(f.image.isEmpty ? "Une image à moi…" : "Changer l’image…", "photo.badge.plus") { pick() }
                    if !f.image.isEmpty { PillButton("Revenir au dessin", "paintbrush.pointed") { let old = f.image; set { $0.image = "" }; try? FileManager.default.removeItem(at: model.store.file(old)) } }
                }
            }
            Text("Le titre, l’auteur et l’éditeur viennent de la fiche. La couverture se pose toute seule sur la carte.").font(.label(11.5)).foregroundStyle(Color.faint).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func set(_ change: (inout Manuscript.Face) -> Void) { var f = desk.book.face ?? Manuscript.Face(); change(&f); withAnimation(.quick) { desk.book.face = f } }
    private func group<V: View>(_ name: String, @ViewBuilder _ v: () -> V) -> some View { VStack(alignment: .leading, spacing: 8) { Text(name).font(.label(11.5)).foregroundStyle(Color.soft); v() } }
    private func pick() { let p = NSOpenPanel(); p.allowedContentTypes = [.image]; p.prompt = "Choisir"; if p.runModal() == .OK, let u = p.url, let n = try? Store.keep(copy: u, in: model.store.db.media) { let old = desk.book.face?.image ?? ""; set { $0.image = n }; if !old.isEmpty { try? FileManager.default.removeItem(at: model.store.file(old)) } } }
}

/// Le chemin : où l'on en est, ce que l'on vise, et les jours où l'on a écrit.
private struct PathSide: View {
    @Bindable var desk: Desk
    var body: some View {
        let n = desk.words, goal = desk.book.goal, chapters = desk.book.live.filter { $0.role == .chapter }, done = chapters.filter(\.done).count, today = desk.book.today, streak = desk.book.streak()
        let days = (0..<14).reversed().map { Calendar.current.date(byAdding: .day, value: -$0, to: Date())! }, most = max(desk.book.daily, days.map { desk.book.log[Manuscript.day($0)] ?? 0 }.max() ?? 0, 1)
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 6) { Text(n.formatted(.number.locale(Locale(identifier: "fr_FR")))).font(.voice(38, .medium)).monospacedDigit(); Text(n > 1 ? "mots" : "mot").font(.voice(16)).italic().foregroundStyle(Color.soft) }
                if goal > 0 { ProgressView(value: min(1, Double(n) / Double(goal))).tint(Color.flame); Text("\(Int(min(100, Double(n) / Double(goal) * 100)).formatted()) % de \(goal.formatted(.number.locale(Locale(identifier: "fr_FR"))))").font(.label(11.5)).foregroundStyle(Color.soft) }
            }
            HStack(spacing: 10) { number("Viser en tout", $desk.book.goal, 5000); number("Viser par jour", $desk.book.daily, 100) }
            VStack(alignment: .leading, spacing: 9) {
                HStack { Text("Aujourd’hui"); Spacer(); Text("\(today.formatted()) mots" + (desk.book.daily > 0 ? " sur \(desk.book.daily.formatted())" : "")).monospacedDigit().foregroundStyle(desk.book.daily > 0 && today >= desk.book.daily ? Color.flame : Color.ink) }.font(.label(12.5))
                HStack(alignment: .bottom, spacing: 4) { ForEach(days, id: \.self) { d in let v = desk.book.log[Manuscript.day(d)] ?? 0; VStack(spacing: 5) { RoundedRectangle(cornerRadius: 3).fill(v == 0 ? Color.line : Calendar.current.isDateInToday(d) ? Color.flame : Color.flame.opacity(0.5)).frame(height: max(3, 64 * CGFloat(v) / CGFloat(most))); Text(d.formatted(.dateTime.day())).font(.label(9)).foregroundStyle(Color.faint) }.frame(maxWidth: .infinity).help("\(d.formatted(.dateTime.weekday(.wide).day().month(.wide))) : \(v) mots") } }.frame(height: 84, alignment: .bottom)
                if streak > 1 { Text("\(streak) jours d’affilée.").font(.label(11.5)).foregroundStyle(Color.soft) }
            }
            VStack(spacing: 9) {
                stat("\(desk.form.unit())s", "\(chapters.count)"); if done > 0 { stat("Terminés", "\(done)") }
                stat("Pages, environ", max(1, Int((Double(n) / perPage).rounded(.up))).formatted()); stat("Lecture", n < 230 ? "moins d’une minute" : n < 14000 ? "\(n / 230) min" : "\(n / 13800) h \(String(format: "%02d", n % 13800 / 230))")
                if goal > n, desk.book.daily > 0 { let d = Int((Double(goal - n) / Double(desk.book.daily)).rounded(.up)); stat("À ce rythme", "fini vers le " + (Calendar.current.date(byAdding: .day, value: d, to: Date()) ?? Date()).formatted(.dateTime.day().month(.wide).year())) }
            }
        }
        .foregroundStyle(Color.ink)
    }
    private var perPage: Double { let s = desk.book.shape, t = Manuscript.Shape.trims.first { $0.id == s.trim } ?? Manuscript.Shape.trims[1]; return max(80, t.w * t.h * 0.555 * 8.03 / (s.size * s.size * s.lead * 0.47 * 6.1)) }
    private func stat(_ a: String, _ b: String) -> some View { HStack { Text(a).foregroundStyle(Color.soft); Spacer(); Text(b).monospacedDigit().multilineTextAlignment(.trailing) }.font(.label(12.5)) }
    private func number(_ name: String, _ v: Binding<Int>, _ step: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(name).font(.label(11.5)).foregroundStyle(Color.soft)
            HStack(spacing: 2) { TextField("Rien", text: Binding(get: { v.wrappedValue == 0 ? "" : "\(v.wrappedValue)" }, set: { v.wrappedValue = min(9_999_999, Int($0.filter(\.isNumber)) ?? 0) })).textFieldStyle(.plain).font(.label(13)).monospacedDigit().accessibilityLabel(name); Stepper("", value: v, in: 0...9_999_999, step: step).labelsHidden().controlSize(.small) }.padding(.leading, 11).padding(.trailing, 5).padding(.vertical, 5).background(Color.raised.opacity(0.75), in: .rect(cornerRadius: 10, style: .continuous))
        }
    }
}
