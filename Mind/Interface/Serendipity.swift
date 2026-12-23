import SwiftUI
import AVFoundation

/// Une promenade parmi ce que l'on a oublié. On garde ou on laisse partir.
struct SerendipityView: View {
    @Environment(Model.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.noteFace) private var face
    @State private var deck: [Card] = []
    @State private var at = 0
    @State private var drag = CGSize.zero
    @State private var leaving: (id: String, keep: Bool)?
    @State private var kept = 0
    @State private var gone: [String] = []
    @State private var entered = false
    @FocusState private var focused: Bool
    @State private var sound = Soundscape()

    var body: some View {
        let top = deck.indices.contains(at) ? deck[at] : nil
        GeometryReader { g in
            ZStack {
                if let top { Backdrop(card: top).transition(.opacity) } else { Ambient(colors: Halo<Circle>.spectrum.map { $0.opacity(scheme == .dark ? 0.24 : 0.34) } , speed: 0.5).background(Color.canvas) }
                if let top {
                    ForEach(Array(deck[at..<min(at + 3, deck.count)].enumerated().reversed()), id: \.element.id) { i, c in
                        card(c, depth: i, in: g.size)
                    }
                    VStack(spacing: 6) {
                        Spacer()
                        Text(line(top)).font(.voice(17)).italic().foregroundStyle(Color.ink.opacity(0.7)).contentTransition(.opacity)
                        HStack(spacing: 18) {
                            choice("Laisser partir", "leaf", "←") { decide(false) }
                            GlassDot("arrow.up.left.and.arrow.down.right", "Ouvrir la carte", size: 44) { model.open(top.id) }
                            choice("Garder", "heart", "→") { decide(true) }
                        }
                        .padding(.top, 14).padding(.bottom, 40)
                    }
                    .opacity(entered ? 1 : 0).zIndex(20)
                } else { ending }
                VStack {
                    HStack(spacing: 10) {
                        GlassDot("xmark", "Quitter  esc", size: 36) { withAnimation(.breeze) { model.page = .all } }
                        Spacer()
                        if !deck.isEmpty, top != nil { HStack(spacing: 5) { ForEach(deck.indices, id: \.self) { i in Capsule().fill(Color.ink.opacity(i < at ? 0.5 : i == at ? 0.85 : 0.16)).frame(width: i == at ? 20 : 6, height: 6) } }.animation(.settle, value: at) }
                        Spacer()
                        GlassDot(model.sound ? "speaker.wave.2" : "speaker.slash", model.sound ? "Couper l’ambiance sonore" : "Activer l’ambiance sonore", size: 36) { model.sound.toggle(); model.sound ? sound.start() : sound.stop() }
                    }
                    .padding(.top, 14).padding(.leading, 92).padding(.trailing, 22)
                    Spacer()
                }
                .zIndex(21)
            }
        }
        .ignoresSafeArea()
        .focusable().focusEffectDisabled().focused($focused)
        .onKeyPress(.rightArrow) { decide(true); return .handled }.onKeyPress(.leftArrow) { decide(false); return .handled }
        .onKeyPress(.space) { if deck.indices.contains(at) { model.open(deck[at].id) }; return .handled }
        .onAppear { deal(); focused = true; if model.sound { sound.start() }; withAnimation(.breeze.delay(0.2)) { entered = true } }
        .onDisappear { sound.stop() }
        .onChange(of: model.opened) { _, o in if o == nil { focused = true } }
        // Oubliée depuis le menu ou sa fiche : la promenade passe à la suivante.
        .onChange(of: top.map { model.store[$0.id]?.deleted == nil } ?? true) { _, there in if !there, leaving == nil, let top { gone.append(top.id); withAnimation(.breeze) { at += 1; drag = .zero } } }
    }

