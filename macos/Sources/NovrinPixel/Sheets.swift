import NovrinUI
import PixelCore
import SwiftUI

/// A picture that is about to be brought in. Only the locked helper has looked at it.
struct Incoming: Identifiable, Sendable {
    let id = UUID()
    let name: String, data: Data, look: Look, view: [UInt32]
}
/// What goes out, and how.
struct Out: Sendable, Equatable {
    enum Kind: String, CaseIterable, Sendable { case png = "PNG", gif = "GIF", apng = "APNG", sheet = "Sheet", frames = "Frames", icon = "App Icon" }
    var kind = Kind.png, scale = 1, part: Int?, loops = true, sheet = Export.Sheets(), hasText = true
}
enum SheetKind: Identifiable {
    case new, size, export, time, part(Int?), layer, steps, palette(Colours), keep, fewer, tiles(cuts: Bool), paletteFile, bring(Incoming)
    var id: String { switch self { case .bring(let i): "bring \(i.id)"; case .palette(let c): "palette \(c.name)"; case .part(let p): "part \(p ?? -1)"; case .tiles(let c): "tiles \(c)"; default: "\(self)" } }
}
struct SheetView: View {
    let kind: SheetKind, desk: Desk, actions: Actions
    var body: some View {
        switch kind {
        case .new: NewSheet(desk: desk)
        case .size: SizeSheet(desk: desk)
        case .export: ExportSheet(desk: desk, actions: actions)
        case .time: TimeSheet(desk: desk)
        case .part(let id): PartSheet(desk: desk, part: id)
        case .layer: NameSheet(title: "Name of the layer", hint: "Layer", text: desk.sprite.current.name, yes: "Rename") { t in let l = desk.sprite.layer; desk.change("Rename Layer") { $0.change(layer: l) { $0.name = t } } }
        case .steps: StepsSheet(desk: desk)
        case .palette(let c): PaletteSheet(desk: desk, colours: c)
        case .keep: NameSheet(title: "Keep this palette", hint: "Name", text: desk.sprite.colours.name, yes: "Keep") { t in desk.say(desk.drawer.keep(Colours(t, desk.sprite.colours.list)) ? "“\(t)” is in your palettes now." : "There is no room for more palettes.") }
        case .fewer: FewerSheet(desk: desk)
        case .tiles(let cuts): TilesSheet(desk: desk, cuts: cuts)
        case .paletteFile: PaletteFileSheet(desk: desk, actions: actions)
        case .bring(let i): BringSheet(desk: desk, actions: actions, picture: i)
        }
    }
}
/// The title above, the two buttons below.
private struct Page<Content: View>: View {
    let title: String, yes: String, width: Double, height: Double?
    var isPossible = true
    let act: () -> Void
    let content: Content
    @Environment(\.dismiss) private var dismiss
    init(_ t: String, _ y: String, width: Double = 420, height: Double? = nil, isPossible: Bool = true, act: @escaping () -> Void, @ViewBuilder content: () -> Content) { title = t; yes = y; self.width = width; self.height = height; self.isPossible = isPossible; self.act = act; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(title).font(.system(size: 22, weight: .light)).accessibilityAddTraits(.isHeader)
            // Of one height, whatever is chosen: the buttons stay under the mouse
            VStack(alignment: .leading, spacing: 15) { content }.frame(minHeight: height.map { CGFloat($0) }, alignment: .top)
            HStack { Button("Cancel") { dismiss() }.buttonStyle(.chip).keyboardShortcut(.cancelAction); Spacer(); Button(yes) { dismiss(); act() }.buttonStyle(.chip).keyboardShortcut(.defaultAction).disabled(!isPossible) }.padding(.top, 3)
        }
        .frame(width: width)
    }
}
private struct NameSheet: View {
    let title: String, hint: String
    @State var text: String
    let yes: String, act: (String) -> Void
    private var clean: String { text.trimmingCharacters(in: .whitespaces) }
    var body: some View { Page(title, yes, width: 340, isPossible: !clean.isEmpty) { act(clean) } content: { Entry(title: title, hint: hint, text: text) { text = $0 } } }
}
private struct Whole: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var unit: String?, width = 62.0
    var body: some View { NumberField(title, value: Binding { Double(value) } set: { value = Int($0.rounded()) }, in: Double(range.lowerBound)...Double(range.upperBound), unit: unit, width: width) }
}
private struct Swatches: View {
    let colours: [Colour]
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: colours.count > 64 ? 32 : 16), spacing: 2) { ForEach(Array(colours.enumerated()), id: \.offset) { e in ZStack { if e.element.a < 255 { Checker() }; Color(e.element) }.frame(height: colours.count > 64 ? 11 : 20) } }.accessibilityElement(children: .ignore).accessibilityLabel("\(colours.count) colours")
    }
}

