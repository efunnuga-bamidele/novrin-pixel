import Foundation

public struct Layer: Identifiable, Equatable, Sendable, Codable {
    public var id: Int, name: String
    public var isVisible = true, isLocked = false
    /// 0 to 100.
    public var strength = 100
    /// A map of tiles instead of dots.
    public var isTiles = false
}

/// A named run of frames.
public struct Part: Identifiable, Equatable, Sendable, Codable {
    public enum Way: String, Codable, CaseIterable, Sendable { case forward, backward, both }
    public var id: Int, name: String
    public var from: Int, to: Int
    public var way = Way.forward
    /// The frames in the order in which one round plays.
    public var order: [Int] {
        switch way {
        case .forward: Array(from...to)
        case .backward: Array((from...to).reversed())
        case .both: Array(from...to) + (to - from > 1 ? Array((from + 1...to - 1).reversed()) : [])
        }
    }
}

/// Everything that belongs to one sprite. A value: a copy costs next to nothing, and nothing done to the copy changes the original.
public struct Sprite: Sendable {
    public private(set) var width: Int, height: Int
    public var colours: Colours
    /// From the bottom to the top.
    public internal(set) var layers: [Layer]
    /// The length of each frame in milliseconds.
    public internal(set) var times: [Int]
    /// For each layer the sheet of each frame. Nil is empty.
    public internal(set) var cels: [[Sheet?]]
    public internal(set) var parts: [Part] = []
    public internal(set) var tiles: TileSet?
    /// 1 for each chosen dot; nil when nothing is chosen, which means everything.
    public internal(set) var choice: Sheet?
    /// Where the work goes on.
    public internal(set) var layer = 0, frame = 0
    /// Parts of the file it came from that could not be read.
    public internal(set) var lost = 0
    var lastID = 1

    public init(_ w: Int, _ h: Int, _ c: Colours) {
        width = min(max(w, 1), Limits.side); height = min(max(h, 1), Limits.side); colours = c
        layers = [Layer(id: 1, name: "Layer 1")]; times = [100]; cels = [[nil]]
    }
    /// From parts that were checked already.
    init(width: Int, height: Int, colours: Colours, layers: [Layer], times: [Int], cels: [[Sheet?]], parts: [Part] = [], tiles: TileSet? = nil) {
        (self.width, self.height, self.colours, self.layers, self.times, self.cels, self.parts, self.tiles) = (width, height, colours, layers, times, cels, parts, tiles)
        lastID = max(layers.map(\.id).max() ?? 0, parts.map(\.id).max() ?? 0)
    }

    public var box: Box { Box(0, 0, width, height) }
    public var count: Int { width * height }
    public var current: Layer { layers[layer] }
    public var cel: Sheet? { cels[layer][frame] }
    /// How many places the map of a tile layer has.
    public var mapSize: (w: Int, h: Int) { tiles.map { ((width + $0.width - 1) / $0.width, (height + $0.height - 1) / $0.height) } ?? (0, 0) }
    /// The dots of a picture, for tile layers worked out from the map.
    public func dots(_ l: Int, _ f: Int) -> Sheet? { layers[l].isTiles ? TileLook.shared.sheet(cels[l][f], tiles, width, height) : cels[l][f] }
    private mutating func number() -> Int { lastID += 1; return lastID }

    public mutating func go(layer l: Int? = nil, frame f: Int? = nil) {
        if let l { layer = min(max(l, 0), layers.count - 1) }
        if let f { frame = min(max(f, 0), times.count - 1) }
    }
    mutating func set(_ s: Sheet?) { cels[layer][frame] = s }
    mutating func setSize(_ w: Int, _ h: Int) { width = w; height = h; choice = nil }

    // MARK: Layers

