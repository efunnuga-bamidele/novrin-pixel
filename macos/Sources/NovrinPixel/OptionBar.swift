import NovrinUI
import PixelCore
import SwiftUI

/// What the tool in the hand can do.
struct OptionBar: View {
    let desk: Desk
    var body: some View {
        let d = desk.drawer, c = d.content, t = desk.tool, isMap = desk.sprite.current.isTiles && desk.placesTiles
        HStack(spacing: 8) {
            Text(t == .shade ? "Shade" : t == .move ? "Move" : t.title).font(.system(size: 13, weight: .semibold)).lineLimit(1).fixedSize()
            Rule()
            switch t {
            case .pencil, .line, .box, .ellipse:
                if !isMap { Form(desk: desk, canOwn: t == .pencil); if c.form != .own || t != .pencil { size(c.size, { d.content.size = $0 }) } }
                if t == .pencil, !isMap, c.form == .own { Tick(title: "Its own colours", isOn: c.keepsColours) { d.content.keepsColours = $0 } }
                if t == .pencil, !isMap, c.form != .own, c.size == 1 { Tick(title: "Clean lines", isOn: c.isClean) { d.content.isClean = $0 }.help("Leaves out the corner dot where a thin line goes around a corner") }
                if t == .box || t == .ellipse { Tick(title: "Filled", isOn: c.isFilled) { d.content.isFilled = $0 } }
            case .rubber: if !isMap { size(c.rubber, { d.content.rubber = $0 }) }
            case .shade: Form(desk: desk, canOwn: false); size(c.size, { d.content.size = $0 }); Choices(title: "Shade", all: [("Forward", 1), ("Back", -1)], chosen: c.shade) { d.content.shade = $0 }; hint(desk.row == nil ? "⇧ marks a row" : nil)
            case .fill: joined; if !isMap { all }
            case .like: Joins(desk: desk); joined; all
            case .area, .lasso: Joins(desk: desk); hint(desk.sprite.choice == nil ? "⇧ adds, ⌥ takes away" : nil)
            case .gradient:
                Choices(title: "Form", all: [("Straight", Drawer.Slope.straight), ("Round", .round)], chosen: c.slope) { d.content.slope = $0 }
                Pick("Dots", c.pattern, [("Plain steps", 0), ("Dots 2 × 2", 2), ("Dots 4 × 4", 4), ("Dots 8 × 8", 8)]) { d.content.pattern = $0 }.frame(width: 104)
                Tick(title: "Along the row", isOn: c.takesRow) { d.content.takesRow = $0 }.help("Goes through the chosen row of colours, or all of them, instead of from the first to the second")
            case .move: Moving(desk: desk)
            case .pick, .hand: hint(t == .pick ? "Click takes the first colour, the right button the second" : "Pull the view. Space does the same with every tool")
            }
            Spacer(minLength: 0)
            if desk.sprite.current.isTiles { Choices(title: "Tiles", all: [("Place Tiles", true), ("Draw on Tiles", false)], chosen: desk.placesTiles) { desk.placesTiles = $0; desk.canvas()?.toolChanged() } }
            MirrorSigns(desk: desk)
        }
        .padding(.horizontal, 11).frame(height: 38).modifier(Beside()).disabled(desk.isWorking)
    }
    private func size(_ v: Int, _ f: @escaping (Int) -> Void) -> some View { Bar(title: "Size", value: Double(v), range: 1...Double(Limits.brush), curve: 2, width: 110) { f(Int($0)) }.help("Smaller and larger: [ and ]") }
    private var joined: some View { Tick(title: "Joined only", isOn: desk.drawer.content.isJoined) { desk.drawer.content.isJoined = $0 }.help("Only dots that hang together; otherwise this colour everywhere") }
    private var all: some View { Tick(title: "Look at all layers", isOn: desk.drawer.content.looksAtAll) { desk.drawer.content.looksAtAll = $0 } }
    @ViewBuilder private func hint(_ t: String?) -> some View { if let t { Text(t).font(.system(size: 12)).foregroundStyle(Tone.secondary).lineLimit(1) } }
}
private struct Form: View {
    let desk: Desk, canOwn: Bool
    var body: some View {
        let d = desk.drawer, c = d.content, form = c.form == .own && !canOwn ? .square : c.form
        HStack(spacing: 2) {
            Sign(symbol: "square.fill", help: "Square", isOn: form == .square, size: 12, width: 28, height: 26) { d.content.form = .square }
            Sign(symbol: "circle.fill", help: "Round", isOn: form == .round, size: 12, width: 28, height: 26) { d.content.form = .round }
            if canOwn {
                Menu {
                    ForEach(c.brushes) { b in Button("\(b.name), \(b.width) × \(b.height)") { d.content.brush = b.id; d.content.form = .own } }
                    if c.brushes.isEmpty { Text("Choose a small area, then make a brush of it.") }
                    Divider()
                    Button("Make a Brush of What Is Chosen") { desk.makeBrush() }
                    if let b = d.own { Button("Delete “\(b.name)”") { if desk.agree("Delete “\(b.name)”?", "This cannot be undone.", "Delete", harms: true) { d.delete(brush: b.id) } } }
                } label: { HStack(spacing: 4) { Image(systemName: "seal.fill").font(.system(size: 12)); if form == .own, let b = d.own { Text(b.name).font(.system(size: 12.5, weight: .medium)).lineLimit(1) } }.padding(.horizontal, 8).frame(height: 26).background(.white.opacity(form == .own ? 0.32 : 0), in: .rect(cornerRadius: 8)).contentShape(Rectangle()) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Own brushes").accessibilityLabel("Own brushes")
            }
        }
    }
}
private struct Joins: View { let desk: Desk; var body: some View { Choices(title: "Choice", all: [("New", Sprite.Join.new), ("Add", .add), ("Take Away", .less)], chosen: desk.join) { desk.join = $0 } } }
private struct Moving: View {
    let desk: Desk
    var body: some View {
        if let f = desk.form {
            Sign(symbol: "rotate.left", help: "A quarter to the left", size: 13, width: 28, height: 26) { desk.turnPiece(.left) }
            Sign(symbol: "rotate.right", help: "A quarter to the right", size: 13, width: 28, height: 26) { desk.turnPiece(.right) }
            Sign(symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right", help: "Mirror left and right", size: 12, width: 30, height: 26) { desk.turnPiece(.across) }
            Sign(symbol: "arrow.up.and.down.righttriangle.up.righttriangle.down", help: "Mirror top and bottom", size: 12, width: 28, height: 26) { desk.turnPiece(.down) }
            Rule()
            Pick("Size", f.scale, Array(1...8).map { ("× \($0)", $0) } + (f.scale > 8 ? [("× \(f.scale)", f.scale)] : [])) { v in var g = f; g.scale = v; desk.pull(g) }.frame(width: 60)
            Bar(title: "Turn", value: f.angle > 180 ? f.angle - 360 : f.angle, range: -180...180, unit: "°", width: 104) { v in var g = f; g.angle = (v + 360).truncatingRemainder(dividingBy: 360); desk.pull(g) }
            Button("Lay Down") { desk.endMoving() }.buttonStyle(.chip).fixedSize().help("Lays it down where it is (↩)")
            Button("Cancel") { desk.cancelMoving() }.buttonStyle(.chip).fixedSize().help("Puts it back (Esc)")
        } else { Text(desk.sprite.current.isTiles ? "Pieces of a tile layer cannot be moved yet" : "There is nothing here to move").font(.system(size: 12)).foregroundStyle(Tone.secondary) }
    }
}
private struct MirrorSigns: View {
    let desk: Desk
    var body: some View {
        let s = desk.sprite
        HStack(spacing: 2) {
            Sign(symbol: "square.split.2x1", help: "Mirror left and right while drawing", isOn: desk.mirrors.x2 != nil, size: 13, width: 28, height: 26) { desk.mirrors.x2 = desk.mirrors.x2 == nil ? s.width - 1 : nil; desk.canvas()?.overlay.needsDisplay = true }
            Sign(symbol: "square.split.1x2", help: "Mirror top and bottom while drawing", isOn: desk.mirrors.y2 != nil, size: 13, width: 28, height: 26) { desk.mirrors.y2 = desk.mirrors.y2 == nil ? s.height - 1 : nil; desk.canvas()?.overlay.needsDisplay = true }
            Sign(symbol: "square.grid.3x3", help: "Show the canvas repeated on all sides", isOn: desk.isRepeated, size: 13, width: 28, height: 26) { desk.isRepeated.toggle(); desk.canvas()?.refresh() }
        }
    }
}
