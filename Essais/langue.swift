// macOS ne garde que les dictionnaires des langues dont il se sert. Les règles de recherche ont besoin du français :
// on le lui demande, et on dit s'il est là. Utile sur un Mac installé dans une autre langue.
import Foundation
import NaturalLanguage

let tagger = NLTagger(tagSchemes: [.lemma])
func here() -> Bool {
    let w = "rêvait"; tagger.string = w; tagger.setLanguage(.french, range: w.startIndex..<w.endIndex)
    return tagger.tag(at: w.startIndex, unit: .word, scheme: .lemma).0?.rawValue == "rêver"
}
if !here() {
    let done = DispatchSemaphore(value: 0)
    NLTagger.requestAssets(for: .french, tagScheme: .lemma) { r, e in print("demande : \(r.rawValue) \(e?.localizedDescription ?? "")"); done.signal() }
    _ = done.wait(timeout: .now() + 90)
}
let ok = here(); print(ok ? "✓ le français est là" : "✗ macOS n’a pas donné le français"); exit(ok ? 0 : 1)
