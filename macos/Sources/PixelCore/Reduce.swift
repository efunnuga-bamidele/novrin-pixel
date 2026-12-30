import Foundation

/// How a picture with many colours gets a palette.
public struct Reduction: Equatable, Sendable, Codable {
    /// A new palette with at most this many colours, or this one.
    public enum Aim: Equatable, Sendable, Codable { case new(Int), these([Colour]) }
    public var aim: Aim
    /// Ordered dots between neighbouring colours.
    public var hasDots = false
    public init(_ a: Aim, hasDots: Bool = false) { aim = a; self.hasDots = hasDots }
}

/// Counts the different colours of pictures. Up to a limit exactly, beyond it in groups of similar ones.
struct Counter {
    /// By `Colour.bits`; clear dots are not counted.
    private(set) var exact: [UInt32: Int] = [:]
    private(set) var order: [UInt32] = []
    /// More different ones than are counted.
    private(set) var isOver = false
    /// For each group: how many dots, and the sums of their numbers.
    private var groups: [UInt32: (n: Int, r: Int, g: Int, b: Int, a: Int)] = [:]
    static let most = 65_536

    mutating func add(_ dots: [UInt32]) {
        var last: UInt32 = 0, run = 0
        func group(_ v: UInt32) -> UInt32 { (v >> 3 & 31) | (v >> 11 & 31) << 5 | (v >> 19 & 31) << 10 | (v >> 29) << 15 }
        func put(_ v: UInt32, _ n: Int, _ me: inout Counter) {
            if v >> 24 == 0 || n == 0 { return }
            if !me.isOver {
                if let c = me.exact[v] { me.exact[v] = c + n } else if me.exact.count < Self.most { me.exact[v] = n; me.order.append(v) } else { me.isOver = true }
            }
            var g = me.groups[group(v)] ?? (0, 0, 0, 0, 0)
            g.n += n; g.r += Int(v & 255) * n; g.g += Int(v >> 8 & 255) * n; g.b += Int(v >> 16 & 255) * n; g.a += Int(v >> 24) * n
            me.groups[group(v)] = g
        }
        for v in dots { if v == last { run += 1 } else { put(last, run, &self); last = v; run = 1 } }
        put(last, run, &self)
    }
    /// The same for a colour whose number is known already.
    mutating func add(_ c: Colour, _ n: Int) { if n > 0, c.a > 0 { if exact[c.bits] == nil { order.append(c.bits) }; exact[c.bits, default: 0] += n } }
    var count: Int { order.count }
    /// All colours in the order in which they were first seen, when they fit into a palette.
    var palette: [Colour]? { !isOver && order.count <= Limits.colours ? order.map { Colour(bits: $0) } : nil }

    /// At most `n` colours that come close to all of them.
    func reduced(to n: Int) -> [Colour] {
        if let p = palette, p.count <= n { return p }
        // Few colours are looked at one by one, many in groups
        let few = !isOver && order.count <= 8_192
        var all: [(p: SIMD4<Float>, n: Float)] = few ? order.map { (Colour(bits: $0).lab, Float(exact[$0]!)) }
            : groups.sorted { $0.key < $1.key }.map { _, g in (Colour(UInt8(g.r / g.n), UInt8(g.g / g.n), UInt8(g.b / g.n), UInt8(max(1, g.a / g.n))).lab, Float(g.n)) }
        // Median cut: the group that is spread most is cut in two at its middle
        struct Part { var r: Range<Int>, middle: SIMD4<Float>, axis: Int, spread: Float }
        func part(_ r: Range<Int>) -> Part {
            var sum = SIMD4<Float>(repeating: 0), n: Float = 0
            for i in r { sum += all[i].p * all[i].n; n += all[i].n }
            let m = sum / n
            var v = SIMD4<Float>(repeating: 0)
            for i in r { let d = all[i].p - m; v += d * d * all[i].n }
            let axis = (0..<4).max { v[$0] < v[$1] }!
            return Part(r: r, middle: m, axis: axis, spread: r.count < 2 ? 0 : v[axis])
        }
        var parts = [part(0..<all.count)]
        while parts.count < n {
            let k = parts.indices.max { parts[$0].spread < parts[$1].spread }!
            let p = parts[k]
            guard p.spread > 0 else { break }
            all[p.r].sort { $0.p[p.axis] < $1.p[p.axis] }
            var cut = p.r.lowerBound + 1
            while cut < p.r.upperBound - 1, all[cut].p[p.axis] <= p.middle[p.axis] { cut += 1 }
            parts[k] = part(p.r.lowerBound..<cut)
            parts.append(part(cut..<p.r.upperBound))
        }
        // Each colour then moves to the middle of the dots that are closest to it
        var middles = parts.map(\.middle)
        for _ in 0..<6 {
            var sums = [SIMD4<Float>](repeating: .zero, count: middles.count), ns = [Float](repeating: 0, count: middles.count)
            for e in all {
                var best = 0, least = Float.infinity
                for (i, m) in middles.enumerated() { let d = Colours.distance(e.p, m); if d < least { least = d; best = i } }
                sums[best] += e.p * e.n; ns[best] += e.n
            }
            for i in middles.indices where ns[i] > 0 { middles[i] = sums[i] / ns[i] }
        }
        var seen = Set<Colour>()
        return middles.sorted { $0.x < $1.x }.map { Colour(lab: $0) }.filter { seen.insert($0).inserted }
    }
}

