import Foundation

/// The form at the end of the pencil: which dots around the middle it covers, and with which numbers of its own.
public struct Tip: Equatable, Sendable {
    public enum Form: String, CaseIterable, Sendable, Codable { case square, round }
    public let width: Int, height: Int
    /// 0 is no dot. Otherwise any number for a plain form, or the number of the colour (or tile) for one with its own.
    public let cells: [UInt16]
    public let hasColours: Bool
    public init(_ f: Form, _ n: Int) {
        let n = min(max(n, 1), Limits.brush)
        width = n; height = n; hasColours = false
        var c = [UInt16](repeating: 0, count: n * n)
        if f == .square { c = c.map { _ in 1 } } else { Shapes.ellipse(Box(0, 0, n, n), isFilled: true) { c[$1 * n + $0] = 1 } }
        cells = c
    }
    public init(_ w: Int, _ h: Int, _ c: [UInt16], hasColours: Bool) { precondition(c.count == w * h); width = w; height = h; cells = c; self.hasColours = hasColours }
    static let one = Tip(.square, 1)
    var isOne: Bool { width == 1 && height == 1 && !hasColours }
}

/// What the pencil leaves.
public enum Ink: Equatable, Sendable {
    case value(UInt16)
    /// One step along a row of the palette, from the number that was there before the stroke.
    case shade([UInt16], by: Int)
    func result(_ old: UInt16) -> UInt16 {
        switch self {
        case .value(let v): return v
        case .shade(let row, let by): guard let i = row.firstIndex(of: old) else { return old }; return row[min(max(i + by, 0), row.count - 1)]
        }
    }
}

/// The axes of the mirrors, in half dots: a dot at x is seen again at `x2 - x`.
public struct Mirrors: Equatable, Sendable {
    public var x2: Int?, y2: Int?
    public init(x2: Int? = nil, y2: Int? = nil) { self.x2 = x2; self.y2 = y2 }
}

/// One picture, or one map of tiles, while a tool works on it. Everything is worked out from the state before.
public struct Draft: Sendable {
    public let width: Int, height: Int
    public let old: [UInt16]
    public private(set) var cells: [UInt16]
    let mask: [UInt16]?
    let sheet: Sheet?
    /// The numbers are tiles: a mirrored one lies the other way round.
    let isMap: Bool
    /// Everything that was ever touched.
    public private(set) var box = Box.none
    /// Touched since it was last asked.
    private var fresh = Box.none

    public init(_ s: Sheet?, _ w: Int, _ h: Int, mask m: Sheet? = nil, isMap: Bool = false) {
        width = w; height = h; sheet = s; self.isMap = isMap
        old = s?.flat() ?? Array(repeating: 0, count: w * h)
        cells = old
        mask = m?.flat()
    }
    public mutating func set(_ x: Int, _ y: Int, _ v: UInt16) {
        guard x >= 0, y >= 0, x < width, y < height else { return }
        let i = y * width + x
        if let mask, mask[i] == 0 { return }
        guard cells[i] != v else { return }
        cells[i] = v
        touch(x, y)
    }
    private mutating func touch(_ x: Int, _ y: Int) {
        if x < box.x0 || y < box.y0 || x >= box.x1 || y >= box.y1 { box = box.join(Box(x, y, x + 1, y + 1)) }
        if x < fresh.x0 || y < fresh.y0 || x >= fresh.x1 || y >= fresh.y1 { fresh = fresh.join(Box(x, y, x + 1, y + 1)) }
    }
    mutating func bring(back x: Int, _ y: Int) { if x >= 0, y >= 0, x < width, y < height { set(x, y, old[y * width + x]) } }
    /// As it was before.
    public mutating func reset() {
        guard !box.isEmpty else { return }
        for y in box.y0..<box.y1 { for x in box.x0..<box.x1 { cells[y * width + x] = old[y * width + x] } }
        fresh = fresh.join(box); box = .none
    }
    public mutating func takeFresh() -> Box { defer { fresh = .none }; return fresh }
    public func finished() -> Sheet? { Sheet.make(width, height, cells, like: sheet, dirty: box) }
    public var isChanged: Bool { !box.isEmpty && cells != old }

