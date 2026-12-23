import Foundation
// La plume : typographie à la frappe, titres, collage, lecture du texte écrit.
var bad = 0
func check(_ what: String, _ got: String, _ want: String) { if got == want { print("✓ \(what)") } else { bad += 1; print("✗ \(what)\n    obtenu  \(got.debugDescription)\n    attendu \(want.debugDescription)") } }
let n = "\u{202F}", h = "\u{00A0}"
/// Tape une phrase touche après touche, comme une main.
func type(_ s: String, _ french: Bool = true) -> String {
    let t = NSMutableString()
    for c in s { t.append(String(c)); if let f = Typo.fix(t, at: t.length, typed: String(c), french: french) { t.replaceCharacters(in: f.range, with: f.text) } }
    return t as String
}
check("guillemets", type("Il dit \"bonjour\" et sort."), "Il dit «\(h)bonjour\(h)» et sort.")
check("guillemets espacés à la main", type("\" Bonjour \" dit-il"), "«\(h)Bonjour\(h)» dit-il")
check("citation dans la citation", type("\"\"Oui\" dit-il\""), "«\(h)“Oui” dit-il\(h)»")
check("apostrophe", type("l'eau d'hier, aujourd'hui"), "l’eau d’hier, aujourd’hui")
check("points de suspension", type("Et puis... rien"), "Et puis… rien")
check("ponctuation double", type("Quoi! Vraiment ? Oui; non : peut-être"), "Quoi\(n)! Vraiment\(n)? Oui\(n); non\(h): peut-être")
check("deux points collés", type("Ingrédients: sel"), "Ingrédients\(h): sel")
check("?! ne se sépare pas", type("Quoi?!"), "Quoi\(n)?!")
check("heure et adresse", type("à 12:30 sur https://a.fr/?q=1;b!"), "à 12:30 sur https://a.fr/?q=1;b!")
check("tiret de dialogue", type("-- Viens ici"), "—\(h)Viens ici")
check("incise", type("un mot -- deux -- trois --- fin"), "un mot – deux – trois — fin")
check("flèche", type("a -> b"), "a → b")
check("le séparateur reste", type("---"), "---")
check("code intact", type("`a \"b\" ! c`"), "`a \"b\" ! c`")
check("lien vers une carte intact", type("[[l'eau ?"), "[[l'eau ?")
check("image intacte", type("![](media:a.jpg)"), "![](media:a.jpg)")
check("anglais", type("\"It's fine\", she said; really? Yes: now!", false), "“It’s fine”, she said; really? Yes: now!")
check("pouces", type("un écran de 13\" net"), "un écran de 13\" net")
check("pourcentage", type("50 % de 12 €"), "50\(h)% de 12\(h)€")
check("tâche", type("- [ ] Appeler l'agence !"), "- [ ] Appeler l’agence\(n)!")
check("reprise d'un chapitre", Typo.polish("## L'aube\n\"Déjà ?\" dit-elle...\n```\nlet a = \"b\"\n```\n«\(h)Oui\(h)»", french: true), "## L’aube\n«\(h)Déjà\(n)?\(h)» dit-elle…\n```\nlet a = \"b\"\n```\n«\(h)Oui\(h)»")
let once = Typo.polish("Il dit « oui » ; puis « non » ! Vraiment ?", french: true)
check("reprise deux fois, même résultat", Typo.polish(once, french: true), once)
func act(_ s: String, _ a: Outline.Action, _ r: NSRange = NSRange(location: 0, length: 0)) -> String { Outline.edit(s, r, a)?.applying(to: s) ?? "rien" }
check("titre 1", act("Bonjour", .head(1)), "# Bonjour"); check("titre 3 depuis 1", act("# Bonjour", .head(3)), "### Bonjour"); check("titre retiré", act("## Bonjour", .head(2)), "Bonjour"); check("retour au texte", act("- Bonjour", .head(0)), "Bonjour")
check("mots", "\("L’eau, « le feu » — 12 et l'air…".tally)", "6")
func md(_ h: String) -> String { Paste.markdown(h) ?? "rien" }
check("collage simple", md("<p>Du <b>gras</b>, de l'<i>italique </i>et un <a href=\"https://a.fr/x\">lien</a>.</p><p>Suite</p>"), "Du **gras**, de l'*italique* et un [lien](https://a.fr/x).\nSuite")
check("collage de listes", md("<ul><li>Un</li><li>Deux<ul><li>Deux et demi</li></ul></li></ul><ol><li>A</li><li><p>B</p></li></ol>"), "- Un\n- Deux\n  - Deux et demi\n1. A\n2. B")
check("collage de titres", md("<h1>Grand</h1><h2><b>Moyen</b></h2><blockquote><p>Cité</p></blockquote><hr>"), "# Grand\n## Moyen\n> Cité\n---")
check("collage de Google Docs", md("<b style=\"font-weight:normal;\" id=\"docs-1\"><p><span style=\"font-weight:700\">Fort</span><span style=\"font-weight:400\"> et doux</span></p></b>"), "**Fort** et doux")
check("collage de tableau", md("<table><tr><th>A</th><th>B</th></tr><tr><td>1</td><td>2</td></tr></table>"), "| A | B |\n| --- | --- |\n| 1 | 2 |")
check("collage sans forme", md("<p>Rien de spécial</p>"), "rien"); check("collage d'entités", md("<p><b>Tom &amp; J&eacute;r&ocirc;me</b></p>"), "**Tom & Jérôme**")
check("collage de code", md("<pre><code>let a = 1\n  b</code></pre>"), "```\nlet a = 1\n  b\n```")
check("html", Prose.html("# Titre\nDu **gras *et* italique**, `c<d`.\n- a\n  - b\n- c\n> cité\n---"), "<h1>Titre</h1>\n<p>Du <strong>gras </strong><em><strong>et</strong></em></p>".isEmpty ? "" : "<h1>Titre</h1>\n<p>Du <strong>gras </strong><strong><em>et</em></strong><strong> italique</strong>, <code>c&lt;d</code>.</p>\n<ul><li>a<ul><li>b</li></ul></li><li>c</li></ul>\n<blockquote><p>cité</p></blockquote>\n<hr/>")
check("note de bas de page", "\(Prose.runs("Mot^[Une *note* avec [lien](https://a.fr)] suite").map { $0.note.map { "{\(Prose.plain($0))}" } ?? $0.text })", "\(["Mot", "{Une note avec lien}", " suite"])")
check("étoiles seules", Prose.html("2 * 3 * 4 et a*b*c"), "<p>2 * 3 * 4 et a*b*c</p>")
print(bad == 0 ? "plume : tout passe" : "plume : \(bad) ratés"); exit(bad == 0 ? 0 : 1)
