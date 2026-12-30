import AppKit
import PixelCore

/// A view that draws many small fields itself. Each field that is seen can be found and pressed with VoiceOver.
class CellsView: NSView {
    struct Spot { var rect: NSRect, label: String, isOn = false, isButton = true, press: () -> Void }
    final class Element: NSAccessibilityElement {
        var act: () -> Void = {}
        override func accessibilityPerformPress() -> Bool { act(); return true }
        override func isAccessibilityElement() -> Bool { true }
    }
    var spots: [Spot] { [] }
    var title: String { "" }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityChildren() -> [Any]? {
        spots.map { s in
            let e = Element()
            e.setAccessibilityRole(s.isButton ? .button : .staticText); e.setAccessibilityLabel(s.label); e.setAccessibilityParent(self)
            e.setAccessibilitySelected(s.isOn)
            e.setAccessibilityFrameInParentSpace(NSRect(x: s.rect.minX, y: bounds.height - s.rect.maxY, width: s.rect.width, height: s.rect.height))
            e.act = s.press
            return e
        }
    }
    func at(_ e: NSEvent) -> CGPoint { convert(e.window == nil ? window?.convertPoint(fromScreen: e.locationInWindow) ?? .zero : e.locationInWindow, from: nil) }
}
func white(_ a: Double) -> NSColor { NSColor(white: 1, alpha: a) }
extension NSColor { convenience init(_ c: Colour) { self.init(srgbRed: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255, alpha: Double(c.a) / 255) } }
@MainActor func write(_ t: String, _ r: NSRect, _ size: Double = 11.5, _ w: NSFont.Weight = .medium, _ c: NSColor = .white, centred: Bool = false) {
    let p = NSMutableParagraphStyle()
    p.alignment = centred ? .center : .left; p.lineBreakMode = .byTruncatingTail
    let f = NSFont.monospacedDigitSystemFont(ofSize: size, weight: w), h = ceil(f.ascender - f.descender)
    (t as NSString).draw(in: NSRect(x: r.minX, y: r.midY - h / 2, width: r.width, height: h + 1), withAttributes: [.font: f, .foregroundColor: c, .paragraphStyle: p])
}
/// Light and dark checks below colours that are not full.
@MainActor func checks(_ r: NSRect, _ c: CGContext) {
    c.setFillColor(gray: 0.9, alpha: 1); c.fill(r)
    c.setFillColor(gray: 0.7, alpha: 1)
    let a = r.width / 2, b = r.height / 2
    c.fill([CGRect(x: r.minX, y: r.minY, width: a, height: b), CGRect(x: r.minX + a, y: r.minY + b, width: a, height: b)])
}
/// Signs drawn once and kept.
@MainActor enum Signs {
    private static var known: [String: NSImage] = [:]
    static func draw(_ n: String, _ r: NSRect, _ alpha: Double = 1) {
        let i = known[n] ?? NSImage(systemSymbolName: n, accessibilityDescription: nil)?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .medium).applying(.init(paletteColors: [.white]))) ?? NSImage()
        known[n] = i
        i.draw(in: NSRect(x: r.midX - i.size.width / 2, y: r.midY - i.size.height / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: nil)
    }
}
@MainActor func menu(_ all: [(String, (() -> Void)?)]) -> NSMenu {
    let m = NSMenu()
    m.autoenablesItems = false
    for (t, f) in all { if t.isEmpty { m.addItem(.separator()); continue }; let i = Item(t, f); m.addItem(i) }
    return m
}
private final class Item: NSMenuItem {
    let act: (() -> Void)?
    init(_ t: String, _ f: (() -> Void)?) { act = f; super.init(title: t, action: #selector(go), keyEquivalent: ""); target = self; isEnabled = f != nil }
    required init(coder: NSCoder) { fatalError("not from a file") }
    @objc private func go() { act?() }
}

// MARK: The palette

final class PaletteView: CellsView {
    let desk: Desk
    init(_ d: Desk) { desk = d; super.init(frame: .zero) }
    required init?(coder: NSCoder) { nil }
    static func columns(_ n: Int) -> Int { n <= 32 ? 8 : n <= 100 ? 12 : 16 }
    static func height(_ n: Int, _ width: Double) -> Double { let c = columns(n); return (width / Double(c)).rounded(.down) * Double((n + c - 1) / c) }
    private var n: Int { desk.sprite.colours.list.count }
    private var side: Double { (bounds.width / Double(Self.columns(n))).rounded(.down) }
    private func rect(_ i: Int) -> NSRect { let c = Self.columns(n); return NSRect(x: Double(i % c) * side, y: Double(i / c) * side, width: side, height: side) }
    private func index(_ p: CGPoint) -> Int? { let c = Self.columns(n), x = Int((p.x / side).rounded(.down)), y = Int((p.y / side).rounded(.down)), i = y * c + x; return x >= 0 && x < c && y >= 0 && i < n ? i : nil }
    override var spots: [Spot] { desk.sprite.colours.list.enumerated().map { i, c in Spot(rect: rect(i), label: "Colour \(i + 1), \(c.hex)", isOn: Int(desk.first) == i + 1) { [desk] in desk.first = UInt16(i + 1); desk.row = nil } } }
    private var from: Int?, to: Int?, isMoving = false
    override func draw(_ dirty: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        let all = desk.sprite.colours.list
        for (i, k) in all.enumerated() {
            let r = rect(i).insetBy(dx: 1, dy: 1)
            if k.a < 255 { checks(r, c) }
            c.setFillColor(NSColor(k).cgColor); c.fill(r)
        }
        if let r = desk.row { for i in r where i < n { let q = rect(i); c.setFillColor(white(0.95).cgColor); c.fill(CGRect(x: q.minX, y: q.maxY - 3, width: q.width, height: 3)) } }
        func ring(_ v: UInt16, _ inner: Bool) {
            guard v > 0, Int(v) <= n else { return }
            let r = rect(Int(v) - 1)
            c.setStrokeColor(NSColor.black.withAlphaComponent(0.7).cgColor); c.setLineWidth(inner ? 3 : 4); c.stroke(r.insetBy(dx: inner ? 4 : 1.5, dy: inner ? 4 : 1.5))
            c.setStrokeColor(NSColor.white.cgColor); c.setLineWidth(inner ? 1 : 2); c.stroke(r.insetBy(dx: inner ? 4 : 1.5, dy: inner ? 4 : 1.5))
        }
        ring(desk.second, true); ring(desk.first, false)
        if isMoving, let to { let r = rect(to); c.setFillColor(NSColor.white.cgColor); c.fill(CGRect(x: to > from ?? 0 ? r.maxX - 2 : r.minX, y: r.minY, width: 2.5, height: r.height)) }
    }
    override func mouseDown(with e: NSEvent) {
        guard let i = index(at(e)) else { return }
        if e.modifierFlags.contains(.shift) { let a = max(0, Int(desk.first) - 1); desk.row = min(a, i) == max(a, i) ? nil : min(a, i)...max(a, i); return }
        from = i; isMoving = false
        desk.first = UInt16(i + 1)
        if desk.row?.contains(i) == false { desk.row = nil }
    }
    override func mouseDragged(with e: NSEvent) { guard let from, let i = index(at(e)) else { return }; if i != from { isMoving = true }; to = i; needsDisplay = true }
    override func mouseUp(with e: NSEvent) {
        defer { from = nil; to = nil; isMoving = false; needsDisplay = true }
        guard isMoving, let from, let to, from != to else { return }
        desk.move(colour: from, to: to)
    }
    override func rightMouseDown(with e: NSEvent) { if let i = index(at(e)) { desk.second = UInt16(i + 1) } }
}
extension Desk {
    /// The dots go with their colour, so the picture stays the same.
    func move(colour a: Int, to b: Int) {
        // A piece in the hand may bring new colours; the palette may be shorter than when the pull began
        guard mayWork() else { return }
        leaveMoving()
        guard sprite.colours.list.indices.contains(a), sprite.colours.list.indices.contains(b) else { return }
        let f = colour(Int(first), a, b), g = colour(Int(second), a, b)
        var o = Array(sprite.colours.list.indices)
        o.insert(o.remove(at: a), at: b)
        work("Move Colour", "Sorting…", done: { [self] in if $0 { first = UInt16(f); second = UInt16(g) } }) { [o] in try $0.orderColours(o, $1) }
    }
    private func colour(_ n: Int, _ a: Int, _ b: Int) -> Int { let i = n - 1; if n == 0 { return 0 }; return (i == a ? b : a < b && i > a && i <= b ? i - 1 : a > b && i >= b && i < a ? i + 1 : i) + 1 }
}

// MARK: The tile set

final class TilesView: CellsView {
    let desk: Desk
    init(_ d: Desk) { desk = d; super.init(frame: .zero) }
    required init?(coder: NSCoder) { nil }
    private var known: [ObjectIdentifier: (tile: Tile, image: CGImage)] = [:], colours: [Colour] = []
    static func side(_ s: TileSet) -> (w: Double, h: Double) { let k = max(1, (36 / Double(max(s.width, s.height))).rounded(.down)); let f = Double(max(s.width, s.height)) > 36 ? 36 / Double(max(s.width, s.height)) : k; return (Double(s.width) * f, Double(s.height) * f) }
    private func columns(_ s: TileSet) -> Int { max(1, Int(bounds.width / (Self.side(s).w + 4))) }
    static func height(_ s: TileSet, _ width: Double) -> Double { let z = side(s), c = max(1, Int(width / (z.w + 4))); return Double((s.tiles.count + c - 1) / c) * (z.h + 4) }
    private func rect(_ i: Int, _ s: TileSet) -> NSRect { let c = columns(s), z = Self.side(s); return NSRect(x: Double(i % c) * (z.w + 4) + 2, y: Double(i / c) * (z.h + 4) + 2, width: z.w, height: z.h) }
    override var spots: [Spot] { guard let s = desk.sprite.tiles else { return [] }; return s.tiles.indices.filter { visibleRect.intersects(rect($0, s)) }.map { i in Spot(rect: rect(i, s), label: "Tile \(i + 1)", isOn: desk.tile == i + 1) { [desk] in desk.take(tile: i + 1) } } }
    override func draw(_ dirty: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext, let s = desk.sprite.tiles else { return }
        if colours != desk.sprite.colours.list { colours = desk.sprite.colours.list; known = [:] }
        if known.count > 6_000 { known = [:] }
        c.interpolationQuality = .none
        for (i, t) in s.tiles.enumerated() {
            let r = rect(i, s)
            guard r.intersects(dirty) else { continue }
            checks(r, c)
            // The tile is kept with its picture: its place in memory then belongs to nobody else
            let m = known[ObjectIdentifier(t)]?.image ?? Screen.picture(t.cells.map { desk.sprite.colours[$0].bits }, s.width, s.height)
            if let m { known[ObjectIdentifier(t)] = (t, m); c.saveGState(); c.translateBy(x: r.minX, y: r.maxY); c.scaleBy(x: 1, y: -1); c.draw(m, in: CGRect(origin: .zero, size: r.size)); c.restoreGState() }
            if desk.tile == i + 1 { c.setStrokeColor(NSColor.white.cgColor); c.setLineWidth(2); c.stroke(r.insetBy(dx: -1, dy: -1)) }
        }
    }
    override func mouseDown(with e: NSEvent) { guard let s = desk.sprite.tiles, let i = s.tiles.indices.first(where: { rect($0, s).insetBy(dx: -2, dy: -2).contains(at(e)) }) else { return }; desk.take(tile: i + 1) }
}
extension Desk { func take(tile n: Int) { tile = n; lies = .plain; placesTiles = true; if sprite.current.isTiles, ![.pencil, .fill, .line, .box, .ellipse].contains(tool) { tool = .pencil } } }
