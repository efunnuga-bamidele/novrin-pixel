import Foundation

/// Which frames go out, in which order. Frames of a part that plays both ways come twice in an animation, once in a sheet.
public struct Reel: Sendable {
    public var frames: [Int], times: [Int]
    public init(_ s: Sprite, part: Int? = nil) {
        frames = part.flatMap { id in s.parts.first { $0.id == id }?.order } ?? Array(s.times.indices)
        times = frames.map { s.times[$0] }
    }
}

/// What the frames of an export hold, looked at before anything is written, so that the app can say what will change.
public struct Survey: Sendable {
    /// All colours that appear, clear not counted; nil when there are more than 65,536.
    public var colours: Int?
    var list: [UInt32]?
    /// The most colours in one frame.
    public var most = 0
    public var hasClear = false, hasHalf = false

    /// `whole` counts half-clear dots as GIF will show them: clear or full.
    public init(_ s: Sprite, _ frames: [Int], whole: Bool = false, stop: Flag? = nil) throws {
        var all = Counter(), seen = Set<Int>()
        let c = Canvas()
        for f in frames where seen.insert(f).inserted {
            if stop?.isSet == true { throw Trouble.stopped }
            c.show(s, frame: f)
            var d = c.dots
            for v in d { let a = v >> 24; if a == 0 { hasClear = true } else if a < 255 { hasHalf = true } }
            if whole { for i in d.indices { d[i] = Self.whole(d[i]) }; if !hasClear { hasClear = d.contains(0) } }
            var one = Counter()
            one.add(d); all.add(d)
            most = max(most, one.isOver ? Counter.most + 1 : one.count)
        }
        colours = all.isOver ? nil : all.count
        list = all.isOver ? nil : all.order
    }
    static func whole(_ v: UInt32) -> UInt32 { v >> 24 >= 128 ? v | 0xFF00_0000 : 0 }
}

/// Everything that leaves the app as a picture.
public enum Export {
    private static func check(_ w: Int, _ h: Int) throws { guard w <= Limits.outSide, h <= Limits.outSide else { throw Trouble("The picture would have \(w.formatted()) × \(h.formatted()) dots. At most \(Limits.outSide.formatted()) on a side are possible; choose a smaller size.") } }

    public static func png(_ s: Sprite, _ f: Int, scale: Int) throws -> Data {
        try check(s.width * scale, s.height * scale)
        return try PNG.write(s.image(f), s.width, s.height, scale: scale)
    }
    public static func apng(_ s: Sprite, _ r: Reel, scale: Int, loops: Bool = true, stop: Flag? = nil, progress: (Double) -> Void = { _ in }) throws -> Data {
        try check(s.width * scale, s.height * scale)
        let v = try Survey(s, r.frames, stop: stop), c = Canvas()
        return try PNG.animate(s.width, s.height, times: r.times, colours: v.list.map { (v.hasClear ? [0] : []) + $0 }, scale: scale, loops: loops, stop: stop, progress: progress) { c.show(s, frame: r.frames[$0]); return c.dots }
    }
    /// Half-clear dots become clear or full. Frames with too many colours are reduced, each by itself. The app says both before.
    public static func gif(_ s: Sprite, _ r: Reel, scale: Int, loops: Bool = true, stop: Flag? = nil, progress: (Double) -> Void = { _ in }) throws -> Data {
        try check(s.width * scale, s.height * scale)
        let v = try Survey(s, r.frames, whole: true, stop: stop), c = Canvas(), room = v.hasClear ? 255 : 256
        return try GIF.write(s.width, s.height, times: r.times, colours: v.most <= room ? v.list : nil, hasClear: v.hasClear, scale: scale, loops: loops, stop: stop, progress: progress) {
            c.show(s, frame: r.frames[$0])
            let d = c.dots.map(Survey.whole)
            guard v.most > room else { return d }
            var k = Counter()
            k.add(d)
            if !k.isOver, k.count <= room { return d }
            let list = k.reduced(to: room)
            var m = Matcher(list)
            return m.numbers(d, s.width).map { $0 == 0 ? 0 : list[Int($0) - 1].bits }
        }
    }
    /// What GIF cannot hold of this sprite, in words. Empty when nothing changes.
    public static func gifNotes(_ s: Sprite, _ r: Reel, stop: Flag? = nil) throws -> [String] {
        let v = try Survey(s, r.frames, whole: true, stop: stop)
        var n: [String] = []
        if v.hasHalf { n.append("GIF has no half-clear colours: they become clear or full.") }
        if v.most > (v.hasClear ? 255 : 256) { n.append("Some frames have more colours than GIF can hold (\(v.hasClear ? 255 : 256)); they get the closest ones.") }
        if r.times.contains(where: { $0 < 20 }) { n.append("GIF viewers slow down frames shorter than 20 ms; they become 20 ms, and the whole gets longer.") }
        if r.times.contains(where: { $0 % 10 != 0 }) { n.append("GIF counts in hundredths of a second: times are rounded by less than that.") }
        return n
    }

