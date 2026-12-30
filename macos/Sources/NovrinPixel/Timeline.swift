import AppKit
import PixelCore
import SwiftUI

/// Layers are rows, frames are columns.
final class TableView: CellsView {
    let desk: Desk
    private var x = 0.0, y = 0.0
    static let left = 214.0, cell = 26.0, line = 24.0, lane = 16.0, heads = 20.0
    private let marker = CALayer()
    init(_ d: Desk) {
        desk = d
        super.init(frame: .zero)
        wantsLayer = true; clipsToBounds = true
        marker.backgroundColor = NSColor(srgbRed: 0.74, green: 0.96, blue: 0.86, alpha: 0.5).cgColor; marker.isHidden = true
        marker.actions = ["position": NSNull(), "bounds": NSNull(), "hidden": NSNull()]
        layer?.addSublayer(marker)
    }
    required init?(coder: NSCoder) { nil }
    private var s: Sprite { desk.sprite }
    /// Parts in lanes, so that those that overlap lie below each other.
    private var lanes: [(part: Part, lane: Int)] {
        var ends: [Int] = [], out: [(Part, Int)] = []
        for p in s.parts { let i = ends.firstIndex { $0 < p.from } ?? min(ends.count, 2); if i == ends.count { ends.append(p.to) } else { ends[i] = max(ends[i], p.to) }; out.append((p, i)) }
        return out
    }
    private var top: Double { Self.heads + Double((lanes.map(\.lane).max() ?? -1) + 1) * Self.lane }
    private func row(_ l: Int) -> Double { top + Double(s.layers.count - 1 - l) * Self.line - y }
    private func column(_ f: Int) -> Double { Self.left + Double(f) * Self.cell - x }
    private var seen: (frames: Range<Int>, layers: [Int]) {
        let a = max(0, Int(x / Self.cell)), b = min(s.times.count, Int((x + bounds.width - Self.left) / Self.cell) + 1)
        return (a..<max(a, b), s.layers.indices.filter { row($0) + Self.line > top && row($0) < bounds.height })
    }
    private func hold() {
        x = min(max(x, 0), max(0, Double(s.times.count) * Self.cell + 30 - (bounds.width - Self.left))).rounded()
        y = min(max(y, 0), max(0, Double(s.layers.count) * Self.line - (bounds.height - top))).rounded()
    }
    override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); hold(); needsDisplay = true }
    private var last: (Int, Int) = (-1, -1)
    /// After a change: the place of the work comes into sight.
    func update() {
        if last != (s.layer, s.frame) {
            last = (s.layer, s.frame)
            let c = column(s.frame), r = row(s.layer)
            if c < Self.left { x += c - Self.left } else if c + Self.cell > bounds.width { x += c + Self.cell - bounds.width }
            if r < top { y += r - top } else if r + Self.line > bounds.height { y += r + Self.line - bounds.height }
        }
        hold(); needsDisplay = true; follow()
    }
    /// Only a small bar moves while it plays.
    func follow() {
        guard let f = desk.playing else { marker.isHidden = true; return }
        let c = column(f)
        marker.isHidden = c < Self.left
        marker.frame = CGRect(x: c, y: 0, width: Self.cell, height: bounds.height)
    }
    override func scrollWheel(with e: NSEvent) { x -= Double(e.scrollingDeltaX) * (e.hasPreciseScrollingDeltas ? 1 : 12); y -= Double(e.scrollingDeltaY) * (e.hasPreciseScrollingDeltas ? 1 : 12); hold(); needsDisplay = true; follow() }

    // MARK: Drawing

    override func draw(_ dirty: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        let s = s, v = seen, now = desk.frames, wide = bounds.width
        c.saveGState()
        c.clip(to: CGRect(x: 0, y: top, width: wide, height: max(0, bounds.height - top)))
        for l in v.layers {
            let k = s.layers[l], r = row(l), isNow = l == s.layer
            if isNow { c.setFillColor(white(0.13).cgColor); c.fill(CGRect(x: 0, y: r, width: wide, height: Self.line)) }
            Signs.draw(k.isVisible ? "eye.fill" : "eye.slash", NSRect(x: 4, y: r, width: 24, height: Self.line), k.isVisible ? 0.9 : 0.4)
            Signs.draw(k.isLocked ? "lock.fill" : "lock.open", NSRect(x: 28, y: r, width: 22, height: Self.line), k.isLocked ? 1 : 0.28)
            if k.isTiles { Signs.draw("square.grid.2x2.fill", NSRect(x: 50, y: r, width: 18, height: Self.line), 0.8) }
            write(k.name, NSRect(x: k.isTiles ? 70 : 54, y: r, width: Self.left - (k.isTiles ? 112 : 96), height: Self.line), 12, isNow ? .semibold : .medium, white(k.isVisible ? 1 : 0.55))
            if k.strength < 100 { write("\(k.strength) %", NSRect(x: Self.left - 42, y: r, width: 40, height: Self.line), 10.5, .medium, white(0.7)) }
            c.setFillColor(white(0.07).cgColor); c.fill(CGRect(x: 0, y: r + Self.line - 1, width: wide, height: 1))
        }
        c.clip(to: CGRect(x: Self.left, y: 0, width: max(0, wide - Self.left), height: bounds.height))
        for l in v.layers {
            let r = row(l)
            for f in v.frames {
                let q = CGRect(x: column(f), y: r, width: Self.cell - 1, height: Self.line - 1), isHere = l == s.layer && f == s.frame
                c.setFillColor(white(isHere ? 0.42 : l == s.layer && now.contains(f) ? 0.24 : now.contains(f) ? 0.12 : 0.05).cgColor); c.fill(q)
                if isHere { c.setStrokeColor(white(0.95).cgColor); c.setLineWidth(1.5); c.stroke(q.insetBy(dx: 0.75, dy: 0.75)) }
                guard let e = s.cels[l][f] else { continue }
                // The same picture as in the frame before is joined to it
                let isSame = f > 0 && s.cels[l][f - 1] === e
                c.setFillColor(white(s.layers[l].isVisible ? 0.92 : 0.4).cgColor)
                if isSame { c.fill(CGRect(x: q.minX - Self.cell / 2 + 3, y: q.midY - 1, width: Self.cell - 6, height: 2)); c.fillEllipse(in: CGRect(x: q.midX - 2.5, y: q.midY - 2.5, width: 5, height: 5)) } else { c.fill(CGRect(x: q.midX - 4, y: q.midY - 4, width: 8, height: 8)) }
            }
        }
        c.restoreGState()
        // Numbers and parts
        c.saveGState()
        c.clip(to: CGRect(x: Self.left, y: 0, width: max(0, wide - Self.left), height: bounds.height))
        let h = top - Self.heads
        for (p, i) in lanes {
            let a = column(p.from), b = column(p.to) + Self.cell - 1
            guard b > Self.left, a < wide else { continue }
            let q = CGRect(x: a, y: Double(i) * Self.lane + 1, width: b - a, height: Self.lane - 2)
            c.setFillColor(NSColor(srgbRed: 0.2, green: 0.62, blue: 0.58, alpha: 0.9).cgColor); c.addPath(CGPath(roundedRect: q, cornerWidth: 3, cornerHeight: 3, transform: nil)); c.fillPath()
            let from = max(q.minX, Self.left)
            write(p.name + (p.way == .forward ? "" : p.way == .backward ? " ←" : " ↔"), NSRect(x: from + 5, y: q.minY, width: max(0, q.maxX - from - 6), height: q.height), 10.5, .semibold)
        }
        for f in v.frames {
            let q = NSRect(x: column(f), y: h, width: Self.cell - 1, height: Self.heads - 1)
            c.setFillColor(white(now.contains(f) ? 0.34 : 0.1).cgColor); c.fill(q)
            write("\(f + 1)", q, f < 999 ? 10.5 : 9, now.contains(f) ? .bold : .medium, white(now.contains(f) ? 1 : 0.8), centred: true)
        }
        if case .move(_, let to?) = grab { c.setFillColor(NSColor.white.cgColor); c.fill(CGRect(x: column(to) - 1.5, y: 0, width: 3, height: bounds.height)) }
        c.restoreGState()
        if case .layer(_, let to?) = grab { c.setFillColor(NSColor.white.cgColor); c.fill(CGRect(x: 0, y: row(to) + (to < s.layer ? Self.line - 2 : -1), width: Self.left, height: 3)) }
        write(s.times.count == 1 ? "1 frame" : "\(s.times.count) frames, \((Double(s.times.reduce(0, +)) / 1000).formatted(.number.precision(.fractionLength(0...2)))) s", NSRect(x: 10, y: h, width: Self.left - 16, height: Self.heads), 11, .medium, white(0.68))
        // How much lies outside
        let all = Double(s.times.count) * Self.cell, room = wide - Self.left
        if all > room, room > 20 { let w = max(24, room * room / all); c.setFillColor(white(0.35).cgColor); c.fill(CGRect(x: Self.left + (room - w) * x / max(1, all + 30 - room), y: bounds.height - 3, width: w, height: 3)) }
        let tall = Double(s.layers.count) * Self.line, high = bounds.height - top
        if tall > high, high > 10 { let w = max(12, high * high / tall); c.setFillColor(white(0.35).cgColor); c.fill(CGRect(x: wide - 3, y: top + (high - w) * y / max(1, tall - high), width: 3, height: w)) }
    }

    // MARK: Mouse

    private enum Grab { case range(Int), move(Int, to: Int?), layer(Int, to: Int?) }
    private var grab: Grab? { didSet { needsDisplay = true } }
    private func frame(_ p: CGPoint) -> Int { min(max(Int(((p.x - Self.left + x) / Self.cell).rounded(.down)), 0), s.times.count - 1) }
    private func layer(_ p: CGPoint) -> Int? { let i = s.layers.count - 1 - Int(((p.y - top + y) / Self.line).rounded(.down)); return p.y >= top && s.layers.indices.contains(i) ? i : nil }
    private func isOn(_ p: CGPoint) -> Bool { p.x >= Self.left && p.x < column(s.times.count) }
    override func mouseDown(with e: NSEvent) {
        let p = at(e), isShift = e.modifierFlags.contains(.shift)
        window?.makeFirstResponder(desk.canvas())
        if p.x < Self.left {
            guard let l = layer(p) else { return }
            if p.x < 28 { return desk.toggle(eye: l) }
            if p.x < 50 { return desk.toggle(lock: l) }
            desk.go(layer: l, keeps: true)
            if e.clickCount == 2 { desk.sheet = .layer } else { grab = .layer(l, to: nil) }
            return
        }
        guard isOn(p) else { return }
        let f = frame(p)
        if p.y < top - Self.heads {
            guard let k = part(p) else { return }
            desk.go(frame: k.from); desk.chosenFrames = k.from...k.to
            if e.clickCount == 2 { desk.sheet = .part(k.id) }
            return
        }
        let isHead = p.y < top
        guard let l = isHead ? s.layer : layer(p) else { return }
        if isShift { let a = desk.frames.contains(f) && desk.chosenFrames != nil ? desk.frames.lowerBound : s.frame; desk.go(layer: l, keeps: true); desk.chosenFrames = min(a, f)...max(a, f); return }
        if isHead, e.clickCount == 2 { desk.sheet = .time; return }
        if isHead, desk.frames.contains(f), s.frame == f || desk.chosenFrames != nil { grab = .move(f, to: nil); return }
        desk.go(layer: l, frame: f)
        grab = .range(f)
    }
    private func part(_ p: CGPoint) -> Part? { lanes.first { p.x >= column($0.part.from) && p.x < column($0.part.to + 1) && p.y >= Double($0.lane) * Self.lane && p.y < Double($0.lane + 1) * Self.lane }?.part }
    override func mouseDragged(with e: NSEvent) {
        let p = at(e)
        switch grab {
        case .range(let a): let f = frame(p); if f != a || desk.chosenFrames != nil { desk.chosenFrames = min(a, f)...max(a, f) }
        case .move(let a, _): let t = min(max(Int(((p.x - Self.left + x) / Self.cell).rounded()), 0), s.times.count), r = desk.frames; grab = .move(a, to: t < r.lowerBound || t > r.upperBound + 1 ? t : nil)
        case .layer(let a, _): let l = min(max(s.layers.count - 1 - Int(((p.y - top + y) / Self.line).rounded(.down)), 0), s.layers.count - 1); grab = .layer(a, to: l == a ? nil : l)
        case nil: break
        }
    }
    override func mouseUp(with e: NSEvent) {
        let g = grab
        grab = nil
        switch g {
        case .move(let f, let to):
            guard let to else { return desk.go(frame: f) }
            let r = desk.frames, t = to > r.upperBound ? to - r.count : to
            if desk.change("Move Frames", { $0.moveFrames(r, to: t) }) { desk.chosenFrames = r.count > 1 ? t...t + r.count - 1 : nil }
        case .layer(let a, let to?): desk.change("Move Layer") { $0.moveLayer(a, to: to) }
        default: break
        }
    }
    override func menu(for e: NSEvent) -> NSMenu? {
        let p = at(e)
        if p.x < Self.left { if let l = layer(p) { desk.go(layer: l, keeps: true) }; return Command.menu([[.addLayer, .addTiles, .renameLayer], [.duplicateLayer, .mergeLayer, .hideLayer, .lockLayer], [.layerUp, .layerDown], [.toDots, .toTiles], [.removeLayer]]) }
        if p.y < top - Self.heads, let k = part(p) {
            return NovrinPixel.menu([("Change “\(k.name)”…", { [desk] in desk.sheet = .part(k.id) }), ("Take the Part Away", { [desk] in desk.change("Remove Part") { $0.remove(part: k.id) } })])
        }
        if isOn(p) { let f = frame(p); if !desk.frames.contains(f) { desk.go(layer: layer(p), frame: f) } }
        return Command.menu([[.copyFrame, .emptyFrame, .frameTime], [.reverse, .addPart], [.clear], [.removeFrame]])
    }
    override var spots: [Spot] {
        let s = s, v = seen, d = desk
        var o: [Spot] = []
        for l in v.layers {
            let k = s.layers[l], r = row(l)
            o.append(Spot(rect: NSRect(x: 4, y: r, width: 24, height: Self.line), label: (k.isVisible ? "Hide" : "Show") + " “\(k.name)”") { d.toggle(eye: l) })
            o.append(Spot(rect: NSRect(x: 28, y: r, width: 22, height: Self.line), label: (k.isLocked ? "Unlock" : "Lock") + " “\(k.name)”") { d.toggle(lock: l) })
            o.append(Spot(rect: NSRect(x: 50, y: r, width: Self.left - 52, height: Self.line), label: "Layer “\(k.name)”" + (k.strength < 100 ? ", \(k.strength) percent" : ""), isOn: l == s.layer) { d.go(layer: l, keeps: true) })
        }
        for f in v.frames { o.append(Spot(rect: NSRect(x: column(f), y: top - Self.heads, width: Self.cell, height: Self.heads), label: "Frame \(f + 1), \(s.times[f]) milliseconds", isOn: f == s.frame) { d.go(frame: f) }) }
        for (p, i) in lanes { o.append(Spot(rect: NSRect(x: column(p.from), y: Double(i) * Self.lane, width: column(p.to + 1) - column(p.from), height: Self.lane), label: "Part “\(p.name)”, frames \(p.from + 1) to \(p.to + 1)") { d.go(frame: p.from); d.chosenFrames = p.from...p.to }) }
        return o
    }
}
extension Desk {
    func toggle(eye l: Int) { change(sprite.layers[l].isVisible ? "Hide Layer" : "Show Layer") { $0.change(layer: l) { $0.isVisible.toggle() } } }
    func toggle(lock l: Int) { change(sprite.layers[l].isLocked ? "Unlock Layer" : "Lock Layer") { $0.change(layer: l) { $0.isLocked.toggle() } } }
}

