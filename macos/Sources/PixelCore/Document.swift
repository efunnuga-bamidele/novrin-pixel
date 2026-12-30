import Compression
import Darwin
import Foundation
import zlib

/// The form of `.npixel` files and of the working copy; it is described in docs/design.md.
enum Form {
    static let head = Data("NOVRINPIXEL\n".utf8), tail = Data("NPIXELED".utf8), version: UInt32 = 1
    static let start = 16, end = 24, record = 20
    enum Kind: UInt32 { case block = 0x4B43_4C42, sheet = 0x5445_4853, tile = 0x454C_4954, info = 0x4F46_4E49 }

    static func crc(_ d: Data) -> UInt32 { d.withUnsafeBytes { UInt32(crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, uInt(d.count))) } }

    struct Info: Codable {
        var width: Int, height: Int, colours: Colours, layers: [Layer], times: [Int], parts: [Part], layer: Int, frame: Int, lost: Int
        /// Places of the sheets, 0 is empty; for each layer its frames.
        var cels: [[Int]], choice: Int
        var tileWidth: Int?, tileHeight: Int?, tiles: [Int]
        var origin: Origin?
    }
}

/// The user's file that a sprite belongs to.
public struct Origin: Codable, Equatable, Sendable {
    public var path: String, stamp: Stamp?
    /// Something is not in the file yet.
    public var isChanged = false
    public init(path: String, stamp: Stamp?, isChanged: Bool = false) { self.path = path; self.stamp = stamp; self.isChanged = isChanged }
}

/// Writes records one after the other and remembers what is written already.
final class Recorder {
    private let file: Int32
    private(set) var length: Int
    private var room = Data()
    private var blocks: [UInt64: Int] = [:], sheets: [UInt64: Int] = [:], tiles: [UInt64: Int] = [:]
    /// Bytes of each record that is still in use, for the working copy.
    private var sizes: [Int: Int] = [:]

    init(_ f: Int32) throws {
        file = f
        room = Form.head + Self.little(Form.version)
        length = room.count
        try flush()
    }
    static func little<T: FixedWidthInteger>(_ v: T) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
    private func flush() throws { if !room.isEmpty { try Disk.write(file, room); room.removeAll(keepingCapacity: true) } }