    // MARK: Sprite sheet

    public enum Layout: String, CaseIterable, Sendable, Codable { case grid, row, column, parts }
    public struct Sheets: Equatable, Sendable, Codable {
        public var layout = Layout.grid, columns = 0, edge = 0, gap = 0, scale = 1
        public init() {}
    }
    /// Where each frame goes, in dots before enlarging.
    public struct Plan: Sendable {
        public let width: Int, height: Int
        public let places: [(frame: Int, x: Int, y: Int)]
    }
    public static func plan(_ s: Sprite, _ o: Sheets, part: Int? = nil) throws -> Plan {
        let only = part.flatMap { id in s.parts.first { $0.id == id } }, all = only.map { Array($0.from...$0.to) } ?? Array(s.times.indices)
        var rows: [[Int]]
        switch o.layout {
        case .row: rows = [all]
        case .column: rows = all.map { [$0] }
        case .grid:
            let n = o.columns > 0 ? min(o.columns, all.count) : max(1, Int((Double(all.count * s.height) / Double(s.width)).squareRoot().rounded(.up)))
            rows = stride(from: 0, to: all.count, by: min(n, all.count)).map { Array(all[$0..<min($0 + min(n, all.count), all.count)]) }
        case .parts:
            // A frame in two parts stands in both rows; frames in no part come last
            rows = s.parts.filter { only == nil || $0.id == only!.id }.map { Array($0.from...$0.to) }
            let rest = all.filter { f in !rows.contains { $0.contains(f) } }
            if !rest.isEmpty { rows.append(rest) }
        }
        let edge = max(0, o.edge), gap = max(0, o.gap), w = rows.map(\.count).max()!
        let p = Plan(width: 2 * edge + w * s.width + (w - 1) * gap, height: 2 * edge + rows.count * s.height + (rows.count - 1) * gap,
                     places: rows.enumerated().flatMap { y, r in r.enumerated().map { x, f in (f, edge + x * (s.width + gap), edge + y * (s.height + gap)) } })
        try check(p.width * o.scale, p.height * o.scale)
        return p
    }
    public static func sheet(_ s: Sprite, _ o: Sheets, part: Int? = nil, stop: Flag? = nil, progress: (Double) -> Void = { _ in }) throws -> Data {
        let p = try plan(s, o, part: part), v = try Survey(s, p.places.map(\.frame), stop: stop)
        // Between the frames it is clear
        let isTight = p.places.count * s.count == p.width * p.height
        var rows: [Int: [(x: Int, dots: [UInt32])]] = [:], line = [UInt32](repeating: 0, count: p.width)
        let c = Canvas()
        return try PNG.write(p.width, p.height, colours: v.list.map { (v.hasClear || !isTight ? [0] : []) + $0 }, scale: o.scale, stop: stop) { y in
            // Only the frames of the row that is being written stand in memory
            for e in p.places where e.y == y { c.show(s, frame: e.frame); rows[y, default: []].append((e.x, c.dots)) }
            for k in rows.keys where k + s.height <= y { rows[k] = nil }
            for i in line.indices { line[i] = 0 }
            for (k, r) in rows { for e in r { line.replaceSubrange(e.x..<e.x + s.width, with: e.dots[(y - k) * s.width..<(y - k + 1) * s.width]) } }
            progress(Double(y + 1) / Double(p.height))
            return line[...]
        }
    }
    /// Places and times of the frames in the form that many game tools read.
    public static func describe(_ s: Sprite, _ o: Sheets, part: Int? = nil, name: String, image: String) throws -> Data {
        let p = try plan(s, o, part: part), k = o.scale
        struct Rect: Encodable { let x: Int, y: Int, w: Int, h: Int }
        struct Size: Encodable { let w: Int, h: Int }
        struct Frame: Encodable { let filename: String, frame: Rect, rotated = false, trimmed = false, spriteSourceSize: Rect, sourceSize: Size, duration: Int }
        struct Tag: Encodable { let name: String, from: Int, to: Int, direction: String }
        struct Meta: Encodable { let app = "Novrin Pixel", version = "1", image: String, format = "RGBA8888", size: Size, scale: String, frameTags: [Tag] }
        struct All: Encodable { let frames: [Frame], meta: Meta }
        // Numbers of the frames as they stand in this file
        var first: [Int: Int] = [:]
        for (i, e) in p.places.enumerated() where first[e.frame] == nil { first[e.frame] = i }
        // With one row for each part a run may stand somewhere else; the tag names the row that belongs to it
        var tags: [Tag] = [], at = 0
        for t in s.parts where part == nil || t.id == part {
            let n = t.to - t.from + 1
            if o.layout == .parts { tags.append(Tag(name: t.name, from: at, to: at + n - 1, direction: Self.word(t.way))); at += n } else if let a = first[t.from] { tags.append(Tag(name: t.name, from: a, to: a + n - 1, direction: Self.word(t.way))) }
        }
        let frames = p.places.map { e in Frame(filename: "\(name) \(e.frame + 1)", frame: Rect(x: e.x * k, y: e.y * k, w: s.width * k, h: s.height * k), spriteSourceSize: Rect(x: 0, y: 0, w: s.width * k, h: s.height * k), sourceSize: Size(w: s.width * k, h: s.height * k), duration: s.times[e.frame]) }
        let j = JSONEncoder()
        j.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try j.encode(All(frames: frames, meta: Meta(image: image, size: Size(w: p.width * k, h: p.height * k), scale: "\(k)", frameTags: tags)))
    }
    private static func word(_ w: Part.Way) -> String { switch w { case .forward: "forward"; case .backward: "reverse"; case .both: "pingpong" } }

