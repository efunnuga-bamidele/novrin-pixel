import AppKit
import PixelCore
import QuartzCore

/// The sprite as it is seen, and the hand that draws on it.
final class CanvasView: NSView {
    let desk: Desk, overlay: Overlay
    private(set) var camera = Camera()
    /// False in windows that nobody sees: nothing is sent to the screen.
    var isShown = true
    var pasteboard = NSPasteboard.general
    private var wantsFit = true
    /// Where the last stroke ended, for straight lines with ⇧.
    private var last: Dot?
    /// The dot under the mouse.
    private(set) var hover: Dot? { didSet { if hover != oldValue { overlay.needsDisplay = true; onHover(hover) } } }
    var onHover: (Dot?) -> Void = { _ in }
    /// What the hand is doing beside drawing.
    enum Drag { case pan(CGPoint), piece(Dot, Piece.Form), turn(Double, Piece.Form), size(Piece.Form), axis(isAcross: Bool) }
    private(set) var drag: Drag?
    private var pinch = 1.0

    init(_ d: Desk) {
        desk = d; overlay = Overlay()
        super.init(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        overlay.frame = bounds; overlay.autoresizingMask = [.width, .height]; overlay.canvas = self
        addSubview(overlay)
        registerForDraggedTypes([.fileURL])
        setAccessibilityElement(true); setAccessibilityRole(.image)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }
    override var isOpaque: Bool { true }
    override func accessibilityLabel() -> String? { let s = desk.sprite; return "Canvas, \(s.width) by \(s.height) dots, layer “\(s.current.name)”, frame \(s.frame + 1) of \(s.times.count)" }
    func focus() { window?.makeFirstResponder(self) }

    // MARK: Showing

    override func makeBackingLayer() -> CALayer {
        let l = CAMetalLayer()
        l.device = MTLCreateSystemDefaultDevice(); l.pixelFormat = Screen.format; l.framebufferOnly = !Screen.canProve; l.isOpaque = true
        // The numbers of the colours go to the screen as sRGB, as they do in the files
        l.colorspace = Screen.space
        return l
    }
    override var wantsUpdateLayer: Bool { true }
    var backing: Double { Double(window?.backingScaleFactor ?? 2) }
    private var style: Screen.Style {
        let c = desk.drawer.content, t = desk.sprite.tiles
        return Screen.Style(ground: desk.isDark ? 0.17 : 0.62, showsDots: c.showsDots, tile: c.showsTiles ? t.map { ($0.width, $0.height) } : nil, isRepeated: desk.isRepeated, backing: backing)
    }
    private var isWaiting = false
    /// Draws once at the end of this moment, however often it is asked. Not through `needsDisplay`: macOS does not ask a view for a Metal layer that it brought itself.
    func refresh() {
        if !isShown { overlay.needsDisplay = true; return }
        guard !isWaiting else { return }
        isWaiting = true
        RunLoop.main.perform(inModes: [.common]) { [weak self] in MainActor.assumeIsolated { self?.isWaiting = false; self?.drawNow() } }
    }
    private func drawNow() {
        // Nobody sees it: the last picture is drawn when somebody does
        guard isShown, desk.page == .work, let l = layer as? CAMetalLayer, bounds.width >= 1, bounds.height >= 1, isSeen else { return }
        let size = CGSize(width: (bounds.width * backing).rounded(), height: (bounds.height * backing).rounded())
        if l.drawableSize != size { l.drawableSize = size }
        if l.contentsScale != backing { l.contentsScale = backing }
        if !desk.screen.draw(l, camera, style) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.004) { [weak self] in self?.refresh() } }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        if let window { NotificationCenter.default.addObserver(self, selector: #selector(seen), name: NSWindow.didChangeOcclusionStateNotification, object: window) }
        refresh()
    }
    @objc private func seen() { refresh() }
    /// Tests draw also when another window lies above.
    var drawsAlways = false
    private var isSeen: Bool { drawsAlways || window?.occlusionState.contains(.visible) == true }
    #if DEBUG
    func proves(_ p: [UInt32]) -> Bool { desk.screen.dots(camera, style).map { zip($0, p).allSatisfy { $0 | 255 << 24 == $1 | 255 << 24 } } == true }
    #endif
    func image() -> CGImage? { desk.screen.image(camera, style) }
    func followLook() { refresh() }

    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); resized() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); resized() }
    private func resized() {
        guard bounds.width >= 1, bounds.height >= 1 else { return }
        let w = (bounds.width * backing).rounded(), h = (bounds.height * backing).rounded()
        guard w != camera.width || h != camera.height else { return }
        var c = camera
        // The middle stays in the middle
        c.x += ((w - c.width) / 2).rounded(); c.y += ((h - c.height) / 2).rounded(); c.width = w; c.height = h
        if wantsFit { c.fit(desk.sprite.width, desk.sprite.height) }
        look(c)
    }
    func look(_ c: Camera) {
        var c = c
        c.hold(desk.sprite.width, desk.sprite.height)
        camera = c
        if desk.zoom != c.scale / backing { desk.zoom = c.scale / backing }
        refresh(); overlay.needsDisplay = true
    }
    func fit() { var c = camera; c.fit(desk.sprite.width, desk.sprite.height); look(c); wantsFit = true }
    func zoom(_ by: Int) { zoom(to: Camera.step(camera.scale, by)) }
    /// One point of the screen for each dot.
    func real() { zoom(to: Camera.near(backing)) }
    private func zoom(to s: Double, at p: CGPoint? = nil) {
        guard s != camera.scale else { return }
        var c = camera
        c.zoom(to: s, p.map { Double($0.x) * backing } ?? c.width / 2, p.map { Double($0.y) * backing } ?? c.height / 2)
        wantsFit = false
        look(c)
    }
    func opened() { last = nil; drag = nil; fit(); toolChanged() }
    func sizeChanged() { last = nil; fit() }
    func toolChanged() { window?.invalidateCursorRects(for: self); overlay.needsDisplay = true }
    /// A dot's place in the view, in points.
    func place(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: (camera.x + x * camera.scale) / backing, y: (camera.y + y * camera.scale) / backing) }
    func dot(_ p: CGPoint) -> Dot { let q = camera.at(Double(p.x) * backing, Double(p.y) * backing); return Dot(Int(min(max(q.x, -1e6), 1e6).rounded(.down)), Int(min(max(q.y, -1e6), 1e6).rounded(.down))) }

    // MARK: Mouse

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: desk.hand == .hand ? .openHand : desk.hand == .move ? .arrow : .crosshair) }
    /// An event that belongs to no window tells its place on the screen.
    private func at(_ e: NSEvent) -> CGPoint { convert(e.window == nil ? window?.convertPoint(fromScreen: e.locationInWindow) ?? .zero : e.locationInWindow, from: nil) }
    override func mouseMoved(with e: NSEvent) { hover = desk.page == .work ? dot(at(e)) : nil }
    override func mouseExited(with e: NSEvent) { hover = nil }
    private func join(_ e: NSEvent) -> Sprite.Join? { e.modifierFlags.contains(.shift) ? .add : e.modifierFlags.contains(.option) ? .less : nil }

    override func mouseDown(with e: NSEvent) { press(e, false) }
    override func rightMouseDown(with e: NSEvent) { press(e, true) }
    private func press(_ e: NSEvent, _ second: Bool) {
        focus()
        guard desk.page == .work, desk.pull == nil, drag == nil else { return }
        let q = at(e), p = dot(q)
        hover = p
        if desk.hand == .hand { drag = .pan(q); NSCursor.closedHand.push(); return }
        if let a = axis(q) { drag = .axis(isAcross: a); return }
        if desk.hand == .move {
            if second { return }
            if desk.lifted == nil { desk.lift() }
            guard desk.lifted != nil, let f = desk.form else { return }
            let b = handles()
            if let t = b.turn, hypot(t.x - q.x, t.y - q.y) < 11 { drag = .turn(angle(q, f), f) } else if b.corners.contains(where: { hypot($0.x - q.x, $0.y - q.y) < 10 }), !inside(q, b.corners, 8) { drag = .size(f) } else { drag = .piece(p, f) }
            return
        }
        let joins = desk.hand.chooses ? join(e) : nil, isLine = e.modifierFlags.contains(.shift) && [.pencil, .rubber, .shade].contains(desk.hand)
        desk.down(p, second: second, join: joins, from: isLine ? last : nil)
        last = desk.pull == nil && desk.hand != .fill ? last : p
    }
    override func mouseDragged(with e: NSEvent) { drag(e) }
    override func rightMouseDragged(with e: NSEvent) { drag(e) }
    private func drag(_ e: NSEvent) {
        let q = at(e), p = dot(q)
        hover = p
        let isShift = e.modifierFlags.contains(.shift)
        switch drag {
        case .pan(let from):
            var c = camera
            c.x += ((q.x - from.x) * backing).rounded(); c.y += ((q.y - from.y) * backing).rounded()
            drag = .pan(q); wantsFit = false; look(c)
        case .piece(let from, let f):
            var g = f
            let dx = p.x - from.x, dy = p.y - from.y
            g.move(isShift && abs(dx) < abs(dy) ? 0 : dx, isShift && abs(dx) >= abs(dy) ? 0 : dy)
            desk.pull(g)
        case .turn(let from, let f):
            var g = f
            var a = f.angle + angle(q, f) - from
            // Fifteen degrees with ⇧, otherwise whole ones
            a = isShift ? (a / 15).rounded() * 15 : a.rounded()
            g.angle = (a.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
            desk.pull(g)
        case .size(let f):
            guard let l = desk.lifted else { return }
            let m = place(Double(f.x2) / 2, Double(f.y2) / 2), half = hypot(Double(l.piece.width), Double(l.piece.height)) / 2 * camera.scale / backing
            var g = f
            g.scale = max(1, Int((hypot(q.x - m.x, q.y - m.y) / max(half, 1)).rounded()))
            if l.piece.fits(g) { desk.pull(g) }
        case .axis(let isAcross):
            let u = camera.at(Double(q.x) * backing, Double(q.y) * backing), s = desk.sprite
            if isAcross { desk.mirrors.x2 = min(max(Int((u.x * 2).rounded()) - 1, 0), 2 * s.width - 2) } else { desk.mirrors.y2 = min(max(Int((u.y * 2).rounded()) - 1, 0), 2 * s.height - 2) }
            overlay.needsDisplay = true
        case nil: if desk.pull != nil { desk.move(p, isEven: isShift); if [.pencil, .rubber, .shade].contains(desk.hand) { last = p } }
        }
    }
    override func mouseUp(with e: NSEvent) { release(e) }
    override func rightMouseUp(with e: NSEvent) { release(e) }
    private func release(_ e: NSEvent) {
        if case .pan = drag { NSCursor.pop() }
        if drag != nil { drag = nil; overlay.needsDisplay = true; return }
        desk.up()
    }
    override func otherMouseDown(with e: NSEvent) { if desk.page == .work, desk.pull == nil, drag == nil { drag = .pan(at(e)); NSCursor.closedHand.push() } }
    override func otherMouseDragged(with e: NSEvent) { if case .pan = drag { drag(e) } }
    override func otherMouseUp(with e: NSEvent) { if case .pan = drag { release(e) } }
    /// The app is left in the middle of a stroke: what is drawn stays.
    func letGo() { if case .pan = drag { NSCursor.pop() }; drag = nil; if desk.pull != nil { desk.up() }; desk.borrowed = nil; toolChanged() }
    /// The piece that is being dragged is not in the hand any more.
    func letPieceGo() { switch drag { case .piece, .turn, .size: drag = nil; default: break } }
    override func resignFirstResponder() -> Bool { if desk.borrowed != nil { desk.borrowed = nil; toolChanged() }; return true }

    override func scrollWheel(with e: NSEvent) {
        guard desk.page == .work else { return }
        if e.modifierFlags.contains(.command) || !e.hasPreciseScrollingDeltas {
            pinch *= exp(Double(e.scrollingDeltaY) * (e.hasPreciseScrollingDeltas ? 0.01 : 0.25))
            return pinched(at(e))
        }
        var c = camera
        c.x += (Double(e.scrollingDeltaX) * backing).rounded(); c.y += (Double(e.scrollingDeltaY) * backing).rounded()
        wantsFit = false
        look(c)
        hover = dot(at(e))
    }
    override func magnify(with e: NSEvent) { guard desk.page == .work else { return }; if e.phase == .began { pinch = 1 }; pinch *= 1 + Double(e.magnification); pinched(at(e)) }
    /// Goes to the next whole step as soon as the fingers have gone far enough.
    private func pinched(_ p: CGPoint) {
        let to = Camera.near(camera.scale * pinch)
        if to != camera.scale { pinch *= camera.scale / to; zoom(to: to, at: p) }
        hover = dot(p)
    }
    override func smartMagnify(with e: NSEvent) { if desk.page == .work { if wantsFit { real() } else { fit() } } }

    // MARK: Handles

    /// The corners of the piece as it lies, and the handle to turn it.
    func handles() -> (corners: [CGPoint], turn: CGPoint?) {
        guard let l = desk.lifted, let f = desk.form else { return ([], nil) }
        let isTurned = f.quarters % 2 == 1, w = Double((isTurned ? l.piece.height : l.piece.width) * f.scale) / 2, h = Double((isTurned ? l.piece.width : l.piece.height) * f.scale) / 2
        let a = f.angle * .pi / 180, m = (Double(f.x2) / 2, Double(f.y2) / 2)
        func at(_ x: Double, _ y: Double) -> CGPoint { place(m.0 + x * cos(a) - y * sin(a), m.1 + x * sin(a) + y * cos(a)) }
        let top = at(0, -h)
        return ([at(-w, -h), at(w, -h), at(w, h), at(-w, h)], CGPoint(x: top.x + 24 * sin(a), y: top.y - 24 * cos(a)))
    }
    private func angle(_ q: CGPoint, _ f: Piece.Form) -> Double { let m = place(Double(f.x2) / 2, Double(f.y2) / 2); return atan2(q.y - m.y, q.x - m.x) * 180 / .pi }
    /// Well inside of the box, so that a small piece can still be moved.
    private func inside(_ q: CGPoint, _ c: [CGPoint], _ by: Double) -> Bool {
        let m = CGPoint(x: (c[0].x + c[2].x) / 2, y: (c[0].y + c[2].y) / 2), d = hypot(q.x - m.x, q.y - m.y)
        return c.allSatisfy { hypot($0.x - q.x, $0.y - q.y) > d } || d < by
    }
    /// The grip of a mirror's axis: true for the one between left and right.
    private func axis(_ q: CGPoint) -> Bool? {
        for (i, g) in grips().enumerated() { if let g, hypot(g.x - q.x, g.y - q.y) < 9 { return i == 0 } }
        return nil
    }
    func grips() -> [CGPoint?] {
        let s = desk.sprite, a = place(0, 0), b = place(Double(s.width), Double(s.height))
        return [desk.mirrors.x2.map { CGPoint(x: place(Double($0 + 1) / 2, 0).x, y: max(a.y - 10, 10)) }, desk.mirrors.y2.map { CGPoint(x: max(a.x - 10, 10), y: place(0, Double($0 + 1) / 2).y) }].map { $0.flatMap { $0.x <= b.x + 20 && $0.y <= b.y + 20 ? $0 : nil } }
    }

    // MARK: Keys

    override func keyDown(with e: NSEvent) {
        guard desk.page == .work, let k = e.charactersIgnoringModifiers?.lowercased() else { return super.keyDown(with: e) }
        let isShift = e.modifierFlags.contains(.shift)
        guard e.modifierFlags.intersection([.command, .control]).isEmpty else { return super.keyDown(with: e) }
        switch (k, e.keyCode) {
        case (" ", _): if !e.isARepeat, desk.pull == nil, drag == nil { desk.borrowed = .hand; toolChanged() }
        case (_, 53): escape()
        case (_, 36), (_, 76): if desk.tool == .move { desk.endMoving() } else { desk.togglePlaying() }
        case (_, 51), (_, 117): desk.clear()
        case (_, 123): nudge(-1, 0, isShift)
        case (_, 124): nudge(1, 0, isShift)
        case (_, 125): nudge(0, 1, isShift)
        case (_, 126): nudge(0, -1, isShift)
        case ("[", _), ("{", _): desk.size(by: -1)
        case ("]", _), ("}", _): desk.size(by: 1)
        case (",", _), ("<", _): desk.step(-1)
        case (".", _), (">", _): desk.step(1)
        case ("+", _), ("=", _): zoom(1)
        case ("-", _): zoom(-1)
        default:
            if e.isARepeat { return }
            if k == "x" { desk.swapColours() }
            else if let n = Int(k), k.count == 1 { let v = n == 0 ? 10 : n; if v <= desk.sprite.colours.list.count { if isShift { desk.second = UInt16(v) } else { desk.first = UInt16(v) } } }
            else if desk.pull == nil, let t = Tool.allCases.first(where: { $0.key == k }) { desk.tool = t }
            else { super.keyDown(with: e) }
        }
    }
    override func keyUp(with e: NSEvent) { if e.charactersIgnoringModifiers == " ", desk.borrowed == .hand { if case .pan = drag { NSCursor.pop(); drag = nil }; desk.borrowed = nil; toolChanged() } }
    override func flagsChanged(with e: NSEvent) {
        super.flagsChanged(with: e)
        guard desk.page == .work, desk.pull == nil, drag == nil, desk.borrowed != .hand else { return }
        let picks = e.modifierFlags.contains(.option) && desk.tool.draws
        if picks != (desk.borrowed == .pick) { desk.borrowed = picks ? .pick : nil; toolChanged() }
    }
    func escape() { if desk.pull != nil { desk.drop() } else if desk.playing != nil { desk.stopPlaying() } else if desk.tool == .move { desk.cancelMoving() } else { desk.chooseNothing() } }
    /// The arrows move a piece; otherwise they go through frames and layers.
    private func nudge(_ x: Int, _ y: Int, _ far: Bool) {
        if desk.tool == .move { guard var f = desk.form else { return }; f.move(x * (far ? 8 : 1), y * (far ? 8 : 1)); return desk.pull(f) }
        if x != 0 { desk.step(x) } else { desk.go(layer: desk.sprite.layer - y, keeps: true) }
    }
    @objc func copy(_ s: Any?) { desk.copyOut(cuts: false, to: pasteboard) }
    @objc func cut(_ s: Any?) { desk.copyOut(cuts: true, to: pasteboard) }
    @objc func paste(_ s: Any?) { desk.paste(from: pasteboard) }
    @objc override func selectAll(_ s: Any?) { desk.change("Choose All") { $0.chooseAll() } }

    // MARK: Files that are dropped

    var onDrop: ([URL]) -> Void = { _ in }
    private func files(_ i: any NSDraggingInfo) -> [URL] { (i.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? [] }
    override func draggingEntered(_ i: any NSDraggingInfo) -> NSDragOperation { files(i).isEmpty ? [] : .copy }
    override func performDragOperation(_ i: any NSDraggingInfo) -> Bool { let f = files(i); if f.isEmpty { return false }; onDrop(f); return true }
}

/// Lines and handles above the picture. Clicks go through it.
final class Overlay: NSView {
    weak var canvas: CanvasView?
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    /// The border of a form, for the dots under the mouse.
    private var known: (tip: Tip, path: [(Int, Int, Int, Int)])?
    private func border(_ t: Tip) -> [(Int, Int, Int, Int)] {
        if let known, known.tip == t { return known.path }
        var p: [(Int, Int, Int, Int)] = []
        func on(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < t.width && y < t.height && t.cells[y * t.width + x] != 0 }
        for y in 0...t.height { var a: Int?; for x in 0...t.width { let e = x < t.width && on(x, y) != on(x, y - 1); if e, a == nil { a = x } else if !e, let b = a { p.append((b, y, x, y)); a = nil } } }
        for x in 0...t.width { var a: Int?; for y in 0...t.height { let e = y < t.height && on(x, y) != on(x - 1, y); if e, a == nil { a = y } else if !e, let b = a { p.append((x, b, x, y)); a = nil } } }
        known = (t, p)
        return p
    }
    override func draw(_ dirty: NSRect) {
        guard let v = canvas, let c = NSGraphicsContext.current?.cgContext, v.desk.page == .work else { return }
        // Only for pictures of a window that nobody sees
        if !v.isShown, let i = v.image() { c.saveGState(); c.translateBy(x: 0, y: bounds.height); c.scaleBy(x: 1, y: -1); c.interpolationQuality = .none; c.draw(i, in: bounds); c.restoreGState() }
        let d = v.desk, s = d.sprite
        func stroke(_ p: CGPath, dash: [CGFloat] = [], _ colour: NSColor = .white, wide: Double = 1.2) {
            c.setLineDash(phase: 0, lengths: [])
            c.setStrokeColor(NSColor.black.withAlphaComponent(0.55).cgColor); c.setLineWidth(wide + 1.6); c.addPath(p); c.strokePath()
            c.setLineDash(phase: 0, lengths: dash)
            c.setStrokeColor(colour.cgColor); c.setLineWidth(wide); c.addPath(p); c.strokePath()
            c.setLineDash(phase: 0, lengths: [])
        }
        func line(_ p: [CGPoint], closed: Bool = false, dash: [CGFloat] = [], _ colour: NSColor = .white) { guard p.count > 1 else { return }; let q = CGMutablePath(); q.addLines(between: p); if closed { q.closeSubpath() }; stroke(q, dash: dash, colour) }
        func handle(_ p: CGPoint, round: Bool = false, _ colour: NSColor = .white) {
            let r = CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9), q = round ? CGPath(ellipseIn: r, transform: nil) : CGPath(rect: r, transform: nil)
            c.setFillColor(colour.cgColor); c.addPath(q); c.fillPath()
            c.setStrokeColor(NSColor(red: 0.1, green: 0.3, blue: 0.42, alpha: 1).cgColor); c.setLineWidth(1.5); c.addPath(q); c.strokePath()
        }
        func rect(_ b: Box) -> CGRect { let p = v.place(Double(b.x0), Double(b.y0)), q = v.place(Double(b.x1), Double(b.y1)); return CGRect(x: p.x, y: p.y, width: q.x - p.x, height: q.y - p.y) }
        // Mirrors
        let pink = NSColor(red: 1, green: 0.55, blue: 0.85, alpha: 1), a = v.place(0, 0), b = v.place(Double(s.width), Double(s.height)), g = v.grips()
        if let p = g[0] { line([CGPoint(x: p.x, y: a.y - 6), CGPoint(x: p.x, y: b.y + 6)], pink); handle(p, round: true, pink) }
        if let p = g[1] { line([CGPoint(x: a.x - 6, y: p.y), CGPoint(x: b.x + 6, y: p.y)], pink); handle(p, round: true, pink) }
        switch d.pull {
        case .area(let p, let q, _): stroke(CGPath(rect: rect(Box(p, q)), transform: nil), dash: [5, 4])
        case .lasso(let l, _): line(l.map { v.place(Double($0.x) + 0.5, Double($0.y) + 0.5) }, closed: true, dash: [5, 4])
        case .gradient(let p, let q, _, _, _): let l = [p, q].map { v.place(Double($0.x) + 0.5, Double($0.y) + 0.5) }; line(l); l.forEach { handle($0, round: true) }
        default: break
        }
        if d.tool == .move, d.lifted != nil {
            let h = v.handles()
            line(h.corners, closed: true, dash: [5, 4])
            if let t = h.turn { line([CGPoint(x: (h.corners[0].x + h.corners[1].x) / 2, y: (h.corners[0].y + h.corners[1].y) / 2), t]); handle(t, round: true) }
            h.corners.forEach { handle($0) }
        }
        // Where the next dots would go
        if let p = v.hover, d.hand.draws, d.playing == nil, v.drag == nil {
            let k = d.ground, path = CGMutablePath()
            if k == .map, let t = s.tiles { let x = Int((Double(p.x) / Double(t.width)).rounded(.down)) * t.width, y = Int((Double(p.y) / Double(t.height)).rounded(.down)) * t.height; path.addRect(rect(Box(x, y, x + t.width, y + t.height))) }
            else if v.camera.scale / v.backing >= 2 || (d.hand.hasTip && d.tip(k).width > 2) {
                let t = d.hand.hasTip ? d.tip(k) : Tip(.square, 1), x = p.x - t.width / 2, y = p.y - t.height / 2
                for e in border(t) { path.move(to: v.place(Double(x + e.0), Double(y + e.1))); path.addLine(to: v.place(Double(x + e.2), Double(y + e.3))) }
            }
            if !path.isEmpty { stroke(path, NSColor.white.withAlphaComponent(0.95), wide: 1) }
        }
    }
}
