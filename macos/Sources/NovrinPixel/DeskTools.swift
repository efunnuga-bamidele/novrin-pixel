import AppKit
import PixelCore

/// What a tool does between pressing and letting go. The picture shows the real result all the time.
enum Pull {
    case stroke(Stroke, Sprite.Ground)
    case shape(Tool, Dot, Dot, Draft, Sprite.Ground, second: Bool)
    case gradient(Dot, Dot, Draft, Sprite.Ground, second: Bool)
    case area(Dot, Dot, Sprite.Join)
    case lasso([Dot], Sprite.Join)
    case pick(second: Bool)
}

extension Desk {
    // MARK: What the tools work on

    /// On a tile layer: whole tiles or dots.
    var ground: Sprite.Ground { !sprite.current.isTiles ? .dots : placesTiles && hand != .gradient && hand != .shade ? .map : .tiles }
    /// The place in a map for a dot of the canvas.
    private func at(_ p: Dot, _ g: Sprite.Ground) -> Dot {
        guard g == .map, let t = sprite.tiles else { return p }
        func down(_ a: Int, _ b: Int) -> Int { Int((Double(a) / Double(b)).rounded(.down)) }
        return Dot(down(p.x, t.width), down(p.y, t.height))
    }
    private func ink(_ second: Bool, _ g: Sprite.Ground) -> Ink {
        if hand == .rubber { return .value(0) }
        if g == .map { return .value(second || sprite.tiles?.tiles.isEmpty != false ? 0 : Place(tile, lies).raw) }
        if hand == .shade { let r = row ?? around(first); return .shade(r.map { UInt16($0 + 1) }, by: (second ? -1 : 1) * drawer.content.shade) }
        return .value(second ? self.second : first)
    }
    /// Without a chosen row: the whole palette.
    private func around(_ n: UInt16) -> ClosedRange<Int> { 0...max(0, sprite.colours.list.count - 1) }
    func tip(_ g: Sprite.Ground) -> Tip {
        let c = drawer.content
        if g == .map { return Tip(.square, 1) }
        if hand == .rubber { return Tip(c.form == .round ? .round : .square, c.rubber) }
        if c.form == .own, let b = drawer.own, hand == .pencil {
            let n = sprite.closest(b.dots.map { $0 >> 24 == 0 ? 0 : $0 }).cells
            return Tip(b.width, b.height, n, hasColours: c.keepsColours)
        }
        return Tip(c.form == .round ? .round : .square, c.size)
    }
    private func axes(_ g: Sprite.Ground) -> Mirrors {
        guard g == .map, let t = sprite.tiles else { return mirrors }
        // Seen in tiles; an axis that does not fit them is moved to the nearest place that does
        func fit(_ a: Int?, _ n: Int) -> Int? { a.map { Int((Double($0 + 1) / Double(n)).rounded()) - 1 } }
        return Mirrors(x2: fit(mirrors.x2, t.width), y2: fit(mirrors.y2, t.height))
    }
    /// May the layer be drawn on? Says why not.
    private func mayDraw() -> Bool {
        let l = sprite.current
        if l.isLocked { say("“\(l.name)” is locked."); return false }
        if !l.isVisible { say("“\(l.name)” is hidden. Show it before you draw on it."); return false }
        if l.isTiles, ground == .map, hand != .rubber, sprite.tiles?.tiles.isEmpty != false { say("The tile set is empty. “Draw on Tiles” makes the first tile, or add one at the right."); return false }
        if l.isTiles, ground == .map, hand == .gradient || hand == .shade { return false }
        return true
    }

    // MARK: The hand