    private func mayAdd(layers l: Int = 0, frames f: Int = 0) throws {
        guard layers.count + l <= Limits.layers else { throw Trouble("A sprite has room for \(Limits.layers) layers.") }
        guard times.count + f <= Limits.frames else { throw Trouble("A sprite has room for \(Limits.frames.formatted()) frames.") }
        guard (layers.count + l) * (times.count + f) <= Limits.cels else { throw Trouble("Layers times frames may be at most \(Limits.cels.formatted()).") }
    }
    private func fresh(_ base: String) -> String { var n = layers.count + 1; while layers.contains(where: { $0.name == "\(base) \(n)" }) { n += 1 }; return "\(base) \(n)" }
    public mutating func addLayer(_ name: String? = nil, isTiles: Bool = false) throws {
        try mayAdd(layers: 1)
        if isTiles, tiles == nil { throw Trouble("The sprite has no tile set yet.") }
        layers.insert(Layer(id: number(), name: Limits.name(name ?? fresh(isTiles ? "Tiles" : "Layer")), isTiles: isTiles), at: layer + 1)
        cels.insert(Array(repeating: nil, count: times.count), at: layer + 1)
        layer += 1
    }
    public mutating func duplicateLayer() throws {
        try mayAdd(layers: 1)
        var l = layers[layer]
        l.id = number(); l.name = Limits.name(l.name + " copy")
        layers.insert(l, at: layer + 1); cels.insert(cels[layer], at: layer + 1)
        layer += 1
    }
    public mutating func removeLayer() throws {
        guard layers.count > 1 else { throw Trouble("A sprite needs one layer.") }
        layers.remove(at: layer); cels.remove(at: layer)
        layer = max(0, layer - 1)
    }
    public mutating func moveLayer(_ from: Int, to: Int) {
        guard layers.indices.contains(from), layers.indices.contains(to), from != to else { return }
        let id = current.id
        layers.insert(layers.remove(at: from), at: to); cels.insert(cels.remove(at: from), at: to)
        layer = layers.firstIndex { $0.id == id }!
    }
    /// Name, eye, lock, strength.
    public mutating func change(layer i: Int, _ f: (inout Layer) -> Void) {
        guard layers.indices.contains(i) else { return }
        var l = layers[i]
        f(&l)
        l.id = layers[i].id; l.isTiles = layers[i].isTiles
        l.name = Limits.name(l.name); l.strength = min(max(l.strength, 0), 100)
        layers[i] = l
    }

    // MARK: Frames

    /// Behind the frame where the work is: a copy of it, or an empty one.
    public mutating func addFrame(isEmpty: Bool = false) throws {
        try mayAdd(frames: 1)
        insert(at: frame + 1, [times[frame]], cels.map { [isEmpty ? nil : $0[frame]] })
        frame += 1
    }
    mutating func insert(at i: Int, _ t: [Int], _ c: [[Sheet?]], grows: Bool = true) {
        times.insert(contentsOf: t, at: i)
        for l in cels.indices { cels[l].insert(contentsOf: c[l], at: i) }
        for k in parts.indices {
            if parts[k].from >= i { parts[k].from += t.count }
            // Frames added right behind a part belong to it, as the copy of its last frame does
            if parts[k].to >= (grows ? i - 1 : i) { parts[k].to += t.count }
        }
    }
    public mutating func duplicateFrames(_ r: ClosedRange<Int>) throws {
        try mayAdd(frames: r.count)
        insert(at: r.upperBound + 1, Array(times[r]), cels.map { Array($0[r]) })
        frame = r.upperBound + 1
    }
    public mutating func removeFrames(_ r: ClosedRange<Int>) throws {
        guard r.count < times.count else { throw Trouble("A sprite needs one frame.") }
        times.removeSubrange(r)
        for l in cels.indices { cels[l].removeSubrange(r) }
        parts = parts.compactMap { p in
            var p = p
            let kept = (p.from...p.to).filter { !r.contains($0) }
            guard let a = kept.first, let b = kept.last else { return nil }
            p.from = a > r.upperBound ? a - r.count : a; p.to = b > r.upperBound ? b - r.count : b
            return p
        }
        frame = min(r.lowerBound, times.count - 1)
    }
    /// Moves frames so that the first of them has the number `to` afterwards. Parts stay where they are.
    public mutating func moveFrames(_ r: ClosedRange<Int>, to: Int) {
        let to = min(max(to, 0), times.count - r.count)
        guard to != r.lowerBound else { return }
        func moved<T>(_ a: [T]) -> [T] { var a = a; let m = Array(a[r]); a.removeSubrange(r); a.insert(contentsOf: m, at: to); return a }
        times = moved(times); cels = cels.map(moved)
        frame = to + min(max(frame - r.lowerBound, 0), r.count - 1)
    }
    public mutating func reverseFrames(_ r: ClosedRange<Int>) {
        times.replaceSubrange(r, with: times[r].reversed())
        for l in cels.indices { cels[l].replaceSubrange(r, with: cels[l][r].reversed()) }
    }
    public mutating func setTime(_ ms: Int, _ r: ClosedRange<Int>) { for i in r where times.indices.contains(i) { times[i] = min(max(ms, Limits.times.lowerBound), Limits.times.upperBound) } }

    // MARK: Parts