    private func card(_ c: Card, depth: Int, in room: CGSize) -> some View {
        let w: CGFloat = c.kind.isWriting || [.article, .post, .recipe].contains(c.kind) ? 380 : 400, natural = TileMetrics.height(c, w, face: face), h = c.kind == .note ? min(natural, room.height * 0.56) : natural
        let k = min(1.5, room.height * 0.6 / h, room.width * 0.6 / w), gone = leaving?.id == c.id, front = depth == 0
        return Artwork(card: c, size: CGSize(width: w, height: h)).tilts(6, lift: 1.01)
            .phaseAnimator([1.0, 1.013]) { v, s in v.scaleEffect(front ? s : 1) } animation: { _ in .easeInOut(duration: 3.6) }
            .scaleEffect(k * (front ? 1 : 0.62))
            .rotationEffect(.degrees(front ? Double(drag.width) / 26 : depth == 1 ? 7 : -9))
            .offset(x: front ? drag.width : (depth == 1 ? 1 : -1) * room.width * 0.23, y: front ? drag.height * 0.4 : depth == 1 ? -24 : 30)
            .offset(x: gone ? (leaving!.keep ? 0 : -160) : 0, y: gone ? (leaving!.keep ? -room.height * 0.8 : 260) : -34)
            .rotationEffect(.degrees(gone && !leaving!.keep ? -16 : 0))
            .blur(radius: gone && !leaving!.keep ? 26 : front ? 0 : 9)
            .opacity(gone ? 0 : front ? 1 : 0.42)
            .scaleEffect(entered ? 1 : 0.86).opacity(entered ? 1 : 0)
            .gesture(DragGesture().onChanged { v in guard front else { return }; drag = v.translation }.onEnded { v in
                if abs(v.predictedEndTranslation.width) > 240 { decide(v.predictedEndTranslation.width > 0) } else { withAnimation(.settle) { drag = .zero } }
            })
            .onTapGesture { if front { model.open(c.id) } }.hand(front)
            .background { if front, !gone { Color.clear.ground("promenade", .card(c.id)).scaleEffect(k) } }
            .allowsHitTesting(front).transition(.identity).zIndex(Double(9 - depth))
    }
    private func choice(_ name: String, _ symbol: String, _ key: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { HStack(spacing: 9) { Image(systemName: symbol); Text(name); Text(key).foregroundStyle(Color.faint) }.font(.label(14, .semibold)).foregroundStyle(Color.ink).frame(width: 186, height: 46).contentShape(.capsule) }.buttonStyle(.pill).glassEffect(.regular.interactive(), in: .capsule)
    }
    private func line(_ c: Card) -> String { "Gardé \(c.created.gentle.hasPrefix("il y a") || c.created.gentle.hasPrefix("à") || c.created.gentle.hasPrefix("hier") ? "" : "le ")\(c.created.gentle)" + (c.domain.isEmpty ? "" : ", sur \(c.domain)") }

    /// Les cartes délaissées ressortent plus souvent, sans jamais répéter le même ordre.
    private func deal() {
        guard deck.isEmpty else { return }
        let pool = model.store.alive.filter { !$0.hidden && $0.pinned == nil }
        deck = Array(pool.map { c in (c, Double.random(in: 0...1) + min(1, -c.touched.timeIntervalSinceNow / 7_776_000) * 0.55) }.sorted { $0.1 > $1.1 }.prefix(12).map(\.0))
        at = 0; kept = 0; gone = []
    }
    private func decide(_ keep: Bool) {
        guard leaving == nil, deck.indices.contains(at) else { return }
        let c = deck[at]
        sound.chime(up: keep)
        withAnimation(.spring(duration: 0.75, bounce: 0.05)) { leaving = (c.id, keep); drag = CGSize(width: keep ? 30 : -120, height: 0) }
        Task {
            try? await Task.sleep(for: .milliseconds(360))
            if keep { kept += 1; model.store.update(c.id) { $0.touched = Date() } } else { gone.append(c.id); model.store.forget([c.id]) }
            withAnimation(.breeze) { at += 1; leaving = nil; drag = .zero }
        }
    }
    private var ending: some View {
        VStack(spacing: 18) {
            Mark(size: 70).phaseAnimator([1.0, 1.08]) { v, s in v.scaleEffect(s) } animation: { _ in .easeInOut(duration: 3) }
            Text(deck.isEmpty ? "Rien à redécouvrir pour le moment." : "C’est tout pour aujourd’hui.").font(.voice(40)).italic().foregroundStyle(Color.ink)
            if !deck.isEmpty { Text(kept == 0 && gone.isEmpty ? "" : "\(kept) gardée\(kept > 1 ? "s" : ""), \(gone.count) laissée\(gone.count > 1 ? "s" : "")").font(.label(14)).foregroundStyle(Color.soft) }
            HStack(spacing: 12) {
                if !gone.isEmpty { PillButton("Tout récupérer", "arrow.uturn.backward") { model.store.recall(gone); withAnimation(.settle) { gone = [] } } }
                PillButton("Encore une promenade", "arrow.clockwise") { withAnimation(.breeze) { deck = []; deal() } }
                PillButton("Retour", "arrow.left") { withAnimation(.breeze) { model.page = .all } }
            }
            .padding(.top, 10)
        }
        .transition(.opacity)
    }
}