    func down(_ p: Dot, second: Bool, join j: Sprite.Join? = nil, from last: Dot? = nil) {
        guard mayWork(), pull == nil else { return }
        stopPlaying()
        let s = sprite, g = ground
        switch hand {
        case .hand, .move: return
        case .pick: pull = .pick(second: second); pick(p, second: second)
        case .area: pull = .area(p, p, j ?? join); canvas()?.overlay.needsDisplay = true
        case .lasso: pull = .lasso([p], j ?? join); canvas()?.overlay.needsDisplay = true
        case .like: choose(like: p, j ?? join)
        case .pencil, .rubber, .shade:
            guard mayDraw() else { return }
            if hand == .pencil, g != .map, drawer.content.form == .own, drawer.content.keepsColours, let b = drawer.own, s.closest(b.dots).changed > 0 { say("The palette does not have all colours of this brush. The closest ones are used.") }
            var k = Stroke(s.draft(g), tip(g), ink(second, g), axes(g), isClean: drawer.content.isClean && hand != .shade, at: at(last ?? p, g))
            if last != nil { k.move(to: at(p, g)) }
            pull = .stroke(k, g); preview()
        case .fill:
            guard mayDraw() else { return }
            fill(p, ink(second, g), g)
        case .line, .box, .ellipse:
            guard mayDraw() else { return }
            pull = .shape(hand, at(p, g), at(p, g), s.draft(g), g, second: second); shape(at(p, g), false)
        case .gradient:
            guard mayDraw() else { return }
            pull = .gradient(p, p, s.draft(g), g, second: second)
            canvas()?.overlay.needsDisplay = true
        }
    }
    func move(_ p: Dot, isEven: Bool = false) {
        // Taken out while it changes, so that its dots are not copied each time
        let now = pull
        pull = nil
        switch now {
        case .stroke(var k, let g): k.move(to: at(p, g)); pull = .stroke(k, g); preview()
        case .shape(_, _, let b, _, let g, _): pull = now; if at(p, g) != b || isEven { shape(at(p, g), isEven) }
        case .gradient(let a, _, var d, let g, let second):
            let b = isEven ? Shapes.even(a, p) : p
            d.reset()
            if a != b { d.gradient(a, b, slope(second), drawer.content.slope == .round ? .round : .straight, pattern: drawer.content.pattern) }
            pull = .gradient(a, b, d, g, second: second)
            preview()
        case .area(let a, _, let j): pull = .area(a, isEven && j == join ? Shapes.square(a, p) : p, j); canvas()?.overlay.needsDisplay = true
        case .lasso(var l, let j): if l.last != p, l.count < 100_000 { l.append(p) }; pull = .lasso(l, j); canvas()?.overlay.needsDisplay = true
        case .pick(let second): pull = now; pick(p, second: second)
        case nil: break
        }
    }
    func up() {
        let now = pull
        pull = nil
        canvas()?.overlay.needsDisplay = true
        let s = sprite
        switch now {
        case .stroke(let k, let g): finish(k.draft, g, hand == .rubber || tool == .rubber ? "Rubber" : tool == .shade ? "Shade" : "Pencil")
        case .shape(let t, _, _, let d, let g, _): finish(d, g, t.title)
        case .gradient(_, _, let d, let g, _): finish(d, g, "Gradient")
        case .area(let a, let b, let j):
            // One press without pulling lets go
            if a == b, j == .new, s.choice != nil { return chooseNothing() }
            let k = Box(a, b).meet(s.box)
            guard !k.isEmpty else { if j == .new { chooseNothing() }; return }
            var m = [UInt16](repeating: 0, count: s.count)
            for y in k.y0..<k.y1 { for x in k.x0..<k.x1 { m[y * s.width + x] = 1 } }
            choose(m, j)
        case .lasso(let l, let j):
            if Set(l).count < 3 { if j == .new { chooseNothing() }; return }
            choose(Shapes.lasso(l + [l[0]], s.width, s.height), j)
        case .pick, nil: break
        }
    }
    /// Ends without a change.
    func drop() { guard pull != nil else { return }; pull = nil; show(); canvas()?.overlay.needsDisplay = true }

