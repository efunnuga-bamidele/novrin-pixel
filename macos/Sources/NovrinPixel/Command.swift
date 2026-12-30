import AppKit
import PixelCore

/// Everything the menus can do. The same commands stand in the menu bar and under the right mouse button.
enum Command: Int, CaseIterable {
    case new = 1, open, bring, start, save, saveAs, export
    case clear, nothing, around, drawn, makeBrush, forget
    case addLayer, addTiles, renameLayer, duplicateLayer, mergeLayer, hideLayer, lockLayer, layerUp, layerDown, toDots, toTiles, removeLayer
    case copyFrame, emptyFrame, removeFrame, frameTime, reverse, addPart, play, nextFrame, lastFrame, onion
    case size, cutChoice, cutDrawn, turnLeft, turnRight, turnOver, across, upsideDown
    case openPalette, savePalette, fewer
    case zoomIn, zoomOut, real, fit, dotGrid, tileGrid, repeated
    case larger, smaller, swap
    case pencil, rubber, pick, fill, gradient, shade, line, box, ellipse, area, lasso, like, move, hand

    private var look: (String, String, NSEvent.ModifierFlags) {
        switch self {
        case .new: ("New Sprite…", "n", .command)
        case .open: ("Open…", "o", .command)
        case .bring: ("Bring In a Picture…", "i", [.command, .shift])
        case .start: ("All Sprites", "o", [.command, .shift])
        case .save: ("Save", "s", .command)
        case .saveAs: ("Save as Another File…", "s", [.command, .shift])
        case .export: ("Export…", "e", [.command, .shift])
        case .clear: ("Clear", "", [])
        case .nothing: ("Choose Nothing", "d", .command)
        case .around: ("Turn the Choice Around", "i", [.command, .option])
        case .drawn: ("Choose What Is Drawn", "", [])
        case .makeBrush: ("Make a Brush of What Is Chosen", "b", .command)
        case .forget: ("Forget the Undo Steps", "", [])
        case .addLayer: ("New Layer", "n", [.command, .shift])
        case .addTiles: ("New Tile Layer…", "t", [.command, .shift])
        case .renameLayer: ("Name of the Layer…", "", [])
        case .duplicateLayer: ("Duplicate Layer", "j", .command)
        case .mergeLayer: ("Merge with the Layer Below", "e", .command)
        case .hideLayer: ("Hide Layer", "h", [.command, .shift])
        case .lockLayer: ("Lock Layer", "l", [.command, .shift])
        case .layerUp: ("Layer Up", "]", .command)
        case .layerDown: ("Layer Down", "[", .command)
        case .toDots: ("Tiles to Dots", "", [])
        case .toTiles: ("Cut into Tiles…", "", [])
        case .removeLayer: ("Take the Layer Away", "", [])
        case .copyFrame: ("New Frame", "n", [.command, .option])
        case .emptyFrame: ("New Empty Frame", "", [])
        case .removeFrame: ("Take the Frames Away", "", [])
        case .frameTime: ("Length of the Frames…", "t", .command)
        case .reverse: ("Turn the Order Around", "", [])
        case .addPart: ("Make a Part of the Frames…", "p", [.command, .shift])
        case .play: ("Play  (↩)", "", [])
        case .nextFrame: ("Next Frame  (.)", "", [])
        case .lastFrame: ("Frame Before  (,)", "", [])
        case .onion: ("Onion Skin", "o", [.command, .option])
        case .size: ("Size of the Canvas…", "k", .command)
        case .cutChoice: ("Cut to What Is Chosen", "", [])
        case .cutDrawn: ("Cut to What Is Drawn", "", [])
        case .turnLeft: ("Turn Left", "", [])
        case .turnRight: ("Turn Right", "", [])
        case .turnOver: ("Turn Upside Down", "", [])
        case .across: ("Mirror Left and Right", "", [])
        case .upsideDown: ("Mirror Top and Bottom", "", [])
        case .openPalette: ("Open a Palette File…", "", [])
        case .savePalette: ("Save as a Palette File…", "", [])
        case .fewer: ("Fewer Colours…", "", [])
        case .zoomIn: ("Zoom In", "+", .command)
        case .zoomOut: ("Zoom Out", "-", .command)
        case .real: ("Real Size", "0", .command)
        case .fit: ("Whole Canvas", "1", .command)
        case .dotGrid: ("Grid of Dots", "g", .command)
        case .tileGrid: ("Grid of Tiles", "g", [.command, .shift])
        case .repeated: ("Repeat on All Sides", "r", [.command, .shift])
        case .larger: ("Larger  ( ] )", "", [])
        case .smaller: ("Smaller  ( [ )", "", [])
        case .swap: ("Change the Two Colours Over  (X)", "", [])
        default: (tool.map { "\($0.title)  (\($0.key.uppercased()))" } ?? "", "", [])
        }
    }
    var tool: Tool? { rawValue >= Command.pencil.rawValue ? Tool(rawValue: "\(self)") : nil }

