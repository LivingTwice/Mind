import Foundation

/// Ce que l'œil du Mac sait reconnaître, dit une fois pour toutes en français. Un dictionnaire ne brode pas : deux images semblables reçoivent les mêmes mots, et une image où rien n'est sûr n'en reçoit aucun.
enum Glossary {
    /// Ce qu'une étiquette désigne : un être, une chose, un mets, un lieu, un moment, une activité, une forme d'image, des gens.
    enum Nature: Character { case being = "e", thing = "c", food = "m", place = "l", moment = "t", activity = "a", form = "i", folk = "g" }
    struct Entry { var word: String, family: String, nature: Nature, many: String, tail: String, rank: Int }

    // MARK: Trier ce qui est vu

    /// Une étiquette vue, son degré, et la justesse que son seuil promet : 9 fois sur 10, 8 sur 10, 6 sur 10, ou rien.
    struct Glimpse { var id: String, trust: Float, sure: Int }

    /// Garde le certain, du plus net au moins net, et remplace deux races devinées par « chien ».
    static func keep(_ seen: [Glimpse]) -> [String] {
        let folk = seen.contains { ["people", "adult", "child", "baby"].contains($0.id) && $0.sure >= 8 }
        var list = seen.filter { g in
            guard let e = book[g.id] else { return false }
            if e.nature == .folk { return g.sure >= 8 && g.trust >= 0.25 }
            // Une lueur passe pour un feu d'artifice, un fond bleu pour la mer : ceux-là doivent être évidents.
            if fickle.contains(g.id) { return g.trust >= 0.7 && !(folk && g.trust < 0.9) }
            return switch g.sure { case 9: g.trust >= 0.2; case 8: g.trust >= 0.35; case 6: g.trust >= 0.5; default: false }
        }.sorted { ($0.trust, rank($0.id), $1.id) > ($1.trust, rank($1.id), $0.id) }
        // Un sujet faible à côté d'un sujet net est presque toujours une erreur.
        let top = list.first { book[$0.id]!.nature != .folk }?.trust ?? 0
        list.removeAll { $0.trust < top * 0.38 && book[$0.id]!.nature != .folk }
        // Vision donne à chaque branche le degré de sa feuille la plus sûre : à degré égal, le mot large n'ajoute rien au mot précis.
        let all = list
        list.removeAll { g in wide.contains(g.id) && all.contains { !wide.contains($0.id) && book[$0.id]!.nature != .folk && abs($0.trust - g.trust) < 0.006 } }
        // Deux espèces au coude à coude : l'œil hésite, on dit la famille.
        for family in Set(list.compactMap { book[$0.id]!.family }) where !family.isEmpty && kin.contains(family) {
            let own = list.filter { book[$0.id]!.family == family && book[$0.id]!.word != family }
            guard own.count > 1, own[1].trust > own[0].trust * 0.6, let head = heads[family] else { continue }
            list.removeAll { g in own.contains { $0.id == g.id } }
            if !list.contains(where: { $0.id == head }) { list.append(Glimpse(id: head, trust: own[0].trust, sure: own[0].sure)) }
        }
        list.sort { ($0.trust, rank($0.id), $1.id) > ($1.trust, rank($1.id), $0.id) }
        // La famille ne se répète pas quand l'un des siens est nommé : « aigle » suffit à dire « oiseau ».
        let named = Set(list.filter { book[$0.id]!.word != book[$0.id]!.family }.map { book[$0.id]!.family })
        return list.filter { !(heads[book[$0.id]!.word] == $0.id && named.contains(book[$0.id]!.word)) }.prefix(9).map(\.id)
    }
    /// Croise deux regards : celui du système, sûr mais au vocabulaire court, et l'accord de l'image avec chaque mot, qui connaît presque tout mais répond toujours quelque chose. Le second nomme, le premier confirme.
    static func blend(_ sure: [String], _ near: [String: Float]) -> [String] {
        guard !near.isEmpty else { return sure }
        func field(_ keep: (String, Entry?) -> Bool) -> [(id: String, near: Float, part: Float)] {
            var best: [String: (String, Float)] = [:]
            for (id, n) in near { let e = book[id]; guard keep(id, e) else { continue }; let w = e?.word ?? id; if let b = best[w], (b.1, id) >= (n, b.0) { continue }; best[w] = (id, n) }
            let list = best.values.sorted { ($0.1, $1.0) > ($1.1, $0.0) }; guard let top = list.first?.1 else { return [] }
            let all = list.reduce(Float(0)) { $0 + exp(100 * ($1.1 - top)) }; return list.prefix(12).map { ($0.0, $0.1, exp(100 * ($0.1 - top)) / all) }
        }
        let things = field { id, e in e.map { ![.form, .moment].contains($0.nature) && !crowd.contains(id) } ?? id.hasPrefix("~") }, styles = field { _, e in e?.nature == .form }, moods = field { id, e in e?.nature == .moment && !mute.contains(id) }
        let style = styles.first.flatMap { $0.near >= 0.112 && $0.part >= 0.6 || $0.near >= 0.118 && $0.part >= 0.35 ? $0 : nil }, top = things.first?.near ?? 0
        // Un fond uni, une matière, un dégradé : il n'y a rien à nommer.
        let blank = things.first?.id.hasPrefix("~") == true || style?.id == "gradient" && style!.near > top
        let mood = blank ? nil : moods.first.flatMap { $0.near >= (["snow", "blizzard", "frost"].contains($0.id) ? 0.125 : 0.106) && $0.part >= 0.6 ? $0 : nil }
        var out: [String] = [], families = Set<String>(), places = 0
        for t in things where !blank && t.near >= max(0.1035, top - 0.0135) && t.part >= 0.05 && out.count < 3 {
            guard let e = book[t.id], !shy.contains(t.id) || t.near >= 0.125 else { continue }
            // Un animal entrevu à côté d'un sujet plus net n'y est pas.
            if e.nature == .being, e.rank > 2, t.near < top - 0.007 { continue }
            // Violon ou violoncelle ? Une seule chose de chaque famille : la plus nette. Les mets, eux, partagent l'assiette, et deux lieux un horizon.
            let alone = ![.food, .place].contains(e.nature) && !e.family.isEmpty
            if alone, families.contains(e.family) { continue }; if e.nature == .place { places += 1; if places > 2 { continue } }
            var id = t.id; let rivals = things.filter { book[$0.id]?.family == e.family && $0.id != t.id }
            if alone, kin.contains(e.family), e.word != e.family {
                // Tulipe ou coquelicot, abeille ou bourdon : au coude à coude, le système tranche, ou l'on dit la famille.
                let close = [t.id] + rivals.filter { r in r.near > t.near - 0.006 && book[r.id]!.word != e.family && !twins.contains { $0.contains(r.id) && $0.contains(t.id) } }.map(\.id)
                if close.count > 1 || t.near < 0.115, let head = heads[e.family] { id = sure.first { close.contains($0) } ?? head }
            } else if alone, wide.contains(t.id), !kin.contains(e.family), let exact = rivals.first(where: { !wide.contains($0.id) && !shy.contains($0.id) && $0.near > t.near - 0.012 }) { id = exact.id }
            out.append(id); if alone { families.insert(e.family) }
        }
        // Ce que le système a vu reste s'il est plausible aussi pour l'autre regard. Les gens et les écrits, il les compte mieux.
        let sharp = !out.isEmpty
        for id in sure where !out.contains(id) {
            guard let e = book[id] else { continue }
            let floor = max(0.088, top - (e.nature == .being && e.rank > 2 ? 0.005 : 0.034))
            let kept = [.folk, .form, .moment].contains(e.nature) || !sharp && !blank || (near[id] ?? 0) >= floor && !(families.contains(e.family) && e.word != e.family)
            if kept, !out.contains(where: { book[$0]?.word == e.word }) { out.append(id) }
        }
        for x in [mood, style].compactMap({ $0?.id }) where !out.contains(where: { book[$0]?.word == book[x]?.word }) { out.append(x) }
        return out + marks(near, bare: blank)
    }
    /// Une boutique montre un objet, c'est entendu : il suffit de dire lequel, même sans en être aussi sûr qu'ailleurs.
    static func object(_ near: [String: Float]) -> String? {
        near.filter { id, n in n >= 0.083 && (book[id].map { $0.nature == .thing && !shy.contains(id) } ?? (traits[id]?.axis == "o")) }.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }
    /// Les traits de l'image : son nom si elle est célèbre, puis sa technique, son style, sa matière, sa prise de vue. Chacun passe un seuil mesuré pour lui.
    private static func marks(_ near: [String: Float], bare: Bool) -> [String] {
        var out: [String] = []
        for (axis, room) in [("k", 1), ("a", 1), ("i", 1), ("s", 1), ("m", 2), ("o", 1), ("v", 1), ("h", 1)] as [(Character, Int)] {
            // Une image sans sujet, un aplat ou une texture : seul ce qui est flagrant se dit encore.
            if bare, !["k", "a", "i", "s"].contains(axis) { continue }
            let own = traits.compactMap { id, t -> (id: String, over: Float)? in guard t.axis == axis, let n = near[id], n >= t.floor + (bare ? 0.008 : 0) else { return nil }; return (id, n - t.floor) }.sorted { ($0.over, $1.id) > ($1.over, $0.id) }
            out += own.prefix(room).filter { $0.over > own[0].over - 0.02 }.map(\.id)
        }
        return out
    }
    /// Ce que l'image a de célèbre : un monument, un tableau, une voiture, un personnage.
    static func famous(_ ids: [String]) -> [String] { ids.compactMap { traits[$0] }.filter { ["k", "a"].contains($0.axis) }.flatMap { [$0.word, $0.more] }.filter { !$0.isEmpty }.reduce(into: []) { r, w in if !r.contains(w) { r.append(w) } } }
    /// Ce que le nom d'un objet dit en toutes lettres, en français ou en anglais : « Side Chair » est une chaise, « Wool Cruiser » est en laine.
    static func spoken(_ title: String) -> (thing: String?, stuff: [String]) {
        let w = title.folded.words, grams = zip(w, w.dropFirst()).map { $0 + " " + $1 } + w
        func find(_ g: String, _ shelf: [String: String]) -> String? { g.count < 3 ? nil : shelf[g] ?? (g.hasSuffix("s") ? shelf[String(g.dropLast())] : shelf[g + "s"]) }
        return (grams.lazy.compactMap { find($0, goods) }.first, w.compactMap { find($0, stuffs) }.reduce(into: []) { r, x in if !r.contains(x) { r.append(x) } })
    }
    private static let goods: [String: String] = book.reduce(into: [:]) { r, x in if x.value.nature == .thing, !shy.contains(x.key), x.value.word.count > 2 { for n in [x.value.word.folded, x.key.replacingOccurrences(of: "_", with: " ")] where r[n].map({ $0 > x.key }) ?? true { r[n] = x.key } } }
    private static let stuffs: [String: String] = traits.reduce(into: [:]) { r, x in if x.value.axis == "m" { r[x.value.word.folded] = x.value.word; r[x.key] = x.value.word } }
    static func manners(_ ids: [String]) -> [String] { ids.compactMap { traits[$0] }.filter { !["k", "a"].contains($0.axis) }.map(\.word) }
    /// Compter les gens n'est pas l'affaire de ce regard.
    private static let crowd: Set = ["people", "adult", "child", "baby", "teen", "crowd", "one_person", "two_people", "group", "portrait", "duo_portrait", "group_portrait", "entertainer"]
    /// Si proches que l'un vaut l'autre : le plus net l'emporte, sans hésiter.
    private static let twins: [Set<String>] = [["macaw", "parrot"], ["lotus", "water_lily"], ["bee", "bumblebee"], ["raven", "crow"]]
    /// Ce que ce regard croit voir trop volontiers : il lui faut une preuve plus forte.
    private static let shy: Set = ["phoenix", "dragon", "monster", "alien", "unicorn", "demon", "fashion", "deejay", "sari", "jumping", "hula", "samba"]
    private static func rank(_ id: String) -> Int { book[id]?.rank ?? 0 }

