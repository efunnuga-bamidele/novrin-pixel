import Foundation

/// Dots that were taken off a picture. It keeps them as they were; every change is worked out from them again.
public struct Piece: Equatable, Sendable {
    public let width: Int, height: Int
    /// `hole` is a place that does not belong to the piece; 0 belongs to it and is clear.
    public let cells: [UInt16]
    static let hole = UInt16.max
    public init(_ w: Int, _ h: Int, _ c: [UInt16]) { precondition(c.count == w * h); width = w; height = h; cells = c }

    /// How it lies now.
    public struct Form: Equatable, Sendable {
        /// The middle, in half dots, so that nothing is lost when width and height change places.
        public var x2: Int, y2: Int
        /// Quarter turns to the right.
        public var quarters = 0
        public var isMirrored = false
        public var scale = 1
        /// Degrees to the right, on top of the quarters.
        public var angle = 0.0
        public init(x2: Int, y2: Int) { self.x2 = x2; self.y2 = y2 }
        public init(at p: Dot, _ q: Piece) { self.init(x2: 2 * p.x + q.width, y2: 2 * p.y + q.height) }
        public mutating func turn(_ t: Turning) {
            switch t {
            case .right: quarters = (quarters + 1) & 3
            case .left: quarters = (quarters + 3) & 3
            case .over: quarters = (quarters + 2) & 3
            // Mirroring what is seen: first mirrored, then turned the other way
            case .across: isMirrored.toggle(); quarters = (4 - quarters) & 3; angle = angle == 0 ? 0 : 360 - angle
            case .down: isMirrored.toggle(); quarters = (6 - quarters) & 3; angle = angle == 0 ? 0 : 360 - angle
            }
        }
        public mutating func move(_ dx: Int, _ dy: Int) { x2 += 2 * dx; y2 += 2 * dy }
    }
    /// The largest it may become.
    static let most = 4_096
    public func fits(_ f: Form) -> Bool { f.scale >= 1 && width * f.scale <= Self.most && height * f.scale <= Self.most }

    /// The dots in the form `f`, and where their first one lies.
    public func laid(_ f: Form) -> (piece: Piece, at: Dot) {
        var p = f.isMirrored ? turned(.across) : self
        if f.scale > 1 { p = p.scaled(f.scale) }
        switch f.quarters & 3 { case 1: p = p.turned(.right); case 2: p = p.turned(.over); case 3: p = p.turned(.left); default: break }
        let a = f.angle.truncatingRemainder(dividingBy: 360)
        if a != 0 { p = p.free(a) }
        func half(_ v: Int) -> Int { v >= 0 ? v / 2 : (v - 1) / 2 }
        return (p, Dot(half(f.x2 - p.width), half(f.y2 - p.height)))
    }
    public func turned(_ t: Turning) -> Piece { let r = Self.turn(cells, width, height, t); return Piece(r.w, r.h, r.cells) }
    static func turn(_ c: [UInt16], _ w: Int, _ h: Int, _ t: Turning) -> (w: Int, h: Int, cells: [UInt16]) {
        let isQuarter = t == .left || t == .right, nw = isQuarter ? h : w, nh = isQuarter ? w : h
        return (nw, nh, Array(unsafeUninitializedCapacity: w * h) { o, n in
            c.withUnsafeBufferPointer { c in
                for y in 0..<nh { for x in 0..<nw {
                    let from = switch t {
                    case .right: (h - 1 - x) * w + y
                    case .left: x * w + (w - 1 - y)
                    case .over: (h - 1 - y) * w + (w - 1 - x)
                    case .across: y * w + (w - 1 - x)
                    case .down: (h - 1 - y) * w + x
                    }
                    o[y * nw + x] = c[from]
                } }
            }
            n = w * h
        })
    }
    func scaled(_ k: Int) -> Piece { Piece(width * k, height * k, Self.larger(cells, width, height, k)) }
    static func larger(_ c: [UInt16], _ w: Int, _ h: Int, _ k: Int) -> [UInt16] {
        var o = [UInt16](repeating: 0, count: w * k * h * k)
        for y in 0..<h * k { let r = y / k * w, q = y * w * k; for x in 0..<w { let v = c[r + x]; for i in 0..<k { o[q + x * k + i] = v } } }
        return o
    }

