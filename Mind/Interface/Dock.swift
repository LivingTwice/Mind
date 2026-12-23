import SwiftUI
import WebKit

/// Où se pose le lecteur : sous la fiche quand une carte est ouverte, dans un coin sinon. Un seul objet qui se déplace, et la musique ne s'interrompt pas.
struct PlayerLayer: View {
    let room: CGSize
    @Environment(Model.self) private var model
    @State private var box = Jukebox.shared
    var body: some View {
        let under = model.opened != nil && !model.closing && !model.reading && !model.live && model.focus == nil
        ZStack(alignment: .bottomTrailing) {
            Color.clear.allowsHitTesting(false)
            if box.shown {
                PlayerDock(under: under ? min(DetailView.panel, room.width * 0.42) : nil)
                    .padding(.trailing, under ? 14 : 28)
                    // La barre de sélection passe d'abord quand la fenêtre est étroite, et le pied d'un livre reste lisible.
                    .padding(.bottom, under ? 14 : model.reading ? 58 : !model.selection.isEmpty && model.opened == nil && room.width < 1240 ? 96 : 24)
                    .transition(.offset(y: 30).combined(with: .opacity))
            }
        }
        .animation(.glide, value: under).animation(.glide, value: box.shown).animation(.glide, value: box.whole)
    }
}

/// Le lecteur de musique : l'image, le morceau, le temps. Rien d'autre.
struct PlayerDock: View {
    /// La largeur de la fiche au-dessus, ou rien quand il est seul dans son coin.
    let under: CGFloat?
    @Environment(Model.self) private var model
    @State private var box = Jukebox.shared
    @State private var hover = false
    @State private var aim: Double?
    @State private var peek: Double?
    /// YouTube demande une image d'au moins deux cents points de côté, que rien ne recouvre.
    static let screen: CGFloat = 200
    static let small: CGFloat = 224
    static func height(whole: Bool, under: Bool) -> CGFloat { under ? (whole ? 272 : 112) : (whole ? 286 : 76) }