    private func shape(_ p: Dot, _ isEven: Bool) {
        guard case .shape(let t, let a, _, var d, let g, let second) = pull else { return }
        pull = nil
        let b = !isEven ? p : t == .line ? Shapes.even(a, p) : Shapes.square(a, p), i = ink(second, g), k = tip(g), m = axes(g), c = drawer.content
        d.reset()
        var way: [Dot] = []
        switch t {
        case .line: way = Shapes.line(a, b)
        case .box: Shapes.box(Box(a, b), isFilled: c.isFilled) { way.append(Dot($0, $1)) }
        default: Shapes.ellipse(Box(a, b), isFilled: c.isFilled) { way.append(Dot($0, $1)) }
        }
        d.trace(way, k, i, m)
        pull = .shape(t, a, b, d, g, second: second)
        preview()
    }
    private func slope(_ second: Bool) -> [UInt16] {
        let r = drawer.content.takesRow ? (row ?? around(first)).map { UInt16($0 + 1) } : [first, self.second]
        return second ? r.reversed() : r
    }
    /// Shows what the tool would leave.
    private func preview() {
        func live(_ d: inout Draft, _ g: Sprite.Ground) {
            if g == .dots { show(live: Live(layer: sprite.layer, cells: d.cells, fresh: d.takeFresh())) } else if let s = try? sprite.with(d, g) { show(s) }
        }
        let now = pull
        pull = nil
        switch now {
        case .stroke(var k, let g):
            if g == .dots { let f = k.takeFresh(); show(live: Live(layer: sprite.layer, cells: k.draft.cells, fresh: f)) } else if let s = try? sprite.with(k.draft, g) { show(s) }
            pull = .stroke(k, g)
        case .shape(let t, let a, let b, var d, let g, let second): live(&d, g); pull = .shape(t, a, b, d, g, second: second)
        case .gradient(let a, let b, var d, let g, let second): live(&d, g); pull = .gradient(a, b, d, g, second: second)
        default: pull = now
        }
    }
    private func finish(_ d: Draft, _ g: Sprite.Ground, _ name: String) {
        guard d.isChanged else { return show() }
        do { commit(name, try sprite.with(d, g)) } catch { show(); say(Self.words(error), long: true) }
    }
    private func fill(_ p: Dot, _ i: Ink, _ g: Sprite.Ground) {
        let s = sprite, q = at(p, g)
        guard s.box.contains(p) else { return }
        var d = s.draft(g)
        let c = drawer.content
        let m = c.looksAtAll && g != .map ? Shapes.area(s.image(s.frame), s.width, s.height, q, isJoined: c.isJoined) : Shapes.area(d.cells, d.width, d.height, q, isJoined: c.isJoined)
        d.fill(m, i)
        finish(d, g, "Fill")
    }
    func pick(_ p: Dot, second isSecond: Bool) {
        let s = sprite
        guard s.box.contains(p) else { return }
        if s.current.isTiles, ground == .map {
            let q = at(p, .map), v = s.cel?[q.x, q.y] ?? 0, k = Place(raw: v)
            if k.tile > 0 { tile = k.tile; lies = k.lies }
            return
        }
        // The number that is seen: from the layer of the work first, then from above
        var n = s.dots(s.layer, s.frame)?[p.x, p.y] ?? 0
        if n == 0 || !s.current.isVisible { for l in s.layers.indices.reversed() where s.layers[l].isVisible && s.layers[l].strength > 0 { if let v = s.dots(l, s.frame)?[p.x, p.y], v != 0 { n = v; break } } }
        if isSecond { second = n } else { first = n }
        if n > 0, let r = row, !r.contains(Int(n) - 1) { row = nil }
    }
    func swapColours() { (first, second) = (second, first) }

    // MARK: Choosing

    func choose(_ m: [UInt16], _ j: Sprite.Join) { change("Choose") { $0.choose(m, j) } }
    func chooseNothing() { if sprite.choice != nil { change("Choose Nothing") { $0.chooseNothing() } } }
    private func choose(like p: Dot, _ j: Sprite.Join) {
        let s = sprite
        guard s.box.contains(p) else { if j == .new { chooseNothing() }; return }
        let c = drawer.content
        choose(c.looksAtAll ? Shapes.area(s.image(s.frame), s.width, s.height, p, isJoined: c.isJoined) : Shapes.area(s.dots(s.layer, s.frame)?.flat() ?? Array(repeating: 0, count: s.count), s.width, s.height, p, isJoined: c.isJoined), j)
    }
    func clear() {
        if lifted != nil { return clearPiece() }
        guard pull == nil, mayWork() else { return }
        let l = sprite.current
        if l.isLocked { return say("“\(l.name)” is locked.") }
        guard sprite.cel != nil else { return }
        if l.isTiles, sprite.choice != nil { return say("On a tile layer, use the rubber. The chosen area is for dots.") }
        change("Clear") { $0.clearCel() }
    }

    // MARK: Moving a piece