struct NewSheet: View {
    let desk: Desk
    @State private var width = 32
    @State private var height = 32
    @State private var ready = 0
    private var palettes: [Colours] { Colours.ready + desk.drawer.content.palettes.map(\.colours) }
    var body: some View {
        Page("New sprite", "Start Drawing", width: 480) { let s = Sprite(width, height, palettes[ready]); Task { await desk.new(s) } } content: {
            HStack(spacing: 6) { ForEach([8, 16, 24, 32, 48, 64, 128, 256], id: \.self) { n in
                let on = width == n && height == n
                Button { width = n; height = n } label: { Text("\(n)").font(.system(size: 13, weight: on ? .semibold : .medium)).monospacedDigit().frame(maxWidth: .infinity).frame(height: 34).background(.white.opacity(on ? 0.3 : 0.1), in: .rect(cornerRadius: 9)).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("\(n) by \(n) dots").accessibilityAddTraits(on ? .isSelected : [])
            } }
            HStack(spacing: 12) { Whole(title: "Width", value: $width, range: 1...Limits.side, unit: "wide"); Whole(title: "Height", value: $height, range: 1...Limits.side, unit: "high"); Text("dots, up to \(Limits.side)").font(.system(size: 12)).foregroundStyle(Tone.secondary) }
            HStack { Heading("Palette"); Spacer(); Pick("Palette", ready, palettes.enumerated().map { ("\($1.name)  ·  \($1.list.count)", $0) }) { ready = $0 }.frame(width: 220) }
            Swatches(colours: palettes[min(ready, palettes.count - 1)].list)
        }
    }
}
private struct SizeSheet: View {
    let desk: Desk
    enum How { case canvas, larger, smaller }
    @State private var how = How.canvas
    @State private var width = 1
    @State private var height = 1
    @State private var x = 1
    @State private var y = 1
    @State private var factor = 2
    @State private var isEven = true
    /// What is drawn, once it is known.
    @State private var drawn: Box?
    var body: some View {
        let s = desk.sprite, b = box(s)
        Page("Size of the canvas", how == .canvas ? "Change" : how == .larger ? "Enlarge" : "Make Smaller", width: 430, height: 150, isPossible: how == .canvas ? (width != s.width || height != s.height) && (drawn != nil || width >= s.width && height >= s.height) : how == .larger ? max(s.width, s.height) * factor <= Limits.side : s.width % factor == 0 && s.height % factor == 0) { act(b) } content: {
            Choices(title: "How", all: [("Add or cut off", How.canvas), ("Enlarge", .larger), ("Make smaller", .smaller)], chosen: how, fills: true) { how = $0 }
            if how == .canvas {
                HStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 9) { Whole(title: "Width", value: $width, range: 1...Limits.side, unit: "wide"); Whole(title: "Height", value: $height, range: 1...Limits.side, unit: "high") }
                    Grid(horizontalSpacing: 3, verticalSpacing: 3) { ForEach(0..<3, id: \.self) { r in GridRow { ForEach(0..<3, id: \.self) { c in
                        let on = c == x && r == y
                        Button { x = c; y = r } label: { RoundedRectangle(cornerRadius: 4).fill(.white.opacity(on ? 0.8 : 0.14)).frame(width: 22, height: 22) }.buttonStyle(.plain).accessibilityLabel("Keep the picture \(["top", "middle", "bottom"][r]) \(["left", "centre", "right"][c])").accessibilityAddTraits(on ? .isSelected : [])
                    } } } }
                    Words("The picture stays here, and room is added or cut off around it.")
                }
                if cuts(s, b) { Words(drawn == nil ? "Looking at all frames…" : "⚠︎ Some of what is drawn lies outside the new canvas and will be cut off. Undo brings it back.") }
            } else {
                HStack(spacing: 12) { Pick("Factor", factor, [2, 3, 4, 5, 6, 8, 10, 16].map { ("\($0) times", $0) }) { factor = $0 }.frame(width: 110); Text(verbatim: "\(s.width) × \(s.height)  →  " + (how == .larger ? "\(s.width * factor) × \(s.height * factor)" : s.width % factor == 0 && s.height % factor == 0 ? "\(s.width / factor) × \(s.height / factor)" : "not possible")).font(.system(size: 13)).monospacedDigit() }
                Words(how == .larger ? "Every dot becomes a block of \(factor) × \(factor) dots. Nothing is blurred." : isEven ? "Every block of \(factor) × \(factor) dots has one colour: nothing gets lost." : "One dot of each block of \(factor) × \(factor) stays. Finer dots get lost; Undo brings them back.")
            }
        }
        .onAppear { width = s.width; height = s.height }
        .task { if let b = try? await apart({ s.drawn }) { drawn = b } }
        .task(id: "\(how) \(factor)") { guard how == .smaller else { return }; let k = factor; if let e = try? await apart({ s.isEven(k) }), !Task.isCancelled { isEven = e } }
    }
    private func box(_ s: Sprite) -> Box { let x0 = (s.width - width) * x / 2, y0 = (s.height - height) * y / 2; return Box(x0, y0, x0 + width, y0 + height) }
    private func cuts(_ s: Sprite, _ b: Box) -> Bool { guard width < s.width || height < s.height else { return false }; guard let d = drawn else { return true }; return !d.isEmpty && (d.x0 < b.x0 || d.y0 < b.y0 || d.x1 > b.x1 || d.y1 > b.y1) }
    private func act(_ b: Box) { let k = factor; switch how {
    case .canvas: desk.work("Change the Canvas", "Working…") { try $0.cut(to: b, $1) }
    case .larger: desk.work("Enlarge", "Enlarging…") { try $0.grow(k, $1) }
    case .smaller: desk.work("Make Smaller", "Working…") { try $0.shrink(k, $1) }
    } }
}
private struct TimeSheet: View {
    let desk: Desk
    @State private var ms = 100
    var body: some View {
        let r = desk.frames, s = desk.sprite
        Page(r.count == 1 ? "Length of frame \(r.lowerBound + 1)" : "Length of frames \(r.lowerBound + 1) to \(r.upperBound + 1)", "Set", width: 380) { let m = ms; desk.change("Length of the Frames") { $0.setTime(m, r) } } content: {
            HStack(spacing: 12) { Whole(title: "Milliseconds", value: $ms, range: Limits.times, unit: "ms"); Text("\((1000 / Double(ms)).formatted(.number.precision(.fractionLength(0...1)))) frames in a second").font(.system(size: 12)).foregroundStyle(Tone.secondary) }
            HStack(spacing: 6) { ForEach([50, 80, 100, 150, 200, 500], id: \.self) { m in Button("\(m)") { ms = m }.buttonStyle(.chip) } }
            if r.count == 1, s.times.count > 1 { Words("To set several at once, pull over their numbers in the table first, or use ⇧.") }
        }
        .onAppear { ms = s.times[r.lowerBound] }
    }
}
private struct PartSheet: View {
    let desk: Desk, part: Int?
    @State private var name = ""
    @State private var from = 1
    @State private var to = 1
    @State private var way = Part.Way.forward
    var body: some View {
        let n = desk.sprite.times.count
        Page(part == nil ? "New part" : "Part", part == nil ? "Add" : "Change", width: 400, isPossible: !clean.isEmpty && from <= to) {
            let c = clean, r = from - 1...to - 1, w = way
            if let part { desk.change("Change Part") { $0.change(part: part) { $0.name = c; $0.from = r.lowerBound; $0.to = r.upperBound; $0.way = w } } } else { desk.change("New Part") { try $0.addPart(c, r, w) } }
        } content: {
            Entry(title: "Name", hint: "walk", text: name) { name = $0 }
            HStack(spacing: 10) { Text("Frames").font(.system(size: 13)); Whole(title: "From frame", value: $from, range: 1...n); Text("to").font(.system(size: 13)); Whole(title: "To frame", value: $to, range: 1...n) }
            Choices(title: "Plays", all: [("Forward", Part.Way.forward), ("Backward", .backward), ("Both ways", .both)], chosen: way, fills: true) { way = $0 }
        }
        .onAppear {
            if let p = desk.sprite.parts.first(where: { $0.id == part }) { name = p.name; from = p.from + 1; to = p.to + 1; way = p.way } else { from = desk.frames.lowerBound + 1; to = desk.frames.upperBound + 1; if from == to { from = 1; to = n } }
        }
    }
    private var clean: String { name.trimmingCharacters(in: .whitespaces) }
}
private struct StepsSheet: View {
    let desk: Desk
    @State private var n = 3
    var body: some View {
        let s = desk.sprite, room = max(1, min(32, Limits.colours - s.colours.list.count)), k = min(n, room)
        Page("Steps between two colours", "Add \(k)", width: 380) { desk.steps(k) } content: {
            Bar(title: "New colours", value: Double(k), range: 1...Double(max(2, room))) { n = Int($0) }
            Swatches(colours: Colours.steps(s.colours[desk.first], s.colours[desk.second], k + 2))
            Words("They are put into the palette behind the first colour.")
        }
    }
}
private struct PaletteSheet: View {
    let desk: Desk, colours: Colours
    @State private var how = Sprite.Swap.closest
    var body: some View {
        let n = desk.sprite.colours.list.count, less = max(0, n - colours.list.count)
        Page(colours.name.isEmpty ? "Palette" : colours.name, "Use It", width: 460) {
            let c = colours, h = how
            desk.work("Change the Palette", "Working…") { try $0.take(c, h, $1) }
        } content: {
            Swatches(colours: colours.list)
            Choices(title: "How", all: [("Closest colours", Sprite.Swap.closest), ("Same places", .numbers)], chosen: how, fills: true) { how = $0 }
            Words(how == .closest ? "Every dot gets the colour of the new palette that comes closest to its own. Dots of different colours may become the same." : "Colour 1 takes the place of colour 1, and so on. Good for other versions of the same sprite." + (less > 0 ? " This palette is shorter: it works only when the last \(less) of the present colours \(less == 1 ? "is" : "are") not used." : ""))
        }
    }
}
private struct FewerSheet: View {
    let desk: Desk
    @State private var n = 16
    var body: some View {
        let has = desk.sprite.colours.list.count
        Page("Fewer colours", "Reduce", width: 380, isPossible: n < has) { let k = n; desk.work("Fewer Colours", "Working…") { try $0.fewer(k, $1) } } content: {
            Bar(title: "At most", value: Double(min(n, has)), range: 1...Double(max(2, has)), unit: " colours") { n = Int($0) }
            Words("Now \(has). The new palette is made of what is drawn, and every dot gets the closest colour.")
        }
        .onAppear { n = max(1, min(16, has - 1)) }
    }
}
private struct TilesSheet: View {
    let desk: Desk, cuts: Bool
    @State private var width = 16
    @State private var height = 16
    @State private var turns = true
    var body: some View {
        let s = desk.sprite
        Page(cuts ? "Cut the layer into tiles" : "New tile layer", cuts ? "Cut" : "Start", width: 420) {
            let w = width, h = height
            if cuts { desk.cut(w, h, turns: turns) } else { desk.change("New Tile Layer") { $0.startTiles(w, h); try $0.addLayer(isTiles: true) } }
        } content: {
            HStack(spacing: 6) { ForEach([8, 16, 24, 32], id: \.self) { n in Button("\(n) × \(n)") { width = n; height = n }.buttonStyle(.chip) } }
            HStack(spacing: 12) { Whole(title: "Width of a tile", value: $width, range: Limits.tile, unit: "wide"); Whole(title: "Height of a tile", value: $height, range: Limits.tile, unit: "high"); Text("dots").font(.system(size: 12)).foregroundStyle(Tone.secondary) }
            if cuts { Tick(title: "Find mirrored and turned tiles too", isOn: turns) { turns = $0 } }
            Words(cuts ? "Places that look the same share one tile. Changing that tile then changes all of them." : "All tile layers of a sprite share one set of tiles. Changing a tile changes it everywhere.")
            if s.width % width != 0 || s.height % height != 0 { Words("The canvas (\(s.width) × \(s.height)) is not a multiple of this size; the tiles at the right and bottom edges are only partly seen.") }
        }
    }
}
private struct PaletteFileSheet: View {
    let desk: Desk, actions: Actions
    @State private var kind = PaletteFile.gpl
    var body: some View {
        Page("Save the palette", "Save…", width: 400) { actions.palette(kind) } content: {
            Choices(title: "Kind", all: PaletteFile.allCases.map { ("." + $0.rawValue, $0) }, chosen: kind, fills: true) { kind = $0 }
            Words(kind.title + ". Many programs for pixel art can read it.")
            if desk.sprite.colours.list.contains(where: { $0.a < 255 }) { Words("⚠︎ These files have no half-clear colours: they are written as full ones.") }
        }
    }
}

