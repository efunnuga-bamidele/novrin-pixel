import Foundation

/// How layers become one picture. Only whole numbers, so the same dots give the same colours everywhere.
public enum Blend {
    /// The colours of the palette with the strength of a layer, by number.
    static func table(_ c: Colours, _ strength: Int) -> [UInt32] {
        var t = [UInt32](repeating: 0, count: 512)
        for (i, k) in c.list.enumerated() where i < Limits.colours { t[i + 1] = strength >= 100 ? k.bits : Colour(k.r, k.g, k.b, UInt8((Int(k.a) * strength + 50) / 100)).bits }
        return t
    }
    /// `s` laid over `d`. On nothing it stays exactly as it is.
    @inline(__always) static func over(_ s: UInt32, _ d: UInt32) -> UInt32 {
        let a = s >> 24
        if a == 255 { return s }
        if a == 0 { return d }
        let e = d >> 24
        if e == 0 { return s }
        // The strength of both together, times 255
        let below = e * (255 - a), whole = a * 255 + below
        var o = ((whole + 127) / 255) << 24
        for k in stride(from: UInt32(0), through: 16, by: 8) { o |= ((((s >> k) & 255) * a * 255 + ((d >> k) & 255) * below + whole / 2) / whole) << k }
        return o
    }
}

/// One frame of a sprite as colours. Shows other frames and changed ones by blending only the blocks that differ.
public final class Canvas {
    public private(set) var width = 0, height = 0
    /// `Colour.bits` for each dot, row after row.
    public private(set) var dots: [UInt32] = []
    private var marks: [UInt64] = []
    public init() {}

