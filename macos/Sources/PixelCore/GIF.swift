import Foundation

/// GIF, read and written exactly as its rules of 1989 say.
public enum GIF {
    // MARK: Reading

    static func read(_ d: Data, side: Int, frames most: Int, start: (Head) throws -> Void, _ each: (Shot) throws -> Void) throws {
        let b = [UInt8](d)
        guard b.count > 13, ["GIF87a", "GIF89a"].contains(String(decoding: b[0..<6], as: UTF8.self)) else { throw Trouble.damaged }
        func short(_ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 }
        let w = short(6), h = short(8)
        guard w > 0, h > 0 else { throw Trouble.damaged }
        guard w <= side, h <= side else { throw Trouble("The picture has \(w) × \(h) dots. At most \(side.formatted()) on a side can be read here.", .tooLarge) }
        var i = 13
        func table(_ flags: UInt8) throws -> [UInt32]? {
            guard flags & 0x80 != 0 else { return nil }
            let n = 2 << Int(flags & 7)
            guard i + n * 3 <= b.count else { throw Trouble.damaged }
            defer { i += n * 3 }
            return (0..<n).map { Colour(b[i + $0 * 3], b[i + $0 * 3 + 1], b[i + $0 * 3 + 2]).bits }
        }
        let all = try table(b[10])
        func pieces() throws -> [Range<Int>] {
            var out: [Range<Int>] = []
            while true {
                guard i < b.count else { throw Trouble.damaged }
                let n = Int(b[i])
                i += 1
                if n == 0 { return out }
                guard i + n <= b.count else { throw Trouble.damaged }
                out.append(i..<i + n); i += n
            }
        }
        try start(Head(width: w, height: h))
        var shown = [UInt32](repeating: 0, count: w * h), done = 0, clear: Int?, time = 0, end = 0, hasEnd = false
        while i < b.count {
            let mark = b[i]
            i += 1
            switch mark {
            case 0x3B: hasEnd = true
            case 0x21:
                guard i < b.count else { throw Trouble.damaged }
                let kind = b[i]
                i += 1
                let p = try pieces()
                if kind == 0xF9, let c = p.first, c.count >= 4 { let f = b[c.lowerBound]; end = Int(f >> 2 & 7); time = short(c.lowerBound + 1) * 10; clear = f & 1 != 0 ? Int(b[c.lowerBound + 3]) : nil }
            case 0x2C:
                guard i + 9 <= b.count else { throw Trouble.damaged }
                let x0 = short(i), y0 = short(i + 2), fw = short(i + 4), fh = short(i + 6), flags = b[i + 8]
                i += 9
                guard fw > 0, fh > 0, x0 + fw <= w, y0 + fh <= h else { throw Trouble.damaged }
                guard let list = try table(flags) ?? all, i < b.count else { throw Trouble.damaged }
                guard done < most, (done + 1) * w * h <= Limits.work else { throw Trouble("This animation has too many frames.", .tooLarge) }
                let size = Int(b[i])
                i += 1
                let p = try unpack(b, try pieces(), size, fw * fh), before = end == 3 ? shown : []
                // Interlaced: every eighth row, then the rows between them
                let rows = flags & 0x40 == 0 ? Array(0..<fh) : [(0, 8), (4, 8), (2, 4), (1, 2)].flatMap { a, s in Array(stride(from: a, to: fh, by: s)) }
                for (n, y) in rows.enumerated() { for x in 0..<fw {
                    let v = Int(p[n * fw + x])
                    if v == clear { continue }
                    guard v < list.count else { throw Trouble.damaged }
                    shown[(y0 + y) * w + x0 + x] = list[v]
                } }
                // No time at all is shown as a tenth of a second by every viewer
                try each(Shot(dots: shown, time: time <= 10 ? 100 : time))
                done += 1
                switch end {
                case 2: for y in y0..<y0 + fh { for x in x0..<x0 + fw { shown[y * w + x] = 0 } }
                case 3: shown = before
                default: break
                }
                clear = nil; time = 0; end = 0
            // Some programs leave filling between the parts
            case 0: break
            default: throw Trouble.damaged
            }
            if hasEnd { break }
        }
        guard done > 0, hasEnd else { throw Trouble.damaged }
    }

