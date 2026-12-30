import AppKit
import PixelCore
import SwiftUI

/// The sprite as it will be seen: small, playing, and repeated if wished.
final class PreviewView: NSView {
    let desk: Desk
    private var layers: [CALayer] = [], clock: Timer?, begin = CACurrentMediaTime(), reel: Reel?, look: Sprite?, scale = 1, repeats = false
    private var known: [Int: (mark: Int, image: CGImage)] = [:], order: [Int] = [], shown = -1
    private let queue = DispatchQueue(label: "org.novrin.pixel.preview", qos: .userInitiated), render = Pot()
    private var isBusy = false, again = false
    /// Used on the queue only.
    private final class Pot: @unchecked Sendable { let render = Render() }
    init(_ d: Desk) {
        desk = d
        super.init(frame: .zero)
        wantsLayer = true; clipsToBounds = true
        for _ in 0..<9 { let l = CALayer(); l.magnificationFilter = .nearest; l.minificationFilter = .linear; l.actions = ["contents": NSNull(), "position": NSNull(), "bounds": NSNull(), "hidden": NSNull()]; layer?.addSublayer(l); layers.append(l) }
        setAccessibilityElement(true); setAccessibilityRole(.image); setAccessibilityLabel("Preview")
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    private static func mark(_ s: Sprite, _ f: Int) -> Int {
        var h = Hasher()
        h.combine(s.colours.list); h.combine(s.tiles?.id); h.combine(s.width); h.combine(s.height)
        for (l, k) in s.layers.enumerated() where k.isVisible && k.strength > 0 { if let c = s.cels[l][f] { h.combine(l); h.combine(k.strength); h.combine(c.id); h.combine(k.isTiles) } }
        return h.finalize()
    }
    /// Without tiles or on a layer of dots the sprite; on a tile layer, repeated, the tile in the hand.
    func update() {
        let c = desk.drawer.content
        guard desk.page == .work else { clock?.invalidate(); clock = nil; look = nil; return }
        scale = c.preview; repeats = c.previewRepeats
        let was = look, s = subject()
        look = s
        let r = s.times.count > 1 ? desk.round : Reel(s)
        if reel?.frames != r.frames || reel?.times != r.times { begin = CACurrentMediaTime() }
        reel = r
        if was?.width != s.width || was?.height != s.height { shown = -1; known = [:]; order = [] }
        place(); tick()
    }
    private func subject() -> Sprite {
        let s = desk.laid?.sprite ?? desk.sprite
        guard repeats, s.current.isTiles, let t = s.tiles, !t.tiles.isEmpty else { return s }
        let one = Sprite(t.width, t.height, s.colours)
        return one.laying(Piece(t.width, t.height, t.look(Place(desk.tile, desk.lies))), Piece.Form(at: Dot(0, 0), Piece(t.width, t.height, t.look(Place(desk.tile)))), chooses: false).sprite
    }
    override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); place() }
    private func place() {
        guard let s = look, bounds.width > 0 else { return }
        let w = Double(s.width * scale), h = Double(s.height * scale), x = ((bounds.width - w) / 2).rounded(), y = ((bounds.height - h) / 2).rounded()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for (i, l) in layers.enumerated() { l.frame = CGRect(x: x + Double(i % 3 - 1) * w, y: y + Double(i / 3 - 1) * h, width: w, height: h); l.isHidden = !(i == 4 || repeats); l.contentsGravity = .resize }
        CATransaction.commit()
    }
    private func tick() {
        clock?.invalidate(); clock = nil
        guard let s = look, let r = reel else { return }
        let plays = desk.drawer.content.previewPlays && r.frames.count > 1 && window?.occlusionState.contains(.visible) != false
        if plays {
            let (i, left) = r.at((CACurrentMediaTime() - begin) * 1000)
            show(s, r.frames[i])
            let t = Timer(timeInterval: max(left / 1000, 0.002), repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            t.tolerance = 0.001
            RunLoop.main.add(t, forMode: .common)
            clock = t
        } else { show(s, min(s.frame, s.times.count - 1)) }
    }
    private func show(_ s: Sprite, _ f: Int) {
        let m = Self.mark(s, f)
        if let k = known[f], k.mark == m { if shown != m { put(k.image, m) }; return }
        // One at a time beside the window; what comes meanwhile is left out
        if isBusy { again = true; return }
        isBusy = true
        queue.async { [render, weak self] in
            render.render.show(s, frame: f)
            let i = Screen.picture(render.render.dots, s.width, s.height)
            Task { @MainActor in
                guard let self else { return }
                self.isBusy = false
                if let i { self.keep(f, m, i, s.count); self.put(i, m) }
                if self.again { self.again = false; if self.clock == nil { self.tick() } }
            }
        }
    }
    private func keep(_ f: Int, _ m: Int, _ i: CGImage, _ dots: Int) {
        if known[f] == nil { order.append(f) }
        known[f] = (m, i)
        while order.count > max(4, (256 << 20) / (dots * 4)) { known[order.removeFirst()] = nil }
    }
    private func put(_ i: CGImage, _ m: Int) { shown = m; CATransaction.begin(); CATransaction.setDisableActions(true); layers.forEach { $0.contents = i }; CATransaction.commit() }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard let window else { clock?.invalidate(); clock = nil; return }
        NotificationCenter.default.addObserver(self, selector: #selector(seen), name: NSWindow.didChangeOcclusionStateNotification, object: window)
        update()
    }
    @objc private func seen() { tick() }
}
enum Preview {
    /// A small picture for the first page: enlarged by whole numbers, or every second, third … dot.
    static func small(_ s: Sprite) -> Data? {
        let m = max(s.width, s.height)
        if m <= 256 { return try? Export.png(s, 0, scale: max(1, 256 / m)) }
        let k = (m + 255) / 256, w = s.width / k, h = s.height / k, d = s.image(0)
        guard w > 0, h > 0 else { return nil }
        var o = [UInt32](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w { o[y * w + x] = d[y * k * s.width + x * k] } }
        var one = Sprite(w, h, Colours("", [.black]))
        let c = one.numbers(o).cells
        let p = Piece(w, h, c)
        return try? Export.png(one.laying(p, Piece.Form(at: Dot(0, 0), p), chooses: false).sprite, 0, scale: 1)
    }
}
struct PreviewPanel: View {
    let desk: Desk
    var body: some View {
        let c = desk.drawer.content, s = desk.sprite, form = desk.form.map { "\($0)".hashValue } ?? 0
        VStack(spacing: 6) {
            HStack(spacing: 2) {
                Heading("Preview")
                Spacer(minLength: 0)
                Sign(symbol: c.previewPlays ? "pause.fill" : "play.fill", help: c.previewPlays ? "Stop the preview" : "Play the preview", size: 11, width: 26, height: 24) { desk.drawer.content.previewPlays.toggle() }.disabled(s.times.count < 2)
                Sign(symbol: "square.grid.3x3.fill", help: "Repeat on all sides", isOn: c.previewRepeats, size: 12, width: 28, height: 24) { desk.drawer.content.previewRepeats.toggle() }
                Pick("Size of the preview", c.preview, [1, 2, 3, 4, 6, 8].map { ("× \($0)", $0) }) { desk.drawer.content.preview = $0 }.frame(width: 58)
            }
            PreviewFrame(desk: desk, mark: [desk.editor.version, s.layer, s.frame, c.preview, c.previewPlays ? 1 : 0, c.previewRepeats ? 1 : 0, desk.tile, desk.lies.hashValue, form])
                .frame(maxWidth: .infinity, minHeight: 60, maxHeight: .infinity).background(Checker()).clipShape(.rect(cornerRadius: 8))
        }
        .padding(9).modifier(Beside())
    }
}
private struct PreviewFrame: NSViewRepresentable {
    let desk: Desk, mark: [Int]
    func makeNSView(context: Context) -> PreviewView { PreviewView(desk) }
    func updateNSView(_ v: PreviewView, context: Context) { v.update() }
}
