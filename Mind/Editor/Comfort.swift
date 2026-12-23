import SwiftUI

/// Le confort d'écriture, choisi une fois : taille, largeur, interligne, et la manière dont la page se comporte.
@MainActor @Observable final class Habit {
    private let d = UserDefaults.standard
    var scale: Double { didSet { d.set(scale, forKey: "writeScale") } }
    var width: Int { didSet { d.set(width, forKey: "writeWidth") } }
    var lead: Int { didSet { d.set(lead, forKey: "writeLead") } }
    var typo: Bool { didSet { d.set(typo, forKey: "typo") } }
    var centred: Bool { didSet { d.set(centred, forKey: "writeCentred") } }
    var spot: Bool { didSet { d.set(spot, forKey: "writeSpot") } }
    var spell: Bool { didSet { d.set(spell, forKey: "writeSpell") } }
    init() {
        d.register(defaults: ["writeWidth": 1, "writeLead": 1, "typo": true, "writeSpell": true])
        scale = d.double(forKey: "writeScale"); width = d.integer(forKey: "writeWidth"); lead = d.integer(forKey: "writeLead")
        typo = d.bool(forKey: "typo"); centred = d.bool(forKey: "writeCentred"); spot = d.bool(forKey: "writeSpot"); spell = d.bool(forKey: "writeSpell")
    }
    var span: CGFloat { [0.84, 1, 1.24][min(2, max(0, width))] }
    var cut: Cut { var c = Cut.page; c.leading = [0.2, 0.32, 0.48][min(2, max(0, lead))]; return c }
    var manner: Manner { Manner(typo: typo, centred: centred, spot: spot, spell: spell) }
}

struct HabitPanel: View {
    @Bindable var habit: Habit
    @Environment(Model.self) private var model
    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 6) {
                ForEach(NoteFace.allCases) { f in
                    Button { model.face = f } label: { Text("Aa").font(.system(size: 19, design: f.design)).foregroundStyle(model.face == f ? Color.flame : Color.ink).frame(maxWidth: .infinity).frame(height: 44).background(Color.wash, in: .rect(cornerRadius: 11, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(model.face == f ? Color.flame : .clear, lineWidth: 1.5)).contentShape(.rect) }.buttonStyle(.own).help(f.rawValue)
                }
            }
            HStack(spacing: 10) {
                Image(systemName: "textformat.size.smaller").foregroundStyle(Color.soft)
                Slider(value: $habit.scale, in: -3...9, step: 1).tint(Color.flame).accessibilityLabel("Taille du texte")
                Image(systemName: "textformat.size.larger").foregroundStyle(Color.soft)
            }
            HStack(spacing: 14) {
                choice("Largeur", $habit.width, ["arrow.right.and.line.vertical.and.arrow.left", "rectangle.portrait", "arrow.left.and.line.vertical.and.arrow.right"], ["Étroite", "Normale", "Large"])
                choice("Interligne", $habit.lead, ["text.justify", "line.3.horizontal", "equal"], ["Serré", "Normal", "Aéré"])
            }
            Rectangle().fill(Color.line).frame(height: 1)
            VStack(alignment: .leading, spacing: 11) {
                switchRow("Typographie soignée", "« », ’, …, tirets et espaces insécables", $habit.typo)
                switchRow("La ligne au centre", "La page défile, le regard reste en place", $habit.centred)
                switchRow("Un paragraphe à la fois", "Le reste de la page s’efface", $habit.spot)
                switchRow("Orthographe", "Souligner pendant la frappe", $habit.spell)
            }
        }
        .font(.label(12.5)).foregroundStyle(Color.ink).padding(18).frame(width: 330)
    }
    private func choice(_ name: String, _ v: Binding<Int>, _ symbols: [String], _ said: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.label(11.5)).foregroundStyle(Color.soft)
            HStack(spacing: 2) { ForEach(0..<3) { i in Button { v.wrappedValue = i } label: { Image(systemName: symbols[i]).font(.system(size: 12, weight: .medium)).foregroundStyle(v.wrappedValue == i ? Color.flame : Color.soft).frame(maxWidth: .infinity).frame(height: 28).background(v.wrappedValue == i ? Color.paper : .clear, in: .rect(cornerRadius: 8, style: .continuous)).contentShape(.rect) }.buttonStyle(.own).help(said[i]).accessibilityLabel(name + " " + said[i]) } }.padding(3).background(Color.wash, in: .rect(cornerRadius: 10, style: .continuous))
        }
    }
    private func switchRow(_ name: String, _ why: String, _ v: Binding<Bool>) -> some View {
        Toggle(isOn: v) { VStack(alignment: .leading, spacing: 1) { Text(name).font(.label(13, .medium)); Text(why).font(.label(11.5)).foregroundStyle(Color.soft) }.frame(maxWidth: .infinity, alignment: .leading) }.toggleStyle(.switch).controlSize(.mini).tint(Color.flame)
    }
}

