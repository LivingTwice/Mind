import Foundation
import PDFKit

// Les livres : ce qui entre se range en chapitres, ce qui sort est un vrai livre.
var failed = 0
func check(_ ok: Bool, _ what: String) { print((ok ? "  ✓ " : "  ✗ ") + what); if !ok { failed += 1 } }
func plan(_ s: String) -> [String] { Manuscript.parse(s).leaves.map { "\($0.role.rawValue):\($0.title)" } }
let line = "Le vieux phare n’avait plus de gardien depuis onze ans, et pourtant, chaque soir, la lanterne s’allumait."

print("Faire entrer un texte")
let whole = "# Le Gardien\n\n# Première partie : L’île\n\n## Chapitre 1 : Le quai\n\n\(line)\n\n\(line)\n\n## Chapitre 2 : La lettre\n\n\(line)\n\n# Seconde partie : Le phare\n\n## Chapitre 3\n\n\(line)\n"
check(Manuscript.parse(whole).title == "Le Gardien", "le grand titre seul est celui du livre")
check(plan(whole) == ["part:L’île", "chapter:Le quai", "chapter:La lettre", "part:Le phare", "chapter:"], "parties et chapitres : \(plan(whole))")
check(Manuscript.parse(whole).leaves[1].text == line + "\n" + line, "un paragraphe par ligne, sans blancs entre eux")
check(plan("# Un\n\n\(line)\n\n# Deux\n\n\(line)") == ["chapter:Un", "chapter:Deux"], "deux grands titres font deux chapitres")
check(plan("# Mon livre\n\n## Le début\n\n\(line)\n\n### Un détail\n\n\(line)\n\n## La fin\n\n\(line)") == ["chapter:Le début", "chapter:La fin"], "les intertitres restent dans leur chapitre")
check(plan("# Préface\n\n\(line)\n\n# Prologue\n\n\(line)\n\n# Chapitre I\n\n\(line)\n\n# Remerciements\n\nMerci.") == ["foreword:", "interlude:Prologue", "chapter:", "thanks:"], "préface, prologue et remerciements trouvent leur place")
check(plan("\(line)\n\n\(line)") == ["chapter:"], "un texte sans titre fait un chapitre")
check(plan("# L’art\n\n## Voir\n\n\(line)\n\n## Écouter\n\n\(line)\n\n# La vie\n\n## Dormir\n\n\(line)") == ["part:L’art", "chapter:Voir", "chapter:Écouter", "part:La vie", "chapter:Dormir"], "un titre qui n’ouvre que sur des titres est une partie")
let typed = "Le vieux phare n’avait plus de gardien depuis onze ans, et pour-\ntant, chaque soir, la lanterne s’allumait sans que personne au\nvillage n’en parle jamais à voix haute.\n\nClaire posa sa valise sur le quai et regarda la mer qui montait\ndoucement entre les pierres noires de la jetée."
check(Manuscript.tidy(typed).components(separatedBy: "\n").count == 2 && Manuscript.tidy(typed).contains("pourtant"), "les lignes coupées à la machine se recollent")
let verse = "Homme libre, toujours\ntu chériras la mer\n\nLa mer est ton miroir\ntu contemples ton âme"
check(Manuscript.tidy(verse) == verse, "les vers gardent leurs strophes")
check(Manuscript.tidy("\(line)\n\n\(line)\n\n\(line)\n\n\(line)\n\n\(line)\n\n\n\(line)").contains("\n---\n"), "un blanc plus large devient un changement de scène")