/// Gives every dot the number of a colour of a palette.
struct Matcher {
    let list: [Colour]
    private let labs: [SIMD4<Float>], places: [UInt32: UInt16], hasDots: Bool
    private var known: [UInt32: UInt16] = [:]
    /// The usual distance between neighbouring colours: so far the ordered dots reach.
    private let reach: Float

    init(_ c: [Colour], hasDots: Bool = false) {
        list = c; labs = c.map(\.lab); self.hasDots = hasDots
        places = Dictionary(c.enumerated().map { ($1.bits, UInt16($0 + 1)) }, uniquingKeysWith: { a, _ in a })
        let l = labs.map(\.x).sorted(), gaps = zip(l.dropFirst(), l).map { $0 - $1 }.filter { $0 > 0.004 }.sorted()
        reach = gaps.isEmpty ? 0 : min(0.24, gaps[gaps.count / 2] * 1.5)
    }
    private func search(_ p: SIMD4<Float>) -> UInt16 {
        var best: UInt16 = 0, least = Float.infinity
        for i in labs.indices { let d = Colours.distance(p, labs[i]); if d < least { least = d; best = UInt16(i + 1) } }
        return best
    }
    /// A colour that is in the palette is always kept, also with ordered dots.
    mutating func number(_ v: UInt32, _ x: Int, _ y: Int) -> UInt16 {
        if v >> 24 == 0 { return 0 }
        if let e = places[v] { return e }
        if hasDots, reach > 0 {
            let t = Pattern.at(x, y, 4, Pattern.all[4]!), key = v & 0xFEFE_FEFE
            // Sixteen shades of each colour, remembered under the bits that were left free
            let k = UInt32(t * 16), slot = key | (k & 1) | (k >> 1 & 1) << 8 | (k >> 2 & 1) << 16 | (k >> 3 & 1) << 24
            if let n = known[slot] { return n }
            var p = Colour(bits: v).lab
            p.x += (t - 0.5) * reach
            let n = search(p)
            if known.count > 1 << 20 { known = [:] }
            known[slot] = n
            return n
        }
        if let n = known[v] { return n }
        let n = search(Colour(bits: v).lab)
        if known.count > 1 << 20 { known = [:] }
        known[v] = n
        return n
    }
    mutating func numbers(_ d: [UInt32], _ w: Int) -> [UInt16] {
        var last: UInt32 = 0, value: UInt16 = 0
        return Array(unsafeUninitializedCapacity: d.count) { o, n in
            for (i, v) in d.enumerated() { if v != last || (hasDots && value != 0) { last = v; value = number(v, i % w, i / w) }; o[i] = value }
            n = d.count
        }
    }
}

extension Sprite {
    /// A palette of at most `n` colours for the whole sprite. Every dot gets the closest one.
    public mutating func fewer(_ n: Int, _ stop: Flag? = nil) throws {
        var c = Counter()
        for (i, k) in uses().enumerated() where i > 0 && i <= colours.list.count { c.add(colours.list[i - 1], k) }
        let list = c.reduced(to: min(max(n, 1), Limits.colours))
        if !list.isEmpty { try take(Colours(colours.name, list), .closest, stop) }
    }
    /// The layer becomes one with the layer below. What is seen stays the same as long as the palette has room for the colours that arise.
    @discardableResult public mutating func mergeDown(_ stop: Flag? = nil) throws -> (added: Int, changed: Int) {
        guard layer > 0 else { throw Trouble("There is no layer below.") }
        let a = layer, b = layer - 1
        if layers[b].isTiles { throw Trouble("“\(layers[b].name)” is a tile layer. Make dots of it first.") }
        var s = self, added = 0, changed = 0, last: (Sheet?, Sheet?, Sheet?)?
        // Full colours only cover each other, and the numbers can stay
        let isPlain = layers[a].strength == 100 && layers[b].strength == 100 && colours.list.allSatisfy { $0.a == 255 }
        for f in times.indices {
            if stop?.isSet == true { throw Trouble.stopped }
            let top = dots(a, f), under = cels[b][f]
            if let l = last, l.0 === top, l.1 === under { s.cels[b][f] = l.2; continue }
            var r = under
            if isPlain, let top { r = under.map { u in Sheet.make(width, height, zip(top.flat(), u.flat()).map { $0 == 0 ? $1 : $0 }, like: u) } ?? top }
            else if !isPlain {
                var t = self
                t.layers[a].isVisible = true; t.layers[b].isVisible = true
                let n = s.numbers(t.image(f, only: [a, b]))
                added += n.added; changed += n.changed
                r = Sheet.make(width, height, n.cells, like: under)
            }
            s.cels[b][f] = r; last = (top, under, r)
        }
        s.layers[b].strength = 100
        s.layers.remove(at: a); s.cels.remove(at: a); s.layer = b
        self = s
        return (added, changed)
    }
}