    func toolChanged(_ old: Tool) {
        if pull != nil { up() }
        if old == .move { leaveMoving() }
        if tool == .move { lift() }
        canvas()?.toolChanged()
    }
    /// Takes what is chosen, or the whole picture, to move it.
    func lift() {
        guard page == .work, lifted == nil, !isWorking else { return }
        let l = sprite.current
        if l.isLocked { return say("“\(l.name)” is locked.") }
        do {
            guard let r = try sprite.lifted() else { return }
            let f = Piece.Form(at: r.at, r.piece)
            lifted = Lifted(base: r.sprite, piece: r.piece, start: f, chooses: sprite.choice != nil, isNew: false, name: "Move")
            form = f
            canvas()?.overlay.needsDisplay = true
        } catch { say(Self.words(error), long: true) }
    }
    func pull(_ f: Piece.Form) {
        guard let l = lifted, f != form else { return }
        guard l.piece.fits(f) else { return say("It cannot become larger.") }
        form = f
        laid = f == l.start && !l.isNew ? nil : l.base.laying(l.piece, f, chooses: l.chooses)
        show(); keepPiece()
        canvas()?.overlay.needsDisplay = true
    }
    func turnPiece(_ t: Turning) { guard var f = form else { return }; f.turn(t); pull(f) }
    func dropPiece() { let had = laid != nil; canvas()?.letPieceGo(); lifted = nil; form = nil; laid = nil; if had { keepPiece() }; canvas()?.overlay.needsDisplay = true }
    /// Lays it down where it is.
    func leaveMoving() {
        guard let l = lifted, let f = form else { return }
        let r = l.isNew || f != l.start ? laid ?? l.base.laying(l.piece, f, chooses: l.chooses) : nil
        dropPiece()
        guard let r else { return }
        if r.outside > 0 { say("\(r.outside.formatted()) dot\(r.outside == 1 ? "" : "s") outside the canvas \(r.outside == 1 ? "was" : "were") cut off. Undo brings \(r.outside == 1 ? "it" : "them") back.", long: true, stays: true) }
        // Laying it down must not take it up again at once
        let t = tool
        if t == .move { isLaying = true }
        commit(l.name, r.sprite, always: true)
        isLaying = false
    }
    func cancelMoving() { guard lifted != nil else { return }; dropPiece(); show(); if tool == .move { tool = .pencil } }
    func endMoving() { tool = .pencil }
    private func clearPiece() {
        guard let l = lifted else { return }
        dropPiece()
        if l.isNew { show() } else { commit("Clear", l.base) }
        tool = .pencil
    }

    // MARK: Copy and paste