print("D’une note à un ouvrage, et retour")
let notes: [(String, String)] = [("", "# Les villes\nUn mot d’entrée.\n\n## Introduction\nL’eau.^[Une note.]\n\n## Les crues\n### Mesurer\nOn mesure.\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n: Un tableau\n\n## Conclusion\nFin."), ("Sans titre dedans", "Une ligne.\nUne autre.\n\n- un\n- deux"), ("", "Une seule phrase."), ("", ""), ("Titre", "## Un\nA.\n## Deux\nB."), ("", "# Un\nA.\n# Deux\nB."), ("", "```\nlet a = 1\n\n\nlet b = 2\n```\n\n\n\nAprès un grand blanc.")]
for (t, x) in notes {
    for f in Form.allCases {
        let m = Manuscript.made(f, title: t, text: x), r = m.book.back(m.title), same = r.title == t && r.text == x, short = String(x.prefix(14)).replacingOccurrences(of: "\n", with: "⏎")
        check(same, "\(f.one), « \(short) » : la note revient au signe près" + (same ? "" : ", or voici « \(r.text) »"))
    }
}
var turned = Manuscript.made(.memoir, title: "", text: notes[0].1); check(turned.title == "Les villes", "le grand titre nomme l’ouvrage")
let filled: [Manuscript.Leaf.Role] = turned.book.live.filter { !$0.text.isEmpty }.map(\.role); check(filled == [.foreword, .introduction, .chapter, .conclusion], "chaque titre trouve son rôle : \(turned.book.live.map(\.role.rawValue))")
let crue = turned.book.leaves.firstIndex { $0.title == "Les crues" }!; turned.book.leaves[crue].text += "\nUn ajout."; let grown = turned.book.back(turned.title)
check(grown.text == notes[0].1.replacingOccurrences(of: ": Un tableau", with: ": Un tableau\n\nUn ajout."), "un ajout s’y glisse, le reste ne bouge pas : \(grown.text)")
let husk = turned.book.husk; check(husk.live.allSatisfy(\.text.isEmpty), "sous la note, la fiche attend sans le texte")
for f in Form.allCases { var x = turned.book; x.become(f); check(x.whole.contains("Un ajout.") && x.whole.contains("Un mot d’entrée.") && x.live.allSatisfy { f.holds($0.role) }, "\(f.one) garde tout le texte") }

print("Le plan")
var b = Manuscript.fresh(); let first = b.live[0].id; let second = b.add(.chapter, "Deux", "un deux trois", after: first); _ = b.add(.dedication, "", "À toi"); _ = b.add(.thanks, "", "Merci")
check(b.live.map(\.role) == [.dedication, .chapter, .chapter, .thanks], "la dédicace se range devant, les remerciements derrière")
check(b.number(second) == 2, "les seuils ne comptent pas parmi les chapitres")
b.here = second; let cut = b.split(second, at: 7); check(cut != nil && b.leaf(second)?.text.isEmpty == false, "un chapitre se coupe"); _ = b.merge(cut ?? ""); check(b.leaf(second)?.text.words.joined(separator: " ") == "un deux trois", "et se recolle")
let kept = try! JSONDecoder().decode(Manuscript.self, from: JSONEncoder().encode(b)); check(kept == b, "un livre gardé se relit à l’identique")

print("Composer")
var m = Manuscript.fresh(); m.leaves = Manuscript.parse(whole).leaves; m.leaves[1].text = Array(repeating: line + "^[Une note.] " + line, count: 40).joined(separator: "\n") + "\n---\n" + line; m.leaves.append(.init(.chapter, "La suite", Array(repeating: line, count: 90).joined(separator: "\n"))); m.year = "2026"
for style in Manuscript.Shape.styles.map(\.id) {
    m.shape.adopt(style); let strict = ["academique", "revue", "rapport"].contains(style); m.shape.trim = strict ? "a4" : "roman"; let s = Setter(Edition(title: "Le Gardien", author: "Camille Aubin", book: m)), d = s.pdf(.reading), p = PDFDocument(data: d)
    check(p != nil && p!.pageCount == s.pages.count && (!m.shape.duplex || s.pages.count % 2 == 0) && s.pages.count > (strict ? 4 : 12), "\(style) : \(s.pages.count) pages")
    let words = (p?.string ?? "").folded.words
    check(words.filter { $0 == "lanterne" }.count == 173, "\(style) : aucun paragraphe perdu, \(words.filter { $0 == "lanterne" }.count) sur 173")
    check(p?.outlineRoot?.numberOfChildren == 2, "\(style) : le sommaire du PDF suit les parties")
    if m.shape.recto { check(s.entries.filter { e in m.leaf(e.id)?.role == .part }.allSatisfy { $0.page % 2 == 1 }, "\(style) : les parties s’ouvrent à droite") }
}
let t0 = Date(); m.leaves = (0..<60).map { .init(.chapter, "Chapitre \($0)", Array(repeating: line + " " + line, count: 55).joined(separator: "\n")) }; let big = Setter(Edition(title: "Long", author: "", book: m)); big.compose()
print("    \(m.words) mots, \(big.pages.count) pages en \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
check(Date().timeIntervalSince(t0) < 8, "un gros roman se compose en quelques secondes")

print(failed == 0 ? "Tout est bon." : "\(failed) à revoir."); exit(failed == 0 ? 0 : 1)
