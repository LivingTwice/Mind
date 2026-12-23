import Foundation
var rng = SystemRandomNumberGenerator(); var bad = 0
func ok(_ c: Bool, _ w: String) { if !c { bad += 1; print("✗", w) } }
func same(_ a: Record, _ b: Record) -> Bool {
  guard a.stamps == b.stamps, a.gone == b.gone else { return false }
  for k in Set(a.fields.keys).union(b.fields.keys) { let x = a.fields[k] ?? .null, y = b.fields[k] ?? .null; if Record.loose.contains(k) ? Set(x.texts) != Set(y.texts) : x != y { return false } }
  return true
}
// Aller-retour d'une vraie carte
var c = Card(.book, "Été"); c.pinned = 1.5; c.look = 3; c.done = true; c.tags = ["a", "b"]; c.facts = ["Année": "1998", "x": "true"]; c.lists = ["l": ["1", "2"]]; c.progress = 0.123456789; c.aspect = 1
ok(Jot.make(Card.self, Jot.fields(c)) == c, "aller-retour d'une carte")
var d = c; d.pinned = nil; var l = Record(id: c.id); l.note(Jot.fields(c), at: 1, optional: ["pinned", "deleted"]); l.note(Jot.fields(d), at: 2, optional: ["pinned", "deleted"])
ok(Jot.make(Card.self, l.fields) == d, "un champ vidé reste vide"); let st = l.stamps; l.note(Jot.fields(d), at: 3, optional: ["pinned", "deleted"]); ok(l.stamps == st, "relire la même carte ne marque rien")
l.fields["futur"] = .text("x"); l.stamps["futur"] = 9; l.note(Jot.fields(d), at: 10); ok(l.fields["futur"] == .text("x"), "champ inconnu gardé")
// Trois Macs, des retouches et des échanges au hasard : tous finissent avec la même chose.
for round in 0..<3000 {
  var macs = (0..<3).map { _ in Record(id: "x") }, clock = 1.0, last: [String: (Double, Jot)] = [:]
  for _ in 0..<Int.random(in: 4...30, using: &rng) {
    let i = Int.random(in: 0..<3, using: &rng)
    if Bool.random(using: &rng) {
      if Int.random(in: 0..<4, using: &rng) > 0 { clock += 1 }
      var f = macs[i].fields
      if Bool.random(using: &rng) { let k = ["title", "memo", "pinned"].randomElement(using: &rng)!; let v: Jot = [.text("v\(Int.random(in: 0..<9, using: &rng))"), .number(Double(Int.random(in: 0..<9, using: &rng)))].randomElement(using: &rng)!
        if f[k] != v { last[k] = (clock, v) }; f[k] = v }
      else { var t = (f["tags"] ?? .null).texts; let e = ["a", "b", "c"].randomElement(using: &rng)!; if t.contains(e) { t.removeAll { $0 == e } } else { t.append(e) }; f["tags"] = .list(t.map(Jot.text)) }
      macs[i].note(f, at: clock)
    } else { let j = Int.random(in: 0..<3, using: &rng); macs[i].merge(macs[j]) }
  }
  let a = macs; var x = a[0]; x.merge(a[1]); x.merge(a[2]); var y = a[2]; y.merge(a[0]); y.merge(a[1]); y.merge(a[0]); var z = a[1]; var t = a[2]; t.merge(a[0]); z.merge(t)
  ok(same(x, y) && same(y, z), "ordre \(round)"); var w = x; w.merge(y); ok(same(w, x), "refaire \(round)")
  if bad > 3 { break }
}
// Deux retouches hors ligne sur des champs différents : les deux restent.
var a = Record(id: "s"); a.note(["title": .text("T"), "members": .list([.text("1")])], at: 1); var b = a
a.note(["title": .text("A"), "members": .list([.text("1"), .text("2")])], at: 5); b.note(["memo": .text("B"), "members": .list([.text("3")])], at: 4); a.merge(b)
ok(a.fields["title"] == .text("A") && a.fields["memo"] == .text("B") && Set(a.fields["members"]!.texts) == ["2", "3"], "retouches croisées")
print(bad == 0 ? "fusion : tout passe" : "\(bad) échecs")
exit(bad == 0 ? 0 : 1)
