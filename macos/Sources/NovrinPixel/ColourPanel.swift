import AppKit
import NovrinUI
import PixelCore
import SwiftUI

/// Colours, or tiles when the sprite has them.
struct SidePanel: View {
    let desk: Desk, actions: Actions
    @State private var showsTiles = false
    var body: some View {
        let has = desk.sprite.tiles != nil
        VStack(alignment: .leading, spacing: 8) {
            if has { Choices(title: "Panel", all: [("Colours", false), ("Tiles", true)], chosen: showsTiles, fills: true, isSmall: true) { showsTiles = $0 } }
            if has, showsTiles { TilePanel(desk: desk, actions: actions) } else { ColourPanel(desk: desk, actions: actions) }
        }
        .padding(9).modifier(Beside())
        .onChange(of: desk.sprite.current.isTiles && has) { _, on in showsTiles = on }.onAppear { showsTiles = has && desk.sprite.current.isTiles }
    }
}
struct Well: View {
    let colour: Colour?, side: Double
    var body: some View { ZStack { Checker(); if let colour { Color(colour) } else { Path { p in p.move(to: CGPoint(x: side, y: 0)); p.addLine(to: CGPoint(x: 0, y: side)) }.stroke(.red, lineWidth: 2) } }.frame(width: side, height: side).clipShape(.rect(cornerRadius: 6)).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.white, lineWidth: 1.5)) }
}
private struct PaletteFrame: NSViewRepresentable {
    let desk: Desk, mark: [Int]
    func makeNSView(context: Context) -> PaletteView { PaletteView(desk) }
    func updateNSView(_ v: PaletteView, context: Context) { v.needsDisplay = true }
}
private struct ColourPanel: View {
    let desk: Desk, actions: Actions
    var body: some View {
        let s = desk.sprite, list = s.colours.list, n = list.count, wide = 218.0
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Button { desk.swapColours() } label: {
                    ZStack(alignment: .topLeading) { Well(colour: desk.second == 0 ? nil : s.colours[desk.second], side: 22).offset(x: 17, y: 12); Well(colour: desk.first == 0 ? nil : s.colours[desk.first], side: 26) }.frame(width: 40, height: 35, alignment: .topLeading).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Change the two colours over (X). The right button draws with the second one").accessibilityLabel("First colour \(desk.first == 0 ? "clear" : s.colours[desk.first].hex), second colour \(desk.second == 0 ? "clear" : s.colours[desk.second].hex). Change over")
                VStack(alignment: .leading, spacing: 1) { Text(s.colours.name.isEmpty ? "Palette" : s.colours.name).font(.system(size: 13, weight: .semibold)).lineLimit(1); Text("\(n) colour\(n == 1 ? "" : "s")").font(.system(size: 11)).foregroundStyle(Tone.secondary) }
                Spacer(minLength: 0)
                Sign(symbol: "circle.slash", help: "Draw clear", isOn: desk.first == 0, size: 13, width: 26, height: 26) { desk.first = 0 }
                PaletteMenu(desk: desk, actions: actions)
            }
            PaletteFrame(desk: desk, mark: [desk.editor.version, Int(desk.first), Int(desk.second), desk.row?.lowerBound ?? -1, desk.row?.upperBound ?? -1]).frame(width: wide, height: PaletteView.height(n, wide))
                .help("Click: first colour. Right button: second. ⇧: a row for shading and gradients. Pull to sort")
            HStack(spacing: 2) {
                Sign(symbol: "plus", help: "Add a colour like this one", size: 12, width: 26, height: 24) { desk.addColour() }.disabled(n >= Limits.colours)
                Sign(symbol: "minus", help: "Take this colour out", size: 12, width: 26, height: 24) { desk.removeColour() }.disabled(n < 2 || desk.first == 0)
                Sign(symbol: "slider.horizontal.below.rectangle", help: "Steps between the first and the second colour", size: 12, width: 28, height: 24) { desk.sheet = .steps }.disabled(desk.first == 0 || desk.second == 0 || desk.first == desk.second || n >= Limits.colours)
                Spacer(minLength: 0)
                if let r = desk.row { Text("Row of \(r.count)").font(.system(size: 11.5)).foregroundStyle(Tone.secondary); Sign(symbol: "xmark", help: "Let the row go", size: 10, width: 22, height: 22) { desk.row = nil } }
            }
            if desk.first > 0 { Mixer(desk: desk, number: desk.first).id(desk.first) } else { Words("Clear: the pencil works like the rubber.") }
        }
    }
}
/// The colour itself. A change goes into every dot that has it.
private struct Mixer: View {
    let desk: Desk, number: UInt16
    @State private var hue = 0.0
    @State private var text = ""
    @FocusState private var isTyping: Bool
    var body: some View {
        let c = desk.sprite.colours[number], h = c.hsb, now = h.s > 0.004 && h.b > 0.004 ? h.h : hue
        VStack(spacing: 5) {
            Slide(title: "Hue", value: now, words: "\(Int((now * 360).rounded()))°", colours: (0...12).map { Colour(h: Double($0) / 12, s: 1, b: 1) }) { hue = $0; put(Colour(h: $0, s: h.s, b: h.b, a: c.a)) }
            Slide(title: "Strength of colour", short: "Colour", value: h.s, words: "\(Int((h.s * 100).rounded())) %", colours: [Colour(h: now, s: 0, b: max(h.b, 0.3)), Colour(h: now, s: 1, b: max(h.b, 0.3))]) { hue = now; put(Colour(h: now, s: $0, b: h.b, a: c.a)) }
            Slide(title: "Light", value: h.b, words: "\(Int((h.b * 100).rounded())) %", colours: [.black, Colour(h: now, s: h.s, b: 1)]) { hue = now; put(Colour(h: now, s: h.s, b: $0, a: c.a)) }
            HStack(spacing: 6) {
                TextField("Colour number", text: $text).textFieldStyle(.plain).font(.system(size: 12, design: .monospaced)).focused($isTyping).padding(.horizontal, 7).frame(width: 84, height: 25)
                    .background(.white.opacity(0.13), in: .rect(cornerRadius: 7)).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(isTyping && Colour(text: text) == nil ? .red : .white.opacity(isTyping ? 0.5 : 0.14)))
                    .onSubmit { take(); desk.canvas()?.focus() }.onChange(of: isTyping) { if !isTyping { take() } }.accessibilityLabel("Colour as six or eight digits")
                Bar(title: "Opacity", value: Double(c.a) / 255, range: 1.0 / 255...1, unit: " %", factor: 100) { put(Colour(c.r, c.g, c.b, UInt8(max(1, ($0 * 255).rounded())))) }.help("Below 100 % the colour is half clear")
            }
        }
        .onAppear { hue = h.h; text = c.hex }.onChange(of: c) { if !isTyping { text = c.hex }; if h.s > 0.004, h.b > 0.004 { hue = h.h } }
    }
    private func take() { let c = desk.sprite.colours[number]; if let n = Colour(text: text), n.a > 0 { if n != c { put(n) } } else { text = c.hex } }
    private func put(_ c: Colour) { desk.set(colour: number, c) }
}
private struct Slide: View {
    let title: String
    var short: String?
    let value: Double, words: String, colours: [Colour]
    let set: (Double) -> Void
    var body: some View {
        HStack(spacing: 6) {
            Text(short ?? title).font(.system(size: 11.5, weight: .medium)).frame(width: 40, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 5).fill(LinearGradient(colors: colours.map { Color($0) }, startPoint: .leading, endPoint: .trailing)).overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(0.25))).padding(.vertical, 3)
                    RoundedRectangle(cornerRadius: 3).fill(.white).frame(width: 6).overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.black.opacity(0.5))).offset(x: (g.size.width - 6) * min(max(value, 0), 1))
                }
                .contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0).onChanged { set(min(max(($0.location.x - 3) / max(g.size.width - 6, 1), 0), 1)) })
            }
            .frame(height: 20)
            Text(words).font(.system(size: 11.5)).monospacedDigit().foregroundStyle(Tone.secondary).frame(width: 38, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue(words).accessibilityAdjustableAction { set(min(max(value + ($0 == .increment ? 0.05 : -0.05), 0), 1)) }
    }
}
extension Desk {
    func set(colour n: UInt16, _ c: Colour) { guard n > 0, c.a > 0, sprite.colours[n] != c else { return }; change("Change Colour", key: "colour \(n)") { $0.colours.list[Int(n) - 1] = c } }
    func addColour() {
        let c = first == 0 ? Colour.white : sprite.colours[first]
        if change("Add Colour", { $0.colours.list.append(c) }) { first = UInt16(sprite.colours.list.count) }
    }
    func removeColour() {
        let n = Int(first)
        guard n > 0, sprite.colours.list.count > 1 else { return }
        count({ $0.uses()[n] }) { [self] k in
            if k > 0, !agree("Take a colour out that is used?", "\(k.formatted()) dot\(k == 1 ? " has" : "s have") this colour and will get the closest of the others. Undo brings it back.", "Take It Out") { return }
            work("Remove Colour", "Working…", done: hand(without: [n])) { try $0.removeColours(n - 1...n - 1, $1) }
        }
    }
    /// The colours in the hand and the row stay the same colours when others before them are taken out. `gone` counts from 1.
    private func hand(without gone: [Int]) -> (Bool) -> Void {
        let old = sprite.colours, out = Set(gone.map(UInt16.init)), a = first, b = second, r = row
        func to(_ v: UInt16) -> UInt16 {
            guard v > 0 else { return 0 }
            let n = out.contains(v) ? old.closest(old[v], without: out) : v
            return n - UInt16(out.count { $0 < n })
        }
        return { [weak self] ok in
            guard ok, let self else { return }
            first = to(a); second = to(b)
            row = r.flatMap { r in r.contains { out.contains(UInt16($0 + 1)) } ? nil : Int(to(UInt16(r.lowerBound + 1))) - 1...Int(to(UInt16(r.upperBound + 1))) - 1 }
        }
    }
    func steps(_ n: Int) {
        // A piece in the hand may bring new colours
        guard mayWork() else { return }
        leaveMoving()
        let a = sprite.colours[first], b = sprite.colours[second], i = Int(first)
        let between = Colours.steps(a, b, n + 2).dropFirst().dropLast(), count = sprite.colours.list.count
        guard count + n <= Limits.colours else { return say("There is room for \(Limits.colours - count) more colours.") }
        // Added at the end, then sorted in behind the first; the dots keep their colours
        var o = Array(0..<count)
        o.insert(contentsOf: count..<count + n, at: i)
        let to = second > first ? second + UInt16(n) : second
        work("Steps Between", "Working…", done: { [self] in if $0 { second = to } }) { [o] in $0.colours.list += between; try $0.orderColours(o, $1) }
    }
    enum Sorting: String, CaseIterable { case light = "From Dark to Light", hue = "By Hue", use = "By Use" }
    func sort(_ w: Sorting) { if w == .use { count({ $0.uses() }) { [self] in sort(w, $0) } } else if mayWork() { leaveMoving(); sort(w, []) } }
    private func sort(_ w: Sorting, _ u: [Int]) {
        let c = sprite.colours.list, key: (Int) -> Double = { i in
            let h = c[i].hsb, l = Double(c[i].lab.x)
            return switch w { case .light: l; case .hue: h.s < 0.08 ? l : 10 + (h.h * 12).rounded() * 10 + l; case .use: -Double(u[i + 1]) }
        }
        let k = c.indices.map(key), o = c.indices.sorted { (k[$0], $0) < (k[$1], $1) }
        let a = first == 0 ? 0 : o.firstIndex(of: Int(first) - 1)! + 1, b = second == 0 ? 0 : o.firstIndex(of: Int(second) - 1)! + 1
        work("Sort Colours", "Sorting…", done: { [self] in if $0 { first = UInt16(a); second = UInt16(b); row = nil } }) { try $0.orderColours(o, $1) }
    }
    func removeUnused() {
        count({ $0.uses() }) { [self] u in
            let n = sprite.colours.list.count, free = (1...n).filter { u[$0] == 0 }
            guard !free.isEmpty else { return say("Every colour is used.") }
            let gone = free.count == n ? Array(free.dropFirst()) : free
            guard !gone.isEmpty else { return }
            work("Remove Unused Colours", "Working…", done: { [self, hand = hand(without: gone)] in hand($0); if $0 { say("\(gone.count) colour\(gone.count == 1 ? "" : "s") taken out.") } }) { s, stop in for i in gone.reversed() { try s.removeColours(i - 1...i - 1, stop) } }
        }
    }
}
private struct PaletteMenu: View {
    let desk: Desk, actions: Actions
    var body: some View {
        Menu {
            Menu("Ready Palettes") { ForEach(Colours.ready, id: \.name) { p in Button("\(p.name)") { desk.sheet = .palette(p) } } }
            if !desk.drawer.content.palettes.isEmpty { Menu("My Palettes") { ForEach(desk.drawer.content.palettes) { p in Button("\(p.colours.name)") { desk.sheet = .palette(p.colours) } }; Divider(); Menu("Delete") { ForEach(desk.drawer.content.palettes) { p in Button("\(p.colours.name)") { desk.delete(palette: p) } } } } }
            Button("Keep This Palette…") { desk.sheet = .keep }
            Divider()
            Button("Open a Palette File…") { actions.run(.openPalette) }
            Button("Save as a Palette File…") { actions.run(.savePalette) }
            Divider()
            ForEach(Desk.Sorting.allCases, id: \.self) { w in Button("Sort " + w.rawValue) { desk.sort(w) } }
            Button("Take Out Unused Colours") { desk.removeUnused() }
            Button("Fewer Colours…") { desk.sheet = .fewer }
        } label: { Image(systemName: "ellipsis.circle").font(.system(size: 15, weight: .medium)).frame(width: 28, height: 26).contentShape(Rectangle()) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).help("Palettes").accessibilityLabel("Palettes")
    }
}
extension Desk { func delete(palette p: Kept) { if agree("Delete the palette “\(p.colours.name)”?", "Sprites that use it keep their colours. This cannot be undone.", "Delete", harms: true) { drawer.content.palettes.removeAll { $0.id == p.id } } } }

