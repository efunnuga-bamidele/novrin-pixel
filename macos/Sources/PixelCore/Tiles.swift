import Foundation

/// One tile. It never changes; a changed tile is another one in the same place of the set.
public final class Tile: Sendable {
    let id = Number.next()
    public let cells: [UInt16]
    init(_ c: [UInt16]) { cells = c }
    public var isEmpty: Bool { cells.allSatisfy { $0 == 0 } }
}

/// What stands at one place of a map: the number of a tile from 1, and how it lies. 0 is nothing.
public struct Place: Hashable, Sendable {
    public var raw: UInt16
    public init(raw: UInt16) { self.raw = raw }
    public init(_ tile: Int, _ lies: Lie = .plain) { raw = UInt16(tile) | lies.bits }
    public var tile: Int { Int(raw & 0xFFF) }
    public var lies: Lie { Lie(bits: raw) }

    /// Mirrored left and right, mirrored top and bottom, rows and columns exchanged. The exchange comes first when the tile is laid down.
    public struct Lie: Hashable, Sendable {
        public var across: Bool, down: Bool, turned: Bool
        public init(across: Bool = false, down: Bool = false, turned: Bool = false) { self.across = across; self.down = down; self.turned = turned }
        init(bits: UInt16) { self.init(across: bits & 0x1000 != 0, down: bits & 0x2000 != 0, turned: bits & 0x4000 != 0) }
        var bits: UInt16 { (across ? 0x1000 : 0) | (down ? 0x2000 : 0) | (turned ? 0x4000 : 0) }
        public static let plain = Lie()
        /// Which dot of the tile is seen at `x`, `y` of the place.
        @inline(__always) func from(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> (Int, Int) {
            let x = across ? w - 1 - x : x, y = down ? h - 1 - y : y
            return turned ? (y, x) : (x, y)
        }
        /// How it lies after what is seen was mirrored or turned as well.
        public func then(_ t: Turning) -> Lie {
            switch t {
            case .across: Lie(across: !across, down: down, turned: turned)
            case .down: Lie(across: across, down: !down, turned: turned)
            case .over: Lie(across: !across, down: !down, turned: turned)
            // A quarter to the right shows at (x, y) what was at (y, n - 1 - x)
            case .right: Lie(across: !down, down: across, turned: !turned)
            case .left: Lie(across: down, down: !across, turned: !turned)
            }
        }
    }
    func then(_ t: Turning) -> Place { tile == 0 ? self : Place(tile, lies.then(t)) }
}

public enum Turning: Sendable, CaseIterable { case left, right, over, across, down }

/// The tiles of a sprite, all of one size.
public final class TileSet: Sendable {
    public let id = Number.next()
    public let width: Int, height: Int, tiles: [Tile]
    public init(_ w: Int, _ h: Int, _ t: [Tile]) { width = w; height = h; tiles = t }
    public var isSquare: Bool { width == height }
    func with(_ t: [Tile]) -> TileSet { TileSet(width, height, t) }

    /// The dots of a map.
    func dots(_ map: Sheet, _ w: Int, _ h: Int) -> [UInt16] {
        var out = [UInt16](repeating: 0, count: w * h)
        let m = map.flat()
        out.withUnsafeMutableBufferPointer { o in
            for my in 0..<map.height { for mx in 0..<map.width {
                let p = Place(raw: m[my * map.width + mx])
                guard p.tile > 0, p.tile <= tiles.count else { continue }
                let l = p.lies, x0 = mx * width, y0 = my * height
                tiles[p.tile - 1].cells.withUnsafeBufferPointer { c in
                    for y in 0..<min(height, h - y0) { for x in 0..<min(width, w - x0) { let (u, v) = l.from(x, y, width, height); o[(y0 + y) * w + x0 + x] = c[v * width + u] } }
                }
            } }
        }
        return out
    }
    /// The dots of one tile as it lies.
    public func look(_ p: Place) -> [UInt16] {
        guard p.tile > 0, p.tile <= tiles.count else { return Array(repeating: 0, count: width * height) }
        let c = tiles[p.tile - 1].cells, l = p.lies
        return (0..<width * height).map { let (u, v) = l.from($0 % width, $0 / width, width, height); return c[v * width + u] }
    }