    /// Mots de passage entre la famille et l'espèce.
    private static let wide: Set = ["raptor", "ungulates", "feline", "cetacean", "arachnid", "food", "plant", "decorative_plant", "foliage", "vegetation", "tree", "musical_instrument", "string_instrument", "brass_music", "woodwind", "seasonings", "herb", "spice", "grain", "baked_goods", "bread", "dessert", "frozen_dessert", "seafood", "shellfish", "shellfish_prepared", "meat", "citrus_fruit", "berry", "nut", "fruit", "vegetable", "drink", "liquor", "wine", "snake", "engine_vehicle", "automobile", "car", "aircraft", "watercraft", "train", "road", "footwear", "clothing", "headgear", "hat", "textile", "furniture", "chair", "tableware", "toy", "ball", "timepiece", "tool", "computer", "building", "interior_room", "sky", "water_body", "celestial_body", "storm", "winter_sport", "watersport", "martial_arts", "motorsport", "skating", "document", "office_supplies", "currency", "jewelry", "luggage", "candy", "cake", "puzzles", "celebration", "ceremony", "performance", "conference", "agriculture", "christmas_decoration", "bag", "athletics", "equestrian", "dancing"]

    // MARK: Dire

    /// Tout ce qui range une image : d'abord ce qui la rend unique, puis ce qu'elle montre, puis comment elle est faite. « architecture brutaliste » dit déjà « brutalisme ».
    static func tags(_ ids: [String]) -> [String] {
        (famous(ids) + shown(ids) + manners(ids)).reduce(into: []) { r, w in if r.count < 10, !r.contains(where: { $0.folded == w.folded || w.count > 8 && $0.folded.contains(w.folded.prefix(8)) }) { r.append(w) } }
    }
    /// Ce qu'elle montre, la famille de ce qu'elle montre, où, quand. Jamais « ciel » ni « personne », qui iraient à la moitié des images.
    static func shown(_ ids: [String], limit: Int = 6) -> [String] {
        let all = ids.compactMap { id in entry(id).map { (id: key(id), e: $0) } }, water = wet(all.map(\.id))
        var out: [String] = [], families: [String] = []
        for (id, e) in all where !mute.contains(id) || id == "grass" && id == all[0].id {
            if water, ["lake", "ocean"].contains(id) { continue }
            if !out.contains(e.word) { out.append(e.word) }
            if !e.family.isEmpty, e.family != e.word, !bland.contains(e.family), !families.contains(e.family) { families.append(e.family) }
        }
        if water { out.append("eau") }
        // Un paysage se cherche sous ce mot, quel que soit ce qu'il contient.
        let wild = all.filter { land.contains($0.id) }.count, busy = all.contains { [.being, .thing, .food, .activity, .folk, .form].contains($0.e.nature) && !["rocks", "tree", "flower", "plant", "foliage", "grass", "evergreen"].contains($0.id) }
        if wild > 0, !busy { families.removeAll { $0 == "paysage" }; families.insert("paysage", at: 0) } else if busy { families.removeAll { $0 == "paysage" } }
        let few = Array(out.prefix(4)); return Array((few + families.filter { !few.contains($0) }.prefix(2) + out.dropFirst(4)).prefix(limit))
    }
    /// Le titre d'une image : son sujet, puis l'endroit ou le moment quand on les connaît. « Collines en bord de mer au coucher du soleil ».
    static func title(_ ids: [String]) -> String {
        // « Tour Eiffel au coucher du soleil » : ce qui a un nom le garde.
        if let k = ids.lazy.compactMap({ traits[$0] }).first(where: { $0.axis == "k" }) { let when = ids.lazy.compactMap { id in book[key(id)] }.first { $0.nature == .moment && !$0.tail.isEmpty && $0.rank > 0 }; return k.word.prefix(1).uppercased() + k.word.dropFirst() + (when.map { " " + $0.tail } ?? "") }
        let all = ids.compactMap { id in entry(id).map { (id: key(id), e: $0) } }; guard !all.isEmpty else { return "" }
        let water = wet(all.map(\.id)), light = all.first { $0.e.nature == .form && !$0.e.tail.isEmpty }
        let subjects = all.filter { [.being, .food, .thing, .activity].contains($0.e.nature) && !(["sand", "waves"].contains($0.id) && all.contains { $0.id == "beach" || $0.id == "island" }) }, folk = all.filter { $0.e.nature == .folk }.max { $0.e.rank < $1.e.rank }
        var places = all.filter { $0.e.nature == .place }; if water { places.removeAll { ["lake", "ocean"].contains($0.id) }; if !places.contains(where: { $0.id == "water_body" }) { places.append(("water_body", book["water_body"]!)) } }
        let moment = all.filter { $0.e.nature == .moment && !$0.e.tail.isEmpty }.max { $0.e.rank < $1.e.rank }, form = all.first { $0.e.nature == .form && $0.e.tail.isEmpty }
        var head = "", first = "", used = Set<String>()
        func take(_ s: (id: String, e: Entry), _ word: String? = nil) { head = word ?? s.e.word; first = s.id; used.insert(s.id) }
        // Plusieurs fruits : « Fruits », et non le premier venu.
        func name(_ s: (id: String, e: Entry)) -> String {
            let same = subjects.filter { $0.e.family == s.e.family && !$0.e.family.isEmpty && $0.e.nature == .food && $0.id != s.id }
            if !same.isEmpty, !s.e.many.isEmpty { used.formUnion(same.map(\.id)); return s.e.many }
            return s.e.word
        }
        // Une route dans les collines, et non des collines sur la route : ce qui a une forme passe devant ce qui l'entoure.
        let shore: Set = ["ocean", "lake", "beach", "shore", "water_body", "river", "underwater", "coast", "cove", "lagoon", "fjord"], soft: Set = ["coast", "cove", "lagoon", "fjord", "valley", "meadow", "field", "flower_field", "savanna", "oasis"], inland = places.filter { !shore.contains($0.id) || $0.e.rank > 2 && !soft.contains($0.id) }, scene = (inland.isEmpty ? places : inland).reversed().max { $0.e.rank < $1.e.rank }
        if let act = subjects.first(where: { $0.e.nature == .activity }) { take(act) }
        else if let s = subjects.first(where: { $0.e.rank > 1 }), folk == nil || s.e.nature == .being || folk!.e.rank < 3 && s.id == all[0].id {
            take(s, name(s))
            // Deux êtres, ou deux mets, de familles différentes méritent d'être dits ensemble.
            if s.e.nature != .thing, let two = subjects.first(where: { !used.contains($0.id) && $0.e.nature == s.e.nature && $0.e.rank > 1 && $0.e.family != s.e.family }) { head += " et " + name(two); used.insert(two.id) }
        } else if let folk { take(folk) }
        // Des rochers, un sapin ou de l'herbe ne sont le sujet que faute d'un vrai lieu.
        else if let s = subjects.first, scene.map({ shore.contains($0.id) }) ?? true { take(s) }
        else if let scene { take(scene) }
        if head.isEmpty, let form { take(form) }
        if head.isEmpty, let m = all.filter({ $0.e.nature == .moment }).max(by: { $0.e.rank < $1.e.rank }) { take(m); return sentence(head) }
        guard !head.isEmpty else { return "" }
        let own = entry(first)!, outside = own.nature == .place || own.rank < 2 || own.family == "architecture"
        var placed = false
        if let p = places.first(where: { !used.contains($0.id) && !$0.e.tail.isEmpty && !head.contains($0.e.word) && !(shore.contains(first) && shore.contains($0.id)) && !(own.family == "paysage" && soft.contains($0.id)) && !(soft.contains(first) && ["island", "beach", "cliff"].contains($0.id)) && !(first == "waves" && shore.contains($0.id)) && !echo(head, $0.e.tail) }) {
            head += " " + (p.id == "ocean" && (first == "island" || ["bateau", "animal marin", "poisson"].contains(own.family)) ? "en mer" : p.e.tail); placed = true
        }
        // « Sous un ciel bleu » ne se dit que d'un paysage, et seulement s'il n'y a rien de mieux à dire.
        if let light { head += " " + light.e.tail } else if let moment, !used.contains(moment.id), !echo(head, moment.e.word), first != "snowflake", moment.e.rank > 0 || outside && !placed { head += " " + moment.e.tail }
        return sentence(head.replacingOccurrences(of: "mythologie", with: "scène mythologique"))
    }
    /// « Fleurs des champs dans un champ de fleurs » : ne pas se répéter.
    private static func echo(_ a: String, _ b: String) -> Bool { let x = Set(a.folded.words.filter { $0.count > 3 }.map { $0.prefix(5) }); return b.folded.words.contains { $0.count > 3 && x.contains($0.prefix(5)) } }
    private static func sentence(_ s: String) -> String { (s.prefix(1).uppercased() + s.dropFirst()).replacingOccurrences(of: "'", with: "’") }
    /// Un lac ou la mer ? Quand les deux sont vus, on ne sait pas : c'est de l'eau.
    private static func wet(_ ids: [String]) -> Bool { ids.contains("lake") && ids.contains("ocean") }
    private static func key(_ id: String) -> String { id.replacingOccurrences(of: " ", with: "_") }
    static func entry(_ id: String) -> Entry? { book[key(id)] }
    /// Le mot français d'une étiquette seule, pour une vidéo.
    /// Comment s'écrit un mot de ce dictionnaire, majuscule comprise.
    static func spelled(_ word: String) -> String? { spellings[word.lowercased()] }
    private static let spellings = Dictionary(book.values.map { ($0.word.lowercased(), $0.word) }, uniquingKeysWith: { a, _ in a })
    static func word(_ id: String) -> String? { let k = key(id); return mute.contains(k) || fickle.contains(k) ? nil : book[k]?.word }
    /// Tout ce que l'œil a vu, en français : le mot et sa famille. « berger allemand » se trouve aussi à « chien ».
    static func said(_ ids: [String]) -> [String] { ids.flatMap { id in traits[id].map { [$0.word, $0.more] } ?? entry(id).map { [$0.word, $0.family] } ?? [id.replacingOccurrences(of: "_", with: " ")] }.filter { !$0.isEmpty }.reduce(into: []) { r, w in if !r.contains(w) { r.append(w) } } }
    /// Ce qu'on taperait dans une banque d'images pour retrouver la même chose : des mots simples, en anglais, que tous les fonds connaissent.
    static func query(_ ids: [String]) -> [String] {
        ids.map(key).filter { book[$0] != nil && !lights.contains($0) && !["people", "adult", "one_person", "two_people", "group", "sky", "document", "printed_page", "screenshot"].contains($0) || $0 == "portrait" }
            .map { plain[$0] ?? $0.replacingOccurrences(of: "_", with: " ") }.reduce(into: []) { r, x in if !r.contains(x) { r.append(x) } }
    }
    /// L'animal ou la plante sauvage que montre l'image, en anglais.
    static func wild(_ ids: [String]) -> String? { ids.map(key).first { k in book[k].map { $0.nature == .being && !["chien", "chat"].contains($0.family) } ?? false }.map { plain[$0] ?? $0.replacingOccurrences(of: "_", with: " ") } }
    private static let plain = ["sunset_sunrise": "sunset", "house_single": "house", "road_other": "road", "chair_other": "chair", "glove_other": "gloves", "candy_other": "candy", "snake_other": "snake", "balloon_hotair": "hot air balloon", "water_body": "water", "train_real": "train", "interior_room": "interior", "interior_shop": "shop", "illustrations": "illustration", "cricket_sport": "cricket", "squash_sport": "squash", "fencing_sport": "fencing", "cake_regular": "cake", "kitchen_room": "kitchen", "bathroom_room": "bathroom", "crane_construction": "crane", "straw_hay": "hay", "alligator_crocodile": "crocodile", "coyote_wolf": "wolf", "blue_sky": "sky", "cloudy": "clouds", "night_sky": "night sky", "engine_vehicle": "car", "purse": "handbag", "rocks": "rocks", "lamppost": "street lamp", "tea_drink": "tea", "jockey_horse": "horse racing", "grand_prix": "racing", "organ_instrument": "organ"]

