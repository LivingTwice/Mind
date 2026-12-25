<p align="center"><img src="docs/icon.png" width="112" alt="L'icône de Mind : un petit m blanc sur fond orange"></p>

<h1 align="center">Mind</h1>

<p align="center"><b>Une mémoire visuelle pour ton Mac. Hors ligne, gratuite, open source.</b><br>
Garde images, articles, livres, albums, lieux et idées. Retrouve-les sans jamais rien ranger.</p>

<p align="center"><a href="https://github.com/LivingTwice/Mind/releases/latest"><b>Télécharger Mind</b></a> · <a href="README.md">Read in English</a> · <a href="docs/guide.md">Guide complet</a></p>

<p align="center">
  <img src="docs/screenshots/library.webp" alt="La bibliothèque de Mind : un champ de recherche au-dessus d'un mur de cartes, avec un vinyle, une photo de montagne, un vers, un livre, une affiche de film, une palette et une liste">
</p>
<p align="center"><sub>Chaque contenu devient un objet : un disque dans sa pochette, un livre relié, une affiche, un nuancier. Sans couverture, Mind en dessine une.</sub></p>

> Mind demande un Mac Apple silicon et macOS 26. L'interface est en français.

## Pourquoi Mind existe

[mymind](https://mymind.com) a montré à quel point un endroit privé et beau, pour tout ce qu'on veut retenir, peut faire du bien. C'est aussi un abonnement payant, et tout le monde ne peut pas se l'offrir.

**Mind ne cherche pas à remplacer mymind.** Elle propose une autre porte d'entrée, à celles et ceux qui ne peuvent pas payer, ou qui veulent que tout reste sur leur ordinateur : gratuite, hors ligne, avec un code que chacun peut lire.

mymind a de vrais avantages, et reste le meilleur choix pour beaucoup de monde :

| | mymind | Mind |
|---|---|---|
| **Où ça marche** | Web, iPhone, Android, Mac, extensions de navigateur | Une app Mac, avec une extension pour Chrome, Edge, Arc et Brave |
| **Sur ton téléphone** | Oui, avec des apps toujours synchronisées | Non |
| **Pour commencer** | Un compte, et tout est là sur chaque appareil | Télécharger, autoriser l'app dans les réglages, avoir un Mac récent |
| **Qui s'en occupe** | Une petite équipe dédiée, financée par ses membres | Un projet personnel, amélioré quand le temps le permet |
| **Où vivent tes affaires** | Sur leurs serveurs, en privé et sans publicité | Sur ton Mac, et dans ton propre iCloud Drive si tu l'utilises |
| **Sans connexion** | Construit autour d'un service en ligne | Tout ce que tu as gardé est là |
| **Prix** | [Abonnement](https://mymind.com/pricing) | Gratuit, GPL-3.0 |

Si tu peux t'offrir mymind et que tu veux ta mémoire dans ta poche, va soutenir les personnes qui la font. Si tu l'utilises déjà, Mind sait importer son export CSV.

<sub>Mind est un projet indépendant, sans lien avec mymind, inc., qui ne l'a ni approuvé ni soutenu. « mymind » est leur nom, cité ici uniquement pour parler de leur produit. Comparaison écrite en décembre 2026 : leur site dit ce qui est à jour.</sub>

## Ce qu'elle fait

- **Garder n'importe quoi, de n'importe où.** Dépose, colle, passe par le menu Partager, par l'extension du navigateur ou par un raccourci dans n'importe quelle app : `⌃⌥M` ouvre une petite barre, `⌃⌥G` garde ce qui est sélectionné, `⌃⌥S` garde un morceau d'écran.
- **Ne jamais ranger.** Titres, tags et résumés se trouvent sur le Mac. Les images sont reconnues (sujet, matière, style, lieux et œuvres célèbres), et le texte qu'elles contiennent se cherche.
- **Des fiches produit.** Un objet vu en ligne arrive détouré, son prix sur une étiquette, avec sa marque et sa matière.
- **Chercher comme on pense.** Des mots, des couleurs (`bleu`), des types (`livres`), des tags (`#voyage`), des moments (`hier`, `il y a deux semaines`, `été 2024`). Les fautes sont pardonnées, et `-` exclut.
- **Lire.** Les articles gardés, sans encombrement, les livres EPUB et PDF, le surlignage, la lecture à voix haute.
- **Écrire.** Des notes qui se mettent en forme seules, liées entre elles. Toute note peut devenir un livre, une thèse ou un rapport : chapitres, sources dans dix styles de citation, vraies pages composées, couverture.
- **Même vibe.** À partir d'une image, un mur de tout ce qui lui ressemble.
- **Sérendipité.** Une promenade calme dans ce qu'on avait oublié.
- **Partir quand on veut.** PDF, Word, EPUB, Markdown, LaTeX, CSV, JSON, BibTeX. Tes fichiers d'origine ne sont jamais enfermés.

## Un tour rapide

<table>
  <tr>
    <td width="50%" valign="top"><img src="docs/screenshots/album.webp" alt="Une carte d'album : le disque sort de sa pochette, la liste des morceaux à droite"><br><b>Un album</b> sort de sa pochette, ses morceaux à côté.</td>
    <td width="50%" valign="top"><img src="docs/screenshots/reader.webp" alt="Un article ouvert, avec un court résumé, des tags et des couleurs à droite"><br><b>Un article</b>, net et gardé pour de bon, avec un court résumé, des tags et ses couleurs.</td>
  </tr>
  <tr>
    <td valign="top"><img src="docs/screenshots/same-vibe.webp" alt="Le mur Même vibe : une plage au lever du jour entourée d'images aux teintes voisines"><br><b>Même vibe</b> : par ambiance, couleurs ou sujet, calculé sur le Mac.</td>
    <td valign="top"><img src="docs/screenshots/serendipity.webp" alt="Sérendipité : une route du désert au centre, deux cartes floues de chaque côté, et deux boutons, laisser partir ou garder"><br><b>Sérendipité</b> : les vieilles cartes reviennent une à une. Garde-les ou laisse-les partir.</td>
  </tr>
  <tr>
    <td valign="top"><img src="docs/screenshots/write.webp" alt="Le bureau d'écriture : les chapitres à gauche, la page en cours au centre"><br><b>Écrire un livre</b> : le plan à gauche, la page au centre, les notes dans le texte.</td>
    <td valign="top"><img src="docs/screenshots/book.webp" alt="Le même livre en pages composées, deux pages en regard avec lettrines et numéros"><br><b>Le même livre</b>, composé, prêt pour le PDF, l'imprimeur, Word ou l'EPUB.</td>
  </tr>
  <tr>
    <td valign="top"><img src="docs/screenshots/export.webp" alt="Le panneau d'export : l'aperçu d'une recette et le choix des formats"><br><b>Exporter</b> montre le résultat avant de l'écrire.</td>
    <td valign="top"><img src="docs/screenshots/library-dark.webp" alt="La bibliothèque en mode sombre"><br><b>Le mode sombre</b>, éclairé par tes propres cartes.</td>
  </tr>
</table>

## Installer

1. Télécharge **`Mind-2.1.dmg`** depuis la [dernière version](https://github.com/LivingTwice/Mind/releases/latest), ouvre-le et glisse Mind dans Applications.
2. Ouvre Mind. macOS la bloque la première fois, car elle n'est pas notariée : il faut pour cela un compte développeur Apple payant.
3. Va dans **Réglages Système › Confidentialité et sécurité**, descends, et clique sur **Ouvrir quand même**.

Tu préfères ne pas te fier à un téléchargement ? [Construis-la toi-même](#construire-depuis-le-code) : une commande, aucune dépendance.

Bon à savoir :

- À la première ouverture, une visite de deux minutes montre l'essentiel. Elle reste ensuite dans **Aide › Visite guidée**.
- Les tags et les résumés sont au mieux avec Apple Intelligence allumé. Sans lui, des règles plus simples prennent le relais.
- Une fois dans Applications, Mind s'éveille avec le Mac et attend dans la barre des menus. `⌥⌘Q` l'arrête complètement, et Réglages › Partout coupe ce comportement.
- Après une mise à jour, macOS peut redemander les autorisations déjà données.

## Tes données restent chez toi

Pas de compte, pas de serveur, pas de statistiques, pas de publicité. Tout est dans `~/Library/Application Support/Mind` et marche sans connexion. Le code est public pour que chacun puisse le vérifier. Voici ce qui peut quitter ton Mac :

| Quoi | Quand | Comment l'éviter |
|---|---|---|
| **Les pages que tu gardes** | Mind ouvre leur adresse pour les enregistrer | N'arrive que si tu gardes un lien |
| **Un titre, un auteur, un ISBN, une adresse** | Allumé au départ : pour compléter une fiche dans des catalogues publics (Wikipédia, Open Library, Apple, MusicBrainz, YouTube Music pour les morceaux d'un album, Plans pour les lieux…) | Réglages › Esprit › « Compléter en ligne » |
| **Quelques mots de recherche** | Seulement si tu cherches une couverture, une citation ou quelque chose de proche | Le même réglage |
| **L'écoute d'un album** | Seulement quand tu lances la lecture, par le lecteur de YouTube | Ne pas lancer la lecture |
| **Ta bibliothèque** | Allumé au départ si iCloud Drive est actif : pour passer d'un de tes Macs à l'autre, par ton propre iCloud | Réglages › iCloud |
| **Des extraits, à DeepSeek** | Éteint au départ : une IA en ligne facultative, avec ta propre clé | La laisser éteinte. [Ce qui part](docs/guide.md#tes-données) |

Tes images ne sont jamais envoyées pour être reconnues : cela se passe sur le Mac, sauf si tu allumes DeepSeek *et* son option séparée pour les images.

## Construire depuis le code

Il faut Xcode 26 sur un Mac Apple silicon. Il n'y a aucune dépendance.

```bash
git clone https://github.com/LivingTwice/Mind.git
cd Mind
./build.sh
```

La première construction télécharge le modèle qui reconnaît les images (184 Mo) depuis Hugging Face et vérifie son empreinte. `Mind.app` apparaît ensuite dans le dossier. `./build.sh installer` la place aussi dans `~/Applications`.

Pour ouvrir le projet dans Xcode, lance d'abord une fois `./Outils/regard/telecharger.sh`.

```bash
./Essais/lancer.sh unites   # les règles seules, rapide
./Essais/lancer.sh          # tout, sur des bibliothèques jetables : la tienne n'est jamais ouverte
```

Le détail des dossiers et de chaque fonction est dans le [guide complet](docs/guide.md). Idées, bugs et traductions sont les bienvenus : voir [CONTRIBUTING.md](CONTRIBUTING.md). Pour un problème de sécurité : [SECURITY.md](SECURITY.md).

## Licence

Mind est un logiciel libre, sous **licence publique générale GNU**, version 3 ou, à ton choix, toute version ultérieure. Voir [`LICENSE`](LICENSE).

Le modèle qui reconnaît les images est SigLIP 2, de Google (Apache 2.0). Les photos d'exemple viennent d'Unsplash. Le détail est dans [`THIRD_PARTY.md`](THIRD_PARTY.md).