    /// LZW with codes of growing length.
    static func unpack(_ b: [UInt8], _ parts: [Range<Int>], _ size: Int, _ need: Int) throws -> [UInt8] {
        guard (2...8).contains(size) else { throw Trouble.damaged }
        let reset = 1 << size, stop = reset + 1
        var before = [UInt16](repeating: 0, count: 4_096), last = [UInt8](repeating: 0, count: 4_096), first = last, long = before
        for v in 0..<reset { last[v] = UInt8(v); first[v] = UInt8(v); long[v] = 1 }
        var next = stop + 1, wide = size + 1, old = -1, held = 0, bits = 0, n = 0
        var out = [UInt8](repeating: 0, count: need)
        try out.withUnsafeMutableBufferPointer { out in
            reading: for p in parts { for i in p {
                held |= Int(b[i]) << bits; bits += 8
                while bits >= wide {
                    let c = held & ((1 << wide) - 1)
                    held >>= wide; bits -= wide
                    if c == reset { next = stop + 1; wide = size + 1; old = -1; continue }
                    if c == stop { break reading }
                    guard c < next || (c == next && old >= 0) else { throw Trouble.damaged }
                    if old >= 0, next < 4_096 {
                        before[next] = UInt16(old); first[next] = first[old]; last[next] = c == next ? first[old] : first[c]; long[next] = long[old] + 1
                        next += 1
                        if next == 1 << wide, wide < 12 { wide += 1 }
                    } else if c >= next { throw Trouble.damaged }
                    let count = Int(long[c])
                    guard n + count <= need else { throw Trouble.damaged }
                    var k = c, at = n + count
                    while at > n { at -= 1; out[at] = last[k]; k = Int(before[k]) }
                    n += count
                    old = c
                }
            } }
        }
        guard n == need else { throw Trouble.damaged }
        return out
    }

    // MARK: Writing

    /// The box in which two pictures differ; one dot when they are the same.
    static func changed(_ a: [UInt32], _ b: [UInt32], _ w: Int, _ h: Int) -> Box {
        var x0 = w, y0 = h, x1 = 0, y1 = 0
        for y in 0..<h {
            let r = y * w
            guard let l = (0..<w).first(where: { a[r + $0] != b[r + $0] }), let e = (0..<w).last(where: { a[r + $0] != b[r + $0] }) else { continue }
            x0 = min(x0, l); x1 = max(x1, e + 1); y0 = min(y0, y); y1 = y + 1
        }
        return x1 > x0 ? Box(x0, y0, x1, y1) : Box(0, 0, 1, 1)
    }
    /// Hundredths of a second for each frame, so that the sum stays right. Shorter ones than two become two; the others keep their own length.
    public static func times(_ t: [Int]) -> [Int] {
        var sum = 0, given = 0
        return t.map { sum += max(20, $0); let n = (sum + 5) / 10 - given; given += n; return n }
    }

    static func pack(_ d: [UInt8], _ size: Int) -> Data {
        var out = Data([UInt8(size)]), piece = [UInt8](), held = 0, bits = 0
        let reset = 1 << size, stop = reset + 1
        func put(_ c: Int, _ wide: Int) {
            held |= c << bits; bits += wide
            while bits >= 8 { piece.append(UInt8(held & 255)); held >>= 8; bits -= 8; if piece.count == 255 { out.append(255); out.append(contentsOf: piece); piece = [] } }
        }
        // For each code and following dot the next code; 0 is none
        var tree = [UInt16](repeating: 0, count: 4_096 << size), next = stop + 1, wide = size + 1, code = -1
        put(reset, wide)
        for v in d {
            if code < 0 { code = Int(v); continue }
            let k = code << size | Int(v)
            if tree[k] != 0 { code = Int(tree[k]); continue }
            put(code, wide)
            if next < 4_096 {
                tree[k] = UInt16(next)
                if next == 1 << wide { wide += 1 }
                next += 1
            } else {
                put(reset, wide)
                for i in tree.indices { tree[i] = 0 }
                next = stop + 1; wide = size + 1
            }
            code = Int(v)
        }
        if code >= 0 { put(code, wide) }
        // The reader has learned one more code by now
        if next == 1 << wide, wide < 12 { wide += 1 }
        put(stop, wide)
        if bits > 0 { piece.append(UInt8(held & 255)) }
        if !piece.isEmpty { out.append(UInt8(piece.count)); out.append(contentsOf: piece) }
        out.append(0)
        return out
    }