// MARK: Bringing in

private struct BringSheet: View {
    let desk: Desk, actions: Actions, picture: Incoming
    enum Into: Hashable { case new, frames, layer, tiles }
    enum Paint: Hashable { case own, new, sprite }
    @State private var into = Into.new
    @State private var cuts = false
    @State private var width = 16
    @State private var height = 16
    @State private var edge = 0
    @State private var gap = 0
    @State private var paint = Paint.own
    @State private var n = 32
    @State private var hasDots = false
    private var image: CGImage? { let l = picture.look; return Screen.picture(picture.view, (l.head.width + l.step - 1) / l.step, (l.head.height + l.step - 1) / l.step) }
    var body: some View {
        let l = picture.look, w = l.head.width, h = l.head.height, c = Cutting(width, height, edge: edge, gap: gap), k = c.count(w, h), many = k.across * k.down, isMany = l.colours > Limits.colours
        let isPossible = cuts || into == .tiles ? many > 0 : w <= Limits.side && h <= Limits.side
        Page("Bring in “\(picture.name)”", "Bring In", width: 520, height: 300, isPossible: isPossible) {
            let r: Reduction? = switch paint { case .own: nil; case .new: Reduction(.new(n), hasDots: hasDots); case .sprite: Reduction(.these(desk.sprite.colours.list), hasDots: hasDots) }
            actions.bring(picture, cuts || into == .tiles ? c : nil, r, into == .new ? nil : into == .frames ? .frames : into == .layer ? .layer : .tiles)
        } content: {
            HStack(alignment: .top, spacing: 14) {
                ZStack { Checker(); if let image { Image(decorative: image, scale: 1).interpolation(max(w, h) < 200 ? .none : .medium).resizable().aspectRatio(contentMode: .fit) } }.frame(width: 150, height: 120).clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: "\(w) × \(h) dots").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    Text(l.isAnimation ? "\(l.times.count) frames" : "One picture").font(.system(size: 12.5))
                    Text(l.colours > 65_535 ? "Very many colours" : "\(l.colours) colour\(l.colours == 1 ? "" : "s")").font(.system(size: 12.5))
                    ForEach(l.head.notes, id: \.self) { Words("⚠︎ " + $0) }
                }
            }
            if desk.page == .work { Choices(title: "Into", all: [("A new sprite", Into.new), ("Frames", .frames), ("A layer", .layer), ("Tiles", .tiles)], chosen: into, fills: true) { into = $0; choose() } }
            if !l.isAnimation, into != .tiles { Tick(title: "It is a sprite sheet: cut it into frames", isOn: cuts) { cuts = $0 } }
            if cuts || into == .tiles {
                HStack(spacing: 10) { Whole(title: "Width of a frame", value: $width, range: 1...Limits.side, unit: "wide", width: 52); Whole(title: "Height of a frame", value: $height, range: 1...Limits.side, unit: "high", width: 52); Whole(title: "Edge around all", value: $edge, range: 0...512, unit: "edge", width: 44); Whole(title: "Gap between frames", value: $gap, range: 0...512, unit: "gap", width: 44) }
                Words(many > 0 ? "\(k.across) × \(k.down) = \(many) " + (into == .tiles ? "tiles" : "frames") + rest(c, k, w, h) : "Not even one fits into the picture.")
            } else if !isPossible { Words("⚠︎ A canvas has at most \(Limits.side) dots on a side. If this is a sprite sheet, cut it into frames.") }
            if isMany || into != .new {
                Choices(title: "Colours", all: (isMany ? [] : [("Its own", Paint.own)]) + [("Fewer", .new)] + (desk.page == .work ? [("This sprite's palette", .sprite)] : []), chosen: paint, fills: true) { paint = $0 }
            } else { Tick(title: "Fewer colours", isOn: paint == .new) { paint = $0 ? .new : .own } }
            if paint == .new { Bar(title: "At most", value: Double(n), range: 2...256, unit: " colours", curve: 2) { n = Int($0) } }
            if paint != .own { Tick(title: "Dots between neighbouring colours", isOn: hasDots) { hasDots = $0 } }
            if l.isAnimation, l.times.contains(where: { !Limits.times.contains($0) }) { Words("⚠︎ A frame lasts from \(Limits.times.lowerBound) to \(Limits.times.upperBound.formatted()) ms here. Shorter and longer ones are changed to that.") }
            if isMany { Words("A sprite has at most 256 colours, so the colours of this picture will change.") }
        }
        .onAppear {
            if isMany { paint = .new; n = 64 }
            if w > Limits.side || h > Limits.side, !l.isAnimation { cuts = true }
            if h < w, w % h == 0 { width = min(h, Limits.side); height = width } else if let t = desk.sprite.tiles, desk.page == .work { width = t.width; height = t.height }
        }
    }
    private func choose() { if into == .tiles, let t = desk.sprite.tiles { width = t.width; height = t.height }; if into == .frames, cuts { width = desk.sprite.width; height = desk.sprite.height } }
    private func rest(_ c: Cutting, _ k: (across: Int, down: Int), _ w: Int, _ h: Int) -> String { let a = w - 2 * edge - k.across * (width + gap) + gap, b = h - 2 * edge - k.down * (height + gap) + gap; return a > 0 || b > 0 ? ". \(a > 0 ? "\(a) dots at the right" : "")\(a > 0 && b > 0 ? " and " : "")\(b > 0 ? "\(b) at the bottom" : "") are left out." : "." }
}