    /// Scale2x: each dot becomes four; a corner takes the colour of its two neighbours when these are the same. No new colours.
    func rounded() -> Piece {
        let w = width, h = height
        var o = [UInt16](repeating: 0, count: w * h * 4)
        cells.withUnsafeBufferPointer { c in o.withUnsafeMutableBufferPointer { o in
            for y in 0..<h { for x in 0..<w {
                let e = c[y * w + x], b = y > 0 ? c[(y - 1) * w + x] : Self.hole, u = y < h - 1 ? c[(y + 1) * w + x] : Self.hole, d = x > 0 ? c[y * w + x - 1] : Self.hole, f = x < w - 1 ? c[y * w + x + 1] : Self.hole
                let i = 4 * y * w + 2 * x, isPlain = b == u || d == f
                o[i] = !isPlain && d == b ? d : e; o[i + 1] = !isPlain && b == f ? f : e
                o[i + 2 * w] = !isPlain && d == u ? d : e; o[i + 2 * w + 1] = !isPlain && u == f ? f : e
            } }
        } }
        return Piece(w * 2, h * 2, o)
    }
    /// Turned by any angle, to the right. Only colours of the piece come out.
    func free(_ degrees: Double) -> Piece {
        let quarter = degrees / 90
        if quarter == quarter.rounded() { return switch (Int(quarter) % 4 + 4) % 4 { case 1: turned(.right); case 2: turned(.over); case 3: turned(.left); default: self } }
        let side = max(width, height)
        var big = self, k = 1
        // Rounding a large piece three times would take long and is hardly seen
        for _ in 0..<(side <= 160 ? 3 : side <= 512 ? 2 : side <= 1_024 ? 1 : 0) { big = big.rounded(); k *= 2 }
        let a = degrees * .pi / 180, c = cos(a), s = sin(a), w = Double(width), h = Double(height)
        // The new size has the same oddness as the old one, so that the middle stays in the middle
        func grown(_ v: Double, _ old: Int) -> Int { let n = Int((v - 1e-9).rounded(.up)); return n % 2 == old % 2 ? n : n + 1 }
        let nw = grown(abs(w * c) + abs(h * s), width), nh = grown(abs(w * s) + abs(h * c), height), bw = big.width, bh = big.height
        var o = [UInt16](repeating: Self.hole, count: nw * nh)
        big.cells.withUnsafeBufferPointer { b in
            for y in 0..<nh { for x in 0..<nw {
                let dx = Double(x) + 0.5 - Double(nw) / 2, dy = Double(y) + 0.5 - Double(nh) / 2
                let u = Int(((dx * c + dy * s + w / 2) * Double(k)).rounded(.down)), v = Int(((dy * c - dx * s + h / 2) * Double(k)).rounded(.down))
                if u >= 0, v >= 0, u < bw, v < bh { o[y * nw + x] = b[v * bw + u] }
            } }
        }
        return Piece(nw, nh, o)
    }
    /// Without rows and columns that are only holes.
    public func trimmed() -> (piece: Piece, by: Dot)? {
        var b = Box.none
        for y in 0..<height { for x in 0..<width where cells[y * width + x] != Self.hole { b = b.join(Box(x, y, x + 1, y + 1)) } }
        return b.isEmpty ? nil : (cut(b), Dot(b.x0, b.y0))
    }
    func cut(_ b: Box) -> Piece { Piece(b.width, b.height, (b.y0..<b.y1).flatMap { cells[$0 * width + b.x0..<$0 * width + b.x1] }) }
    /// As a form for the pencil, at most 64 dots on a side.
    public var tip: Tip? { width <= Limits.brush && height <= Limits.brush && cells.contains { $0 != 0 && $0 != Self.hole } ? Tip(width, height, cells.map { $0 == Self.hole ? 0 : $0 }, hasColours: true) : nil }
}