    /// Vrai quand l'image est faite pour être lue.
    static func written(_ ids: [String]) -> Bool { ids.contains { ["document", "printed_page", "screenshot", "newspaper", "handwriting", "receipt", "chart", "diagram", "book", "magazine", "whiteboard", "sign", "billboards", "ticket", "envelope", "calendar", "checkbook"].contains(key($0)) } }

    // MARK: Le dictionnaire

    /// Utiles au titre, trop fréquents pour un tag.
    private static let mute: Set = ["sky", "blue_sky", "cloudy", "daytime", "people", "one_person", "two_people", "adult", "water_body", "grass"]
    private static let fickle: Set = ["fireworks", "sparkler", "fire", "flame", "embers", "firecracker", "underwater", "jellyfish", "coral_reef", "night_sky", "aurora", "lava", "yarn", "bagel", "bread", "medicine", "dice", "ant", "puck", "lightning", "celestial_body", "celestial_body_other", "sun", "statue", "liquor", "disco_ball"]
    private static let land: Set = ["mountain", "hill", "ocean", "lake", "river", "waterfall", "forest", "desert", "beach", "shore", "cliff", "canyon", "island", "glacier", "volcano", "sand_dune", "wetland", "rice_field", "vineyard", "farm", "sunset_sunrise", "aurora", "rainbow", "geyser", "iceberg", "waterways", "jungle", "snow", "coast", "cove", "fjord", "valley", "meadow", "flower_field", "field", "lagoon", "savanna", "oasis", "waves", "sandstone"]
    /// Familles où deux espèces voisines se confondent.
    private static let kin: Set = ["chien", "chat", "oiseau", "fleur", "poisson", "insecte", "reptile", "voiture", "bateau", "pain", "gâteau", "crustacé", "coquillage", "arbre"]
    /// Familles qui rangent sans rien apprendre.
    private static let bland: Set = ["objet", "accessoire", "gens", "lieu", "loisir", "spectacle", "lecture", "portrait"]
    static let lights: Set = ["black_white", "chiaroscuro", "pastel"]
    private static let heads: [String: String] = { var h: [String: String] = [:]; for (id, e) in book where e.word == e.family { h[e.family] = id }; return h }()

    /// Un trait et son seuil. `more` : la ville d'un monument, le peintre d'un tableau.
    struct Trait { var word: String, axis: Character, floor: Float, more: String }
    /// Une ligne « # axe », puis « étiquette=mot @seuil », et « >suite ». Les seuils viennent de photos témoins : voir Outils/regard.
    static let traits: [String: Trait] = {
        var out: [String: Trait] = [:], axis: Character = "k"
        for line in signs.split(separator: "\n") {
            if line.hasPrefix("#") { axis = line.dropFirst().trimmingCharacters(in: .whitespaces).first ?? "k"; continue }
            for item in line.components(separatedBy: " · ") {
                guard let eq = item.firstIndex(of: "="), let at = item.lastIndex(of: "@") else { continue }
                let rest = item[item.index(after: at)...].components(separatedBy: " > ")
                out[item[..<eq].description.clean] = Trait(word: item[item.index(after: eq)..<at].description.clean, axis: axis, floor: (Float(rest[0].clean) ?? 130) / 1000, more: rest.count > 1 ? rest[1].clean : "")
            }
        }
        return out
    }()

    /// Une ligne « # famille ; nature ; pluriel ; rang », puis « étiquette=mot », et « >fin » quand le mot sait finir un titre.
    static let book: [String: Entry] = {
        var out: [String: Entry] = [:], family = "", nature = Nature.thing, many = "", rank = 2
        for line in list.split(separator: "\n") {
            if line.hasPrefix("#") {
                let p = line.dropFirst().components(separatedBy: ";").map(\.clean)
                family = p[0]; nature = p.count > 1 ? Nature(rawValue: p[1].first ?? "c") ?? .thing : .thing; many = p.count > 2 ? p[2] : ""; rank = p.count > 3 ? Int(p[3]) ?? 2 : 2; continue
            }
            for item in line.components(separatedBy: " · ") {
                guard let eq = item.firstIndex(of: "=") else { continue }
                let id = item[..<eq].trimmingCharacters(in: .whitespaces), rest = item[item.index(after: eq)...].components(separatedBy: " > ")
                out[id] = Entry(word: rest[0].clean, family: family, nature: nature, many: many, tail: rest.count > 1 ? rest[1].clean : "", rank: rank)
            }
        }
        return out
    }()