    /// `colours` are all that appear, when they fit into one table. Otherwise each frame gets its own. Dots must be full or clear.
    static func write(_ w: Int, _ h: Int, times: [Int], colours: [UInt32]?, hasClear: Bool, scale k: Int, loops: Bool, stop: Flag?, progress: (Double) -> Void, _ frame: (Int) -> [UInt32]) throws -> Data {
        func short(_ v: Int) -> Data { Data([UInt8(v & 255), UInt8(v >> 8)]) }
        func size(_ n: Int) -> Int { var s = 1; while 1 << s < n { s += 1 }; return s }
        func table(_ c: [UInt32]) -> Data { let n = 1 << size(c.count); return Data((c + Array(repeating: 0, count: n - c.count)).flatMap { [UInt8(truncatingIfNeeded: $0), UInt8(truncatingIfNeeded: $0 >> 8), UInt8(truncatingIfNeeded: $0 >> 16)] }) }
        // With clear dots the first number is clear
        let extra = hasClear ? 1 : 0, whole = colours.flatMap { $0.count + extra <= 256 ? (hasClear ? [0] : []) + $0 : nil }
        var out = Data("GIF89a".utf8) + short(w * k) + short(h * k) + Data([whole.map { 0xF0 | UInt8(size($0.count) - 1) } ?? 0x70, 0, 0])
        if let whole { out += table(whole) }
        if loops { out += Data([0x21, 0xFF, 11]) + Data("NETSCAPE2.0".utf8) + Data([3, 1, 0, 0, 0]) }
        let hundredths = Self.times(times)
        var last: [UInt32] = []
        for n in times.indices {
            if stop?.isSet == true { throw Trouble.stopped }
            let d = frame(n)
            // With clear dots everything is taken away before the next frame, so only what is drawn is needed. Without them only what changed
            let b: Box
            if hasClear { let u = changed(d, Array(repeating: 0, count: d.count), w, h); b = u } else { b = n == 0 ? Box(0, 0, w, h) : changed(last, d, w, h) }
            let dots = (b.y0..<b.y1).flatMap { d[$0 * w + b.x0..<$0 * w + b.x1] }
            var list = whole ?? [], mine = false
            if whole == nil {
                var c = Counter()
                c.add(dots)
                guard !c.isOver, c.count + extra <= 256 else { throw Trouble("A frame has more than 256 colours.") }
                list = (hasClear ? [0] : []) + c.order; mine = true
            }
            let places = Dictionary(uniqueKeysWithValues: list.enumerated().map { ($1, UInt8($0)) })
            out += Data([0x21, 0xF9, 4, UInt8((hasClear ? 2 : 1) << 2 | extra)]) + short(hundredths[n]) + Data([0, 0])
            out += Data([0x2C]) + short(b.x0 * k) + short(b.y0 * k) + short(b.width * k) + short(b.height * k) + Data([mine ? 0x80 | UInt8(size(list.count) - 1) : 0])
            if mine { out += table(list) }
            var numbers = [UInt8]()
            numbers.reserveCapacity(dots.count * k * k)
            for y in 0..<b.height {
                let r = dots[y * b.width..<(y + 1) * b.width].map { places[$0]! }
                let row = k == 1 ? r : r.flatMap { Array(repeating: $0, count: k) }
                for _ in 0..<k { numbers += row }
            }
            out += pack(numbers, max(2, size(list.count)))
            last = d
            progress(Double(n + 1) / Double(times.count))
        }
        return out + Data([0x3B])
    }
}
