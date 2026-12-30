import Foundation
import Testing
@testable import PixelCore

@Suite struct DrawingTests {
    @Test func lines() {
        var d = Dice(1)
        for _ in 0..<4_000 {
            let a = Dot(d.int(-40...40), d.int(-40...40)), b = Dot(d.int(-40...40), d.int(-40...40)), l = Shapes.line(a, b)
            let dx = b.x - a.x, dy = b.y - a.y, n = max(abs(dx), abs(dy))
            #expect(l.count == n + 1 && l.first == a && l.last == b)
            // Second calculation: no dot is further than half a dot from the true line, measured along the shorter side
            for p in l { let off = n == 0 ? 0 : abs((p.x - a.x) * dy - (p.y - a.y) * dx) * 2; #expect(off <= n) }
            for (p, q) in zip(l, l.dropFirst()) { #expect(max(abs(p.x - q.x), abs(p.y - q.y)) == 1) }
            #expect(Shapes.line(b, a) == l.reversed())
        }
    }
    @Test func ellipses() {
        for w in 1...40 { for h in 1...40 {
            var got = [Int](repeating: 0, count: w * h), rim = got
            Shapes.ellipse(Box(0, 0, w, h), isFilled: true) { got[$1 * w + $0] += 1 }
            Shapes.ellipse(Box(0, 0, w, h), isFilled: false) { rim[$1 * w + $0] += 1 }
            // Second calculation: each dot by itself
            func isIn(_ x: Int, _ y: Int) -> Bool { if x < 0 || y < 0 || x >= w || y >= h { return false }; if x == w / 2 || x == (w - 1) / 2 || y == h / 2 || y == (h - 1) / 2 { return true }; let a = Double(2 * x + 1 - w) / Double(w), b = Double(2 * y + 1 - h) / Double(h); return a * a + b * b <= 1 + 1e-12 }
            for y in 0..<h { for x in 0..<w {
                #expect(got[y * w + x] == (isIn(x, y) ? 1 : 0), "\(w)x\(h) at \(x) \(y)")
                let isRim = isIn(x, y) && !(isIn(x - 1, y) && isIn(x + 1, y) && isIn(x, y - 1) && isIn(x, y + 1))
                #expect(rim[y * w + x] == (isRim ? 1 : 0), "rim \(w)x\(h) at \(x) \(y)")
            } }
        } }
    }
    @Test func boxes() {
        for w in 1...6 { for h in 1...6 {
            var n = [Dot: Int]()
            Shapes.box(Box(2, 3, 2 + w, 3 + h), isFilled: false) { n[Dot($0, $1), default: 0] += 1 }
            #expect(n.values.allSatisfy { $0 == 1 } && n.count == (w < 3 || h < 3 ? w * h : 2 * (w + h) - 4))
        } }
    }
    @Test func fills() {
        var d = Dice(2)
        for _ in 0..<300 {
            let w = d.int(1...40), h = d.int(1...40), c = (0..<w * h).map { _ in UInt16(d.int(0...1)) }, p = Dot(d.int(0...w - 1), d.int(0...h - 1))
            // Second calculation: spread again and again until nothing changes
            var m = [UInt16](repeating: 0, count: w * h), again = true
            m[p.y * w + p.x] = 1
            while again { again = false; for y in 0..<h { for x in 0..<w where m[y * w + x] == 0 && c[y * w + x] == c[p.y * w + p.x] {
                if (x > 0 && m[y * w + x - 1] == 1) || (x < w - 1 && m[y * w + x + 1] == 1) || (y > 0 && m[(y - 1) * w + x] == 1) || (y < h - 1 && m[(y + 1) * w + x] == 1) { m[y * w + x] = 1; again = true }
            } } }
            #expect(Shapes.area(c, w, h, p, isJoined: true) == m)
            #expect(Shapes.area(c, w, h, p, isJoined: false) == c.map { $0 == c[p.y * w + p.x] ? 1 : 0 })
        }
        #expect(Shapes.area([UInt16(1)], 1, 1, Dot(5, 5), isJoined: true) == [0])
    }
    @Test func lasso() {
        let m = Shapes.lasso([Dot(1, 1), Dot(6, 1), Dot(6, 6), Dot(1, 6)], 9, 9)
        for y in 0..<9 { for x in 0..<9 { #expect(m[y * 9 + x] == ((1...6).contains(x) && (1...6).contains(y) ? 1 : 0)) } }
        #expect(Shapes.lasso([Dot(-50, -50), Dot(50, -50), Dot(50, 50), Dot(-50, 50)], 4, 4) == Array(repeating: 1, count: 16))
        #expect(Shapes.lasso([], 2, 2) == [0, 0, 0, 0])
    }
    @Test func pattern() {
        for n in [2, 4, 8] { let p = Pattern.all[n]!; #expect(Set(p).count == n * n && p.min()! > 0 && p.max()! < 1) }
        #expect(Pattern.all[2]! == [0.125, 0.625, 0.875, 0.375])
    }
    @Test func cleanLines() {
        // A step like a stair of single dots: the corners go
        var s = Stroke(Draft(nil, 10, 10), .one, .value(3), isClean: true, at: Dot(1, 1))
        for p in [Dot(2, 1), Dot(2, 2), Dot(3, 2), Dot(3, 3)] { s.move(to: p) }
        #expect(drawn(s.draft) == [Dot(1, 1), Dot(2, 2), Dot(3, 3)])
        var t = Stroke(Draft(nil, 10, 10), .one, .value(3), isClean: false, at: Dot(1, 1))
        for p in [Dot(2, 1), Dot(2, 2)] { t.move(to: p) }
        #expect(drawn(t.draft) == [Dot(1, 1), Dot(2, 1), Dot(2, 2)])
        // With random ways: what is left hangs together over corners, and no dot outside the way is touched
        var d = Dice(3)
        for _ in 0..<200 {
            let old = cells(400, 5, &d), sheet = Sheet.make(20, 20, old), m = Mirrors(x2: d.chance(2) ? 19 : nil, y2: d.chance(3) ? 18 : nil)
            var s = Stroke(Draft(sheet, 20, 20), .one, .value(9), m, isClean: true, at: Dot(5, 5)), p = Dot(5, 5), way = [p]
            for _ in 0..<30 { p = d.chance(2) ? Dot(p.x + d.int(-1...1), p.y) : Dot(p.x, p.y + d.int(-1...1)); s.move(to: p); way.append(p) }
            var may = Set<Dot>()
            for q in way { s.draft.places(q.x, q.y, m) { x, y, _, _ in may.insert(Dot(x, y)) } }
            for y in 0..<20 { for x in 0..<20 { let v = s.draft.cells[y * 20 + x]; #expect(v == old[y * 20 + x] || (v == 9 && may.contains(Dot(x, y)))) } }
            #expect(way.last.map { $0.x < 0 || $0.y < 0 || $0.x > 19 || $0.y > 19 || s.draft.cells[$0.y * 20 + $0.x] == 9 } == true)
        }
    }
    private func drawn(_ d: Draft) -> Set<Dot> { Set(d.cells.indices.filter { d.cells[$0] != 0 }.map { Dot($0 % d.width, $0 / d.width) }) }
    @Test func mirrorsAndMask() {
        var mask = [UInt16](repeating: 0, count: 100)
        for i in 0..<50 { mask[i] = 1 }
        var s = Stroke(Draft(nil, 10, 10, mask: Sheet.make(10, 10, mask)), Tip(.square, 1), .value(2), Mirrors(x2: 9, y2: 9), isClean: false, at: Dot(1, 1))
        s.move(to: Dot(3, 1))
        #expect(drawn(s.draft) == [Dot(1, 1), Dot(2, 1), Dot(3, 1), Dot(8, 1), Dot(7, 1), Dot(6, 1)])
    }
    /// Thick lines are the same as a stamp at every dot.
    @Test func tracing() {
        var d = Dice(8)
        for _ in 0..<300 {
            let w = d.int(1...50), h = d.int(1...50), old = Sheet.make(w, h, cells(w * h, 5, &d)), t = Tip(d.chance(2) ? .square : .round, d.int(1...12))
            let m = Mirrors(x2: d.chance(2) ? d.int(-5...100) : nil, y2: d.chance(2) ? d.int(-5...100) : nil), way = Shapes.line(Dot(d.int(-20...60), d.int(-20...60)), Dot(d.int(-20...60), d.int(-20...60)))
            let ink: Ink = d.chance(2) ? .value(7) : .shade([1, 2, 3], by: 1)
            var a = Draft(old, w, h), b = a
            a.trace(way, t, ink, m)
            for p in way { b.stamp(p, t, ink, m) }
            #expect(a.cells == b.cells)
        }
    }
    @Test func shading() {
        let old: [UInt16] = [1, 2, 3, 4, 9]
        var s = Stroke(Draft(Sheet.make(5, 1, old), 5, 1), .one, .shade([1, 2, 3], by: 1), isClean: false, at: Dot(0, 0))
        s.move(to: Dot(4, 0)); s.move(to: Dot(0, 0)); s.move(to: Dot(4, 0))
        #expect(s.draft.cells == [2, 3, 3, 4, 9])
        var t = Stroke(Draft(Sheet.make(5, 1, old), 5, 1), Tip(.square, 3), .shade([1, 2, 3], by: -1), isClean: false, at: Dot(0, 0))
        t.move(to: Dot(4, 0))
        #expect(t.draft.cells == [1, 1, 2, 4, 9])
    }
    @Test func gradients() {
        var a = Draft(nil, 64, 16)
        a.gradient(Dot(0, 0), Dot(63, 0), [1, 2, 3, 4], .straight, pattern: 0)
        #expect((0..<4).allSatisfy { i in (0..<16).allSatisfy { a.cells[$0 * 64 + i * 16 + 8] == UInt16(i + 1) } })
        for n in [2, 4, 8] {
            a.reset(); a.gradient(Dot(0, 0), Dot(63, 0), [1, 2], .straight, pattern: n)
            #expect(Set(a.cells) == [1, 2])
            // Half way there are as many dots of one colour as of the other
            var mid = 0
            for y in 0..<16 { for x in 28..<36 where a.cells[y * 64 + x] == 2 { mid += 1 } }
            #expect((52...76).contains(mid))
        }
        a.reset()
        #expect(a.cells.allSatisfy { $0 == 0 } && !a.isChanged)
    }
    @Test func even() {
        #expect(Shapes.even(Dot(0, 0), Dot(10, 1)) == Dot(10, 0) && Shapes.even(Dot(0, 0), Dot(1, -10)) == Dot(0, -10) && Shapes.even(Dot(0, 0), Dot(-9, 10)) == Dot(-10, 10))
        let l = Shapes.line(Dot(0, 0), Shapes.even(Dot(0, 0), Dot(10, 5)))
        // One to two: every row has exactly two dots
        #expect(Dictionary(grouping: l, by: \.y).values.allSatisfy { $0.count == 2 })
        #expect(Shapes.square(Dot(2, 2), Dot(-3, 4)) == Dot(-3, 7))
    }
}

@Suite struct PieceTests {
    @Test func quarters() {
        var d = Dice(4)
        for _ in 0..<200 {
            let w = d.int(1...30), h = d.int(1...30), p = Piece(w, h, cells(w * h, 300, &d))
            var q = p
            for i in 1...4 { q = q.turned(.right); if i < 4 { #expect(q.width == (i % 2 == 1 ? h : w)) } }
            #expect(q == p)
            #expect(p.turned(.left).turned(.right) == p && p.turned(.over) == p.turned(.right).turned(.right))
            #expect(p.turned(.across).turned(.across) == p && p.turned(.down) == p.turned(.across).turned(.over))
            // Second calculation for one turn to the right
            let r = p.turned(.right)
            for y in 0..<h { for x in 0..<w { #expect(r.cells[x * h + (h - 1 - y)] == p.cells[y * w + x]) } }
            // The form, step by step, comes back to the same place
            let f = Piece.Form(at: Dot(d.int(-9...20), d.int(-9...20)), p)
            var g = f
            for _ in 0..<4 { g.turn(.right) }
            #expect(g == f && p.laid(g).piece == p && p.laid(g).at == p.laid(f).at)
            // What the form shows is what turning what is seen gives
            var k = f, seen = p
            for _ in 0..<6 { let t = Turning.allCases[d.int(0...4)]; k.turn(t); seen = seen.turned(t) }
            #expect(p.laid(k).piece == seen)
        }
    }
    @Test func free() {
        var d = Dice(5)
        for i in 0..<60 {
            let w = d.int(1...40), h = d.int(1...40), p = Piece(w, h, cells(w * h, 6, &d)), a = Double(d.int(1...359)), q = p.free(a)
            #expect(Set(q.cells).subtracting([Piece.hole]).isSubset(of: Set(p.cells)))
            #expect((q.width - w) % 2 == 0 && (q.height - h) % 2 == 0 && q == p.free(a), "\(i)")
            // The number of dots stays about the same
            if w > 12, h > 12 { let n = q.cells.filter { $0 != Piece.hole }.count; #expect(abs(n - w * h) <= w + h) }
        }
        let p = Piece(3, 2, [1, 2, 3, 4, 5, 6])
        #expect(p.free(90) == p.turned(.right) && p.free(-90) == p.turned(.left) && p.free(360) == p && p.free(180) == p.turned(.over))
        // A slanted edge gets corners cut without new colours
        #expect(Piece(2, 2, [1, 0, 0, 1]).rounded().cells.count == 16)
    }
    @Test func liftAndLay() throws {
        var d = Dice(6)
        for _ in 0..<60 {
            var s = random(&d, layers: 1, frames: 1, tiles: false)
            let b = Box(d.int(0...s.width - 1), d.int(0...s.height - 1), s.width, s.height)
            if d.chance(2) { var m = [UInt16](repeating: 0, count: s.count); for y in b.y0..<b.y1 { for x in b.x0..<b.x1 { m[y * s.width + x] = 1 } }; s.choose(m, .new) }
            guard let l = try s.lifted() else { continue }
            let f = Piece.Form(at: l.at, l.piece), back = l.sprite.laying(l.piece, f, chooses: s.choice != nil)
            #expect(back.outside == 0 && back.sprite.same(s))
            // Out of the canvas and counted
            var g = f
            g.move(5_000, 0)
            #expect(l.sprite.laying(l.piece, g, chooses: false).outside == l.piece.cells.filter { $0 != 0 && $0 != Piece.hole }.count)
        }
        var t = random(&d, layers: 1, frames: 1)
        t.go(layer: 1)
        #expect(throws: Trouble.self) { try t.lifted() }
    }
}
