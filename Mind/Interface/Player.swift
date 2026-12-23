import SwiftUI
import AVKit
import WebKit

/// Un morceau prêt à jouer : entier quand il existe quelque part, en extrait sinon, ou un enregistrement d'ici.
struct Tune: Equatable {
    var card = "", title = "", by = "", length = 0.0
    var full = "", bit = "", file = ""
    var playable: Bool { !(full.isEmpty && bit.isEmpty && file.isEmpty) }

    static func of(_ c: Card) -> [Tune] {
        if c.kind == .audio { return [Tune(card: c.id, title: c.name, by: c.author, file: c.media)] }
        guard [.album, .song].contains(c.kind) else { return [] }
        let full = c.lists["full"] ?? [], bits = c.lists["previews"] ?? [], lengths = c.lists["lengths"] ?? [], alone = c.facts["preview"] ?? ""
        var names = c.kind == .song ? [c.name] : c.lists["tracks"] ?? []
        if names.isEmpty, !alone.isEmpty { names = [c.name] }
        func at(_ l: [String], _ i: Int) -> String { l.indices.contains(i) ? l[i] : "" }
        return names.indices.map { i in
            let own = at(bits, i), clock = at(lengths, i)
            return Tune(card: c.id, title: names[i], by: c.author, length: Airwaves.seconds(clock.isEmpty && names.count == 1 ? c.facts["Durée"] ?? "" : clock), full: at(full, i), bit: own.isEmpty && names.count == 1 ? alone : own)
        }
    }
}

/// Un seul lecteur pour les albums, les extraits et les enregistrements. Il survit à la carte qui l'a lancé.
@MainActor @Observable final class Jukebox {
    static let shared = Jukebox()
    private(set) var queue: [Tune] = []
    private(set) var owner = ""
    private(set) var index = 0
    private(set) var playing = false
    /// Le morceau est demandé, mais pas encore là.
    private(set) var waiting = false
    /// Le morceau en cours s'écoute en entier, par le lecteur de YouTube.
    private(set) var whole = false
    private(set) var time = 0.0
    private(set) var length = 0.0
    /// Part du morceau déjà reçue.
    private(set) var loaded = 0.0
    private(set) var radio: Radio?
    var volume: Double { didSet { if volume != oldValue { apply(); if !Self.trial { UserDefaults.standard.set(volume, forKey: "volume") } } } }

    var progress: Double { length > 0 ? min(1, time / length) : 0 }
    var current: Tune? { queue.indices.contains(index) ? queue[index] : nil }
    /// La musique a son lecteur, posé dans un coin. Un enregistrement garde le sien, sur sa propre carte.
    var shown: Bool { current.map { $0.file.isEmpty } ?? false }
    /// Un album retient un numéro qui marche à la place d'un numéro refusé.
    @ObservationIgnored var learn: (_ card: String, _ index: Int, _ id: String) -> Void = { _, _, _ in }

    /// Rien ne vient, ni entier ni extrait : quelqu'un doit le dire.
    @ObservationIgnored var trouble: () -> Void = {}

    @ObservationIgnored private let player = AVPlayer()
    /// YouTube vient de rester muet : on ne le redemande pas à chaque morceau.
    @ObservationIgnored private var deaf = Date.distantPast
    /// Cartes dont on cherche encore les morceaux entiers, et morceau qui attend cette réponse.
    @ObservationIgnored private var expected: Set<String> = []
    @ObservationIgnored private var held = false
    @ObservationIgnored private var refused: Set<String> = []
    @ObservationIgnored private var tries = 0
    @ObservationIgnored private var ended = false
    static let trial = ProcessInfo.processInfo.environment["MIND_SCRIPT"] != nil