    /// The places at which a dot appears with mirrors, and how it lies there.
    func places(_ x: Int, _ y: Int, _ m: Mirrors, _ f: (Int, Int, Bool, Bool) -> Void) {
        f(x, y, false, false)
        if let a = m.x2 { f(a - x, y, true, false) }
        if let b = m.y2 { f(x, b - y, false, true) }
        if let a = m.x2, let b = m.y2 { f(a - x, b - y, true, true) }
    }
    private func lie(_ v: UInt16, _ a: Bool, _ d: Bool) -> UInt16 {
        guard isMap, a || d else { return v }
        var p = Place(raw: v)
        if a { p = p.then(.across) }
        if d { p = p.then(.down) }
        return p.raw
    }
    /// One dot with its mirrored ones.
    public mutating func put(_ x: Int, _ y: Int, _ ink: Ink, _ m: Mirrors = Mirrors()) {
        if m == Mirrors() { if x >= 0, y >= 0, x < width, y < height { set(x, y, ink.result(old[y * width + x])) }; return }
        var all: [(Int, Int, UInt16)] = []
        places(x, y, m) { x, y, a, d in if x >= 0, y >= 0, x < width, y < height { all.append((x, y, lie(ink.result(old[y * width + x]), a, d))) } }
        for (x, y, v) in all { set(x, y, v) }
    }
    /// The whole form of the pencil with its middle at `p`.
    public mutating func stamp(_ p: Dot, _ t: Tip, _ ink: Ink, _ m: Mirrors) {
        if t.isOne { return put(p.x, p.y, ink, m) }
        let x0 = p.x - t.width / 2, y0 = p.y - t.height / 2
        for y in 0..<t.height { for x in 0..<t.width { let c = t.cells[y * t.width + x]; if c != 0 { put(x0 + x, y0 + y, t.hasColours && ink != .value(0) ? .value(c) : ink, m) } } }
    }
    /// The form of the pencil along a whole way. The same as a stamp at each dot of it, but each dot of the canvas is worked out once.
    public mutating func trace(_ way: [Dot], _ t: Tip, _ ink: Ink, _ m: Mirrors) {
        if t.isOne || t.hasColours || isMap { for p in way { stamp(p, t, ink, m) }; return }
        // The form as runs, row by row
        var runs: [(y: Int, a: Int, b: Int)] = []
        for y in 0..<t.height { var x = 0; while x < t.width { if t.cells[y * t.width + x] == 0 { x += 1; continue }; let a = x; while x < t.width, t.cells[y * t.width + x] != 0 { x += 1 }; runs.append((y, a, x)) } }
        // Where runs begin and end; adding them up from the left gives how many cover a dot
        let line = width + 1
        var edge = [Int32](repeating: 0, count: line * height)
        func add(_ y: Int, _ a: Int, _ b: Int) { let a = max(a, 0), b = min(b, width); if y >= 0, y < height, a < b { edge[y * line + a] += 1; edge[y * line + b] -= 1 } }
        for p in way { let x0 = p.x - t.width / 2, y0 = p.y - t.height / 2; for r in runs {
            let y = y0 + r.y, a = x0 + r.a, b = x0 + r.b
            add(y, a, b)
            if let k = m.x2 { add(y, k - b + 1, k - a + 1) }
            if let k = m.y2 { add(k - y, a, b) }
            if let k = m.x2, let l = m.y2 { add(l - y, k - b + 1, k - a + 1) }
        } }
        for y in 0..<height { var n: Int32 = 0; for x in 0..<width { n += edge[y * line + x]; if n > 0 { set(x, y, ink.result(old[y * width + x])) } } }
    }
    public mutating func fill(_ area: [UInt16], _ ink: Ink) {
        for y in 0..<height { for x in 0..<width where area[y * width + x] != 0 { set(x, y, ink.result(old[y * width + x])) } }
    }
    public enum Slope: String, CaseIterable, Sendable { case straight, round }
    /// From the first number of `row` at `a` to the last one at `b`. `pattern` is 0, 2, 4 or 8.
    public mutating func gradient(_ a: Dot, _ b: Dot, _ row: [UInt16], _ s: Slope, pattern n: Int) {
        guard let first = row.first, let last = row.last else { return }
        let p = Pattern.all[n], dx = Float(b.x - a.x), dy = Float(b.y - a.y), long = dx * dx + dy * dy, steps = Float(row.count - 1)
        for y in 0..<height { for x in 0..<width {
            let ux = Float(x - a.x), uy = Float(y - a.y)
            let t = long == 0 ? 1 : s == .straight ? (ux * dx + uy * dy) / long : ((ux * ux + uy * uy) / long).squareRoot()
            if t <= 0 { set(x, y, first); continue }
            if t >= 1 { set(x, y, last); continue }
            // Plain steps are of equal width; with ordered dots each colour fades into the next
            if let p { let v = t * steps, i = Int(v); set(x, y, row[min(v - Float(i) > Pattern.at(x, y, n, p) ? i + 1 : i, row.count - 1)]) } else { set(x, y, row[min(Int(t * Float(row.count)), row.count - 1)]) }
        } }
    }
}

