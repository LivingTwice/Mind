import Foundation

/// Tout ce qu'une carte peut être. La nature d'une carte décide de l'objet qui la représente.
enum Kind: String, Codable, CaseIterable, Identifiable {
    case note, quote, highlight, image, screenshot, palette
    case article, site, recipe, product, place, post
    case book, album, song, playlist, podcast, film, series, video
    case repo, code, app, game
    case pdf, audio, document, manuscript

    var id: String { rawValue }

    var label: String {
        switch self {
        case .note: "Note"
        case .quote: "Citation"
        case .highlight: "Extrait"
        case .image: "Image"
        case .screenshot: "Capture"
        case .palette: "Palette"
        case .article: "Article"
        case .site: "Site"
        case .recipe: "Recette"
        case .product: "Produit"
        case .place: "Lieu"
        case .post: "Post"
        case .book: "Livre"
        case .album: "Album"
        case .song: "Single"
        case .playlist: "Playlist"
        case .podcast: "Podcast"
        case .film: "Film"
        case .series: "Série"
        case .video: "Vidéo"
        case .repo: "Dépôt"
        case .code: "Code"
        case .app: "App"
        case .game: "Jeu"
        case .pdf: "PDF"
        case .audio: "Son"
        case .document: "Document"
        case .manuscript: "Manuscrit"
        }
    }

    var plural: String {
        switch self {
        case .pdf: "PDF"
        case .code: "Code"
        case .game: "Jeux"
        case .place: "Lieux"
        default: label + "s"
        }
    }

    var symbol: String {
        switch self {
        case .note: "note.text"
        case .quote: "quote.opening"
        case .highlight: "highlighter"
        case .image: "photo"
        case .screenshot: "macwindow.on.rectangle"
        case .palette: "swatchpalette"
        case .article: "text.justifyleft"
        case .site: "safari"
        case .recipe: "fork.knife"
        case .product: "bag"
        case .place: "mappin.and.ellipse"
        case .post: "bubble.left"
        case .book: "book.closed"
        case .album: "opticaldisc"
        case .song: "music.note"
        case .playlist: "recordingtape"
        case .podcast: "mic"
        case .film: "film"
        case .series: "tv"
        case .video: "play.rectangle"
        case .repo: "arrow.trianglehead.branch"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .app: "app.dashed"
        case .game: "gamecontroller"
        case .pdf: "doc.richtext"
        case .audio: "waveform"
        case .document: "doc"
        case .manuscript: "text.book.closed"
        }
    }

    /// Libellés « à faire » et « fait » quand la carte se consomme.
    var progress: (todo: String, done: String)? {
        switch self {
        case .article, .book, .pdf, .document: ("À lire", "Lu")
        case .film, .series, .video: ("À voir", "Vu")
        case .album, .song, .playlist, .podcast: ("À écouter", "Écouté")
        case .recipe: ("À cuisiner", "Cuisiné")
        case .product: ("Envie", "Acheté")
        case .place: ("À visiter", "Visité")
        case .game: ("À jouer", "Joué")
        default: nil
        }
    }

    /// Les objets posés directement sur la toile, sans carte autour.
    var isObject: Bool {
        [.book, .album, .song, .playlist, .podcast, .film, .series, .pdf, .manuscript].contains(self)
    }
    var isWriting: Bool { [.note, .quote, .highlight, .code].contains(self) }
    /// Ce qui s'ouvre sur une feuille à lire ou à écrire, plutôt qu'en objet.
    var isSheet: Bool { isWriting || [.article, .recipe, .post, .repo, .audio].contains(self) }
    var isPicture: Bool { [.image, .screenshot].contains(self) }
    /// Ce qui se choisit d'abord à l'œil.
    var isSeen: Bool { isPicture || [.palette, .product].contains(self) }
    /// Titre superflu dans la grille quand le mode minimaliste est actif.
    var speaksForItself: Bool {
        isPicture || [.book, .album, .song, .film, .series, .podcast, .product, .video, .palette, .playlist, .app].contains(self)
    }

    /// Cartes dont le texte se lit dans Mind.
    var isReadable: Bool { [.article, .pdf, .book].contains(self) }

    /// Mots qui désignent ce type dans la recherche.
    var aliases: [String] {
        let own = [label, plural, rawValue, rawValue + "s"]
        let more: [String] = switch self {
        case .image: ["photo", "photos", "images"]
        case .screenshot: ["capture", "captures", "screenshots"]
        case .product: ["objet", "objets", "achat", "achats", "wishlist", "shopping"]
        case .film: ["movie", "movies", "cinema"]
        case .site: ["website", "web", "lien", "liens"]
        case .place: ["adresse", "adresses"]
        case .code: ["snippet", "snippets"]
        case .repo: ["github", "repository"]
        case .post: ["tweet", "tweets"]
        case .palette: ["couleurs", "nuancier"]
        case .recipe: ["cuisine"]
        case .series: ["tv"]
        case .audio: ["audio", "audios"]
        case .manuscript: ["roman", "romans"]
        case .song: ["chanson", "chansons", "titre", "titres", "morceau", "morceaux"]
        case .album: ["disque", "disques"]
        default: []
        }
        return (own + more).map(\.folded)
    }
}
