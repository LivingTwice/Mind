import SwiftUI
import VisionKit
import Vision

/// Les mots d'une image : là où se trouve celui que l'on cherche, et tout le texte à prendre.
struct ImageWords: View {
    let card: Card
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var spots: [CGRect] = []
    @State private var lit = false
    @State private var chosen = ""
    private var live: Bool { model.wording }

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                if !spots.isEmpty, !live {
                    // Le reste de l'image recule d'un ton : le mot trouvé saute aux yeux.
                    Canvas { c, size in
                        var p = Path(CGRect(origin: .zero, size: size)); for r in spots { p.addRoundedRect(in: Self.place(r, size), cornerSize: CGSize(width: 5, height: 5)) }
                        c.fill(p, with: .color(.black.opacity(0.42)), style: FillStyle(eoFill: true))
                    }
                    .opacity(lit ? 1 : 0).allowsHitTesting(false)
                    ForEach(Array(spots.enumerated()), id: \.offset) { i, r in
                        let q = Self.place(r, g.size)
                        RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.flame, lineWidth: 2.5).frame(width: q.width, height: q.height).scaleEffect(lit || calm ? 1 : 1.5).opacity(lit ? 1 : 0).offset(x: q.minX, y: q.minY)
                            .animation(.settle.delay(0.06 * Double(min(i, 8))), value: lit)
                    }
                    .allowsHitTesting(false)
                }
                if live { LiveText(url: model.store.file(card.media.isEmpty ? card.cover : card.media)) { chosen = $0 } }
            }
        }
        .task(id: card.id + model.query.text) { await seek() }
        .onDisappear { model.wording = false }
        .overlay(alignment: .bottom) { if live { bar.padding(.bottom, 18).transition(.opacity.combined(with: .move(edge: .bottom))) } }
    }
    private var bar: some View {
        HStack(spacing: 4) {
            Button { let t = chosen.clean.isEmpty ? model.store.body(card.id).ocr : chosen; model.copy(t); model.say(chosen.clean.isEmpty ? "Tout le texte est copié." : "Copié.") } label: { Label(chosen.clean.isEmpty ? "Copier tout" : "Copier", systemImage: "doc.on.doc").padding(.horizontal, 13).frame(height: 32).contentShape(.capsule) }
            Button { model.highlight(chosen, in: card) } label: { Label("Garder ce passage", systemImage: "highlighter").padding(.horizontal, 13).frame(height: 32).contentShape(.capsule) }.disabled(chosen.clean.count < 2).opacity(chosen.clean.count < 2 ? 0.4 : 1)
            Button { withAnimation(.settle) { model.wording = false } } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).frame(width: 32, height: 32).contentShape(.circle) }.help("Revenir à l’image")
        }
        .buttonStyle(.pill).font(.label(12.5, .semibold)).foregroundStyle(Color.ink).padding(5).glassEffect(.regular, in: .capsule)
    }
    static func place(_ r: CGRect, _ s: CGSize) -> CGRect { CGRect(x: r.minX * s.width, y: r.minY * s.height, width: r.width * s.width, height: r.height * s.height).insetBy(dx: -5, dy: -4) }
    private func seek() async {
        spots = []; lit = false
        let traces = model.sought; guard !traces.isEmpty, !model.store.body(card.id).ocr.isEmpty else { return }
        let url = model.store.file(card.media.isEmpty ? card.cover : card.media)
        let found = await Task.detached(priority: .userInitiated) { Eye.places(traces, in: url) }.value
        guard !Task.isCancelled, !found.isEmpty else { return }
        spots = found; model.seen = found.count; try? await Task.sleep(for: .milliseconds(60)); withAnimation(calm ? nil : .glide) { lit = true }
        // Le repère s'efface de lui-même : on est venu pour l'image.
        try? await Task.sleep(for: .seconds(4.5)); guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.7)) { lit = false }
    }
}

/// Le texte d'une image se choisit à la souris, comme dans Photos.
struct LiveText: NSViewRepresentable {
    let url: URL, said: (String) -> Void
    @MainActor final class Ear: NSObject, @preconcurrency ImageAnalysisOverlayViewDelegate {
        var said: (String) -> Void = { _ in }, work: Task<Void, Never>?
        func textSelectionDidChange(_ v: ImageAnalysisOverlayView) { said(v.selectedText) }
    }
    func makeCoordinator() -> Ear { Ear() }
    func makeNSView(context: Context) -> ImageAnalysisOverlayView {
        let v = ImageAnalysisOverlayView(); v.preferredInteractionTypes = .textSelection; v.isSupplementaryInterfaceHidden = true; v.delegate = context.coordinator; context.coordinator.said = said
        context.coordinator.work = Task { [url] in
            guard ImageAnalyzer.isSupported, let a = try? await ImageAnalyzer().analyze(imageAt: url, orientation: .up, configuration: .init([.text])), !Task.isCancelled else { return }
            v.analysis = a
        }
        return v
    }
    func updateNSView(_ v: ImageAnalysisOverlayView, context: Context) { context.coordinator.said = said }
    static func dismantleNSView(_ v: ImageAnalysisOverlayView, coordinator: Ear) { coordinator.work?.cancel(); v.delegate = nil }
}

extension Eye {
    /// Où ces mots se trouvent dans l'image, entre 0 et 1 depuis le coin haut gauche. D'abord l'image entière, puis de plus près si rien ne ressort.
    static func places(_ traces: [Recall.Trace], in url: URL) -> [CGRect] {
        guard let image = thumbnail(url, 3600) else { return [] }
        let whole = spots(traces, image, CGRect(x: 0, y: 0, width: 1, height: 1)); if !whole.isEmpty { return whole }
        let n = image.height > image.width * 3 ? 6 : 3, tall = image.height / n, lap = tall / 6; var out: [CGRect] = []
        for i in 0..<n {
            let y = max(0, i * tall - lap), h = min(image.height - y, tall + 2 * lap); guard let part = image.cropping(to: CGRect(x: 0, y: y, width: image.width, height: h)) else { continue }
            for r in spots(traces, part, CGRect(x: 0, y: Double(y) / Double(image.height), width: 1, height: Double(h) / Double(image.height))) where !out.contains(where: { $0.intersects(r) }) { out.append(r) }
        }
        return out
    }
    private static func spots(_ traces: [Recall.Trace], _ image: CGImage, _ frame: CGRect) -> [CGRect] {
        let r = VNRecognizeTextRequest(); r.recognitionLevel = .accurate; r.recognitionLanguages = ["fr-FR", "en-US"]; r.automaticallyDetectsLanguage = true; r.usesLanguageCorrection = true
        try? VNImageRequestHandler(cgImage: image).perform([r])
        return (r.results ?? []).flatMap { o -> [CGRect] in
            guard let t = o.topCandidates(1).first, let e = Recall.excerpt(t.string, traces, reach: .max) else { return [] }
            return e.marks.compactMap { m in
                guard let q = Range(NSRange(m), in: t.string), let b = try? t.boundingBox(for: q)?.boundingBox else { return nil }
                return CGRect(x: frame.minX + b.minX * frame.width, y: frame.minY + (1 - b.maxY) * frame.height, width: b.width * frame.width, height: b.height * frame.height)
            }
        }
    }
}