    var body: some View {
        let wide = under != nil, pad: CGFloat = wide ? 14 : 12, set = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
        VStack(alignment: .leading, spacing: 0) {
            // La même image d'une forme à l'autre : la page qui joue n'est jamais reconstruite.
            set {
                if box.whole { screen }
                if wide, box.whole { column.frame(height: Self.screen) } else { row(wide) }
            }
            Spacer(minLength: 0)
            Groove(part: aim.map { $0 / max(1, box.length) } ?? box.progress, loaded: box.loaded, idle: box.length == 0, peek: { p in peek = p.map { $0 * box.length } }, move: { aim = $0 * box.length }) { box.seek($0); aim = nil }
                .accessibilityElement().accessibilityLabel("Position").accessibilityValue("\(Catalog.clock(box.time)) sur \(Catalog.clock(box.length))").accessibilityAdjustableAction { box.nudge($0 == .increment ? 5 : -5) }
                .help("Glisse pour te déplacer. Plus le pointeur s’éloigne de la ligne, plus le geste est fin.  ⌥← ⌥→")
            if wide { times }
        }
        .padding(.horizontal, pad).padding(.top, pad).padding(.bottom, wide ? 10 : 6)
        .frame(width: under ?? Self.small, height: Self.height(whole: box.whole, under: wide))
        .contentShape(.rect(cornerRadius: 24, style: .continuous)).onTapGesture {}
        .glassEffect(.regular, in: .rect(cornerRadius: wide ? 26 : 22, style: .continuous))
        // La croix se tient à cheval sur le coin, hors de l'image.
        .overlay(alignment: .topLeading) {
            if hover { Button { box.stop() } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.ink).frame(width: 20, height: 20).background(Color.raised, in: .circle).shadow(color: .black.opacity(0.2), radius: 3, y: 1) }.buttonStyle(Pop()).offset(x: -8, y: -8).transition(.scale(scale: 0.6).combined(with: .opacity)).help("Arrêter").accessibilityLabel("Arrêter") }
        }
        .onHover { h in withAnimation(.quick) { hover = h } }
        .onChange(of: box.index) { aim = nil }
    }

    private var screen: some View {
        ZStack {
            Color.black
            if let r = box.radio { Screen(radio: r) } else if let c = model.store[box.owner] { Picture(file: c.cover, side: Self.screen, ground: .black).opacity(0.7) }
        }
        .frame(width: Self.screen, height: Self.screen).clipShape(.rect(cornerRadius: 12, style: .continuous))
    }

    // MARK: Le morceau

    private func name(_ lines: Int) -> some View {
        let t = box.current
        return Button { if model.opened != box.owner { model.open(box.owner) } } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(t?.title ?? "").font(.voice(15, .medium)).foregroundStyle(Color.ink).lineLimit(lines).multilineTextAlignment(.leading)
                Text(([box.whole ? "" : "Extrait"] + [t?.by ?? ""]).filter { !$0.isEmpty }.joined(separator: " · ")).font(.label(11.5)).foregroundStyle(Color.soft).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.own).help(t.map { "\($0.title)\n\($0.by)" } ?? "")
    }
    private var column: some View {
        VStack(alignment: .leading, spacing: 0) {
            name(4)
            Spacer(minLength: 8)
            ViewThatFits(in: .horizontal) { keys(40, 28, 8); keys(30, 22, 0) }.frame(maxWidth: .infinity)
            Spacer(minLength: 8)
            Loudness()
        }
    }
    @ViewBuilder private func row(_ wide: Bool) -> some View {
        HStack(spacing: wide ? 14 : 8) {
            if wide { keys(38, 28, 4); name(1); Loudness().frame(width: 84) }
            else { name(1); key("backward.fill", "Précédent", 26) { box.previous() }; play(30); key("forward.fill", "Suivant", 26) { box.next() }.disabled(!box.hasNext).opacity(box.hasNext ? 1 : 0.35) }
        }
        .frame(height: wide ? 42 : 36)
    }

    // MARK: Les commandes

    private func keys(_ big: CGFloat, _ side: CGFloat, _ gap: CGFloat) -> some View {
        HStack(spacing: gap) {
            key("backward.fill", "Début du morceau, puis précédent  ⌥⌘←", side) { box.previous() }
            play(big)
            key("forward.fill", "Morceau suivant  ⌥⌘→", side) { box.next() }.disabled(!box.hasNext).opacity(box.hasNext ? 1 : 0.35)
        }
        .fixedSize()
    }
    private func play(_ side: CGFloat) -> some View {
        Button { box.playing ? box.pause() : box.resume() } label: {
            ZStack {
                Circle().fill(Color.flame)
                if box.waiting, box.playing { ProgressView().controlSize(.mini).tint(.white).environment(\.colorScheme, .dark) }
                else { Image(systemName: box.playing ? "pause.fill" : "play.fill").font(.system(size: side * 0.38, weight: .bold)).foregroundStyle(.white).contentTransition(.symbolEffect(.replace)).offset(x: box.playing ? 0 : side * 0.03) }
            }
            .frame(width: side, height: side)
        }
        .buttonStyle(Pop()).help(box.playing ? "Pause  espace" : "Lecture  espace").accessibilityLabel(box.playing ? "Pause" : "Lecture")
    }
    private func key(_ symbol: String, _ help: String, _ side: CGFloat, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink).frame(width: side, height: side).contentShape(.circle) }.buttonStyle(.pill).help(help).accessibilityLabel(help)
    }
    private var times: some View {
        GeometryReader { g in
            HStack { Text(Catalog.clock(aim ?? box.time)).foregroundStyle(aim == nil ? Color.soft : Color.flame); Spacer(); Text(box.length > 0 ? Catalog.clock(box.length) : "") }
            // Le temps visé, sous le pointeur, tant qu'il ne gêne ni le début ni la fin.
            if aim == nil, let p = peek, box.length > 0, case let x = g.size.width * p / box.length, x > 58, x < g.size.width - 58 { Text(Catalog.clock(p)).foregroundStyle(Color.ink).fixedSize().position(x: x, y: g.size.height / 2) }
        }
        .font(.label(11)).monospacedDigit().foregroundStyle(Color.soft).frame(height: 14)
    }
}

/// Une ligne que l'on saisit n'importe où. En s'écartant d'elle, la main devient plus fine.
struct Groove: View {
    var part: Double
    var loaded = 0.0
    var idle = false
    /// Le survol montre où l'on irait.
    var peek: (Double?) -> Void = { _ in }
    var move: (Double) -> Void
    var done: (Double) -> Void
    @State private var hover = false
    @State private var held: (part: Double, x: CGFloat)?
    var body: some View {
        GeometryReader { g in
            let w = max(1, g.size.width), thick: CGFloat = hover || held != nil ? 6 : 4, x = w * min(1, max(0, part))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.ink.opacity(0.13)).frame(height: thick)
                if loaded > part { Capsule().fill(Color.ink.opacity(0.12)).frame(width: w * min(1, loaded), height: thick) }
                Capsule().fill(Color.flame).frame(width: max(thick, x), height: thick)
                Circle().fill(.white).shadow(color: .black.opacity(0.3), radius: 2, y: 0.5).frame(width: 12, height: 12).offset(x: min(w - 12, max(0, x - 6))).scaleEffect(hover || held != nil ? 1 : 0.2, anchor: UnitPoint(x: x / w, y: 0.5)).opacity(hover || held != nil ? 1 : 0)
            }
            .frame(width: w, height: g.size.height).contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    var now = held ?? (v.location.x / w, v.location.x)
                    // À quarante points de la ligne, le geste compte deux fois moins ; plus loin, moins encore.
                    let away = max(0, abs(v.location.y - g.size.height / 2) - 12)
                    now.part = min(1, max(0, now.part + (v.location.x - now.x) / w / (1 + away / 28))); now.x = v.location.x
                    held = now; move(now.part)
                }
                .onEnded { _ in if let h = held { done(h.part) }; held = nil })
            .onContinuousHover { p in
                switch p { case .active(let at): if !hover { withAnimation(.quick) { hover = true } }; peek(min(1, max(0, at.x / w))); case .ended: withAnimation(.quick) { hover = false }; peek(nil) }
            }
        }
        .frame(height: 16).allowsHitTesting(!idle).hand(!idle)
    }
}

