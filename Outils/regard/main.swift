import CoreML
import Foundation
// Apprend au regard de Mind les mots de son dictionnaire. À relancer quand Glossary.swift ou mots.txt change : voir apprendre.sh.
// apprendre <texte.mlpackage> <tokenizer.json> <mots.txt> <Regard.mots>
let a = CommandLine.arguments
struct Pair: Hashable { let a: String, b: String }
let model = (try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: a[2]))) as! [String: Any])["model"] as! [String: Any]
let vocab = model["vocab"] as! [String: Int]
var ranks: [Pair: Int] = [:]; for (i, x) in (model["merges"] as! [Any]).enumerated() { if let p = x as? [String] { ranks[Pair(a: p[0], b: p[1])] = i } else if let s = x as? String { let p = s.components(separatedBy: " "); ranks[Pair(a: p[0], b: p[1])] = i } }
/// Le texte en numéros, comme le modèle l'a appris : en minuscules, une fin, puis du vide jusqu'à soixante-quatre.
func ids(_ s: String) -> [Int32] {
    var w = s.lowercased().replacingOccurrences(of: " ", with: "\u{2581}").map(String.init)
    while w.count > 1, let best = zip(w, w.dropFirst()).map({ Pair(a: $0, b: $1) }).min(by: { ranks[$0] ?? .max < ranks[$1] ?? .max }), ranks[best] != nil {
        var out: [String] = [], i = 0
        while i < w.count { if i + 1 < w.count, w[i] == best.a, w[i + 1] == best.b { out.append(best.a + best.b); i += 2 } else { out.append(w[i]); i += 1 } }
        w = out
    }
    let out = Array(w.flatMap { p in vocab[p].map { [$0] } ?? p.utf8.compactMap { vocab[String(format: "<0x%02X>", $0)] } }.prefix(63)) + [vocab["<eos>"]!]
    return (out + Array(repeating: vocab["<pad>"]!, count: 64 - out.count)).map(Int32.init)
}
let c = MLModelConfiguration(); c.computeUnits = .cpuAndGPU
let writer = try! MLModel(contentsOf: MLModel.compileModel(at: URL(fileURLWithPath: a[1])), configuration: c)
func vector(_ s: String) -> [Float] {
    let x = try! MLMultiArray(shape: [1, 64], dataType: .int32); for (i, v) in ids(s).enumerated() { x[i] = NSNumber(value: v) }
    let r = try! writer.prediction(from: MLDictionaryFeatureProvider(dictionary: ["input_ids": x])).featureValue(for: "text_embeds")!.multiArrayValue!
    return (0..<r.count).map { r[$0].floatValue }
}
func mean(_ l: [[Float]]) -> [Float] { var s = [Float](repeating: 0, count: l[0].count); for v in l { for i in s.indices { s[i] += v[i] } }; let n = sqrt(s.reduce(0) { $0 + $1 * $1 }); return s.map { $0 / n } }
var asks: [String: [String]] = [:]
for l in try! String(contentsOfFile: a[3], encoding: .utf8).split(separator: "\n") where !l.hasPrefix("#") { let p = l.components(separatedBy: " | "); if p.count == 2 { asks[p[0]] = p[1].components(separatedBy: " ; ") } }
let lost = asks.keys.filter { !$0.hasPrefix("~") && Glossary.book[$0] == nil && Glossary.traits[$0] == nil } + Glossary.traits.keys.filter { asks[$0] == nil }; if !lost.isEmpty { print("sans entrée au dictionnaire, ou sans façon d'être dits :", lost.sorted()) }
let names = Glossary.book.keys.sorted() + Glossary.traits.keys.sorted() + asks.keys.filter { $0.hasPrefix("~") }.sorted()
var raw = Data()
for n in names {
    let plain = n.replacingOccurrences(of: "_other", with: "").replacingOccurrences(of: "_", with: " "), said = asks[n] ?? [plain + (Glossary.book[n]?.family == "chien" && n != "dog" ? " dog" : "")]
    for v in mean(said.map { vector("this is a photo of \($0).") }) { var h = Float16(v); withUnsafeBytes(of: &h) { raw.append(contentsOf: $0) } }
}
// Une ligne de noms, puis les vecteurs à la suite, en demi-précision.
try! (Data((names.joined(separator: " ") + "\n").utf8) + raw).write(to: URL(fileURLWithPath: a[4])); print("\(names.count) mots, \(raw.count / 1024) Ko")