    /// Something that takes the place of the picture in one layer while a tool works on it.
    public struct Live: Sendable { public let layer: Int, cells: [UInt16], fresh: Box; public init(layer: Int, cells: [UInt16], fresh: Box) { self.layer = layer; self.cells = cells; self.fresh = fresh } }
    /// Makes this frame visible. Gives back the numbers of the blocks that are different now.
    @discardableResult public func show(_ s: Sprite, frame f: Int, live: Live? = nil, only: Set<Int>? = nil) -> [Int] {
        if width != s.width || height != s.height { width = s.width; height = s.height; dots = Array(repeating: 0, count: width * height); marks = Array(repeating: .max, count: Sheet.across(width) * Sheet.across(height)) }
        let across = Sheet.across(width)
        var sheets: [(blocks: [Block?], table: [UInt32], isLive: Bool)] = [], look = Hasher()
        look.combine(s.colours.list)
        for (l, k) in s.layers.enumerated() where k.isVisible && k.strength > 0 && only?.contains(l) != false {
            let isLive = live?.layer == l
            guard isLive || s.cels[l][f] != nil else { continue }
            look.combine(l); look.combine(k.strength)
            sheets.append((isLive ? [] : s.dots(l, f)?.blocks ?? [], Blend.table(s.colours, k.strength), isLive))
        }
        let base = look.finalize()
        var todo: [Int] = []
        for i in marks.indices {
            var h = Hasher()
            h.combine(base)
            var isFresh = false
            for e in sheets {
                if e.isLive { h.combine(1); isFresh = !live!.fresh.meet(Box(i % across * Block.side, i / across * Block.side, (i % across + 1) * Block.side, (i / across + 1) * Block.side)).isEmpty } else { h.combine(e.blocks.isEmpty ? 0 : e.blocks[i]?.id ?? 0) }
            }
            let m = UInt64(bitPattern: Int64(h.finalize())) & ~1
            if isFresh || marks[i] != m { marks[i] = m; todo.append(i) }
        }
        let w = width, h = height, work = todo, all = sheets
        dots.withUnsafeMutableBufferPointer { out in
            nonisolated(unsafe) let out = out
            @Sendable func one(_ i: Int) {
                let x0 = i % across * Block.side, y0 = i / across * Block.side, wide = min(Block.side, w - x0), high = min(Block.side, h - y0)
                for y in 0..<high { (out.baseAddress! + (y0 + y) * w + x0).update(repeating: 0, count: wide) }
                withUnsafeTemporaryAllocation(of: UInt16.self, capacity: Block.count) { t in
                    for e in all {
                        if e.isLive { live!.cells.withUnsafeBufferPointer { c in for y in 0..<high { memcpy(t.baseAddress! + y * Block.side, c.baseAddress! + (y0 + y) * w + x0, wide * 2) } } }
                        else if e.blocks.isEmpty { continue }
                        else if let b = e.blocks[i] { b.write(t.baseAddress!, stride: Block.side) } else { continue }
                        e.table.withUnsafeBufferPointer { l in
                            for y in 0..<high {
                                let o = out.baseAddress! + (y0 + y) * w + x0, c = t.baseAddress! + y * Block.side
                                for x in 0..<wide { let s = l[Int(c[x] & 511)]; if s >> 24 == 255 { o[x] = s } else if s != 0 { o[x] = Blend.over(s, o[x]) } }
                            }
                        }
                    }
                }
            }
            if work.count * max(all.count, 1) > 24 { DispatchQueue.concurrentPerform(iterations: work.count) { one(work[$0]) } } else { work.forEach(one) }
        }
        return todo
    }
    public func box(of block: Int) -> Box { let a = Sheet.across(width), x = block % a * Block.side, y = block / a * Block.side; return Box(x, y, min(x + Block.side, width), min(y + Block.side, height)) }
}
extension Sprite {
    /// The colours of a run of numbers.
    public func bits(_ c: [UInt16]) -> [UInt32] { c.map { colours[$0].bits } }
    /// One frame, blended.
    public func image(_ f: Int, only: Set<Int>? = nil) -> [UInt32] { let c = Canvas(); c.show(self, frame: f, only: only); return c.dots }
    public func colour(at p: Dot, _ f: Int) -> Colour {
        guard box.contains(p) else { return .clear }
        var o: UInt32 = 0
        for (l, k) in layers.enumerated() where k.isVisible && k.strength > 0 { if let v = dots(l, f)?[p.x, p.y], v != 0 { o = Blend.over(Blend.table(colours, k.strength)[Int(v)], o) } }
        return Colour(bits: o)
    }
}

/// Frames before and after, pale and tinted, to draw between them.
public struct Onion: Equatable, Sendable, Codable {
    public var isOn = false, before = 1, after = 1, isTinted = true
    public init() {}
    /// Colours with the strength multiplied in, as the screen wants them.
    public func image(_ s: Sprite, _ f: Int) -> [UInt32] {
        var o = [UInt32](repeating: 0, count: s.count)
        var all: [(Int, Int, Bool)] = []
        for d in stride(from: 3, to: 0, by: -1) { if d <= before, f - d >= 0 { all.append((f - d, d, true)) }; if d <= after, f + d < s.times.count { all.append((f + d, d, false)) } }
        let c = Canvas()
        for (n, d, isBefore) in all {
            c.show(s, frame: n)
            let part = UInt32([110, 66, 38][d - 1]), tint: (UInt32, UInt32, UInt32) = isBefore ? (232, 64, 72) : (52, 110, 240)
            for i in o.indices {
                let v = c.dots[i], a = (v >> 24) * part / 255
                if a == 0 { continue }
                func mix(_ k: UInt32, _ t: UInt32) -> UInt32 { let x = (v >> k) & 255; return (isTinted ? (x * 2 + t * 3) / 5 : x) * a / 255 + ((o[i] >> k) & 255) * (255 - a) / 255 }
                o[i] = mix(0, tint.0) | mix(8, tint.1) << 8 | mix(16, tint.2) << 16 | (a + (o[i] >> 24) * (255 - a) / 255) << 24
            }
        }
        return o
    }
}