    private init() {
        // Un essai joue à peine audible : muet, WebKit endormirait le lecteur.
        volume = Self.trial ? 0.01 : UserDefaults.standard.object(forKey: "volume") as? Double ?? 0.8
        player.volume = Float(volume)
        player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 20), queue: .main) { [weak self] now in
            MainActor.assumeIsolated {
                guard let self, !self.whole, let item = self.player.currentItem, item.duration.isNumeric, item.duration.seconds > 0 else { return }
                self.time = now.seconds; self.length = item.duration.seconds; self.loaded = 1; if self.waiting { self.waiting = false }
            }
        }
        NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { if self?.whole == false { self?.finish() } } }
    }

    // MARK: Commandes

    func toggle(_ card: Card, track: Int? = nil) {
        if owner == card.id, track == nil || track == index { playing ? pause() : resume(); return }
        let list = Tune.of(card)
        guard let first = track ?? list.firstIndex(where: \.playable) ?? (expected.contains(card.id) && !list.isEmpty ? 0 : nil) else { return }
        queue = list; owner = card.id; start(first)
    }
    func pause() { guard playing else { return }; if held { stop(); return }; playing = false; if whole { radio?.pause() } else { player.pause() } }
    func resume() {
        guard current != nil else { return }
        playing = true
        if whole { radio?.resume() } else { player.play() }
    }
    func next() { if let i = queue.indices.first(where: { $0 > index && queue[$0].playable }) { start(i) } else { stop() } }
    /// Le début du morceau d'abord ; un second geste revient au précédent.
    func previous() { if time < 3, let i = queue.indices.last(where: { $0 < index && queue[$0].playable }) { start(i) } else { seek(to: 0) } }
    var hasNext: Bool { queue.indices.contains { $0 > index && queue[$0].playable } }
    func seek(_ p: Double) { seek(to: p * length) }
    func seek(to s: Double) {
        guard length > 0 else { return }
        let t = min(max(0, s), max(0, length - 0.5)); time = t
        if whole { radio?.seek(t) } else { player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
    }
    func nudge(_ s: Double) { seek(to: time + s) }
    func stop() {
        player.pause(); player.replaceCurrentItem(with: nil); radio?.leave(); radio = nil
        queue = []; owner = ""; index = 0; playing = false; waiting = false; whole = false; held = false; time = 0; length = 0; loaded = 0
    }
    /// La carte se referme : un album continue, un extrait ou un enregistrement s'arrête avec elle.
    func leave() { if !whole { stop() } }

    // MARK: Attente

    func expect(_ card: String) { expected.insert(card) }
    /// La recherche des morceaux entiers est finie, qu'elle ait trouvé ou non.
    func arrive(_ card: Card?, _ id: String) {
        expected.remove(id)
        guard owner == id, let card else { return }
        queue = Tune.of(card)
        guard queue.indices.contains(index) else { stop(); return }
        if held { held = false; queue[index].playable ? start(index) : next() }
    }

    // MARK: Lecture

    private func start(_ i: Int, excerpt: Bool = false) {
        guard queue.indices.contains(i) else { stop(); return }
        let t = queue[i]
        index = i; time = 0; loaded = 0; length = t.length; playing = true; waiting = true; ended = false; tries = 0
        if t.full.isEmpty, t.file.isEmpty, expected.contains(owner) { held = true; whole = true; hush(); return }
        held = false
        if !excerpt, !t.full.isEmpty, t.bit.isEmpty || deaf.timeIntervalSinceNow < -120 { player.pause(); player.replaceCurrentItem(with: nil); whole = true; air(t.full); return }
        radio?.pause(); whole = false; length = 0
        let s = t.file.isEmpty ? t.bit : t.file
        guard !s.isEmpty, let url = s.hasPrefix("http") ? URL(string: s) : Store.locate(s, ImageBank.shared.media) else { next(); return }
        player.replaceCurrentItem(with: AVPlayerItem(url: url)); player.play()
        if t.file.isEmpty { Task { try? await Task.sleep(for: .seconds(10)); if current == t, !whole, waiting, playing { stop(); trouble() } } }
    }
    private func hush() { player.pause(); radio?.pause() }
    private func air(_ id: String) {
        let r = radio ?? Radio(volume: volume)
        if radio == nil { radio = r; r.hear = { [weak self] in self?.hear($0) } }
        r.play(id)
    }
    private func hear(_ word: Radio.Word) {
        guard whole, !held else { return }
        switch word {
        case .time(let t, let d, let part):
            if d > 0 { if abs(length - d) > 0.4 { length = d }; time = min(t, d) }
            if abs(loaded - part) > 0.01 { loaded = part }
        case .playing: if waiting { waiting = false }; if !playing { playing = true }
        // Un clic dans l'image met aussi en pause : le bouton doit le savoir.
        case .paused: if playing { playing = false }
        case .buffering: if !waiting { waiting = true }
        case .ended: finish()
        case .refused: Task { await replace() }
        case .lost:
            radio?.leave(); radio = nil; deaf = .now
            if current?.bit.isEmpty == false { excerpt() } else { stop(); trouble() }
        }
    }
    private func finish() { guard !ended else { return }; ended = true; if playing || whole { next() } }
    /// Certains morceaux ne se lisent que chez YouTube. Une autre édition du même fait souvent l'affaire.
    private func replace() async {
        guard let t = current else { return }
        refused.insert(t.full); tries += 1
        let other = tries > 3 ? nil : await Airwaves.song(t.title, t.by, t.length).first { !refused.contains($0.id) }
        // La personne a pu changer de morceau pendant la recherche.
        guard current == t else { return }
        guard let other else { excerpt(); return }
        queue[index].full = other.id; learn(t.card, index, other.id); air(other.id)
    }
    private func excerpt() { if let t = current, !t.bit.isEmpty { start(index, excerpt: true) } else { next() } }
    private func apply() { player.volume = Float(volume); radio?.volume(volume) }
}