/// One pull of the pencil, the rubber or the shading tool.
public struct Stroke: Sendable {
    public private(set) var draft: Draft
    let tip: Tip, ink: Ink, mirrors: Mirrors, isClean: Bool
    /// The way of the hand, dot by dot, as long as corners may still be left out.
    private var way: [Dot] = [], times: [Dot: Int] = [:]
    public private(set) var last: Dot

    public init(_ d: Draft, _ t: Tip, _ i: Ink, _ m: Mirrors = Mirrors(), isClean: Bool, at p: Dot) {
        draft = d; tip = t; ink = i; mirrors = m; last = p
        self.isClean = isClean && t.isOne
        step(p)
    }
    public mutating func move(to p: Dot) {
        guard p != last else { return }
        // Far outside nothing is seen, and a long way there would only take time
        let q = Dot(min(max(p.x, -4_096), 8_192), min(max(p.y, -4_096), 8_192))
        for d in Shapes.line(last, q).dropFirst() { step(d) }
        last = q
    }
    private mutating func step(_ p: Dot) {
        draft.stamp(p, tip, ink, mirrors)
        guard isClean else { return }
        times[p, default: 0] += 1
        way.append(p)
        guard way.count > 2 else { return }
        let a = way[way.count - 3], b = way[way.count - 2]
        // An L of three dots: the corner goes, unless the hand was there another time
        guard a.x == b.x || a.y == b.y, p.x == b.x || p.y == b.y, a.x != p.x, a.y != p.y else { return }
        way.remove(at: way.count - 2)
        times[b]! -= 1
        guard times[b] == 0 else { return }
        times[b] = nil
        var back: [Dot] = []
        draft.places(b.x, b.y, mirrors) { x, y, _, _ in back.append(Dot(x, y)) }
        for d in back where !isHeld(d) { draft.bring(back: d.x, d.y) }
    }
    /// Whether the way, or one of its mirrored ones, still goes through a dot.
    private func isHeld(_ d: Dot) -> Bool {
        var found = false
        draft.places(d.x, d.y, mirrors) { x, y, _, _ in if times[Dot(x, y)] != nil { found = true } }
        return found
    }
    public mutating func takeFresh() -> Box { draft.takeFresh() }
}

// MARK: What a tool works on

extension Sprite {
    /// The dots of a layer, the map of a tile layer, or the tiles that are seen on it.
    public enum Ground: Sendable { case dots, map, tiles }
    public func draft(_ g: Ground) -> Draft {
        g == .map ? Draft(cel, mapSize.w, mapSize.h, isMap: true) : Draft(dots(layer, frame), width, height, mask: choice)
    }
    /// The sprite with what was drawn.
    public func with(_ d: Draft, _ g: Ground) throws -> Sprite {
        var s = self
        if g != .tiles { s.set(d.finished()); return s }
        guard let t = tiles else { return s }
        let (w, h) = mapSize, r = try t.absorb(cel?.flat() ?? Array(repeating: 0, count: w * h), w, d.old, d.cells, width, height, d.box)
        s.tiles = r.set
        s.set(Sheet.make(w, h, r.map, like: cel))
        return s
    }
    /// The picture of this frame, empty.
    public mutating func clearCel() {
        guard let c = choice, !current.isTiles else { return set(nil) }
        guard let s = cel else { return }
        let m = c.flat()
        set(Sheet.make(width, height, zip(s.flat(), m).map { $1 != 0 ? 0 : $0 }, like: s))
    }
    /// What is lost when this is added to a palette with no more room is never hidden: `closest` gives the numbers without changing the palette.
    public func closest(_ dots: [UInt32]) -> (cells: [UInt16], changed: Int) {
        var known: [UInt32: UInt16] = [0: 0], changed = 0
        return (dots.map { v in
            if v >> 24 == 0 { return 0 }
            if let k = known[v] { return k }
            let c = Colour(bits: v), n = colours.closest(c)
            if colours[n] != c { changed += 1 }
            known[v] = n
            return n
        }, changed)
    }
}