    private func put(_ k: Form.Kind, _ d: Data, packs: Bool = true) throws -> Int {
        var c = d, packing: UInt32 = 0
        if packs, d.count > 64 {
            let n = d.count
            let small = [UInt8](unsafeUninitializedCapacity: n) { o, m in m = d.withUnsafeBytes { compression_encode_buffer(o.baseAddress!, n, $0.bindMemory(to: UInt8.self).baseAddress!, n, nil, COMPRESSION_LZ4) } }
            if !small.isEmpty, small.count < n * 9 / 10 { c = Data(small); packing = 1 }
        }
        let at = length
        room += Self.little(k.rawValue) + Self.little(packing) + Self.little(UInt32(c.count)) + Self.little(UInt32(d.count)) + Self.little(Form.crc(c))
        room += c
        length += Form.record + c.count
        sizes[at] = Form.record + c.count
        if room.count > 1 << 22 { try flush() }
        return at
    }
    private func numbers(_ c: [UInt16]) -> Data { c.withUnsafeBytes { Data($0) } }
    private func put(_ b: Block) throws -> Int {
        if let p = blocks[b.id] { return p }
        let d: Data = switch b.form {
        case .one(let v): Data([1]) + Self.little(v)
        case .four(let t, let c): Data([4, UInt8(t.count)]) + numbers(t) + Data(c)
        case .eight(let c): Data([8]) + Data(c)
        case .sixteen(let c): Data([16]) + numbers(c)
        }
        let p = try put(.block, d)
        blocks[b.id] = p
        return p
    }
    private func put(_ s: Sheet) throws -> Int {
        if let p = sheets[s.id] { return p }
        var d = Self.little(UInt32(s.width)) + Self.little(UInt32(s.height))
        for b in s.blocks { d += Self.little(UInt64(try b.map(put) ?? 0)) }
        let p = try put(.sheet, d)
        sheets[s.id] = p
        return p
    }
    /// Everything that is new in this sprite, then its description and the end mark.
    func add(_ s: Sprite, _ origin: Origin?, stop: Flag? = nil, progress: (Double) -> Void = { _ in }) throws {
        var cels: [[Int]] = []
        for (l, row) in s.cels.enumerated() {
            cels.append(try row.map { c in if stop?.isSet == true { throw Trouble.stopped }; return try c.map(put) ?? 0 })
            progress(Double(l + 1) / Double(s.cels.count))
        }
        let choice = try s.choice.map(put) ?? 0
        let set = try (s.tiles?.tiles ?? []).map { t in if let p = tiles[t.id] { return p }; let p = try put(.tile, numbers(t.cells)); tiles[t.id] = p; return p }
        let i = Form.Info(width: s.width, height: s.height, colours: s.colours, layers: s.layers, times: s.times, parts: s.parts, layer: s.layer, frame: s.frame, lost: s.lost, cels: cels, choice: choice, tileWidth: s.tiles?.width, tileHeight: s.tiles?.height, tiles: set, origin: origin)
        let before = length
        let at = try put(.info, JSONEncoder().encode(i))
        let e = Self.little(UInt64(at)) + Self.little(UInt32(length - before))
        room += e + Self.little(Form.crc(e)) + Form.tail
        length += Form.end
        try flush()
    }
    /// How many bytes of the file belong to this sprite.
    func use(of s: Sprite) -> Int {
        var n = 0, seen = Set<UInt64>()
        for row in s.cels + [[s.choice]] { for case let c? in row where seen.insert(c.id).inserted {
            n += sizes[sheets[c.id] ?? 0] ?? 0
            for case let b? in c.blocks where seen.insert(b.id).inserted { n += sizes[blocks[b.id] ?? 0] ?? 0 }
        } }
        for t in s.tiles?.tiles ?? [] where seen.insert(t.id).inserted { n += sizes[tiles[t.id] ?? 0] ?? 0 }
        return n
    }
}

/// Reads a file of this form. Everything is checked before it is used.
struct Loader {
    let data: Data
    /// Goes on with empty blocks where something is damaged, and counts them.
    let isRescue: Bool
    private(set) var missing = 0
    private var blocks: [Int: Block] = [:], sheets: [Int: Sheet?] = [:]
    init(_ d: Data, rescue: Bool) { data = d; isRescue = rescue }

    private func number<T: FixedWidthInteger>(_ at: Int, _: T.Type) -> T { data.withUnsafeBytes { T(littleEndian: $0.loadUnaligned(fromByteOffset: at, as: T.self)) } }
    private func content(_ at: Int, _ k: Form.Kind, most: Int) throws -> Data {
        guard at >= Form.start, at <= data.count - Form.record, number(at, UInt32.self) == k.rawValue else { throw Trouble.damaged }
        let packing = number(at + 4, UInt32.self), n = Int(number(at + 8, UInt32.self)), whole = Int(number(at + 12, UInt32.self))
        guard n <= data.count - at - Form.record, whole <= most, packing <= 1, packing == 1 || n == whole else { throw Trouble.damaged }
        let c = data[data.startIndex + at + Form.record..<data.startIndex + at + Form.record + n]
        guard Form.crc(Data(c)) == number(at + 16, UInt32.self) else { throw Trouble.damaged }
        if packing == 0 { return Data(c) }
        var m = 0
        // One byte more than there may be, to see when there is too much
        let out = [UInt8](unsafeUninitializedCapacity: whole + 1) { o, k in k = c.withUnsafeBytes { compression_decode_buffer(o.baseAddress!, whole + 1, $0.bindMemory(to: UInt8.self).baseAddress!, n, nil, COMPRESSION_LZ4) }; m = k }
        guard m == whole else { throw Trouble.damaged }
        return Data(out)
    }
    private func numbers(_ d: Data) -> [UInt16] { let d = Data(d); return d.withUnsafeBytes { b in (0..<d.count / 2).map { UInt16(littleEndian: b.loadUnaligned(fromByteOffset: $0 * 2, as: UInt16.self)) } } }

