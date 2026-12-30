#if DEBUG
import AppKit
import NovrinKit
import PixelCore

/// An invented sprite for pictures, trials and tests, in a folder of its own.
@MainActor enum Demo {
    /// A small moss spirit walks through the evening with a lantern.
    nonisolated static func walker() -> Sprite {
        let W = 96, H = 64
        let hex: [UInt32] = [0x14162B, 0x232650, 0x3B3A78, 0x64509A, 0x9C6AAE, 0xD98CA8, 0xF6B99A, 0xFFE3A8,
                             0x16302F, 0x23524A, 0x3A7D5C, 0x74B06A, 0xC4DC86, 0x5A3B34, 0xA9693F, 0xFFF8DC]
        var s = Sprite(W, H, Colours("Evening walk", hex.map { Colour(hex: $0) }))
        let bayer = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
        func put(_ f: (Int, Int) -> UInt16) {
            s.clearCel()
            let c = (0..<W * H).map { f($0 % W, $0 / W) }, p = Piece(W, H, c)
            s = s.laying(p, Piece.Form(at: Dot(0, 0), p), chooses: false).sprite
        }
        s.change(layer: 0) { $0.name = "Sky" }
        put { x, y in
            let t = Double(y) / 46 * 6.2 + 1, d = (Double(bayer[(y % 4) * 4 + x % 4]) + 0.5) / 16
            let mx = x - 70, my = y - 17
            if mx * mx + my * my <= 76 { return (mx + 3) * (mx + 3) + (my + 2) * (my + 2) <= 40 ? 16 : 8 }
            if y < 26, (x * 37 + y * 91) % 211 == 7 { return 16 }
            return UInt16(min(8, Int(t + d)))
        }
        try? s.addLayer("Hills")
        put { x, y in
            let a = 37 + 5 * sin(Double(x) / 13) + 3 * sin(Double(x) / 5 + 1), b = 45 + 3 * sin(Double(x) / 9 + 2)
            return Double(y) > b ? 3 : Double(y) > a ? (Double(y) < a + 1.2 ? 5 : 4) : 0
        }
        try? s.addLayer("Ground")
        put { x, y in
            guard y >= 48 else { return 0 }
            let k = x % 8, top = [1, 0, 1, 2, 1, 0, 1, 1][k], u = y - 48
            if u < 8 { return u < top ? 0 : u == top ? 13 : u < top + 2 ? 12 : u < top + 4 ? ((k + u) % 2 == 0 ? 12 : 11) : u == 7 ? ((k % 3 == 0) ? 10 : 9) : 10 }
            return (x / 8 + y / 8) % 3 == 0 && (k == 2 || k == 3) && (u % 8 == 3 || u % 8 == 4) ? 15 : (k * 3 + u * 5) % 11 == 0 ? 15 : 14
        }
        try? s.cutLayer(8, 8, turns: true)
        try? s.addLayer("Spirit")
        try? s.addLayer("Lantern")
        // Eight steps, then four frames in which it looks around
        for f in 0..<12 {
            if f > 0 { try? s.addFrame() }
            let isWalk = f < 8, a = Double(f) / 8 * 2 * .pi, bob = isWalk ? Int((1.2 * abs(sin(a))).rounded()) : f == 10 ? 1 : 0
            let cx = 38, cy = 35 - bob, foot = 48
            let swing = isWalk ? Int((4 * sin(a)).rounded()) : 0
            s.go(layer: 3)
            put { x, y in
                let dx = x - cx, dy = y - cy
                // Leaves on the head
                if dy <= -10, dy >= -16 { let u = dy + 16, l = isWalk ? Int((sin(a) * 1.4).rounded()) : 0; if abs(dx - l * (6 - u) / 4) <= (u < 2 ? 0 : 1) { return u % 2 == 0 ? 13 : 12 }; if u < 3, dx - l == 2 || dx - l == 3 { return 13 }; if u > 0, u < 3, dx - l == -2 { return 12 } }
                let r = Double(dx * dx) / 121 + Double(dy * dy) / 110
                if r <= 0.97 {
                    if r > 0.8 { return 9 }
                    // The face looks where it goes
                    let look = isWalk ? 3 : f == 9 ? -1 : 3
                    if dy >= -2, dy <= 1, !(f == 11), abs(dx - look + 3) <= 0 || abs(dx - look - 4) <= 0 { return dy == -2 ? 16 : 1 }
                    if f == 11, dy == 0, abs(dx - look + 3) <= 1 || abs(dx - look - 4) <= 1 { return 1 }
                    if dy == 3, abs(dx - look) <= 1 { return 1 }
                    if dy == 2, abs(dx - look) == 5 { return 6 }
                    let light = Double(dx + 4) * 0.5 + Double(dy + 5)
                    return light < -4 ? 13 : light < 2 ? 12 : light < 7 || (x + y) % 2 == 0 && light < 9 ? 11 : 10
                }
                for (side, sw) in [(-4, swing), (4, -swing)] { let up = isWalk && sw > 1 ? 1 : 0; if y >= cy + 9, y < foot - up, abs(x - cx - side / 2 - sw * (y - cy - 8) / 6) <= 1 { return y >= foot - up - 1 ? 9 : 10 } }
                return 0
            }
            s.go(layer: 4)
            let lx = cx + 17, ly = cy + 3 + (isWalk ? Int((1.3 * cos(a)).rounded()) : 0)
            put { x, y in
                if y == cy - 5, x > cx + 8, x <= lx { return 14 }
                if x == lx, y > cy - 5, y < ly - 3 { return 1 }
                let dx = x - lx, dy = y - ly
                if abs(dx) <= 3, abs(dy) <= 4 {
                    if abs(dy) == 4 { return abs(dx) <= 2 ? 1 : 0 }
                    if abs(dx) == 3 { return 1 }
                    return abs(dx) + abs(dy) <= (f % 3 == 0 ? 1 : 2) ? 16 : 8
                }
                // Light around it in dots
                let r = dx * dx + dy * dy
                return r < 100 && r > 30 && (x + y) % 2 == 0 && (r < 64 || (x - y) % 4 == 0) ? 8 : 0
            }
            s.setTime(isWalk ? 90 : f == 11 ? 140 : 420, f...f)
        }
        s.change(layer: 4) { $0.strength = 90 }
        try? s.addPart("walk", 0...7); try? s.addPart("look around", 8...11, .both)
        s.go(layer: 3, frame: 2)
        return s
    }

