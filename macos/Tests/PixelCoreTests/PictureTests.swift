import Foundation
import Testing
import zlib
@testable import PixelCore

/// Makes PNG files of every kind the rules allow; the app itself writes only two of them.
struct Maker {
    var w: Int, h: Int, kind: Int, bits: Int, isLaced = false
    var palette: [Colour] = [], strengths: [UInt8] = [], key: [Int]?
    var channels: Int { [0: 1, 2: 3, 3: 1, 4: 2, 6: 4][kind]! }
    static func pack(_ d: [UInt8]) -> Data { var n = compressBound(uLong(d.count)), o = Data(count: Int(n)); _ = o.withUnsafeMutableBytes { compress($0.bindMemory(to: UInt8.self).baseAddress!, &n, d, uLong(d.count)) }; return o.prefix(Int(n)) }
    func body(_ v: [Int], _ d: inout Dice) -> [UInt8] {
        var out: [UInt8] = []
        let step = max(1, channels * bits / 8)
        for (x0, y0, dx, dy) in isLaced ? [(0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4), (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2)] : [(0, 0, 1, 1)] {
            var up: [UInt8] = []
            for y in stride(from: y0, to: h, by: dy) {
                var s = "", raw: [UInt8] = []
                for x in stride(from: x0, to: w, by: dx) { for c in 0..<channels { let t = String(v[(y * w + x) * channels + c], radix: 2); s += String(repeating: "0", count: bits - t.count) + t } }
                if s.isEmpty { continue }
                while s.count % 8 != 0 { s += "0" }
                let a = Array(s.utf8)
                for i in stride(from: 0, to: a.count, by: 8) { raw.append(a[i..<i + 8].reduce(0) { $0 << 1 | ($1 - 48) }) }
                if up.isEmpty { up = Array(repeating: 0, count: raw.count) }
                let f = d.int(0...4)
                out.append(UInt8(f))
                for i in raw.indices {
                    let l = i >= step ? Int(raw[i - step]) : 0, u = Int(up[i]), c = i >= step ? Int(up[i - step]) : 0, p = l + u - c
                    let near = [l, u, c].enumerated().min { (abs(p - $0.1), $0.0) < (abs(p - $1.1), $1.0) }!.1
                    out.append(raw[i] &- UInt8([0, l, u, (l + u) / 2, near][f]))
                }
                up = raw
            }
        }
        return out
    }
    func file(_ v: [Int], _ d: inout Dice) -> Data {
        var o = Data(PNG.mark) + PNG.chunk("IHDR", PNG.big(w) + PNG.big(h) + Data([UInt8(bits), UInt8(kind), 0, 0, isLaced ? 1 : 0])) + PNG.chunk("tEXt", Data("Comment\0x".utf8))
        if kind == 3 { o += PNG.chunk("PLTE", Data(palette.flatMap { [$0.r, $0.g, $0.b] })) }
        if !strengths.isEmpty { o += PNG.chunk("tRNS", Data(strengths)) }
        if let key { o += PNG.chunk("tRNS", key.reduce(Data()) { $0 + PNG.big($1, 2) }) }
        let z = Self.pack(body(v, &d)), half = z.count / 2
        return o + PNG.chunk("IDAT", z.prefix(half)) + PNG.chunk("IDAT", z.dropFirst(half)) + PNG.chunk("IEND", Data())
    }
    /// What the dots must be, worked out from the numbers.
    func dots(_ v: [Int]) -> [UInt32] {
        func b(_ n: Int) -> UInt8 { UInt8((Double(n) * 255 / Double(1 << bits - 1)).rounded()) }
        return (0..<w * h).map { i in
            let p = Array(v[i * channels..<(i + 1) * channels])
            if p == key { return 0 }
            let c: Colour = switch kind {
            case 0: Colour(b(p[0]), b(p[0]), b(p[0]))
            case 2: Colour(b(p[0]), b(p[1]), b(p[2]))
            case 3: Colour(palette[p[0]].r, palette[p[0]].g, palette[p[0]].b, p[0] < strengths.count ? strengths[p[0]] : 255)
            case 4: Colour(b(p[0]), b(p[0]), b(p[0]), b(p[1]))
            default: Colour(b(p[0]), b(p[1]), b(p[2]), b(p[3]))
            }
            return c.a == 0 ? 0 : c.bits
        }
    }
}

