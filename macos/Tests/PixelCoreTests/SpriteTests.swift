import Foundation
import Testing
@testable import PixelCore

@Suite struct SheetTests {
    @Test func packing() {
        var d = Dice(10)
        for top in [0, 1, 3, 15, 16, 200, 255, 256, 5_000] { for _ in 0..<12 {
            let w = d.int(1...200), h = d.int(1...200), c = cells(w * h, top, &d), s = Sheet.make(w, h, c)
            #expect((s?.flat() ?? Array(repeating: 0, count: w * h)) == c)
            if let s { for _ in 0..<50 { let x = d.int(0...w - 1), y = d.int(0...h - 1); #expect(s[x, y] == c[y * w + x]) }; #expect(s[-1, 0] == 0 && s[w, 0] == 0) }
            // One dot more: only its block is new
            var e = c
            let i = d.int(0...w * h - 1)
            e[i] = e[i] == 7 ? 8 : 7
            let t = Sheet.make(w, h, e, like: s, dirty: Box(i % w, i / w, i % w + 1, i / w + 1))!
            #expect(t.flat() == e)
            if let s { #expect(zip(s.blocks, t.blocks).filter { $0 !== $1 }.count == 1 && Sheet.make(w, h, c, like: s) === s) }
            var b = Box.none
            for (i, v) in c.enumerated() where v != 0 { b = b.join(Box(i % w, i / w, i % w + 1, i / w + 1)) }
            #expect((s?.used ?? .none) == b)
        } }
    }
}

@Suite struct SpriteTests {
    /// Second calculation: each dot by itself, from the numbers.
    private func slow(_ s: Sprite, _ f: Int) -> [UInt32] {
        (0..<s.count).map { i in
            var o: UInt32 = 0
            for (l, k) in s.layers.enumerated() where k.isVisible && k.strength > 0 {
                var v = s.cels[l][f]?[i % s.width, i / s.width] ?? 0
                if k.isTiles, let t = s.tiles { let p = Place(raw: s.cels[l][f]?[i % s.width / t.width, i / s.width / t.height] ?? 0); v = t.look(p)[i / s.width % t.height * t.width + i % s.width % t.width] }
                let c = s.colours[v], a = (Int(c.a) * k.strength + 50) / 100
                if a > 0 { o = Blend.over(Colour(c.r, c.g, c.b, UInt8(a)).bits, o) }
            }
            return o
        }
    }
    @Test func blending() {
        #expect(Blend.over(0x0102_0304, 0) == 0x0102_0304 && Blend.over(0xFF02_0304, 0x8811_2233) == 0xFF02_0304 && Blend.over(0, 0x8811_2233) == 0x8811_2233)
        // Half of white on black
        #expect(Colour(bits: Blend.over(Colour(255, 255, 255, 128).bits, Colour.black.bits)) == Colour(128, 128, 128))
        var d = Dice(11)
        // Second calculation with broken numbers; half a step of rounding is allowed
        for _ in 0..<20_000 {
            func c() -> Colour { Colour(UInt8(d.int(0...255)), UInt8(d.int(0...255)), UInt8(d.int(0...255)), UInt8(d.int(1...255))) }
            let s = c(), u = c(), o = Colour(bits: Blend.over(s.bits, u.bits)), a = Double(s.a) / 255, e = Double(u.a) / 255, t = a + e * (1 - a)
            #expect(abs(Double(o.a) - t * 255) <= 0.51)
            for (x, y, z) in [(s.r, u.r, o.r), (s.g, u.g, o.g), (s.b, u.b, o.b)] { #expect(abs((Double(x) * a + Double(y) * e * (1 - a)) / t - Double(z)) <= 0.51) }
        }
        for _ in 0..<12 {
            var s = random(&d, w: d.int(1...90), h: d.int(1...90))
            s.change(layer: 1) { $0.isVisible = d.chance(2) }
            let c = Canvas()
            // The same canvas over many frames and changes must show what a fresh one shows
            for _ in 0..<8 {
                let f = d.int(0...s.times.count - 1)
                c.show(s, frame: f)
                #expect(c.dots == slow(s, f))
                let p = Dot(d.int(0...s.width - 1), d.int(0...s.height - 1))
                #expect(s.colour(at: p, f).bits == c.dots[p.y * s.width + p.x])
                switch d.int(0...3) {
                case 0: s.colours.list[0] = Colour(UInt8(d.int(0...255)), 1, 2)
                case 1: s.change(layer: d.int(0...3)) { $0.strength = d.int(0...100) }
                case 2: s.moveLayer(0, to: 2)
                default: s.go(layer: 0, frame: f); if !s.current.isTiles { s.set(Sheet.make(s.width, s.height, cells(s.count, s.colours.list.count, &d))) }
                }
            }
        }
    }
    @Test func liveDrawing() {
        var d = Dice(12)
        let s = random(&d, w: 130, h: 70, tiles: false), c = Canvas()
        c.show(s, frame: 0)
        var k = Stroke(Draft(s.cel, s.width, s.height), Tip(.round, 5), .value(1), isClean: false, at: Dot(3, 3))
        for p in [Dot(60, 9), Dot(129, 69), Dot(0, 50)] {
            k.move(to: p)
            c.show(s, frame: 0, live: .init(layer: 0, cells: k.draft.cells, fresh: k.takeFresh()))
            var t = s
            t.set(k.draft.finished())
            #expect(c.dots == t.image(0))
        }
        c.show(s, frame: 0)
        #expect(c.dots == s.image(0))
    }
    @Test func colours() throws {
        var d = Dice(13)
        for _ in 0..<15 {
            let s = random(&d, w: 40, h: 40), n = s.colours.list.count, look = (0..<4).map { s.image($0) }
            var t = s
            try t.orderColours(Array(0..<n).shuffled(using: &d))
            #expect((0..<4).allSatisfy { t.image($0) == look[$0] })
            // A changed colour changes the picture and nothing else
            t = s; t.colours.list[0] = Colour(1, 2, 3)
            #expect(zip(t.cels.flatMap { $0 }, s.cels.flatMap { $0 }).allSatisfy { $0 === $1 })
            // Taking out colours nobody uses changes nothing
            let use = s.uses()
            #expect(use.dropFirst(n + 1).allSatisfy { $0 == 0 })
            if n > 1, let i = (1...n).first(where: { use[$0] == 0 }) { t = s; try t.removeColours(i - 1...i - 1); #expect((0..<4).allSatisfy { t.image($0) == look[$0] } && t.colours.list.count == n - 1) }
            if n > 5 { t = s; try t.removeColours(2...4); #expect(t.colours.list == Array(s.colours.list[0..<2] + s.colours.list[5...]) && t.uses().dropFirst(n - 2).allSatisfy { $0 == 0 }) }
            t = s; try t.take(s.colours, .closest); #expect((0..<4).allSatisfy { t.image($0) == look[$0] })
        }
        var s = Sprite(2, 1, Colours("", [.black, .white, Colour(200, 0, 0)]))
        s.set(Sheet.make(2, 1, [3, 2]))
        #expect(throws: Trouble.self) { try s.take(Colours("", [.black, .white]), .numbers) }
        try s.take(Colours("", [Colour(190, 10, 10), Colour(250, 250, 250)]), .closest)
        #expect(s.cel!.flat() == [1, 2])
    }
    @Test func framesAndParts() throws {
        var s = Sprite(4, 4, Colours.ready[0])
        for _ in 0..<5 { try s.addFrame() }
        try s.addPart("a", 1...3, .both); try s.addPart("b", 4...5)
        #expect(s.parts[0].order == [1, 2, 3, 2] && Part(id: 1, name: "", from: 2, to: 3, way: .both).order == [2, 3] && Part(id: 1, name: "", from: 0, to: 2, way: .backward).order == [2, 1, 0])
        s.go(frame: 2); try s.addFrame()
        #expect(s.parts.map { [$0.from, $0.to] } == [[1, 4], [5, 6]] && s.frame == 3)
        try s.removeFrames(0...1)
        #expect(s.parts.map { [$0.from, $0.to] } == [[0, 2], [3, 4]] && s.times.count == 5)
        try s.removeFrames(2...4)
        #expect(s.parts.map { [$0.from, $0.to] } == [[0, 1]] && s.times.count == 2)
        #expect(throws: Trouble.self) { try s.removeFrames(0...1) }
        var t = Sprite(1, 1, Colours.ready[0])
        for i in 1...5 { try t.addFrame(); t.setTime(i * 10, i...i) }
        t.setTime(1_000, 0...0)
        t.moveFrames(1...2, to: 3); #expect(t.times == [1_000, 30, 40, 10, 20, 50])
        t.moveFrames(3...4, to: 1); #expect(t.times == [1_000, 10, 20, 30, 40, 50])
        t.reverseFrames(1...5); #expect(t.times == [1_000, 50, 40, 30, 20, 10])
        #expect(throws: Trouble.self) { for _ in 0..<3_000 { try t.addFrame() } }
        #expect(t.times.count == Limits.frames)
    }
    @Test func wholeSprite() throws {
        var d = Dice(14)
        for _ in 0..<15 {
            var s = random(&d, tiles: false)
            s.chooseNothing()
            var t = s
            for _ in 0..<4 { try t.turn(.right) }
            #expect(t.same(s))
            try t.turn(.across); try t.turn(.across); try t.turn(.left); try t.turn(.right)
            #expect(t.same(s))
            // Larger and smaller again
            let k = d.int(2...4)
            try t.grow(k)
            #expect(t.image(0) == PixelCoreTests.larger(s.image(0), s.width, k) && t.isEven(k))
            try t.shrink(k); #expect(t.same(s))
            // Wider and back
            try t.cut(to: Box(-3, -70, s.width + 9, s.height + 1)); #expect(t.width == s.width + 12 && t.height == s.height + 71)
            #expect(t.cels[0][0]?[5 + 3, 0 + 70] ?? 0 == s.cels[0][0]?[5, 0] ?? 0)
            try t.cut(to: Box(3, 70, 3 + s.width, 70 + s.height)); #expect(t.same(s))
        }
        var s = Sprite(3, 3, Colours.ready[0])
        #expect(throws: Trouble.self) { try s.cut(to: Box(0, 0, 0, 3)) }
        #expect(throws: Trouble.self) { try s.grow(400) }
        #expect(throws: Trouble.self) { try s.shrink(2) }
        #expect(!Sprite(3, 3, Colours.ready[0]).isEven(2))
    }
    @Test func choosing() {
        var s = Sprite(3, 1, Colours.ready[0])
        s.choose([1, 1, 0], .new); s.choose([0, 1, 1], .less); #expect(s.choice!.flat() == [1, 0, 0])
        s.choose([0, 0, 1], .add); #expect(s.choice!.flat() == [1, 0, 1])
        s.turnChoice(); #expect(s.choice!.flat() == [0, 1, 0])
        s.choose([0, 1, 0], .less); #expect(s.choice == nil)
    }
    @Test func undoOverRandomWork() throws {
        var d = Dice(15)
        for round in 0..<4 {
            var e = Editor(random(&d, w: 70, h: 70, tiles: round % 2 == 0)), all = [e.sprite]
            for i in 0..<120 {
                var s = e.sprite
                s.go(layer: d.int(0...s.layers.count - 1), frame: d.int(0...s.times.count - 1))
                switch d.int(0...9) {
                case 0: try s.addFrame(isEmpty: d.chance(2))
                case 1: if s.times.count > 1 { try s.removeFrames(s.frame...s.frame) }
                case 2: if s.layers.count < 9 { try s.addLayer() }
                case 3: if s.layers.count > 1 { try s.removeLayer() }
                case 4: s.colours.list[0] = Colour(UInt8(i), 5, 5)
                case 5: try s.addPart("p\(i)", s.frame...s.times.count - 1)
                case 6: s.moveFrames(s.frame...s.frame, to: d.int(0...s.times.count - 1))
                case 7: if !s.layers.contains(where: \.isTiles) { try s.turn(Turning.allCases[d.int(0...4)]) }
                default: if !s.current.isTiles { var k = Stroke(Draft(s.cel, s.width, s.height), Tip(.round, d.int(1...6)), .value(UInt16(d.int(0...s.colours.list.count))), isClean: d.chance(2), at: Dot(d.int(0...69), d.int(0...69))); k.move(to: Dot(d.int(0...69), d.int(0...69))); s.set(k.draft.finished()) }
                }
                e.commit("\(i)", s); all.append(s)
            }
            #expect(e.steps == 120)
            var at = 120
            for _ in 0..<400 {
                if d.chance(2) { let ok = e.undo(); #expect(ok == (at > 0)); at = max(0, at - 1) } else { let ok = e.redo(); #expect(ok == (at < 120)); at = min(120, at + 1) }
                #expect(e.sprite.same(all[at]))
            }
        }
        var e = Editor(Sprite(8, 8, Colours.ready[0]))
        let t = Date()
        for i in 0..<5 { var s = e.sprite; s.setTime(20 + i, 0...0); e.commit("Time", s, key: "t", now: t.addingTimeInterval(Double(i))) }
        #expect(e.steps == 1); _ = e.undo(); #expect(e.sprite.times == [100])
        // Only memory ends the steps
        e.limit = 0
        for i in 0..<300 { var s = e.sprite; s.setTime(20 + i, 0...0); e.commit("Time", s) }
        #expect((100...120).contains(e.steps))
    }
}

@Suite struct TileTests {
    @Test func liesAreAGroup() {
        // Turning what is seen is the same as laying the tile in the new way
        let c: [UInt16] = (1...16).map { UInt16($0) }, set = TileSet(4, 4, [Tile(c)])
        for a in [false, true] { for b in [false, true] { for t in [false, true] { let p = Place(1, .init(across: a, down: b, turned: t)); for k in Turning.allCases { #expect(set.look(p.then(k)) == Piece.turn(set.look(p), 4, 4, k).cells) } } } }
    }
    @Test func drawingOnTiles() throws {
        var d = Dice(20)
        for _ in 0..<30 {
            var s = random(&d, layers: 1, frames: 2)
            s.go(layer: 1, frame: 0)
            let t = s.tiles!, (mw, mh) = s.mapSize, before = s.dots(1, 0)?.flat() ?? Array(repeating: 0, count: s.count), n = UInt16(s.colours.list.count)
            // One dot only: every place that shows this dot of the tile changes, and nothing else
            let x = d.int(0...s.width - 1), y = d.int(0...s.height - 1), v = UInt16(d.int(0...Int(n)))
            var new = before
            new[y * s.width + x] = v
            let map = s.cel?.flat() ?? Array(repeating: 0, count: mw * mh)
            let r = try t.absorb(map, mw, before, new, s.width, s.height, Box(x, y, x + 1, y + 1))
            let after = r.set.dots(Sheet.make(mw, mh, r.map) ?? Sheet(mw, mh, blocks: Array(repeating: nil, count: Sheet.across(mw) * Sheet.across(mh))), s.width, s.height)
            #expect(after[y * s.width + x] == v)
            let p = Place(raw: map[y / t.height * mw + x / t.width])
            for i in before.indices where after[i] != before[i] { #expect(after[i] == v); let q = Place(raw: r.map[i / s.width / t.height * mw + i % s.width / t.width]); #expect(p.tile == 0 ? q.tile == t.tiles.count + 1 : q.tile == p.tile) }
        }
    }
    /// Merging shows the same as before, and never takes a colour away without counting it.
    @Test func merging() throws {
        var d = Dice(31)
        for k in 0..<24 {
            var s = random(&d, layers: 3, frames: 3)
            if k % 2 == 0 { s.colours.list = s.colours.list.map { Colour($0.r, $0.g, $0.b) } }
            while s.current.isTiles { s.layerToDots() }
            for l in s.layers.indices { s.change(layer: l) { $0.isVisible = true; $0.strength = k % 3 == 0 ? 60 : 100 } }
            s.go(layer: s.layers.count - 1)
            while s.layer > 0, !s.layers[s.layer - 1].isTiles {
                let old = s, r = try s.mergeDown()
                #expect(s.layers.count == old.layers.count - 1)
                // Compared as they are seen: with the strength multiplied in. Rounding in two steps may differ a little when half-clear dots lie on each other
                if r.changed == 0 {
                    var far = 0
                    for f in s.times.indices { for (a, b) in zip(old.image(f), s.image(f)) { for z in [0, 8, 16] { far = max(far, abs(Int(a >> z & 255) * Int(a >> 24) - Int(b >> z & 255) * Int(b >> 24)) / 255) }; far = max(far, abs(Int(a >> 24) - Int(b >> 24))) } }
                    #expect(far <= (k % 2 == 0 && k % 3 != 0 ? 0 : 3))
                }
            }
        }
    }
    @Test func fewer() throws {
        var d = Dice(32), s = random(&d, layers: 2, frames: 2)
        let n = Set(s.uses().enumerated().compactMap { $0.offset > 0 && $0.element > 0 ? s.colours.list[$0.offset - 1].bits : nil }).count
        let old = s.image(0)
        try s.fewer(256)
        #expect(s.colours.list.count == n && s.image(0) == old)
        try s.fewer(3)
        #expect(s.colours.list.count <= 3 && zip(old, s.image(0)).allSatisfy { ($0 >> 24 == 0) == ($1 >> 24 == 0) })
    }
    @Test func grounds() throws {
        var d = Dice(22)
        for _ in 0..<10 {
            var s = random(&d, layers: 1, frames: 2)
            s.go(layer: 1)
            var a = s.draft(.tiles)
            let n = UInt16(s.colours.list.count), p = Dot(d.int(0...s.width - 1), d.int(0...s.height - 1))
            a.put(p.x, p.y, .value(n))
            let t = try s.with(a, .tiles)
            #expect(t.dots(1, 0)![p.x, p.y] == n && t.current.isTiles)
            var b = s.draft(.map)
            b.put(0, 0, .value(Place(1, .init(across: true)).raw))
            #expect(try s.with(b, .map).cel![0, 0] == Place(1, .init(across: true)).raw)
            s.go(layer: 0)
            #expect(try s.with(s.draft(.dots), .dots).same(s))
            s.choose((0..<s.count).map { $0 % 2 == 0 ? 1 : 0 }, .new)
            var c = s; c.clearCel()
            #expect((0..<s.count).allSatisfy { (c.cel?[$0 % s.width, $0 / s.width] ?? 0) == ($0 % 2 == 0 ? 0 : s.cel?[$0 % s.width, $0 / s.width] ?? 0) })
        }
    }
    @Test func cutAndBack() throws {
        var d = Dice(21)
        for turns in [false, true] { for _ in 0..<12 {
            var s = random(&d, w: 48, h: 48, layers: 2, tiles: false)
            // A picture of few repeated tiles
            let little = (0..<4).map { _ in cells(64, 3, &d) }
            let set = TileSet(8, 8, little.map { Tile($0) })
            s.set(Sheet.make(48, 48, set.dots(Sheet.make(6, 6, (0..<36).map { _ in Place(d.int(1...4), .init(across: turns && d.chance(2), down: turns && d.chance(2), turned: turns && d.chance(2))).raw })!, 48, 48)))
            for f in 1..<4 { s.cels[0][f] = s.cels[0][0] }
            let look = (0..<4).map { s.image($0) }
            var t = s
            try t.cutLayer(8, 8, turns: turns)
            #expect(t.current.isTiles && t.tiles!.tiles.count <= 4 && (0..<4).allSatisfy { t.image($0) == look[$0] })
            try t.turn(.right); try s.turn(.right); #expect(t.image(1) == s.image(1))
            try t.turn(.across); try s.turn(.across); try t.turn(.down); try s.turn(.down); #expect(t.image(1) == s.image(1))
            t.layerToDots(); #expect(!t.current.isTiles && t.image(0) == s.image(0))
        } }
    }
    @Test func refusals() throws {
        var s = Sprite(20, 20, Colours.ready[0])
        s.startTiles(8, 6); try s.addTile(); try s.addLayer(isTiles: true)
        s.set(Sheet.make(3, 4, Array(repeating: Place(1).raw, count: 12)))
        #expect(throws: Trouble.self) { try s.turn(.across) }
        #expect(throws: Trouble.self) { try s.cut(to: Box(1, 0, 9, 9)) }
        try s.cut(to: Box(8, 6, 24, 18)); #expect(s.mapSize == (2, 2) && s.cel!.flat() == Array(repeating: Place(1).raw, count: 4))
        #expect(throws: Trouble.self) { try s.turn(.right) }
        try s.turn(.across); #expect(Place(raw: s.cel![0, 0]).lies.across)
        #expect(s.uses(tile: 1) == 4)
        try s.removeTile(1); #expect(s.cel == nil && s.tiles!.tiles.isEmpty)
    }
}
