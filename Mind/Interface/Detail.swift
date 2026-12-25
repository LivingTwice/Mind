import SwiftUI

private extension CGRect {
    /// Le cadre à mi-chemin d'un autre.
    func toward(_ to: CGRect, _ t: Double) -> CGRect { let k = CGFloat(t); return CGRect(x: minX + (to.minX - minX) * k, y: minY + (to.minY - minY) * k, width: max(1, width + (to.width - width) * k), height: max(1, height + (to.height - height) * k)) }
}
/// Interpolation d'un cadre à l'autre, sans recomposer le contenu à chaque image. Pour les objets, qui grandissent d'un bloc.
struct Flight: ViewModifier, Animatable {
    var t: Double
    let from: CGRect, to: CGRect
    var animatableData: Double { get { t } set { t = newValue } }
    func body(content: Content) -> some View {
        let r = from.toward(to, t)
        content.frame(width: to.width, height: to.height, alignment: .top).scaleEffect(r.width / max(1, to.width), anchor: .topLeading).offset(x: r.minX, y: r.minY)
    }
}
/// Une feuille qui se déploie depuis sa vignette. Le texte garde sa taille et se découvre : agrandi image par image, macOS le redessinerait à chaque pas.
struct Unfurl<Stamp: View>: ViewModifier, Animatable {
    var t: Double
    let from: CGRect, to: CGRect, ground: Color
    var radius: CGFloat = 18
    /// La vignette et la taille à laquelle la grille la dessine. À l'arrivée, elle est exactement la carte qu'elle remplace.
    let stamp: Stamp, native: CGSize
    /// Où commence le texte, sur la feuille et sur la vignette : pendant le relais, les deux se superposent et l'on n'en voit qu'un.
    var seat = CGPoint(x: 44, y: 44), print = CGPoint(x: 20, y: 20)
    var animatableData: Double { get { t } set { t = newValue } }
    func body(content: Content) -> some View {
        let r = from.toward(to, t), k = min(1, max(0, t)), s = r.width / max(1, native.width)
        let fade = 1 - Self.ease(k, 0.2, 0.44), show = Self.ease(k, 0.18, 0.4), hold = 1 - Self.ease(k, 0.3, 1), shape = RoundedRectangle(cornerRadius: radius == 0 ? 0 : 14 * from.width / max(1, native.width) * (1 - k) + radius * k, style: .continuous)
        content
            .frame(width: to.width, height: to.height).opacity(show)
            .offset(x: (print.x * s - seat.x) * hold, y: (print.y * s - seat.y) * hold)
            .frame(width: r.width, height: r.height, alignment: .topLeading)
            .overlay(alignment: .topLeading) { if fade > 0 { stamp.frame(width: native.width, height: native.height).scaleEffect(s, anchor: .topLeading).opacity(fade).allowsHitTesting(false) } }
            .clipShape(shape)
            .background { shape.fill(ground).shadow(color: .black.opacity(0.05 + 0.11 * k), radius: 8 + 30 * k, y: 3 + 17 * k) }
            .offset(x: r.minX, y: r.minY)
    }
    private static func ease(_ v: Double, _ a: Double, _ b: Double) -> Double { let x = min(1, max(0, (v - a) / (b - a))); return x * x * (3 - 2 * x) }
}

struct Backdrop: View {
    let card: Card
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let dark = scheme == .dark, bare = card.colors.isEmpty && card.cover.isEmpty, c = Tint(card).colors.prefix(5)
        ZStack {
            Color.canvas
            Ambient(colors: c.map { $0.lit(dark ? 0.18 + $0.l * 0.11 : 0.84 + $0.l * 0.1, chroma: (dark ? 0.36 : 0.62) * (bare ? 0.45 : 1)).color }, speed: 0.9)
        }
        .animation(.easeInOut(duration: 0.9), value: card.id)
    }
}

struct DetailView: View {
    let card: Card
    @Environment(Model.self) private var model
    @Environment(\.noteFace) private var face
    @Environment(\.calm) private var calm
    @State private var t = 0.0
    @State private var unfold = 0.0
    @State private var from: CGRect?
    @State private var jukebox = Jukebox.shared
    @AppStorage("readerTone") private var tone = ReaderTone.paper
    static let panel: CGFloat = 372