extension Sprite {
    /// Takes the chosen dots, or all of the picture, off the canvas. Nil when there is nothing.
    public func lifted() throws -> (sprite: Sprite, piece: Piece, at: Dot)? {
        guard !current.isTiles else { throw Trouble("Pieces of a tile layer cannot be moved yet. “Tiles to Dots” in the menu Layer makes plain dots of it.") }
        guard let s = cel else { return nil }
        let b = choice?.used ?? s.used
        guard !b.isEmpty else { return nil }
        var f = s.flat()
        let m = choice?.flat()
        var p = [UInt16](repeating: Piece.hole, count: b.width * b.height), isDrawn = false
        for y in b.y0..<b.y1 { for x in b.x0..<b.x1 {
            let i = y * width + x
            if let m, m[i] == 0 { continue }
            if f[i] != 0 { isDrawn = true }
            // Without a choice only what is drawn belongs to it
            p[(y - b.y0) * b.width + x - b.x0] = m == nil && f[i] == 0 ? Piece.hole : f[i]; f[i] = 0
        } }
        guard isDrawn else { return nil }
        var q = self
        q.set(Sheet.make(width, height, f, like: s, dirty: b))
        return (q, Piece(b.width, b.height, p), Dot(b.x0, b.y0))
    }
    /// The picture with the piece on it, and how many drawn dots lie outside the canvas.
    public func laying(_ p: Piece, _ f: Piece.Form, chooses: Bool) -> (sprite: Sprite, outside: Int) {
        let (l, at) = p.laid(f)
        var d = cel?.flat() ?? Array(repeating: 0, count: count), m = [UInt16](repeating: 0, count: chooses ? count : 0), out = 0
        for y in 0..<l.height { for x in 0..<l.width {
            let v = l.cells[y * l.width + x]
            if v == Piece.hole { continue }
            let q = Dot(at.x + x, at.y + y)
            guard box.contains(q) else { if v != 0 { out += 1 }; continue }
            if v != 0 { d[q.y * width + q.x] = v }
            if chooses { m[q.y * width + q.x] = 1 }
        } }
        var s = self
        s.set(Sheet.make(width, height, d, like: cel))
        if chooses { s.choice = Sheet.make(width, height, m) }
        return (s, out)
    }
    /// What is chosen, for copying.
    public func copied() throws -> (piece: Piece, at: Dot)? { try lifted().map { ($0.piece, $0.at) } }

    // MARK: The whole sprite