    @MainActor func item() -> NSMenuItem {
        let (title, key, flags) = look, i = NSMenuItem(title: title, action: #selector(AppDelegate.command(_:)), keyEquivalent: key)
        i.keyEquivalentModifierMask = flags
        i.tag = rawValue
        return i
    }
    @MainActor static func menu(_ groups: [[Command]], _ m: NSMenu = NSMenu()) -> NSMenu {
        for (n, g) in groups.enumerated() where !g.isEmpty { if n > 0, !m.items.isEmpty { m.addItem(.separator()) }; g.forEach { m.addItem($0.item()) } }
        return m
    }
    @MainActor private static func sub(_ title: String, _ groups: [[Command]]) -> NSMenuItem { let i = NSMenuItem(title: title, action: nil, keyEquivalent: ""); i.submenu = menu(groups, NSMenu(title: title)); return i }
    @MainActor static func menus() -> [NSMenuItem] {
        [sub("File", [[.new, .open, .start], [.save, .saveAs], [.bring, .export], [.openPalette, .savePalette]]),
         sub("Tools", [[.pencil, .rubber, .pick, .fill, .gradient, .shade], [.line, .box, .ellipse], [.area, .lasso, .like], [.move, .hand], [.larger, .smaller, .swap]]),
         sub("Sprite", [[.size, .cutChoice, .cutDrawn], [.turnLeft, .turnRight, .turnOver, .across, .upsideDown], [.fewer]]),
         sub("Layer", [[.addLayer, .addTiles, .duplicateLayer, .renameLayer], [.hideLayer, .lockLayer], [.layerUp, .layerDown], [.mergeLayer, .toDots, .toTiles], [.removeLayer]]),
         sub("Frame", [[.copyFrame, .emptyFrame], [.frameTime, .reverse, .addPart], [.play, .nextFrame, .lastFrame, .onion], [.removeFrame]]),
         sub("View", [[.zoomIn, .zoomOut, .real, .fit], [.dotGrid, .tileGrid, .repeated]])]
    }
    /// Lines that stand in Edit.
    static let edit: [[Command]] = [[.clear], [.nothing, .around, .drawn, .makeBrush], [.forget]]

    // MARK: What they do

    @MainActor func isOn(_ d: Desk) -> Bool {
        switch self {
        case .onion: d.drawer.content.onion.isOn
        case .dotGrid: d.drawer.content.showsDots
        case .tileGrid: d.drawer.content.showsTiles
        case .repeated: d.isRepeated
        default: tool.map { d.page == .work && d.tool == $0 } ?? false
        }
    }
    @MainActor func title(_ d: Desk) -> String? {
        switch self {
        case .hideLayer: d.sprite.current.isVisible ? "Hide Layer" : "Show Layer"
        case .lockLayer: d.sprite.current.isLocked ? "Unlock Layer" : "Lock Layer"
        case .play: d.playing == nil ? "Play  (↩)" : "Stop Playing  (↩)"
        case .addTiles: d.sprite.tiles == nil ? "New Tile Layer…" : "New Tile Layer"
        case .toTiles: d.sprite.tiles == nil ? "Cut into Tiles…" : "Cut into Tiles"
        default: nil
        }
    }
    @MainActor func isPossible(_ d: Desk, typing: Bool) -> Bool {
        if !d.isReady || d.isOpening || d.isWorking { return false }
        if self == .new || self == .open { return true }
        guard d.page == .work, d.pull == nil else { return false }
        if typing, self == .clear { return false }
        let s = d.sprite
        switch self {
        case .nothing, .around, .cutChoice: return s.choice != nil
        case .drawn, .makeBrush: return !s.current.isTiles
        case .mergeLayer, .layerDown: return s.layer > 0
        case .layerUp: return s.layer < s.layers.count - 1
        case .toDots: return s.current.isTiles
        case .toTiles: return !s.current.isTiles
        case .removeLayer: return s.layers.count > 1
        case .removeFrame: return d.frames.count < s.times.count
        case .reverse: return d.frames.count > 1
        case .play, .nextFrame, .lastFrame: return s.times.count > 1
        case .tileGrid: return s.tiles != nil
        case .forget: return d.editor.steps > 0
        default: return true
        }
    }
    @MainActor func run(_ d: Desk, _ w: PixelWindow) {
        if d.pull != nil { d.up() }
        let c = w.canvas, s = d.sprite, l = s.layer, r = d.frames
        if let tool { d.tool = tool; c.focus(); return }
        switch self {
        case .new: d.leaveMoving(); d.sheet = .new
        case .open: w.open()
        case .bring: w.bring()
        case .start: d.toStart()
        case .save: Task { _ = await d.save() }
        case .saveAs: Task { _ = await d.saveAs() }
        case .export: d.leaveMoving(); d.sheet = .export
        case .clear: d.clear()
        case .nothing: d.chooseNothing()
        case .around: d.change("Turn Around") { $0.turnChoice() }
        case .drawn: d.change("Choose Drawn") { $0.chooseDrawn() }
        case .makeBrush: d.makeBrush()
        case .forget: d.forgetUndo()
        case .addLayer: d.change("New Layer") { try $0.addLayer() }
        case .addTiles: if s.tiles == nil { d.sheet = .tiles(cuts: false) } else { d.change("New Tile Layer") { try $0.addLayer(isTiles: true) } }
        case .renameLayer: d.sheet = .layer
        case .duplicateLayer: d.change("Duplicate Layer") { try $0.duplicateLayer() }
        case .mergeLayer: d.merge()
        case .hideLayer: d.toggle(eye: l)
        case .lockLayer: d.toggle(lock: l)
        case .layerUp: d.change("Move Layer") { $0.moveLayer(l, to: l + 1) }
        case .layerDown: d.change("Move Layer") { $0.moveLayer(l, to: l - 1) }
        case .toDots: d.work("Tiles to Dots", "Working…") { q, _ in q.layerToDots() }
        case .toTiles: if s.tiles == nil { d.sheet = .tiles(cuts: true) } else { d.cut(s.tiles!.width, s.tiles!.height, turns: true) }
        case .removeLayer: d.change("Remove Layer") { try $0.removeLayer() }
        case .copyFrame: if d.change("New Frame", { if r.count > 1 { try $0.duplicateFrames(r) } else { try $0.addFrame() } }) { d.chosenFrames = r.count > 1 ? d.sprite.frame...d.sprite.frame + r.count - 1 : nil }
        case .emptyFrame: if d.change("New Frame", { try $0.addFrame(isEmpty: true) }) { d.chosenFrames = nil }
        case .removeFrame: if d.change("Remove Frames", { try $0.removeFrames(r) }) { d.chosenFrames = nil }
        case .frameTime: d.sheet = .time
        case .reverse: d.change("Reverse Frames") { $0.reverseFrames(r) }
        case .addPart: d.sheet = .part(nil)
        case .play: d.togglePlaying()
        case .nextFrame: d.step(1)
        case .lastFrame: d.step(-1)
        case .onion: d.setOnion { $0.isOn.toggle() }
        case .size: d.leaveMoving(); d.sheet = .size
        case .cutChoice: d.leaveMoving(); if let b = d.sprite.choice?.used { d.work("Cut the Canvas", "Cutting…") { try $0.cut(to: b, $1) } }
        case .cutDrawn: d.work("Cut the Canvas", "Cutting…") { q, stop in let b = q.drawn; guard !b.isEmpty else { throw Trouble("Nothing is drawn yet.") }; try q.cut(to: b, stop) }
        case .turnLeft: d.work("Turn Left", "Turning…") { try $0.turn(.left, $1) }
        case .turnRight: d.work("Turn Right", "Turning…") { try $0.turn(.right, $1) }
        case .turnOver: d.work("Turn Over", "Turning…") { try $0.turn(.over, $1) }
        case .across: d.work("Mirror", "Mirroring…") { try $0.turn(.across, $1) }
        case .upsideDown: d.work("Mirror", "Mirroring…") { try $0.turn(.down, $1) }
        case .openPalette: w.openPalette()
        case .savePalette: d.sheet = .paletteFile
        case .fewer: d.sheet = .fewer
        case .zoomIn: c.zoom(1)
        case .zoomOut: c.zoom(-1)
        case .real: c.real()
        case .fit: c.fit()
        case .dotGrid: d.drawer.content.showsDots.toggle(); c.refresh()
        case .tileGrid: d.drawer.content.showsTiles.toggle(); c.refresh()
        case .repeated: d.isRepeated.toggle(); c.refresh()
        case .larger: d.size(by: 1)
        case .smaller: d.size(by: -1)
        case .swap: d.swapColours()
        default: break
        }
    }
}
extension Desk {
    func merge() {
        let s = sprite
        if s.layer > 0, !s.layers[s.layer].isVisible || !s.layers[s.layer - 1].isVisible { return say("Both layers must be visible to become one.") }
        if s.layer > 0, let l = [s.layers[s.layer], s.layers[s.layer - 1]].first(where: \.isLocked) { return say("“\(l.name)” is locked.") }
        let r = Count()
        work("Merge", "Merging…", done: { [self] ok in if ok { let t = Self.words(r.added, r.changed); if !t.isEmpty { say(t, long: true) } } }) { let m = try $0.mergeDown($1); r.set(m.added, m.changed) }
    }
    func cut(_ w: Int, _ h: Int, turns: Bool) { work("Cut into Tiles", "Cutting…", done: { [self] in if $0 { say("\(sprite.tiles?.tiles.count ?? 0) different tiles.") } }) { s, _ in try s.cutLayer(w, h, turns: turns) } }
}
/// What some work has to tell beside its result.
final class Count: @unchecked Sendable {
    private let turn = NSLock()
    private var a = 0, b = 0
    var added: Int { turn.withLock { a } }
    var changed: Int { turn.withLock { b } }
    func set(_ x: Int, _ y: Int) { turn.withLock { a = x; b = y } }
}
