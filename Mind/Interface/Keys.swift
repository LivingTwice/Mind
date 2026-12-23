import SwiftUI

/// Tout ce que le clavier et la recherche savent faire, sur une seule feuille.
struct KeysView: View {
    @Environment(Model.self) private var model
    private let left: [(String, [(String, String)])] = [
        ("Garder", [("⌃⌥M", "La barre, depuis n’importe où"), ("⌃⌥G", "Garder ce qui est sélectionné"), ("⌃⌥S", "Garder un morceau d’écran"), ("⌘N", "Nouvelle note"), ("⌥⌘N", "Créer un livre, un lieu…"), ("⇧⌘N", "Écrire en grand"), ("⌘V", "Garder le presse-papiers"), ("⇧⌘K", "Trouver un livre, un film"), ("⇧⌘J", "Chercher une citation"), ("⌘O", "Garder des fichiers"), ("⇧⌘E", "Exporter ; dans le navigateur, cueillir")]),
        ("Se déplacer", [("⌘1  2  3", "Tout, Espaces, Sérendipité"), ("← →", "Carte précédente, suivante"), ("Espace", "Refermer une carte"), ("⇧⌘R", "Lire en grand"), ("⌥⌘V", "Même vibe"), ("⌥⌘G", "Passages gardés"), ("⌥⌘T", "Tâches"), ("⇧⌘T", "Prendre le texte d’une image"), ("Échap", "Revenir d’un cran"), ("⌘Q", "Fermer, Mind reste là"), ("⌥⌘Q", "Quitter complètement")]),
        ("Écouter", [("Espace", "Pause, lecture"), ("⌥ ← →", "Reculer, avancer de 5 s"), ("⌥⌘ ← →", "Morceau précédent, suivant")]),
        ("Clic droit", [("L  E  P", "Lire, en tête, proches"), ("T", "Ajouter un tag"), ("A  V", "À lire, lu"), ("⌘A", "Tout sélectionner")]),
    ]
    private let right: [(String, [(String, String)])] = [
        ("Chercher", [("A à Z", "Taper, tout simplement"), ("« la nuit »", "Ces mots, dans cet ordre"), ("bleu", "Une couleur, ou son code"), ("livres", "Un type de contenu"), ("#voyage", "Un tag"), ("novembre", "Un moment"), ("-livres", "Tout sauf cela")]),
        ("Écrire", [("/", "Titre, liste, tâche, tableau, image"), ("[[", "Lier une autre carte"), ("⌘B  ⌘I", "Gras, italique"), ("⌥⌘1  2  3", "Titre, intertitre, petit titre"), ("⌘F  ⌘G", "Chercher, puis le suivant"), ("⌘↩", "Garder la note"), ("⇧⌘F", "Mode concentration")]),
        ("Un livre, un mémoire", [("/ mémoire", "En faire un ouvrage"), ("[@", "Citer une source"), ("[#", "Renvoyer à une figure"), ("⇧⌘↩", "Nouveau chapitre"), ("⌃⌘ ↑ ↓", "Chapitre précédent, suivant"), ("⇧⌘P", "Feuilleter les vraies pages"), ("⌃⌘S", "Montrer ou cacher le plan")]),
        ("Lire", [("↩", "Ouvrir le livre"), ("←  →", "Tourner la page"), ("T", "Le sommaire"), ("⌘F", "Chercher dans le livre"), ("⌫", "Revenir d’où l’on vient")]),
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack(alignment: .firstTextBaseline) {
                Text("Raccourcis et astuces").font(.voice(30, .medium).italic()).foregroundStyle(Color.ink)
                Spacer()
                Button { model.panel = nil } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.soft).frame(width: 30, height: 30).background(Color.wash, in: .circle) }.buttonStyle(.word).accessibilityLabel("Fermer")
            }
            // Quatre colonnes quand la fenêtre le permet, trois sinon, et la feuille défile plutôt que de déborder.
            ViewThatFits(in: [.horizontal, .vertical]) {
                HStack(alignment: .top, spacing: 30) { column([left[0], left[3]]); column([left[1], left[2]]); column([right[1], right[2]]); column([right[0], right[3]]) }.frame(width: 1190)
                three
                ScrollView { three }.scrollBounceBehavior(.basedOnSize).frame(width: 940)
                ScrollView { HStack(alignment: .top, spacing: 44) { column(left); column(right) } }.scrollBounceBehavior(.basedOnSize).frame(minWidth: 600, maxWidth: 940)
            }
        }
        .fixedSize(horizontal: true, vertical: false).padding(34)
    }
    private var three: some View { HStack(alignment: .top, spacing: 34) { column([left[0], right[1]]); column([left[1], right[0]]); column([right[2], right[3], left[2], left[3]]) }.frame(width: 940) }
    private func column(_ groups: [(String, [(String, String)])]) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(groups, id: \.0) { name, rows in
                VStack(alignment: .leading, spacing: 11) {
                    Text(name).font(.voice(15).italic()).foregroundStyle(Color.soft)
                    ForEach(rows, id: \.1) { key, what in
                        HStack(spacing: 12) {
                            Text(key).font(.label(12, .semibold)).foregroundStyle(Color.ink).padding(.horizontal, 9).padding(.vertical, 4).background(Color.wash, in: .rect(cornerRadius: 7, style: .continuous)).frame(width: 86, alignment: .leading)
                            Text(what).font(.label(13)).foregroundStyle(Color.ink.opacity(0.85))
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