    /// Takes dots that were drawn over the map into the tiles. `old` and `new` are the whole layer before and after; only `box` may differ.
    /// Where a tile is seen several times and changed in more than one place, all changes count; for the same dot of the tile the last place wins.
    func absorb(_ map: [UInt16], _ mw: Int, _ old: [UInt16], _ new: [UInt16], _ w: Int, _ h: Int, _ box: Box) throws -> (set: TileSet, map: [UInt16]) {
        if box.isEmpty { return (self, map) }
        var map = map, changed: [Int: [UInt16]] = [:], tiles = tiles
        for my in box.y0 / height...(box.y1 - 1) / height { for mx in box.x0 / width...(box.x1 - 1) / width {
            let i = my * mw + mx, x0 = mx * width, y0 = my * height, here = Box(x0, y0, x0 + width, y0 + height).meet(box)
            var p = Place(raw: map[i])
            for y in here.y0..<here.y1 { for x in here.x0..<here.x1 where new[y * w + x] != old[y * w + x] {
                if p.tile == 0 {
                    guard tiles.count < Limits.tiles else { throw Trouble("A tile set has room for \(Limits.tiles) tiles.") }
                    tiles.append(Tile(Array(repeating: 0, count: width * height)))
                    p = Place(tiles.count); map[i] = p.raw
                }
                let (u, v) = p.lies.from(x - x0, y - y0, width, height)
                changed[p.tile - 1, default: tiles[p.tile - 1].cells][v * width + u] = new[y * w + x]
            } }
        } }
        for (k, c) in changed { tiles[k] = Tile(c) }
        return (with(tiles), map)
    }

    /// Cuts a layer of dots into tiles; the same ones once. With `turns`, also those that are only mirrored or turned.
    static func cut(_ sheets: [Sheet?], _ w: Int, _ h: Int, tile tw: Int, _ th: Int, turns: Bool, start: [Tile] = []) throws -> (set: TileSet, maps: [Sheet?]) {
        var tiles = start, known: [[UInt16]: UInt16] = [:]
        let lies: [Place.Lie] = !turns ? [.plain] : [false, true].flatMap { t in [false, true].flatMap { a in [false, true].map { Place.Lie(across: a, down: $0, turned: t) } } }.filter { !$0.turned || tw == th }
        func learn(_ c: [UInt16], _ n: Int) { let s = TileSet(tw, th, [Tile(c)]); for l in lies.reversed() { let k = s.look(Place(1, l)); if known[k] == nil || l == .plain { known[k] = Place(n, l).raw } } }
        for (i, t) in tiles.enumerated() where !t.isEmpty { learn(t.cells, i + 1) }
        let mw = (w + tw - 1) / tw, mh = (h + th - 1) / th
        var done: [ObjectIdentifier: Sheet?] = [:]
        let maps = try sheets.map { s -> Sheet? in
            guard let s else { return nil }
            if let d = done[ObjectIdentifier(s)] { return d }
            let f = s.flat()
            var m = [UInt16](repeating: 0, count: mw * mh)
            for my in 0..<mh { for mx in 0..<mw {
                var c = [UInt16](repeating: 0, count: tw * th), isEmpty = true
                for y in 0..<min(th, h - my * th) { for x in 0..<min(tw, w - mx * tw) { let v = f[(my * th + y) * w + mx * tw + x]; if v != 0 { c[y * tw + x] = v; isEmpty = false } } }
                if isEmpty { continue }
                if let k = known[c] { m[my * mw + mx] = k; continue }
                guard tiles.count < Limits.tiles else { throw Trouble("This would make more than \(Limits.tiles) different tiles. Larger tiles may help.") }
                tiles.append(Tile(c)); learn(c, tiles.count)
                m[my * mw + mx] = Place(tiles.count).raw
            } }
            let r = Sheet.make(mw, mh, m)
            done[ObjectIdentifier(s)] = .some(r)
            return r
        }
        return (TileSet(tw, th, tiles), maps)
    }
}

/// The dots of tile layers, worked out once and kept for a while.
final class TileLook: @unchecked Sendable {
    static let shared = TileLook()
    private struct Entry { var set: UInt64, w: Int, h: Int, sheet: Sheet?, used: UInt64 }
    private let turn = NSLock()
    private var all: [UInt64: Entry] = [:], clock: UInt64 = 0, last: Sheet?

    func sheet(_ map: Sheet?, _ s: TileSet?, _ w: Int, _ h: Int) -> Sheet? {
        guard let map, let s else { return nil }
        let (old, near) = turn.withLock { () -> (Entry?, Sheet?) in clock += 1; all[map.id]?.used = clock; return (all[map.id], last) }
        if let old, old.set == s.id, old.w == w, old.h == h { return old.sheet }
        // Blocks that look the same stay the same, so only what changed is drawn again
        let n = Sheet.make(w, h, s.dots(map, w, h), like: old?.sheet ?? near.flatMap { $0.width == w && $0.height == h ? $0 : nil })
        turn.withLock {
            last = n ?? last
            all[map.id] = Entry(set: s.id, w: w, h: h, sheet: n, used: clock)
            if all.count > 400 { let limit = all.values.map(\.used).sorted()[200]; all = all.filter { $0.value.used >= limit } }
        }
        return n
    }
}
