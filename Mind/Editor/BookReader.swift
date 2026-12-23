import SwiftUI
import WebKit
import Translation

/// Le livre, ouvert en grand. Une page ou deux selon la place, comme un vrai.
struct BookReader: View {
    let card: Card
    @Environment(Model.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.calm) private var calm
    @AppStorage("readerTone") private var tone = ReaderTone.paper
    @AppStorage("readerSize") private var size = 19.0
    @AppStorage("readerFace") private var face = NoteFace.serif
    @State private var folio: Folio?
    @State private var translating = false
    @State private var phrase = ""
    @State private var frame = Frame()
    @State private var shaping: Task<Void, Never>?
    private struct Frame: Equatable { var width: CGFloat = 0, height: CGFloat = 0, two = false }

    var body: some View {
        GeometryReader { g in
            // Le tiroir pousse les pages au lieu de les couvrir.
            let lead: CGFloat = folio?.drawer == nil ? 0 : 346, room = CGSize(width: g.size.width - lead, height: g.size.height), column = min(660, size * 31), two = room.width - 150 > size * 21 * 2 + 184
            let w = min(room.width - 120, two ? column * 2 + 184 : column + 64), h = room.height - 132
            ZStack(alignment: .topLeading) {
                if let f = folio {
                    if f.failed { Lost(card: card) }
                    else {
                        ZStack(alignment: .topLeading) {
                            Margins(room: room, width: w, ink: Color(nsColor: tone.ink)) { f.turn($0) }
                            leaf(f, two, h).frame(width: w, height: h).offset(x: (room.width - w) / 2, y: 66)
                            overlay(f, room, CGPoint(x: (room.width - w) / 2, y: 66))
                            VStack(spacing: 0) { heading(f).opacity(g.size.width > 1040 ? 1 : 0); Spacer(); Ruler(folio: f).padding(.horizontal, max(70, (room.width - w) / 2 + 20)).padding(.bottom, 12) }.frame(width: room.width)
                        }
                        .frame(width: room.width, height: room.height, alignment: .topLeading).offset(x: lead)
                        if f.drawer != nil { DrawerView(folio: f).frame(width: 330, height: room.height - 92).padding(.leading, 18).padding(.top, 66).transition(.move(edge: .leading).combined(with: .opacity)) }
                    }
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            .onAppear { begin(CGSize(width: w.rounded(.down), height: h.rounded(.down)), two) }
            .onChange(of: Frame(width: w.rounded(.down), height: h.rounded(.down), two: two)) { old, new in
                // Pendant qu'on étire la fenêtre, on attend la fin du geste pour recomposer.
                shaping?.cancel(); shaping = Task { if old.two == new.two { try? await Task.sleep(for: .milliseconds(70)) }; if !Task.isCancelled { frame = new; dress() } }
            }
            .onChange(of: size) { dress() }.onChange(of: face) { dress() }.onChange(of: tone) { dress() }.onChange(of: scheme) { dress() }
        }
        .animation(.settle, value: folio?.bubble).animation(.settle, value: folio?.note).animation(.glide, value: folio?.drawer)
        .onDisappear { folio?.keepPlace(); Speaker.shared.stop(); Speaker.shared.source = nil; Speaker.shared.follow = nil; if model.folio === folio { model.folio = nil } }
        .translationPresentation(isPresented: $translating, text: phrase)
    }
    private func begin(_ room: CGSize, _ two: Bool) {
        guard folio == nil else { return }
        frame = Frame(width: room.width, height: room.height, two: two)
        let f = Folio(card, model.store); f.paint(model.store.passages(of: card.id)); f.reading = true
        f.keepSelection = { [weak f] in if let f, let b = f.bubble { keep(b, f) } }
        folio = f; model.folio = f; dress()
        // La voix suit le livre, chapitre après chapitre.
        Speaker.shared.source = { [weak f] in await f?.rest() ?? "" }; Speaker.shared.follow = { [weak f] in f?.aloud() ?? false }
        f.turned = { if Speaker.shared.waiting { Speaker.shared.resume() } }
    }
    private func dress() { folio?.dress(CGSize(width: frame.width, height: frame.height), size: size, face: face, tone: tone, dark: scheme == .dark, spread: frame.two, calm: calm) }

    private func leaf(_ f: Folio, _ two: Bool, _ h: CGFloat) -> some View {
        LeafView(web: f.web).opacity(f.ready ? 1 : 0).animation(.easeOut(duration: f.ready ? 0.16 : 0.05), value: f.ready)
            // Le pli du livre, à peine marqué.
            .overlay { if two { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(tone == .night ? 0.2 : 0.034), location: 0.5), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing).frame(width: 64, height: h)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.16), .init(color: .black, location: 0.84), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)).allowsHitTesting(false) } }
    }
    private func heading(_ f: Folio) -> some View {
        Text(f.entry?.title ?? card.name).font(.voice(14)).italic().foregroundStyle(Color(nsColor: tone.ink).opacity(0.5)).lineLimit(1).frame(maxWidth: 380).padding(.top, 24).contentTransition(.opacity).animation(.easeOut(duration: 0.2), value: f.entry?.id)
    }
    @ViewBuilder private func overlay(_ f: Folio, _ room: CGSize, _ o: CGPoint) -> some View {
        if let b = f.bubble {
            let short = b.text.split(separator: " ").count < 4
            HStack(spacing: 15) {
                Button { keep(b, f) } label: { Label(b.kept ? "Retirer" : "Garder", systemImage: b.kept ? "highlighter" : "highlighter").symbolVariant(b.kept ? .slash : .none) }.help(b.kept ? "Ne plus garder ce passage" : "Garder ce passage")
                Button { model.copy(b.text); f.unselect() } label: { Image(systemName: "doc.on.doc") }.help("Copier")
                if short { Button { define(b, f) } label: { Image(systemName: "character.book.closed") }.help("Définir") }
                Button { phrase = b.text; translating = true } label: { Image(systemName: "translate") }.help("Traduire")
                Button { f.words = short ? b.text : ""; f.drawer = .search; f.unselect() } label: { Image(systemName: "magnifyingglass") }.help("Chercher dans le livre")
            }
            .buttonStyle(.icon).font(.label(13, .semibold)).foregroundStyle(Color.ink).padding(.horizontal, 17).padding(.vertical, 11).glassEffect(.regular, in: .capsule).fixedSize()
            .position(x: min(room.width - 170, max(170, o.x + b.at.x)), y: max(44, o.y + b.at.y - 32)).transition(.scale(scale: 0.86, anchor: .bottom).combined(with: .opacity))
        }
        if let n = f.note {
            let w: CGFloat = 380, below = n.at.y < room.height * 0.45
            ScrollView { Text(n.text).font(.voice(14.5)).lineSpacing(4).foregroundStyle(Color.ink).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(18) }
                .scrollBounceBehavior(.basedOnSize).frame(width: w).frame(maxHeight: 230).fixedSize(horizontal: false, vertical: true)
                .glassEffect(.regular, in: .rect(cornerRadius: 18, style: .continuous))
                .frame(width: w, height: 230, alignment: below ? .top : .bottom)
                .position(x: min(room.width - w / 2 - 20, max(w / 2 + 20, o.x + n.at.x)), y: o.y + n.at.y + (below ? 28 + 115 : -12 - 115)).transition(.scale(scale: 0.92, anchor: below ? .top : .bottom).combined(with: .opacity))
        }
    }
    private func keep(_ b: Folio.Bubble, _ f: Folio) {
        if b.kept { model.unhighlight(b.text, in: card) } else { model.highlight(b.text, in: card) }
        f.unselect(); f.paint(model.store.passages(of: card.id))
    }
    private func define(_ b: Folio.Bubble, _ f: Folio) { f.web.showDefinition(for: NSAttributedString(string: b.text, attributes: [.font: face.ns(size)]), at: NSPoint(x: b.at.x, y: f.web.isFlipped ? b.at.y + size : f.web.bounds.height - b.at.y - size)) }
}
/// Un fichier qui refuse de s'ouvrir ici peut encore s'ouvrir ailleurs.
struct Lost: View {
    let card: Card
    @Environment(Model.self) private var model
    var body: some View {
        VStack(spacing: 14) {
            Text(card.kind == .book ? "Ce livre ne s’ouvre pas." : "Ce document ne s’ouvre pas.").font(.voice(26, .medium)).italic().foregroundStyle(Color.ink)
            Text("Son fichier est abîmé, ou protégé par un verrou numérique.").font(.label(14)).foregroundStyle(Color.soft)
            PillButton("Ouvrir ailleurs", "arrow.up.right") { NSWorkspace.shared.open(model.store.file(card.media)) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
/// Les marges tournent les pages.
struct Margins: View {
    let room: CGSize, width: CGFloat, ink: Color, turn: (Int) -> Void
    var body: some View {
        let side = max(0, (room.width - width) / 2)
        HStack(spacing: 0) {
            Margin(symbol: "chevron.left", ink: ink, help: "Page précédente  ←") { turn(-1) }.frame(width: side)
            Spacer()
            Margin(symbol: "chevron.right", ink: ink, help: "Page suivante  →  Espace") { turn(1) }.frame(width: side)
        }
        .frame(width: room.width, height: max(0, room.height - 150)).offset(y: 70)
    }
}
private struct LeafView: NSViewRepresentable {
    let web: WKWebView
    func makeNSView(context: Context) -> WKWebView { web }
    func updateNSView(_ v: WKWebView, context: Context) {}
}
private struct Margin: View {
    let symbol: String, ink: Color, help: String, action: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(ink).opacity(over ? 0.6 : 0.14).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.rect) }
            .buttonStyle(.own).onHover { h in withAnimation(.quick) { over = h } }.help(help).accessibilityLabel(help)
    }
}

/// Le fil du livre : où l'on en est, et le temps qu'il reste.
struct Ruler: View {
    let folio: Folio
    @AppStorage("readerTone") private var tone = ReaderTone.paper
    @State private var over: CGFloat?
    /// Vitesse de lecture moyenne, en signes par minute.
    static func time(_ n: Int) -> String { let m = max(1, n / 1500); return m < 60 ? "\(m) min" : "\(m / 60) h\(m % 60 > 4 ? String(format: " %02d", m % 60) : "")" }
    var body: some View {
        let ink = Color(nsColor: tone.ink), p = folio.progress
        VStack(spacing: 7) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(ink.opacity(0.1)).frame(height: over == nil ? 3 : 6)
                    Capsule().fill(Color.flame.opacity(0.85)).frame(width: max(3, g.size.width * p), height: over == nil ? 3 : 6)
                    if let x = over { Text("\(Int(x / g.size.width * 100)) %").font(.label(11, .semibold)).monospacedDigit().foregroundStyle(Color.ink).padding(.horizontal, 9).padding(.vertical, 5).glassEffect(.regular, in: .capsule).fixedSize().position(x: x, y: -14) }
                }
                .frame(height: 14).contentShape(.rect)
                .onContinuousHover { h in withAnimation(.quick) { if case .active(let q) = h { over = min(g.size.width, max(0, q.x)) } else { over = nil } } }
                .gesture(SpatialTapGesture().onEnded { folio.jump($0.location.x / g.size.width) }).hand()
            }
            .frame(height: 14)
            HStack {
                if !folio.trail.isEmpty { Button { folio.back() } label: { Label("Revenir", systemImage: "arrow.uturn.backward").contentShape(.rect) }.buttonStyle(.word).foregroundStyle(Color.flame).transition(.opacity) }
                else if let l = folio.left { Text("Encore \(Self.time(l.chapter)) dans ce chapitre") }
                Spacer()
                if let l = folio.left, l.book > 1500 { Text("\(Int((p * 100).rounded())) %  ·  \(Self.time(l.book)) pour finir le livre") } else { Text("\(Int((p * 100).rounded())) %") }
            }
            .font(.label(11.5)).monospacedDigit().foregroundStyle(ink.opacity(0.45)).lineLimit(1)
        }
        .animation(.glide, value: p).animation(.quick, value: folio.trail.isEmpty)
    }
}