/// Ce que pèse un texte.
struct TellPanel: View {
    let text: String
    var body: some View {
        let plain = text.stripped, words = text.tally, marks = plain.filter { !$0.isNewline }.count, solid = plain.filter { !$0.isWhitespace }.count, pars = text.components(separatedBy: "\n").filter { !$0.clean.isEmpty }.count
        VStack(spacing: 9) {
            row("Mots", words.formatted()); row("Signes", marks.formatted()); row("Sans les espaces", solid.formatted()); row("Paragraphes", pars.formatted())
            row("Lecture", words < 230 ? "moins d’une minute" : "\(Int((Double(words) / 230).rounded())) min"); row("À voix haute", words < 150 ? "moins d’une minute" : "\(Int((Double(words) / 150).rounded())) min")
            row("Feuillets", (Double(marks) / 1500).formatted(.number.precision(.fractionLength(1))))
        }
        .font(.label(12.5)).foregroundStyle(Color.ink).padding(16).frame(width: 230)
    }
    private func row(_ a: String, _ b: String) -> some View { HStack { Text(a).foregroundStyle(Color.soft); Spacer(); Text(b).monospacedDigit() } }
}

/// La mise en forme, au-dessus de ce que l'on vient de choisir.
struct GripBar: View {
    let writer: Writer
    @State private var size = CGSize(width: 330, height: 40)
    var body: some View {
        GeometryReader { g in
            if let r = writer.grip, r.maxY > 0, r.minY < g.size.height {
                HStack(spacing: 1) {
                    dot("bold", "Gras  ⌘B") { $0.apply(.wrap("**", "**")) }; dot("italic", "Italique  ⌘I") { $0.apply(.wrap("*", "*")) }; dot("highlighter", "Surligner  ⇧⌘H") { $0.apply(.wrap("==", "==")) }; dot("strikethrough", "Barrer  ⇧⌘X") { $0.apply(.wrap("~~", "~~")) }
                    Button { writer.tie() } label: { face("link") }.help("Lien  ⌘L")
                    rule
                    ForEach(1..<4) { n in Button { writer.pad?.apply(.head(n)) } label: { Text("T\(n)").font(.voice(n == 1 ? 15.5 : n == 2 ? 14 : 12.5, .semibold)).frame(width: 27, height: 30).contentShape(.circle) }.help(["Titre  ⌥⌘1", "Intertitre  ⌥⌘2", "Petit titre  ⌥⌘3"][n - 1]) }
                    dot("list.bullet", "Liste  ⌘U") { $0.apply(.format(.bullet)) }; dot("checklist", "Tâches  ⌘T") { $0.apply(.format(.task)) }; dot("quote.opening", "Citation") { $0.apply(.format(.quote)) }
                    rule
                    Button { writer.bind() } label: { face("point.topleft.down.to.point.bottomright.curvepath") }.help("Relier à une carte")
                    if writer.extract != nil { Button { writer.lift() } label: { face("square.and.arrow.up.on.square") }.help("Détacher dans sa propre note") }
                }
                .buttonStyle(.pill).foregroundStyle(Color.ink).padding(.horizontal, 6).frame(height: 40).background(Color.paper.opacity(0.7), in: .capsule).glassEffect(.regular, in: .capsule)
                .fixedSize().onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                .offset(x: min(max(10, r.midX - size.width / 2), max(10, g.size.width - size.width - 10)), y: r.minY > 58 ? r.minY - 48 : min(r.maxY + 10, g.size.height - 96))
                .transition(.scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
            }
        }
        .animation(.settle, value: writer.grip == nil)
    }
    private var rule: some View { Rectangle().fill(Color.line).frame(width: 1, height: 16).padding(.horizontal, 4) }
    private func face(_ s: String) -> some View { Image(systemName: s).font(.system(size: 12.5, weight: .medium)).frame(width: 29, height: 30).contentShape(.circle) }
    private func dot(_ s: String, _ h: String, _ go: @escaping (NotePad) -> Void) -> some View { Button { if let p = writer.pad { go(p) } } label: { face(s) }.help(h).accessibilityLabel(h) }
}

/// Chercher et remplacer, sans quitter la page des yeux.
struct FindBar: View {
    @Bindable var writer: Writer
    @FocusState private var seek: Bool
    @State private var swapping = false
    var body: some View {
        Group {
            if writer.hunting {
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Color.soft)
                        TextField("Chercher dans la page", text: $writer.needle).textFieldStyle(.plain).focused($seek).frame(width: 190)
                            .onKeyPress(.return) { writer.leap(NSEvent.modifierFlags.contains(.shift) ? -1 : 1); return .handled }.onKeyPress(.escape) { writer.quit(); return .handled }
                        Text(writer.needle.clean.isEmpty ? "" : writer.hits.isEmpty ? "rien" : "\(writer.spot + 1) / \(writer.hits.count)").font(.label(11.5)).foregroundStyle(Color.soft).monospacedDigit().frame(minWidth: 44, alignment: .trailing)
                        Button { writer.leap(-1) } label: { Image(systemName: "chevron.up").frame(width: 24, height: 26) }.help("Précédent  ⇧⌘G"); Button { writer.leap(1) } label: { Image(systemName: "chevron.down").frame(width: 24, height: 26) }.help("Suivant  ⌘G")
                        Button { swapping.toggle() } label: { Image(systemName: "arrow.left.arrow.right").foregroundStyle(swapping ? Color.flame : Color.ink).frame(width: 26, height: 26) }.help("Remplacer")
                        Button { writer.quit() } label: { Image(systemName: "xmark").frame(width: 24, height: 26) }.help("Fermer  esc")
                    }
                    if swapping {
                        HStack(spacing: 8) {
                            Image(systemName: "pencil").foregroundStyle(Color.soft)
                            TextField("Remplacer par", text: $writer.swap).textFieldStyle(.plain).frame(width: 190).onKeyPress(.return) { writer.replace(all: false); return .handled }
                            Spacer(minLength: 0)
                            Button { writer.replace(all: false) } label: { Text("Remplacer").padding(.horizontal, 9).frame(height: 26) }; Button { writer.replace(all: true) } label: { Text("Tout").padding(.horizontal, 9).frame(height: 26) }
                        }
                        .disabled(writer.hits.isEmpty && writer.swap.isEmpty)
                    }
                }
                .buttonStyle(.pill).font(.label(13)).foregroundStyle(Color.ink).padding(.horizontal, 14).padding(.vertical, 7).background(Color.paper.opacity(0.75), in: .rect(cornerRadius: 20, style: .continuous)).glassEffect(.regular, in: .rect(cornerRadius: 20, style: .continuous)).fixedSize()
                .onAppear { Writer.current = writer; DispatchQueue.main.async { seek = true } }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity).animation(.settle, value: writer.hunting).animation(.settle, value: swapping)
    }
}
