import AppKit
import AVFoundation

/// Une note de bois à chaque arrivée. Plusieurs d'affilée montent la gamme, et le trackpad répond.
/// La carte audio met parfois une demi-seconde à répondre : elle se réveille sur sa propre file, jamais sur celle de l'écran.
final class Chime: @unchecked Sendable {
    static let shared = Chime()
    private let desk = DispatchQueue(label: "mind.chime", qos: .userInitiated)
    private let engine = AVAudioEngine()
    private var voices: [AVAudioPlayerNode] = [], notes: [AVAudioPCMBuffer] = []
    private var step = 0, last = Date.distantPast
    private var rest: DispatchWorkItem?
    /// Ré majeur pentatonique : aucune suite de ces notes ne sonne faux.
    private static let scale = [587.33, 659.25, 739.99, 880.0, 987.77, 1174.66, 1318.51]

    @MainActor func land(audible: Bool) {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        if audible { desk.async { self.ring() } }
    }
    /// Prépare le son dès que quelque chose arrive, pour qu'il tombe juste.
    func warm() { desk.async { if self.notes.isEmpty { self.build() } } }
    private func ring() {
        let gap = Date().timeIntervalSince(last)
        guard gap > 0.07 else { return }
        step = gap > 1.6 ? 0 : min(step + 1, Self.scale.count - 1); last = Date()
        if notes.isEmpty { build() }
        guard !notes.isEmpty else { return }
        if !engine.isRunning { do { try engine.start() } catch { return } }
        let v = voices[step % voices.count]
        v.stop(); v.scheduleBuffer(notes[step]); v.play()
        // Le son rend la carte audio au système dès que tout est calme.
        rest?.cancel(); let sleep = DispatchWorkItem { [engine] in engine.stop() }
        rest = sleep; desk.asyncAfter(deadline: .now() + 4, execute: sleep)
    }
    private func build() {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1) else { return }
        for _ in 0..<4 { let v = AVAudioPlayerNode(); engine.attach(v); engine.connect(v, to: engine.mainMixerNode, format: format); voices.append(v) }
        notes = Self.scale.compactMap { f in
            let n = 30_870
            guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)), let out = b.floatChannelData?[0] else { return nil }
            b.frameLength = AVAudioFrameCount(n)
            for i in 0..<n {
                let t = Double(i) / 44100, attack = min(1, t / 0.004), end = min(1, Double(n - i) / 2000)
                let wave = sin(2 * .pi * f * t) * exp(-t * 8) + 0.3 * sin(2 * .pi * f * 3.93 * t) * exp(-t * 26) + 0.12 * sin(2 * .pi * f * 0.5 * t) * exp(-t * 11)
                out[i] = Float(wave * attack * end * 0.13)
            }
            return b
        }
    }
}