    private mutating func block(_ at: Int) throws -> Block {
        if let b = blocks[at] { return b }
        let d = try content(at, .block, most: Block.count * 2 + 1)
        guard let f = d.first else { throw Trouble.damaged }
        let form: Block.Form
        switch f {
        case 1: guard d.count == 3 else { throw Trouble.damaged }; form = .one(numbers(d[1...])[0])
        case 4:
            guard d.count > 1, case let n = Int(d[1]), (1...16).contains(n), d.count == 2 + n * 2 + Block.count / 2 else { throw Trouble.damaged }
            let c = Array(d[(2 + n * 2)...])
            guard c.allSatisfy({ $0 & 15 < n && $0 >> 4 < n }) else { throw Trouble.damaged }
            form = .four(table: numbers(d[2..<2 + n * 2]), c)
        case 8: guard d.count == Block.count + 1 else { throw Trouble.damaged }; form = .eight(Array(d[1...]))
        case 16: guard d.count == Block.count * 2 + 1 else { throw Trouble.damaged }; form = .sixteen(numbers(d[1...]))
        default: throw Trouble.damaged
        }
        let b = Block(form)
        blocks[at] = b
        return b
    }
    private static func isRight(_ b: Block, _ most: UInt16, isMap: Bool) -> Bool {
        func ok(_ v: UInt16) -> Bool { isMap ? v & 0x8000 == 0 && v & 0xFFF <= most && (v & 0xFFF != 0 || v == 0) : v <= most }
        return switch b.form { case .one(let v): ok(v); case .four(let t, _): t.allSatisfy(ok); case .eight(let c): c.allSatisfy { ok(UInt16($0)) }; case .sixteen(let c): c.allSatisfy(ok) }
    }
    /// `most` is the highest number that may stand in it.
    private mutating func sheet(_ at: Int, _ w: Int, _ h: Int, most: UInt16, isMap: Bool = false) throws -> Sheet? {
        if at == 0 { return nil }
        if let s = sheets[at] { if let s { guard s.width == w, s.height == h, s.blocks.allSatisfy({ $0.map { Self.isRight($0, most, isMap: isMap) } ?? true }) else { throw Trouble.damaged } }; return s }
        let n = Sheet.across(w) * Sheet.across(h)
        do {
            let d = try content(at, .sheet, most: 8 + n * 8)
            guard d.count == 8 + n * 8, d.withUnsafeBytes({ Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 0, as: UInt32.self))) == w && Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self))) == h }) else { throw Trouble.damaged }
            var all: [Block?] = []
            for i in 0..<n {
                let p = d.withUnsafeBytes { UInt64(littleEndian: $0.loadUnaligned(fromByteOffset: 8 + i * 8, as: UInt64.self)) }
                if p == 0 { all.append(nil); continue }
                do {
                    guard p < UInt64(data.count) else { throw Trouble.damaged }
                    let b = try block(Int(p))
                    guard Self.isRight(b, most, isMap: isMap) else { throw Trouble.damaged }
                    all.append(b)
                } catch { guard isRescue else { throw error }; missing += 1; all.append(nil) }
                if Block.living > Limits.memory { throw Trouble("This sprite needs more memory than this Mac has.", .tooLarge) }
            }
            let s = all.allSatisfy { $0 == nil } ? nil : Sheet(w, h, blocks: all)
            sheets[at] = .some(s)
            return s
        } catch let e as Trouble { guard isRescue, e.kind == .damaged else { throw e }; missing += 1; sheets[at] = .some(nil); return nil }
    }

    /// Where the newest complete end stands. In a file of the user it must be the very last thing.
    private func info(anywhere: Bool) -> Form.Info? {
        func at(_ e: Int) -> Form.Info? {
            guard e >= Form.start + Form.end, data[data.startIndex + e - 8..<data.startIndex + e] == Form.tail else { return nil }
            let p = number(e - Form.end, UInt64.self), n = Int(number(e - 16, UInt32.self)), c = Data(data[data.startIndex + e - Form.end..<data.startIndex + e - 12])
            guard Form.crc(c) == number(e - 12, UInt32.self), p <= UInt64(e), Int(p) + n + Form.end == e, let d = try? content(Int(p), .info, most: Limits.infoBytes) else { return nil }
            return try? JSONDecoder().decode(Form.Info.self, from: d)
        }
        if let i = at(data.count) { return i }
        guard anywhere else { return nil }
        var before = data.endIndex
        // From the back to the front
        while let r = data.range(of: Form.tail, options: .backwards, in: data.startIndex..<before) {
            if let i = at(r.upperBound - data.startIndex) { return i }
            before = r.upperBound - 1
            if before <= data.startIndex { break }
        }
        return nil
    }

    mutating func sprite(anywhere: Bool) throws -> (sprite: Sprite, origin: Origin?) {
        guard data.count >= Form.start, data.prefix(Form.head.count) == Form.head else { throw Trouble("This is not a sprite of Novrin Pixel, or its beginning is damaged.", .damaged) }
        guard number(12, UInt32.self) == Form.version else { throw Trouble("It was made by a newer version of Novrin Pixel. This version does not open it, and does not change it.", .newer) }
        guard let i = info(anywhere: anywhere || isRescue) else { throw Trouble.damaged }
        let n = i.colours.list.count, names = i.layers.map(\.name) + i.parts.map(\.name) + [i.colours.name]
        guard (1...Limits.side).contains(i.width), (1...Limits.side).contains(i.height), (1...Limits.colours).contains(n), i.colours.list.allSatisfy({ $0.a > 0 }),
              (1...Limits.layers).contains(i.layers.count), (1...Limits.frames).contains(i.times.count), i.layers.count * i.times.count <= Limits.cels, i.cels.count == i.layers.count, i.cels.allSatisfy({ $0.count == i.times.count }),
              i.times.allSatisfy(Limits.times.contains), names.allSatisfy({ $0.count <= Limits.name }), i.layers.allSatisfy({ (0...100).contains($0.strength) }), Set(i.layers.map(\.id)).count == i.layers.count,
              i.parts.count <= Limits.parts, i.parts.allSatisfy({ $0.from >= 0 && $0.from <= $0.to && $0.to < i.times.count }), Set(i.parts.map(\.id)).count == i.parts.count, (i.layers.map(\.id) + i.parts.map(\.id)).allSatisfy({ (0..<Int.max / 2).contains($0) }),
              i.layers.indices.contains(i.layer), i.times.indices.contains(i.frame), i.lost >= 0, i.lost < 1 << 40, i.tiles.count <= Limits.tiles, (i.cels.flatMap { $0 } + i.tiles + [i.choice]).allSatisfy({ $0 >= 0 && $0 < data.count }) else { throw Trouble.damaged }
        var set: TileSet?
        if let w = i.tileWidth, let h = i.tileHeight {
            guard Limits.tile.contains(w), Limits.tile.contains(h) else { throw Trouble.damaged }
            var known: [Int: Tile] = [:]
            set = TileSet(w, h, try i.tiles.map { at in
                if let t = known[at] { return t }
                do {
                    let d = try content(at, .tile, most: w * h * 2)
                    let c = numbers(d)
                    guard c.count == w * h, c.allSatisfy({ $0 <= n }) else { throw Trouble.damaged }
                    let t = Tile(c); known[at] = t
                    return t
                } catch { guard isRescue else { throw error }; missing += 1; return Tile(Array(repeating: 0, count: w * h)) }
            })
        } else { guard i.tiles.isEmpty, !i.layers.contains(where: \.isTiles) else { throw Trouble.damaged } }
        var cels: [[Sheet?]] = []
        for (l, row) in zip(i.layers, i.cels) {
            var r: [Sheet?] = []
            for at in row {
                if l.isTiles, let t = set { r.append(try sheet(at, (i.width + t.width - 1) / t.width, (i.height + t.height - 1) / t.height, most: UInt16(t.tiles.count), isMap: true)) } else { r.append(try sheet(at, i.width, i.height, most: UInt16(n))) }
            }
            cels.append(r)
        }
        var s = Sprite(width: i.width, height: i.height, colours: i.colours, layers: i.layers, times: i.times, cels: cels, parts: i.parts, tiles: set)
        s.choice = try sheet(i.choice, i.width, i.height, most: 1)
        s.go(layer: i.layer, frame: i.frame)
        s.lost = i.lost + missing
        return (s, i.origin)
    }
}