/// Sommaire, passages gardés et recherche, dans un même tiroir.
struct DrawerView: View {
    let folio: any Tome
    @Environment(Model.self) private var model
    @FocusState private var typing: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 18) {
                tab("Sommaire", .contents); tab("Passages", .passages); tab("Chercher", .search)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 14)
            switch folio.drawer {
            case .passages: passages
            case .search:
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.soft)
                    TextField("Dans ce livre…", text: Binding { folio.words } set: { folio.words = $0 }).textFieldStyle(.plain).font(.voice(16)).foregroundStyle(Color.ink).focused($typing)
                }
                .padding(.horizontal, 14).padding(.vertical, 10).background(Color.wash.opacity(0.7), in: .capsule).padding(.horizontal, 16).padding(.bottom, 8)
                .onAppear { typing = true }
                results
            default: contents
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassEffect(.regular, in: .rect(cornerRadius: 24, style: .continuous))
    }
    private func tab(_ name: String, _ d: Folio.Drawer) -> some View {
        Button { withAnimation(.quick) { folio.drawer = d } } label: { Text(name).font(.voice(15.5)).italic(folio.drawer == d).foregroundStyle(folio.drawer == d ? Color.ink : Color.soft).contentShape(.rect) }.buttonStyle(.word)
    }
    private var contents: some View {
        let now = folio.entry?.id
        return ScrollViewReader { r in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(folio.contents) { e in
                        Button { folio.open(e); folio.drawer = nil } label: {
                            Text(e.title).font(.label(13, e.id == now ? .semibold : .regular)).foregroundStyle(e.id == now ? Color.flame : e.depth == 0 ? Color.ink : Color.ink.opacity(0.72)).lineLimit(2).multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 12 + CGFloat(min(3, e.depth)) * 14).padding(.trailing, 10).padding(.vertical, 7).contentShape(.rect)
                        }
                        .buttonStyle(.row).id(e.id)
                    }
                }
                .padding(.horizontal, 10).padding(.bottom, 16)
            }
            .onAppear { if let now { r.scrollTo(now, anchor: .center) } }
        }
    }
    @ViewBuilder private var passages: some View {
        let list = model.store.passages(of: folio.id)
        if list.isEmpty { hint("Sélectionne une phrase dans le livre, puis « Garder ». Elle t’attendra ici, et dans ta mémoire.") }
        else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(list, id: \.self) { m in
                        Button { folio.open(passage: m) } label: {
                            HStack(alignment: .top, spacing: 11) { Capsule().fill(Color(hex: "#F9C846")).frame(width: 3); Text(m).font(.voice(14)).lineSpacing(3).foregroundStyle(Color.ink).lineLimit(6).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading) }.fixedSize(horizontal: false, vertical: true).padding(10).contentShape(.rect)
                        }
                        .buttonStyle(.row).contextMenu { Button("Copier", systemImage: "doc.on.doc") { model.copy(m) }; Button("Ne plus garder", systemImage: "highlighter", role: .destructive) { if let c = model.store[folio.id] { model.unhighlight(m, in: c); folio.paint(model.store.passages(of: c.id)) } } }
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 16)
            }
        }
    }
    @ViewBuilder private var results: some View {
        if folio.words.clean.count < 2 { hint("Un mot, un nom, un bout de phrase.") }
        else if folio.hits.isEmpty { hint(folio.hunting ? "Je feuillette…" : "Rien de tel dans ce livre.") }
        else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    Text(folio.hits.count >= 120 ? "Plus de 120 passages" : folio.hits.count == 1 ? "Un passage" : "\(folio.hits.count) passages").font(.label(11.5)).foregroundStyle(Color.soft).padding(.leading, 12).padding(.vertical, 6)
                    ForEach(folio.hits) { h in
                        Button { folio.open(h) } label: { Text(lit(h)).font(.voice(13.5)).lineSpacing(2).foregroundStyle(Color.ink.opacity(0.75)).lineLimit(3).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 8).contentShape(.rect) }.buttonStyle(.row)
                    }
                }
                .padding(.horizontal, 10).padding(.bottom, 16)
            }
        }
    }
    private func lit(_ h: Volume.Hit) -> AttributedString {
        var a = AttributedString(h.text)
        if let r = Range(NSRange(h.mark), in: a) { a[r].foregroundColor = Color.flame; a[r].font = .voice(13.5, .semibold) }
        return a
    }
    private func hint(_ s: String) -> some View { Text(s).font(.voice(15)).italic().lineSpacing(3).foregroundStyle(Color.soft).padding(.horizontal, 24).padding(.top, 10) }
}

/// Les outils du livre, à côté du réglage du texte.
struct BookControls: View {
    let folio: any Tome
    var body: some View {
        HStack(spacing: 15) {
            tool("list.bullet", "Sommaire  T", .contents); tool("highlighter", "Passages gardés", .passages); tool("magnifyingglass", "Chercher dans le livre  ⌘F", .search)
        }
        .buttonStyle(.icon).foregroundStyle(Color.ink).font(.system(size: 13, weight: .medium)).padding(.horizontal, 16).frame(height: 34).glassEffect(.regular, in: .capsule)
    }
    private func tool(_ s: String, _ help: String, _ d: Folio.Drawer) -> some View { Button { folio.drawer = folio.drawer == d ? nil : d } label: { Image(systemName: s).foregroundStyle(folio.drawer == d ? Color.flame : Color.ink).frame(width: 18, height: 24).contentShape(.rect) }.help(help).accessibilityLabel(help) }
}