    var body: some View {
        GeometryReader { g in
            let wide = model.reading || model.live
            let side = min(Self.panel, g.size.width * 0.42)
            let stage = CGRect(x: 0, y: 0, width: g.size.width - (wide ? 0 : side + 14), height: g.size.height)
            let hero = Hero(card: card, stage: stage, wide: wide, face: face)
            let start = from ?? CGRect(x: hero.rect.midX - hero.rect.width * 0.44, y: hero.rect.midY - hero.rect.height * 0.44 + 40, width: hero.rect.width * 0.88, height: hero.rect.height * 0.88)
            ZStack(alignment: .topLeading) {
                Backdrop(card: card).opacity(t).contentShape(.rect).onTapGesture { model.close() }
                heroView(hero, start)
                    .id(card.id)
                    .opacity(from == nil ? t : 1)
                    .transition(.asymmetric(insertion: .offset(x: 130.0 * Double(model.direction)).combined(with: .opacity), removal: .offset(x: -130.0 * Double(model.direction)).combined(with: .opacity)))
                if !wide {
                    SidePanel(card: card)
                        .frame(width: side).frame(height: g.size.height - 28 - (jukebox.shown ? PlayerDock.height(whole: jukebox.whole, under: true) + 10 : 0))
                        .offset(x: g.size.width - side - 14 + (1 - t) * 90, y: 14).opacity(t * t)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                        .animation(.glide, value: jukebox.shown).animation(.glide, value: jukebox.whole)
                }
                chrome(stage).opacity(t)
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
        }
        .ignoresSafeArea()
        .onAppear {
            from = model.origin
            // Un texte s'ouvre d'un geste plus vif : on vient le lire ou l'écrire, pas le regarder arriver.
            withAnimation(calm ? .easeOut(duration: 0.2) : card.kind.isSheet ? .spring(duration: 0.36, bounce: 0.08) : .spring(duration: 0.55, bounce: 0.14)) { t = 1 }
            withAnimation(.spring(duration: 1.15, bounce: 0.16).delay(calm ? 0 : 0.36)) { unfold = 1 }
        }
        .onChange(of: card.id) { _, id in
            from = model.locate(id); unfold = 0
            jukebox.leave()
            withAnimation(.spring(duration: 1.05, bounce: 0.16).delay(0.3)) { unfold = 1 }
        }
        .onChange(of: model.closing) { _, c in if c { leave() } }
        .onDisappear { jukebox.leave() }
    }

    /// Ce qui vient d'être tapé se range d'abord : la vignette porte alors le vrai texte, et sa place dans la grille est la bonne.
    private func leave() {
        let was = model.store.revision
        if card.kind.isWriting { NotificationCenter.default.post(name: .parting, object: nil) }
        if model.store.revision == was { land() } else { Task { try? await Task.sleep(for: .milliseconds(24)); land() } }
    }
    private func land() {
        from = model.locate(card.id) ?? (model.origin.flatMap { model.store[card.id]?.deleted == nil ? $0 : nil })
        NSApp.keyWindow?.makeFirstResponder(nil)
        withAnimation(.easeOut(duration: 0.18)) { unfold = 0 }
        withAnimation(calm ? .easeOut(duration: 0.18) : .spring(duration: card.kind.isSheet ? 0.34 : 0.44, bounce: card.kind.isSheet ? 0 : 0.06)) { t = 0 } completion: { model.opened = nil; model.closing = false }
    }

    @ViewBuilder private func heroView(_ h: Hero, _ start: CGRect) -> some View {
        if h.sheet {
            let wide = model.reading || model.live, native = Self.native(card, start, face), note = [.note, .code].contains(card.kind), said: CGFloat = card.kind.isWriting ? 64 : 44
            HeroSheet(card: card, size: h.rect.size, wide: wide)
                .modifier(Unfurl(t: t, from: start, to: h.rect, ground: HeroSheet.ground(card, wide, tone), radius: wide ? 0 : 18, stamp: Group { if from != nil { Artwork(card: card, size: native) } }, native: native,
                                 seat: note ? CGPoint(x: max(34, (h.rect.width - 580 * (card.kind == .code ? 1 : Habit().span)) / 2) + 5, y: 62) : CGPoint(x: said, y: said), print: note ? CGPoint(x: TileMetrics.pad, y: card.kind == .code ? 38 : TileMetrics.pad) : CGPoint(x: 20, y: 20)))
            .animation(.glide, value: h.rect)
        } else {
            let away = h.unfolds ? h.rect.width * h.shift * unfold : 0
            HeroArt(card: card, size: h.rect.size, open: h.unfolds ? unfold : 0)
                .environment(\.setting, .hero)
                .modifier(Flight(t: t, from: start, to: h.rect.offsetBy(dx: away, dy: 0)))
        }
    }

    /// La taille à laquelle la carte est dessinée là d'où elle vient : la colonne de la grille, ou l'étagère qui la réduit d'un bloc.
    private static func native(_ c: Card, _ r: CGRect, _ face: NoteFace) -> CGSize {
        if abs(TileMetrics.height(c, r.width, face: face) - r.height) < 3 { return r.size }
        let full = TileMetrics.height(c, ShelfItem.width, face: face); return CGSize(width: ShelfItem.width, height: c.kind.isWriting ? min(full, 250) : full)
    }
    private func chrome(_ stage: CGRect) -> some View {
        let i = model.results.firstIndex { $0.id == card.id }
        return ZStack {
            HStack(spacing: 8) {
                GlassDot("xmark", "Fermer  esc", size: 34) { model.close() }
                if model.reading { if let f = model.folio { BookControls(folio: f).transition(.opacity) }; ReaderControls(set: card.media.hasSuffix(".pdf")).transition(.opacity.combined(with: .move(edge: .leading))) }
                if model.live, let u = URL(string: card.way), !card.kind.isPicture { TakeButton(card: card, url: u).transition(.opacity.combined(with: .move(edge: .leading))) }
            }
            .opacity(model.hushed && model.reading ? 0 : 1).offset(y: model.hushed && model.reading ? -14 : 0).animation(.easeOut(duration: 0.22), value: model.hushed)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.top, 12).padding(.leading, 92)
            if let i, model.results.count > 1, !model.reading, !model.live {
                HStack {
                    if i > 0 { GlassDot("chevron.left", "Précédente  ←", size: 34) { model.step(-1) } }
                    Spacer()
                    if i < model.results.count - 1 { GlassDot("chevron.right", "Suivante  →", size: 34) { model.step(1) } }
                }
                .padding(.horizontal, 18)
            }
        }
        .frame(width: stage.width, height: stage.height)
    }
}
/// Devant une page vivante : garder l'article que l'on a sous les yeux, puis le lire au calme.
private struct TakeButton: View {
    let card: Card, url: URL
    @Environment(Model.self) private var model
    @State private var busy = false
    var body: some View {
        Button {
            guard !busy, let web = LivePage.shown else { return }
            busy = true
            Task { let done = await model.keeper.take(await WebReader.peek(web), for: card.id); busy = false; if done { withAnimation(.glide) { model.live = false; model.reading = true } } }
        } label: {
            HStack(spacing: 7) { Image(systemName: "text.page.badge.magnifyingglass"); Text(busy ? "Je lis la page…" : "Garder cet article") }.font(.label(13, .semibold)).foregroundStyle(Color.ink).padding(.horizontal, 15).frame(height: 34).contentShape(.capsule)
        }
        .buttonStyle(.pill).glassEffect(.regular.interactive(), in: .capsule).help("Garder le texte de cette page, telle que tu la vois, et le lire dans Mind")
    }
}
/// Place et forme de la carte ouverte.
struct Hero {
    var rect: CGRect
    var sheet = false, unfolds = false, shift: CGFloat = 0