/// Nappe générative : quelques sinus lents, et une cloche à chaque choix.
@MainActor final class Soundscape {
    private var engine: AVAudioEngine?
    private let state = State()
    /// Lu par le fil audio : uniquement des valeurs simples, aucune allocation.
    private final class State: @unchecked Sendable { var gain: Float = 0, target: Float = 0, bell: Float = 0, pitch: Float = 660, t = 0.0, low: Float = 0, phase: Float = 0 }

    func start() {
        state.target = 0.16
        guard engine == nil else { return }
        let e = AVAudioEngine(), format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!, s = state
        let source = AVAudioSourceNode(format: format) { _, _, count, list in
            let out = UnsafeMutableAudioBufferListPointer(list)
            for i in 0..<Int(count) {
                s.t += 1 / 44100; s.gain += (s.target - s.gain) * 0.00003; s.bell *= 0.99994; s.phase += s.pitch * 2 * .pi / 44100; if s.phase > 2 * .pi { s.phase -= 2 * .pi }
                var left: Float = 0, right: Float = 0
                for (k, f) in [110.0, 164.81, 220.0, 246.94, 329.63, 415.3].enumerated() {
                    let breath = Float(0.5 + 0.5 * sin(s.t * (0.05 + Double(k) * 0.017) * 2 * .pi + Double(k) * 1.7)), wave = Float(sin(s.t * f * 2 * .pi) + 0.25 * sin(s.t * f * 1.003 * 4 * .pi)), v = wave * breath * (0.34 - Float(k) * 0.035), pan = Float(0.5 + 0.4 * sin(s.t * 0.09 + Double(k) * 2))
                    left += v * pan; right += v * (1 - pan)
                }
                let bell = sin(s.phase) * s.bell * 0.9 + sin(s.phase * 2) * s.bell * s.bell * 0.3
                out[0].mData!.assumingMemoryBound(to: Float.self)[i] = (left + bell) * s.gain
                if out.count > 1 { out[1].mData!.assumingMemoryBound(to: Float.self)[i] = (right + bell) * s.gain }
            }
            return noErr
        }
        let hall = AVAudioUnitReverb(); hall.loadFactoryPreset(.cathedral); hall.wetDryMix = 58
        e.attach(source); e.attach(hall); e.connect(source, to: hall, format: format); e.connect(hall, to: e.mainMixerNode, format: format)
        do { try e.start(); engine = e } catch { NSLog("Mind: son indisponible, %@", error.localizedDescription) }
    }
    func chime(up: Bool) { state.pitch = up ? [659.25, 739.99, 987.77].randomElement()! : [329.63, 369.99].randomElement()!; state.phase = 0; state.bell = 1 }
    func stop() {
        state.target = 0
        let e = engine; engine = nil
        Task { try? await Task.sleep(for: .seconds(1.6)); e?.stop() }
    }
}