    // MARK: Icons

    public enum Fit: Equatable, Sendable { case exact(Int), rim(Int), average(Int), none }
    public static let icons = [16, 32, 64, 128, 256, 512, 1_024]
    /// How a square of `side` dots is made from this canvas.
    public static func fit(_ w: Int, _ h: Int, _ side: Int) -> Fit {
        let m = max(w, h)
        if m <= side { let k = side / m; return w == h && side % m == 0 ? .exact(k) : .rim(k) }
        return w == h && m % side == 0 ? .average(m / side) : .none
    }
    public static func icon(_ s: Sprite, _ f: Int, _ side: Int) -> [UInt32]? {
        let d = s.image(f), w = s.width, h = s.height
        var o = [UInt32](repeating: 0, count: side * side)
        switch fit(w, h, side) {
        case .none: return nil
        case .exact(let k), .rim(let k):
            let x0 = (side - w * k) / 2, y0 = (side - h * k) / 2
            for y in 0..<h * k { for x in 0..<w * k { o[(y0 + y) * side + x0 + x] = d[y / k * w + x / k] } }
        case .average(let k):
            for y in 0..<side { for x in 0..<side {
                var r = 0, g = 0, b = 0, a = 0
                for v in 0..<k { for u in 0..<k { let c = Colour(bits: d[(y * k + v) * w + x * k + u]), z = Int(c.a); r += Int(c.r) * z; g += Int(c.g) * z; b += Int(c.b) * z; a += z } }
                if a > 0 { o[y * side + x] = Colour(UInt8((r + a / 2) / a), UInt8((g + a / 2) / a), UInt8((b + a / 2) / a), UInt8((a + k * k / 2) / (k * k))).bits }
            } }
        }
        for i in o.indices where o[i] >> 24 == 0 { o[i] = 0 }
        return o
    }
    /// The icon file of the Mac: a mark, the length, then a PNG for each size.
    public static func icns(_ all: [Int: Data]) -> Data {
        var body = Data()
        for (name, side) in [("icp4", 16), ("icp5", 32), ("ic11", 32), ("ic12", 64), ("ic07", 128), ("ic13", 256), ("ic08", 256), ("ic14", 512), ("ic09", 512), ("ic10", 1_024)] { if let d = all[side] { body += Data(name.utf8) + PNG.big(d.count + 8) + d } }
        return Data("icns".utf8) + PNG.big(body.count + 8) + body
    }
    /// Writes a folder with all sizes that can be made. Gives back the folder.
    public static func writeIcons(_ s: Sprite, _ f: Int, name: String, in place: URL) throws -> URL {
        var all: [Int: Data] = [:]
        for side in icons { if let d = icon(s, f, side) { all[side] = try PNG.write(d, side, side) } }
        guard !all.isEmpty else { throw Trouble("This canvas fits none of the icon sizes.") }
        let u = try Disk.folder(name + " icon", in: place)
        for (side, d) in all { try Disk.save(d, to: u.appendingPathComponent("\(name) \(side).png"), .fresh) }
        try Disk.save(icns(all), to: u.appendingPathComponent("\(name).icns"), .fresh)
        return u
    }
    public static func writeFrames(_ s: Sprite, _ r: Reel, name: String, scale: Int, in place: URL, stop: Flag? = nil, progress: (Double) -> Void = { _ in }) throws -> URL {
        try check(s.width * scale, s.height * scale)
        let u = try Disk.folder(name + " frames", in: place), wide = max(3, String(r.frames.count).count), c = Canvas()
        for (i, f) in r.frames.enumerated() {
            if stop?.isSet == true { throw Trouble("Stopped. \(i) of \(r.frames.count) frames are in “\(u.lastPathComponent)”.", .stopped) }
            c.show(s, frame: f)
            let n = String(i + 1)
            try Disk.save(PNG.write(c.dots, s.width, s.height, scale: scale), to: u.appendingPathComponent("\(name) \(String(repeating: "0", count: wide - n.count))\(n).png"), .fresh)
            progress(Double(i + 1) / Double(r.frames.count))
        }
        return u
    }
}