    static func runIfAsked(_ app: AppDelegate) -> Bool {
        let e = ProcessInfo.processInfo.environment
        if let f = e["NOVRIN_SELFTEST"] { SelfTest.run(app, URL(fileURLWithPath: f, isDirectory: true)); return true }
        guard e["NOVRIN_DEMO"] != nil || e["NOVRIN_DATA"] != nil || e["NOVRIN_SNAPSHOT"] != nil else { return false }
        let folder = e["NOVRIN_DATA"].map { URL(fileURLWithPath: $0, isDirectory: true) } ?? FileManager.default.temporaryDirectory.appendingPathComponent("novrin-pixel-demo-\(getpid())")
        let w = app.start(AppFolder(url: folder), shows: e["NOVRIN_SNAPSHOT"] == nil)
        if e["NOVRIN_DEMO"] == nil, e["NOVRIN_SNAPSHOT"] == nil { return true }
        Task {
            while !w.desk.isReady { try? await Task.sleep(for: .milliseconds(20)) }
            if let path = e["NOVRIN_SNAPSHOT"] {
                await snapshot(app, w, path, e)
                if e["NOVRIN_DATA"] == nil { try? FileManager.default.removeItem(at: folder) }
                exit(0)
            }
            await w.desk.new(walker())
        }
        return true
    }
    static func rest(_ d: Desk) async { repeat { try? await Task.sleep(for: .milliseconds(30)) } while d.isWorking || d.isOpening || d.isSaving; try? await Task.sleep(for: .milliseconds(100)) }
    /// `NOVRIN_SCENE` names what is shown; `NOVRIN_SIZE`: `1400x900` or `smallest`; `NOVRIN_LOOK`: `light` or `dark`.
    /// Several scenes, divided by commas, are written as `<path>-<scene>.png`.
    private static func snapshot(_ app: AppDelegate, _ w: PixelWindow, _ path: String, _ e: [String: String]) async {
        let win = w.window, d = w.desk, c = w.canvas, scenes = (e["NOVRIN_SCENE"] ?? "full").split(separator: ",").map(String.init)
        NSApp.appearance = NSAppearance(named: e["NOVRIN_LOOK"] == "dark" ? .darkAqua : .aqua)
        app.followLook()
        win.setFrameAutosaveName("")
        let size = e["NOVRIN_SIZE"] == "smallest" ? [win.contentMinSize.width, win.contentMinSize.height] : (e["NOVRIN_SIZE"] ?? "1440x900").split(separator: "x").compactMap { Double($0) }
        win.setContentSize(NSSize(width: size[0], height: size[1]))
        win.alphaValue = 0; win.ignoresMouseEvents = true; c.isShown = false
        win.orderFrontRegardless()
        d.drawer.content.previewPlays = false
        try? await Task.sleep(for: .seconds(0.3))
        for (n, s) in scenes.enumerated() {
            if s == "start" { d.toStart(); try? await Task.sleep(for: .seconds(0.8)) }
            else if s == "start0" { }
            else if n > 0 || d.page != .work { if d.page == .work { d.toStart(); await rest(d) }; await d.new(walker()) }
            d.sheet = nil
            await rest(d)
            await set(s, w)
            try? await Task.sleep(for: .seconds(n == 0 ? 1.5 : 0.8))
            c.overlay.needsDisplay = true
            write(win.attachedSheet ?? win, to: scenes.count == 1 ? path : path + "-" + s + ".png")
            if d.page == .work { d.tool = .pencil; d.drawer.content.onion.isOn = false; d.isRepeated = false; d.mirrors = Mirrors(); d.placesTiles = true; d.row = nil; d.chooseNothing(); d.go(layer: 3, frame: 2); await rest(d); c.fit() }
        }
    }
    private static func set(_ s: String, _ w: PixelWindow) async {
        let d = w.desk, c = w.canvas
        switch s {
        case "near": var k = c.camera; k.zoom(to: 24, k.x + 45 * k.scale, k.y + 34 * k.scale); c.look(k)
        case "onion": d.setOnion { $0.isOn = true; $0.before = 2; $0.after = 1 }; d.go(layer: 3, frame: 4); d.toggle(eye: 0); d.toggle(eye: 1)
        case "choice": d.tool = .lasso; d.change("x") { $0.choose((0..<96 * 64).map { let x = $0 % 96 - 38, y = $0 / 96 - 34; return x * x + y * y < 200 ? 1 : 0 }, .new) }
        case "move": d.tool = .move; await rest(d); if var f = d.form { f.move(20, -6); f.angle = 30; d.pull(f) }
        case "tiles": d.go(layer: 2); await rest(d); d.take(tile: 2); d.placesTiles = false
        case "repeat": d.isRepeated = true; d.drawer.content.previewRepeats = true; c.fit()
        case "mirror": d.mirrors.x2 = 95; d.mirrors.y2 = 63
        case "gradient": d.tool = .gradient; d.row = 0...7
        case "shade": d.tool = .shade
        case "fill": d.tool = .fill
        case "like": d.tool = .like
        case "new": d.sheet = .new
        case "size": d.sheet = .size
        case "export", "sheet", "icon": d.sheet = .export
        case "time": d.sheet = .time
        case "part": d.sheet = .part(nil)
        case "steps": d.first = 1; d.second = 8; d.sheet = .steps
        case "palette": d.sheet = .palette(Colours.ready[1])
        case "fewer": d.sheet = .fewer
        case "tileset": d.sheet = .tiles(cuts: true)
        case "bring":
            let s = walker()
            if let png = try? Export.sheet(s, Export.Sheets()), let l = try? await apart({ try ReaderHost().look(png) }) { d.sheet = .bring(Incoming(name: "walker", data: png, look: l.look, view: l.view)) }
        case "problem": d.keeper.pretend("The disk is full.")
        case "busy": d.say("“Ground” is locked.", long: true)
        default: break
        }
        await rest(d)
    }
    static func write(_ window: NSWindow, to path: String) {
        guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
#endif