// MARK: Tiles

private struct TilesFrame: NSViewRepresentable {
    let desk: Desk, mark: [Int]
    func makeNSView(context: Context) -> TilesView { TilesView(desk) }
    func updateNSView(_ v: TilesView, context: Context) { v.needsDisplay = true }
}
private struct TilePanel: View {
    let desk: Desk, actions: Actions
    var body: some View {
        let s = desk.sprite
        if let t = s.tiles {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 2) {
                    VStack(alignment: .leading, spacing: 1) { Text(t.tiles.isEmpty ? "No tiles yet" : "Tile \(desk.tile) of \(t.tiles.count)").font(.system(size: 13, weight: .semibold)); Text("\(t.width) × \(t.height) dots").font(.system(size: 11)).foregroundStyle(Tone.secondary) }
                    Spacer(minLength: 0)
                    Sign(symbol: "plus", help: "New empty tile", size: 12, width: 26, height: 24) { if desk.change("New Tile", { try $0.addTile() }) { desk.take(tile: desk.sprite.tiles!.tiles.count) } }
                    Sign(symbol: "minus", help: "Take this tile out", size: 12, width: 26, height: 24) { desk.removeTile() }.disabled(t.tiles.isEmpty)
                }
                if t.tiles.isEmpty { Words("Choose “Draw on Tiles” above the canvas and draw: each empty place becomes a tile.") }
                ScrollView(.vertical) { TilesFrame(desk: desk, mark: [desk.editor.version, desk.tile]).frame(width: 210, height: max(40, TilesView.height(t, 210))) }.frame(minHeight: 60, maxHeight: 250).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 2) {
                    Text("Place it").font(.system(size: 12)).foregroundStyle(Tone.secondary)
                    Sign(symbol: "arrow.left.and.right", help: "Mirrored left and right", isOn: desk.lies.across, size: 12, width: 28, height: 24) { desk.lies.across.toggle() }
                    Sign(symbol: "arrow.up.and.down", help: "Mirrored top and bottom", isOn: desk.lies.down, size: 12, width: 28, height: 24) { desk.lies.down.toggle() }
                    Sign(symbol: "rotate.right", help: "Turned to the right", size: 12, width: 28, height: 24) { desk.lies = desk.lies.then(.right) }.disabled(!t.isSquare)
                    Spacer(minLength: 0)
                    if desk.lies != .plain { Button("Plain") { desk.lies = .plain }.buttonStyle(.plain).font(.system(size: 12, weight: .medium)) }
                }
                if !s.current.isTiles { Words("This layer has dots. Choose a tile layer to place tiles.") }
            }
        }
    }
}
extension Desk {
    func removeTile() {
        let n = tile, k = sprite.uses(tile: n)
        if k > 0, !agree("Take a tile out that is used?", "It stands in \(k) place\(k == 1 ? "" : "s"), which become\(k == 1 ? "s" : "") empty. Undo brings it back.", "Take It Out") { return }
        change("Remove Tile") { try $0.removeTile(n) }
    }
}
