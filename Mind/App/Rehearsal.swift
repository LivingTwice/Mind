#if DEBUG
import SwiftUI
import VisionKit

/// Répétition scriptée, réservée à la version de contrôle : l'app se pilote et se photographie elle-même.
@MainActor enum Rehearsal {
    private static var failures = 0
    static func begin(_ model: Model, _ quick: QuickPanel) {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["MIND_SCRIPT"], let raw = try? String(contentsOfFile: path, encoding: .utf8) else { return }
        let shots = URL(fileURLWithPath: env["MIND_SHOTS"] ?? NSTemporaryDirectory())
        Task {
            // Les toutes premières images de la fenêtre, telles que l'œil les reçoit.
            if env["MIND_FIRST"] != nil {
                let zero = Date(); var seen: [(Int, CGImage)] = []
                for _ in 0..<14 { if let i = grab(window()) { seen.append((Int(Date().timeIntervalSince(zero) * 1000), i)) }; try? await Task.sleep(for: .milliseconds(60)) }
                for (t, i) in seen { try? NSBitmapImageRep(cgImage: i).representation(using: .jpeg, properties: [:])?.write(to: shots.appending(path: "premier-\(String(format: "%04d", t)).jpg")) }
            }
            try? await Task.sleep(for: .milliseconds(900))
            for line in raw.components(separatedBy: "\n") where !line.clean.isEmpty && !line.hasPrefix("#") {
                let parts = line.clean.split(separator: " ", maxSplits: 1).map(String.init), arg = parts.count > 1 ? parts[1] : ""
                await run(parts[0], arg, model, quick, shots)
            }
            print("RÉPÉTITION TERMINÉE, échecs : \(failures)"); fflush(stdout)
            model.store.flush(); exit(failures == 0 ? 0 : 2)
        }
    }
    /// La fenêtre observée : celle de la grille, sauf quand un essai porte sur une autre.
    static weak var stage: NSWindow?
    static func window() -> NSWindow? { stage ?? NSApp.windows.first { $0.identifier?.rawValue.contains("main") == true } }
    private static func grab(_ w: NSWindow?) -> CGImage? {
        typealias Grab = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let w, let f = dlsym(dlopen(nil, RTLD_NOW), "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(f, to: Grab.self)(.null, 8, UInt32(w.windowNumber), 1 | 8)?.takeRetainedValue()
    }
    static func shoot(_ w: NSWindow?, _ to: URL) {
        guard let image = grab(w) else { print("capture vide"); return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: to)
    }
    private static func card(_ name: String, _ m: Model) -> Card? { m.store.cards.values.filter { $0.name.folded.contains(name.folded) || ($0.facts["Fichier"] ?? "").folded.contains(name.folded) || $0.kind.rawValue == name || $0.id == name }.max { $0.touched < $1.touched } }
    /// Un essai à blanc : on regarde sans compter, le temps que l'autre Mac réponde.
    private static var trial: Bool?
    private static func check(_ ok: Bool, _ what: String) { if trial != nil { if !ok { trial = false }; return }; print(ok ? "✓ \(what)" : "✗ \(what)"); fflush(stdout); if !ok { failures += 1 } }

    private static func run(_ verb: String, _ arg: String, _ m: Model, _ quick: QuickPanel, _ shots: URL) async {
        switch verb {
        case "wait": try? await Task.sleep(for: .milliseconds(Int((Double(arg) ?? 1) * 1000)))
        case "shot": shoot(window(), shots.appending(path: arg + ".png"))
        case "quickshot": shoot(quick.panel, shots.appending(path: arg + ".png"))
        case "size": let p = arg.split(separator: " ").compactMap { Double($0) }; window()?.setFrame(NSRect(x: 40, y: 60, width: p[0], height: p[1]), display: true)
        case "look": m.look = arg
        case "density": m.density = Double(arg) ?? 250
        case "minimal": m.minimal = arg == "on"
        case "front": check(await front(), "fenêtre devant")
        case "page": withAnimation(.glide) { m.page = arg == "spaces" ? .spaces : arg == "serendipity" ? .serendipity : arg == "all" ? .all : .space(m.store.spaces.first { $0.name.folded == arg.folded }?.id ?? "") }
        case "search": withAnimation(.glide) { m.query.text = arg }
        case "commit": m.commit()
        case "clear": withAnimation(.glide) { m.query = Query() }
        case "searching": withAnimation(.glide) { m.searching = arg == "on" }
        case "compose": withAnimation(.glide) { m.composing = arg == "on" }
        case "open": if let c = card(arg, m) { m.open(c.id) } else { check(false, "carte \(arg) introuvable") }
        case "close": m.close()
        case "ailleurs":
            // ailleurs Nom > 4 : ce que le dehors propose autour de cette carte, et combien il en faut au moins. « garde » prend la première.
            let p = arg.components(separatedBy: " > "); guard let c = card(p[0], m) else { check(false, "carte \(arg)"); break }
            await Net.calm() // Un autre essai a pu épuiser la patience de l'encyclopédie.
            let t = Date(); var s = Echoes.Seed(cards: [c]); if c.kind.isPicture, let i = Eye.thumbnail(m.store.file(Vibe.face(c)), 448) { var l = Look(); (l.hues, l.mood) = Look.glance(i); l.print = Look.gaze(i); s.looks = [l] }
            let found = await Echoes.like(s); print("   mots : \(c.kind.isPicture ? Echoes.words([c]) : c.mindTags)")
            for e in found { print(String(format: "   %.2f ", e.near) + "\(e.listing.title.clipped(60)) | \(e.listing.author) | \(e.listing.detail.clipped(50)) | \(e.source) \(e.licence)") }
            check(found.count >= Int(p.dropFirst().first ?? "1") ?? 1, "\(p[0]) : \(found.count) trouvailles en \(String(format: "%.1f", Date().timeIntervalSince(t))) s")
            if p.last == "garde", let e = found.first { let n = m.store.alive.count; let ok = await m.keeper.welcome(e); check(ok && m.store.alive.count == n + 1, "« \(e.listing.title) » est gardée") }
        case "site":
            // Garde un site entier et dit ce qu'il en reste.
            // site sive.rs > 20 : combien de pages il en faut au moins.
            let want = arg.components(separatedBy: " > ").dropFirst().first.flatMap(Int.init) ?? 2, arg = arg.components(separatedBy: " > ")[0]
            guard let c = m.store.alive.first(where: { !arg.isEmpty && $0.url.contains(arg) }) ?? card(arg, m) else { check(false, "carte \(arg)"); break }; let t = Date(); m.keeper.travel(c.id)
            while m.keeper.voyages[c.id] != nil, Date().timeIntervalSince(t) < 60 { try? await Task.sleep(for: .milliseconds(100)) }
            m.store.flush(); let b = await m.store.fetch(c.id); print("site : \(m.store[c.id]?.facts["Pages gardées"] ?? "0") pages, \(b.blocks.count) blocs, \(b.text.count) car., \(b.blocks.filter { $0.form == .image }.count) images, \(m.store[c.id]?.facts["Lecture"] ?? "") en \(Int(Date().timeIntervalSince(t))) s"); check(Int(m.store[c.id]?.facts["Pages gardées"] ?? "0") ?? 0 >= want && m.store[c.id]?.isReadable == true && b.text.count > 2000, "\(arg) se lit hors ligne"); for h in b.blocks.filter({ $0.form == .heading && $0.level == 2 }).prefix(12) { print("   § \(h.text)") }
        case "step": m.step(Int(arg) ?? 1)
        // Livre ouvert : tourner, chercher, sauter, dire où l'on en est.
        case "links":
            // Lit une liste d'adresses et dit ce que chacune devient, sans rien ranger.
            let tagged = arg.hasSuffix(" +tags"), list = ((try? String(contentsOfFile: arg.replacingOccurrences(of: " +tags", with: ""), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init).filter { $0.hasPrefix("http") }, media = m.store.db.media
            await withTaskGroup(of: Void.self) { group in
                var line = list[...]
                @MainActor func one(_ u: String) async {
                    let t = Date(); var c = Card(.site); c.url = u; if let url = u.webURL { c.kind = Links.guess(url) ?? .site }
                    let first = await Links.glimpse(c, media: media), quick = Int(Date().timeIntervalSince(t) * 1000)
                    let (f, body) = await Links.fill(c, media: media, curious: true)
                    let facts = f.facts.filter { !["embed", "preview", "Source", "shot"].contains($0.key) }.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.prefix(26))" }.joined(separator: ", ")
                    print("\(f.phase == .failed ? "✗" : "·") [\(f.kind.rawValue)] \(f.title.prefix(60)) — \(f.author.prefix(30)) | couv \(f.cover.isEmpty ? "NON" : String(format: "%.2f", f.aspect)) | \(facts) | texte \(f.text.count), corps \(body.blocks.count) | listes \(f.lists.mapValues(\.count)) | aperçu \(first == nil ? "non" : "\(quick) ms \(first?.kind.map { "[\($0.rawValue)] " } ?? "")\(first?.title.prefix(30) ?? "") \(first?.art == nil ? "sans image" : "image")") | total \(Int(Date().timeIntervalSince(t) * 1000)) ms\n    \(u)")
                    if tagged { let r = await Tagger.read(Tagger.source(f, body), vocabulary: []); print("    TAGS \(f.title.prefix(40)) → \(r?.tags.joined(separator: " · ") ?? "ÉCHEC")\n         \(r?.tldr.prefix(220) ?? "")") }; fflush(stdout)
                }
                for _ in 0..<7 { if let u = line.popFirst() { group.addTask { await one(u) } } }
                for await _ in group { if let u = line.popFirst() { group.addTask { await one(u) } } }
            }
        case "fit": let p = arg.components(separatedBy: " > "); if let c = card(p[0], m) { m.fit(c.id, with: URL(fileURLWithPath: p[1])) } else { check(false, "carte \(p[0])") }
        case "tags":
            // Compare les tags d'aujourd'hui à ceux du moteur, sans rien enregistrer. « tags 0 2 » : une carte sur deux.
            let p = arg.split(separator: " ").compactMap { Int($0) }; var words = m.store.ownTags
            for (i, c) in m.store.alive.sorted(by: { $0.id < $1.id }).enumerated() where !c.kind.isPicture && i % (p.last ?? 1) == p.first ?? 0 {
                let body = await m.store.fetch(c.id), t = Date(), s = await Task.detached { Tagger.source(c, body) }.value, r = await Tagger.read(s, vocabulary: words)
                for x in r?.tags ?? [] { words.append((x, 1)) }
                print("— [\(c.kind.rawValue)] \(c.name.prefix(56)) (\(c.author.prefix(22))) \(s.sample.count) car., \(String(format: "%.1f", Date().timeIntervalSince(t))) s\n   avant \(c.mindTags.joined(separator: " · "))\n   après \(r?.tags.joined(separator: " · ") ?? "ÉCHEC")\n   \(r?.tldr.prefix(200) ?? "")"); fflush(stdout)
            }
        case "free": let p = arg.components(separatedBy: " | "), t = Date(), f = await Catalog.free(p[0], p[1]); print("libre : \(p[0]) → \(f.map { "\($0)" } ?? "rien") en \(Int(Date().timeIntervalSince(t) * 1000)) ms")
        case "borrow": let p = arg.components(separatedBy: " > "); if let c = card(p[0], m) { let ok = await m.keeper.borrow(Catalog.Free(title: "Essai", url: p[1], size: 0, french: true), for: c.id); print("emprunt : \(ok), fichier \(m.store[c.id]?.media ?? "")"); fflush(stdout) }
        case "paper":
            for _ in 0..<200 where m.folio == nil { try? await Task.sleep(for: .milliseconds(10)) }
            guard let f = m.folio as? Paper else { check(false, "document ouvert"); break }
            let p = arg.split(separator: " ", maxSplits: 1).map(String.init), t = Date()
            while !f.ready, !f.failed, Date().timeIntervalSince(t) < 8 { try? await Task.sleep(for: .milliseconds(5)) }
            switch p.first ?? "" {
            case "turn": f.turn(Int(p[1]) ?? 1)
            case "search": f.drawer = .search; f.words = p[1]; try? await Task.sleep(for: .milliseconds(900))
            case "hit": let i = Int(p[1]) ?? 0; if f.hits.indices.contains(i) { print("résultat : \(f.hits[i].text)"); f.open(f.hits[i]) } else { check(false, "résultat \(i) sur \(f.hits.count)") }
            case "drawer": f.drawer = p.count > 1 ? ["contents": .contents, "passages": .passages, "search": .search][p[1]] : nil
            case "jump": f.jump(Double(p[1]) ?? 0)
            case "entry": if let e = f.contents.dropFirst(Int(p[1]) ?? 0).first { f.open(e) } else { check(false, "titre \(p[1])") }
            case "back": f.back()
            case "choose": if let d = f.view.document, let s = d.findString(p[1], withOptions: .caseInsensitive).first { f.view.setCurrentSelection(s, animate: false) } else { check(false, "phrase \(p[1])") }; try? await Task.sleep(for: .milliseconds(200))
            case "keep": check(f.bubble != nil, "passage choisi « \(f.bubble?.text.prefix(80) ?? "") »"); f.keepSelection?()
            case "tone": UserDefaults.standard.set(p[1], forKey: "readerTone")
            case "voice": print("voix : \(await f.rest().prefix(120))")
            default: break
            }
            try? await Task.sleep(for: .milliseconds(420))
            print("document : page \(f.page + 1)/\(f.pages), double \(f.spread), \(String(format: "%.1f", f.progress * 100)) %, titre « \(f.entry?.title ?? "") », table \(f.contents.count), résultats \(f.hits.count), retour \(f.strayed), échec \(f.failed), surlignés \(f.view.visiblePages.flatMap(\.annotations).filter { $0.userName == "mind" }.count)"); fflush(stdout)
        case "ecrire":
            // La feuille où l'on écrit : choisir une phrase, placer le curseur, relire ce qui est écrit.
            // La page ouverte passe avant le carnet de la grille, qui reste dessous.
            func all(_ v: NSView?) -> [NotePad] { guard let v else { return [] }; return (v as? NotePad).map { [$0] } ?? v.subviews.flatMap(all) }
            let pads = all(window()?.contentView).filter { !$0.isHiddenOrHasHiddenAncestor }
            // « Ce que j'en pense » est une feuille aussi, plus petite que la page.
            func area(_ p: NotePad) -> CGFloat { (p.enclosingScrollView?.frame.width ?? 0) * (p.submit == nil ? 1 : 0.01) }
            guard let v = arg.hasPrefix("memo ") ? pads.min(by: { area($0) < area($1) && $0.submit == nil }) : pads.max(by: { area($0) < area($1) }) else { check(false, "feuille ouverte"); break }
            let p = (arg.hasPrefix("memo ") ? String(arg.dropFirst(5)) : arg).split(separator: " ", maxSplits: 1).map(String.init)
            switch p.first ?? "" {
            case "choose": let q = (v.string as NSString).range(of: p[1]); if q.location == NSNotFound { check(false, "phrase \(p[1])") } else { v.window?.makeFirstResponder(v); v.scrollRangeToVisible(q); v.setSelectedRange(q); try? await Task.sleep(for: .milliseconds(450)) }
            case "after": let q = (v.string as NSString).range(of: p[1]); v.window?.makeFirstResponder(v); v.setSelectedRange(NSRange(location: NSMaxRange(q), length: 0)); v.scrollRangeToVisible(v.selectedRange())
            case "end": v.window?.makeFirstResponder(v); v.setSelectedRange(NSRange(location: (v.string as NSString).length, length: 0)); v.scrollRangeToVisible(v.selectedRange())
            case "put": v.window?.makeFirstResponder(v); v.insertText(p[1].replacingOccurrences(of: "\\n", with: "\n"), replacementRange: v.selectedRange())
            case "head": v.apply(.head(Int(p[1]) ?? 1))
            case "undo": v.undoManager?.undo()
            case "hunt": (v.delegate as? Writer)?.hunt(); if p.count > 1 { (v.delegate as? Writer)?.needle = p[1] }
            case "swap": (v.delegate as? Writer)?.swap = p[1]; (v.delegate as? Writer)?.replace(all: true)
            case "quit": (v.delegate as? Writer)?.quit()
            case "lift": (v.delegate as? Writer)?.lift()
            case "paste": NSPasteboard.general.clearContents(); NSPasteboard.general.declareTypes([.string, .html], owner: nil); NSPasteboard.general.setString("texte nu", forType: .string); NSPasteboard.general.setString(p[1], forType: .html); v.window?.makeFirstResponder(v); v.paste(nil)
            case "is": check(v.string == p[1].replacingOccurrences(of: "\\n", with: "\n"), "texte « \(v.string.replacingOccurrences(of: "\n", with: "⏎")) »")
            case "has":
                // La page peut encore être en train d'arriver.
                let want = p[1].replacingOccurrences(of: "\\n", with: "\n"); var said = v.string
                for _ in 0..<20 where !said.contains(want) { try? await Task.sleep(for: .milliseconds(100)); said = all(window()?.contentView).filter { !$0.isHiddenOrHasHiddenAncestor }.first { $0.string.contains(want) }?.string ?? said }
                check(said.contains(want), "la page contient « \(p[1]) »\(said.contains(want) ? "" : " : \(said.replacingOccurrences(of: "\n", with: "⏎"))")")
            default: print("[[\(v.string)]]")
            }
            try? await Task.sleep(for: .milliseconds(120))
        case "habit": let p = arg.split(separator: " ").map(String.init); if p[1] == "on" || p[1] == "off" { UserDefaults.standard.set(p[1] == "on", forKey: p[0]) } else { UserDefaults.standard.set(Double(p[1]) ?? 0, forKey: p[0]) }
        case "meme":
            let p = arg.components(separatedBy: " > ")
            switch p[0] {
            case "off": m.trail = []
            case "back": m.unvibe()
            case "ear": UserDefaults.standard.set(p[1], forKey: "vibeEar")
            case "settle": let t = Date(); while m.vibes.looking, Date().timeIntervalSince(t) < 60 { try? await Task.sleep(for: .milliseconds(50)) }; print("regardé \(m.vibes.total) images en \(Int(Date().timeIntervalSince(t) * 1000)) ms")
            case "list": if let id = m.trail.last { for e in Look.Ear.allCases { print("\(e.rawValue) : " + m.vibes.board(id, e).prefix(16).map { "\($0.card.name.clipped(24)) \(String(format: "%.2f", $0.near))" }.joined(separator: " · ")) } }
            case "first": if let id = m.trail.last, let e = Look.Ear(rawValue: p[1]) { let l = m.vibes.board(id, e).map(\.card.name); check(l.first?.folded.contains(p[2].folded) == true, "le plus proche en \(p[1]) est \(l.first ?? "rien"), attendu \(p[2])") }
            case "far": if let id = m.trail.last, let e = Look.Ear(rawValue: p[1]) { let l = m.vibes.board(id, e).map(\.card.name); check(!l.contains { $0.folded.contains(p[2].folded) }, "\(p[2]) n’est pas sur le mur de \(p[1])") }
            case "why": if let id = m.trail.last, let a = m.vibes.look(id), let c = card(p[1], m), let b = m.vibes.look(c.id) { print("\(p[1]) : sujet \(a.matter(b).map { String(format: "%.2f", $0) } ?? "-"), teintes \(a.tint(b).map { String(format: "%.2f", $0) } ?? "-"), air \(a.air(b).map { String(format: "%.2f", $0) } ?? "-")") }
            case "sheet": if let id = m.trail.last, let c = m.store[id], let i = VibeBoard.sheet(c, m.vibes.board(id, .all).map(\.card), m.store) { try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: shots.appending(path: p[1] + ".png")) }
            default: if let c = card(p[0], m) { m.vibe(c.id); try? await Task.sleep(for: .milliseconds(700)); check(!m.trail.isEmpty, "le mur de \(p[0]) s’ouvre") } else { check(false, "carte \(p[0]) introuvable") }
            }
        case "livre":
            let p = arg.components(separatedBy: " > ")
            if p[0] == "new" { m.newBook(p.count > 1 ? p[1] : "", author: p.count > 2 ? p[2] : nil); try? await Task.sleep(for: .milliseconds(900)); check(Desk.current != nil, "le bureau s’ouvre"); break }
            guard let d = Desk.current else { check(false, "un livre ouvert"); break }
            switch p[0] {
            case "mode": d.mode = Desk.Mode(rawValue: p[1]) ?? .write
            case "side": d.side = p[1] == "off" ? nil : Desk.Side(rawValue: p[1])
            case "plan": d.plan = p[1] == "on"
            case "add": d.add(Manuscript.Leaf.Role(rawValue: p[1]) ?? .chapter, p.count > 2 ? p[2] : "", p.count > 3 ? p[3].replacingOccurrences(of: "\\n", with: "\n") : "")
            case "take": d.take(URL(fileURLWithPath: p[1]))
            case "go": let l = d.book.live; if let x = l.first(where: { $0.title.folded.contains(p[1].folded) }) ?? l[safe: (Int(p[1]) ?? 0) - 1] { d.go(x.id) } else { check(false, "chapitre \(p[1])") }
            case "move": let l = d.book.live; if let x = l.first(where: { $0.title.folded.contains(p[1].folded) }) { d.shift(x.id, Int(p[2]) ?? 1) }
            case "title": let id = d.leaf.id; d.alter(id) { $0.title = p[1] }
            case "split": if let v = d.writer.pad { d.split(at: v.selectedRange().location) }
            case "merge": d.merge(d.leaf.id)
            case "remove": d.remove(d.leaf.id)
            case "polish": d.polish()
            case "pads":
                func every(_ v: NSView?) -> [NotePad] { guard let v else { return [] }; return (v as? NotePad).map { [$0] } ?? v.subviews.flatMap(every) }
                for v in every(window()?.contentView) { let s = v.enclosingScrollView!; print("feuille \(v === d.writer.pad ? "du bureau" : "autre") écrivain \(v.delegate === d.writer) composeur \(v.submit != nil) cachée \(v.isHiddenOrHasHiddenAncestor) cadre \(v.frame) vue \(s.contentView.bounds) marge \(v.textContainerInset) « \(v.string.prefix(24)) »") }
            case "scroll": let y = d.writer.pad?.enclosingScrollView?.contentView.bounds.minY ?? -1; check(abs(y - d.writer.scroll) < 1, "le titre suit la page : \(Int(d.writer.scroll)) pour \(Int(y))")
            case "picture": if let b = try? Data(contentsOf: URL(fileURLWithPath: p[1])) { d.writer.dropImage?(b) } else { check(false, "image \(p[1])") }
            case "own": if let b = try? Data(contentsOf: URL(fileURLWithPath: p[1])), let e = b.imageExtension, let n = try? Store.keep(b, e, in: m.store.db.media) { var f = d.book.face ?? .init(); f.image = n; d.book.face = f } else { check(false, "image \(p[1])") }
            case "append": if let c = card(p[1], m) { m.append(c, to: d.id) }
            case "has": let s = d.book.live.map { $0.title + "\n" + $0.text }.joined(separator: "\n"); check(s.contains(p[1]), "le livre contient « \(p[1]) »")
            case "style": d.book.shape.adopt(p[1])
            case "trim": d.book.shape.trim = p[1]
            case "spread": d.spread = Int(p[1]) ?? 0
            case "goal": d.book.goal = Int(p[1]) ?? 0; d.book.daily = 300
            case "sheet": d.book.subtitle = p[1]; d.book.publisher = p.count > 2 ? p[2] : ""; d.book.blurb = p.count > 3 ? p[3] : ""
            case "face": var f = d.book.face ?? .init(); let v = p[1].split(separator: " ").compactMap { Int($0) }; f.layout = v[0]; f.palette = v[1]; f.motif = v[2]; f.type = v[3]; f.seed = v[4]; d.book.face = f
            case "export":
                d.part(); m.store.flush(); let t = Date(); guard let c = m.store[d.id] else { break }; let body = m.store.body(c.id), g = Cargo(items: [.init(card: c, body: body, cover: body.book.flatMap { Desk.cover($0, c.title, c.author, c, m.store.db.media) })], name: c.name, media: m.store.db.media)
                for f in Cargo.offered([c]) { let x = await Task.detached { g.files(f) }.value; try? Cargo.write(x.enumerated().map { i, y in var y = y; if i == 0 { y.name = "livre-\(f.rawValue)." + URL(fileURLWithPath: y.name).pathExtension }; return y }, in: shots); print("export \(f.name) : \((x.first?.weight ?? 0) / 1024) Ko"); check((x.first?.weight ?? 0) > 300, "l’export \(f.name) n’est pas vide") }
                print("exports en \(Int(Date().timeIntervalSince(t) * 1000)) ms")
            case "become": if let f = Form(rawValue: p[1]) { d.become(f) }
            case "form": d.part(); check(d.form.rawValue == p[1] && m.store[d.id]?.facts["Forme"] == Form(rawValue: p[1])?.label, "la forme est \(d.form.rawValue), la carte dit \(m.store[d.id]?.facts["Forme"] ?? "rien")")
            case "source": var s = Source(Source.Kind(rawValue: p[1]) ?? .book); for x in p.dropFirst(2) { let kv = x.components(separatedBy: "="); if let f = Source.Field(rawValue: kv[0]) { s[f] = kv.dropFirst().joined(separator: "=") } }; print("clé \(d.keep(s))")
            case "cherche": if let n = References.number(p[1]) { let s = await References.find(n); print("\(n.said) : \(s.map { "\($0.kind.label), \($0.data.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " | "))" } ?? "rien")"); check(s?[.title].folded.contains(p[2].folded) == true, "la fiche de \(p[1])") } else { check(false, "\(p[1]) n’est pas un numéro") }
            case "sources": check(d.book.sources.count == Int(p[1]), "\(d.book.sources.count) sources")
            case "card": if let c = card(p[1], m) { print("clé \(d.keep(Source.from(c)))") }
            case "cite": d.cite(p[1], p.count > 2 ? p[2] : "")
            case "rename": d.rename(p[1], p[2])
            case "edit": d.editing = p[1] == "off" ? nil : p[1]; d.side = .sources
            case "citing": d.book.citing = Citer.Style(rawValue: p[1]) ?? .apa
            case "slot": d.book.sheet[p[1]] = p[2].replacingOccurrences(of: "\\n", with: "\n")
            case "label": let l = d.label(p[1]); check(l == p[2], "\(p[1]) se lit « \(l ?? "rien") »")
            case "issues": try? await Task.sleep(for: .milliseconds(1000)); print(d.issues.map { "· " + $0.text }.joined(separator: "\n")); if p.count > 1 { check(d.issues.contains { $0.text.contains(p[1]) } == !(p.count > 2), "« \(p[1]) »\(p.count > 2 ? " n’est plus" : " est") signalé") }
            case "targets": print((d.opus?.targets ?? []).map { "\($0.id) → \($0.said)" }.joined(separator: "\n"))
            case "roles": let r = d.book.live.map(\.role.rawValue).joined(separator: ","); check(r == p[1], "rôles \(r)")
            case "recast": let id = d.leaf.id; d.alter(id) { $0.role = Manuscript.Leaf.Role(rawValue: p[1]) ?? .chapter }; d.book.settle(only: id)
            case "shelve": d.shelve()
            case "words": check(d.words == Int(p[1]), "\(d.words) mots dans le livre")
            case "count": check(d.book.live.count == Int(p[1]), "\(d.book.live.count) morceaux dans le livre : \(d.book.live.map { d.book.name($0) })")
            case "here": check(d.leaf.title.folded.contains(p[1].folded), "on écrit « \(d.leaf.title) »")
            case "log": print("aujourd’hui : \(d.book.today) mots")
            default: check(false, "livre \(p[0])")
            }
        case "faire":
            // Une note, ou plusieurs séparées par des virgules, prennent une forme.
            let p = arg.components(separatedBy: " > "), l = p[0].components(separatedBy: ",").compactMap { card($0, m)?.id }; guard !l.isEmpty, let f = Form(rawValue: p[1]) else { check(false, "faire \(arg)"); break }
            m.become(l, f); try? await Task.sleep(for: .milliseconds(1100)); check(Desk.current?.form == f || m.focus == nil && m.store[l[0]]?.facts["Forme"] == f.label, "\(p[0]) est \(f.one)")
        case "defaire": let id = Desk.current?.id ?? card(arg, m)?.id; if let id { m.unmake(id); try? await Task.sleep(for: .milliseconds(1200)); check(m.store[id]?.kind == .note, "redevenue une note") } else { check(false, "defaire \(arg)") }
        case "annuler": m.undo(); try? await Task.sleep(for: .milliseconds(700))
        case "texte": let p = arg.components(separatedBy: " > "), t = (card(p[0], m)?.text ?? "").replacingOccurrences(of: "\n", with: "\\n"); check(t == p[1], "le texte de \(p[0]) est « \(t.prefix(3000)) »")
        case "exporter":
            // Tout ce que ces cartes proposent, écrit pour de vrai dans le dossier des vues.
            let p = arg.components(separatedBy: " > "), l = p[0].components(separatedBy: ",").compactMap { card($0, m) }; guard l.count == p[0].components(separatedBy: ",").count else { check(false, "exporter \(arg)"); break }
            var fin = Finish(); if p.contains("separes") { fin.one = false }; if p.contains("pages") { fin.apart = true }; if p.contains("tags") { fin.tags = true; fin.date = true }; let g = Cargo(items: l.map { .init(card: $0, body: m.store.body($0.id)) }, name: l.count > 1 ? "Plusieurs" : l[0].name, media: m.store.db.media, finish: fin), only = p.count > 2 ? Set(p[2].components(separatedBy: ",")) : []
            for f in Cargo.offered(l) where only.isEmpty || only.contains(f.rawValue) { let t = Date(), x = await Task.detached { g.files(f) }.value; try? Cargo.write(x, in: shots.appending(path: p[1] + "/" + f.rawValue)); print("  \(f.rawValue) : \(x.map(\.name).prefix(4).joined(separator: ", ")) \(x.reduce(0) { $0 + $1.weight } / 1024) Ko, \(Int(Date().timeIntervalSince(t) * 1000)) ms"); check(!x.isEmpty && x.allSatisfy { $0.weight > 0 }, "\(f.name) de \(p[0])")
                // Les images des cartes sont bien dans le document, et pas seulement leurs titres.
                let due = l.filter { $0.kind.isPicture || $0.kind.speaksForItself && $0.kind != .palette && !$0.cover.isEmpty }.count, mark: String? = [.pdf: "/Subtype /Image", .page: "data:image/", .word: "word/media/image", .epub: "OEBPS/image-"][f]
                if due > 0, x.count == 1, let mark, let d = x[0].data { var n = 0, at = d.startIndex; while let r = d.range(of: Data(mark.utf8), in: at..<d.endIndex) { n += 1; at = r.upperBound }; if f == .word || f == .epub { n /= 2 }; check(n >= due, "\(f.name) de \(p[0]) : \(n) images sur \(due)") }
                if due > 0, f == .markdown, l.count > 1, fin.one { check(x.filter { $0.name.hasPrefix("images/") }.count >= due, "Markdown de \(p[0]) : \(due) images à côté") } }
        case "sortie": m.panel = arg == "off" ? nil : .export(arg.components(separatedBy: ",").compactMap { card($0, m)?.id })
        case "format": m.store.db.setPref("export·" + arg.components(separatedBy: " > ")[0], arg.components(separatedBy: " > ")[1])
        case "lire":
            // La page de lecture d'un article : choisir une phrase, aller à un intertitre, au bout.
            guard let r = ReaderMate.now, let v = r.view, let scroll = v.enclosingScrollView else { check(false, "article ouvert"); break }
            let p = arg.split(separator: " ", maxSplits: 1).map(String.init)
            switch p.first ?? "" {
            case "choose": let q = (v.string as NSString).range(of: p[1]); if q.location == NSNotFound { check(false, "phrase \(p[1])") } else { v.scrollRangeToVisible(NSRange(location: q.location, length: min(3000, (v.string as NSString).length - q.location))); v.scrollRangeToVisible(q); try? await Task.sleep(for: .milliseconds(500)); v.setSelectedRange(q) }
            case "stop": if let s = r.stops.first(where: { $0.title.folded.contains(p[1].folded) }) { r.go(s) } else { check(false, "intertitre \(p[1])") }
            case "at": let h = v.frame.height - scroll.contentView.bounds.height; scroll.contentView.scroll(to: NSPoint(x: 0, y: h * (Double(p[1]) ?? 0))); scroll.reflectScrolledClipView(scroll.contentView)
            case "links": var n = 0; v.textStorage?.enumerateAttribute(.link, in: NSRange(location: 0, length: v.textStorage!.length)) { a, _, _ in if a != nil { n += 1 } }; check(n >= Int(p[1]) ?? 1, "\(n) liens cliquables, au moins \(p[1]) attendus")
            case "tone": UserDefaults.standard.set(p[1], forKey: "readerTone")
            default: break
            }
            try? await Task.sleep(for: .milliseconds(600)); print("article : \(r.stops.count) intertitres, au \(r.here), hauteur \(Int(v.frame.height))")
        case "tome":
            guard let f = m.folio as? Folio else { check(false, "livre ouvert"); break }
            let p = arg.split(separator: " ", maxSplits: 1).map(String.init)
            switch p.first ?? "" {
            case "turn": f.turn(Int(p[1]) ?? 1)
            case "chapter": if let e = f.contents.first(where: { $0.title.folded.contains(p[1].folded) }) ?? f.contents.dropFirst(Int(p[1]) ?? 9999).first { f.open(e) } else { check(false, "chapitre \(p[1])") }
            case "search": f.drawer = .search; f.words = p[1]
            case "hit": let i = Int(p[1]) ?? 0; if f.hits.indices.contains(i) { print("résultat : \(f.hits[i].text)"); f.open(f.hits[i]) } else { check(false, "résultat \(i) sur \(f.hits.count)") }
            case "drawer": f.drawer = ["contents": .contents, "passages": .passages, "search": .search][p[1]]
            case "jump": f.jump(Double(p[1]) ?? 0)
            case "back": f.back()
            case "keep": check(f.bubble != nil, "passage sélectionné « \(f.bubble?.text.prefix(50) ?? "") »"); f.keepSelection?()
            case "tone": UserDefaults.standard.set(p[1], forKey: "readerTone")
            case "js": let r = try? await f.web.evaluateJavaScript(p[1], in: nil, contentWorld: Folio.world); print("js : \(r.map { "\($0)" } ?? "rien")")
            case "ready": let t = Date(); while !f.ready, Date().timeIntervalSince(t) < 8 { try? await Task.sleep(for: .milliseconds(5)) }; check(f.ready, "page prête en \(Int(Date().timeIntervalSince(t) * 1000)) ms")
            default: break
            }
            if p.first != "js", p.first != "ready" { let t = Date(); try? await Task.sleep(for: .milliseconds(20)); while !f.ready, Date().timeIntervalSince(t) < 8 { try? await Task.sleep(for: .milliseconds(5)) }; print("  \(Int(Date().timeIntervalSince(t) * 1000)) ms") }
            print("livre : page du fichier \(f.chapter), \(f.page + 1)/\(f.pages), \(String(format: "%.1f", f.progress * 100)) %, « \(f.entry?.title ?? "") », résultats \(f.hits.count), retours \(f.trail.count)")
        case "read": withAnimation(.glide) { m.reading = arg != "off" }
        case "live": withAnimation(.glide) { m.live = arg != "off" }
        case "focus": if let c = card(arg, m) { m.focus = c.id } else { m.focus = nil }
        case "panel" where arg == "keys": m.panel = .keys
        case "panel" where arg == "profile": m.panel = .profile
        case "panel" where arg == "tour": m.panel = .tour
        case "visite":
            // visite accueil : ce que voit un nouveau venu. visite vue : elle ne revient pas d'elle-même. visite 3 1 : à cette étape, sur ce geste. visite est 3 : on y est.
            let p = arg.split(separator: " ").map(String.init)
            switch p.first ?? "" {
            case "accueil": m.greet(); check(m.panel == .tour && m.stop == .hello, "la visite accueille un nouveau venu")
            case "vue": m.store.flush(); m.panel = nil; m.greet(); check(m.panel == nil, "la visite ne revient pas d'elle-même")
            case "est": check(m.panel == .tour && m.stop.rawValue == Int(p[1]), "étape \(m.stop.name)")
            case "fermee": check(m.panel == nil && m.toast?.text.contains("Aide") == (p.count > 1), "la visite est fermée, Mind dit « \(m.toast?.text ?? "rien") »")
            // Les derniers boutons ne montrent plus rien : ils font.
            case "mene": check(m.panel == (p[1] == "reglages" ? .settings : nil) && (p[1] == "recherche" ? m.query.text == "orange" && !m.results.isEmpty : p[1] == "reglages" ? m.tab == "Capture" : p[1] == "barre" ? quick.panel?.isVisible == true : !m.store.hasExamples), "la visite mène : \(p[1])")
            // Ce que la visite promet pour chaque mot est bien ce que rend la vraie recherche, parmi les exemples.
            case "promesses": for (word, names) in TourScene.promises { let l = Set(m.store.search(Query.parse(word)).map(\.name)).intersection(TourScene.wall); check(l == names, "« \(word) » trouve \(l.sorted().joined(separator: ", ")), la visite montre \(names.sorted().joined(separator: ", "))") }
            default: m.tour(to: Stop(rawValue: Int(p[0]) ?? 0) ?? .hello, p.count > 1 ? Int(p[1]) ?? 0 : 0)
            }
        case "mene":
            // mene Nom > adresse : la carte mène ailleurs. mene Nom > ? fragment : où elle mène.
            let p = arg.components(separatedBy: " > "); guard let c = card(p[0], m) else { check(false, "carte \(arg) introuvable"); break }
            if p[1].hasPrefix("? ") { check(c.way.contains(p[1].dropFirst(2)), "\(p[0]) mène à \(c.way), origine \(c.url)") } else { m.store.update(c.id) { $0.facts["lien"] = p[1] } }
        case "portes":
            // portes Nom > Site, Site : les pages exactes trouvées pour cette carte.
            let p = arg.components(separatedBy: " > "); guard let c = card(p[0], m) else { check(false, "carte \(arg) introuvable"); break }
            var found: [Door] = []; for await d in Doors.exact(c) { found.append(d) }
            found += Doors.plain(c).filter(\.exact)
            for n in p[1].components(separatedBy: ", ") { let d = found.first { $0.name == n }; check(d != nil, "\(p[0]) chez \(n) : \(d?.url ?? "introuvable")") }
        case "habille":
            // habille Nom > mots : cherche des couvertures partout et porte la dernière venue.
            let p = arg.components(separatedBy: " > "); guard let c = card(p[0], m) else { check(false, "carte \(arg) introuvable"); break }
            var found: [Cover] = []; for await l in Covers.search(p[1], c.kind) { found += l }
            let from = Dictionary(grouping: found, by: \.source).mapValues(\.count)
            check(from.count > 1, "\(found.count) couvertures : \(from.map { "\($0) \($1)" }.sorted().joined(separator: ", "))")
            if let pick = found.first(where: { $0.source != "IMDb" && $0.source != "Apple Books" }), let art = await Catalog.picture(pick.art, media: m.store.db.media) { m.keeper.redress(c.id, art.file, art.aspect); print("portée : \(pick.title), \(pick.source)") } else { check(false, "aucune couverture à porter") }
        case "relit": if let c = card(arg, m) { m.keeper.refresh(c.id) } else { check(false, "carte \(arg) introuvable") }
        case "porte-la-mienne": let c = card(arg, m); check(c?.dressed != nil && c?.colors.isEmpty == false, "\(arg) garde la couverture choisie, \(c?.colors.count ?? 0) couleurs, « \(c?.title ?? "") »")
        case "cite":
            // cite Auteur > mots > nombre > vérifiées : au moins tant de phrases de lui avec ces mots exacts, dont tant de sûres.
            let p = arg.components(separatedBy: " > "), ask = Wording.Ask(p[1]), v = await Quotes.know(Voice(name: p[0])), start = Date()
            var all = await Quotes.known(v) ?? []; let own = all.count
            for await more in Quotes.search(v, ask) { all = await Quotes.blend(all + more) }
            let proven = await Quotes.trace(v, all.filter { $0.hit(ask, .exact) != nil }); all = await Quotes.blend(all + proven)
            let hit = all.filter { $0.proof >= .cited }.compactMap { $0.hit(ask, .exact)?.saying }, sure = hit.filter(\.sure)
            check(hit.count >= Int(p[2]) ?? 1 && sure.count >= (p.count > 3 ? Int(p[3]) ?? 0 : 0) && hit.allSatisfy { $0.author == v.name && !$0.work.isEmpty }, "\(v.name) (\(v.id)), « \(p[1]) » : \(hit.count) dont \(sure.count) vérifiées, \(all.count - hit.count) écartées ou douteuses, \(proven.count) contrôlées dans le texte, \(own) au départ, \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
            for s in hit.sorted(by: { $0.proof > $1.proof }).prefix(5) { print("    [\(s.proof) \(s.sources.joined(separator: "+")) ×\(s.times)] « \(s.text.replacingOccurrences(of: "\n", with: " / ").clipped(120)) » \(s.place)") }
        case "doute":
            // doute Auteur > phrase : on la lui prête, mais Mind ne la donne pas pour sûre.
            let p = arg.components(separatedBy: " > "), v = await Quotes.know(Voice(name: p[0])), k = p[1].folded.words.joined(separator: " ")
            let hit = (await Quotes.known(v) ?? []).filter { s in ([s.text] + s.forms).contains { Saying(text: $0, author: "").key.contains(k) } }
            check(hit.allSatisfy { !$0.sure && $0.proof < .cited }, "\(v.name), « \(p[1]) » : \(hit.first.map { "\($0.proof), \($0.why)" } ?? "absente")")
        case "qui":
            // qui début > nom : le premier nom proposé quand on tape ce début.
            let p = arg.components(separatedBy: " > "), all = await Quotes.people(p[0]); check(all.first?.name == p[1], "« \(p[0]) » propose \(all.map(\.name))")
        case "citations": m.panel = .quotes(arg)
        case "signe":
            // signe Nom > auteur : qui l'a fait. « ? » : quelqu'un, avec une année. « - » : personne, et aucune année.
            let p = arg.components(separatedBy: " > "), c = card(p[0], m), by = c?.author ?? "", year = c?.facts["Année"] ?? ""
            check(c != nil && (p[1] == "-" ? by.isEmpty && year.isEmpty : p[1] == "?" ? !by.isEmpty && !year.isEmpty : by.contains(p[1])), "« \(c?.title ?? arg) », auteur « \(by) », année « \(year) », voulu « \(p[1]) »")
        case "visage": if let c = card(arg, m) { m.panel = .cover(c.id) } else { check(false, "carte \(arg) introuvable") }
        case "porte": if let c = card(arg, m) { m.panel = .door(c.id) } else { check(false, "carte \(arg) introuvable") }
        case "tab": m.tab = arg; m.panel = .settings
        case "wide": let w = window()!, r = (w.screen ?? .main)!.visibleFrame; check((w.frame == r) == (arg != "off"), "fenêtre \(w.frame), place disponible \(r)")
        case "harvest":
            // harvest Passages | Tâches | has mot | tasks n | sheaves n | add texte | tick texte | copy
            let w = arg.split(separator: " ", maxSplits: 1).map(String.init), v = w.count > 1 ? w[1] : ""
            switch w[0] {
            case "has": let s = HarvestPanel.markdown(HarvestPanel.sheaves(m.store)); check(s.contains(v), "le recueil contient « \(v) »")
            case "sheaves": let l = HarvestPanel.sheaves(m.store); check(l.count == Int(v), "\(l.count) sources : \(l.map { "\($0.name) (\($0.cards.count))" })")
            case "tasks": let l = HarvestPanel.chores(m.store).filter { !$0.done }; check(l.count == Int(v), "\(l.count) à faire : \(l.map(\.text))")
            case "add": m.chore(v)
            case "tick": let t = HarvestPanel.chores(m.store).first { $0.text.contains(v) }; check(t != nil, "tâche « \(v) »"); if let t { m.store.update(t.card.id) { if t.memo { $0.memo = $0.memo.togglingTask(t.line) } else { $0.text = $0.text.togglingTask(t.line) } } }
            default: m.panel = HarvestPanel.Side(rawValue: w[0]).map { .harvest($0) }
            }
        case "wording":
            // wording on | off | pick mot | keep : le texte de l'image, choisi comme à la souris.
            let w = arg.split(separator: " ", maxSplits: 1).map(String.init)
            func eye(_ v: NSView?) -> ImageAnalysisOverlayView? { guard let v else { return nil }; if let i = v as? ImageAnalysisOverlayView { return i }; return v.subviews.lazy.compactMap { eye($0) }.first }
            if w[0] == "on" || w[0] == "off" { withAnimation(.settle) { m.wording = w[0] == "on" }; break }
            for _ in 0..<40 where eye(window()?.contentView)?.analysis == nil { try? await Task.sleep(for: .milliseconds(100)) }
            if let v = eye(window()?.contentView), let r = v.text.range(of: w.count > 1 ? w[1] : "") { v.selectedRanges = [r]; try? await Task.sleep(for: .milliseconds(200)); check(v.selectedText == w[1], "texte choisi dans l'image : « \(v.selectedText) »") } else { check(false, "le texte de l'image se lit : \(eye(window()?.contentView)?.text.prefix(80) ?? "rien")") }
        case "spots": let n = Int(arg); check(n == nil ? m.seen > 0 : m.seen == n, "\(m.seen) mots montrés dans l'image")
        case "panel": m.panel = arg == "settings" ? .settings : arg == "catalog" ? .catalog : Making(rawValue: arg).map { .studio($0) } ??  (arg == "studio" ? .studio(.note) : arg == "space" ? .space(m.store.spaces.first ?? Space()) : nil)
        case "quick": quick.show(arg)
        case "feuille":
            // feuille texte : écrit dans la petite feuille. « feuille? texte » : ce qu'elle porte. « feuille- » : la referme.
            func pad(_ v: NSView?) -> NSTextView? { (v as? NSTextView) ?? v?.subviews.lazy.compactMap(pad).first }
            if let t = pad(quick.panel?.contentView) { t.insertText(arg, replacementRange: NSRange(location: 0, length: t.string.utf16.count)) } else { check(false, "petite feuille ouverte") }
        case "feuille?":
            func pad(_ v: NSView?) -> NSTextView? { (v as? NSTextView) ?? v?.subviews.lazy.compactMap(pad).first }
            let t = pad(quick.panel?.contentView)?.string ?? "rien"; check(t == arg, "la petite feuille porte « \(t) », attendu « \(arg) »")
        case "feuille-": quick.hide()
        case "cacher": if let c = card(arg, m) { m.store.update(c.id) { $0.hidden = true } } else { check(false, "carte \(arg)") }
        case "reprendre":
            // Toute la bibliothèque repasse devant DeepSeek.
            m.keeper.reconsider(); let t = Date(); try? await Task.sleep(for: .milliseconds(200)); while m.keeper.tidying != nil, Date().timeIntervalSince(t) < 90 { try? await Task.sleep(for: .milliseconds(100)) }; check(m.keeper.tidying == nil, "bibliothèque reprise en \(Int(Date().timeIntervalSince(t))) s")
        case "coller-cle": _ = DeepSeek.Desk.shared.pasted("", arg); try? await Task.sleep(for: .seconds(1))
        case "annonce?":
            // Un message ne reste que trois secondes : on le guette.
            let t = Date(); while m.toast?.text.contains(arg) != true, Date().timeIntervalSince(t) < 20 { try? await Task.sleep(for: .milliseconds(80)) }; check(m.toast?.text.contains(arg) == true, "annonce : « \(m.toast?.text ?? "") »")
        case "deepseek?": check(DeepSeek.Desk.shared.phrase.contains(arg), "DeepSeek : « \(DeepSeek.Desk.shared.phrase) »")
        case "drop": m.dropping = arg == "on"
        case "drag":
            // drag x y chemin,chemin : un vrai geste de dépôt, du survol au lâcher, avec une photo en plein survol.
            let p = arg.split(separator: " ", maxSplits: 2).map(String.init); await drag(Double(p[0]) ?? 0, Double(p[1]) ?? 0, p[2].components(separatedBy: ","), shots, m)
        case "bulle":
            // bulle nom : la photo d'une bulle, qui a sa propre fenêtre.
            if let w = NSApp.windows.last(where: { $0.isVisible && $0 !== window() && $0.className.contains("Popover") }) { shoot(w, shots.appending(path: arg + ".png")); check(true, "bulle ouverte") } else { check(false, "bulle ouverte : \(NSApp.windows.filter(\.isVisible).map(\.className))") }
        case "burst":
            // burst nom nombre intervalle : une rafale de photos pendant une animation.
            let p = arg.split(separator: " ").map(String.init)
            for i in 0..<(Int(p[1]) ?? 8) { shoot(window(), shots.appending(path: "\(p[0])-\(String(format: "%02d", i)).png")); try? await Task.sleep(for: .milliseconds(Int(p[2]) ?? 80)) }
        case "count": check(m.store.alive.count == Int(arg) ?? -1, "\(m.store.alive.count) cartes, \(arg) attendues")
        case "linked": let p = arg.components(separatedBy: " > "); check(card(p[0], m)?.links.contains(card(p[1], m)?.id ?? "?") == true, "\(arg) liées")
        case "clip": let b = Keeper.board; b.clearContents(); if arg.hasPrefix("/") { b.writeObjects([URL(fileURLWithPath: arg) as NSURL]) } else { b.setString(arg, forType: .string) }
        case "toast": print("message : \(m.toast?.text ?? "aucun")")
        case "newest": let c = m.store.alive.filter { !$0.example }.max { $0.created < $1.created }; check(c?.name.folded.contains(arg.folded) == true || c?.facts["Fichier"]?.folded.contains(arg.folded) == true, "dernière arrivée : \(c.map { "[\($0.kind.label)] \($0.name)" } ?? "aucune"), attendu « \(arg) »")
        case "mine": let n = m.store.alive.filter { !$0.example }.count; check(n == Int(arg) ?? -1, "\(n) cartes à toi, \(arg) attendues")
        case "once": let n = m.store.alive.filter { !$0.example && ($0.name.folded.contains(arg.folded) || ($0.facts["Fichier"] ?? "").folded.contains(arg.folded)) }.count; check(n == 1, "« \(arg) » gardé \(n) fois")
        case "bright": if let c = card(arg, m), !c.cover.isEmpty { let (l, r) = Eye.relief(ofFile: m.store.file(c.cover)); check(l > 0.1 && r > 0.05, "image de \(c.name) : clarté \(String(format: "%.2f", l)), contraste \(String(format: "%.2f", r))") } else { check(false, "\(arg) a une image") }
        case "soon":
            // soon <secondes> <vérification> : elle doit devenir vraie dans ce délai.
            let p = arg.split(separator: " ", maxSplits: 2).map(String.init), zero = Date(), end = zero.addingTimeInterval(Double(p[0]) ?? 10)
            repeat { trial = true; await run(p[1], p.count > 2 ? p[2] : "", m, quick, shots); let ok = trial == true; trial = nil; if ok { break }; try? await Task.sleep(for: .milliseconds(100)) } while Date() < end
            print(String(format: "  en %.1f s", Date().timeIntervalSince(zero))); await run(p[1], p.count > 2 ? p[2] : "", m, quick, shots)
        case "quit": if failures > 0 { m.store.flush(); exit(2) }; print("FERMETURE"); fflush(stdout); RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { NSApp.terminate(nil) } }; try? await Task.sleep(for: .seconds(20)); exit(3)

        case "spoil": let f = Cloud.root!.appending(path: arg); try? Data("{ pas du tout".utf8).write(to: f)
        case "vanish": try? FileManager.default.removeItem(at: Cloud.root!)
        case "shared": let l = (try? FileManager.default.contentsOfDirectory(atPath: Cloud.root!.appending(path: String(arg.split(separator: " ")[0])).path))?.filter { !$0.hasPrefix(".") } ?? []; check(l.count == Int(arg.split(separator: " ")[1]), "\(l.count) dans \(arg)")
        case "demo": let n = m.store.cards.values.filter(\.example).count; check((n == 0) == (arg == "0"), "\(n) exemples")
        case "examples": m.store.clearExamples()
        case "signal": try? Data().write(to: Cloud.root!.deletingLastPathComponent().appending(path: "signal-" + arg))
        case "await": let f = Cloud.root!.deletingLastPathComponent().appending(path: "signal-" + arg), end = Date().addingTimeInterval(60); while Date() < end, !FileManager.default.fileExists(atPath: f.path) { try? await Task.sleep(for: .milliseconds(60)) }; check(FileManager.default.fileExists(atPath: f.path), "l’autre a fini « \(arg) »")
        case "cloud": if arg == "on" || arg == "off" { m.cloud.on = arg == "on" } else { check(arg == "calme" ? m.cloud.state == .calm && !m.cloud.waiting : "\(m.cloud.state)" == arg, "iCloud : \(m.cloud.state), voisins \(m.cloud.peers.map(\.name))") }
        case "peers": check(m.cloud.peers.count == Int(arg), "\(m.cloud.peers.count) autre(s) Mac(s), \(arg) attendu(s)")
        case "note": var c = Card(.note, arg); c.text = "Texte de \(arg)"; c.phase = .ready; m.store.save(c)
        case "has": let p = arg.components(separatedBy: " > "), c = card(p[0], m); check(c.map { "\($0.title)|\($0.memo)|\($0.tags.sorted().joined(separator: ","))|\($0.pinned != nil)|\($0.deleted != nil)|\($0.facts["Prix"] ?? "")".contains(p[1]) } == true, "\(p[0]) contient « \(p[1]) » : \(c.map { "\($0.title)|\($0.memo)|\($0.tags.sorted().joined(separator: ","))|\($0.pinned != nil)|\($0.deleted != nil)|\($0.facts["Prix"] ?? "")" } ?? "aucune")")
        case "absent": check(card(arg, m) == nil, "\(arg) n’est plus là")
        case "memo": let p = arg.replacingOccurrences(of: "\\n", with: "\n").components(separatedBy: " > "); if let c = card(p[0], m) { m.store.update(c.id) { $0.memo = p[1] } }
        case "tag": let p = arg.components(separatedBy: " > "); if let c = card(p[0], m) { m.store.update(c.id) { if p[1].hasPrefix("-") { $0.tags.removeAll { $0 == p[1].dropFirst() } } else { $0.tags.append(p[1]) } } }
        case "pin": if let c = card(arg, m) { m.store.pin(c.id) }
        case "forget": if let c = card(arg, m) { m.store.forget([c.id]) }
        case "erase": if let c = card(arg, m) { m.store.erase([c.id]) }
        case "files": let c = card(arg, m); check(c.map { c in !c.files.isEmpty && c.files.allSatisfy { FileManager.default.fileExists(atPath: m.store.file($0).path) } } == true, "les fichiers de \(arg) sont ici : \(c?.files.count ?? 0)")
        case "lit": let c = card(arg, m); let b = c.map { m.store.body($0.id) }; check(b?.isEmpty == false, "le texte de \(arg) est ici : \(b?.text.count ?? 0) signes, \(b?.marks.count ?? 0) passages")
        case "vibe": check(card(arg, m).map { m.store.prints[$0.id]?.isEmpty == false } == true, "l’empreinte de \(arg) est ici")
        case "spacelist": check(m.store.spaces.filter { !$0.id.hasPrefix("example-") }.map(\.name).joined(separator: ",") == arg, "espaces : \(m.store.spaces.filter { !$0.id.hasPrefix("example-") }.map(\.name).joined(separator: ",")), attendu \(arg)")
        case "unspace": if let s = m.store.spaces.first(where: { $0.name == arg }) { m.store.remove(s) }
        case "profile" where arg == "rien": m.profile = Profile()
        case "profile": let p = arg.components(separatedBy: " > "); var q = m.profile; switch p[0] { case "nom": q.name = p[1]; case "phrase": q.line = p[1]; case "couleur": q.accent = p[1]; case "forme": q.shape = p[1]; case "photo": if let d = try? Data(contentsOf: URL(fileURLWithPath: p[1])), let n = try? Store.keep(d, "jpg", in: m.store.db.media) { q.face = n }; default: break }; m.profile = q
        case "me": let q = m.profile, s = "\(q.name)|\(q.line)|\(q.accent)|\(q.shape)|\(!q.face.isEmpty && FileManager.default.fileExists(atPath: m.store.file(q.face).path))"; check(s == arg, "profil \(s), attendu \(arg)")
        case "renamed": let p = arg.components(separatedBy: " > "); check(m.store.renames[p[0].folded] == p[1], "#\(p[0]) est devenu #\(m.store.renames[p[0].folded] ?? "rien")")
        case "titled": let p = arg.components(separatedBy: " > "), c = card(p[0], m); check(p.count > 1 ? c?.title.folded == p[1].folded : c.map { Names.speaks($0.title) && $0.title != p[0] } == true, "titre de \(p[0]) : « \(c?.title ?? "aucun") »\(p.count > 1 ? ", attendu « \(p[1]) »" : "")")
        case "entitle": let p = arg.components(separatedBy: " > "); if let c = card(p[0], m) { m.store.update(c.id) { $0.title = p[1]; $0.named = true } }
        case "within": let p = arg.components(separatedBy: " > "), c = card(p[0], m), s = m.store.spaces.first { $0.name == p[1] }; check(c != nil && s.map { m.store.members(of: $0).contains(c?.id ?? "") } == true, "\(p[0]) rangé dans \(p[1])")
        case "face": faces[arg] = card(arg, m).map { $0.cover + $0.media }; print("image notée : \(faces[arg] ?? "aucune")")
        case "refaced": let now = card(arg, m).map { $0.cover + $0.media }; check(now != nil && faces[arg] != nil && now != faces[arg], "\(arg) a changé d’image")
        case "holds": let p = arg.components(separatedBy: " > "); check(card(p[0], m)?.media.hasSuffix(p[1]) == true, "\(p[0]) a son fichier : \(card(p[0], m)?.media ?? "aucun")")
        case "says": check(m.toast?.text.contains(arg) == true, "message « \(m.toast?.text ?? "aucun") », attendu « \(arg) »")
        case "sober":
            // Des tags sans invention : peu nombreux, en français, sans débris du nom de fichier.
            if let c = card(arg, m) { let junk = c.mindTags.filter { t in t.contains(where: \.isNumber) || t.words.contains { ["mp4", "480p", "hf", "img", "mov", "autre", "bout", "photo", "nourriture", "boisson"].contains($0.folded) } }; check(c.mindTags.count <= 7 && junk.isEmpty, "tags de \(c.name) : \(c.mindTags)\(junk.isEmpty ? "" : ", à écarter \(junk)")") } else { check(false, "carte \(arg)") }
        case "tray":
            // Un dépôt sur l'icône de la barre des menus.
            func find(_ v: NSView) -> DropButton? { v as? DropButton ?? v.subviews.lazy.compactMap(find).first }
            guard let b = NSApp.windows.lazy.compactMap({ $0.contentView.flatMap(find) }).first else { check(false, "icône de la barre des menus"); break }
            let board = NSPasteboard(name: .init("mind.geste.\(ProcessInfo.processInfo.processIdentifier)")); board.clearContents(); board.writeObjects(arg.components(separatedBy: ",").map { NSURL(fileURLWithPath: $0) })
            check(b.performDragOperation(Fake(board, window())), "dépôt sur l’icône")
        case "menu":
            // menu nombre nom : un clic près du bord du bouton ouvre bien un menu d'au moins tant de lignes. Sans nom, le premier bouton à menu.
            let p = arg.split(separator: " ", maxSplits: 1).map(String.init); guard await front() else { check(false, "fenêtre devant"); break }
            let all = await controls().filter { $0.role == "AXMenuButton" || $0.role == "AXPopUpButton" }
            guard let c = all.first(where: { p.count < 2 || $0.name.hasPrefix(p[1]) }) else { check(false, "bouton à menu \(arg), parmi \(all.map(\.name))"); break }
            let x = c.frame.minX + 5, y = c.frame.midY
            final class Seen: @unchecked Sendable { var count = -1 }; let seen = Seen()
            let watch = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { n in let menu = n.object as? NSMenu; seen.count = menu?.items.count ?? 0; RunLoop.main.perform(inModes: [.common, .eventTracking]) { menu?.cancelTracking() } }
            await linger(x, y, 200); await click(x, y); try? await Task.sleep(for: .milliseconds(500)); NotificationCenter.default.removeObserver(watch)
            check(seen.count >= Int(p[0]) ?? 1, "menu « \(c.name) » cliqué au bord : \(seen.count) lignes")
        case "calm":
            // Attend que tout soit entré, posé et compris, au plus tant de secondes : une machine occupée n'est pas une panne.
            let end = Date().addingTimeInterval(Double(arg) ?? 30); try? await Task.sleep(for: .milliseconds(600))
            while Date() < end, !(m.keeper.parcels.isEmpty && m.keeper.landing.isEmpty && m.keeper.incoming == 0 && m.keeper.load == 0) { try? await Task.sleep(for: .milliseconds(200)) }
        case "idle": check(m.keeper.parcels.isEmpty && m.keeper.landing.isEmpty && m.keeper.incoming == 0 && m.keeper.load == 0, "plus rien en vol")
        case "select": for n in arg.components(separatedBy: ",") { if let c = card(n, m) { m.selection.insert(c.id) } }
        case "keep": m.keeper.keep(text: arg.replacingOccurrences(of: "\\n", with: "\n"))
        case "file": m.keeper.keep(files: arg.components(separatedBy: ",").map { URL(fileURLWithPath: $0) })
        case "settle":
            // Attend la fin des analyses en cours.
            let end = Date().addingTimeInterval(Double(arg) ?? 40)
            while !m.store.thinking.isEmpty || m.keeper.incoming > 0, Date() < end { try? await Task.sleep(for: .milliseconds(200)) }
            check(m.store.thinking.isEmpty, "analyses terminées")
        case "expect":
            // expect <nombre minimal> <requête> : passe par le même moteur que la barre de recherche.
            let p = arg.split(separator: " ", maxSplits: 1).map(String.init), hits = m.store.search(Query(text: p.count > 1 ? p[1] : ""))
            check(hits.count >= Int(p[0]) ?? 1, "« \(p.count > 1 ? p[1] : "") » → \(hits.count) : \(hits.prefix(4).map(\.name).joined(separator: ", "))")
        case "only":
            // only <demande> > <carte> | <carte> : la grille montre celles-là, dans cet ordre, et rien d'autre. « = » : sans toucher à la demande.
            let p = arg.components(separatedBy: " > "), want = p.count > 1 && p[1] != "-" ? p[1].components(separatedBy: " | ") : []
            if p[0] != "=" { m.query = Query(text: p[0]) }; while m.seeking { try? await Task.sleep(for: .milliseconds(20)) }; try? await Task.sleep(for: .milliseconds(480)); while m.seeking { try? await Task.sleep(for: .milliseconds(20)) }
            let got = m.results.map(\.name); check(got.count == want.count && zip(got, want).allSatisfy { $0.folded.contains($1.folded) }, "« \(p[0]) » → \(got)\(m.remark.map { ", \($0)" } ?? "")")
        case "tells":
            // tells <carte> > <mot> : la dernière demande la cite, passage à l'appui.
            let p = arg.components(separatedBy: " > "), hit = m.mentions.first { $0.card.name.folded.contains(p[0].folded) }
            check(p[1] == "-" ? hit == nil : hit.map { h in h.excerpt.marks.contains { (h.excerpt.text as NSString).substring(with: NSRange($0)).folded.contains(p[1].folded) } } == true, "\(p[0]) : \(hit.map { "\($0.excerpt.count) passage(s), « \($0.excerpt.text) »" } ?? "non citée")")
        case "remark": check(arg == "-" ? m.remark == nil : m.remark?.folded.contains(arg.folded) == true, "remarque « \(m.remark ?? "aucune") »")
        case "kin?": check(arg == "-" ? m.kin.isEmpty : m.kin.contains { $0.name.folded.contains(arg.folded) }, "voisines : \(m.kin.map(\.name)), « \(m.kinship) »")
        // when hier : la recherche a compris ce moment. token été 2024 : c'est la seule date de la demande.
        case "when": check(arg == "-" ? m.when == nil : m.when?.label.folded == arg.folded, "moment compris : \(m.when?.label ?? "aucun"), voulu \(arg)")
        case "token": let d = m.query.tokens.filter { $0.form == .date }.map(\.label); check(d.map(\.folded) == [arg.folded], "date de la demande : \(d), voulu \(arg)")
        case "sense": check(arg == "-" ? m.readings.isEmpty : m.readings.contains { $0.label.folded == arg.folded }, "autres sens : \(m.readings.map(\.label))")
        case "quest": let p = m.mentions.first { $0.card.name.folded.contains(arg.folded) }; check(p != nil, "passage de \(arg)"); if let p { m.open(p, from: nil) }
        case "found": check(m.folio?.words.isEmpty == false && m.folio?.drawer == .search, "lecture ouverte sur « \(m.folio?.words ?? "rien") », \(m.folio?.hits.count ?? 0) passages"); check((m.folio?.hits.count ?? 0) >= Int(arg) ?? 1, "passages listés")
        case "hits":
            // Tout ce que montre la barre pour cette demande, du premier au dernier, puis la rangée du dessous.
            m.query = Query(text: arg); while m.seeking { try? await Task.sleep(for: .milliseconds(20)) }; if m.results.isEmpty, m.mentions.isEmpty { try? await Task.sleep(for: .milliseconds(900)) }
            print("[\(arg)] \(m.results.count) : " + m.results.map { $0.name.clipped(46) }.joined(separator: " | ") + (m.remark.map { " (\($0))" } ?? "") + (m.readings.isEmpty ? "" : " ou bien " + m.readings.map(\.label).joined(separator: ", ")) + (m.mentions.isEmpty ? "" : " … \(m.mentions.count) en parlent : " + m.mentions.prefix(3).map { "\($0.card.name.clipped(24)) ×\($0.excerpt.count) « \($0.excerpt.text.clipped(90)) »" }.joined(separator: " | ")) + (m.kin.isEmpty ? "" : " ≈ " + m.kin.map { $0.name.clipped(30) }.joined(separator: " | "))); fflush(stdout)
        case "dump": if let c = card(arg, m) { let b = m.store.body(c.id); print("— \(c.kind.label) | \(c.name) | \(c.author) | tags \(c.mindTags) | tldr \(c.tldr) | \(c.facts) | listes \(c.lists.mapValues(\.count)) | couleurs \(c.colors.count) | cover \(c.cover) | ratio \(c.aspect) | corps \(b.blocks.count)/\(b.plain.count) ocr \(b.ocr.prefix(60)) | \(c.phase)") } else { check(false, "carte \(arg) introuvable") }
        case "spaces": print("espaces : " + m.store.spaces.map { "\($0.name) \(m.store.members(of: $0).count)" }.joined(separator: ", ")); fflush(stdout)
        case "highlight": let p = arg.components(separatedBy: " > "); if let c = card(p[0], m) { m.highlight(p[1], in: c); m.store.flush(); check(m.store.body(c.id).marks.contains(p[1]), "passage surligné") }
        case "stress":
            // Redimensionne sans arrêt pendant que tout s'anime.
            for i in 0..<(Int(arg) ?? 60) {
                let w = [1440.0, 760, 1100, 900][i % 4], h = [900.0, 560, 640, 820][i % 4]
                window()?.setFrame(NSRect(x: 40, y: 60, width: w, height: h), display: i % 3 == 0)
                withAnimation(.glide) { if i % 5 == 0 { m.query.text = i % 2 == 0 ? "bleu" : "" }; if i % 7 == 0 { m.page = i % 2 == 0 ? .spaces : .all }; m.store.update(m.store.alive[i % 9].id) { $0.touched = Date() } }
                let t = Date(); try? await Task.sleep(for: .milliseconds(i % 4 == 0 ? 5 : 45)); let d = Date().timeIntervalSince(t)
                if d > 0.4 { print("  étape \(i) : \(Int(d * 1000)) ms, fenêtre \(window()?.frame.size ?? .zero)"); fflush(stdout) }
            }
            check(true, "\(arg) redimensionnements animés")
        case "glow": m.glow = arg == "on"
        case "opened": check(m.opened != nil, "carte ouverte : \(m.opened.flatMap { m.store[$0]?.name } ?? "aucune")")
        case "playing": check(Jukebox.shared.playing, "lecture en cours : \(m.store[Jukebox.shared.owner]?.name ?? "rien")")
        case "shut": window()?.performClose(nil)
        case "window": check((window()?.isVisible ?? false) == (arg == "on"), "fenêtre \(window()?.isVisible == true ? "visible" : "fermée")")
        case "menus":
            for top in NSApp.mainMenu?.items ?? [] where arg.isEmpty || top.title == arg { if let s = top.submenu { s.delegate?.menuNeedsUpdate?(s); s.update() }; print("menu \(top.title) : " + (top.submenu?.items.filter { !$0.isSeparatorItem && !$0.isHidden }.map { "\($0.title)\($0.keyEquivalent.isEmpty ? "" : " [\($0.keyEquivalentModifierMask.contains(.shift) ? "⇧" : "")\($0.keyEquivalent)]")\($0.isEnabled ? "" : " (inactif)")" }.joined(separator: " · ") ?? "")) }
        case "page?": check("\(m.page)" == arg, "page \(m.page)")
        case "state": print("recherche \(m.searching), panneau \(String(describing: m.panel)), composition \(m.composing), concentration \(m.focus != nil), densité \(m.density), minimal \(m.minimal), page \(m.page), question « \(m.query.text) » \(m.query.tokens), résultats \(m.results.count)")
        case "harvest": print("importées : \(Archive.harvest(m.keeper, from: URL(fileURLWithPath: arg)))"); fflush(stdout)
        case "rename": let p = arg.components(separatedBy: " > "); m.store.rename(tag: p[0], to: p[1])
        case "play": if let c = card(arg, m) { let j = Jukebox.shared; j.toggle(c); try? await Task.sleep(for: .seconds(3)); check(j.playing && j.time > 0.5, "lecture de \(c.name)"); j.toggle(c) }
        // Le lecteur. « morceau Thriller > 4 » le lance, « entendre 3 » attend que la musique avance vraiment, « lecteur » dit où elle en est.
        case "morceau": let p = arg.components(separatedBy: " > "); if let c = card(p[0], m) { Jukebox.shared.toggle(c, track: p.count > 1 ? (Int(p[1]) ?? 1) - 1 : nil) } else { check(false, "carte \(arg) introuvable") }
        case "entendre":
            let j = Jukebox.shared, want = Double(arg) ?? 2, zero = Date(); var base = j.time, at = j.index
            while Date().timeIntervalSince(zero) < 30, j.time - base < want { if j.index != at || j.time < base { base = j.time; at = j.index }; try? await Task.sleep(for: .milliseconds(100)) }
            check(j.time - base >= want, "la musique avance : « \(j.current?.title ?? "rien") », \(Catalog.clock(j.time)) sur \(Catalog.clock(j.length)), après \(String(format: "%.1f", Date().timeIntervalSince(zero))) s")
        case "lecteur": let j = Jukebox.shared; print("lecteur : \(j.current.map { "\(j.index + 1). \($0.title), \($0.by)" } ?? "vide"), \(j.whole ? "entier" : "extrait"), \(j.playing ? "joue" : "pause")\(j.waiting ? " (attend)" : ""), \(String(format: "%.1f", j.time)) / \(String(format: "%.1f", j.length)), volume \(j.volume)"); fflush(stdout)
        case "temps": let p = arg.split(separator: " ").compactMap { Double($0) }, t = Jukebox.shared.time; check(t >= p[0] && t <= p[1], "on en est à \(String(format: "%.1f", t)) s, entre \(p[0]) et \(p[1]) attendu")
        case "entier?": check(Jukebox.shared.whole == (arg == "on"), Jukebox.shared.whole ? "le morceau est entier" : "le morceau est un extrait")
        // Un numéro qui ne mène nulle part, une carte sans morceaux entiers, YouTube injoignable, la page rendue au système.
        case "fausser": let p = arg.components(separatedBy: " > "), i = (Int(p.last ?? "") ?? 1) - 1; if let c = card(p[0], m) { m.store.update(c.id) { if $0.lists["full"]?.indices.contains(i) == true { $0.lists["full"]![i] = "aaaaaaaaaaa" } } }
        case "extraits": if let c = card(arg, m) { m.store.update(c.id) { $0.lists["full"] = nil } }
        case "couper": Radio.source = arg == "off" ? "https://www.youtube.com/iframe_api" : "https://127.0.0.1:9/rien"
        case "page-web": if let v = Jukebox.shared.radio?.view { pages = (v.value(forKey: "_webProcessIdentifier") as? NSNumber)?.int32Value ?? 0 }; check(pages > 0 && (kill(pages, 0) == 0 || errno == EPERM) == (arg == "on"), "page \(pages) \(arg == "on" ? "vivante" : "rendue")")
        case "glisser":
            // glisser x y x2 y2 : saisir, tirer, lâcher.
            let p = arg.split(separator: " ").compactMap { Double($0) }; if let e = event(.leftMouseDown, p[0], p[1]) { NSApp.postEvent(e, atStart: false) }
            for i in 1...12 { let k = Double(i) / 12; if let e = event(.leftMouseDragged, p[0] + (p[2] - p[0]) * k, p[1] + (p[3] - p[1]) * k) { NSApp.postEvent(e, atStart: false) }; try? await Task.sleep(for: .milliseconds(25)) }
            if let e = event(.leftMouseUp, p[2], p[3]) { NSApp.postEvent(e, atStart: false) }; try? await Task.sleep(for: .milliseconds(120))
        case "muet": check(!Jukebox.shared.playing, "le lecteur se tait")
        case "aller": Jukebox.shared.seek(to: Double(arg) ?? 0)
        case "suivant": Jukebox.shared.next()
        case "précédent": Jukebox.shared.previous()
        case "arrêter": Jukebox.shared.stop()
        case "entiers":
            // entiers Thriller > 9 : tous les morceaux de la carte ont leur version entière.
            let p = arg.components(separatedBy: " > "), zero = Date(); if let c = card(p[0], m) { m.keeper.tune(c.id); while m.keeper.tuning.contains(c.id), Date().timeIntervalSince(zero) < 40 { try? await Task.sleep(for: .milliseconds(100)) } }
            if let c = card(p[0], m) { let t = Tune.of(c); check(t.filter { !$0.full.isEmpty }.count == (p.count > 1 ? Int(p[1]) ?? 0 : t.count) && !t.isEmpty, "\(c.name) : \(t.filter { !$0.full.isEmpty }.count) morceaux entiers sur \(t.count), en \(String(format: "%.1f", Date().timeIntervalSince(zero))) s\(t.contains { $0.full.isEmpty } ? ", manquent " + t.filter { $0.full.isEmpty }.map(\.title).joined(separator: " ; ") : "")") }
        case "nature": let p = arg.components(separatedBy: " > "), c = card(p[0], m); check(c?.kind.label == p.last, "\(p[0]) est rangé comme \(c?.kind.label ?? "rien")")
        case "proches": for c in arg == "tout" ? m.store.alive.sorted(by: { $0.name < $1.name }) : [card(arg, m)].compactMap({ $0 }) { print("proches de \(c.kind.label) « \(c.name) » : " + m.store.similar(to: c.id, limit: 6).map { "\($0.name) [\($0.kind.label)]" }.joined(separator: " | ")) }; fflush(stdout)
        case "family": print("famille de \(arg) : \(await Mindset.family(arg)) ; liées : \(m.kin.map(\.name))"); fflush(stdout)
        case "url": if let u = URL(string: arg) { m.handle(u) { quick.show($0) } }
        case "key": key(arg)
        case "type": for ch in arg { type(ch) ; try? await Task.sleep(for: .milliseconds(12)) }
        case "click": let p = arg.split(separator: " ").compactMap { Double($0) }; await click(p[0], p[1])
        case "rclick": let p = arg.split(separator: " ").compactMap { Double($0) }; for t in [NSEvent.EventType.rightMouseDown, .rightMouseUp] { if let e = event(t, p[0], p[1]) { NSApp.postEvent(e, atStart: false) }; try? await Task.sleep(for: .milliseconds(80)) }
        case "presser":
            // Un bouton par son nom, où qu'il soit : on clique en son milieu, comme une main.
            if let c = await controls().first(where: { $0.name.folded.contains(arg.folded) }) { await click(c.frame.midX, c.frame.midY) } else { check(false, "bouton « \(arg) » introuvable") }
        case "bouton": let off = arg.hasPrefix("- "), name = off ? String(arg.dropFirst(2)) : arg, list = await controls(); check(list.contains { $0.name.folded.contains(name.folded) } != off, off ? "pas de bouton « \(name) »" : "bouton « \(name) »")
        case "lecture?": check(m.reading == (arg == "on"), m.reading ? "lecture ouverte" : "lecture fermée")
        case "aside": print("menu : \(m.aside.map { "\($0.about)" } ?? "fermé") ; sélection \(m.selection.count), épinglées \(m.store.pinned.count), lecture \(m.reading), ouverte \(m.opened.flatMap { m.store[$0]?.name } ?? "rien"), densité \(m.density)"); fflush(stdout)
        case "pli":
            // pli fichier.json [> déjà] : le pli passe par l'exécutable lui-même, comme si un navigateur l'appelait.
            let old = arg.hasSuffix(" > déjà"), arg = arg.replacingOccurrences(of: " > déjà", with: "")
            if let d = try? Data(contentsOf: URL(fileURLWithPath: arg)), let exe = Bundle.main.executableURL {
                let p = Process(), i = Pipe(), o = Pipe(); p.executableURL = exe; p.arguments = [Runner.guest]; p.standardInput = i; p.standardOutput = o; try? p.run()
                var n = UInt32(d.count); let head = withUnsafeBytes(of: &n) { Data($0) }
                let said = await Task.detached { () -> Data in try? i.fileHandleForWriting.write(contentsOf: head + d); try? i.fileHandleForWriting.close(); return o.fileHandleForReading.readDataToEndOfFile() }.value
                check(String(decoding: said.dropFirst(4), as: UTF8.self) == "{\"ok\":true,\"known\":\(old)}", old ? "le navigateur apprend que c’est déjà gardé" : "le pli est accepté")
            } else { check(false, "pli introuvable : \(arg)") }
        case "uri": if let u = URL(string: arg) { m.handle(u) { m.keeper.keep(text: $0) } }
        case "tagsof": if let c = card(arg, m) { print("tags de \(c.name) : à toi \(c.tags), Mind \(c.mindTags), voulu \(c.wanted), fait \(c.done), espaces \(m.store.spaces.filter { m.store.members(of: $0).contains(c.id) }.map(\.name))"); fflush(stdout) }
        case "space": var s = Space(); s.name = arg; s.color = "#8CB7F2"; m.store.put(s)
        case "known": try? await Task.sleep(for: .milliseconds(500)); known = Set(await controls().map(\.mark)); print("déjà vus : \(known.count) boutons")
        case "touch": await touch(arg, shots)
        case "stage": stage = arg == "quick" ? quick.panel : nil; try? await Task.sleep(for: .milliseconds(300))
        case "linger": let p = arg.split(separator: " ").compactMap { Double($0) }; _ = await front(); await linger(p[0], p[1], 500)
        case "reveal":
            // reveal x y x2 y2 : un bouton que seul le survol fait naître. On s'attarde au premier point, puis on glisse jusqu'au second.
            let p = arg.split(separator: " ").compactMap { Double($0) }; guard await front() else { check(false, "fenêtre devant"); break }
            await linger(3, 3, 200); await linger(p[0], p[1], 600); let bare = grab(window())
            NSCursor.iBeam.set(); await linger(p[2], p[3], 260)
            check(pointer() == "main", "né au survol, en \(Int(p[2])), \(Int(p[3])) : \(pointer()), \(gap(bare, grab(window()), CGRect(x: p[2] - 15, y: p[3] - 15, width: 30, height: 30))) points changés")
        case "map":
            // map x1 x2 pas y1 y2 pas : les curseurs d'une zone, chaque point abordé depuis un endroit neutre.
            let p = arg.split(separator: " ").compactMap { Double($0) }
            for y in stride(from: p[3], through: p[4], by: p[5]) {
                var line = ""
                for x in stride(from: p[0], through: p[1], by: p[2]) { hover(3, 3); NSCursor.crosshair.set(); hover(x, y); try? await Task.sleep(for: .milliseconds(12)); line += ["main": "M", "texte": "I", "flèche": "."][pointer()] ?? "?" }
                print("ligne \(Int(y)) \(line)")
            }
        case "cursor":
            // cursor x y main|texte|flèche : le curseur obtenu en s'attardant à cet endroit.
            let p = arg.split(separator: " ").map(String.init); guard await front() else { check(false, "fenêtre devant"); break }
            await linger(Double(p[0]) ?? 0, Double(p[1]) ?? 0, 240); check(pointer() == p[2], "curseur en \(p[0]), \(p[1]) : \(pointer()), attendu \(p[2])")
        case "éclairs": await flashes(Int(arg.split(separator: " ").first ?? "") ?? 8, arg.contains("pression"), m, shots)
        case "hover": let p = arg.split(separator: " ").compactMap { Double($0) }; hover(p[0], p[1])
        // wheel y, ou wheel y x h : ce qui défile sous ce point.
        case "wheel": let p = arg.split(separator: " ").compactMap { Double($0) }; wheel(p.first ?? 0, p.count > 2 ? p[1] : nil, p.last ?? 0)
        case "text": if let c = card(arg, m) { print("[[\(c.text)]]") }
        case "delete": if let c = card(arg, m) { m.forget([c.id]) }
        case "undo": m.undo()
        case "adopt":
            // adopt films The OA : la première fiche du catalogue, gardée comme le ferait un clic.
            let p = arg.split(separator: " ", maxSplits: 1).map(String.init), shelf: Catalog.Shelf = ["livres": .books, "albums": .music, "titres": .songs, "films": .films][p[0]] ?? .books
            if let l = await Catalog.search(p[1], shelf).first { m.keeper.adopt(await Catalog.sketch(l, media: m.store.db.media)); check(true, "\(p[1]) : « \(l.title) », \(l.author)") } else { check(false, "\(arg) au catalogue") }
        case "lieu":
            // lieu Nom > Adresse : un lieu rangé sans rien d'autre que son adresse.
            let p = arg.components(separatedBy: " > "); var c = Card(.place, p[0]); c.facts = ["Adresse": p[1], "lat": "43.295", "lon": "5.374"]; m.keeper.admit(c)
        case "tagged":
            // tagged Nom > un, deux, -trois : ces tags y sont, ou n'y sont pas.
            let p = arg.components(separatedBy: " > "), c = card(p[0], m), have = Set((c?.allTags ?? []).map(\.folded)), want = p[1].components(separatedBy: ",").map { $0.clean.folded }
            check(c != nil && want.allSatisfy { $0.hasPrefix("-") ? !have.contains(String($0.dropFirst())) : have.contains($0) }, "tags de \(p[0]) : \(c?.allTags ?? []), voulu \(p[1])")
        case "about": let p = arg.components(separatedBy: " > "), t = card(p[0], m)?.text ?? ""; check(p[1].hasPrefix("-") ? !t.folded.contains(p[1].dropFirst().description.folded) : t.folded.contains(p[1].folded), "\(p[0]) : « \(t.prefix(140))… »")
        case "assign": let p = arg.components(separatedBy: " > "); if let c = card(p[0], m), let s = m.store.spaces.first(where: { $0.name == p[1] }) { m.store.assign(c.id, to: s.id, true) }
        case "export": do { try Archive.export(m.store, to: URL(fileURLWithPath: arg)); check(true, "export") } catch { check(false, "export \(error)") }
        case "restore": do { let n = try Archive.restore(m.store, from: URL(fileURLWithPath: arg)) { if !m.profile.exists { m.profile = $0 } }; check(true, "restauration de \(n)") } catch { check(false, "restauration \(error)") }
        case "crowd":
            // Bibliothèque volumineuse pour mesurer la fluidité.
            let base = m.store.alive; var many: [Card] = []
            for i in 0..<(Int(arg) ?? 1000) { var c = base[i % base.count]; c.id = UUID().uuidString; c.created = Date().addingTimeInterval(-Double(i) * 4000); c.touched = c.created; c.pinned = nil; many.append(c) }
            m.store.save(many)
        case "measure":
            let t = Date(); _ = m.store.search(Query(text: arg)); print("recherche « \(arg) » sur \(m.store.cards.count) cartes : \(Int(Date().timeIntervalSince(t) * 1000)) ms")
        case "frames": await frames(arg)
        // MARK: Hors de la fenêtre
        case "barre":
            // barre garde | bas | haut | tout | ferme : une touche de la barre, par le même chemin que le clavier.
            func pad(_ v: NSView?) -> NSTextView? { (v as? NSTextView) ?? v?.subviews.lazy.compactMap(pad).first }
            guard let t = pad(quick.panel?.contentView) as? BarPad.Field else { check(false, "barre ouverte"); break }
            switch arg {
            case "garde": t.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            case "bas": t.doCommand(by: #selector(NSResponder.moveDown(_:)))
            case "haut": t.doCommand(by: #selector(NSResponder.moveUp(_:)))
            case "tout": _ = t.act(.seek)
            case "colle": t.paste(nil)
            default: t.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            }
        case "barre?": let on = quick.panel?.isVisible == true && quick.panel?.occlusionState.contains(.visible) == true; check(on == (arg == "on"), "la barre est \(on ? "à l’écran" : "fermée")")
        case "autour": quick.around.app = NSRunningApplication.runningApplications(withBundleIdentifier: arg).first; quick.around.page = nil; quick.around.files = 0
        case "nid":
            guard let n = Delegate.shared?.nest else { break }
            switch arg { case "on": n.open(held: false); case "off": n.close(); case "près": n.mood.stage = .near; case "dessus": n.mood.stage = .over; default: shoot(n.pane, shots.appending(path: arg + ".png")) }
        case "nid?": let on = Delegate.shared?.nest.pane != nil; check(on == (arg == "on"), "le nid est \(on ? "là" : "parti")")
        case "lache":
            // lache barre|nid <ce que l'on lâche> : fichiers séparés par des virgules, image:/chemin, une adresse, ou du texte.
            let p = arg.split(separator: " ", maxSplits: 1).map(String.init), pane = p[0] == "nid" ? Delegate.shared?.nest.pane : quick.panel
            guard let pad = pane?.contentView as? DropPad else { check(false, "\(p[0]) ouvert pour le dépôt"); break }
            let board = NSPasteboard(name: .init("mind.geste.\(ProcessInfo.processInfo.processIdentifier)")); board.clearContents(); let i = NSPasteboardItem()
            if p[1].hasPrefix("image:") { if let d = try? Data(contentsOf: URL(fileURLWithPath: String(p[1].dropFirst(6)))) { i.setData(d, forType: p[1].hasSuffix("png") ? .png : .init("public.jpeg")) }; board.writeObjects([i]) }
            else if p[1].hasPrefix("carte:") { i.setData(Data("x".utf8), forType: .init("io.github.livingtwice.mind.card")); board.writeObjects([i]) }
            else if p[1].hasPrefix("/") { board.writeObjects(p[1].components(separatedBy: ",").map { NSURL(fileURLWithPath: $0) }) }
            else if p[1].hasPrefix("http") { let l = p[1].components(separatedBy: " > "); i.setString(l[0], forType: .URL); i.setString(l[0], forType: .string); if l.count > 1 { i.setString(l[1], forType: .init("public.url-name")) }; board.writeObjects([i]) }
            else { board.writeObjects([p[1] as NSString]) }
            let info = Fake(board, pane), seen = pad.draggingEntered(info)
            if p[1].hasPrefix("carte:") { check(seen.isEmpty, "une carte de Mind n’y entre pas"); break }
            try? await Task.sleep(for: .milliseconds(350)); shoot(pane, shots.appending(path: "lache-\(p[0]).png"))
            check(!seen.isEmpty && pad.performDragOperation(info), "dépôt sur \(p[0]) : \(p[1].suffix(40))")
        case "chuchote": Delegate.shared?.whisper.mute = arg == "off"; if arg != "off", arg != "on" { shoot(Delegate.shared?.whisper.pane, shots.appending(path: arg + ".png")) }
        case "chuchote?": let w = Delegate.shared?.whisper; check(w?.pane != nil && w?.said.contains(arg) == true, "dehors, Mind dit « \(w?.pane == nil ? "rien" : w?.said ?? "") », attendu « \(arg) »")
        case "chuchote!": if let d = Delegate.shared?.whisper.deeds.first(where: { $0.name == arg }) { d.run() } else { check(false, "geste « \(arg) »") }
        case "retire": Delegate.shared?.retire(); try? await Task.sleep(for: .milliseconds(500))
        case "devant": m.front(); try? await Task.sleep(for: .milliseconds(500))
        case "veille": check((NSApp.activationPolicy() == .accessory) == (arg == "on"), NSApp.activationPolicy() == .accessory ? "Mind veille, hors du Dock" : "Mind est dans le Dock")
        case "verrou":
            // Rouvrir la fenêtre repose le verrou. Tout se défait dans le même souffle : Touch ID n'a pas le temps d'être appelé.
            let was = m.lock; m.lock = true; m.front(); let shut = m.locked; m.locked = false; m.lock = was; check(shut, "le verrou se repose à la réouverture")
        case "morceaux": let p = arg.components(separatedBy: " > "), (w, t) = QuickView.part(p[0]); check(w == p[1] && t.joined(separator: ",") == (p.count > 2 ? p[2] : ""), "« \(p[0]) » donne « \(w) » et \(t)")
        case "lecture-page": let p = arg.components(separatedBy: " > "), g = Grasp.read(page: p[0].replacingOccurrences(of: "\\n", with: "\n")); check(p[1] == "-" ? g == nil : g.map { "\($0.url.absoluteString) \($0.title)" } == p[1], "page lue : \(g.map { "\($0.url) \($0.title)" } ?? "aucune")")
        case "scripts":
            // Chaque question posée à un navigateur ou au Finder s'écrit dans une langue que macOS comprend. Rien n'est envoyé.
            for id in Grasp.safari.union(Grasp.chromium).sorted() where NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil { var e: NSDictionary?; let ok = NSAppleScript(source: Grasp.script(page: id))?.compileAndReturnError(&e) == true; check(ok, "question à \(id)\(ok ? "" : " : \(e ?? [:])")") }
            var e: NSDictionary?; check(NSAppleScript(source: Grasp.chosen)?.compileAndReturnError(&e) == true, "question au Finder")
        case "partage":
            // partage fichier,fichier : ce que dépose le menu Partager. « ! nom » : un dossier hors du courrier est refusé.
            if arg.hasPrefix("! ") { let d = try? JSONSerialization.data(withJSONObject: ["kind": "files", "folder": String(arg.dropFirst(2))]); try? d?.write(to: Runner.box.appending(path: "0-intrus.json")); try? await Task.sleep(for: .milliseconds(500)); break }
            let room = Runner.box.appending(path: "Partage-" + UUID().uuidString); try? FileManager.default.createDirectory(at: room, withIntermediateDirectories: true)
            for f in arg.components(separatedBy: ",") { try? FileManager.default.copyItem(at: URL(fileURLWithPath: f), to: room.appending(path: URL(fileURLWithPath: f).lastPathComponent)) }
            try? JSONSerialization.data(withJSONObject: ["kind": "files", "folder": room.lastPathComponent]).write(to: Runner.box.appending(path: "1-partage.json"), options: .atomic); try? await Task.sleep(for: .milliseconds(600))
        case "vol":
            // vol nom [> ms] : ouvre puis referme cette carte, et dit combien l'écran a attendu. Au-delà du plus long arrêt permis, l'essai échoue.
            let p = arg.components(separatedBy: " > "); guard let c = card(p[0], m) else { check(false, "carte \(arg) introuvable"); break }
            let a = await flight { m.open(c.id) }; try? await Task.sleep(for: .milliseconds(500)); let b = await flight { m.close() }
            print("vol de [\(c.kind.label)] \(c.name.clipped(24)) : ouverture \(a.said) ; fermeture \(b.said)"); fflush(stdout)
            if let most = p.dropFirst().first.flatMap(Double.init) { check(max(a.worst, b.worst) <= most, "aucun arrêt de plus de \(Int(most)) ms : \(Int(a.worst)) puis \(Int(b.worst))") }
        default: check(false, "commande inconnue : \(verb)")
        }
    }
    private final class Fake: NSObject, NSDraggingInfo {
        let board: NSPasteboard; var spot = NSPoint.zero; weak var room: NSWindow?
        init(_ b: NSPasteboard, _ w: NSWindow?) { board = b; room = w }
        var draggingDestinationWindow: NSWindow? { room }
        var draggingSourceOperationMask: NSDragOperation { .copy }
        var draggingLocation: NSPoint { spot }
        var draggedImageLocation: NSPoint { spot }
        var draggedImage: NSImage? { nil }
        var draggingPasteboard: NSPasteboard { board }
        var draggingSource: Any? { nil }
        let draggingSequenceNumber = Int.random(in: 1...1_000_000)
        func slideDraggedImage(to screenPoint: NSPoint) {}
        var draggingFormation: NSDraggingFormation = .default
        var animatesToDestination = false
        var numberOfValidItemsForDrop = 1
        func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:], using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
        var springLoadingHighlight: NSSpringLoadingHighlight { .none }
        func resetSpringLoading() {}
        // AppKit interroge aussi ces deux accès privés sur les vrais gestes.
        private var last: UInt = NSDragOperation.copy.rawValue
        @objc(_lastDragDestinationOperation) func lastOperation() -> UInt { last }
        @objc(_setLastDragDestinationOperation:) func setLastOperation(_ o: UInt) { last = o }
    }
    private static func drag(_ x: Double, _ y: Double, _ paths: [String], _ shots: URL, _ m: Model) async {
        guard let w = window(), let room = w.contentView else { return }
        // La vue la plus profonde qui accepte des dépôts sous ce point, comme le ferait AppKit.
        func deepest(_ v: NSView) -> NSView? {
            for c in v.subviews.reversed() where !c.isHidden && c.convert(c.bounds, to: nil).contains(NSPoint(x: x, y: w.frame.height - y)) { if let d = deepest(c) { return d } }
            return v.registeredDraggedTypes.isEmpty ? nil : v
        }
        guard let host = deepest(room) else { check(false, "aucune vue n'accepte de dépôt"); return }
        print("dépôt sur \(Swift.type(of: host)) : \(host.registeredDraggedTypes.map(\.rawValue).prefix(12))")
        // Un presse-papiers à part, comme la pile du Dock ou certains navigateurs : celui du système garde le geste d'avant, et n'est jamais touché.
        let board = NSPasteboard(name: .init("mind.geste.\(ProcessInfo.processInfo.processIdentifier)")); board.clearContents()
        var load: [NSPasteboardWriting] = []
        for t in paths { if t.hasPrefix("carte:"), let c = card(String(t.dropFirst(6)), m) { let i = NSPasteboardItem(); i.setData(Data(c.id.utf8), forType: .init("io.github.livingtwice.mind.card")); load.append(i); m.dragging = c.id } else if t.hasPrefix("image:") { let i = NSPasteboardItem(), u = URL(fileURLWithPath: String(t.dropFirst(6))); if let d = try? Data(contentsOf: u) { i.setData(d, forType: u.pathExtension == "png" ? .png : .init("public.jpeg")) }; load.append(i) } else if t.hasPrefix("/") { load.append(NSURL(fileURLWithPath: t)) } else if t.hasPrefix("http"), let u = NSURL(string: t) { load.append(u) } else { load.append(t as NSString) } }
        board.writeObjects(load)
        let info = Fake(board, w)
        info.spot = NSPoint(x: x - 160, y: w.frame.height - y)
        let first = host.draggingEntered(info)
        for i in 0..<12 { info.spot = NSPoint(x: x - 160 + Double(i) * 160 / 11, y: w.frame.height - y); _ = host.draggingUpdated(info); try? await Task.sleep(for: .milliseconds(30)) }
        shoot(w, shots.appending(path: "survol.png"))
        check(!first.isEmpty, "dépôt accepté, \(m.dropCount) élément(s) comptés")
        let ok = host.prepareForDragOperation(info) && host.performDragOperation(info); host.concludeDragOperation(info); host.draggingEnded(info)
        check(ok, "dépôt reçu")
    }
    private static func event(_ type: NSEvent.EventType, _ x: Double, _ y: Double) -> NSEvent? {
        guard let w = window() else { return nil }
        return NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: w.frame.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
    }
    private static func click(_ x: Double, _ y: Double) async {
        for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { if let e = event(t, x, y) { NSApp.postEvent(e, atStart: false) }; try? await Task.sleep(for: .milliseconds(90)) }
    }
    private static func hover(_ x: Double, _ y: Double) { if let e = event(.mouseMoved, x, y) { spot = e.locationInWindow; corner = window()?.frame.origin ?? .zero; NSApp.sendEvent(e) } }
    /// Un pointeur qui s'attarde : il bouge toujours un peu.
    private static func linger(_ x: Double, _ y: Double, _ ms: Int) async { for i in 0..<max(1, ms / 30) { hover(x + Double(i % 2), y); try? await Task.sleep(for: .milliseconds(30)) } }
    nonisolated(unsafe) private static var spot = NSPoint.zero, corner = NSPoint.zero
    private static var borrowed = false, woken = 0, stir = false
    /// SwiftUI relit la souris entre deux mouvements : la répétition lui donne la sienne.
    private static func borrow() {
        guard !borrowed else { return }; borrowed = true
        if let m = class_getInstanceMethod(NSWindow.self, #selector(getter: NSWindow.mouseLocationOutsideOfEventStream)) { let b: @convention(block) (AnyObject) -> NSPoint = { _ in spot }; method_setImplementation(m, imp_implementationWithBlock(b)) }
        if let m = class_getClassMethod(NSEvent.self, #selector(getter: NSEvent.mouseLocation)) { let b: @convention(block) (AnyObject) -> NSPoint = { _ in NSPoint(x: corner.x + spot.x, y: corner.y + spot.y) }; method_setImplementation(m, imp_implementationWithBlock(b)) }
    }
    /// Survols et curseurs ne vont qu'à l'app de devant, et à la fenêtre où se trouve le vrai pointeur : on passe devant, et la fenêtre va se glisser sous lui. La souris, elle, n'est jamais déplacée.
    private static func front() async -> Bool {
        for _ in 0..<20 {
            if let w = window() {
                let m = CGEvent(source: nil).map { NSPoint(x: $0.location.x, y: (NSScreen.screens.first?.frame.height ?? 0) - $0.location.y) } ?? .zero, r = w.frame.insetBy(dx: 90, dy: 90)
                if !w.frame.insetBy(dx: 10, dy: 10).contains(m) { w.setFrameOrigin(NSPoint(x: w.frame.minX + (m.x < r.minX ? m.x - r.minX : m.x > r.maxX ? m.x - r.maxX : 0), y: w.frame.minY + (m.y < r.minY ? m.y - r.minY : m.y > r.maxY ? m.y - r.maxY : 0))) }
                else if woken != w.windowNumber || stir {
                    // Une fenêtre née sous un pointeur immobile ne sait pas qu'il est là : elle s'écarte et revient.
                    woken = w.windowNumber; stir = false; let o = w.frame.origin
                    w.setFrameOrigin(NSPoint(x: o.x, y: o.y - 3000)); try? await Task.sleep(for: .milliseconds(120)); w.setFrameOrigin(o); try? await Task.sleep(for: .milliseconds(120))
                }
                else if NSApp.isActive, w.isKeyWindow { borrow(); return true }
            }
            NSApp.activate(ignoringOtherApps: true); window()?.makeKeyAndOrderFront(nil); try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    // MARK: Boutons

    struct Control: Sendable { var name: String, role: String, frame: CGRect, on: Bool; var mark: String { "\(name) \(Int(frame.minX)) \(Int(frame.minY)) \(Int(frame.width))" } }
    private static var known = Set<String>(), faces: [String: String] = [:]
    private static func pointer() -> String {
        let c = NSCursor.current
        return c == .pointingHand ? "main" : c == .iBeam ? "texte" : c == .arrow ? "flèche" : c.image.tiffRepresentation == NSCursor.pointingHand.image.tiffRepresentation ? "main" : c.image.tiffRepresentation == NSCursor.iBeam.image.tiffRepresentation ? "texte" : c.image.tiffRepresentation == NSCursor.arrow.image.tiffRepresentation ? "flèche" : "autre \(c.image.size)"
    }
    /// Tout ce que l'accessibilité présente comme cliquable, en coordonnées de fenêtre, origine en haut. SwiftUI ne construit cet arbre que pour qui le lit : l'app s'interroge elle-même, comme le ferait VoiceOver.
    private static func controls() async -> [Control] {
        guard let w = window(), let tall = NSScreen.screens.first?.frame.height else { return [] }
        let pid = ProcessInfo.processInfo.processIdentifier, room = CGRect(x: w.frame.minX, y: tall - w.frame.maxY, width: w.frame.width, height: w.frame.height)
        return await Task.detached { () -> [Control] in
            func ask(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
            var out: [Control] = []
            func box(_ e: AXUIElement) -> CGRect? {
                guard let p = ask(e, kAXPositionAttribute), let z = ask(e, kAXSizeAttribute) else { return nil }
                var o = CGPoint.zero, s = CGSize.zero; AXValueGetValue(p as! AXValue, .cgPoint, &o); AXValueGetValue(z as! AXValue, .cgSize, &s)
                return CGRect(x: o.x - room.minX, y: o.y - room.minY, width: s.width, height: s.height)
            }
            func walk(_ e: AXUIElement, _ depth: Int, _ port: CGRect) {
                let role = ask(e, kAXRoleAttribute) as? String ?? "", port = role == "AXScrollArea" ? port.intersection(box(e) ?? port) : port
                if ["AXButton", "AXMenuButton", "AXPopUpButton", "AXLink"].contains(role), !["AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton", "AXIncrementPage", "AXDecrementPage", "AXIncrementArrow", "AXDecrementArrow"].contains(ask(e, kAXSubroleAttribute) as? String ?? ""), let f = box(e) {
                    let name = [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute, kAXValueAttribute].compactMap { ask(e, $0) as? String }.first { !$0.isEmpty } ?? "sans nom"
                    if f.width > 2, f.height > 2, port.insetBy(dx: 2, dy: 2).contains(CGPoint(x: f.midX, y: f.midY)) { out.append(Control(name: name.replacingOccurrences(of: "\n", with: " "), role: role, frame: f, on: ask(e, kAXEnabledAttribute) as? Bool ?? true)) }
                }
                if depth < 60 { for c in ask(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(c, depth + 1, port) } }
            }
            for x in ask(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement] ?? [] { if let f = box(x), abs(f.minX) < 3, abs(f.minY) < 3, abs(f.width - room.width) < 3 { walk(x, 0, CGRect(origin: .zero, size: room.size)) } }
            var met = Set<String>(); return out.filter { met.insert($0.mark).inserted }
        }.value
    }
    /// Combien de points changent nettement entre deux images d'une même zone, sur 14 400.
    private static func gap(_ a: CGImage?, _ b: CGImage?, _ r: CGRect) -> Int {
        guard let a, let b, let w = window() else { return 0 }
        // Sur une très grande zone, seul le cœur compte : c'est là que se tient l'icône.
        let k = Double(a.width) / w.frame.width, z = r.insetBy(dx: max(-9, (r.width - 230) / 2), dy: max(-9, (r.height - 230) / 2)), side = 120
        func pixels(_ i: CGImage) -> [UInt8] {
            var px = [UInt8](repeating: 0, count: side * side * 4)
            guard let c = i.cropping(to: CGRect(x: z.minX * k, y: z.minY * k, width: z.width * k, height: z.height * k)) else { return px }
            px.withUnsafeMutableBytes { m in CGContext(data: m.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(c, in: CGRect(x: 0, y: 0, width: side, height: side)) }
            return px
        }
        let p = pixels(a), q = pixels(b)
        return stride(from: 0, to: p.count, by: 4).reduce(0) { n, i in n + ((0..<3).contains { abs(Int(p[i + $0]) - Int(q[i + $0])) > 7 } ? 1 : 0) }
    }
    /// Passe sur chaque bouton visible, le curseur laissé en barre de texte juste avant : la main doit venir, et le bouton répondre à l'œil.
    private static func touch(_ screen: String, _ shots: URL) async {
        guard await front() else { check(false, "\(screen) : fenêtre devant"); return }
        let list = await controls().filter { !known.contains($0.mark) && $0.on }
        await linger(3, 3, 400)
        var dead: [String] = [], still: [String] = []
        for c in list {
            var hand = false, alive = false
            // Un second essai écarte un vrai mouvement de souris au mauvais moment.
            for turn in 0..<2 where !(hand && alive) {
                if turn == 1 { stir = true; _ = await front() }
                await linger(3, 3, 120); let before = grab(window())
                NSCursor.iBeam.set(); await linger(c.frame.midX, c.frame.midY, 210)
                if pointer() == "main" { hand = true }; if gap(before, grab(window()), c.frame) >= 4 || c.role == "AXPopUpButton" { alive = true }
            }
            let line = "\(c.name.prefix(46)) \(Int(c.frame.midX)),\(Int(c.frame.midY)) \(Int(c.frame.width))×\(Int(c.frame.height))"
            if !hand { dead.append(line) }; if !alive { still.append(line) }
        }
        check(!list.isEmpty && dead.isEmpty, "\(screen) : \(list.count - dead.count) boutons sur \(list.count) prennent la main" + (dead.isEmpty ? "" : ". Sans : " + dead.joined(separator: " | ")))
        check(!list.isEmpty && still.isEmpty, "\(screen) : \(list.count - still.count) boutons sur \(list.count) réagissent" + (still.isEmpty ? "" : ". Sans : " + still.joined(separator: " | ")))
        await linger(3, 3, 60); known.formUnion(list.map(\.mark))
    }
    private static func type(_ c: Character) {
        for t in [NSEvent.EventType.keyDown, .keyUp] { if let e = NSEvent.keyEvent(with: t, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window()?.windowNumber ?? 0, context: nil, characters: String(c), charactersIgnoringModifiers: String(c), isARepeat: false, keyCode: 0) { NSApp.sendEvent(e) } }
    }
    private static func key(_ name: String) {
        var parts = name.components(separatedBy: "+"); let last = parts.removeLast()
        let codes: [String: (UInt16, String)] = ["esc": (53, "\u{1b}"), "return": (36, "\r"), "tab": (48, "\t"), "left": (123, "\u{F702}"), "right": (124, "\u{F703}"), "down": (125, "\u{F701}"), "up": (126, "\u{F700}"), "delete": (51, "\u{7f}"), "space": (49, " "), "home": (115, "\u{F729}"), "end": (119, "\u{F72B}")]
        var flags: NSEvent.ModifierFlags = []; if parts.contains("cmd") { flags.insert(.command) }; if parts.contains("shift") { flags.insert(.shift) }; if parts.contains("alt") { flags.insert(.option) }
        if ["left", "right", "up", "down"].contains(last) { flags.formUnion([.numericPad, .function]) }
        let (code, chars) = codes[last] ?? (["&": 18, "é": 19, "\"": 20, "1": 18, "2": 19, "3": 20, "f": 3, "n": 45, "k": 40, "m": 46, "w": 6, "o": 31, "v": 9, "r": 15][last] ?? 0, last)
        for t in [NSEvent.EventType.keyDown, .keyUp] { if let e = NSEvent.keyEvent(with: t, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window()?.windowNumber ?? 0, context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) {
            // Une fenêtre en arrière-plan ne reçoit pas les raccourcis : on les lui donne en main propre.
            if t == .keyDown, flags.contains(.command), window()?.isKeyWindow == false, window()?.performKeyEquivalent(with: e) == true { continue }
            NSApp.sendEvent(e)
        } }
    }
    private static var pages: pid_t = 0
    private static func scroller(_ v: NSView?) -> NSScrollView? {
        guard let v else { return nil }
        if let s = v as? NSScrollView, (s.documentView?.frame.height ?? 0) > s.frame.height + 40 { return s }
        for c in v.subviews.reversed() { if let s = scroller(c) { return s } }
        return nil
    }
    /// Le plus petit cadre défilant sous un point : la fiche plutôt que la grille qui dort derrière.
    private static func scroller(at p: NSPoint) -> NSScrollView? {
        func all(_ v: NSView) -> [NSScrollView] { ((v as? NSScrollView).map { [$0] } ?? []) + v.subviews.flatMap(all) }
        return all(window()?.contentView ?? NSView()).filter { !$0.isHiddenOrHasHiddenAncestor && ($0.documentView?.frame.height ?? 0) > $0.frame.height + 10 && $0.convert($0.bounds, to: nil).contains(p) }.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }
    /// éclairs 8 : le pointeur traverse les images visibles, et chaque capture est comparée aux autres. Une image qui devient un aplat un instant se voit là.
    /// éclairs 8 pression : le cache d'images se vide sans arrêt, comme le fait macOS quand la mémoire manque.
    private static func flashes(_ most: Int, _ pressed: Bool, _ m: Model, _ shots: URL) async {
        guard let w = window(), let room = w.contentView else { check(false, "fenêtre"); return }
        borrow(); guard await front() else { check(false, "fenêtre devant"); return }
        /// Les calques qui se fondent avec ce qu'ils recouvrent : le système doit relire l'écran pour les peindre.
        func blends(_ l: CALayer) -> [String] { (l.compositingFilter.map { ["\($0) \(Int(l.bounds.width))×\(Int(l.bounds.height))"] } ?? []) + (l.sublayers ?? []).flatMap(blends) }
        let still = Set(room.layer.map(blends) ?? []); print("    fondus au repos : \(still.sorted())")
        let high = w.frame.height, wide = w.frame.width
        let list = m.store.alive.filter { !$0.cover.isEmpty }.compactMap { c in m.locate(c.id).map { (c, $0) } }.filter { $0.1.minY > 60 && $0.1.maxY < high - 10 && $0.1.minX > 0 && $0.1.maxX < wide }.prefix(most)
        check(!list.isEmpty, "\(list.count) images à survoler")
        for (c, r) in list {
            let screen = CGRect(x: w.frame.minX + r.minX, y: (NSScreen.screens.first?.frame.height ?? 0) - w.frame.maxY + r.minY, width: r.width, height: r.height).insetBy(dx: r.width * 0.12, dy: r.height * 0.12)
            let id = UInt32(w.windowNumber), film = Task.detached { () -> [(Double, CGImage)] in
                var seen: [(Double, CGImage)] = []
                while !Task.isCancelled { if let i = Self.strip(id, screen) { seen.append(Self.relief(of: i)) }; try? await Task.sleep(for: .milliseconds(4)) }
                return seen
            }
            let squeeze = Task.detached { while pressed, !Task.isCancelled { ImageBank.shared.rest(); try? await Task.sleep(for: .milliseconds(2)) } }
            try? await Task.sleep(for: .milliseconds(120)); var most = Set<String>()
            for turn in 0..<2 {
                for i in 0...36 { let k = Double(i) / 36; hover(r.minX + r.width * (0.04 + 0.92 * k), r.minY + r.height * (turn == 0 ? 0.2 + 0.6 * k : 0.8 - 0.6 * k)); try? await Task.sleep(for: .milliseconds(12)); if i % 12 == 6 { most.formUnion(Set(room.layer.map(blends) ?? []).subtracting(still)) } }
                hover(4, high - 4); try? await Task.sleep(for: .milliseconds(turn == 0 ? 160 : 1100))
            }
            film.cancel(); squeeze.cancel(); let seen = await film.value, relief = seen.map(\.0); guard !seen.isEmpty else { check(false, "\(c.name) : aucune capture"); continue }
            let usual = relief.sorted()[relief.count / 2], worst = relief.indices.min { relief[$0] < relief[$1] } ?? 0, flat = relief.filter { $0 < usual * 0.5 }.count
            print(String(format: "    %@ : %d captures, relief habituel %.1f, au pire %.1f, aplats %d, fond %@, fondus ", c.name, relief.count, usual, relief[worst], flat, c.colors.first ?? "") + "\(most.sorted())")
            if flat > 0 { try? NSBitmapImageRep(cgImage: seen[worst].1).representation(using: .png, properties: [:])?.write(to: shots.appending(path: "eclair-\(c.name.prefix(8)).png")) }
            check((relief.max() ?? 0) - relief[worst] > 0.05, "\(c.name) : le survol a pris")
            check(flat == 0, "\(c.name) garde son image sous le pointeur"); check(most.isEmpty, "\(c.name) : aucun reflet à refondre")
        }
    }
    nonisolated private static func strip(_ id: UInt32, _ r: CGRect) -> CGImage? {
        typealias Grab = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let f = dlsym(dlopen(nil, RTLD_NOW), "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(f, to: Grab.self)(r, 8, id, 1 | 16)?.takeRetainedValue()
    }
    /// Le relief d'une image : l'écart entre ses clairs et ses sombres. Un aplat n'en a pas.
    nonisolated private static func relief(of i: CGImage) -> (Double, CGImage) {
        var px = [UInt8](repeating: 255, count: 48 * 48)
        CGContext(data: &px, width: 48, height: 48, bitsPerComponent: 8, bytesPerRow: 48, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)?.draw(i, in: CGRect(x: 0, y: 0, width: 48, height: 48))
        let v = px.map(Double.init), mean = v.reduce(0, +) / 2304
        return ((v.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / 2304).squareRoot(), i)
    }
    private static func wheel(_ y: Double, _ x: Double? = nil, _ up: Double = 0) { guard let s = x.flatMap({ scroller(at: NSPoint(x: $0, y: (window()?.frame.height ?? 0) - up)) }) ?? scroller(window()?.contentView) else { print("rien à défiler"); return }; s.contentView.scroll(to: NSPoint(x: 0, y: y)); s.reflectScrolledClipView(s.contentView) }

    /// Fait défiler la grille en continu et compte les images perdues.
    /// Le rythme des images pendant un geste : l'attente avant la première, le plus long arrêt, le retard en tout.
    private static func flight(_ go: () -> Void) async -> (worst: Double, said: String) {
        guard let view = window()?.contentView else { return (0, "") }
        final class Clock: NSObject { var times: [CFTimeInterval] = []; @objc func tick(_ l: CADisplayLink) { times.append(CACurrentMediaTime()) } }
        let clock = Clock(), link = view.displayLink(target: clock, selector: #selector(Clock.tick(_:))); link.add(to: .main, forMode: .common); try? await Task.sleep(for: .milliseconds(120))
        let zero = CACurrentMediaTime(); go(); try? await Task.sleep(for: .milliseconds(900)); link.invalidate()
        let t = [zero] + clock.times.filter { $0 > zero }, gaps = zip(t.dropFirst(), t).map { ($0 - $1) * 1000 }, step = max(6, gaps.sorted()[gaps.count / 2])
        return (gaps.max() ?? 0, String(format: "première image %.0f ms, pire arrêt %.0f ms, retard %.0f ms, %d images", gaps.first ?? 0, gaps.max() ?? 0, gaps.reduce(0) { $0 + max(0, $1 - step * 1.5) }, gaps.count))
    }
    private static func frames(_ label: String) async {
        let still = label.hasPrefix("immobile"), s = scroller(window()?.contentView)
        guard s != nil || still, let view = window()?.contentView else { return }
        final class Clock: NSObject { var times: [CFTimeInterval] = []; var step: () -> Void = {}; @objc func tick(_ l: CADisplayLink) { times.append(l.timestamp); step() } }
        let clock = Clock(), link = view.displayLink(target: clock, selector: #selector(Clock.tick(_:)))
        // Descend, puis remonte, sans jamais quitter le contenu.
        let start = Date()
        let pace = label.contains("vite") ? 90.0 : 28.0, over = label.contains("survol")
        var y = s?.contentView.bounds.minY ?? 0, way = pace
        // Le temps que le fil principal passe vraiment à travailler, image par image.
        func spent() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6 }
        let zero = spent(), whole = Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1e6
        clock.step = { guard !still, let s else { return }; let end = (s.documentView?.frame.height ?? 0) - s.contentView.bounds.height; y += way; if y > end { y = end; way = -pace } else if y < 0 { y = 0; way = pace }; s.contentView.scroll(to: NSPoint(x: 0, y: y)); s.reflectScrolledClipView(s.contentView); if over { hover(520 + y.truncatingRemainder(dividingBy: 3), 430) } }
        // « import 12 » : douze secondes de mesure.
        let long = Double(label.split(separator: " ").last ?? "") ?? 3
        link.add(to: .main, forMode: .common); try? await Task.sleep(for: .seconds(long)); link.invalidate()
        let gaps = zip(clock.times.dropFirst(), clock.times).map(-).sorted(), n = gaps.count, real = Date().timeIntervalSince(start)
        guard n > 10 else { return }
        print("défilement \(label) : \(Int(Double(n) / real)) images/s, médiane \(Int(gaps[n / 2] * 1000)) ms, 95 % \(Int(gaps[n * 95 / 100] * 1000)) ms, pire \(Int(gaps[n - 1] * 1000)) ms, à-coups de plus de 40 ms : \(gaps.filter { $0 > 0.04 }.count), de plus de 120 ms : \(gaps.filter { $0 > 0.12 }.count)")
        print(String(format: "    fil principal %.1f ms par image, tout le programme %.1f ms", (spent() - zero) / Double(n), (Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1e6 - whole) / Double(n))); fflush(stdout)
    }
}
#endif