    private func fitsTiles(_ why: String) throws {
        guard layers.contains(where: \.isTiles), let t = tiles else { return }
        guard width % t.width == 0, height % t.height == 0 else { throw Trouble("\(why) needs a canvas whose sides are multiples of the tiles (\(t.width) × \(t.height)). Make dots of the tile layers first, or change the canvas.") }
    }
    public mutating func turn(_ t: Turning, _ stop: Flag? = nil) throws {
        try fitsTiles(t == .across || t == .down ? "Mirroring" : "Turning")
        let isQuarter = t == .left || t == .right
        if isQuarter, layers.contains(where: \.isTiles), tiles?.isSquare == false { throw Trouble("Tiles that are not square cannot be turned by a quarter. Make dots of the tile layers first.") }
        try mapSheets(stop, { _ in true }) { s, isMap in
            let r = Piece.turn(s.flat(), s.width, s.height, t)
            return Sheet.make(r.w, r.h, isMap ? r.cells.map { Place(raw: $0).then(t).raw } : r.cells)
        }
        setSize(isQuarter ? height : width, isQuarter ? width : height)
    }
    /// Another canvas: `b` is the new one, seen from the old one. Dots outside are gone.
    public mutating func cut(to b: Box, _ stop: Flag? = nil) throws {
        guard (1...Limits.side).contains(b.width), (1...Limits.side).contains(b.height) else { throw Trouble("A canvas has 1 to \(Limits.side) dots on a side.") }
        if let t = tiles, layers.contains(where: \.isTiles), b.x0 % t.width != 0 || b.y0 % t.height != 0 { throw Trouble("With tile layers, the canvas can only be cut or widened at the left and at the top by whole tiles (\(t.width) × \(t.height)). Make dots of the tile layers first.") }
        let set = tiles, w = b.width, h = b.height
        try mapSheets(stop, { _ in true }) { s, isMap in
            let tw = isMap ? set!.width : 1, th = isMap ? set!.height : 1, nw = (w + tw - 1) / tw, nh = (h + th - 1) / th, x0 = b.x0 / tw, y0 = b.y0 / th
            let f = s.flat()
            var o = [UInt16](repeating: 0, count: nw * nh)
            for y in max(0, -y0)..<max(max(0, -y0), min(nh, s.height - y0)) { for x in max(0, -x0)..<max(max(0, -x0), min(nw, s.width - x0)) { o[y * nw + x] = f[(y + y0) * s.width + x + x0] } }
            return Sheet.make(nw, nh, o)
        }
        setSize(w, h)
    }
    /// The box around everything that is drawn in any frame.
    public var drawn: Box {
        var b = Box.none, seen = Set<ObjectIdentifier>()
        for l in layers.indices { for f in times.indices { if let s = dots(l, f), seen.insert(ObjectIdentifier(s)).inserted { b = b.join(s.used) } } }
        return b
    }
    public mutating func grow(_ k: Int, _ stop: Flag? = nil) throws {
        guard k >= 1, width * k <= Limits.side, height * k <= Limits.side else { throw Trouble("A canvas has at most \(Limits.side) dots on a side.") }
        if layers.contains(where: \.isTiles), let t = tiles, !Limits.tile.contains(t.width * k) || !Limits.tile.contains(t.height * k) { throw Trouble("The tiles would become larger than \(Limits.tile.upperBound) dots. Make dots of the tile layers first.") }
        try mapDots(stop) { Sheet.make($0.width * k, $0.height * k, Piece.larger($0.flat(), $0.width, $0.height, k)) }
        tiles = tiles.map { t in TileSet(t.width * k, t.height * k, t.tiles.map { Tile(Piece.larger($0.cells, t.width, t.height, k)) }) }
        // A set that is not used by any layer may be left with a size that is too large
        if let t = tiles, !Limits.tile.contains(t.width) || !Limits.tile.contains(t.height) { throw Trouble("The tiles would become larger than \(Limits.tile.upperBound) dots.") }
        setSize(width * k, height * k)
    }
    private static func isEven(_ c: [UInt16], _ w: Int, _ h: Int, _ k: Int) -> Bool { for y in 0..<h { for x in 0..<w where c[y * w + x] != c[y / k * k * w + x / k * k] { return false } }; return true }
    /// Whether making it smaller by `k` and larger again would give the same picture.
    public func isEven(_ k: Int) -> Bool {
        guard width % k == 0, height % k == 0 else { return false }
        var seen = Set<ObjectIdentifier>()
        for (l, y) in layers.enumerated() where !y.isTiles { for case let s? in cels[l] where seen.insert(ObjectIdentifier(s)).inserted { if !Self.isEven(s.flat(), width, height, k) { return false } } }
        if let t = tiles { return t.width % k == 0 && t.height % k == 0 && t.tiles.allSatisfy { Self.isEven($0.cells, t.width, t.height, k) } }
        return true
    }
    /// Keeps one dot of each group of `k` × `k`, the one in the middle.
    public mutating func shrink(_ k: Int, _ stop: Flag? = nil) throws {
        guard k > 1, width % k == 0, height % k == 0 else { throw Trouble("The sides of the canvas are not multiples of \(k). Change the canvas first.") }
        if let t = tiles, t.width % k != 0 || t.height % k != 0 || t.width / k < Limits.tile.lowerBound || t.height / k < Limits.tile.lowerBound { throw Trouble("The tiles (\(t.width) × \(t.height)) cannot be made \(k) times smaller.") }
        @Sendable func less(_ c: [UInt16], _ w: Int, _ h: Int) -> [UInt16] { (0..<h / k).flatMap { y in (0..<w / k).map { c[(y * k + k / 2) * w + $0 * k + k / 2] } } }
        try mapDots(stop) { Sheet.make($0.width / k, $0.height / k, less($0.flat(), $0.width, $0.height)) }
        tiles = tiles.map { t in TileSet(t.width / k, t.height / k, t.tiles.map { Tile(less($0.cells, t.width, t.height)) }) }
        setSize(width / k, height / k)
    }
}