// MARK: Export

private struct ExportSheet: View {
    let desk: Desk, actions: Actions
    @State private var o: Out
    init(desk: Desk, actions: Actions) {
        self.desk = desk; self.actions = actions
        let s = desk.sprite
        var o = Out()
        if s.times.count > 1 { o.kind = .gif }
        o.scale = [16, 12, 10, 8, 6, 5, 4, 3, 2].first { max(s.width, s.height) * $0 <= 512 } ?? 1
        _o = State(initialValue: o)
    }
    @State private var notes: [String] = []
    /// The kind and part for which the notes are.
    @State private var known = ""
    var body: some View {
        let s = desk.sprite, r = Reel(s, part: o.part), size = size(s)
        Page("Export", "Export…", width: 500, height: 236, isPossible: (o.kind != .gif || known == "\(o.part ?? -1)") && size.w <= Limits.outSide && size.h <= Limits.outSide && (o.kind != .icon || !icons(s).isEmpty)) { actions.export(o) } content: {
            Choices(title: "Kind", all: Out.Kind.allCases.map { ($0.rawValue, $0) }, chosen: o.kind, fills: true) { o.kind = $0 }
            Words(words)
            if o.kind != .icon { HStack(spacing: 10) {
                Pick("Size", o.scale, [1, 2, 3, 4, 5, 6, 8, 10, 12, 16, 20, 24, 32].map { ("\($0) times", $0) }) { o.scale = $0 }.frame(width: 106)
                Text(verbatim: "\(size.w) × \(size.h) dots").font(.system(size: 12.5)).monospacedDigit()
                Spacer(minLength: 0)
                if o.kind != .png, !s.parts.isEmpty { Pick("Frames", o.part ?? -1, [("All frames", -1)] + s.parts.map { ("“\($0.name)”", $0.id) }) { o.part = $0 < 0 ? nil : $0 }.frame(width: 150) }
            } }
            if o.kind == .gif || o.kind == .apng { HStack { Tick(title: "Play again and again", isOn: o.loops) { o.loops = $0 }; Spacer(); Text("\(r.frames.count) frames, \((Double(r.times.reduce(0, +)) / 1000).formatted(.number.precision(.fractionLength(0...2)))) s").font(.system(size: 12)).foregroundStyle(Tone.secondary) } }
            if o.kind == .sheet {
                Choices(title: "Layout", all: [("Grid", Export.Layout.grid), ("One row", .row), ("One column", .column)] + (s.parts.isEmpty ? [] : [("A row for each part", .parts)]), chosen: o.sheet.layout, fills: true) { o.sheet.layout = $0 }
                HStack(spacing: 10) {
                    if o.sheet.layout == .grid { Whole(title: "Columns, 0 is automatic", value: $o.sheet.columns, range: 0...s.times.count, unit: "columns", width: 46) }
                    Whole(title: "Edge around all", value: $o.sheet.edge, range: 0...64, unit: "edge", width: 40); Whole(title: "Gap between frames", value: $o.sheet.gap, range: 0...64, unit: "gap", width: 40)
                    Tick(title: "With a JSON file", isOn: o.hasText) { o.hasText = $0 }
                }
            }
            if o.kind == .icon { let i = icons(s); Words(i.isEmpty ? "⚠︎ This canvas fits none of the sizes. A square of 16, 32, 64, 128, 256, 512 or 1,024 dots fits best." : "Sizes: " + i.map { $0.1 }.joined(separator: ", ") + ".") }
            if o.kind == .gif, known != "\(o.part ?? -1)" { Words("Looking at all frames…") }
            ForEach(notes, id: \.self) { Words("⚠︎ " + $0) }
            if size.w > Limits.outSide || size.h > Limits.outSide { Words("⚠︎ At most \(Limits.outSide.formatted()) dots on a side are possible.") }
        }
        .task(id: "\(o.kind) \(o.part ?? -1)") {
            notes = []; known = ""
            guard o.kind == .gif else { return }
            let f = Flag(), part = "\(o.part ?? -1)"
            await withTaskCancellationHandler { let n = (try? await apart({ try Export.gifNotes(s, r, stop: f) })) ?? ["It could not be found out what GIF changes here."]; if !Task.isCancelled { notes = n; known = part } } onCancel: { f.set() }
        }
    }
    private func icons(_ s: Sprite) -> [(Int, String)] { Export.icons.compactMap { n in switch Export.fit(s.width, s.height, n) { case .none: nil; case .exact: (n, "\(n)"); case .rim: (n, "\(n) with a clear rim"); case .average: (n, "\(n) made smaller, softly") } } }
    private func size(_ s: Sprite) -> (w: Int, h: Int) {
        if o.kind == .icon { return (1, 1) }
        if o.kind == .sheet { var q = o.sheet; q.scale = 1; guard let p = try? Export.plan(s, q, part: o.part) else { return (Limits.outSide + 1, 1) }; return (p.width * o.scale, p.height * o.scale) }
        return (s.width * o.scale, s.height * o.scale)
    }
    private var words: String { switch o.kind {
    case .png: "The frame that is seen now, exact, with clear parts."
    case .gif: "An animation that plays everywhere. At most 256 colours in a frame."
    case .apng: "An animation with exact colours and half-clear parts, for browsers and many programs."
    case .sheet: "All frames in one picture, for games. The JSON file tells where each frame is, how long it is seen, and the parts."
    case .frames: "Each frame as a PNG in a new folder."
    case .icon: "A folder with a PNG for each size and an icon file for the Mac, made of the frame that is seen now."
    } }
}