    private static let list = """
    # chien ; e ; chiens ; 3
    dog=chien · australian_shepherd=berger australien · basenji=basenji · basset=basset · beagle=beagle · bernese_mountain=bouvier bernois · bichon=bichon · bulldog=bouledogue · chihuahua=chihuahua · collie=colley · corgi=corgi · dachshund=teckel · dalmatian=dalmatien · doberman=doberman · german_shepherd=berger allemand · greyhound=lévrier · hound=chien de chasse · husky=husky · irish_wolfhound=lévrier irlandais · jack_russell_terrier=jack russell · malamute=malamute · malinois=malinois · mastiff=mastiff · newfoundland=terre-neuve · pitbull=pitbull · pomeranian=spitz · poodle=caniche · pug=carlin · retriever=retriever · ridgeback=rhodesian ridgeback · rottweiler=rottweiler · saint_bernard=saint-bernard · schnauzer=schnauzer · setter=setter · sheepdog=chien de berger · spaniel=épagneul · terrier=terrier · vizsla=braque hongrois · weimaraner=braque de Weimar
    # chat ; e ; chats ; 3
    cat=chat · adult_cat=chat · kitten=chaton
    # oiseau ; e ; oiseaux ; 3
    bird=oiseau · cockatoo=cacatoès · dove=colombe · eagle=aigle · flamingo=flamant rose · gull=mouette · heron=héron · hummingbird=colibri · ostrich=autruche · owl=chouette · parakeet=perruche · parrot=perroquet · peacock=paon · pelican=pélican · penguin=manchot · peregrine=faucon · pigeon=pigeon · puffin=macareux · raven=corbeau · raptor=rapace · sandpiper=bécasseau · sparrow=moineau · stork=cigogne · swan=cygne · toucan=toucan · vulture=vautour · woodpecker=pic · poultry=poule
    # félin ; e ; félins ; 3
    feline=félin · bobcat=lynx · cheetah=guépard · cougar=puma · leopard=léopard · lion=lion · lynx=lynx · tiger=tigre
    # animal ; e ; animaux ; 3
    bear=ours · bison=bison · boar=sanglier · camel=chameau · cow=vache · coyote_wolf=loup · deer=cerf · donkey=âne · elephant=éléphant · elk=wapiti · ferret=furet · fox=renard · gerbil=gerbille · giraffe=girafe · goat=chèvre · hamster=hamster · hedgehog=hérisson · hippopotamus=hippopotame · horse=cheval · hyena=hyène · kangaroo=kangourou · koala=koala · lemur=lémurien · llama=lama · moose=élan · otter=loutre · panda=panda · pig=cochon · porcupine=porc-épic · prairie_dog=chien de prairie · rabbit=lapin · raccoon=raton laveur · rat=rat · chinchilla=chinchilla · rhinoceros=rhinocéros · sheep=mouton · skunk=moufette · squirrel=écureuil · zebra=zèbre · frog=grenouille · toad=crapaud · snail=escargot · ungulates=animal sauvage
    # animal marin ; e ; animaux marins ; 3
    dolphin=dauphin · whale=baleine · cetacean=baleine · seal=phoque · sealion=otarie · walrus=morse · jellyfish=méduse · starfish=étoile de mer · urchin=oursin · cephalopod=pieuvre · seahorse=hippocampe
    # poisson ; e ; poissons ; 3
    fish=poisson · anchovy=anchois · angelfish=scalaire · barracuda=barracuda · clownfish=poisson-clown · goldfish=poisson rouge · guppy=guppy · koi=carpe koï · lionfish=rascasse volante · mackerel=maquereau · puffer_fish=poisson-globe · salmon=saumon · sardine=sardine · seabass=bar · shark=requin · snapper=vivaneau · stingray=raie · sunfish=poisson-lune · swordfish=espadon · trout=truite · tuna=thon
    # reptile ; e ; reptiles ; 3
    reptile=reptile · alligator_crocodile=crocodile · chameleon=caméléon · gecko=gecko · iguana=iguane · lizard=lézard · monitor_lizard=varan · python=python · rattlesnake=serpent à sonnette · snake=serpent · snake_other=serpent · tortoise=tortue · turtle=tortue · dinosaur=dinosaure
    # insecte ; e ; insectes ; 3
    insect=insecte · ant=fourmi · bee=abeille · butterfly=papillon · caterpillar=chenille · dragonfly=libellule · ladybug=coccinelle · moth=papillon de nuit · scarab=scarabée · centipede=mille-pattes · millipede=mille-pattes · spider=araignée · arachnid=araignée · scorpion=scorpion
    # crustacé ; e ; crustacés ; 3
    crab=crabe · lobster=homard
    # coquillage ; e ; coquillages
    seashell=coquillage · conch=conque · barnacle=bernacle · clam=palourde · scallop=coquille Saint-Jacques
    # fleur ; e ; fleurs ; 2
    flower=fleur · begonia=bégonia · blossom=arbre en fleurs · bouquet=bouquet de fleurs · flower_arrangement=bouquet de fleurs · carnation=œillet · chrysanthemum=chrysanthème · clover=trèfle · cornflower=bleuet · daffodil=jonquille · dahlia=dahlia · daisy=marguerite · dandelion=pissenlit · lily=lys · marigold=souci · orchid=orchidée · petunia=pétunia · poinsettia=poinsettia · rose=rose · snapdragon=muflier · sunflower=tournesol · tulip=tulipe
    # plante ; e ; plantes ; 1
    plant=plante · decorative_plant=plante d'intérieur · bonsai=bonsaï · cactus=cactus · ferns=fougère · foliage=feuillage · holly=houx · ivy=lierre · mistletoe=gui · moss=mousse · mushroom=champignon · shrub=arbuste · vegetation=végétation · terrarium=terrarium · seaweed=algues · grass=herbe > dans l'herbe · wreath=couronne de fleurs
    # arbre ; e ; arbres ; 1
    tree=arbre · branch=branche · eucalyptus_tree=eucalyptus · evergreen=sapin · mangrove=mangrove · maple_tree=érable · oak_tree=chêne · palm_tree=palmier · sequoia=séquoia · willow=saule
    # gens ; g ; ; 2
    people=silhouettes · adult=silhouettes · child=enfant · baby=bébé · teen=adolescent · crowd=foule · bride=mariée · groom=marié · bridesmaid=mariage · ballet_dancer=danseuse · clown=clown · santa_claus=père Noël · entertainer=artiste sur scène · singer=chanteur · deejay=DJ · acrobat=acrobate · one_person=silhouette · two_people=deux silhouettes · group=groupe
    # portrait ; g ; ; 4
    portrait=portrait · duo_portrait=double portrait · group_portrait=portrait de groupe
    # ; i ; ; 1
    black_white=noir et blanc > en noir et blanc · chiaroscuro=clair-obscur > en clair-obscur
    # ; i ; ; 1
    pastel=tons pastel
    # sport ; a ; ; 3
    archery=tir à l'arc · badminton=badminton · baseball=baseball · basketball=basket · billiards=billard · bodyboard=bodyboard · bowling=bowling · boxing=boxe · bullfighting=corrida · bungee=saut à l'élastique · canoe=canoë · cheerleading=pom-pom girls · cricket_sport=cricket · cycling=vélo · diving=plongeon · dressage=dressage équestre · equestrian=équitation · fencing_sport=escrime · fishing=pêche · football=football américain · golf=golf · gymnastics=gymnastique · hangglider=deltaplane · hiking=randonnée · hockey=hockey · hurdle=course de haies · ice_skating=patinage · jetski=jet-ski · jockey_horse=course hippique · kayak=kayak · kickboxing=kickboxing · kiteboarding=kitesurf · martial_arts=arts martiaux · motocross=motocross · motorsport=sport automobile · grand_prix=course automobile · nascar=course automobile · formula_one_car=formule 1 · paintball=paintball · parachute=parachute · parasailing=parachute ascensionnel · ping_pong=tennis de table · polo=polo · rafting=rafting · rock_climbing=escalade · rodeo=rodéo · rollerskating=patins à roulettes · rugby=rugby · samba=samba · scuba=plongée · skateboarding=skateboard · skating=patinage · skiing=ski · skydiving=parachutisme · sledding=luge · snorkeling=plongée avec tuba · snowboarding=snowboard · soccer=football · softball=softball · squash_sport=squash · sumo=sumo · surfing=surf · swimming=natation · tennis=tennis · volleyball=volley-ball · wakeboarding=wakeboard · waterpolo=water-polo · watersport=sport nautique · windsurfing=planche à voile · winter_sport=sport d'hiver · workout=musculation · wrestling=lutte · athletics=athlétisme · yoga=yoga · hunting=chasse
    # danse ; a ; ; 3
    dancing=danse · ballet=ballet · bellydance=danse orientale · breakdancing=breakdance · hula=hula
    # fête ; a ; fêtes ; 3
    celebration=fête · carnival=carnaval · ceremony=cérémonie · circus=cirque · dragon_parade=danse du dragon · graduation=remise de diplôme · parade=défilé · wedding=mariage · karaoke=karaoké
    # spectacle ; a ; ; 3
    concert=concert · orchestra=orchestre · performance=spectacle · conference=conférence · airshow=meeting aérien · juggling=jonglage
    # loisir ; a ; ; 3
    camping=camping · sunbathing=bain de soleil · sewing=couture · beekeeping=apiculture · agriculture=agriculture
    # feu ; c ; ; 2
    fireworks=feux d'artifice · firecracker=pétards · fire=feu · flame=flamme · embers=braises · sparkler=cierge magique
    # voiture ; c ; voitures ; 3
    automobile=voiture · car=voiture · convertible=décapotable · limousine=limousine · sportscar=voiture de sport · suv=4×4 · jeep=jeep · police_car=voiture de police · van=fourgonnette
    # véhicule ; c ; véhicules ; 3
    ambulance=ambulance · atv=quad · backhoe=pelleteuse · bulldozer=bulldozer · bus=bus · bicycle=vélo · cart=charrette · crane_construction=grue · engine_vehicle=véhicule · firetruck=camion de pompiers · forklift=chariot élévateur · go_kart=karting · motorcycle=moto · motorhome=camping-car · rickshaw=pousse-pousse · scooter=scooter · semi_truck=poids lourd · snowmobile=motoneige · streetcar=tramway · tractor=tracteur · tramway=tramway · tricycle=tricycle · truck=camion · wagon=chariot · sled=traîneau
    # train ; c ; trains ; 3
    train=train · train_real=train · monorail=monorail · cableway=téléphérique · chairlift=télésiège
    # avion ; c ; avions ; 3
    airplane=avion · aircraft=avion · helicopter=hélicoptère · balloon_hotair=montgolfière · rocket=fusée · drone_machine=drone
    # bateau ; c ; bateaux ; 3
    boat=bateau · watercraft=bateau · barge=péniche · cruise_ship=paquebot · houseboat=péniche · rowboat=barque · sailboat=voilier · speedboat=hors-bord · submarine_water=sous-marin · warship=navire de guerre · yacht=yacht
    # architecture ; c ; bâtiments ; 2
    building=bâtiment · apartment=immeuble · arch=arche · balcony=balcon · barn=grange · belltower=clocher · boathouse=hangar à bateaux · bridge=pont · castle=château · chimney=cheminée · clock_tower=tour de l'horloge · dam=barrage · dome=dôme · door=porte · fence=clôture · fountain=fontaine · gargoyle=gargouille · gazebo=kiosque · greenhouse=serre · house_single=maison · domicile=maison · igloo=igloo · lighthouse=phare · megalith=mégalithe · monument=monument · museum=musée · obelisk=obélisque · patio=patio · pergola=pergola · porch=véranda · pyramid=pyramide · roof=toit · ruins=ruines · shed=cabane · silo=silo · skyscraper=gratte-ciel · stained_glass=vitrail · stairs=escalier · storefront=devanture · tower=tour · tunnel=tunnel · watermill=moulin à eau · windmill=moulin à vent · wind_turbine=éolienne · window=fenêtre · hangar=hangar · hospital=hôpital · brick=briques · escalator=escalator · elevator=ascenseur · smokestack=cheminée d'usine · pylon=pylône · birdhouse=nichoir
    # paysage ; l ; ; 2
    mountain=montagne > en montagne · hill=collines > dans les collines · canyon=canyon > dans un canyon · cliff=falaise > au bord d'une falaise · desert=désert > dans le désert · sand_dune=dunes > dans les dunes · forest=forêt > en forêt · jungle=jungle > dans la jungle · glacier=glacier > sur un glacier · lava=lave · lake=lac > au bord d'un lac · ocean=mer > en bord de mer · shore=rivage > sur le rivage · wetland=marais > dans un marais · coral_reef=récif corallien > dans un récif corallien
    # paysage ; l ; ; 3
    beach=plage > à la plage · island=île > sur une île · waterfall=cascade > près d'une cascade · river=rivière > au bord d'une rivière · waterways=canal > au bord d'un canal · creek=ruisseau > au bord d'un ruisseau · cave=grotte > dans une grotte · volcano=volcan > près d'un volcan · iceberg=iceberg > parmi les icebergs · geyser=geyser
    # ; l ; ; 1
    water_body=eau > au bord de l'eau · underwater=fonds marins > sous l'eau
    # paysage ; c ; rochers ; 1
    rocks=rochers
    # campagne ; l ; ; 2
    farm=ferme > à la ferme · orchard=verger > dans un verger · rice_field=rizière > dans une rizière · vineyard=vigne > dans les vignes · garden=jardin > dans un jardin · dirt_road=chemin de terre > sur un chemin de terre · trail=sentier > sur un sentier · path=allée > dans une allée
    # ville ; l ; ; 2
    cityscape=ville > en ville · alley=ruelle > dans une ruelle · street=rue > dans la rue · sidewalk=trottoir > dans la rue · crosswalk=passage piéton > dans la rue · park=parc > dans un parc · playground=aire de jeux > dans une aire de jeux · harbour=port > au port · dock=ponton > sur un ponton · shipyard=chantier naval > dans un chantier naval · parking_lot=parking > sur un parking · driveway=allée > dans une allée
    # route ; l ; ; 3
    road=route > sur la route · road_other=route > sur la route · railroad=voie ferrée > sur une voie ferrée · track_rail=voie ferrée > sur une voie ferrée
    # intérieur ; l ; ; 2
    bathroom_room=salle de bains > dans une salle de bains · bathroom=salle de bains > dans une salle de bains · bedroom=chambre > dans une chambre · cellar=cave > dans une cave · classroom=salle de classe > dans une salle de classe · closet=dressing · cubicle=bureau > au bureau · dining_room=salle à manger > dans une salle à manger · garage=garage > dans un garage · interior_room=intérieur > en intérieur · kitchen=cuisine > dans une cuisine · kitchen_room=cuisine > dans une cuisine · living_room=salon > dans un salon
    # lieu ; l ; ; 2
    airport=aéroport > à l'aéroport · amusement_park=parc d'attractions > dans un parc d'attractions · fairground=fête foraine > à la fête foraine · aquarium=aquarium > dans un aquarium · arena=arène > dans une arène · stadium=stade > au stade · auditorium=auditorium > dans un auditorium · theater=théâtre > au théâtre · casino=casino > au casino · golf_course=terrain de golf > sur un terrain de golf · grave=tombe > dans un cimetière · health_club=salle de sport > à la salle de sport · interior_shop=boutique > dans une boutique · library=bibliothèque > dans une bibliothèque · nightclub=boîte de nuit > en boîte de nuit · restaurant=restaurant > au restaurant · bar=bar > dans un bar · pool=piscine > à la piscine · rink=patinoire > à la patinoire · skatepark=skatepark > au skatepark · train_station=gare > à la gare · zoo=zoo > au zoo · jacuzzi=jacuzzi
    # ; t ; ; 1
    sunset_sunrise=coucher de soleil > au coucher du soleil · night_sky=nuit > la nuit · snow=neige > sous la neige · blizzard=blizzard > dans le blizzard · storm=orage > sous l'orage · thunderstorm=orage > sous l'orage · lightning=éclairs > sous l'orage · tornado=tornade · haze=brume > dans la brume · rainbow=arc-en-ciel > sous un arc-en-ciel · aurora=aurore boréale > sous une aurore boréale
    # ; t ; ; 0
    cloudy=nuages > sous les nuages · blue_sky=ciel bleu > sous un ciel bleu · sky=ciel
    # espace ; c ; ; 2
    moon=lune · sun=soleil · celestial_body=astre · celestial_body_other=astre · telescope=télescope
    # ; i ; ; 2
    illustrations=illustration · painting=peinture · graffiti=graffiti · origami=origami · chart=graphique · diagram=schéma · map=carte · handwriting=écriture manuscrite · newspaper=journal · receipt=ticket de caisse · screenshot=capture d'écran · ticket=billet · polka_dots=motif à pois · rangoli=rangoli · printed_page=page imprimée · document=document · banner=bannière · flipchart=tableau de conférence · chalkboard=tableau noir · whiteboard=tableau blanc
    # sculpture ; c ; sculptures ; 2
    statue=statue · figurine=figurine · scarecrow=épouvantail · snowman=bonhomme de neige · sandcastle=château de sable · diorama=diorama
    # noël ; c ; ; 2
    christmas_decoration=décoration de Noël · christmas_tree=sapin de Noël · candy_cane=sucre d'orge
    # halloween ; c ; ; 2
    jack_o_lantern=citrouille d'Halloween
    # meuble ; c ; meubles ; 2
    furniture=meuble · armchair=fauteuil · bed=lit · bedding=literie · bench=banc · bookshelf=étagère · cabinet=armoire · chair=chaise · chair_other=chaise · chaise=méridienne · chandelier=lustre · crib=berceau · curtain=rideaux · desk=bureau · folding_chair=chaise pliante · high_chair=chaise haute · hammock=hamac · lamp=lampe · pillow=coussin · sofa=canapé · stool=tabouret · swivel_chair=fauteuil de bureau · table=table · tableware=vaisselle · fireplace=cheminée · swing_playground=balançoire · seesaw=balançoire
    # vêtement ; c ; vêtements ; 2
    clothing=vêtement · apron=tablier · bathrobe=peignoir · bowtie=nœud papillon · cloak=cape · costume=costume · fedora=chapeau · gown=robe longue · hat=chapeau · baseball_hat=casquette · beanie=bonnet · cowboy_hat=chapeau de cow-boy · sombrero=sombrero · sunhat=chapeau de soleil · headgear=couvre-chef · hoodie=sweat à capuche · jacket=veste · jeans=jean · kilt=kilt · kimono=kimono · lab_coat=blouse · leotard=justaucorps · military_uniform=uniforme militaire · mitten=moufles · glove=gants · glove_other=gants · necktie=cravate · poncho=poncho · sari=sari · scarf=écharpe · sock=chaussettes · suit=costume · tuxedo=smoking · swimsuit=maillot de bain · wedding_dress=robe de mariée · wetsuit=combinaison de plongée · umbrella=parapluie · textile=tissu
    # chaussures ; c ; chaussures ; 2
    footwear=chaussures · shoes=chaussures · boot=bottes · high_heel=talons hauts · loafer=mocassins · moccasin=mocassins · sandal=sandales · sneaker=baskets · ski_boot=chaussures de ski · snowshoe=raquettes
    # accessoire ; c ; accessoires ; 2
    backpack=sac à dos · bag=sac · briefcase=mallette · eyeglasses=lunettes · sunglasses=lunettes de soleil · jewelry=bijou · tiara=diadème · luggage=bagages · suitcase=valise · mask=masque · purse=sac à main · wallet=portefeuille · watch=montre · tattoo=tatouage · henna=henné · cosmetic_tool=maquillage
    # musique ; c ; instruments ; 3
    musical_instrument=instrument de musique · accordion=accordéon · bongo_drum=bongo · brass_music=cuivres · cello=violoncelle · clarinet=clarinette · drum=batterie · flute=flûte · guitar=guitare · harp=harpe · organ_instrument=orgue · piano=piano · saxophone=saxophone · string_instrument=instrument à cordes · tambourine=tambourin · trombone=trombone · trumpet=trompette · tuba=tuba · ukulele=ukulélé · violin=violon · woodwind=instrument à vent · xylophone=xylophone · cassette=cassette · cd=CD · headphones=casque audio · microphone=microphone · record=disque vinyle · speakers_music=enceintes · stereo=chaîne hi-fi · turntable=platine vinyle
    # technologie ; c ; appareils ; 2
    computer=ordinateur · computer_monitor=écran · computer_tower=ordinateur · computer_keyboard=clavier · computer_mouse=souris · laptop=ordinateur portable · phone=téléphone · payphone=cabine téléphonique · calculator=calculatrice · circuit_board=circuit imprimé · camera=appareil photo · tripod=trépied · television=télévision · printer=imprimante · diskette=disquette · joystick=manette · gamepad=manette · keypad=clavier · typewriter=machine à écrire · solar_panel=panneau solaire · electric_fan=ventilateur · microscope=microscope · binoculars=jumelles
    # jeu ; c ; jeux ; 2
    videogame=jeu vidéo · backgammon=backgammon · board_game=jeu de société · chess=échecs · dartboard=fléchettes · dice=dés · domino=dominos · foosball=baby-foot · jigsaw=puzzle · puzzles=puzzle · play_card=cartes à jouer · poker=poker · roulette=roulette · blocks=cubes
    # jouet ; c ; jouets ; 2
    toy=jouet · balloon=ballon · doll=poupée · kite=cerf-volant · puppet=marionnette · stuffed_animals=peluche · train_toy=petit train · vehicle_toy=petite voiture · trampoline=trampoline · slide_toy=toboggan · frisbee=frisbee · ferris_wheel=grande roue · carousel=manège · rollercoaster=montagnes russes · disco_ball=boule à facettes
    # sport ; c ; ; 2
    ball=balle · baseball_bat=batte de baseball · bleachers=gradins · barbell=haltères · dumbbell=haltères · golf_ball=balle de golf · golf_club=club de golf · ice_skates=patins à glace · medal=médaille · trophy=trophée · podium=podium · racquet=raquette · rollerskates=patins à roulettes · skateboard=skateboard · snowboard=snowboard · ski_equipment=skis · surfboard=planche de surf · scoreboard=tableau d'affichage · treadmill=tapis de course · puck=palet
    # objet ; c ; objets ; 2
    abacus=boulier · anvil=enclume · axe=hache · barrel=tonneau · bell=cloche · bottle=bouteille · bucket=seau · cage=cage · candle=bougie · candlestick=chandelier · chainsaw=tronçonneuse · clock=horloge · hourglass=sablier · sundial=cadran solaire · timepiece=horloge · coin=pièces de monnaie · currency=argent · money=argent · piggybank=tirelire · compass=boussole · corkscrew=tire-bouchon · decanter=carafe · easel=chevalet · extinguisher=extincteur · flag=drapeau · frame=cadre · gas_mask=masque à gaz · gears=engrenages · gift=cadeau · hammer=marteau · helmet=casque · hardhat=casque de chantier · hookah=narguilé · horseshoe=fer à cheval · hydrant=bouche d'incendie · jar=bocal · jug=cruche · kettle=bouilloire · keg=tonnelet · knife=couteau · lamppost=lampadaire · lantern=lanterne · license_plate=plaque d'immatriculation · light_bulb=ampoule · lighter=briquet · mailbox=boîte aux lettres · medicine=médicaments · megaphone=mégaphone · nest=nid · office_supplies=fournitures de bureau · paintbrush=pinceau · passport=passeport · pen=stylo · pot_cooking=casserole · saddle=selle · scissors=ciseaux · screwdriver=tournevis · sign=panneau · street_sign=panneau · skeleton=squelette · skull=crâne · spiderweb=toile d'araignée · stethoscope=stéthoscope · sticky_note=pense-bête · stopwatch=chronomètre · stroller=poussette · sword=épée · tent=tente · thermometer=thermomètre · tire=pneu · tool=outil · toolbox=boîte à outils · traffic_light=feu tricolore · vase=vase · watering_can=arrosoir · weight_scale=balance · wheel=roue · wheelbarrow=brouette · wheelchair=fauteuil roulant · yarn=pelote de laine · beehive=ruche · easter_egg=œuf de Pâques · fishtank=aquarium · fishbowl=bocal à poisson · teapot=théière · mug=tasse · cup=tasse · mousetrap=piège à souris · syringe=seringue · snowball=boule de neige · cigar=cigare · cigarette=cigarette · straw_hay=paille
    # lecture ; c ; livres ; 2
    book=livre · magazine=magazine · envelope=enveloppe · calendar=calendrier
    # cuisine ; m ; ; 3
    food=plat · antipasti=antipasti · biryani=biryani · bruschetta=bruschetta · burrito=burrito · caprese=salade caprese · casserole=gratin · coleslaw=coleslaw · curry=curry · dumpling=raviolis · edamame=edamame · egg=œuf · falafel=falafels · fondue=fondue · fried_chicken=poulet frit · fried_egg=œuf au plat · fries=frites · grilled_chicken=poulet grillé · guacamole=guacamole · gyoza=gyozas · hamburger=burger · hotdog=hot-dog · hummus=houmous · kebab=kebab · meat=viande · meatball=boulettes · beef=bœuf · steak=steak · ham=jambon · bacon=bacon · sausage=saucisse · salami=salami · pepperoni=pepperoni · spareribs=travers de porc · naan=naan · nachos=nachos · omelet=omelette · paella=paella · pasta=pâtes · spaghetti=spaghettis · pierogi=pierogis · pizza=pizza · quesadilla=quesadilla · quinoa=quinoa · ramen=ramen · rice=riz · risotto=risotto · rotisserie=rôtisserie · salad=salade · samosa=samoussas · sandwich=sandwich · satay=brochettes · sauerkraut=choucroute · scrambled_eggs=œufs brouillés · shawarma=chawarma · seafood=fruits de mer · shellfish=fruits de mer · shellfish_prepared=fruits de mer · mussel=moules · oyster=huîtres · soup=soupe · souvlaki=souvlaki · springroll=rouleaux de printemps · stir_fry=wok · sushi=sushis · tabbouleh=taboulé · taco=tacos · tapas=tapas · tempura=tempura · teriyaki=teriyaki · tortilla=tortillas · wonton=wontons · cheese=fromage · cereal=céréales · oatmeal=porridge
    # pain ; m ; pains ; 3
    bread=pain · bagel=bagel · croissant=croissant · pretzel=bretzel · white_bread=pain · baked_goods=pâtisserie · pita=pain pita
    # dessert ; m ; desserts ; 3
    dessert=dessert · baklava=baklava · birthday_cake=gâteau d'anniversaire · biscotti=biscottis · biscuit=biscuits · brownie=brownie · cake=gâteau · cake_regular=gâteau · candy=bonbons · candy_other=bonbons · caramel=caramel · cheesecake=cheesecake · chocolate=chocolat · chocolate_chip=pépites de chocolat · cookie=cookies · crepe=crêpes · cupcake=cupcake · donut=donut · flan=flan · frozen_dessert=glace · fruitcake=cake aux fruits · gingerbread=pain d'épices · ice_cream=glace · jelly=confiture · lollipop=sucettes · marshmallow=guimauves · muffin=muffin · pancake=pancakes · pastry=pâtisserie · pie=tarte · popsicle=esquimau · pudding=pudding · scone=scones · souffle=soufflé · strudel=strudel · sugar_cube=sucre · tiramisu=tiramisu · waffle=gaufres · wedding_cake=gâteau de mariage · yogurt=yaourt · popcorn=pop-corn · honey=miel
    # fruit ; m ; fruits ; 3
    fruit=fruit · apple=pomme · apricot=abricot · avocado=avocat · banana=banane · berry=baies · blackberry=mûres · blueberry=myrtilles · cantaloupe=melon · cherry=cerises · citrus_fruit=agrumes · coconut=noix de coco · cranberry=canneberges · durian=durian · fig=figues · grape=raisin · grapefruit=pamplemousse · guava=goyave · honeydew=melon · kiwi=kiwi · lemon=citron · lime=citron vert · lychee=litchis · mandarine=mandarines · mango=mangue · mangosteen=mangoustan · melon=melon · nectarine=nectarines · oranges=oranges · papaya=papaye · passionfruit=fruits de la passion · peach=pêches · pear=poires · persimmon=kakis · pineapple=ananas · plum=prunes · pomegranate=grenade · rambutan=ramboutans · raspberry=framboises · starfruit=carambole · strawberry=fraises · watermelon=pastèque · almond=amandes · cashew=noix de cajou · chestnut=châtaignes · macadamia=noix de macadamia · nut=noix · peanut=cacahuètes · pecan=noix de pécan · pistachio=pistaches · acorn=glands
    # légume ; m ; légumes ; 3
    vegetable=légume · artichoke=artichaut · arugula=roquette · asparagus=asperges · bean=haricots · beet=betteraves · bell_pepper=poivrons · broccoli=brocoli · carrot=carottes · cauliflower=chou-fleur · celery=céleri · corn=maïs · cucumber=concombre · daikon=radis blanc · eggplant=aubergines · garlic=ail · green_beans=haricots verts · habanero=piments · jalapeno=piments · kohlrabi=chou-rave · leek=poireaux · lettuce=laitue · onion=oignons · pea=petits pois · pepper_veggie=poivrons · potato=pommes de terre · pumpkin=citrouille · radish=radis · rhubarb=rhubarbe · spinach=épinards · tomato=tomates · turmeric=curcuma · zucchini=courgettes · pickle=cornichons
    # épice ; m ; épices ; 2
    seasonings=épices · spice=épices · chives=ciboulette · cilantro=coriandre · dill=aneth · herb=herbes aromatiques · lemongrass=citronnelle · mustard=moutarde · rosemary=romarin · sesame=sésame · wasabi=wasabi · wheat=blé · grain=céréales
    # boisson ; m ; boissons ; 3
    drink=boisson · beer=bière · bubble_tea=thé aux perles · cocktail=cocktail · coffee=café · coffee_bean=grains de café · juice=jus de fruits · liquor=spiritueux · margarita=margarita · martini=martini · milkshake=milk-shake · mojito=mojito · red_wine=vin rouge · sangria=sangria · smoothie=smoothie · soda=soda · sparkling_wine=champagne · tea_drink=thé · tequila=tequila · white_wine=vin blanc · wine=vin · wine_bottle=bouteille de vin
    # mythologie ; g ; ; 5
    goddess=déesse · deity=divinité · angel=ange · demon=démon · mythological_scene=mythologie
    # ; g ; ; 5
    king=roi · queen=reine · knight=chevalier · warrior=guerrier · samurai=samouraï · witch=sorcière · mermaid=sirène · superhero=super-héros · astronaut=astronaute · monk=moine · pirate=pirate · soldier=soldat
    # ; g ; ; 3
    couple=couple · hands=mains · eye=œil · lips=lèvres · team=équipe
    # imaginaire ; e ; ; 3
    dragon=dragon · unicorn=licorne · phoenix=phénix · monster=monstre · alien=extraterrestre
    # oiseau ; e ; oiseaux ; 3
    macaw=ara · kingfisher=martin-pêcheur · robin=rouge-gorge · duck=canard · goose=oie · rooster=coq
    # félin ; e ; félins ; 3
    black_panther=panthère noire · jaguar=jaguar
    # animal ; e ; animaux ; 3
    wolf=loup · bat_animal=chauve-souris · monkey=singe · gorilla=gorille · mouse_animal=souris · badger=blaireau · beaver=castor
    # insecte ; e ; insectes ; 3
    bumblebee=bourdon · grasshopper=sauterelle · mantis=mante religieuse
    # animal marin ; e ; animaux marins ; 3
    orca=orque · sand_dollar=dollar des sables · coral=corail
    # fleur ; e ; fleurs ; 2
    lotus=lotus · water_lily=nénuphar · poppy=coquelicot · lavender=lavande · hydrangea=hortensia · peony=pivoine · cherry_blossom=fleurs de cerisier · iris_flower=iris · magnolia=magnolia · wisteria=glycine · gerbera=gerbera · anemone=anémone · camellia=camélia · hibiscus=hibiscus · dried_flowers=fleurs séchées · wildflowers=fleurs des champs
    # plante ; e ; plantes ; 1
    succulent=plante grasse · aloe=aloès · leaf=feuille · monstera=monstera · bamboo=bambou · autumn_leaves=feuilles d'automne · pine_cone=pomme de pin
    # arbre ; e ; arbres ; 1
    birch=bouleau · cypress=cyprès · olive_tree=olivier
    # architecture ; c ; bâtiments ; 2
    modern_architecture=architecture moderne · brutalist_architecture=architecture brutaliste · cathedral=cathédrale · church=église · mosque=mosquée · temple=temple · pagoda=pagode · palace=palais · chalet=chalet · columns=colonnes · spiral_staircase=escalier en colimaçon · facade=façade · brick_wall=mur de briques · wall=mur · roof_tiles=tuiles · fortress=forteresse · suspension_bridge=pont suspendu
    # paysage ; l ; ; 3
    coast=côte > sur la côte · cove=crique > dans une crique · fjord=fjord > au bord d'un fjord · valley=vallée > dans une vallée · meadow=prairie > dans une prairie · flower_field=champ de fleurs > dans un champ de fleurs · field=champ > dans les champs · lagoon=lagon > au bord d'un lagon · savanna=savane > dans la savane · oasis=oasis > dans une oasis
    # paysage ; c ; ; 1
    waves=vagues · sandstone=grès · pebbles=galets · sand=sable
    # ville ; l ; ; 3
    night_city=ville la nuit > dans la ville la nuit · market=marché > au marché · subway=métro > dans le métro · rooftops=toits > sur les toits
    # intérieur ; l ; ; 2
    corridor=couloir > dans un couloir · workshop=atelier > dans un atelier · laboratory=laboratoire > dans un laboratoire · workspace=espace de travail
    # campagne ; l ; ; 3
    zen_garden=jardin zen > dans un jardin zen
    # lieu ; l ; ; 2
    art_gallery=galerie d'art > dans une galerie d'art · bookstore=librairie > dans une librairie · coffee_shop=café > au café
    # espace ; c ; ; 3
    earth=Terre · planet=planète · outer_space=espace · galaxy=galaxie · nebula=nébuleuse · milky_way=Voie lactée · spaceship=vaisseau spatial · satellite=satellite · eclipse=éclipse
    # ; t ; ; 1
    golden_hour=lumière dorée > dans une lumière dorée · neon=néons > sous les néons · backlight=contre-jour > à contre-jour · starry_sky=ciel étoilé > sous un ciel étoilé · rain=pluie > sous la pluie · smoke=fumée > dans la fumée · moonlight=clair de lune > au clair de lune · sunbeams=rayons de lumière > dans les rayons de lumière · frost=givre > sous le givre
    # ; i ; ; 2
    abstract_art=art abstrait · gradient=dégradé · iridescent=reflets irisés · watercolor=aquarelle · oil_painting=peinture à l'huile · engraving=gravure · pencil_drawing=dessin · ink_drawing=dessin à l'encre · collage=collage · comic=bande dessinée · manga=manga · anime=anime · pixel_art=pixel art · render=image de synthèse · film_still=image de film · double_exposure=double exposition · macro=gros plan > en gros plan · aerial=vue du ciel > vu du ciel · typography=typographie · logo=logo · poster=affiche · album_cover=pochette de disque · interface=interface · glitch=glitch · cyberpunk=cyberpunk · surrealism=surréalisme · psychedelic=psychédélisme · art_nouveau=art nouveau · art_deco=art déco · ukiyo_e=estampe japonaise · calligraphy=calligraphie · mosaic=mosaïque · fresco=fresque · infographic=infographie · floor_plan=plan · botanical_plate=planche botanique · old_photo=photo ancienne · mandala=mandala
    # sculpture ; c ; sculptures ; 3
    sculpture=sculpture · bust=buste · buddha=bouddha
    # vêtement ; c ; vêtements ; 2
    armor=armure · dress=robe · coat=manteau · raincoat=imperméable · veil=voile
    # accessoire ; c ; accessoires ; 2
    crown=couronne · halo=auréole · wings=ailes · ring=bague
    # objet ; c ; objets ; 2
    chalk=craie · logs=bûches · yin_yang=yin et yang · crystal=cristal · mirror=miroir · key=clé · perfume=parfum · ceramic=céramique · bowl=bol · notebook=carnet · letter=lettre · stamp=timbre · tarot=tarot · cross=croix · altar=autel · feather=plume · fossil=fossile · gemstone=pierre précieuse · snowflake=flocon de neige · robot=robot
    # voiture ; c ; voitures ; 3
    classic_car=voiture ancienne · pickup=pick-up
    # dessert ; m ; desserts ; 3
    fortune_cookie=biscuit chinois
    # cuisine ; m ; ; 3
    noodles=nouilles · breakfast=petit déjeuner
    # mode ; a ; ; 3
    fashion=mode
    # ; a ; ; 3
    ritual=rituel · embrace=étreinte · kiss=baiser · prayer=prière · meditation=méditation · picnic=pique-nique · jumping=saut
    """

