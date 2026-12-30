import Foundation
import zlib

/// One finished picture of a file, with the time it is seen.
public struct Shot: Sendable {
    public var dots: [UInt32], time: Int
}
/// What a file says about itself before its dots are read.
public struct Head: Sendable, Equatable, Codable {
    public var width: Int, height: Int
    /// Things the user should know, such as 16 bits that become 8.
    public var notes: [String] = []
}

/// PNG and APNG, read and written exactly: the numbers in the file are the numbers of the dots.
public enum PNG {
    static let mark: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]

    // MARK: Reading

    /// Hands over each frame, finished. Without animation that is one.
    static func read(_ d: Data, side: Int, frames most: Int, start: (Head) throws -> Void, _ each: (Shot) throws -> Void) throws {
        let b = [UInt8](d)
        guard b.count > 33, Array(b[0..<8]) == mark else { throw Trouble.damaged }
        func long(_ i: Int) -> Int { Int(b[i]) << 24 | Int(b[i + 1]) << 16 | Int(b[i + 2]) << 8 | Int(b[i + 3]) }
        func short(_ i: Int) -> Int { Int(b[i]) << 8 | Int(b[i + 1]) }
        var head = Head(width: 0, height: 0), bits = 0, kind = 0, isLaced = false
        var palette: [UInt32] = [], clear: [UInt8] = [], key: [Int]?
        struct Control { var w: Int, h: Int, x: Int, y: Int, time: Int, end: Int, mix: Int }
        var control: Control?, isAnimated = false, planned = 0, data: [Range<Int>] = [], picture: [Range<Int>] = [], isFirstShown = false
        var shown: [UInt32] = [], done = 0, work = 0, hasEnd = false, hasData = false

        func draw(_ parts: [Range<Int>], _ w: Int, _ h: Int) throws -> [UInt32] {
            // Each frame is handed on whole, so a small one on a large canvas costs as much
            work += max(w * h, shown.count)
            guard work <= Limits.work else { throw Trouble("There are too many dots in this animation.", .tooLarge) }
            return try dots(b, parts, w, h, bits, kind, isLaced, palette, clear, key)
        }
        func finish() throws {
            guard let c = control, !data.isEmpty else { return }
            guard done < most else { throw Trouble("This animation has more than \(most.formatted()) frames.", .tooLarge) }
            let p = try draw(data, c.w, c.h), before = shown
            for y in 0..<c.h { for x in 0..<c.w { let i = (c.y + y) * head.width + c.x + x, v = p[y * c.w + x]; shown[i] = c.mix == 0 ? v : Blend.over(v, shown[i]) } }
            // Dots without strength are all the same
            for i in shown.indices where shown[i] >> 24 == 0 { shown[i] = 0 }
            try each(Shot(dots: shown, time: c.time))
            done += 1
            switch c.end {
            case 1: for y in 0..<c.h { for x in 0..<c.w { shown[(c.y + y) * head.width + c.x + x] = 0 } }
            // The first frame has nothing before it to go back to
            case 2: shown = done == 1 ? Array(repeating: 0, count: shown.count) : before
            default: break
            }
            control = nil; data = []
        }

        var i = 8
        while i + 12 <= b.count {
            let n = long(i), at = i + 8
            guard n <= b.count - i - 12 else { throw Trouble.damaged }
            let name = String(decoding: b[i + 4..<i + 8], as: UTF8.self)
            let sum = b.withUnsafeBufferPointer { Int(crc32(0, $0.baseAddress! + i + 4, uInt(n + 4))) }
            // Also for parts that look like mere notes: a damaged name would hide clear colours or an animation
            guard sum == long(at + n) else { throw Trouble.damaged }
            guard i > 8 || name == "IHDR" else { throw Trouble.damaged }
            switch name {
            case "IHDR":
                guard i == 8, n == 13 else { throw Trouble.damaged }
                head.width = long(at); head.height = long(at + 4); bits = Int(b[at + 8]); kind = Int(b[at + 9]); isLaced = b[at + 12] == 1
                guard head.width > 0, head.height > 0, b[at + 10] == 0, b[at + 11] == 0, b[at + 12] <= 1, [0: [1, 2, 4, 8, 16], 2: [8, 16], 3: [1, 2, 4, 8], 4: [8, 16], 6: [8, 16]][kind]?.contains(bits) == true else { throw Trouble.damaged }
                guard head.width <= side, head.height <= side else { throw Trouble("The picture has \(head.width) × \(head.height) dots. At most \(side.formatted()) on a side can be read here.", .tooLarge) }
                if bits == 16 { head.notes.append("It has 16 bits for each colour; they become 8.") }
            case "PLTE":
                guard n % 3 == 0, n > 0, n <= 768, palette.isEmpty else { throw Trouble.damaged }
                palette = (0..<n / 3).map { Colour(b[at + $0 * 3], b[at + $0 * 3 + 1], b[at + $0 * 3 + 2]).bits }
            case "tRNS":
                switch kind {
                case 3: guard n <= palette.count else { throw Trouble.damaged }; clear = Array(b[at..<at + n])
                case 0: guard n == 2 else { throw Trouble.damaged }; key = [short(at)]
                case 2: guard n == 6 else { throw Trouble.damaged }; key = [short(at), short(at + 2), short(at + 4)]
                default: break
                }
            case "iCCP", "gAMA", "cICP": if !hasData { let t = "It brings its own colour profile. The numbers of the colours are kept as they are, so they can look a little different."; if !head.notes.contains(t) { head.notes.append(t) } }
            case "acTL":
                guard n == 8, !hasData else { throw Trouble.damaged }
                planned = long(at); isAnimated = planned > 0
            case "fcTL":
                guard isAnimated else { break }
                guard n == 26 else { throw Trouble.damaged }
                if hasData { try finish() } else { isFirstShown = true }
                let c = Control(w: long(at + 4), h: long(at + 8), x: long(at + 12), y: long(at + 16), time: { let a = short(at + 20), z = short(at + 22); return (a * 1_000 * 2 / (z == 0 ? 100 : z) + 1) / 2 }(), end: Int(b[at + 24]), mix: Int(b[at + 25]))
                guard c.w > 0, c.h > 0, c.x + c.w <= head.width, c.y + c.h <= head.height, c.end <= 2, c.mix <= 1 else { throw Trouble.damaged }
                control = c
            case "IDAT":
                if !hasData { guard kind != 3 || !palette.isEmpty else { throw Trouble.damaged }; hasData = true; try start(head); if isAnimated { shown = Array(repeating: 0, count: head.width * head.height) } }
                if isFirstShown, control != nil { data.append(at..<at + n) } else { picture.append(at..<at + n) }
            case "fdAT": if isAnimated { guard hasData, n >= 4, control != nil else { throw Trouble.damaged }; data.append(at + 4..<at + n) }
            case "IEND": hasEnd = true
            default: if b[i + 4] & 0x20 == 0 { throw Trouble("This PNG uses something the app does not know.") }
            }
            if hasEnd { break }
            i += 12 + n
        }
        guard hasEnd, hasData else { throw Trouble.damaged }
        if isAnimated { try finish(); guard done == planned else { throw Trouble.damaged } } else {
            let p = try draw(picture, head.width, head.height)
            try each(Shot(dots: p.map { $0 >> 24 == 0 ? 0 : $0 }, time: 100))
        }
    }

    private static func dots(_ b: [UInt8], _ parts: [Range<Int>], _ w: Int, _ h: Int, _ bits: Int, _ kind: Int, _ isLaced: Bool, _ palette: [UInt32], _ clear: [UInt8], _ key: [Int]?) throws -> [UInt32] {
        let channels = [0: 1, 2: 3, 3: 1, 4: 2, 6: 4][kind]!, perDot = channels * bits, step = max(1, perDot / 8)
        // Interlaced pictures come as seven smaller ones
        let passes: [(x: Int, y: Int, dx: Int, dy: Int)] = isLaced ? [(0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4), (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2)] : [(0, 0, 1, 1)]
        let sizes = passes.map { p in (w: (w - p.x + p.dx - 1) / p.dx, h: (h - p.y + p.dy - 1) / p.dy) }
        let need = sizes.reduce(0) { $0 + ($1.w > 0 && $1.h > 0 ? ($1.w * perDot + 7) / 8 * $1.h + $1.h : 0) }
        var raw = try inflate(b, parts, need)
        var out = [UInt32](repeating: 0, count: w * h), start = 0
        let full = (1 << min(bits, 8)) - 1
        // The palette with its strengths, by number; a number beyond it is a damaged file
        let table = palette.enumerated().map { i, c in i < clear.count ? c & 0xFFFFFF | UInt32(clear[i]) << 24 : c }
        for (p, s) in zip(passes, sizes) where s.w > 0 && s.h > 0 {
            let line = (s.w * perDot + 7) / 8
            for y in 0..<s.h {
                let at = start + y * (line + 1) + 1, up = at - line - 1, f = raw[at - 1]
                guard f <= 4 else { throw Trouble.damaged }
                raw.withUnsafeMutableBufferPointer { r in
                    switch f {
                    case 1: for i in step..<max(step, line) { r[at + i] &+= r[at + i - step] }
                    case 2: if y > 0 { for i in 0..<line { r[at + i] &+= r[up + i] } }
                    case 3: for i in 0..<line { let a = i >= step ? Int(r[at + i - step]) : 0, u = y > 0 ? Int(r[up + i]) : 0; r[at + i] &+= UInt8((a + u) / 2) }
                    case 4: for i in 0..<line {
                        let a = i >= step ? Int(r[at + i - step]) : 0, u = y > 0 ? Int(r[up + i]) : 0, c = i >= step && y > 0 ? Int(r[up + i - step]) : 0
                        let q = a + u - c, da = abs(q - a), du = abs(q - u), dc = abs(q - c)
                        r[at + i] &+= UInt8(da <= du && da <= dc ? a : du <= dc ? u : c)
                    }
                    default: break
                    }
                }
                for x in 0..<s.w {
                    func value(_ c: Int) -> Int {
                        switch bits {
                        case 8: return Int(raw[at + x * channels + c])
                        case 16: return Int(raw[at + (x * channels + c) * 2]) << 8 | Int(raw[at + (x * channels + c) * 2 + 1])
                        default: return Int(raw[at + x * bits / 8]) >> (8 - bits - x * bits % 8) & full
                        }
                    }
                    // Rounded, so that all numbers that were made from 8 bits come back exactly
                    func byte(_ v: Int) -> UInt8 { bits == 16 ? UInt8((v * 255 + 32_767) / 65_535) : bits == 8 ? UInt8(v) : UInt8(v * 255 / full) }
                    let v: UInt32
                    switch kind {
                    case 3: let n = value(0); guard n < table.count else { throw Trouble.damaged }; v = table[n]
                    case 0: let g = value(0), k = byte(g); v = key?[0] == g ? 0 : Colour(k, k, k).bits
                    case 4: let k = byte(value(0)); v = Colour(k, k, k, byte(value(1))).bits
                    case 2: let c = (value(0), value(1), value(2)); v = key.map { $0[0] == c.0 && $0[1] == c.1 && $0[2] == c.2 } == true ? 0 : Colour(byte(c.0), byte(c.1), byte(c.2)).bits
                    default: v = Colour(byte(value(0)), byte(value(1)), byte(value(2)), byte(value(3))).bits
                    }
                    out[(p.y + y * p.dy) * w + p.x + x * p.dx] = v
                }
            }
            start += (line + 1) * s.h
        }
        return out
    }
    /// Unpacks exactly `need` bytes; more or less is a damaged file.
    private static func inflate(_ b: [UInt8], _ parts: [Range<Int>], _ need: Int) throws -> [UInt8] {
        var z = z_stream()
        guard inflateInit_(&z, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw Trouble("There is not enough memory.") }
        defer { inflateEnd(&z) }
        var out = [UInt8](repeating: 0, count: need + 1), isEnd = false
        try b.withUnsafeBufferPointer { b in
            try out.withUnsafeMutableBufferPointer { o in
                z.next_out = o.baseAddress; z.avail_out = uInt(need + 1)
                for p in parts where !p.isEmpty && !isEnd {
                    z.next_in = UnsafeMutablePointer(mutating: b.baseAddress! + p.lowerBound); z.avail_in = uInt(p.count)
                    while z.avail_in > 0 {
                        let r = zlib.inflate(&z, Z_NO_FLUSH)
                        if r == Z_STREAM_END { isEnd = true; break }
                        guard r == Z_OK, z.avail_out > 0 else { throw Trouble.damaged }
                    }
                }
            }
        }
        guard isEnd, Int(z.total_out) == need else { throw Trouble.damaged }
        out.removeLast()
        return out
    }

    // MARK: Writing

    static func chunk(_ name: String, _ d: Data) -> Data {
        var body = Data(name.utf8)
        body.append(d)
        let sum = body.withUnsafeBytes { crc32(0, $0.bindMemory(to: UInt8.self).baseAddress!, uInt(body.count)) }
        return big(d.count) + body + big(Int(sum))
    }
    static func big(_ v: Int, _ n: Int = 4) -> Data { Data((0..<n).map { UInt8(truncatingIfNeeded: v >> (8 * (n - 1 - $0))) }) }

    /// How the dots are written: as numbers of a palette when there are at most 256 colours, clear included, otherwise as four bytes each.
    struct Code {
        var places: [UInt32: UInt8]?, list: [UInt32] = []
        init(_ colours: [UInt32]?) {
            guard let c = colours, c.count <= 256 else { return }
            // Colours that are not full first, then their strengths need fewer bytes
            list = c.filter { $0 >> 24 < 255 } + c.filter { $0 >> 24 == 255 }
            places = Dictionary(uniqueKeysWithValues: list.enumerated().map { ($1, UInt8($0)) })
        }
        var head: [Data] {
            guard places != nil else { return [] }
            let soft = list.prefix { $0 >> 24 < 255 }
            return [chunk("PLTE", Data(list.flatMap { [UInt8(truncatingIfNeeded: $0), UInt8(truncatingIfNeeded: $0 >> 8), UInt8(truncatingIfNeeded: $0 >> 16)] }))] + (soft.isEmpty ? [] : [chunk("tRNS", Data(soft.map { UInt8($0 >> 24) }))])
        }
        func row(_ d: ArraySlice<UInt32>) -> [UInt8] {
            if let p = places {
                var last = d.first ?? 0, n = p[last] ?? 0
                return d.map { if $0 != last { last = $0; n = p[$0]! }; return n }
            }
            return d.flatMap { [UInt8(truncatingIfNeeded: $0), UInt8(truncatingIfNeeded: $0 >> 8), UInt8(truncatingIfNeeded: $0 >> 16), UInt8(truncatingIfNeeded: $0 >> 24)] }
        }
    }
    static func ihdr(_ w: Int, _ h: Int, _ c: Code) -> Data { chunk("IHDR", big(w) + big(h) + Data([8, c.places == nil ? 6 : 3, 0, 0, 0])) }

    /// Packs rows as they come, so that a large picture never stands in memory as a whole.
    final class Packer {
        private var z = z_stream(), last: [UInt8] = []
        private(set) var out = Data()
        private let step: Int
        init(_ c: Code) throws {
            step = c.places == nil ? 4 : 0
            guard deflateInit_(&z, 7, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw Trouble("There is not enough memory.") }
        }
        deinit { deflateEnd(&z) }
        func add(_ row: [UInt8]) throws {
            // Palette numbers pack best as they are; colours as the difference to the dot before, or to the row before
            var line = [UInt8](repeating: 0, count: row.count + 1)
            if step == 0 { line.replaceSubrange(1..., with: row) } else if row == last { line[0] = 2 } else { line[0] = 1; for i in row.indices { line[i + 1] = row[i] &- (i >= step ? row[i - step] : 0) } }
            last = row
            try feed(line, Z_NO_FLUSH)
        }
        private func feed(_ d: [UInt8], _ flush: Int32) throws {
            var room = [UInt8](repeating: 0, count: 65_536), d = d
            try d.withUnsafeMutableBufferPointer { d in
                z.next_in = d.baseAddress; z.avail_in = uInt(d.count)
                while true {
                    let n = room.withUnsafeMutableBufferPointer { r -> (Int32, Int) in z.next_out = r.baseAddress; z.avail_out = uInt(r.count); let c = deflate(&z, flush); return (c, r.count - Int(z.avail_out)) }
                    guard n.0 == Z_OK || n.0 == Z_STREAM_END || n.0 == Z_BUF_ERROR else { throw Trouble("The picture could not be packed.") }
                    out.append(contentsOf: room[0..<n.1])
                    if flush == Z_FINISH ? n.0 == Z_STREAM_END : z.avail_in == 0 && z.avail_out > 0 { break }
                }
            }
        }
        func end() throws -> Data { try feed([], Z_FINISH); return out }
    }
    /// A picture whose rows are asked for one by one. `colours` are all that appear, or nil when there are more than 256.
    static func write(_ w: Int, _ h: Int, colours: [UInt32]?, scale k: Int = 1, stop: Flag? = nil, _ row: (Int) -> ArraySlice<UInt32>) throws -> Data {
        let code = Code(colours), p = try Packer(code), size = code.places == nil ? 4 : 1
        for y in 0..<h {
            if stop?.isSet == true { throw Trouble.stopped }
            var r = code.row(row(y))
            if k > 1 { var o = [UInt8](); o.reserveCapacity(r.count * k); for x in 0..<w { for _ in 0..<k { o.append(contentsOf: r[x * size..<(x + 1) * size]) } }; r = o }
            for _ in 0..<k { try p.add(r) }
        }
        return try Data(mark) + ihdr(w * k, h * k, code) + chunk("sRGB", Data([0])) + code.head.reduce(Data(), +) + parts("IDAT", p.end()) + chunk("IEND", Data())
    }
    private static func parts(_ name: String, _ d: Data, number: UnsafeMutablePointer<Int>? = nil) -> Data {
        var out = Data(), i = d.startIndex
        repeat {
            let e = min(i + (1 << 20), d.endIndex)
            var c = Data()
            if let number { c = big(number.pointee); number.pointee += 1 }
            out += chunk(name, c + d[i..<e])
            i = e
        } while i < d.endIndex
        return out
    }
    public static func write(_ dots: [UInt32], _ w: Int, _ h: Int, scale: Int = 1) throws -> Data {
        var c = Counter(), hasClear = false
        c.add(dots); hasClear = dots.contains { $0 >> 24 == 0 }
        let list = c.palette.map { (hasClear ? [0] : []) + $0.map(\.bits) }
        return try write(w, h, colours: list, scale: scale) { y in dots[y * w..<(y + 1) * w] }
    }

    /// An animation. Each frame but the first holds only the box that changed, and replaces it completely.
    static func animate(_ w: Int, _ h: Int, times: [Int], colours: [UInt32]?, scale k: Int, loops: Bool, stop: Flag?, progress: (Double) -> Void, _ frame: (Int) -> [UInt32]) throws -> Data {
        let code = Code(colours), size = code.places == nil ? 4 : 1
        var out = Data(mark) + ihdr(w * k, h * k, code) + chunk("acTL", big(times.count) + big(loops ? 0 : 1)) + chunk("sRGB", Data([0])) + code.head.reduce(Data(), +), number = 0, last: [UInt32] = []
        for (n, t) in times.enumerated() {
            if stop?.isSet == true { throw Trouble.stopped }
            let d = frame(n), b = n == 0 ? Box(0, 0, w, h) : GIF.changed(last, d, w, h)
            out += chunk("fcTL", big(number) + big(b.width * k) + big(b.height * k) + big(b.x0 * k) + big(b.y0 * k) + big(t, 2) + big(1_000, 2) + Data([0, 0]))
            number += 1
            let p = try Packer(code)
            for y in b.y0..<b.y1 {
                let r = code.row(d[y * w + b.x0..<y * w + b.x1])
                var o = [UInt8](); o.reserveCapacity(r.count * k)
                for x in 0..<b.width { for _ in 0..<k { o.append(contentsOf: r[x * size..<(x + 1) * size]) } }
                for _ in 0..<k { try p.add(o) }
            }
            let e = try p.end()
            out += n == 0 ? parts("IDAT", e) : withUnsafeMutablePointer(to: &number) { parts("fdAT", e, number: $0) }
            last = d
            progress(Double(n + 1) / Double(times.count))
        }
        return out + chunk("IEND", Data())
    }
}