    init(card: Card, stage: CGRect, wide: Bool, face: NoteFace) {
        let W = stage.width, H = stage.height
        func centred(_ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: (W - w) / 2, y: (H - h) / 2 + 6, width: w, height: h).integral }
        func fit(_ ratio: CGFloat, _ maxW: CGFloat, _ maxH: CGFloat) -> CGRect { let w = min(maxW, maxH * ratio); return centred(w, w / ratio) }
        if wide { sheet = true; rect = CGRect(x: 0, y: 0, width: W, height: H); return }
        let maxW = W - 150, maxH = H - 128
        switch card.kind {
        case .note, .code: sheet = true; rect = centred(min(700, maxW + 30), H - 104)
        case .article: sheet = true; rect = centred(min(760, maxW + 30), H - 104)
        case .recipe: sheet = true; rect = centred(min(860, maxW + 30), H - 104)
        case .repo, .post:
            sheet = true
            let w = min(600, maxW); rect = centred(w, min(maxH, HeroSheet.height(card, w)))
        case .quote, .highlight:
            sheet = true
            let w = min(660, maxW); rect = centred(w, min(maxH, QuoteHero.height(card.text, w)))
        case .audio: sheet = true; rect = centred(min(640, maxW), 260)
        case .document: rect = centred(min(420, maxW), 120)
        case .book, .manuscript: unfolds = true; shift = 0.47; let r = 1 / (TileMetrics.height(card, 300, face: face) / 300); rect = fit(r, min(470, maxW / 1.92), min(maxH, 640))
        case .album: unfolds = true; shift = -0.23; rect = fit(1 / 1.075, min(500, maxW / 1.5), min(maxH, 540))
        case .song: rect = fit(1, 440, 440)
        case .podcast: rect = fit(1, 460, 460)
        case .playlist: rect = fit(1 / 0.64, min(560, maxW), maxH)
        case .app: rect = fit(1 / 0.78, min(520, maxW), maxH)
        case .palette: rect = fit(1.45, min(780, maxW), maxH)
        case .place: rect = centred(min(900, maxW), min(maxH, 620))
        case .site: rect = centred(min(1040, maxW), card.facts["shot"] == nil ? min(maxH, 680) : min(maxH, 820))
        case .image, .screenshot: rect = fit(max(0.2, card.aspect), maxW + 40, maxH + 20)
        case .video, .game: rect = fit(card.media.isEmpty ? 16 / 9 : card.aspect, min(1080, maxW), maxH)
        case .product:
            // Les autres vues de l'objet se rangent dessous : la grande leur laisse la place.
            let more = card.gallery.count > 1; rect = fit(250 / TileMetrics.height(card, 250, face: face), min(620, maxW), min(680, more ? maxH - 56 : maxH)).offsetBy(dx: 0, dy: more ? -30 : 0)
        default: rect = fit(250 / TileMetrics.height(card, 250, face: face), min(620, maxW), maxH)
        }
    }
}