    static let kind = NSPasteboard.PasteboardType("org.novrin.pixel.piece")
    struct Clip: Codable { var width: Int, height: Int, cells: Data, colours: [Colour], x: Int, y: Int }
    func copyOut(cuts: Bool, to b: NSPasteboard) {
        guard mayWork(), pull == nil else { return }
        // A piece that is just being moved is laid down first; the choice moves with it
        let isMoving = tool == .move
        leaveMoving()
        if cuts, sprite.current.isLocked { return say("“\(sprite.current.name)” is locked.") }
        do {
            guard let r = try sprite.copied() else { return say("There is nothing to copy here.") }
            let c = Clip(width: r.piece.width, height: r.piece.height, cells: r.piece.cells.withUnsafeBytes { Data($0) }, colours: sprite.colours.list, x: r.at.x, y: r.at.y)
            b.clearContents()
            b.setData(try PropertyListEncoder().encode(c), forType: Self.kind)
            // For other programs, exactly as large as it is
            if let one = r.piece.alone(sprite.colours), let png = try? Export.png(one, 0, scale: 1) { b.setData(png, forType: .png) }
            if cuts { dropPiece(); change("Cut") { $0.clearCel() } }
            if isMoving, !cuts, lifted == nil { lift() }
        } catch { say(Self.words(error), long: true) }
    }
    func paste(from b: NSPasteboard) {
        guard mayWork(), pull == nil else { return }
        if sprite.current.isTiles { return say("Pieces cannot be put on a tile layer yet. Choose a layer of dots.") }
        if sprite.current.isLocked { return say("“\(sprite.current.name)” is locked.") }
        // Before anything is read from the sprite: the piece in the hand belongs to it
        leaveMoving()
        if let d = b.data(forType: Self.kind), d.count < 1 << 24, let c = try? PropertyListDecoder().decode(Clip.self, from: d), let p = Piece(c) {
            if c.colours == sprite.colours.list { return place(p, Dot(c.x, c.y), sprite, "") }
            // Another palette: by colour
            var s = sprite
            let r = s.numbers(p.dots(Colours("", c.colours)))
            return place(Piece(p.width, p.height, zip(p.cells, r.cells).map { $0 == Piece.none ? $0 : $1 }), Dot(c.x, c.y), s, Self.words(r.added, r.changed))
        }
        guard let d = b.data(forType: .png) else { if tool == .move { lift() }; return say("There is no piece or PNG picture to put in.") }
        // From another program: read by the helper like a file from a stranger
        guard aside == nil else { return say("Wait until the last file is ready.") }
        let flag = Flag()
        begin("Reading the picture…", flag)
        let mine = copy, s = sprite
        Task {
            defer { end() }
            do {
                let k = try await apart { try ReaderHost().look(d, stop: flag).look }
                if k.colours > Limits.colours, !agree("Put it in with fewer colours?", "This picture has more than \(Limits.colours) colours. A sprite has room for \(Limits.colours), so its colours will change.", "Put It In") { return }
                let r = try await apart { () -> (Piece, Sprite, Int, Int) in
                    let host = ReaderHost()
                    let t = try host.take(d, reduction: k.colours > Limits.colours ? Reduction(.new(Limits.colours)) : nil, size: (k.head.width, k.head.height), stop: flag).sprite("")
                    var q = s
                    let n = q.numbers(t.image(0))
                    return (Piece(t.width, t.height, n.cells), q, n.added, n.changed)
                }
                // Everything may be different by now, also the layer
                guard copy === mine, mayWork() else { return }
                if sprite.current.isTiles { return say("Pieces cannot be put on a tile layer yet. Choose a layer of dots.") }
                if sprite.current.isLocked { return say("“\(sprite.current.name)” is locked.") }
                leaveMoving()
                var q = sprite
                // The palette may have changed meanwhile
                if q.colours != s.colours { return say("The palette was changed meanwhile. Put it in again.") }
                q.colours = r.1.colours
                place(r.0, Dot((q.width - r.0.width) / 2, (q.height - r.0.height) / 2), q, ([Self.words(r.2, r.3)] + k.head.notes).filter { !$0.isEmpty }.joined(separator: " "))
            } catch { say(Self.words(error), long: true) }
        }
    }
    static func words(_ added: Int, _ changed: Int) -> String {
        (added > 0 ? "\(added) new colour\(added == 1 ? "" : "s") in the palette. " : "") + (changed > 0 ? "The palette is full: \(changed.formatted()) colour\(changed == 1 ? "" : "s") became the closest one\(changed == 1 ? "" : "s")." : "")
    }
    private func place(_ p: Piece, _ at: Dot, _ s: Sprite, _ words: String) {
        stopPlaying()
        tool = .move
        leaveMoving(); dropPiece()
        // Never quite outside
        let q = Dot(min(max(at.x, 1 - p.width), s.width - 1), min(max(at.y, 1 - p.height), s.height - 1))
        let f = Piece.Form(at: q, p)
        lifted = Lifted(base: s, piece: p, start: f, chooses: sprite.choice != nil, isNew: true, name: "Put In")
        form = f
        laid = s.laying(p, f, chooses: sprite.choice != nil)
        show(); keepPiece(); canvas()?.overlay.needsDisplay = true
        if !words.isEmpty { say(words, long: true) }
    }
    /// The chosen dots as a brush.
    func makeBrush() {
        guard mayWork() else { return }
        leaveMoving()
        do {
            guard let r = try sprite.copied() else { return say("Choose what the brush should be first.") }
            guard r.piece.width <= Limits.brush, r.piece.height <= Limits.brush else { return say("A brush has at most \(Limits.brush) × \(Limits.brush) dots. This is \(r.piece.width) × \(r.piece.height).") }
            var n = drawer.content.brushes.count + 1
            while drawer.content.brushes.contains(where: { $0.name == "Brush \(n)" }) { n += 1 }
            guard drawer.keep(OwnBrush(name: "Brush \(n)", width: r.piece.width, height: r.piece.height, dots: r.piece.dots(sprite.colours))) else { return say("There is no room for another brush. Delete one first.") }
            tool = .pencil
            say("“Brush \(n)” is in the hand.")
        } catch { say(Self.words(error), long: true) }
    }
}

extension Piece {
    static let none = UInt16.max
    init?(_ c: Desk.Clip) {
        guard (1...Limits.side).contains(c.width), (1...Limits.side).contains(c.height), c.cells.count == c.width * c.height * 2, (1...Limits.colours).contains(c.colours.count), !c.colours.contains(where: { $0.a == 0 }) else { return nil }
        let v = [UInt16](unsafeUninitializedCapacity: c.width * c.height) { b, n in _ = c.cells.copyBytes(to: b); n = c.width * c.height }
        guard v.allSatisfy({ $0 == Self.none || Int($0) <= c.colours.count }) else { return nil }
        self.init(c.width, c.height, v)
    }
    /// As colours; what does not belong to it is clear.
    func dots(_ c: Colours) -> [UInt32] { cells.map { $0 == Self.none ? 0 : c[$0].bits } }
    /// A sprite of nothing else.
    func alone(_ c: Colours) -> Sprite? {
        guard width <= Limits.side, height <= Limits.side else { return nil }
        let s = Sprite(width, height, c)
        return s.laying(self, Form(at: Dot(0, 0), self), chooses: false).sprite
    }
}
