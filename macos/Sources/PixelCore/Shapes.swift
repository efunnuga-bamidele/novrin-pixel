import Foundation

/// Lines and areas as lists of whole dots.
public enum Shapes {
    /// Bresenham: one dot for each step along the longer side, both ends included. The same dots from both ends.
    public static func line(_ a: Dot, _ b: Dot) -> [Dot] {
        // Always worked out from the same end, so there and back is one line
        let isBack = (b.x, b.y) < (a.x, a.y), p = isBack ? b : a, q = isBack ? a : b
        let dx = abs(q.x - p.x), dy = abs(q.y - p.y), sx = p.x < q.x ? 1 : -1, sy = p.y < q.y ? 1 : -1
        var x = p.x, y = p.y, e = dx - dy, out: [Dot] = []
        out.reserveCapacity(max(dx, dy) + 1)
        while true {
            out.append(Dot(x, y))
            if x == q.x, y == q.y { break }
            let e2 = 2 * e
            if e2 > -dy { e -= dy; x += sx }
            if e2 < dx { e += dx; y += sy }
        }
        return isBack ? out.reversed() : out
    }
    /// The end of a line that runs flat, upright, one to one, or one to two.
    public static func even(_ a: Dot, _ b: Dot) -> Dot {
        let dx = b.x - a.x, dy = b.y - a.y, ax = abs(dx), ay = abs(dy), sx = dx < 0 ? -1 : 1, sy = dy < 0 ? -1 : 1
        if ax == 0 || ay == 0 { return b }
        let long = max(ax, ay), t = Double(min(ax, ay)) / Double(long)
        if t < 0.25 { return ax > ay ? Dot(b.x, a.y) : Dot(a.x, b.y) }
        if t < 0.75 { let n = (long + 1) / 2; return ax > ay ? Dot(a.x + sx * (2 * n - 1), a.y + sy * (n - 1)) : Dot(a.x + sx * (n - 1), a.y + sy * (2 * n - 1)) }
        return Dot(a.x + sx * long, a.y + sy * long)
    }
    /// The other corner so that both sides are equal.
    public static func square(_ a: Dot, _ b: Dot) -> Dot {
        let n = max(abs(b.x - a.x), abs(b.y - a.y))
        return Dot(a.x + (b.x < a.x ? -n : n), a.y + (b.y < a.y ? -n : n))
    }

