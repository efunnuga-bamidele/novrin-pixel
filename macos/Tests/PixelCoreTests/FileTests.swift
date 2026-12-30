import Compression
import Darwin
import Foundation
import Testing
@testable import PixelCore

@Suite struct FileTests {
    @Test func roundTrip() throws {
        var d = Dice(60)
        let bed = try Bed()
        for i in 0..<20 {
            var s = random(&d, frames: 5, tiles: i % 2 == 0)
            if i % 3 == 0 { s.choose((0..<s.count).map { _ in UInt16(d.int(0...1)) }, .new) }
            s.lost = i % 5
            let u = bed.file("\(i).npixel")
            try SpriteFile.save(s, to: u, .fresh)
            let r = try SpriteFile.open(u)
            #expect(r.sprite.same(s) && r.missing == 0 && r.sprite.lost == s.lost && r.stamp == Stamp(u))
            // The same sprite, saved again: nothing may be left beside it
            try SpriteFile.save(r.sprite, to: u, .expected(r.stamp))
            #expect(try SpriteFile.open(u).sprite.same(s))
        }
        #expect(bed.names.count == 20)
    }
    @Test func damaged() throws {
        var d = Dice(61)
        let bed = try Bed(), s = random(&d, w: 90, h: 70), u = bed.file("a.npixel")
        try SpriteFile.save(s, to: u, .fresh)
        let good = try Data(contentsOf: u)
        for i in 0..<500 {
            var x = good
            if i % 5 == 0 { x = x.prefix(d.int(0...good.count - 1)) } else { x[d.int(0...good.count - 1)] ^= UInt8(1 << d.int(0...7)) }
            try x.write(to: u)
            // Each changed bit is noticed
            #expect(throws: Trouble.self) { try SpriteFile.open(u) }
            if i % 5 != 0, let r = try? SpriteFile.open(u, rescue: true) { #expect(r.missing > 0 && r.sprite.width == 90 && r.sprite.lost == r.missing) }
            #expect(try Data(contentsOf: u) == x)
        }
        var x = good
        x[12] = 2
        try x.write(to: u)
        for r in [false, true] { #expect { try SpriteFile.open(u, rescue: r) } throws: { ($0 as? Trouble)?.kind == .newer } }
        try Data("hello".utf8).write(to: u); #expect(throws: Trouble.self) { try SpriteFile.open(u) }
        // A pipe must not hold the app up
        let p = bed.file("pipe"); mkfifo(p.path, 0o600); #expect(throws: Trouble.self) { try SpriteFile.open(p) }
    }
    /// Descriptions with right sums but impossible numbers.
    @Test func impossible() throws {
        var d = Dice(62)
        let s = random(&d, w: 20, h: 20), bed = try Bed(), u = bed.file("a.npixel")
        try SpriteFile.save(s, to: u, .fresh)
        let good = try Data(contentsOf: u), end = good.count, at = Int(good[(end - 24)..<(end - 16)].reversed().reduce(0) { $0 << 8 | Int($1) }), before = good.prefix(at)
        func long(_ i: Int) -> Int { good[i..<i + 4].reversed().reduce(0) { $0 << 8 | Int($1) } }
        var l = Loader(good, rescue: false); _ = try l.sprite(anywhere: false)
        // Unpack the description with the tools of the system, change it, and pack it plainly
        let n = long(at + 8), whole = long(at + 12), c = Data(good[at + 20..<at + 20 + n])
        let text = long(at + 4) == 0 ? c : { var o = Data(count: whole); let m = o.withUnsafeMutableBytes { o in c.withUnsafeBytes { compression_decode_buffer(o.bindMemory(to: UInt8.self).baseAddress!, whole, $0.bindMemory(to: UInt8.self).baseAddress!, n, nil, COMPRESSION_LZ4) } }; return o.prefix(m) }()
        func file(_ t: Data) -> Data { let r = Recorder.little(Form.Kind.info.rawValue) + Recorder.little(UInt32(0)) + Recorder.little(UInt32(t.count)) + Recorder.little(UInt32(t.count)) + Recorder.little(Form.crc(t)) + t, e = Recorder.little(UInt64(at)) + Recorder.little(UInt32(r.count)); return before + r + e + Recorder.little(Form.crc(e)) + Form.tail }
        try file(text).write(to: u)
        #expect(try SpriteFile.open(u).sprite.same(s))
        let j = try JSONSerialization.jsonObject(with: text) as! [String: Any]
        for (k, vs) in ["width": [0, 21, 1_025, -1], "height": [0, 1 << 40], "frame": [99, -1], "layer": [99], "lost": [-1], "choice": [-5, 7, 1 << 50], "times": [[], [0], [1_000_000]], "layers": [[]], "tileWidth": [0, 3, 1_000], "tiles": [[3], [-1]], "cels": [[[]], [[1]]], "colours": [["name": "", "list": []] as [String: Any]]] as [String: [Any]] { for v in vs {
            var x = j; x[k] = v
            try file(JSONSerialization.data(withJSONObject: x)).write(to: u)
            #expect(throws: Trouble.self, "\(k) \(v)") { try SpriteFile.open(u) }
            _ = try? SpriteFile.open(u, rescue: true)
        } }
    }
    @Test func changedOutside() throws {
        let bed = try Bed(), u = bed.file("a.npixel"), s = Sprite(5, 5, Colours.ready[0])
        let one = try SpriteFile.save(s, to: u, .fresh)
        #expect { try SpriteFile.save(s, to: u, .fresh) } throws: { ($0 as? Trouble)?.kind == .changedOutside }
        try Data("other".utf8).write(to: u)
        #expect { try SpriteFile.save(s, to: u, .expected(one)) } throws: { ($0 as? Trouble)?.kind == .changedOutside }
        #expect(try Data(contentsOf: u) == Data("other".utf8) && bed.names == ["a.npixel"])
        let two = try SpriteFile.save(s, to: u, .replacing)
        try FileManager.default.removeItem(at: u)
        #expect(throws: Trouble.self) { try SpriteFile.save(s, to: u, .expected(two)) }
        // Through a link the file itself is written, and its rights stay
        try SpriteFile.save(s, to: u, .fresh); chmod(u.path, 0o600)
        let l = bed.file("link"); try FileManager.default.createSymbolicLink(at: l, withDestinationURL: u)
        try SpriteFile.save(s, to: l, .replacing)
        var i = stat(); stat(u.path, &i)
        #expect(i.st_mode & 0o777 == 0o600 && (try? FileManager.default.destinationOfSymbolicLink(atPath: l.path)) != nil)
        // Stopped or refused: the old file is as it was
        let before = try Data(contentsOf: u), f = Flag(); f.set()
        #expect(throws: Trouble.self) { try SpriteFile.save(s, to: u, .replacing, stop: f) }
        chmod(bed.url.path, 0o500); #expect(throws: Trouble.self) { try SpriteFile.save(s, to: u, .replacing) }; chmod(bed.url.path, 0o700)
        #expect(try Data(contentsOf: u) == before && bed.names == ["a.npixel", "link"])
    }
    @Test func safetyCopy() throws {
        var d = Dice(63)
        let bed = try Bed(), works = bed.file("works"), o = Origin(path: "/x/a.npixel", stamp: nil, isChanged: true)
        var c: WorkCopy? = try WorkCopy.new(in: works)
        let place = c!.folder, file = place.appendingPathComponent("sprite")
        var s = random(&d, w: 100, h: 100), all: [(Int, Sprite)] = []
        for i in 0..<12 {
            var k = Stroke(Draft(s.cel, 100, 100), Tip(.round, 4), .value(1), isClean: false, at: Dot(d.int(0...99), d.int(0...99))); k.move(to: Dot(d.int(0...99), d.int(0...99)))
            s.set(k.draft.finished()); s.setTime(100 + i, 0...0)
            try c!.save(s, o)
            all.append((try Data(contentsOf: file).count, s))
        }
        // Each save adds only what is new
        #expect(all[11].0 - all[10].0 < all[0].0 / 2 + 8_000)
        #expect(WorkCopy.left(in: works).isEmpty && throwsBusy(place))
        c = nil
        #expect(WorkCopy.left(in: works).map(\.folder.lastPathComponent) == [place.lastPathComponent])
        let full = try Data(contentsOf: file)
        // A crash at any place of the writing leaves the last complete state
        for _ in 0..<80 {
            let n = d.int(all[0].0...full.count), want = all.last { $0.0 <= n }!.1
            try full.prefix(n).write(to: file)
            let r = try WorkCopy.reopen(place)
            #expect(r.sprite.same(want) && r.missing == 0 && r.origin == o)
        }
        // Zeros after the end, as some crashes leave them
        try (full + Data(count: 5_000)).write(to: file); #expect(try WorkCopy.reopen(place).sprite.same(s))
        // Damage in the middle: counted, and the sprite no longer knows its file
        var lost = 0
        for _ in 0..<60 {
            var x = full; x[d.int(16...all[0].0 - 1)] ^= 4
            try x.write(to: file)
            if let r = try? WorkCopy.reopen(place), r.missing > 0 {
                lost += 1
                #expect(r.origin == nil && r.sprite.lost == r.missing)
                // Also after one more start
                try r.copy.save(r.sprite, r.origin)
            }
            if let r = try? WorkCopy.reopen(place), r.sprite.lost > 0 { #expect(r.origin == nil) }
        }
        #expect(lost > 0)
        #expect(WorkCopy.delete(left: place) && WorkCopy.left(in: works).isEmpty)
    }
    private func throwsBusy(_ u: URL) -> Bool { (try? WorkCopy.reopen(u)) == nil }
    @Test func packingTogether() throws {
        let bed = try Bed(), c = try WorkCopy.new(in: bed.url), file = c.folder.appendingPathComponent("sprite")
        var d = Dice(64), s = Sprite(200, 200, Colours.ready[0]), most = 0
        c.slack = 200_000
        for _ in 0..<40 { s.set(Sheet.make(200, 200, (0..<40_000).map { _ in UInt16(d.int(0...30)) })); try c.save(s, nil); most = max(most, try Data(contentsOf: file).count) }
        #expect(most < 400_000 && FileManager.default.fileExists(atPath: file.path))
        var l = Loader(try Data(contentsOf: file), rescue: false); #expect(try l.sprite(anywhere: true).sprite.same(s))
        c.discard(); #expect(!FileManager.default.fileExists(atPath: c.folder.path))
    }
}

/// One after the other: each starts programs.
@Suite(.serialized) struct HelperTests {
    @Test func takesPictures() throws {
        var d = Dice(70)
        var s = random(&d, w: 61, h: 47, layers: 1, frames: 3, soft: false, tiles: false)
        // An empty last frame of a sheet would be taken for filling
        for f in 0..<3 { s.go(frame: f); s.set(Sheet.make(61, 47, cells(s.count, s.colours.list.count, &d))) }
        let size = (61, 47)
        for f in [try Export.apng(s, Reel(s), scale: 1), try Export.gif(s, Reel(s), scale: 1)] {
            let l = try host.look(f), t = try host.take(f, size: size), n = try t.sprite("New")
            #expect(l.look.head.width == 61 && l.look.times.count == 3 && l.view == s.image(0) && l.look.colours <= 256)
            #expect((0..<3).allSatisfy { n.image($0) == s.image($0) })
        }
        // A sheet, cut into frames again
        var o = Export.Sheets(); o.edge = 2; o.gap = 1; o.columns = 2
        let sheet = try Export.sheet(s, o), t = try host.take(sheet, cutting: Cutting(61, 47, edge: 2, gap: 1), size: size), n = try t.sprite("New")
        #expect(n.times.count == 3 && (0..<3).allSatisfy { n.image($0) == s.image($0) })
        // Into a sprite with another palette: the same colours, added
        var k = Sprite(80, 80, Colours.ready[3])
        let r = try k.add(t, .frames, name: "x")
        #expect(r.changed == 0 && k.times.count == 4)
        let a = k.image(1), b = s.image(0)
        #expect((0..<47).allSatisfy { y in Array(a[(y + 16) * 80 + 9..<(y + 16) * 80 + 70]) == Array(b[y * 61..<(y + 1) * 61]) })
        // Too many colours without a way to reduce them is refused, not done quietly
        let many = try PNG.write((0..<400).map { Colour(UInt8($0 % 256), UInt8($0 / 256), 9).bits }, 20, 20)
        #expect(throws: Trouble.self) { try host.take(many, size: (20, 20)) }
        #expect(try host.take(many, reduction: Reduction(.new(16)), size: (20, 20)).colours.count <= 16)
        let two = Reduction(.these([.black, .white]), hasDots: true)
        #expect(try host.take(many, reduction: two, size: (20, 20)).colours == [.black, .white])
    }
    @Test func refusals() throws {
        var d = Dice(71)
        let s = random(&d, w: 30, h: 30, layers: 1), f = try Export.png(s, 0, scale: 1)
        #expect { try host.look(f.prefix(60)) } throws: { ($0 as? Trouble)?.text == Trouble.damaged.text }
        #expect(throws: Trouble.self) { try host.look(Data("hello".utf8)) }
        #expect(throws: Trouble.self) { try host.look(Data()) }
        #expect(throws: Trouble.self) { try host.take(f, size: (29, 30)) }
        var h = host; h.patience = 0; #expect(throws: Trouble.self) { try h.look(Data(count: 90 << 20)) }
        h = host; h.memory = 1; #expect(throws: Trouble.self) { try h.look(try Export.png(random(&d, w: 1_024, h: 1_024, frames: 1), 0, scale: 8)) }
        #expect(throws: Trouble.self) { try ReaderHost(URL(fileURLWithPath: "/usr/bin/true")).look(f) }
        #expect(throws: Trouble.self) { try ReaderHost(URL(fileURLWithPath: "/nowhere")).look(f) }
    }
    /// Another program under the same rules may not read, write, start anything or reach the network.
    @Test func isLockedIn() throws {
        let bed = try Bed(), secret = bed.file("secret")
        try Data("secret".utf8).write(to: secret)
        func run(_ tool: String, _ a: [String]) throws -> (Int32, String) {
            let p = Process(), o = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec"); p.arguments = ["-p", ReaderHost.rules(tool), tool] + a
            p.standardOutput = o; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
            try p.run()
            let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            return (p.terminationStatus, String(decoding: d, as: UTF8.self))
        }
        let real = URL(fileURLWithPath: secret.path).resolvingSymlinksInPath().path
        for path in [secret.path, real, "/private" + secret.path, NSHomeDirectory() + "/.zshrc", "/etc/passwd"] { let r = try run("/bin/cat", [path]); #expect(r.0 != 0 && r.1.isEmpty, "\(path)") }
        #expect(try run("/bin/ls", [NSHomeDirectory()]).1.isEmpty)
        #expect(try run("/usr/bin/touch", [bed.file("new").path]).0 != 0 && bed.names == ["secret"])
        #expect(try run("/bin/bash", ["-c", "/bin/echo hi"]).1.isEmpty)
        #expect(try run("/usr/bin/nc", ["-z", "-w", "1", "127.0.0.1", "22"]).0 != 0)
        // The tools themselves do start
        #expect(try run("/bin/cat", ["/System/Library/CoreServices/SystemVersion.plist"]).1.contains("macOS"))
    }
}