/// The table with its buttons above it.
struct FramePanel: View {
    let desk: Desk, table: TableView, actions: Actions
    var body: some View {
        let s = desk.sprite, isTyping = desk.isWorking
        VStack(spacing: 5) {
            HStack(spacing: 3) {
                Sign(symbol: desk.playing == nil ? "play.fill" : "stop.fill", help: desk.playing == nil ? "Play on the canvas (↩)" : "Stop playing (↩)", isOn: desk.playing != nil, size: 12, width: 30, height: 26) { desk.togglePlaying() }.disabled(s.times.count < 2)
                Sign(symbol: "backward.frame.fill", help: "Frame before (,)", size: 11, width: 26, height: 26) { desk.step(-1) }.disabled(s.times.count < 2)
                Sign(symbol: "forward.frame.fill", help: "Next frame (.)", size: 11, width: 26, height: 26) { desk.step(1) }.disabled(s.times.count < 2)
                Rule()
                Sign(symbol: "plus.square.on.square", help: "New frame, a copy of this one (⌥⌘N)", size: 13, width: 30, height: 26) { actions.run(.copyFrame) }
                Sign(symbol: "plus.square", help: "New empty frame", size: 13, width: 30, height: 26) { actions.run(.emptyFrame) }
                Sign(symbol: "minus.square", help: "Take the chosen frames away", size: 13, width: 30, height: 26) { actions.run(.removeFrame) }.disabled(desk.frames.count >= s.times.count)
                Button { desk.sheet = .time } label: { HStack(spacing: 5) { Image(systemName: "timer").font(.system(size: 11)); Text("\(s.times[s.frame]) ms").font(.system(size: 12, weight: .medium)).monospacedDigit().fixedSize() }.padding(.horizontal, 8).frame(height: 24).background(.white.opacity(0.1), in: .rect(cornerRadius: 7)).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help("How long the chosen frames are seen").accessibilityLabel("Length of the frame, \(s.times[s.frame]) milliseconds")
                Sign(symbol: "bookmark.fill", help: "Give the chosen frames a name, such as “walk”", size: 12, width: 28, height: 26) { actions.run(.addPart) }
                Rule()
                Onions(desk: desk)
                Spacer(minLength: 6)
                Sign(symbol: "plus.rectangle.on.rectangle", help: "New layer (⇧⌘N)", size: 12, width: 30, height: 26) { actions.run(.addLayer) }
                Sign(symbol: "square.grid.2x2", help: "New tile layer", size: 12, width: 28, height: 26) { actions.run(.addTiles) }
                Sign(symbol: "trash", help: "Take the layer away", size: 12, width: 28, height: 26) { actions.run(.removeLayer) }.disabled(s.layers.count < 2)
                Bar(title: "Strength", value: Double(s.current.strength), range: 0...100, unit: " %", width: 150) { v in let l = desk.sprite.layer; desk.change("Strength", key: "strength \(desk.sprite.current.id)") { $0.change(layer: l) { $0.strength = Int(v) } } }
            }
            TableFrame(table: table, mark: [desk.editor.version, s.layer, s.frame, desk.chosenFrames?.lowerBound ?? -1, desk.chosenFrames?.upperBound ?? -1, desk.playing == nil ? 0 : 1])
        }
        .padding(7).modifier(Beside()).disabled(isTyping)
    }
}
private struct TableFrame: NSViewRepresentable {
    let table: TableView, mark: [Int]
    func makeNSView(context: Context) -> TableView { table }
    func updateNSView(_ v: TableView, context: Context) { v.update() }
}
private struct Onions: View {
    let desk: Desk
    var body: some View {
        let o = desk.drawer.content.onion
        HStack(spacing: 2) {
            Sign(symbol: "square.stack.3d.down.right.fill", help: "Onion skin: frames before and after shine through (⌥⌘O)", isOn: o.isOn, size: 13, width: 30, height: 26) { desk.setOnion { $0.isOn.toggle() } }
            Menu {
                Picker("Frames before", selection: Binding { o.before } set: { v in desk.setOnion { $0.before = v; $0.isOn = true } }) { ForEach(0...3, id: \.self) { Text("\($0) before").tag($0) } }.pickerStyle(.inline)
                Picker("Frames after", selection: Binding { o.after } set: { v in desk.setOnion { $0.after = v; $0.isOn = true } }) { ForEach(0...3, id: \.self) { Text("\($0) after").tag($0) } }.pickerStyle(.inline)
                Toggle("Tinted: before red, after blue", isOn: Binding { o.isTinted } set: { v in desk.setOnion { $0.isTinted = v } })
            } label: { Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).frame(width: 18, height: 26).contentShape(Rectangle()) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).help("How many frames shine through").accessibilityLabel("Onion skin settings")
        }
    }
}
extension Desk { func setOnion(_ f: (inout Onion) -> Void) { f(&drawer.content.onion); showOnion() } }