/// Le lecteur officiel de YouTube, dans une page sans mémoire. Mind lui parle, il répond : l'heure, l'état, les refus.
/// Ses règles : rester visible, assez grand, et ne rien poser dessus.
@MainActor final class Radio: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    enum Word { case time(Double, Double, Double), playing, paused, buffering, ended, refused, lost }
    let view: WKWebView
    var hear: (Word) -> Void = { _ in }
    private var turn = 0, id = "", ready = false, hold = false, level: Double
    private var home: URL { URL(string: "https://mind.local")! }
    static var source = "https://www.youtube.com/iframe_api"

    init(volume: Double) {
        let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent(); c.mediaTypesRequiringUserActionForPlayback = []
        view = WKWebView(frame: CGRect(x: 0, y: 0, width: 200, height: 200), configuration: c); level = volume
        super.init()
        c.userContentController.add(self, name: "mind"); view.navigationDelegate = self; view.uiDelegate = self
        view.underPageBackgroundColor = .black
    }
    func play(_ id: String) {
        self.id = id; turn += 1; hold = false
        if ready { run("go('\(id)',\(turn))") } else if turn == 1 { open() } else { run("want='\(id)';n=\(turn);hold=0") }
    }
    /// Une pause demandée avant que le morceau ne parte l'attend au départ.
    func pause() { hold = true; run("hold=P&&P.getPlayerState&&P.getPlayerState()==1?0:1;P&&P.pauseVideo&&P.pauseVideo()") }
    func resume() { hold = false; run("hold=0;P&&P.playVideo&&P.playVideo()") }
    func seek(_ s: Double) { run("P&&P.seekTo&&(P.seekTo(\(s),true),setTimeout(tell,60))") }
    func volume(_ v: Double) { level = v; run("V=\(Int((v * 100).rounded()));P&&P.setVolume&&P.setVolume(V)") }
    /// Rend toute la mémoire de la page.
    func leave() {
        hear = { _ in }; view.configuration.userContentController.removeScriptMessageHandler(forName: "mind")
        view.navigationDelegate = nil; view.uiDelegate = nil; view.stopLoading(); view.loadHTMLString("", baseURL: nil); view.removeFromSuperview()
    }
    private func run(_ js: String) { view.evaluateJavaScript(js + ";0") { _, _ in } }
    private func open() {
        ready = false
        view.loadHTMLString("""
        <!doctype html><meta name="referrer" content="strict-origin-when-cross-origin"><style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{border:0;width:100%;height:100%;display:block}</style><div id="p"></div>
        <script>
        let P,beat,V=\(Int((level * 100).rounded())),n=\(turn),want='\(id)',first=want,hold=\(hold ? 1 : 0);
        const say=(k,a=0,b=0,c=0)=>webkit.messageHandlers.mind.postMessage([n,k,a,b,c]);
        const tell=()=>{P&&P.getCurrentTime&&say('t',P.getCurrentTime()||0,P.getDuration()||0,P.getVideoLoadedFraction()||0)};
        const go=(id,turn)=>{n=turn;hold=0;clearInterval(beat);P.loadVideoById(id)};
        function onYouTubeIframeAPIReady(){P=new YT.Player('p',{width:'100%',height:'100%',videoId:first,playerVars:{autoplay:1,controls:0,playsinline:1,rel:0,disablekb:1,fs:0,iv_load_policy:3,origin:'https://mind.local'},events:{
          onReady:()=>{P.setVolume(V);say('r');if(want!=first)P.loadVideoById(want);else if(!hold)P.playVideo()},
          onStateChange:e=>{clearInterval(beat);if(e.data==1&&hold){hold=0;P.pauseVideo();return}if(e.data==1)beat=setInterval(tell,250);tell();say('s',e.data)},
          onError:e=>say('e',e.data)}})}
        </script><script src="\(Self.source)" onerror="say('x')"></script>
        """, baseURL: home)
        // Sans réseau, la page se tait. On n'attend que sa première réponse : une publicité, elle, peut durer.
        let mine = turn
        Task { [weak self] in try? await Task.sleep(for: .seconds(12)); if let self, !self.ready, self.turn >= mine { self.hear(.lost) } }
    }
    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let a = m.body as? [Any], a.count == 5, let n = a[0] as? Int, let what = a[1] as? String else { return }
        func num(_ i: Int) -> Double { (a[i] as? NSNumber)?.doubleValue ?? 0 }
        if what == "r" { ready = true }
        // Une réponse sur le morceau d'avant ne compte plus.
        guard n == turn else { return }
        switch what {
        case "t": hear(.time(num(2), num(3), num(4)))
        case "s": switch Int(num(2)) { case 0: hear(.ended); case 1: hear(.playing); case 2: hear(.paused); case 3: hear(.buffering); default: break }
        case "e": hear(.refused)
        case "x": hear(.lost)
        default: break
        }
    }
    /// Les liens du lecteur s'ouvrent dans le navigateur, jamais à la place de la musique.
    func webView(_ v: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { if let u = a.request.url, u.scheme?.hasPrefix("http") == true { NSWorkspace.shared.open(u) }; return nil }
    func webView(_ v: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard a.targetFrame?.isMainFrame == true, a.navigationType == .linkActivated, let u = a.request.url, u.host() != home.host() else { return .allow }
        NSWorkspace.shared.open(u); return .cancel
    }
    func webViewWebContentProcessDidTerminate(_ v: WKWebView) { turn += 1; open() }
}