    public mutating func addPart(_ name: String, _ r: ClosedRange<Int>, _ way: Part.Way = .forward) throws {
        guard parts.count < Limits.parts else { throw Trouble("A sprite has room for \(Limits.parts) parts.") }
        parts.append(Part(id: number(), name: Limits.name(name), from: r.lowerBound, to: r.upperBound, way: way))
        parts.sort { ($0.from, $0.to, $0.id) < ($1.from, $1.to, $1.id) }
    }
    public mutating func change(part id: Int, _ f: (inout Part) -> Void) {
        guard let i = parts.firstIndex(where: { $0.id == id }) else { return }
        var p = parts[i]
        f(&p)
        p.id = id; p.name = Limits.name(p.name)
        p.from = min(max(p.from, 0), times.count - 1); p.to = min(max(p.to, p.from), times.count - 1)
        parts[i] = p
    }
    public mutating func remove(part id: Int) { parts.removeAll { $0.id == id } }

    // MARK: Choosing

    public enum Join: String, CaseIterable, Sendable { case new, add, less }
    public mutating func choose(_ m: [UInt16], _ j: Join) {
        let old = choice?.flat()
        let n: [UInt16] = switch j {
        case .new: m
        case .add: old.map { zip($0, m).map { $0 | $1 } } ?? m
        case .less: (old.map { zip($0, m).map { $1 != 0 ? 0 : $0 } }) ?? m.map { $0 != 0 ? 0 : 1 }
        }
        choice = Sheet.make(width, height, n, like: choice)
    }
    public mutating func chooseNothing() { choice = nil }
    public mutating func chooseAll() { choice = Sheet.make(width, height, Array(repeating: 1, count: count)) }
    public mutating func turnChoice() { choice = choice.flatMap { Sheet.make(width, height, $0.flat().map { $0 == 0 ? 1 : 0 }) } }
    public mutating func chooseDrawn() { choice = dots(layer, frame).flatMap { Sheet.make(width, height, $0.flat().map { $0 == 0 ? 0 : 1 }) } }

    // MARK: Colours

    /// Every dot gets the number that stands at its old number in `table`; `list` is the palette it belongs to.
    mutating func renumber(_ table: [UInt16], _ list: [Colour], _ stop: Flag? = nil) throws {
        try mapDots(stop) { $0.map(table) }
        tiles = try tiles.map { s in s.with(try s.tiles.map { t in if stop?.isSet == true { throw Trouble.stopped }; let c = t.cells.map { table[Int($0)] }; return c == t.cells ? t : Tile(c) }) }
        colours.list = list
    }
    /// Changes each different sheet of dots once, on all cores.
    mutating func mapDots(_ stop: Flag? = nil, _ f: @Sendable (Sheet) throws -> Sheet?) throws { try mapSheets(stop, { !$0.isTiles }) { s, _ in try f(s) } }
    mutating func mapSheets(_ stop: Flag? = nil, _ wanted: (Layer) -> Bool, _ f: @Sendable (Sheet, Bool) throws -> Sheet?) throws {
        var all: [(Sheet, Bool)] = [], places: [ObjectIdentifier: Int] = [:]
        for (l, k) in layers.enumerated() where wanted(k) { for case let s? in cels[l] where places[ObjectIdentifier(s)] == nil { places[ObjectIdentifier(s)] = all.count; all.append((s, k.isTiles)) } }
        let out = Slots<Sheet?>(all.count), work = all
        try everywhere(work.count) { i in if stop?.isSet == true { throw Trouble.stopped }; out.put(i, try f(work[i].0, work[i].1)) }
        let new = out.take()
        for (l, k) in layers.enumerated() where wanted(k) { cels[l] = cels[l].map { $0.flatMap { new[places[ObjectIdentifier($0)]!] } } }
    }
    /// How many dots each number has, everywhere in the sprite. A dot in frames that share a picture counts once.
    public func uses() -> [Int] {
        var n = [Int](repeating: 0, count: Limits.colours + 1), seen = Set<ObjectIdentifier>()
        for (l, k) in layers.enumerated() where !k.isTiles { for case let s? in cels[l] where seen.insert(ObjectIdentifier(s)).inserted { for v in s.flat() { n[Int(v)] += 1 } } }
        for t in tiles?.tiles ?? [] { for v in t.cells { n[Int(v)] += 1 } }
        return n
    }
    /// Takes colours out. Dots that had them get the closest of the others.
    public mutating func removeColours(_ r: ClosedRange<Int>, _ stop: Flag? = nil) throws {
        guard r.count < colours.list.count else { throw Trouble("A palette needs one colour.") }
        let gone = Set(r.map { UInt16($0 + 1) }), old = colours
        var list = old.list
        list.removeSubrange(r)
        let table = (0...Limits.colours).map { v -> UInt16 in
            if v == 0 || v > old.list.count { return 0 }
            let n = gone.contains(UInt16(v)) ? Int(old.closest(old.list[v - 1], without: gone)) : v
            return UInt16(n > r.upperBound + 1 ? n - r.count : n)
        }
        try renumber(table, list, stop)
    }
    /// Another order of the same colours; `order` names the old places. The picture stays the same.
    public mutating func orderColours(_ order: [Int], _ stop: Flag? = nil) throws {
        precondition(order.sorted() == Array(colours.list.indices))
        var table = [UInt16](repeating: 0, count: Limits.colours + 1)
        for (new, old) in order.enumerated() { table[old + 1] = UInt16(new + 1) }
        try renumber(table, order.map { colours.list[$0] }, stop)
    }
    public enum Swap: Sendable { case numbers, closest }
    /// Another palette. With `.numbers` it must be long enough, otherwise the last dots would lose their colour.
    public mutating func take(_ c: Colours, _ s: Swap, _ stop: Flag? = nil) throws {
        switch s {
        case .numbers:
            guard c.list.count >= (uses().lastIndex { $0 > 0 } ?? 0) else { throw Trouble("This palette has only \(c.list.count) colours, and the picture uses higher numbers. Choose the closest colours instead.") }
            colours = c
        case .closest:
            let old = colours
            try renumber((0...Limits.colours).map { $0 == 0 || $0 > old.list.count ? 0 : c.closest(old.list[$0 - 1]) }, c.list, stop)
            colours.name = c.name
        }
    }