/// Sprites in files of the user.
public enum SpriteFile {
    public static let ending = "npixel"
    /// With `rescue`, whatever can be read of a damaged file. `missing` is the number of parts that could not.
    public static func open(_ u: URL, rescue: Bool = false) throws -> (sprite: Sprite, stamp: Stamp, missing: Int) {
        let (d, stamp) = try Disk.read(u, most: Limits.fileBytes)
        var l = Loader(d, rescue: rescue)
        let r = try l.sprite(anywhere: false)
        return (r.sprite, stamp, l.missing)
    }
    /// A sprite that is damaged or from a newer version is never replaced, also not when the save panel has asked.
    public static func mayReplace(_ u: URL) throws {
        guard u.pathExtension.lowercased() == ending, Stamp(u) != nil else { return }
        do { _ = try open(u) } catch let e as Trouble where e.kind == .newer { throw Trouble("There is a sprite from a newer version with this name. Choose another name.") } catch let e as Trouble where e.kind == .damaged { throw Trouble("There is a damaged sprite with this name, and something may still be read from it. Choose another name.") } catch { throw Trouble("The sprite that has this name now could not be checked. Choose another name.") }
    }
    @discardableResult public static func save(_ s: Sprite, to u: URL, _ rule: Disk.Rule, stop: Flag? = nil, progress: @escaping (Double) -> Void = { _ in }) throws -> Stamp {
        try Disk.save(to: u, rule, { try Recorder($0).add(s, nil, stop: stop) { progress($0 * 0.6) } }) { half in
            // What is on the disk now, compared dot by dot
            var l = Loader(try Disk.read(half, most: Limits.fileBytes).data, rescue: false)
            guard let r = try? l.sprite(anywhere: false).sprite, Sprite.isSame(r, s) else { throw Trouble("The disk did not keep what was written.") }
            if stop?.isSet == true { throw Trouble.stopped }
            progress(1)
        }
    }
}

