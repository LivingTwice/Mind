# Contributing to Mind

*[En français plus bas.](#contribuer-à-mind)*

Thank you for being here. Ideas, bug reports, translations and code are all welcome, in English or in French.

- **A bug or an idea?** [Open an issue](https://github.com/LivingTwice/Mind/issues/new/choose). Please don't attach your library, and check that your screenshots show nothing private.
- **A small fix?** Send a pull request directly.
- **Something bigger?** Open an issue first, so we can agree before you spend time on it.

Before sending code:

1. Build with `./build.sh debug`.
2. Run `./Essais/lancer.sh unites`, plus the tests that touch what you changed (`import`, `duo`, `extension`…). They use disposable libraries and never open yours.
3. Keep test material invented: no real names, addresses or personal files.

A few habits of this code: no external dependency, names in English, comments and interface in French, short sentences that say why rather than what. Whatever leaves the Mac must be necessary, documented, and possible to turn off.

The interface is in French only for now. If you would like to help translate it, open an issue: the texts first need to be moved out of the code.

By contributing, you agree that your work is published under the project's licence, GPL-3.0 or later.

---

# Contribuer à Mind

Merci d'être là. Idées, bugs, traductions et code sont les bienvenus, en français ou en anglais.

- **Un bug ou une idée ?** [Ouvre un ticket](https://github.com/LivingTwice/Mind/issues/new/choose). Ne joins pas ta bibliothèque, et vérifie que tes captures ne montrent rien de privé.
- **Une petite correction ?** Envoie directement une pull request.
- **Quelque chose de plus grand ?** Ouvre d'abord un ticket, pour se mettre d'accord avant d'y passer du temps.

Avant d'envoyer du code :

1. Construis avec `./build.sh debug`.
2. Lance `./Essais/lancer.sh unites`, et les essais qui touchent à ce que tu as changé (`import`, `duo`, `extension`…). Ils se servent de bibliothèques jetables et n'ouvrent jamais la tienne.
3. Garde une matière d'essai inventée : ni vrais noms, ni adresses, ni fichiers personnels.

Quelques habitudes de ce code : aucune dépendance, des noms en anglais, des commentaires et une interface en français, des phrases courtes qui disent pourquoi plutôt que quoi. Ce qui quitte le Mac doit être nécessaire, documenté, et pouvoir se couper.

En contribuant, tu acceptes que ton travail soit publié sous la licence du projet, GPL-3.0 ou ultérieure.