/// Un objet en grand : il s'ouvre, tourne, joue.
struct HeroArt: View {
    let card: Card, size: CGSize
    var open = 0.0
    @Environment(Model.self) private var model
    @State private var jukebox = Jukebox.shared
    @State private var shut = false

    var body: some View {
        Group {
            switch card.kind {
            case .video, .game: VideoHero(card: card, size: size)
            case .place: PlaceHero(card: card, size: size)
            case .product: ProductHero(card: card, size: size)
            case .site: SiteHero(card: card, size: size) { withAnimation(.glide) { model.live = true } }
            case .image, .screenshot: ZoomImage(card: card, size: size)
            case .palette: Artwork(card: card, size: size, pick: { hex in model.copy(hex); model.say("\(hex) copié.") })
            default:
                Button(action: tap) {
                    Artwork(card: card, size: size, open: shut ? 0 : open, playing: jukebox.playing && jukebox.owner == card.id).contentShape(.rect)
                }
                .buttonStyle(.own).tilts(open > 0 ? 3 : 7, lift: 1.01)
                // Refermé, le livre n'occupe plus que sa moitié droite : on le ramène au centre.
                .offset(x: shut ? -size.width / 4 : 0)
                // La couverture rabattue déborde à gauche du bouton : elle se referme d'un clic, elle aussi.
                .background { if [.book, .manuscript].contains(card.kind), open > 0.6, !shut { Button(action: tap) { Color.clear.contentShape(.rect) }.buttonStyle(.own).offset(x: -size.width).accessibilityHidden(true) } }
            }
        }
        .frame(width: size.width, height: size.height)
        .ground("detail-hero", .card(card.id))
    }
    private func tap() {
        switch card.kind {
        // Un livre se referme pour montrer sa couverture, et se rouvre. Le lire appartient au bouton « Lire ».
        case .book, .manuscript: withAnimation(.spring(duration: 0.95, bounce: 0.14)) { shut.toggle() }
        case .album, .song: jukebox.toggle(card)
        case .podcast, .playlist, .app: if let u = URL(string: card.way), !card.way.isEmpty { NSWorkspace.shared.open(u) }
        case .pdf: withAnimation(.glide) { model.reading = true }
        case .document: if !card.media.isEmpty { NSWorkspace.shared.open(model.store.file(card.media)) }
        default: break
        }
    }
}