/// The safety copy of a sprite, in a folder of the app. It only grows, so a crash in the middle of writing leaves what was there before.
/// Used by one thread at a time.
public final class WorkCopy: @unchecked Sendable {
    public let folder: URL
    private var file: Int32 = -1, lock: Int32 = -1, recorder: Recorder?
    /// What has gone wrong in the middle leaves a file that nothing may be added to.
    private var isSpoiled = false
    /// The smallest file that is worth packing together.
    var slack = 64 << 20
    static let name = "sprite", look = "look.png"

    private init(_ f: URL) throws {
        folder = f
        lock = try Disk.open(f.appendingPathComponent("lock").path, O_RDWR | O_CREAT, mode: 0o600)
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { close(lock); lock = -1; throw Trouble("It is open in another copy of the app.") }
    }
    deinit { if file >= 0 { close(file) }; // Let go by word: a helper that is just being started holds a second hand on it for a moment
        if lock >= 0 { flock(lock, LOCK_UN); close(lock) } }

    public static func new(in works: URL) throws -> WorkCopy {
        try FileManager.default.createDirectory(at: works, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let f = works.appendingPathComponent(UUID().uuidString, isDirectory: true)
        guard mkdir(f.path, 0o700) == 0 else { throw Trouble.system() }
        return try WorkCopy(f)
    }
    private var place: URL { folder.appendingPathComponent(Self.name) }

    /// Writes what is new. After an error the copy before is still valid.
    public func save(_ s: Sprite, _ origin: Origin?) throws {
        if let r = recorder, !isSpoiled, r.length < slack || r.use(of: s) * 2 > r.length {
            isSpoiled = true
            try r.add(s, origin)
            try sync()
            isSpoiled = false
            return
        }
        // Anew, beside the old one
        let half = folder.appendingPathComponent(Self.name + ".new")
        unlink(half.path)
        let f = try Disk.open(half.path, O_WRONLY | O_CREAT | O_EXCL, mode: 0o600)
        do {
            let r = try Recorder(f)
            try r.add(s, origin)
            try Disk.sync(f)
            guard rename(half.path, place.path) == 0 else { throw Trouble.system() }
            if file >= 0 { close(file) }
            file = f; recorder = r; isSpoiled = false
        } catch { close(f); unlink(half.path); throw error }
        let d = Darwin.open(folder.path, O_RDONLY | O_CLOEXEC)
        if d >= 0 { fsync(d); close(d) }
    }
    private func sync() throws { if fsync(file) != 0 { throw Trouble.system() } }

    /// Opens a copy that was left. What cannot be read is counted; the next save writes it anew.
    public static func reopen(_ f: URL) throws -> (copy: WorkCopy, sprite: Sprite, origin: Origin?, missing: Int) {
        let c = try WorkCopy(f), d = try Disk.read(c.place, most: Limits.fileBytes).data
        var l = Loader(d, rescue: false)
        do { let r = try l.sprite(anywhere: true); return (c, r.sprite, r.origin, 0) } catch let e as Trouble where e.kind == .damaged {
            l = Loader(d, rescue: true)
            let r = try l.sprite(anywhere: true)
            // An incomplete sprite no longer knows its file, so it cannot take the place of the complete one
            return (c, r.sprite, l.missing > 0 ? nil : r.origin, l.missing)
        }
    }

    /// What the first page shows of a copy.
    public struct About: Sendable { public let folder: URL, origin: Origin?, width: Int, height: Int, frames: Int, date: Date }
    /// Copies that nobody has open, the newest first.
    public static func left(in works: URL) -> [About] {
        let all = (try? FileManager.default.contentsOfDirectory(at: works, includingPropertiesForKeys: nil)) ?? []
        return all.compactMap { f -> About? in
            guard UUID(uuidString: f.lastPathComponent) != nil, let s = Stamp(f.appendingPathComponent(name)) else { return nil }
            let l = Darwin.open(f.appendingPathComponent("lock").path, O_RDWR | O_CLOEXEC)
            if l >= 0 { defer { flock(l, LOCK_UN); close(l) }; guard flock(l, LOCK_EX | LOCK_NB) == 0 else { return nil } }
            let n = (try? Data(contentsOf: f.appendingPathComponent("about"))).flatMap { try? JSONDecoder().decode(Note.self, from: $0) }
            return About(folder: f, origin: n?.origin, width: n?.width ?? 0, height: n?.height ?? 0, frames: n?.frames ?? 0, date: Date(timeIntervalSince1970: Double(s.seconds)))
        }.sorted { $0.date > $1.date }
    }
    private struct Note: Codable { var origin: Origin?, width: Int, height: Int, frames: Int }
    /// A small picture and a few words for the first page. Losing them loses nothing.
    public func note(_ s: Sprite, _ o: Origin?, look: Data?) {
        try? JSONEncoder().encode(Note(origin: o, width: s.width, height: s.height, frames: s.times.count)).write(to: folder.appendingPathComponent("about"), options: .atomic)
        if let look { try? look.write(to: folder.appendingPathComponent(Self.look), options: .atomic) }
    }
    public static func delete(left f: URL) -> Bool {
        guard UUID(uuidString: f.lastPathComponent) != nil, let c = try? WorkCopy(f) else { return false }
        c.discard()
        return !FileManager.default.fileExists(atPath: f.path)
    }
    public func discard() { try? FileManager.default.removeItem(at: folder) }
}