    // MARK: Tile set

    public mutating func setTiles(_ t: TileSet?) { tiles = t }
    public mutating func startTiles(_ w: Int, _ h: Int) { tiles = TileSet(w, h, []) }
    /// Cuts the layer into tiles and makes a map of it. With a tile set already there, its size is used and it grows.
    public mutating func cutLayer(_ w: Int, _ h: Int, turns: Bool) throws {
        guard !current.isTiles else { return }
        let (w, h) = tiles.map { ($0.width, $0.height) } ?? (w, h)
        let r = try TileSet.cut(cels[layer], width, height, tile: w, h, turns: turns, start: tiles?.tiles ?? [])
        tiles = r.set; cels[layer] = r.maps; layers[layer].isTiles = true
    }
    /// The map as plain dots.
    public mutating func layerToDots() { guard current.isTiles else { return }; cels[layer] = times.indices.map { dots(layer, $0) }; layers[layer].isTiles = false }
    /// How often a tile stands on a map.
    public func uses(tile n: Int) -> Int {
        var seen = Set<ObjectIdentifier>(), c = 0
        for (l, k) in layers.enumerated() where k.isTiles { for case let s? in cels[l] where seen.insert(ObjectIdentifier(s)).inserted { c += s.flat().reduce(0) { $0 + (Place(raw: $1).tile == n ? 1 : 0) } } }
        return c
    }
    public mutating func addTile(_ c: [UInt16]? = nil) throws {
        guard let t = tiles else { return }
        guard t.tiles.count < Limits.tiles else { throw Trouble("A tile set has room for \(Limits.tiles) tiles.") }
        tiles = t.with(t.tiles + [Tile(c ?? Array(repeating: 0, count: t.width * t.height))])
    }
    /// Places that showed it become empty; the others keep their tiles.
    public mutating func removeTile(_ n: Int) throws {
        guard let t = tiles, (1...max(1, t.tiles.count)).contains(n), !t.tiles.isEmpty else { return }
        var list = t.tiles
        list.remove(at: n - 1)
        tiles = t.with(list)
        try mapSheets(nil, { $0.isTiles }) { s, _ in Sheet.make(s.width, s.height, s.flat().map { v in let p = Place(raw: v); return p.tile == n ? 0 : p.tile > n ? Place(p.tile - 1, p.lies).raw : v }, like: s) }
    }

    static func isSame(_ a: Sprite, _ b: Sprite) -> Bool {
        a.width == b.width && a.height == b.height && a.colours == b.colours && a.layers == b.layers && a.times == b.times && a.parts == b.parts && a.lost == b.lost
            && a.tiles?.width == b.tiles?.width && a.tiles?.height == b.tiles?.height && a.tiles?.tiles.count == b.tiles?.tiles.count
            && zip(a.tiles?.tiles ?? [], b.tiles?.tiles ?? []).allSatisfy { $0 === $1 || $0.cells == $1.cells }
            && Sheet.isSame(a.choice, b.choice) && a.cels.count == b.cels.count && zip(a.cels, b.cels).allSatisfy { $0.count == $1.count && zip($0, $1).allSatisfy { Sheet.isSame($0, $1) } }
    }
}
