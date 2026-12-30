import Foundation

/// 64 × 64 numbers that never change.
public final class Block: Sendable {
    public static let side = 64, count = 64 * 64
    enum Form: Sendable { case one(UInt16), four(table: [UInt16], [UInt8]), eight([UInt8]), sixteen([UInt16]) }
    let form: Form
    let id = Number.next()
    let bytes: Int

    init(_ f: Form) {
        form = f
        bytes = switch f { case .one: 96; case .four(let t, let d): 160 + t.count * 2 + d.count; case .eight(let d): 128 + d.count; case .sixteen(let d): 128 + d.count * 2 }
        Self.tally(bytes)
    }
    deinit { Self.tally(-bytes) }

    /// Nil when all are 0.
    static func pack(_ p: UnsafePointer<UInt16>) -> Block? {
        var table: [UInt16] = [p[0]], top = p[0]
        table.reserveCapacity(17)
        var last = p[0]
        for i in 1..<count where p[i] != last {
            last = p[i]
            top = max(top, last)
            if table.count <= 16, !table.contains(last) { table.append(last) }
        }
        if table.count == 1 { return last == 0 ? nil : Block(.one(last)) }
        if table.count <= 16 {
            var d = [UInt8](repeating: 0, count: count / 2)
            var seen = table[0], place: UInt8 = 0
            for i in 0..<count {
                if p[i] != seen { seen = p[i]; place = UInt8(table.firstIndex(of: seen)!) }
                d[i >> 1] |= i & 1 == 0 ? place : place << 4
            }
            return Block(.four(table: table, d))
        }
        if top < 256 { return Block(.eight((0..<count).map { UInt8(p[$0]) })) }
        return Block(.sixteen(Array(UnsafeBufferPointer(start: p, count: count))))
    }
    /// Lays its numbers down, `wide` numbers for each row and `high` rows, with `stride` from row to row.
    func write(_ out: UnsafeMutablePointer<UInt16>, stride: Int, wide: Int = side, high: Int = side) {
        for y in 0..<high {
            let o = out + y * stride, s = y * Self.side
            switch form {
            case .one(let v): for x in 0..<wide { o[x] = v }
            case .four(let t, let d): t.withUnsafeBufferPointer { t in d.withUnsafeBufferPointer { d in for x in 0..<wide { let b = d[(s + x) >> 1]; o[x] = t[Int(x & 1 == 0 ? b & 15 : b >> 4)] } } }
            case .eight(let d): d.withUnsafeBufferPointer { d in for x in 0..<wide { o[x] = UInt16(d[s + x]) } }
            case .sixteen(let d): d.withUnsafeBufferPointer { d in for x in 0..<wide { o[x] = d[s + x] } }
            }
        }
    }
    func value(_ i: Int) -> UInt16 {
        switch form {
        case .one(let v): v
        case .four(let t, let d): t[Int(i & 1 == 0 ? d[i >> 1] & 15 : d[i >> 1] >> 4)]
        case .eight(let d): UInt16(d[i])
        case .sixteen(let d): d[i]
        }
    }
    func isSame(_ p: UnsafePointer<UInt16>, stride: Int, wide: Int, high: Int) -> Bool {
        withUnsafeTemporaryAllocation(of: UInt16.self, capacity: Self.count) { t in
            write(t.baseAddress!, stride: Self.side)
            for y in 0..<high where memcmp(t.baseAddress! + y * Self.side, p + y * stride, wide * 2) != 0 { return false }
            return true
        }
    }

    // All blocks together, for the limit of memory
    private static let turn = NSLock()
    nonisolated(unsafe) private static var total = 0
    private static func tally(_ n: Int) { turn.withLock { total += n } }
    public static var living: Int { turn.withLock { total } }
}

/// The numbers of one picture, or of one map of tiles. It never changes; a changed picture is another sheet that shares the blocks that stayed.
public final class Sheet: Sendable {
    public let id = Number.next()
    public let width: Int, height: Int
    let across: Int, blocks: [Block?]