struct VideoHero: View {
    let card: Card, size: CGSize
    @State private var on = false
    var body: some View {
        ZStack {
            if on, !card.media.isEmpty { FilmPlayer(url: Store.locate(card.media, ImageBank.shared.media)) }
            else if on, let e = card.facts["embed"], let u = URL(string: e) { LivePage(url: u, embed: true) }
            else { Button(action: start) { Artwork(card: card, size: size).contentShape(.rect) }.buttonStyle(.own).accessibilityLabel("Lire \(card.name)") }
        }
        .frame(width: size.width, height: size.height).background(on ? Color.black : .clear, in: .rect(cornerRadius: 14)).clipShape(.rect(cornerRadius: on ? 14 : 0, style: .continuous))
        .shadow(color: Tint(card).vivid.color.opacity(on ? 0.5 : 0.25), radius: 60).onDisappear { on = false }
    }
    private func start() {
        if card.media.isEmpty, card.facts["embed"] == nil { if let u = URL(string: card.way) { NSWorkspace.shared.open(u) } }
        else { Jukebox.shared.pause(); withAnimation(.easeOut(duration: 0.3)) { on = true } }
    }
}
struct FilmPlayer: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> AVPlayerView { let v = AVPlayerView(); v.controlsStyle = .floating; v.player = AVPlayer(url: url); v.allowsPictureInPicturePlayback = true; if ProcessInfo.processInfo.environment["MIND_SCRIPT"] != nil { v.player?.isMuted = true }; v.player?.play(); return v }
    func updateNSView(_ v: AVPlayerView, context: Context) {}
    static func dismantleNSView(_ v: AVPlayerView, coordinator: ()) { v.player?.pause(); v.player = nil }
}

/// La vraie page, dans une fenêtre sans mémoire : ni cookies, ni historique conservés.
struct LivePage: NSViewRepresentable {
    let url: URL
    var embed = false
    /// La page que l'on regarde, pour en garder le texte tel qu'on le voit.
    static weak var shown: WKWebView?
    func makeNSView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent(); c.mediaTypesRequiringUserActionForPlayback = embed ? [] : .all
        let v = WKWebView(frame: .zero, configuration: c); v.allowsBackForwardNavigationGestures = !embed
        if embed {
            // YouTube refuse la lecture sans page d'origine : on l'intègre dans une page minimale.
            v.loadHTMLString("<style>html,body{margin:0;height:100%;background:#000}iframe{border:0;width:100%;height:100%}</style><iframe src=\"\((url.absoluteString + (url.query == nil ? "?" : "&") + "autoplay=1").replacingOccurrences(of: "\"", with: "%22"))\" allow=\"autoplay; fullscreen; encrypted-media; picture-in-picture\" allowfullscreen referrerpolicy=\"origin\"></iframe>", baseURL: URL(string: "https://mind.local"))
        } else { v.load(URLRequest(url: url)); Self.shown = v }
        return v
    }
    func updateNSView(_ v: WKWebView, context: Context) {}
    static func dismantleNSView(_ v: WKWebView, coordinator: ()) { v.loadHTMLString("", baseURL: nil) }
}