    /// For each row of a box of `w` × `h` dots the first dot of the ellipse in it; it ends as far from the other side.
    /// A dot belongs to the ellipse when its middle lies inside or on the rim.
    static func ellipse(_ w: Int, _ h: Int) -> [Int] {
        var x = (w - 1) / 2
        // From the middle row outwards the rows get shorter; the upper half is enough
        var half = [Int](repeating: 0, count: (h + 1) / 2)
        for y in stride(from: (h - 1) / 2, through: 0, by: -1) {
            let dy = 2 * y + 1 - h
            func isIn(_ x: Int) -> Bool { let dx = 2 * x + 1 - w; return dx * dx * h * h + dy * dy * w * w <= w * w * h * h }
            if y == (h - 1) / 2 { while x > 0, isIn(x - 1) { x -= 1 } } else { while x < (w - 1) / 2, !isIn(x) { x += 1 } }
            half[y] = x
        }
        // The middle reaches both sides, as the middle columns reach top and bottom: a flat ellipse still fills its box
        half[half.count - 1] = 0
        return (0..<h).map { half[min($0, h - 1 - $0)] }
    }
    /// Calls `f` for each dot of the outline or the area.
    public static func ellipse(_ b: Box, isFilled: Bool, _ f: (Int, Int) -> Void) {
        let w = b.width, h = b.height
        guard w > 0, h > 0 else { return }
        let first = ellipse(w, h)
        for y in 0..<h {
            let a = first[y], z = w - 1 - a
            // The middle of the row is inside; dots that have a row beside them which does not reach so far are rim
            let up = y > 0 ? first[y - 1] : w, down = y < h - 1 ? first[y + 1] : w, inner = max(up, down)
            for x in a...max(a, z) where isFilled || x == a || x == z || x < inner || x > w - 1 - inner { f(b.x0 + x, b.y0 + y) }
        }
    }
    public static func box(_ b: Box, isFilled: Bool, _ f: (Int, Int) -> Void) {
        guard !b.isEmpty else { return }
        for y in b.y0..<b.y1 {
            if isFilled || y == b.y0 || y == b.y1 - 1 { for x in b.x0..<b.x1 { f(x, y) } } else { f(b.x0, y); if b.x1 - 1 > b.x0 { f(b.x1 - 1, y) } }
        }
    }
    /// The dots inside a drawn line that closes itself. The dots of the line itself belong to it.
    public static func lasso(_ l: [Dot], _ w: Int, _ h: Int) -> [UInt16] {
        var m = [UInt16](repeating: 0, count: w * h)
        guard let first = l.first else { return m }
        let l = l + [first]
        for y in 0..<h {
            // Where the edges cross the middle of the row, seen from the middles of the dots
            var cuts: [Double] = []
            for (a, b) in zip(l, l.dropFirst()) where (a.y <= y) != (b.y <= y) { cuts.append(Double(a.x) + (Double(y) - Double(a.y)) * Double(b.x - a.x) / Double(b.y - a.y)) }
            cuts.sort()
            for i in stride(from: 0, to: cuts.count - 1, by: 2) {
                let x0 = max(0, Int(cuts[i].rounded(.up))), x1 = min(w - 1, Int(cuts[i + 1].rounded(.down)))
                if x0 <= x1 { for x in x0...x1 { m[y * w + x] = 1 } }
            }
        }
        for (a, b) in zip(l, l.dropFirst()) { for p in line(a, b) where p.x >= 0 && p.y >= 0 && p.x < w && p.y < h { m[p.y * w + p.x] = 1 } }
        return m
    }

    /// All dots that hang together with the one at `p` (four sides) and have the same value, as 1; or all with this value.
    public static func area<T: Equatable>(_ c: [T], _ w: Int, _ h: Int, _ p: Dot, isJoined: Bool) -> [UInt16] {
        var m = [UInt16](repeating: 0, count: w * h)
        guard p.x >= 0, p.y >= 0, p.x < w, p.y < h else { return m }
        let v = c[p.y * w + p.x]
        c.withUnsafeBufferPointer { c in m.withUnsafeMutableBufferPointer { m in
            if !isJoined { for i in 0..<w * h where c[i] == v { m[i] = 1 }; return }
            // Whole runs of a row at a time
            var todo = [p]
            while let q = todo.popLast() {
                let row = q.y * w
                if m[row + q.x] != 0 { continue }
                var a = q.x, b = q.x
                while a > 0, m[row + a - 1] == 0, c[row + a - 1] == v { a -= 1 }
                while b < w - 1, m[row + b + 1] == 0, c[row + b + 1] == v { b += 1 }
                for x in a...b { m[row + x] = 1 }
                for y in [q.y - 1, q.y + 1] where y >= 0 && y < h {
                    var isRun = false
                    for x in a...b { let i = y * w + x; if m[i] == 0, c[i] == v { if !isRun { todo.append(Dot(x, y)); isRun = true } } else { isRun = false } }
                }
            }
        } }
        return m
    }
}

/// The threshold patterns for ordered dots, from 0 to below 1. `n` is 2, 4 or 8; 0 gives plain steps.
public enum Pattern {
    static let all: [Int: [Float]] = Dictionary(uniqueKeysWithValues: [2, 4, 8].map { n in
        (n, (0..<n * n).map { i in
            var x = i % n, y = i / n, v = 0, k = n * n / 4
            // Each halving of the square adds one step of the pattern 0 2 / 3 1
            var s = 1
            while k > 0 { v += [[0, 2], [3, 1]][y & 1][x & 1] * k; x >>= 1; y >>= 1; k /= 4; s *= 2 }
            return (Float(v) + 0.5) / Float(n * n)
        })
    })
    @inline(__always) static func at(_ x: Int, _ y: Int, _ n: Int, _ p: [Float]) -> Float { p[(y & (n - 1)) * n + (x & (n - 1))] }
}