/// Le volume : un haut-parleur qui se tait d'un clic, et une ligne.
private struct Loudness: View {
    @State private var box = Jukebox.shared
    @State private var before = 0.8
    var body: some View {
        HStack(spacing: 8) {
            Button { if box.volume > 0 { before = box.volume; box.volume = 0 } else { box.volume = before } } label: { Image(systemName: box.volume == 0 ? "speaker.slash.fill" : box.volume < 0.4 ? "speaker.wave.1.fill" : "speaker.wave.2.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.soft).frame(width: 20, height: 18, alignment: .leading) }
                .buttonStyle(.icon).help(box.volume == 0 ? "Rendre le son" : "Couper le son")
            Groove(part: box.volume, move: { box.volume = $0 }) { box.volume = $0 }
                .accessibilityElement().accessibilityLabel("Volume").accessibilityValue("\(Int(box.volume * 100)) %").accessibilityAdjustableAction { box.volume = min(1, max(0, box.volume + ($0 == .increment ? 0.1 : -0.1))) }
        }
    }
}

/// L'image du lecteur. La page appartient au lecteur, pas à la vue : elle change de place sans jamais se recharger.
private struct Screen: NSViewRepresentable {
    let radio: Radio
    func makeNSView(context: Context) -> NSView { let v = NSView(); v.wantsLayer = true; seat(v); return v }
    func updateNSView(_ v: NSView, context: Context) { seat(v) }
    private func seat(_ v: NSView) {
        guard radio.view.superview !== v else { return }
        v.subviews.forEach { $0.removeFromSuperview() }
        radio.view.frame = v.bounds; radio.view.autoresizingMask = [.width, .height]; v.addSubview(radio.view)
    }
}

/// Le geste principal d'un disque : l'écouter, le mettre en pause, le reprendre.
struct ListenButton: View {
    let card: Card
    @Environment(Model.self) private var model
    @State private var box = Jukebox.shared
    var body: some View {
        let mine = box.owner == card.id
        if Tune.of(card).contains(where: \.playable) || model.keeper.tuning.contains(card.id) {
            Button { box.toggle(card) } label: {
                HStack(spacing: 7) { Image(systemName: mine && box.playing ? "pause.fill" : "play.fill").font(.system(size: 11, weight: .bold)).contentTransition(.symbolEffect(.replace)); Text(!mine ? "Écouter" : box.playing ? "Pause" : "Reprendre") }
                    .font(.label(12.5, .semibold)).foregroundStyle(.white).padding(.horizontal, 15).padding(.vertical, 8).background(Color.flame, in: .capsule).contentShape(.capsule).fixedSize()
            }
            .buttonStyle(Pop())
        }
    }
}

/// Les morceaux d'un album. Un single n'a pas de liste : seulement ce qu'on peut en entendre.
struct Tracks: View {
    let card: Card
    @Environment(Model.self) private var model
    @State private var box = Jukebox.shared
    var body: some View {
        let list = Tune.of(card), some = list.contains { !$0.full.isEmpty }, bits = list.contains { !$0.bit.isEmpty }, busy = model.keeper.tuning.contains(card.id)
        if !list.isEmpty || busy {
            VStack(spacing: 0) {
                if card.kind == .album {
                    ForEach(list.indices, id: \.self) { i in
                        let t = list[i], on = box.owner == card.id && box.index == i
                        Button { box.toggle(card, track: i) } label: {
                            HStack(spacing: 12) {
                                ZStack { if on { WaveBars(levels: [0.5, 0.9, 0.65], color: .flame, dance: box.playing && !box.waiting).frame(width: 13, height: 13) } else { Text("\(i + 1)").foregroundStyle(Color.faint) } }.frame(width: 20)
                                Text(t.title).foregroundStyle(on ? Color.flame : Color.ink).lineLimit(1)
                                Spacer(minLength: 8)
                                if some, t.full.isEmpty, !t.bit.isEmpty { Text("extrait").foregroundStyle(Color.faint) }
                                Text(t.length > 0 ? Catalog.clock(t.length) : "").foregroundStyle(Color.faint).monospacedDigit()
                            }
                            .font(.label(12.5)).padding(.vertical, 7.5).padding(.horizontal, 10).contentShape(.rect)
                        }
                        .buttonStyle(.row).padding(.horizontal, -10).disabled(!t.playable && !busy).opacity(t.playable || busy || !some && !bits ? 1 : 0.5)
                    }
                }
                let word = some ? (card.kind == .album ? "Morceaux entiers, joués par YouTube" : "Morceau entier, joué par YouTube") : busy ? "Je cherche de quoi l’écouter en entier…" : bits ? "Extrait\(card.kind == .album ? "s" : "") de 30 secondes" : ""
                if !word.isEmpty { Text(word).font(.label(11)).foregroundStyle(Color.faint).frame(maxWidth: .infinity, alignment: .leading).padding(.top, card.kind == .album ? 8 : 0) }
            }
        }
    }
}