    private static let signs = """
    # k : célèbre
    eiffel_tower=tour Eiffel @126 > Paris · arc_triomphe=Arc de triomphe @126 > Paris · notre_dame=Notre-Dame de Paris @133 > Paris · sacre_coeur=Sacré-Cœur @137 > Paris · louvre=Louvre @126 > Paris · pompidou=Centre Pompidou @126 > Paris · haussmann=immeuble haussmannien @151 > Paris
    mont_saint_michel=mont Saint-Michel @151 > France · versailles=Versailles @135 > France · big_ben=Big Ben @126 > Londres · tower_bridge=Tower Bridge @126 > Londres · liberty=statue de la Liberté @126 > New York · manhattan=Manhattan @126 > New York · times_square=Times Square @126 > New York
    brooklyn_bridge=pont de Brooklyn @126 > New York · golden_gate=Golden Gate @126 > San Francisco · colosseum=Colisée @126 > Rome · pisa=tour de Pise @126 > Italie · venice=Venise @126 · florence=Florence @130 · sagrada=Sagrada Família @126 > Barcelone
    alhambra=Alhambra @126 > Espagne · parthenon=Parthénon @126 > Athènes · santorini=Santorin @126 > Grèce · giza=pyramides de Gizeh @126 > Égypte · taj_mahal=Taj Mahal @126 > Inde · great_wall=Grande Muraille @126 > Chine · fuji=mont Fuji @126 > Japon
    tokyo=Tokyo @150 · kyoto=Kyoto @126 · sydney_opera=opéra de Sydney @126 > Sydney · burj=Burj Khalifa @126 > Dubaï · machu_picchu=Machu Picchu @126 > Pérou · christ_rio=Christ Rédempteur @126 > Rio de Janeiro · angkor=Angkor Vat @126 > Cambodge
    petra=Pétra @126 > Jordanie · stonehenge=Stonehenge @126 > Angleterre · grand_canyon=Grand Canyon @129 > États-Unis · amsterdam=Amsterdam @126 · marrakech=Maroc @126 · iceland=Islande @126 · mona_lisa=La Joconde @126 > Léonard de Vinci
    starry_night=La Nuit étoilée @126 > Van Gogh · great_wave=La Grande Vague @126 > Hokusai · pearl_earring=La Jeune Fille à la perle @126 > Vermeer · scream=Le Cri @126 > Munch · venus=La Naissance de Vénus @126 > Botticelli · porsche=Porsche @126 · ferrari=Ferrari @126
    vespa=Vespa @126 · mini_car=Mini @126 · beetle=Coccinelle @126 · kombi=combi Volkswagen @126 · citroen_ds=Citroën DS @126 · deuche=2 CV @136 · defender=Land Rover @126
    iphone=iPhone @126 > Apple · macbook=MacBook @126 > Apple · macintosh=Macintosh @134 > Apple · gameboy=Game Boy @126 > Nintendo · leica=Leica @126 · polaroid=Polaroid @148 · lego=Lego @126
    eames_chair=fauteuil Eames @126 > Eames · mario=Super Mario @126 > Nintendo · pikachu=Pokémon @126 · batman=Batman @126 · star_wars=Star Wars @126 · spiderman=Spider-Man @126 · harry_potter=Harry Potter @126
    barcelona_batllo=Casa Batlló @126 > Gaudí · park_guell=parc Güell @126 > Barcelone · lisbon=Lisbonne @126 · prague=Prague @126 · berlin_gate=porte de Brandebourg @126 > Berlin · hong_kong=Hong Kong @126 · las_vegas=Las Vegas @126
    hollywood=Hollywood @126 > Los Angeles · hagia_sophia=Sainte-Sophie @126 > Istanbul · saint_basil=Saint-Basile @126 > Moscou · niagara=chutes du Niagara @126 · uluru=Uluru @126 > Australie · yosemite=Yosemite @126 > États-Unis · monument_valley=Monument Valley @126 > États-Unis
    antelope=Antelope Canyon @126 > États-Unis · matterhorn=Cervin @126 > Alpes · etretat=Étretat @126 > Normandie · bali_terraces=Bali @126 · halong=baie d'Along @126 > Viêt Nam · cappadocia=Cappadoce @126 > Turquie · dolomites=Dolomites @126 > Italie
    cinque_terre=Cinque Terre @126 > Italie · pont_du_gard=pont du Gard @126 > France · carcassonne=Carcassonne @126 > France · chambord=Chambord @128 > France · moulin_rouge=Moulin Rouge @126 > Paris · marseille=Marseille @126 · flatiron=Flatiron Building @126 > New York
    empire_state=Empire State Building @126 > New York · fallingwater=Fallingwater @126 > Frank Lloyd Wright · guggenheim_bilbao=Guggenheim Bilbao @132 > Frank Gehry · guggenheim_ny=Guggenheim @126 > New York · habitat67=Habitat 67 @143 > Montréal · atomium=Atomium @126 > Bruxelles · neuschwanstein=Neuschwanstein @126 > Allemagne
    moai=Île de Pâques @126 · chichen_itza=Chichén Itzá @126 > Mexique · guernica=Guernica @148 > Picasso · the_kiss=Le Baiser @126 > Klimt · creation_adam=La Création d'Adam @126 > Michel-Ange · last_supper=La Cène @126 > Léonard de Vinci · vitruvian=L'Homme de Vitruve @126 > Léonard de Vinci
    nighthawks=Nighthawks @126 > Hopper · american_gothic=American Gothic @126 · liberty_people=La Liberté guidant le peuple @128 > Delacroix · medusa_raft=Le Radeau de la Méduse @139 > Géricault · wanderer=Le Voyageur contemplant une mer de nuages @126 > Friedrich · night_watch=La Ronde de nuit @126 > Rembrandt · meninas=Les Ménines @126 > Velázquez
    garden_delights=Le Jardin des délices @126 > Jérôme Bosch · venus_milo=Vénus de Milo @126 > Louvre · samothrace=Victoire de Samothrace @126 > Louvre · thinker=Le Penseur @126 > Rodin · david=David de Michel-Ange @126 > Michel-Ange · tutankhamun=Toutânkhamon @126 > Égypte antique · totoro=Totoro @126 > Studio Ghibli
    mickey=Mickey @126 > Disney · snoopy=Snoopy @126 · tintin=Tintin @126 > Hergé · asterix=Astérix @126 · hello_kitty=Hello Kitty @126 · superman=Superman @126 · wonder_woman=Wonder Woman @126
    iron_man=Iron Man @126 > Marvel · captain_america=Captain America @126 > Marvel · sonic=Sonic @126 · minecraft=Minecraft @126 · simpsons=Les Simpson @126 · godzilla=Godzilla @126 · gundam=Gundam @126
    naruto=Naruto @126 · dragon_ball=Dragon Ball @126 · sailor_moon=Sailor Moon @126 · barbie=Barbie @126 · playmobil=Playmobil @126 · switch=Nintendo Switch @126 > Nintendo · playstation=PlayStation @126
    xbox=Xbox @126 · apple_watch=Apple Watch @126 > Apple · airpods=AirPods @126 > Apple · ipad=iPad @126 > Apple · ipod=iPod @126 > Apple · imac_g3=iMac @126 > Apple · walkman=Walkman @126
    converse=Converse @126 · jordan=Air Jordan @126 > Nike · adidas=Adidas @126 · dr_martens=Dr. Martens @126 · birkenstock=Birkenstock @126 · moka=cafetière italienne @126 · chemex=Chemex @126
    kitchenaid=KitchenAid @126 · tesla=Tesla @126 · mustang=Mustang @126 · fiat500=Fiat 500 @126 · lamborghini=Lamborghini @126 · delorean=DeLorean @126 · bmw=BMW @126
    mercedes=Mercedes @126 · renault4=Renault 4 @126 · harley=Harley-Davidson @126 · stratocaster=Stratocaster @126 · les_paul=Les Paul @126 · synth=synthétiseur @126 · hasselblad=Hasselblad @126
    panton=chaise Panton @126 > Verner Panton · barcelona_chair=fauteuil Barcelona @126 > Mies van der Rohe · wassily=fauteuil Wassily @126 > Marcel Breuer · tolix=chaise Tolix @126 · bouroullec_ghost=chaise Louis Ghost @126 > Philippe Starck · rubiks=Rubik's Cube @126 · mars=Mars @126 > espace
    saturn=Saturne @126 > espace · dna=ADN @126 > science · anatomy=anatomie @126 > science · tea_ceremony=cérémonie du thé @126 > Japon · sushi_plate=sushi @126 > cuisine japonaise · latte_art=latte art @126 > café
    # a : artiste
    van_gogh=Van Gogh @149 · monet=Monet @126 · klimt=Klimt @140 · matisse=Matisse @133 · mondrian=Mondrian @136 · kandinsky=Kandinsky @156 · hokusai=Hokusai @126
    hopper=Hopper @128 · rembrandt=Rembrandt @131 · vermeer=Vermeer @126 · caravaggio=Caravage @135 · cezanne=Cézanne @144 · gauguin=Gauguin @135 · degas=Degas @126
    schiele=Schiele @157 · modigliani=Modigliani @137 · rousseau=Douanier Rousseau @126 · mucha=Mucha @126 · banksy=Banksy @127 · haring=Keith Haring @126 · kusama=Kusama @126
    klee=Paul Klee @148 · malevich=Malevitch @136 · hiroshige=Hiroshige @126
    # i : technique
    pencil=dessin au crayon @118 · isometric=isométrique @114 · line_art=dessin au trait @114 · movie_poster=affiche de film @114 · book_cover=couverture de livre @108 · packaging=emballage @95 · website=site web @114
    icons=icônes @114 · pattern=motif @121 · embroidery=broderie @114 · tapestry=tapisserie @123 · carpet=tapis @114 · pottery=poterie @114 · meme=mème @114
    # s : style
    minimalist=minimalisme @98 · brutalist=brutalisme @119 · bauhaus=bauhaus @120 · vintage=vintage @108 · baroque=baroque @128 · gothic=gothique @128 · steampunk=steampunk @114
    vaporwave=vaporwave @128 · pop_art=pop art @112 · impressionism=impressionnisme @127 · cubism=cubisme @130 · renaissance=Renaissance @133 · medieval=Moyen Âge @114 · antique=Antiquité @121
    egyptian=Égypte antique @116 · japanese=Japon @122 · street_art=art urbain @118 · geometric=géométrique @121 · floral=motif floral @124
    # m : matière
    wood=bois @112 · marble=marbre @110 · leather=cuir @110 · concrete=béton @106 · glass=verre @115 · steel=métal @114 · brass=laiton @110
    gold=or @110 · stone=pierre @115 · velvet=velours @118 · wool=laine @108 · denim=denim @110 · silk=soie @118 · rattan=rotin @110
    terrazzo=terrazzo @110 · terracotta=terre cuite @120 · tiles_wall=carrelage @110 · lace=dentelle @110 · fur=fourrure @110 · rust=rouille @110
    # o : objet
    necklace=collier @110 · earrings=boucles d'oreilles @110 · sweater=pull @110 · trousers=pantalon @110 · skirt=jupe @110 · nails=manucure @110 · terrace=terrasse @110
    tiny_house=petite maison @110
    # v : vue
    long_exposure=pose longue @117 · still_life=nature morte @120 · fashion_photo=photo de mode @111 · street_photo=photo de rue @121 · panorama=panorama @132 · analog=argentique @114
    # h : ambiance
    cozy=chaleureux @95 · dreamy=onirique @119 · serene=calme @125 · lonely=solitude @130 · romantic=romantique @112 · mysterious=mystérieux @120
    """
}