@Suite struct PNGTests {
    @Test func everyKind() throws {
        var d = Dice(30)
        for (kind, all) in [0: [1, 2, 4, 8, 16], 2: [8, 16], 3: [1, 2, 4, 8], 4: [8, 16], 6: [8, 16]] { for bits in all { for laced in [false, true] { for round in 0..<6 {
            var m = Maker(w: d.int(1...20), h: d.int(1...20), kind: kind, bits: bits, isLaced: laced)
            let top = kind == 3 ? min(1 << bits, d.int(1...256)) - 1 : 1 << bits - 1
            var v = (0..<m.w * m.h * m.channels).map { _ in d.chance(4) ? 0 : d.int(0...top) }
            if kind == 3 { m.palette = (0...top).map { _ in Colour(UInt8(d.int(0...255)), UInt8(d.int(0...255)), UInt8(d.int(0...255))) }; if round % 2 == 0 { m.strengths = (0..<d.int(1...top + 1)).map { _ in UInt8(d.int(0...255)) } } }
            if kind == 0 || kind == 2, round % 2 == 0 { m.key = Array(v.prefix(m.channels)) }
            // Nearly the same as the clear colour is not clear
            if kind == 2, bits == 16, m.w * m.h > 1 { v[3] = v[0]; v[4] = v[1]; v[5] = v[2] ^ 1 }
            let f = m.file(v, &d), r = try readAll(f)
            #expect(r.shots.count == 1 && r.shots[0].dots == m.dots(v), "\(kind) \(bits) \(laced) \(m.w) × \(m.h)")
            #expect(r.head.notes.isEmpty == (bits != 16))
            // macOS agrees that these files are right
            if bits == 8, kind == 2 || kind == 0, m.key == nil { #expect(system(f)!.frames[0] == m.dots(v)) }
        } } } }
    }
    @Test func damaged() throws {
        var d = Dice(31)
        let s = random(&d, w: 23, h: 17), f = try Export.apng(s, Reel(s), scale: 1), p = try Export.png(s, 0, scale: 1)
        let good = try readAll(f).shots.map(\.dots)
        for file in [f, p] {
            for n in stride(from: 0, to: file.count - 1, by: 7) { #expect(throws: Trouble.self) { try readAll(file.prefix(n)) } }
            // One changed byte is found by the sums, or stands in a place that says nothing
            for _ in 0..<600 { var x = file; let i = d.int(8...file.count - 1); x[i] ^= UInt8(1 << d.int(0...7)); if let r = try? readAll(x) { #expect(r.shots.map(\.dots) == (file == f ? good : [good[0]])) } }
        }
        // Rubbish with right sums must not crash
        for _ in 0..<400 {
            var m = Maker(w: d.int(1...9), h: d.int(1...9), kind: 6, bits: 8)
            let v = (0..<m.w * m.h * 4).map { _ in d.int(0...255) }
            var x = m.file(v, &d)
            m.w += 1
            var at = 8, all: [(String, Data)] = []
            while at < x.count { let n = x[at..<at + 4].reduce(0) { $0 << 8 | Int($1) }; all.append((String(decoding: x[at + 4..<at + 8], as: UTF8.self), Data(x[at + 8..<at + 8 + n]))); at += 12 + n }
            let k = d.int(0...all.count - 1)
            if !all[k].1.isEmpty { all[k].1[d.int(0...all[k].1.count - 1)] = UInt8(d.int(0...255)) }
            if d.chance(3) { all.swapAt(d.int(0...all.count - 1), d.int(0...all.count - 1)) }
            x = Data(PNG.mark) + all.reduce(Data()) { $0 + PNG.chunk($1.0, $1.1) }
            _ = try? readAll(x)
        }
        // Says it is larger than anything the app takes
        var big = Maker(w: 3, h: 3, kind: 0, bits: 8).file(Array(repeating: 1, count: 9), &d)
        big.replaceSubrange(8..<33, with: PNG.chunk("IHDR", PNG.big(100_000) + PNG.big(3) + Data([8, 0, 0, 0, 0])))
        #expect { try readAll(big) } throws: { ($0 as? Trouble)?.kind == .tooLarge }
    }
    @Test func roundTrip() throws {
        var d = Dice(32)
        for i in 0..<14 {
            // Few colours, many, and more than 256 through half-clear layers
            let s = random(&d, w: d.int(1...70), h: d.int(1...70), layers: i % 3 + 1, soft: i % 2 == 0), k = d.int(1...3)
            let want = s.times.indices.map { larger(s.image($0), s.width, k) }
            for f in 0..<2 { let r = try readAll(Export.png(s, f, scale: k)); #expect(r.head.width == s.width * k && r.shots[0].dots == want[f] && r.head.notes.isEmpty) }
            let a = try Export.apng(s, Reel(s), scale: k), r = try readAll(a)
            #expect(r.shots.map(\.dots) == want && r.shots.map(\.time) == s.times)
            let m = system(a)!
            #expect(m.frames.count == want.count && m.w == s.width * k && m.h == s.height * k)
            #expect(zip(m.times, s.times).allSatisfy { abs($0 - $1) <= 1 })
            if i % 2 == 1 { #expect(m.frames == want) }
            // Both ways: 0 1 2 1
            let part = Reel(s, part: s.parts[0].id)
            #expect(try readAll(Export.apng(s, part, scale: 1)).shots.map(\.dots) == [0, 1, 2, 1].map { s.image($0) })
        }
    }
    @Test func sheets() throws {
        var d = Dice(33)
        for layout in Export.Layout.allCases { for _ in 0..<6 {
            var s = random(&d, w: d.int(1...30), h: d.int(1...30), frames: 7)
            try s.addPart("run", 2...5)
            var o = Export.Sheets()
            o.layout = layout; o.columns = d.int(0...4); o.edge = d.int(0...3); o.gap = d.int(0...3); o.scale = d.int(1...3)
            let r = try readAll(Export.sheet(s, o)), j = try JSONSerialization.jsonObject(with: Export.describe(s, o, name: "x", image: "x.png")) as! [String: Any]
            let frames = j["frames"] as! [[String: Any]], meta = j["meta"] as! [String: Any], tags = meta["frameTags"] as! [[String: Any]], size = meta["size"] as! [String: Int], names = frames.map { $0["filename"] as! String }
            #expect(size == ["w": r.head.width, "h": r.head.height])
            var covered = [Bool](repeating: false, count: r.head.width * r.head.height)
            // Where the description says a frame is, there it is
            for f in frames {
                let b = f["frame"] as! [String: Int], n = Int((f["filename"] as! String).split(separator: " ")[1])! - 1, want = larger(s.image(n), s.width, o.scale)
                #expect(b["w"] == s.width * o.scale && b["h"] == s.height * o.scale && f["duration"] as? Int == s.times[n])
                for y in 0..<b["h"]! { let at = (b["y"]! + y) * r.head.width + b["x"]!; #expect(Array(r.shots[0].dots[at..<at + b["w"]!]) == Array(want[y * b["w"]!..<(y + 1) * b["w"]!])); for x in 0..<b["w"]! { covered[at + x] = true } }
            }
            #expect(zip(covered, r.shots[0].dots).allSatisfy { $0 || $1 == 0 })
            #expect(Set(names.map { Int($0.split(separator: " ")[1])! }).count == 7)
            for (t, p) in zip(tags, s.parts) { let a = t["from"] as! Int, z = t["to"] as! Int; #expect((a...z).map { names[$0] } == (p.from...p.to).map { "x \($0 + 1)" } && t["name"] as? String == p.name) }
        } }
    }
    @Test func icons() throws {
        var d = Dice(34)
        let bed = try Bed(), s = random(&d, w: 32, h: 32, layers: 1, soft: false)
        let u = try Export.writeIcons(s, 0, name: "Fox", in: bed.url), v = try Export.writeIcons(s, 0, name: "Fox", in: bed.url)
        #expect(u.lastPathComponent == "Fox icon" && v.lastPathComponent == "Fox icon 2")
        for side in Export.icons where side >= 32 { #expect(try readAll(Data(contentsOf: u.appendingPathComponent("Fox \(side).png"))).shots[0].dots == larger(s.image(0), 32, side / 32)) }
        let i = system(try Data(contentsOf: u.appendingPathComponent("Fox.icns")))
        #expect(i != nil && i!.frames.contains(larger(s.image(0), 32, 32)))
        #expect(Export.fit(24, 24, 64) == .rim(2) && Export.fit(64, 32, 64) == .rim(1) && Export.fit(64, 64, 16) == .average(4) && Export.fit(65, 65, 64) == .none)
        #expect(Export.icon(Sprite(24, 20, Colours.ready[0]), 0, 64)!.count == 4_096)
        // Half clear and half red is half-strong red, not dark red
        var t = Sprite(32, 32, Colours("", [Colour(255, 0, 0)]))
        t.set(Sheet.make(32, 32, (0..<1_024).map { $0 % 2 == 0 ? 1 : 0 }))
        #expect(Export.icon(t, 0, 16)!.allSatisfy { Colour(bits: $0) == Colour(255, 0, 0, 128) })
    }
    @Test func frameFiles() throws {
        var d = Dice(35)
        let bed = try Bed(), s = random(&d, frames: 12), u = try Export.writeFrames(s, Reel(s), name: "A", scale: 1, in: bed.url)
        #expect(try FileManager.default.contentsOfDirectory(atPath: u.path).sorted() == (1...12).map { "A 0" + ($0 < 10 ? "0" : "") + "\($0).png" })
        #expect(try readAll(Data(contentsOf: u.appendingPathComponent("A 011.png"))).shots[0].dots == s.image(10))
        #expect(throws: Trouble.self) { try Export.png(Sprite(1_024, 1, Colours.ready[0]), 0, scale: 17) }
        let f = Flag(); f.set()
        #expect { try Export.apng(s, Reel(s), scale: 1, stop: f) } throws: { ($0 as? Trouble)?.kind == .stopped }
    }
}

@Suite struct GIFTests {
    @Test func packing() throws {
        var d = Dice(40)
        // Every length around the places where codes grow, and tables that become full
        for size in 2...8 { for n in Array(1...90) + [250, 500, 511, 512, 513, 5_000, 70_000] {
            let top = 1 << size - 1, isDull = d.chance(2), v = (0..<n).map { _ in UInt8(isDull ? 0 : d.int(0...top)) }, p = GIF.pack(v, size), b = [UInt8](p)
            var parts: [Range<Int>] = [], i = 1
            while b[i] != 0 { parts.append(i + 1..<i + 1 + Int(b[i])); i += 1 + Int(b[i]) }
            #expect(i == b.count - 1 && (try? GIF.unpack(b, parts, Int(b[0]), n)) == v)
        } }
    }
    @Test func roundTrip() throws {
        var d = Dice(41)
        for i in 0..<24 {
            let s = random(&d, w: d.int(1...60), h: d.int(1...60), layers: i % 3 + 1, frames: d.int(1...6), soft: false, tiles: i % 2 == 0), k = d.int(1...3)
            let v = try Survey(s, Array(s.times.indices), whole: true)
            guard v.most <= 255 else { continue }
            let want = s.times.indices.map { larger(s.image($0), s.width, k) }, g = try Export.gif(s, Reel(s), scale: k), r = try readAll(g), m = system(g)!
            #expect(r.shots.map(\.dots) == want)
            // Also as macOS shows it, with the taking away between frames
            #expect(m.frames == want && m.w == s.width * k && m.h == s.height * k)
            let t = GIF.times(s.times).map { $0 * 10 }
            #expect(r.shots.map(\.time) == t && m.times == (t.count > 1 ? t : m.times))
        }
    }
    @Test func full() throws {
        // Exactly 256 colours without a clear dot fit; with one clear dot they do not
        let all = Colours("", (0..<256).map { Colour(UInt8($0), 7, UInt8(255 - $0)) })
        var s = Sprite(16, 17, all)
        s.set(Sheet.make(16, 17, (0..<272).map { UInt16($0 % 256 + 1) }))
        try s.addFrame()
        let r = try readAll(Export.gif(s, Reel(s), scale: 1))
        #expect(r.shots.map(\.dots) == [s.image(0), s.image(1)])
        #expect(try Export.gifNotes(s, Reel(s)).isEmpty)
        s.set(Sheet.make(16, 17, (0..<272).map { $0 == 256 ? 0 : UInt16($0 % 256 + 1) }))
        #expect(try Export.gifNotes(s, Reel(s)).count == 1)
        let q = try readAll(Export.gif(s, Reel(s), scale: 1))
        #expect(q.shots[1].dots[256] == 0 && zip(q.shots[1].dots, s.image(1)).filter { $0 != $1 }.count <= 4)
        // Many frames with other colours each: a table of its own for each frame, exact again
        var t = Sprite(16, 16, all)
        t.colours.list = (0..<256).map { Colour(UInt8($0), 1, 1) }
        try t.addLayer(); t.change(layer: 1) { $0.strength = 50 }
        t.go(layer: 0); t.set(Sheet.make(16, 16, (1...256).map { UInt16($0) }))
        try t.addFrame(); t.go(layer: 1); t.set(Sheet.make(16, 16, Array(repeating: 256, count: 256)))
        #expect(try readAll(Export.gif(t, Reel(t), scale: 1)).shots.map(\.dots) == [t.image(0), t.image(1)])
    }
    @Test func times() {
        var d = Dice(42)
        for _ in 0..<300 {
            let t = (0..<d.int(1...60)).map { _ in d.int(20...300) }, g = GIF.times(t)
            #expect(abs(g.reduce(0, +) * 10 - t.reduce(0, +)) <= 5 && zip(t, g).allSatisfy { abs($0 - $1 * 10) <= 10 })
        }
        #expect(GIF.times([33, 33, 33]) == [3, 4, 3] && GIF.times([10, 10]) == [2, 2] && GIF.times([100]) == [10])
        // A long frame does not pay for short ones before it
        #expect(GIF.times(Array(repeating: 10, count: 50) + [1_000]) == Array(repeating: 2, count: 50) + [100])
    }
    @Test func half() throws {
        var s = Sprite(2, 1, Colours("", [Colour(9, 8, 7, 127), Colour(9, 8, 7, 128)]))
        s.set(Sheet.make(2, 1, [1, 2]))
        #expect(try readAll(Export.gif(s, Reel(s), scale: 1)).shots[0].dots == [0, Colour(9, 8, 7).bits])
        #expect(try Export.gifNotes(s, Reel(s)).count == 1)
    }
    /// A file made by hand, with each way to end a frame, rows in the other order and a frame with its own colours.
    @Test func disposal() throws {
        func s(_ v: Int) -> Data { Data([UInt8(v & 255), UInt8(v >> 8)]) }
        func frame(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ v: [UInt8], end: Int, clear: Int? = nil, time: Int = 5, laced: Bool = false) -> Data { Data([0x21, 0xF9, 4, UInt8(end << 2 | (clear == nil ? 0 : 1))]) + s(time) + Data([UInt8(clear ?? 0), 0, 0x2C]) + s(x) + s(y) + s(w) + s(h) + Data([laced ? 0x40 : 0]) + GIF.pack(v, 2) }
        let head = Data("GIF89a".utf8) + s(4) + s(9) + Data([0xF1, 0, 0, 0, 0, 0, 255, 0, 0, 0, 255, 0, 0, 0, 255])
        let rows: [UInt8] = [0, 1, 2, 3, 0, 1, 2, 3, 1], order = [0, 8, 4, 2, 6, 1, 3, 5, 7]
        let g = head + frame(0, 0, 4, 9, order.flatMap { Array(repeating: rows[$0], count: 4) }, end: 1, laced: true)
            + frame(1, 1, 2, 2, [1, 1, 1, 0], end: 3, clear: 0) + frame(0, 0, 1, 1, [2], end: 2, clear: 0, time: 0) + frame(3, 8, 1, 1, [3], end: 0) + Data([0x3B])
        let r = try readAll(g), m = system(g)!, first = rows.flatMap { v in Array(repeating: [Colour.black, Colour(255, 0, 0), Colour(0, 255, 0), Colour(0, 0, 255)][Int(v)].bits, count: 4) }
        #expect(r.shots[0].dots == first)
        var two = first; for i in [5, 6, 9] { two[i] = Colour(255, 0, 0).bits }
        var three = first; three[0] = Colour(0, 255, 0).bits
        var four = first; four[0] = 0; four[35] = Colour(0, 0, 255).bits
        #expect(r.shots.map(\.dots) == [first, two, three, four] && r.shots.map(\.time) == [50, 50, 100, 50])
        // The one spot that was taken away under an opaque first frame: macOS shows the background colour there, browsers and the app show it clear
        var last = m.frames[3]; last[0] = 0
        #expect(m.frames[0...2] == [first, two, three] && last == four)
    }
    @Test func damaged() throws {
        var d = Dice(43)
        let s = random(&d, w: 20, h: 20, layers: 1, soft: false), g = try Export.gif(s, Reel(s), scale: 1)
        for n in 0..<g.count { #expect(throws: Trouble.self) { try readAll(g.prefix(n)) } }
        for _ in 0..<3_000 { var x = g; for _ in 0..<d.int(1...4) { x[d.int(6...g.count - 1)] = UInt8(d.int(0...255)) }; x[7] = 0; x[9] = 0; _ = try? readAll(x) }
    }
}

@Suite struct PaletteTests {
    @Test func files() throws {
        for c in Colours.ready {
            #expect(Set(c.list).count == c.list.count && c.list.allSatisfy { $0.a == 255 }, "\(c.name)")
            for f in PaletteFile.allCases { let r = try PaletteFile.read(f.data(c), name: c.name); #expect(r.colours == c && r.all == c.list.count) }
        }
        let odd = "\u{FEFF}GIMP Palette\r\nName:  Late sun \r\nColumns: 4\r\n# note\r\n\r\n  0   1 255\tA blue\r\n255 255 255 white one\r\n"
        #expect(try PaletteFile.read(Data(odd.utf8), name: "x").colours == Colours("Late sun", [Colour(0, 1, 255), .white]))
        #expect(try PaletteFile.read(Data("; note\n#ff0000\nFF00FF00\n".replacingOccurrences(of: "FF00FF00", with: "00ff00").utf8), name: "n").colours == Colours("n", [Colour(255, 0, 0), Colour(0, 255, 0)]))
        let many = (0..<300).map { Colour(UInt8($0 % 256), UInt8($0 / 256), 0).hex }.joined(separator: "\n")
        #expect(try PaletteFile.read(Data(many.utf8), name: "n").all == 300 && PaletteFile.read(Data(many.utf8), name: "n").colours.list.count == 256)
        let riff = Data("RIFF".utf8) + Data([24, 0, 0, 0]) + Data("PAL data".utf8) + Data([12, 0, 0, 0, 0, 3, 2, 0, 1, 2, 3, 0, 4, 5, 6, 0])
        #expect(try PaletteFile.read(riff, name: "n").colours.list == [Colour(1, 2, 3), Colour(4, 5, 6)])
        for n in 0..<riff.count { #expect(throws: Trouble.self) { try PaletteFile.read(riff.prefix(n), name: "n") } }
        for bad in ["", "hello", "GIMP Palette\n1 2\n", "JASC-PAL\n0100\n3\n1 2 3\n", "GIMP Palette\n1 2 256\n", "12345"] { #expect(throws: Trouble.self) { try PaletteFile.read(Data(bad.utf8), name: "n") } }
    }
    @Test func colours() {
        var d = Dice(50)
        for _ in 0..<2_000 {
            let c = Colour(UInt8(d.int(0...255)), UInt8(d.int(0...255)), UInt8(d.int(0...255)), UInt8(d.int(1...255)))
            #expect(Colour(lab: c.lab) == c && Colour(text: c.hex) == c && Colour(text: "#" + c.hex.lowercased()) == c)
            let h = c.hsb; #expect(Colour(h: h.h, s: h.s, b: h.b, a: c.a) == c)
        }
        #expect(Colour(text: "f0c") == Colour(255, 0, 204) && Colour(text: "ggg") == nil && Colour(text: "+12345") == nil)
        let p = Colours.ready[0]
        for (i, c) in p.list.enumerated() { #expect(p.closest(c) == UInt16(i + 1)) }
        #expect(p.closest(.clear) == 0 && Colours("", [.black, .white]).closest(Colour(200, 200, 200)) == 2)
        let s = Colours.steps(.black, .white, 5); #expect(s.count == 5 && s[0] == .black && s[4] == .white && Set(s).count == 5)
    }
    @Test func reducing() {
        var d = Dice(51)
        let many = (0..<4_000).map { _ in d.chance(9) ? 0 : Colour(UInt8(d.int(0...255)), UInt8(d.int(0...80)), UInt8(d.int(0...255))).bits }
        var c = Counter(); c.add(many)
        for n in [1, 2, 7, 16, 256] {
            let l = c.reduced(to: n)
            #expect((1...n).contains(l.count) && Set(l).count == l.count)
            for dots in [false, true] { var m = Matcher(l, hasDots: dots); let r = m.numbers(many, 80); #expect(zip(r, many).allSatisfy { ($0 == 0) == ($1 == 0) } && r.max()! <= UInt16(l.count)) }
        }
        // With room for all, nothing changes
        let few = (0..<500).map { _ in Colour.black.bits | UInt32(d.int(0...9)) }
        var k = Counter(); k.add(few)
        let l = k.reduced(to: 16); var m = Matcher(l)
        #expect(m.numbers(few, 50).map { l[Int($0) - 1].bits } == few)
    }
}