    init(_ w: Int, _ h: Int, blocks b: [Block?]) {
        width = w; height = h; across = Self.across(w); blocks = b
        precondition(b.count == across * Self.across(h))
    }
    static func across(_ w: Int) -> Int { (w + Block.side - 1) / Block.side }

    /// Nil when everything is clear. Blocks that are as in `old` are taken from there; outside `dirty` nothing may differ from it.
    public static func make(_ w: Int, _ h: Int, _ cells: [UInt16], like old: Sheet? = nil, dirty: Box? = nil) -> Sheet? {
        precondition(cells.count == w * h)
        let across = across(w), down = Self.across(h), old = old.flatMap { $0.width == w && $0.height == h ? $0 : nil }
        var blocks = old?.blocks ?? Array(repeating: nil, count: across * down), isOther = old == nil
        cells.withUnsafeBufferPointer { c in
            withUnsafeTemporaryAllocation(of: UInt16.self, capacity: Block.count) { t in
                for by in 0..<down { for bx in 0..<across {
                    let x = bx * Block.side, y = by * Block.side, i = by * across + bx
                    if let dirty, dirty.meet(Box(x, y, x + Block.side, y + Block.side)).isEmpty { continue }
                    let wide = min(Block.side, w - x), high = min(Block.side, h - y), from = c.baseAddress! + y * w + x
                    if let b = blocks[i], b.isSame(from, stride: w, wide: wide, high: high) { continue }
                    if wide < Block.side || high < Block.side { t.initialize(repeating: 0) }
                    for r in 0..<high { memcpy(t.baseAddress! + r * Block.side, from + r * w, wide * 2) }
                    let n = Block.pack(t.baseAddress!)
                    if n == nil, blocks[i] == nil { continue }
                    blocks[i] = n; isOther = true
                } }
            }
        }
        if !isOther { return old }
        return blocks.allSatisfy { $0 == nil } ? nil : Sheet(w, h, blocks: blocks)
    }
    public func flat() -> [UInt16] {
        Array(unsafeUninitializedCapacity: width * height) { out, n in
            out.initialize(repeating: 0)
            for (i, b) in blocks.enumerated() {
                guard let b else { continue }
                let x = i % across * Block.side, y = i / across * Block.side
                b.write(out.baseAddress! + y * width + x, stride: width, wide: min(Block.side, width - x), high: min(Block.side, height - y))
            }
            n = width * height
        }
    }
    public subscript(_ x: Int, _ y: Int) -> UInt16 {
        guard x >= 0, y >= 0, x < width, y < height else { return 0 }
        return blocks[y / Block.side * across + x / Block.side]?.value(y % Block.side * Block.side + x % Block.side) ?? 0
    }
    /// The smallest box around all that is not 0.
    public var used: Box {
        var b = Box.none
        withUnsafeTemporaryAllocation(of: UInt16.self, capacity: Block.count) { t in
            for (i, k) in blocks.enumerated() {
                guard let k else { continue }
                let x = i % across * Block.side, y = i / across * Block.side
                k.write(t.baseAddress!, stride: Block.side)
                for r in 0..<min(Block.side, height - y) {
                    let row = t.baseAddress! + r * Block.side, n = min(Block.side, width - x)
                    guard let first = (0..<n).first(where: { row[$0] != 0 }), let last = (0..<n).last(where: { row[$0] != 0 }) else { continue }
                    b = b.join(Box(x + first, y + r, x + last + 1, y + r + 1))
                }
            }
        }
        return b
    }
    /// Other numbers for the same places.
    func map(_ table: [UInt16]) -> Sheet? {
        if !flat().contains(where: { table[Int($0)] != $0 }) { return self }
        return Sheet.make(width, height, flat().map { table[Int($0)] }, like: self)
    }
    static func isSame(_ a: Sheet?, _ b: Sheet?) -> Bool {
        if a === b { return true }
        guard let a, let b, a.width == b.width, a.height == b.height else { return false }
        return zip(a.blocks, b.blocks).allSatisfy { $0 === $1 } || a.flat() == b.flat()
    }
}
