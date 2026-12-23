import Foundation

/// La personne à qui appartient cet esprit. Voyage avec le reste d'un Mac à l'autre.
struct Profile: Codable, Equatable, Sendable {
    var name = ""
    /// Une phrase à soi, sous le nom.
    var line = ""
    /// Photo, dans le dossier Media. Vide : le portrait se peint avec les couleurs des cartes.
    var face = ""
    var shape = "cercle"
    var accent = "braise"
    var since = Date()

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback }
        name = get(.name, ""); line = get(.line, ""); face = get(.face, ""); shape = get(.shape, "cercle"); accent = get(.accent, "braise"); since = get(.since, Date())
    }
    var exists: Bool { !name.clean.isEmpty }
    var first: String { name.clean.split(separator: " ").first.map(String.init) ?? "" }
    var initial: String { name.clean.first.map { String($0).uppercased() } ?? "" }
}