struct ZoomImage: View {
    let card: Card, size: CGSize
    @State private var zoom = 1.0
    @State private var held = 1.0
    @State private var pan = CGSize.zero
    @State private var grip = CGSize.zero
    @State private var hover = false
    @Environment(Model.self) private var model
    private var live: Bool { model.wording }
    var body: some View {
        Artwork(card: card, size: size)
            .overlay { if zoom > 1.2 { Picture(file: card.cutout.isEmpty ? (card.media.isEmpty ? card.cover : card.media) : card.cutout, side: max(size.width, size.height) * 2, mode: .fit, ground: .clear) } }
            .overlay { ImageWords(card: card) }
            .scaleEffect(zoom).offset(pan)
            .gesture(MagnifyGesture().onChanged { zoom = min(6, max(0.8, held * $0.magnification)) }.onEnded { _ in withAnimation(.settle) { if zoom < 1.05 { zoom = 1; pan = .zero; grip = .zero } }; held = zoom })
            .simultaneousGesture(DragGesture().onChanged { v in guard zoom > 1 else { return }; pan = CGSize(width: grip.width + v.translation.width, height: grip.height + v.translation.height) }.onEnded { _ in grip = pan })
            .onTapGesture(count: 2) { withAnimation(.glide) { zoom = zoom > 1 ? 1 : 2.4; if zoom == 1 { pan = .zero; grip = .zero } }; held = zoom }
            .pointerStyle(live ? .horizontalText : zoom > 1 ? .grabIdle : .zoomIn)
            .overlay(alignment: .bottomTrailing) { if !live, hover, !model.store.body(card.id).ocr.clean.isEmpty { GlassDot("text.viewfinder", "Prendre le texte de l’image", size: 36) { withAnimation(.settle) { model.wording = true } }.padding(14).transition(.opacity) } }
            .onHover { h in withAnimation(.quick) { hover = h } }
            .onChange(of: model.wording) { _, on in if on { withAnimation(.settle) { zoom = 1; held = 1; pan = .zero; grip = .zero } } }
    }
}

/// Une feuille où l'on lit et l'on écrit.
struct HeroSheet: View {
    let card: Card, size: CGSize
    var wide = false
    @Environment(Model.self) private var model
    @AppStorage("readerTone") private var tone = ReaderTone.paper

    static func height(_ c: Card, _ w: CGFloat) -> CGFloat {
        if c.kind == .repo { return w * 0.72 }
        let body = (c.text as NSString).boundingRect(with: CGSize(width: w - 88, height: 9000), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: NSFont.systemFont(ofSize: 21)]).height * 1.22
        return max(220, body + 150 + (c.cover.isEmpty ? 0 : (w - 88) * 0.62))
    }
    var body: some View {
        Group {
            if model.live, let u = URL(string: card.way) { LivePage(url: u).padding(.top, 58) }
            else {
                switch card.kind {
                case .note: NoteHero(card: card)
                case .code: NoteHero(card: card)
                case .quote, .highlight: QuoteHero(card: card)
                case .book where card.media.hasSuffix(".epub"): BookReader(card: card)
                case .book where card.media.hasSuffix(".pdf"): PaperReader(card: card)
                case .article, .book: ReaderView(card: card, wide: wide)
                case .site where card.isReadable: ReaderView(card: card, wide: wide)
                case .pdf: PaperReader(card: card)
                case .recipe: RecipeHero(card: card)
                case .post: PostHero(card: card)
                case .repo: RepoHero(card: card)
                case .audio: AudioHero(card: card)
                default: EmptyView()
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .background(Self.ground(card, wide, tone))
        .overlay { if !wide { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.pair("#000000", "#FFFFFF").opacity(0.06), lineWidth: 0.7) } }
    }
    static func ground(_ card: Card, _ wide: Bool, _ tone: ReaderTone) -> Color {
        switch card.kind {
        case .code: Color(hex: "#17181F")
        case .repo: Color(hex: "#15161D")
        case .quote, .highlight: QuoteHero.ground(card)
        case .audio: Tint(card).vivid.lit(0.3, chroma: 0.75).color
        case .article, .book, .pdf, .site: wide ? tone.ground : .paper
        default: .paper
        }
    }
}
