#if DEBUG
import AppKit
import NovrinKit
import PixelCore

/// `NOVRIN_SELFTEST=<empty folder>` drives the app with invented sprites through its own mouse, keys, menus and buttons.
/// Nothing is shown and the user's files are not touched. Exit code 0 when everything was right. `NOVRIN_PART` 1 to 6 runs one part.
/// With `NOVRIN_MEASURE` it measures the speed instead.
@MainActor enum SelfTest {
    private static var bad = 0, checks = 0
    /// macOS slows down the clocks of apps that nobody sees.
    private static let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Self-test")

    static func run(_ app: AppDelegate, _ folder: URL) {
        _ = awake
        let e = ProcessInfo.processInfo.environment
        if e["NOVRIN_CRASH"] != nil { Task { await crash(app, folder) }; return }
        Task { try? await Task.sleep(for: .seconds(170)); say("done in time", false); exit(1) }
        Task {
            if e["NOVRIN_MEASURE"] != nil { await measure(app, folder) } else { await all(app, folder) }
            print(bad == 0 ? "ok   all \(checks) checks" : "BAD  \(bad) of \(checks) wrong")
            exit(bad == 0 ? 0 : 1)
        }
    }
    private static func say(_ what: String, _ ok: Bool) { checks += 1; if !ok { bad += 1 }; print(ok ? "ok  " : "BAD ", what); fflush(stdout) }
    private static func expect(_ what: String, within seconds: Double = 8, _ check: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !check(), Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
        say(what, check())
    }
    private static func rest(_ s: Double = 0.04) async { try? await Task.sleep(for: .seconds(s)) }

    /// A second copy of the app: draws, and dies without any warning.
    private static func crash(_ app: AppDelegate, _ folder: URL) async {
        let w = await open(app, folder), h = Hands(w: w)
        await w.desk.new(Sprite(32, 32, Colours.ready[0]))
        await h.done()
        w.desk.first = 7
        await h.pull([Dot(2, 2), Dot(20, 2)])
        await h.key(45, "n", [.command, .option])
        await h.pull([Dot(2, 9), Dot(20, 9)])
        await rest(3.5)
        kill(getpid(), SIGKILL)
    }

    // MARK: Hands

    @MainActor private struct Hands {
        let w: PixelWindow
        var c: CanvasView { w.canvas }
        var d: Desk { w.desk }
        /// Where the middle of a dot is on the screen now.
        func spot(_ p: Dot) -> NSPoint { w.window.convertPoint(toScreen: c.convert(c.place(Double(p.x) + 0.5, Double(p.y) + 0.5), to: nil)) }
        static func make(_ k: CGEventType, _ s: NSPoint, _ flags: CGEventFlags, _ clicks: Int = 1) -> NSEvent {
            let high = NSScreen.screens.first?.frame.maxY ?? 0
            let e = CGEvent(mouseEventSource: nil, mouseType: k, mouseCursorPosition: CGPoint(x: s.x, y: high - s.y), mouseButton: [.rightMouseDown, .rightMouseUp, .rightMouseDragged].contains(k) ? .right : .left)!
            e.setIntegerValueField(.mouseEventClickState, value: Int64(clicks)); e.flags = flags
            return NSEvent(cgEvent: e)!
        }
        /// Never through the system: straight to the view.
        func event(_ k: CGEventType, _ s: NSPoint, _ flags: CGEventFlags = []) {
            let n = Self.make(k, s, flags)
            switch k { case .mouseMoved: c.mouseMoved(with: n); case .leftMouseDown: c.mouseDown(with: n); case .leftMouseUp: c.mouseUp(with: n); case .rightMouseDown: c.rightMouseDown(with: n); case .rightMouseDragged: c.rightMouseDragged(with: n); case .rightMouseUp: c.rightMouseUp(with: n); default: c.mouseDragged(with: n) }
        }
        func pull(_ p: [Dot], right: Bool = false, _ f: CGEventFlags = [], up: Bool = true) async { await pull(at: p.map(spot), right: right, f, up: up) }
        func pull(at l: [NSPoint], right: Bool = false, _ f: CGEventFlags = [], up: Bool = true) async {
            event(right ? .rightMouseDown : .leftMouseDown, l[0], f)
            for (a, b) in zip(l, l.dropFirst()) { for i in 1...6 { event(right ? .rightMouseDragged : .leftMouseDragged, NSPoint(x: a.x + (b.x - a.x) * Double(i) / 6, y: a.y + (b.y - a.y) * Double(i) / 6), f) }; await rest(0.003) }
            if up { event(right ? .rightMouseUp : .leftMouseUp, l.last!, f) }
            await done()
        }
        func click(_ p: Dot, right: Bool = false, _ f: CGEventFlags = []) async { await pull([p], right: right, f) }
        func done() async { for _ in 0..<2 { repeat { await rest(0.01) } while d.isWorking || d.isOpening || d.isSaving || d.aside != nil } }
        func key(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags = [], up: Bool = true) async {
            if flags.contains(.command) {
                let k = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
                k.flags = [.maskCommand, flags.contains(.shift) ? .maskShift : [], flags.contains(.option) ? .maskAlternate : []]
                let e = NSEvent(cgEvent: k)!
                if !w.window.performKeyEquivalent(with: e) { _ = NSApp.mainMenu?.performKeyEquivalent(with: e) }
                return await done()
            }
            func e(_ t: NSEvent.EventType) -> NSEvent { NSEvent.keyEvent(with: t, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)! }
            w.window.firstResponder?.keyDown(with: e(.keyDown))
            if up { w.window.firstResponder?.keyUp(with: e(.keyUp)) }
            await done()
        }
        func tool(_ t: Tool) async { await key(200, t.key) }
        func undo() async { await key(6, "z", .command) }
        func redo() async { await key(6, "z", [.command, .shift]) }
        /// A line of the menu bar, only when it can be chosen.
        func menu(_ title: String, _ app: AppDelegate) async {
            func find(_ m: NSMenu) -> NSMenuItem? { for i in m.items { if let s = i.submenu, let x = find(s) { return x }; if i.action == #selector(AppDelegate.command(_:)), app.validateMenuItem(i), i.title == title { return i } }; return nil }
            guard let i = NSApp.mainMenu.flatMap(find) else { return say("the menu has “\(title)” now", false) }
            app.command(i)
            await rest(0.08); await done()
        }
        func has(_ label: String) -> Bool { SelfTest.find(label, in: w.window.attachedSheet ?? w.window) != nil }
        func push(_ label: String, starts: Bool = false) async {
            var b: NSObject?
            let end = Date().addingTimeInterval(2.5)
            repeat { b = SelfTest.find(label, in: w.window.attachedSheet ?? w.window, starts); if b == nil { await rest() } } while b == nil && Date() < end
            guard let b else {
                print("     ", SelfTest.everything(w.window.attachedSheet ?? w.window).compactMap { $0.ask("accessibilityLabel") as? String }.filter { !$0.isEmpty }.suffix(60))
                return say("there is a button “\(label)”", false)
            }
            _ = b.perform(NSSelectorFromString("accessibilityPerformPress"))
            await rest(0.12); await done()
        }
        /// Writes into the field with this name of the sheet.
        func write(_ label: String, _ text: String) async {
            await rest(0.1)
            func fields(_ v: NSView) -> [NSTextField] { (v as? NSTextField).map { [$0] } ?? v.subviews.flatMap(fields) }
            // The name is known to VoiceOver only, the place to both
            let win = w.window.attachedSheet ?? w.window
            guard let r = SelfTest.everything(win).first(where: { ($0.ask("accessibilityRole") as? String) == "AXTextField" && (($0.ask("accessibilityLabel") as? String) ?? "").hasPrefix(label) })?.ask("accessibilityFrame") as? NSValue,
                  let f = win.contentView.map(fields)?.first(where: { win.convertToScreen($0.convert($0.bounds, to: nil)).insetBy(dx: -4, dy: -4).contains(NSPoint(x: r.rectValue.midX, y: r.rectValue.midY)) }) else {
                print("     ", SelfTest.everything(win).filter { ($0.ask("accessibilityRole") as? String) == "AXTextField" }.map { "\($0.ask("accessibilityLabel") ?? "-") \($0.ask("accessibilityFrame") ?? "-")" }, win.contentView.map(fields)?.map { "\(win.convertToScreen($0.convert($0.bounds, to: nil)))" } ?? [])
                return say("there is a field “\(label)”", false)
            }
            win.makeFirstResponder(f)
            await rest()
            (win.firstResponder as? NSTextView).map { $0.selectAll(nil); $0.insertText(text, replacementRange: $0.selectedRange()) }
            await rest(0.08)
        }
        func sheet(_ on: Bool) async -> Bool { let end = Date().addingTimeInterval(4); while (w.window.attachedSheet != nil) != on, Date() < end { await rest(0.02) }; await rest(0.1); return (w.window.attachedSheet != nil) == on }
        /// The number of a dot on the layer in the hand.
        func at(_ x: Int, _ y: Int) -> Int { d.sprite.cel.map { Int($0[x, y]) } ?? 0 }
        func count(_ n: Int) -> Int { d.sprite.cel?.flat().reduce(0) { $0 + (Int($1) == n ? 1 : 0) } ?? 0 }
    }
    /// Everything that VoiceOver finds in the window. Its buttons are pressed like VoiceOver does it.
    private static func elements(_ root: Any, _ depth: Int = 0) -> [NSObject] {
        guard depth < 60, let o = root as? NSObject else { return [] }
        return [o] + ((o.ask("accessibilityChildren") as? [Any]) ?? []).flatMap { elements($0, depth + 1) }
    }
    private static func everything(_ w: NSWindow) -> [NSObject] { let all = (w.contentView?.subviews ?? []).flatMap { elements($0) }; return all.count > 5 && !w.isSheet ? all : w.contentView.map { elements($0) } ?? [] }
    private static func find(_ label: String, in w: NSWindow, _ starts: Bool = false) -> NSObject? { everything(w).first { guard let l = $0.ask("accessibilityLabel") as? String else { return false }; return starts ? l.hasPrefix(label) : l == label } }

    private static func open(_ app: AppDelegate, _ folder: URL) async -> PixelWindow {
        // SwiftUI makes its list of buttons only when something like VoiceOver asks
        _ = NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true as NSNumber, with: "AXEnhancedUserInterface")
        let w = app.start(AppFolder(url: folder), shows: false)
        await prepare(w)
        return w
    }
    private static func prepare(_ w: PixelWindow) async {
        w.window.setFrameAutosaveName("")
        w.window.setContentSize(NSSize(width: 1300, height: 860))
        w.window.alphaValue = 0
        // The real mouse passes over it while somebody works on this Mac
        w.window.ignoresMouseEvents = true
        w.canvas.isShown = false
        w.canvas.pasteboard = NSPasteboard(name: .init("novrin-pixel-test-\(getpid())"))
        w.window.orderFrontRegardless()
        w.window.makeKey()
        while !w.desk.isReady { await rest() }
        await rest(0.2)
    }
    private static func same(_ a: Sprite, _ b: Sprite) -> Bool {
        a.width == b.width && a.height == b.height && a.colours == b.colours && a.layers == b.layers && a.times == b.times && a.parts == b.parts && a.tiles?.tiles.map(\.cells) == b.tiles?.tiles.map(\.cells)
            && zip(a.cels, b.cels).allSatisfy { zip($0, $1).allSatisfy { ($0?.flat() ?? []) == ($1?.flat() ?? []) } }
    }

    // MARK: Everything

    private static func all(_ app: AppDelegate, _ folder: URL) async {
        let part = ProcessInfo.processInfo.environment["NOVRIN_PART"].flatMap(Int.init)
        func runs(_ n: Int) -> Bool { part == nil || part == n }
        // The crash runs beside the other checks
        let dead = folder.appendingPathComponent("crash")
        var child: Process?
        if runs(4) {
            let p = Process()
            p.executableURL = Bundle.main.executableURL
            p.environment = ProcessInfo.processInfo.environment.merging(["NOVRIN_SELFTEST": dead.path, "NOVRIN_CRASH": "1"]) { $1 }
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            try? p.run()
            child = p
        }
        let place = folder.appendingPathComponent("data"), w = await open(app, place), d = w.desk, h = Hands(w: w), c = w.canvas
        var answers: [NSApplication.ModalResponse] = [], asked: [String] = [], files: [URL] = []
        d.ask = { a in asked.append(a.messageText); return answers.isEmpty ? .alertFirstButtonReturn : answers.removeFirst() }
        w.askPlace = { _ in files.isEmpty ? nil : files.removeFirst() }
        w.askFile = { _ in files.isEmpty ? [] : [files.removeFirst()] }
        d.keeper.pause = 0.4
        let yes = NSApplication.ModalResponse.alertFirstButtonReturn, second = NSApplication.ModalResponse.alertSecondButtonReturn, third = NSApplication.ModalResponse.alertThirdButtonReturn
        func fresh(_ x: Int = 32, _ y: Int = 32) async { await d.new(Sprite(x, y, Colours.ready[0])); d.tool = .pencil; var k = d.drawer.content; k.form = .square; k.size = 1; k.rubber = 1; k.isClean = true; k.isFilled = false; k.isJoined = true; k.looksAtAll = false; d.drawer.content = k; d.first = 3; d.second = 5; await h.done(); await rest(0.1); c.focus() }

        if runs(1) { await drawing() }
        if runs(2) { await frames() }
        if runs(3) { await writing() }
        if runs(4) { await safety() }
        if runs(5) { await narrow() }
        if runs(6) { await together() }
        say("nothing is asked for that was not wanted", answers.isEmpty && files.isEmpty)
        c.pasteboard.releaseGlobally()

        func drawing() async {
            say("the first page is there", d.page == .start && h.has("New"))
            await h.push("New"); say("a sheet opens", await h.sheet(true))
            await h.push("16 by 16 dots"); await h.push("Start Drawing"); _ = await h.sheet(false)
            say("a new sprite", d.page == .work && d.sprite.width == 16 && d.sprite.height == 16)
            await fresh()
            await h.pull([Dot(2, 2), Dot(12, 2), Dot(12, 9)])
            say("the pencil draws a clean corner", h.at(2, 2) == 3 && h.at(12, 9) == 3 && h.count(3) == 17)
            await h.pull([Dot(2, 20), Dot(9, 20)], right: true); say("the right button draws with the second colour", h.count(5) == 8)
            await h.undo(); say("undo", h.count(5) == 0 && h.count(3) == 17); await h.redo(); say("redo", h.count(5) == 8)
            await h.click(Dot(20, 20)); await h.pull([Dot(28, 24)], .maskShift); say("⇧ draws a line from the last dot", h.at(24, 22) == 3 && h.at(28, 24) == 3)
            await h.key(200, "x"); say("X changes the colours over", d.first == 5 && d.second == 3); await h.key(200, "x")
            await h.key(200, "8"); say("a digit takes a colour", d.first == 8); await h.key(200, "3")
            await h.tool(.rubber); await h.key(200, "]"); await h.key(200, "]"); await h.click(Dot(5, 2)); say("the rubber, three dots wide", d.drawer.content.rubber == 3 && h.at(4, 2) == 0 && h.at(6, 2) == 0 && h.at(7, 2) == 3 && h.at(3, 2) == 3)
            await fresh(); await h.tool(.box); await h.pull([Dot(4, 4), Dot(20, 14)]); say("a box", h.count(3) == 2 * 17 + 2 * 9)
            await h.tool(.fill); await h.key(200, "9"); await h.click(Dot(10, 10)); say("fill", h.count(9) == 15 * 9)
            await h.push("Joined only"); await h.key(200, "7"); await h.click(Dot(4, 4)); say("fill everywhere", h.count(3) == 0 && h.count(7) == 52); await h.push("Joined only")
            await h.tool(.ellipse); await h.push("Filled"); await h.key(200, "2"); await h.pull([Dot(22, 20), Dot(30, 28)], .maskShift); say("a filled circle", h.at(26, 24) == 2 && h.at(22, 20) == 0 && h.at(22, 24) == 2 && h.at(30, 24) == 2); await h.push("Filled")
            await h.tool(.line); await h.key(200, "4"); await h.pull([Dot(0, 31), Dot(15, 31)]); say("a line", h.count(4) == 16)
            await h.tool(.pick); await h.click(Dot(10, 10)); await h.click(Dot(0, 31), right: true); say("the eyedropper", d.first == 9 && d.second == 4)
            // Shading and gradients along a row
            await fresh(); await h.key(200, "2"); await h.tool(.box); await h.push("Filled"); await h.pull([Dot(0, 0), Dot(7, 7)]); await h.push("Filled")
            d.row = 0...4; await h.tool(.shade); await h.click(Dot(3, 3)); say("shading goes one colour on", h.at(3, 3) == 3 && h.at(4, 3) == 2)
            await h.push("Shade: Back"); await h.click(Dot(5, 5)); say("and back", h.at(5, 5) == 1); await h.push("Shade: Forward")
            await h.tool(.gradient); await h.push("Along the row"); await h.pull([Dot(0, 0), Dot(31, 0)]); say("a gradient with ordered dots", Set((0..<32).map { h.at($0, 12) }) == [1, 2, 3, 4, 5] && h.at(0, 31) == 1 && h.at(31, 0) == 5); await h.push("Along the row")
            // Mirrors
            await fresh(); await h.push("Mirror left and right while drawing"); await h.push("Mirror top and bottom while drawing"); await h.click(Dot(3, 5)); say("mirrors", h.count(3) == 4 && h.at(28, 26) == 3)
            await h.push("Mirror left and right while drawing"); await h.push("Mirror top and bottom while drawing"); await h.click(Dot(3, 9)); say("mirrors off", h.count(3) == 5)
            // Choosing and moving
            await fresh(); await h.pull([Dot(2, 2), Dot(5, 2)]); await h.pull([Dot(2, 3), Dot(2, 6)])
            let before = d.sprite.cel!.flat()
            await h.tool(.area); await h.pull([Dot(1, 1), Dot(6, 7)]); say("a box is chosen", d.sprite.choice != nil)
            await h.tool(.move); await h.pull([Dot(3, 4), Dot(13, 9)]); await h.key(36, "\r"); say("moved", h.at(12, 7) == 3 && h.at(2, 2) == 0 && h.count(3) == 8)
            await h.undo(); say("one step back", d.sprite.cel!.flat() == before)
            await h.tool(.move); for _ in 0..<4 { await h.push("A quarter to the right") }; await h.key(36, "\r"); say("four quarter turns change nothing", d.sprite.cel!.flat() == before)
            await h.tool(.move); await h.push("A quarter to the right"); await h.key(123, "\u{F702}"); await h.key(36, "\r"); say("a quarter turn keeps every dot", h.count(3) == 8 && d.sprite.cel!.flat() != before); await h.undo()
            await h.tool(.move); await h.push("Mirror left and right"); await h.key(53, "\u{1B}"); say("Esc puts it back", d.sprite.cel!.flat() == before && d.tool == .pencil)
            c.copy(nil); await h.done(); c.paste(nil); await h.done(); say("the piece is in the hand", d.form != nil); await h.pull([Dot(3, 4), Dot(15, 17)]); await h.key(36, "\r"); say("copied", h.count(3) == 16)
            await h.key(2, "d", .command); say("nothing chosen", d.sprite.choice == nil)
            await h.tool(.like); await h.click(Dot(2, 2)); say("chosen by colour, joined", d.sprite.choice?.flat().reduce(0) { $0 + Int($1) } == 8)
            await h.key(51, "\u{8}"); say("cleared", h.count(3) == 8)
            await h.key(2, "d", .command); await h.tool(.lasso); await h.pull([Dot(12, 13), Dot(20, 13), Dot(20, 22), Dot(12, 22), Dot(12, 13)]); say("the lasso", d.sprite.choice != nil); await h.menu("Make a Brush of What Is Chosen", app); say("an own brush", d.drawer.own != nil && d.drawer.content.form == .own)
            await h.key(2, "d", .command); await h.tool(.pencil); let n = h.count(3); await h.click(Dot(24, 5)); say("draws with it", h.count(3) == n + 8)
            // The way to the real screen, read back from the card
            c.isShown = true; c.drawsAlways = true; w.window.alphaValue = 0.02; d.screen.wantsProof = true
            await rest(0.3); await h.click(Dot(27, 27)); await rest(0.1)
            say("the canvas is drawn by itself after a stroke", d.screen.draws > 0 && !d.screen.proof.isEmpty)
            say("and shows the same dots as the pictures", d.screen.proof.count == Int(c.camera.width * c.camera.height) && c.proves(d.screen.proof))
            let seen = d.screen.proof, count = d.screen.draws; await h.undo(); await rest(0.1); say("also after undo", d.screen.proof != seen && c.proves(d.screen.proof))
            await rest(0.3); let still = d.screen.draws; await rest(0.5); say("nothing is drawn at rest", still > count && d.screen.draws == still)
            d.screen.wantsProof = false; c.isShown = false; w.window.alphaValue = 0
            // Whole sprite
            await fresh(24, 16); await h.click(Dot(0, 0)); await h.menu("Turn Right", app); say("the sprite is turned", d.sprite.width == 16 && d.sprite.height == 24 && h.at(15, 0) == 3)
            await h.menu("Size of the Canvas…", app); _ = await h.sheet(true); await h.push("How: Enlarge"); await h.push("Enlarge"); _ = await h.sheet(false); say("twice as large", d.sprite.width == 32 && h.count(3) == 4)
            await h.menu("Size of the Canvas…", app); _ = await h.sheet(true); await h.write("Width", "40"); await h.push("Keep the picture top left"); await h.push("Change"); _ = await h.sheet(false); say("room at the right", d.sprite.width == 40 && h.at(30, 0) == 3)
            let zoom = d.zoom; await h.key(200, "+"); say("zoom", d.zoom > zoom); await h.key(18, "1", .command); say("whole canvas", d.zoom == zoom)
        }
        func frames() async {
            await fresh(); await h.click(Dot(1, 1))
            await h.push("New layer (⇧⌘N)"); say("a new layer", d.sprite.layers.count == 2 && d.sprite.layer == 1)
            await h.click(Dot(2, 2)); await h.push("Hide “Layer 2”"); await h.click(Dot(3, 3)); say("nothing is drawn on a hidden layer", h.count(3) == 1 && d.said.contains("hidden")); await h.push("Show “Layer 2”")
            await h.push("Lock “Layer 2”"); await h.click(Dot(3, 3)); say("nor on a locked one", h.count(3) == 1); await h.push("Unlock “Layer 2”")
            await h.menu("Name of the Layer…", app); _ = await h.sheet(true); await h.write("Name", "Hat"); await h.push("Rename"); _ = await h.sheet(false); say("renamed", d.sprite.current.name == "Hat")
            await h.push("New frame, a copy of this one (⌥⌘N)"); say("a new frame is a copy", d.sprite.times.count == 2 && d.sprite.frame == 1 && h.at(2, 2) == 3)
            await h.click(Dot(5, 5)); await h.push("New empty frame"); say("an empty frame", d.sprite.times.count == 3 && h.count(3) == 0)
            await h.key(200, ","); say("the frame before", d.sprite.frame == 1 && h.at(5, 5) == 3); await h.key(200, "."); await h.key(200, "."); say("around the end", d.sprite.frame == 0 && h.at(5, 5) == 0)
            // The table with the mouse
            let t = w.table
            func table(_ x: Double, _ y: Double, _ k: CGEventType, _ f: CGEventFlags = [], clicks: Int = 1) { let e = Hands.make(k, w.window.convertPoint(toScreen: t.convert(CGPoint(x: x, y: y), to: nil)), f, clicks); switch k { case .leftMouseDown: t.mouseDown(with: e); case .leftMouseUp: t.mouseUp(with: e); default: t.mouseDragged(with: e) } }
            func column(_ f: Int) -> Double { TableView.left + (Double(f) + 0.5) * TableView.cell }
            table(column(0), 10, .leftMouseDown); table(column(0), 10, .leftMouseUp); table(column(2), 10, .leftMouseDown, .maskShift); table(column(2), 10, .leftMouseUp); say("three frames are chosen", d.chosenFrames == 0...2)
            await h.push("Length of the frame", starts: true); _ = await h.sheet(true); await h.write("Milliseconds", "250"); await h.push("Set"); _ = await h.sheet(false); say("their length", d.sprite.times == [250, 250, 250])
            await h.push("Give the chosen frames a name, such as “walk”"); _ = await h.sheet(true); await h.write("Name", "walk"); await h.push("Plays: Both ways"); await h.push("Add"); _ = await h.sheet(false); say("a part", d.sprite.parts.count == 1 && d.sprite.parts[0].name == "walk" && d.sprite.parts[0].order == [0, 1, 2, 1])
            await rest(0.1); d.go(frame: 0); table(column(0), 26, .leftMouseDown); table(column(1), 26, .leftMouseDragged); table(column(2) + 13, 26, .leftMouseDragged); table(column(2) + 13, 26, .leftMouseUp); await h.done()
            say("a frame is pulled to the end", d.sprite.cels[1][2]?[2, 2] == 3 && d.sprite.cels[1][2]?[5, 5] == 0 && d.sprite.cels[1][0]?[5, 5] == 3)
            await h.undo()
            d.change("x") { $0.setTime(60, 0...2) }; await h.key(36, "\r"); say("plays", d.playing != nil); let old = d.screen.draws; await rest(0.5); say("and moves", d.playing != nil && d.screen.draws >= old); await h.key(36, "\r"); say("stops", d.playing == nil)
            await h.push("Onion skin", starts: true); say("onion skin", d.drawer.content.onion.isOn); await h.push("Onion skin", starts: true)
            d.go(frame: 0); await h.menu("Merge with the Layer Below", app); say("merged", d.sprite.layers.count == 1 && h.at(1, 1) == 3 && h.at(2, 2) == 3); await h.undo()
            await h.push("Take the chosen frames away"); say("a frame less", d.sprite.times.count == 2)
            // Colours
            await fresh(); await h.click(Dot(0, 0)); d.first = 4; await h.click(Dot(1, 0)); d.first = 3
            d.set(colour: 3, Colour(1, 2, 3)); say("changing a colour changes the picture", d.sprite.colour(at: Dot(0, 0), 0) == Colour(1, 2, 3))
            d.set(colour: 3, Colour(9, 9, 9)); await h.undo(); say("pulling a slider is one step", d.sprite.colours[3] == Colours.ready[0][3])
            let n = d.sprite.colours.list.count; await h.push("Add a colour like this one"); say("a colour more", d.sprite.colours.list.count == n + 1 && Int(d.first) == n + 1)
            d.first = 1; d.second = 4; await h.push("Steps between the first and the second colour"); _ = await h.sheet(true); await h.push("Add 3"); _ = await h.sheet(false); await h.done(); say("steps between, and the picture stays", d.sprite.colours.list.count == n + 4 && d.sprite.colour(at: Dot(1, 0), 0) == Colours.ready[0][4])
            let look = d.sprite.image(0); d.sort(.light); await h.done(); say("sorted, and the picture stays", d.sprite.image(0) == look); d.removeUnused(); await h.done(); say("unused ones out", d.sprite.colours.list.count == 2 && d.sprite.image(0) == look)
            await h.menu("Fewer Colours…", app); _ = await h.sheet(true); await h.push("Reduce"); _ = await h.sheet(false); await h.done(); say("fewer colours", d.sprite.colours.list.count == 1)
            d.sheet = .palette(Colours.ready[1]); _ = await h.sheet(true); await h.push("Use It"); _ = await h.sheet(false); await h.done(); say("another palette", d.sprite.colours.list == Colours.ready[1].list)
            // Tiles
            await fresh(); await h.menu("New Tile Layer…", app); _ = await h.sheet(true); await h.push("8 × 8"); await h.push("Start"); _ = await h.sheet(false); say("a tile layer", d.sprite.current.isTiles && d.sprite.tiles?.width == 8)
            await h.push("Tiles: Draw on Tiles"); await h.click(Dot(1, 1)); say("drawing makes a tile", d.sprite.tiles?.tiles.count == 1 && d.sprite.colour(at: Dot(1, 1), 0) == d.sprite.colours[3])
            await h.push("Tiles: Place Tiles"); await h.click(Dot(20, 20)); say("it is placed again", d.sprite.colour(at: Dot(17, 17), 0) == d.sprite.colours[3])
            await h.push("Tiles: Draw on Tiles"); d.first = 6; await h.click(Dot(18, 18)); say("a changed tile changes everywhere", d.sprite.colour(at: Dot(2, 2), 0) == d.sprite.colours[6] && d.sprite.tiles?.tiles.count == 1)
            await h.push("Tiles: Place Tiles"); await h.push("Mirrored left and right"); await h.click(Dot(9, 1)); say("a mirrored tile", d.sprite.colour(at: Dot(14, 1), 0) == d.sprite.colours[3]); await h.push("Plain")
            await h.push("Show the canvas repeated on all sides"); say("repeated", d.isRepeated); await h.push("Show the canvas repeated on all sides")
            await h.menu("Tiles to Dots", app); say("tiles become dots", !d.sprite.current.isTiles && h.at(14, 1) == 3); await h.menu("Cut into Tiles", app); say("and tiles again", d.sprite.current.isTiles && d.sprite.colour(at: Dot(14, 1), 0) == d.sprite.colours[3])
        }
        func writing() async {
            let out = folder.appendingPathComponent("out"); try! FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            func f(_ n: String) -> URL { out.appendingPathComponent(n) }
            let walker = Demo.walker()
            await d.new(walker); await h.done()
            files = [f("Walker.npixel")]; await h.key(1, "s", .command); await expect("saved") { d.origin?.isChanged == false }
            say("the file holds everything", (try? SpriteFile.open(f("Walker.npixel"))).map { same($0.sprite, walker) } == true)
            await h.click(Dot(0, 0)); say("changed", d.origin?.isChanged == true); await h.key(1, "s", .command); await expect("saved again without asking") { d.origin?.isChanged == false && asked.isEmpty }
            d.toStart(); await expect("the first page") { d.page == .start }
            await h.push("Open “Walker”"); await expect("opened from the list") { d.page == .work && d.name == "Walker" }
            await h.undo(); say("a file that was read has no steps", d.editor.steps == 0)
            // Exports, through the sheet, read back by the locked helper
            let host = ReaderHost(), s = d.sprite
            func export(_ kind: String, _ u: URL, _ more: () async -> Void = {}) async { files = [u]; await h.key(14, "e", [.command, .shift]); _ = await h.sheet(true); await h.push("Kind: \(kind)"); await more(); await h.push("Export…"); _ = await h.sheet(false); await h.done(); await rest(0.1) }
            func read(_ u: URL, _ c: Cutting? = nil) -> Sprite? { guard let b = try? Data(contentsOf: u), let l = try? host.look(b).look else { return nil }; return try? host.take(b, cutting: c, size: (l.head.width, l.head.height)).sprite("") }
            func large(_ d: [UInt32], _ w: Int, _ k: Int) -> [UInt32] { let h = d.count / w; return (0..<h * k).flatMap { y in (0..<w * k).map { d[y / k * w + $0 / k] } } }
            await export("PNG", f("one.png")); let png = read(f("one.png")); say("PNG, dot for dot", png?.width == 96 * 5 && png?.image(0) == large(s.image(s.frame), 96, 5))
            await export("APNG", f("all.png")); let apng = read(f("all.png")); say("APNG with its times", apng?.times == s.times && (0..<12).allSatisfy { apng!.image($0) == large(s.image($0), 96, 5) })
            await export("GIF", f("all.gif")); let gif = read(f("all.gif")); say("GIF with its times", gif?.times == s.times && (0..<12).allSatisfy { gif!.image($0) == large(s.image($0), 96, 5) })
            await export("Sheet", f("sheet.png")); let j = (try? JSONSerialization.jsonObject(with: Data(contentsOf: f("sheet.json")))) as? [String: Any]; let sheet = read(f("sheet.png"), Cutting(480, 320)); say("a sheet with JSON", (j?["frames"] as? [Any])?.count == 12 && sheet?.times.count == 12 && sheet!.image(7) == large(s.image(7), 96, 5))
            asked = []; answers = [second]; await export("Sheet", f("sheet.png")); say("the older JSON file is asked about", asked.count == 1)
            await export("Frames", out); say("single frames", read(f("Walker frames/Walker 012.png"))?.image(0) == large(s.image(11), 96, 5))
            // Icons: a square is best
            await d.new(Sprite(32, 32, Colours.ready[0])); await h.click(Dot(3, 3)); await h.done(); await export("App Icon", out); say("an icon", FileManager.default.fileExists(atPath: f("Untitled sprite icon/Untitled sprite.icns").path) && read(f("Untitled sprite icon/Untitled sprite 512.png"))?.width == 512)
            // Bringing in through the sheet
            files = [f("one.png")]; w.open(); say("the sheet asks", await h.sheet(true)); await h.push("Bring In"); _ = await h.sheet(false); await h.done(); await expect("a PNG becomes a sprite") { d.page == .work && d.sprite.width == 480 }
            await d.open(f("Walker.npixel")); await h.done()
            files = [f("all.gif")]; await h.key(34, "i", [.command, .shift]); _ = await h.sheet(true); await h.push("Into: Frames"); asked = []; await h.push("Bring In"); _ = await h.sheet(false); await h.done(); say("what is too large for the canvas is refused in words", d.sprite.times.count == 12 && d.said.contains("larger than the canvas"))
            try! Export.sheet(s, { var o = Export.Sheets(); o.layout = .row; return o }()).write(to: f("small.png"))
            d.go(layer: d.sprite.layers.count - 1)
            files = [f("small.png")]; await h.key(34, "i", [.command, .shift]); _ = await h.sheet(true); say("too wide for a canvas: it is cut by itself", h.has("Edge around all, edge") || h.has("Width of a frame, wide")); await h.write("Width of a frame", "96"); await h.write("Height of a frame", "64"); await h.push("Into: A layer"); await h.push("Bring In"); _ = await h.sheet(false); await h.done()
            say("a cut sheet as a layer", d.sprite.layers.count == s.layers.count + 1 && d.sprite.times.count == 12 && (0..<12).allSatisfy { f in d.sprite.image(f) == s.image(f) })
            // Palettes
            files = [f("p.gpl")]; await h.menu("Save as a Palette File…", app); _ = await h.sheet(true); await h.push("Save…"); _ = await h.sheet(false); await h.done(); await rest(0.1)
            say("a palette file", (try? PaletteFile.read(Data(contentsOf: f("p.gpl")), name: ""))?.colours.list == d.sprite.colours.list.map { Colour($0.r, $0.g, $0.b) })
            let was2 = d.sprite.colours; try! Data("ff0000\n00ff00\n".utf8).write(to: f("two.hex")); files = [f("two.hex")]; await h.menu("Open a Palette File…", app); _ = await h.sheet(true); await h.push("How: Same places"); await h.push("Use It"); _ = await h.sheet(false); await h.done(); say("a palette that is too short is refused in words", d.sprite.colours == was2 && d.said.contains("has only 2 colours"))
            try! Data((["ff0000", "00ff00"] + was2.list.dropFirst(2).map { String(format: "%02x%02x%02x", $0.r, $0.g, $0.b) }).joined(separator: "\n").utf8).write(to: f("all.hex")); files = [f("all.hex")]; await h.menu("Open a Palette File…", app); _ = await h.sheet(true); await h.push("How: Same places"); await h.push("Use It"); _ = await h.sheet(false); await h.done(); say("a palette is opened", d.sprite.colours.list[0] == Colour(255, 0, 0) && d.sprite.colours.list[1] == Colour(0, 255, 0))
            // Strangers
            try! Data("GIF89a and then nonsense".utf8).write(to: f("bad.gif")); asked = []; let was = d.sprite; files = [f("bad.gif")]; w.open(); await expect("a broken picture is refused in words") { asked.count == 1 }; say("and nothing changed", same(d.sprite, was) && d.sheet == nil)
            w.open(f("Walker.npixel")); await h.done(); say("the open file is not opened twice", same(d.sprite, was))
        }
        func safety() async {
            let out = folder.appendingPathComponent("safe"); try! FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            func f(_ n: String) -> URL { out.appendingPathComponent(n) }
            // Changed by another program
            await fresh(); await h.click(Dot(1, 1)); files = [f("A.npixel")]; _ = await d.save(); await h.click(Dot(2, 2))
            var other = Sprite(8, 8, Colours.ready[1]); other.setTime(777, 0...0); try! SpriteFile.save(other, to: f("A.npixel"), .replacing)
            let theirs = try! Data(contentsOf: f("A.npixel"))
            w.windowDidBecomeKey(Notification(name: .init("x"))); await rest(0.2); say("the change outside is seen", d.isOutdated && h.has("Read It Again"))
            asked = []; answers = [third]; _ = await d.save(); say("saving asks first", asked.count == 1 && (try! Data(contentsOf: f("A.npixel"))) == theirs && h.at(2, 2) == 3)
            answers = [yes]; await h.push("Read It Again"); await expect("read again") { d.sprite.times == [777] && !d.isOutdated }
            d.toStart(); await expect("the changes from here wait on the first page") { d.lefts.contains { $0.name == "A" } }
            // A damaged and a newer file stay as they are
            var broken = theirs; broken[broken.count / 2] ^= 255; broken[60] ^= 255; try! broken.write(to: f("B.npixel")); asked = []; answers = [second]; await d.open(f("B.npixel")); say("a damaged file is not opened without a word", !asked.isEmpty && (try! Data(contentsOf: f("B.npixel"))) == broken); answers = []
            // The disk refuses
            await fresh(); await h.click(Dot(1, 1)); await expect("the safety copy is written") { !d.keeper.isDirty }
            d.keeper.retry = 0.5
            let box = f("closed"); try! FileManager.default.createDirectory(at: box, withIntermediateDirectories: true); chmod(box.path, 0o500); asked = []; answers = [second]; files = [box.appendingPathComponent("C.npixel")]; _ = await d.save(); chmod(box.path, 0o700)
            say("a folder that refuses is said, and the sprite stays", asked.count == 1 && h.at(1, 1) == 3 && d.origin == nil)
            // A piece in the hand
            await h.tool(.move); await h.key(124, "\u{F703}"); await expect("also a piece in the hand is in the copy") { !d.keeper.isDirty }; await h.key(36, "\r")
            // Leaving and coming back
            let here = d.sprite, mine = d.copy!.folder.lastPathComponent
            func left() -> Desk.Left? { d.lefts.first { $0.id == mine } }
            d.toStart(); await expect("left, and it waits on the first page") { d.page == .start && left() != nil }
            if let l = left() { await d.reopen(l) }
            say("comes back as it was", same(d.sprite, here))
            say("quits without a question", d.quit() && asked.count == 1)
            // The copy that died
            child?.waitUntilExit()
            say("the other copy was killed", child?.terminationReason == .uncaughtSignal)
            if let x = PixelWindow(AppFolder(url: dead)) {
                x.window.setFrameAutosaveName(""); x.window.alphaValue = 0; x.canvas.isShown = false
                await x.desk.start(); await rest(0.1)
                let s = x.desk.sprite
                say("after the crash the sprite is back by itself", x.desk.page == .work && s.times.count == 2 && s.cels[0][0]?[20, 2] == 7 && s.cels[0][0]?[20, 9] == 0 && s.cels[0][1]?[20, 9] == 7 && s.cels[0][1]?[2, 2] == 7)
                x.window.close()
            }
            c.focus()
        }
        /// Things that are done while a piece is in the hand, a file is gone, or the memory is full.
        func together() async {
            // Two pieces, one after the other
            await fresh(); await h.pull([Dot(2, 2), Dot(4, 2)]); await h.tool(.area); await h.pull([Dot(1, 1), Dot(6, 3)]); c.copy(nil); await h.done()
            c.paste(nil); await h.done(); await h.pull([Dot(3, 2), Dot(3, 12)]); c.paste(nil); await h.done(); await h.pull([Dot(3, 2), Dot(3, 22)]); await h.key(36, "\r")
            say("two pieces put in one after the other are both there", h.at(3, 2) == 3 && h.at(3, 12) == 3 && h.at(3, 22) == 3)
            // A piece with new colours, then the palette is changed
            let clip = Sprite(2, 1, Colours("", [Colour(1, 2, 3), Colour(250, 1, 2)])).laying(Piece(2, 1, [1, 2]), Piece.Form(at: Dot(0, 0), Piece(2, 1, [1, 2])), chooses: false).sprite
            c.pasteboard.clearContents(); c.pasteboard.setData(try! Export.png(clip, 0, scale: 1), forType: .png)
            func colours() -> [Colour] { Array(Set((0..<32 * 32).map { d.sprite.colour(at: Dot($0 % 32, $0 / 32), 0) })).filter { $0.a > 0 } }
            await fresh(); await h.click(Dot(0, 0)); c.paste(nil); await h.done(); let n = d.laid?.sprite.colours.list.count
            d.sort(.hue); await h.done(); say("sorting with a piece in the hand", d.sprite.colours.list.count == n && colours().contains(Colour(250, 1, 2)) && colours().count == 3)
            c.paste(nil); await h.done(); d.first = 1; d.second = 3; d.steps(2); await h.done(); say("steps with a piece in the hand", d.sprite.colours.list.count == n! + 2 && colours().contains(Colour(1, 2, 3)))
            await fresh(); await h.click(Dot(0, 0)); c.paste(nil); await h.done(); d.removeUnused(); await h.done(); say("the colours of a piece in the hand are used", d.sprite.colours.list.count == 3 && colours().contains(Colour(250, 1, 2)) && colours().contains(Colour(1, 2, 3)))
            await fresh(); await h.click(Dot(0, 0)); c.paste(nil); await h.done(); d.first = 3; let q = asked.count; answers = [second]; d.removeColour(); await h.done(); say("taking out a used colour asks", asked.count == q + 1 && d.sprite.colours[3] == Colours.ready[0][3]); answers = []
            await fresh(); await h.click(Dot(0, 0)); c.paste(nil); await h.done(); d.move(colour: 0, to: 4); await h.done(); say("moving a colour with a piece in the hand", d.sprite.colours.list.count == n && colours().contains(Colour(250, 1, 2)) && d.sprite.colours[5] == Colours.ready[0][1])
            // The colours in the hand stay the same when another is taken out
            await fresh(); let was8 = d.sprite.colours[8], was5 = d.sprite.colours[5]; d.first = 3; d.second = 8; d.row = 4...6; d.removeColour(); await h.done(); say("the second colour stays the same", d.sprite.colours[d.second] == was8 && d.second == 7 && d.row == 3...5)
            await fresh(); await h.click(Dot(0, 0)); d.first = 5; await h.click(Dot(1, 0)); d.second = 3; let was3 = d.sprite.colours[3]; d.removeUnused(); await h.done(); say("also after all unused ones are gone", d.sprite.colours.list.count == 2 && d.sprite.colours[d.first] == was5 && d.sprite.colours[d.second] == was3)
            // Another frame or layer in the middle of a stroke
            await fresh(); await h.click(Dot(1, 1)); d.change("x") { try $0.addFrame(isEmpty: true) }; await h.click(Dot(9, 9)); d.go(frame: 0); await h.pull([Dot(3, 3), Dot(9, 3)], up: false); await h.key(47, "."); h.event(.leftMouseUp, h.spot(Dot(9, 3)), []); await h.done()
            say("a stroke stays in its frame", d.sprite.frame == 1 && h.count(3) == 1 && h.at(9, 9) == 3); d.go(frame: 0); say("and is there", h.count(3) == 8)
            await fresh(); await h.click(Dot(1, 1)); d.change("x") { $0.startTiles(8, 8); try $0.addLayer(isTiles: true) }; d.go(layer: 0); await h.pull([Dot(3, 3), Dot(9, 3)], up: false); await h.key(126, "\u{F700}"); h.event(.leftMouseUp, h.spot(Dot(9, 3)), []); await h.done()
            say("a stroke stays in its layer", d.sprite.layer == 1 && d.sprite.cel == nil); d.go(layer: 0); say("with all its dots", h.count(3) == 8)
            // A piece that is dragged while the frame changes
            await fresh(); await h.click(Dot(2, 2)); d.change("x") { try $0.addFrame(isEmpty: true) }; await h.click(Dot(20, 20)); d.go(frame: 0); await h.tool(.move); await h.pull([Dot(2, 2), Dot(5, 5)], up: false); d.go(frame: 1); h.event(.leftMouseDragged, h.spot(Dot(9, 9)), []); h.event(.leftMouseUp, h.spot(Dot(9, 9)), []); await h.done(); d.tool = .pencil
            say("the picture of the other frame stays where it is", h.at(20, 20) == 3 && h.count(3) == 1)
            // A picture that becomes ready while something is drawn, or when the layer is locked
            c.pasteboard.clearContents(); c.pasteboard.setData(try! Export.png(clip, 0, scale: 1), forType: .png)
            await fresh(); c.paste(nil); await h.pull([Dot(3, 3), Dot(9, 3)], up: false); await expect("the piece is there") { d.lifted != nil }; h.event(.leftMouseUp, h.spot(Dot(9, 3)), []); await h.done(); say("the stroke is not lost", h.count(3) == 7)
            await fresh(); c.paste(nil); d.toggle(lock: 0); await expect("a locked layer is left alone") { d.aside == nil }; say("and it is said", d.lifted == nil && d.said.contains("locked"))
            // The choice goes with the piece
            await fresh(); await h.pull([Dot(2, 2), Dot(4, 2)]); await h.tool(.area); await h.pull([Dot(2, 2), Dot(4, 4)]); await h.tool(.move); await h.pull([Dot(3, 3), Dot(13, 13)]); await h.menu("Cut to What Is Chosen", app); say("cut to the piece where it lies now", d.sprite.width == 3 && h.count(3) == 3)
            // Cut off dots are still told after saving
            let out = folder.appendingPathComponent("more"); try! FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            func f(_ n: String) -> URL { out.appendingPathComponent(n) }
            await fresh(); await h.pull([Dot(2, 2), Dot(8, 2)]); await h.tool(.move); await h.pull([Dot(5, 2), Dot(0, 2)]); files = [f("Cut.npixel")]; _ = await d.save(); say("dots that are cut off are told also after saving", d.said.contains("cut off") && d.said.contains("Saved."))
            // A file that disappears, and one that is something else now
            for gone in [true, false] {
                await fresh(); await h.click(Dot(gone ? 7 : 8, 7)); let u = f("Gone \(gone).npixel"); files = [u]; _ = await d.save(); let mine = d.copy!.folder.lastPathComponent, was = d.sprite
                if gone { try! FileManager.default.removeItem(at: u) } else { try! SpriteFile.save(Sprite(3, 3, Colours.ready[1]), to: u, .replacing) }
                d.toStart(); await expect(gone ? "a sprite whose file is gone stays in the app" : "and one whose file has other contents") { d.page == .start && d.lefts.contains { $0.id == mine } }
                if let l = d.lefts.first(where: { $0.id == mine }) { await d.reopen(l); say("with every dot", same(d.sprite, was)) }
            }
            // Nothing is drawn, but there is work in it
            await fresh(); d.change("x") { try $0.addLayer(); $0.change(layer: 1) { $0.name = "Plan" } }; await h.menu("Forget the Undo Steps", app); let plan = d.copy!.folder.lastPathComponent; d.toStart(); await expect("layers without dots are kept too") { d.lefts.contains { $0.id == plan } }
            await d.new(Sprite(9, 9, Colours.ready[0])); let blank = d.copy!.folder.lastPathComponent; d.toStart(); await expect("the first page") { d.page == .start }; await rest(0.3); say("a new sprite without anything is not", !d.lefts.contains { $0.id == blank })
            // A name that a newer sprite has
            await fresh(); await h.click(Dot(1, 1)); try! SpriteFile.save(d.sprite, to: f("New.npixel"), .fresh); var newer = try! Data(contentsOf: f("New.npixel")); newer[12] = 9; try! newer.write(to: f("New.npixel")); asked = []; answers = [second]; files = [f("New.npixel")]; _ = await d.save(); say("a sprite from a newer version is never replaced", asked.count == 1 && (try! Data(contentsOf: f("New.npixel"))) == newer && d.origin == nil); answers = []; files = []
            // The memory is full
            await fresh(); await h.click(Dot(1, 1)); c.paste(nil); await h.done(); d.most = 0; await h.key(36, "\r"); say("a piece is laid down also when the memory is full", colours().contains(Colour(250, 1, 2)))
            say("more is refused", !d.change("x") { try $0.addFrame() } && d.said.contains("memory")); await h.menu("Cut to What Is Drawn", app); say("less is possible", d.sprite.width < 32); d.most = Limits.memory
            // Locked
            await fresh(); await h.click(Dot(1, 1)); d.change("x") { try $0.addLayer(); $0.change(layer: 0) { $0.isLocked = true } }; await h.menu("Merge with the Layer Below", app); say("nothing is merged into a locked layer", d.sprite.layers.count == 2 && d.said.contains("locked"))
            // A stroke that is still going on
            await fresh(); await h.pull([Dot(3, 3), Dot(9, 3)], up: false); let half = d.copy!.folder.lastPathComponent; d.toStart(); await expect("left in the middle of a stroke") { d.page == .start }; await expect("it waits") { d.lefts.contains { $0.id == half } }; if let l = d.lefts.first(where: { $0.id == half }) { await d.reopen(l) }; say("the stroke is kept", h.count(3) == 7)
        }
        func narrow() async {
            await d.new(Demo.walker()); await h.done()
            w.window.setContentSize(w.window.contentMinSize); await rest(0.4)
            var room: NSRect { w.window.contentView!.bounds }
            func isInside(_ l: String) -> Bool { guard let e = find(l, in: w.window), let r = (e.ask("accessibilityFrame") as? NSValue)?.rectValue else { return false }; let q = w.window.convertFromScreen(r); return room.insetBy(dx: -1, dy: -1).contains(q) && q.width > 5 }
            for t in Tool.allCases { say("small window: \(t.title)", isInside("\(t.title) (\(t.key.uppercased()))")) }
            for l in ["Export", "Sprites", "Play on the canvas (↩)", "Stop the preview", "Add a colour like this one", "Zoom in (+)", "Take the layer away"] { say("small window: \(l)", isInside(l)) }
            for i in 0..<30 { w.window.setContentSize(NSSize(width: 1080 + (i * 137) % 500, height: 700 + (i * 91) % 400)); await rest(0.015) }
            say("it can be pulled to any size", true)
            d.change("x") { s in for _ in 0..<12 { try s.addLayer() } }; await rest(0.3); say("many layers", isInside("Take the layer away") && isInside("Export"))
            var wide = d.sprite.colours; wide.list += (0..<240).map { Colour(UInt8($0), UInt8(255 - $0), 40) }; let k = wide; d.change("x") { try $0.take(k, .numbers) }; w.window.setContentSize(w.window.contentMinSize); await rest(0.4); say("256 colours in the smallest window", isInside("Stop the preview") && isInside("Colour 256, \(d.sprite.colours[256].hex)"))
        }
    }

    // MARK: Speed

    /// 1,024 × 1,024 dots, 20 layers and 200 frames.
    private static func measure(_ app: AppDelegate, _ folder: URL) async {
        let w = await open(app, folder.appendingPathComponent("data")), d = w.desk, h = Hands(w: w), c = w.canvas
        // Really drawn on the screen's way, but not seen
        c.isShown = true
        // macOS draws nothing of a window that is quite clear
        w.window.alphaValue = 0.02
        c.refresh()
        func ms(_ t: Duration) -> String { String(format: "%.1f ms", Double(t.components.attoseconds) / 1e15 + Double(t.components.seconds) * 1000) }
        func memory() -> String { var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }; return "\(i.phys_footprint >> 20) MB" }
        func used() -> Double { var x = rusage(); getrusage(RUSAGE_SELF, &x); return Double(x.ru_utime.tv_sec + x.ru_stime.tv_sec) + Double(x.ru_utime.tv_usec + x.ru_stime.tv_usec) / 1e6 }
        let clock = ContinuousClock(), n = 1_024
        var t = clock.now
        await d.new(Sprite(n, n, Colours.ready[0]))
        d.work("Layers", "…") { s, _ in
            for _ in 1..<200 { try s.addFrame(isEmpty: true) }
            for l in 0..<20 {
                if l > 0 { try s.addLayer() }
                for f in 0..<200 {
                    // Every layer has its own picture in each frame, about a quarter of the canvas
                    let x0 = (l * 97 + f * 5) % 512, y0 = (l * 53 + f * 3) % 512
                    s.go(layer: l, frame: f)
                    let p = Piece(512, 512, (0..<512 * 512).map { UInt16(($0 / 7 + $0 / 512 / 5 + l * 3 + f) % 31 + 1) })
                    s = s.laying(p, Piece.Form(at: Dot(x0, y0), p), chooses: false).sprite
                }
                s.change(layer: l) { $0.strength = l % 4 == 3 ? 60 : 100 }
            }
            s.setTime(33, 0...199)
            s.go(layer: 10, frame: 100)
        }
        await h.done(); print("     1,024 × 1,024, 20 layers, 200 frames, made in", ms(clock.now - t) + ", memory", memory())
        t = clock.now; await expect("the first safety copy is written", within: 60) { !d.keeper.isDirty }; print("     first safety copy", ms(clock.now - t))
        for (name, tool, size) in [("pencil 1", Tool.pencil, 1), ("pencil 64", .pencil, 64), ("rubber 64", .rubber, 64)] {
            d.tool = tool; d.drawer.content.form = .round; d.drawer.content.size = size; d.drawer.content.rubber = size
            for near in [false, true] {
                if near { c.zoom(3) } else { c.fit() }
                await rest(0.4)
                let m = Dot(512, 512), far = near ? 60.0 : 400
                var gaps: [Duration] = [], last = clock.now, k = 0
                let drawn = d.screen.draws
                h.event(.leftMouseDown, h.spot(m))
                let start = clock.now
                while k < 400 {
                    k += 1
                    let a = Double(k) / 400
                    h.event(.leftMouseDragged, h.spot(Dot(512 + Int(far * sin(a * 9)), 512 + Int(far * sin(a * 7)))))
                    let now = clock.now; gaps.append(now - last); last = now
                    let next = start + .milliseconds(5 * k); if next > clock.now { try? await Task.sleep(until: next, clock: clock) }
                }
                t = clock.now; h.event(.leftMouseUp, h.spot(m)); let up = clock.now - t
                gaps.sort()
                print("     \(name)\(near ? " near" : ""): time between two moments (wanted 5), half", ms(gaps[200]) + ", 99 of 100", ms(gaps[396]) + ", worst", ms(gaps.last!) + "; button up", ms(up) + ";", d.screen.draws - drawn, "pictures in 2 seconds")
                if gaps[396] > .milliseconds(34) { say("drawing keeps up", false) }
            }
        }
        d.tool = .pencil; c.fit()
        func time(_ what: String, _ f: () async -> Void) async { let t = clock.now; await f(); print("     \(what)", ms(clock.now - t)) }
        await time("undo") { d.undo() }
        await time("another frame") { d.go(frame: 140) }
        await time("fill") { d.tool = .fill; h.event(.leftMouseDown, h.spot(Dot(5, 5))); h.event(.leftMouseUp, h.spot(Dot(5, 5))) }
        await time("changing a palette colour") { d.set(colour: 5, Colour(200, 30, 60)) }
        await rest(0.1); say("the canvas is really drawn", d.screen.draws > 100)
        d.tool = .move; await time("free turning of a piece") { if var f = d.form { f.angle = 17; d.pull(f) } }; d.cancelMoving(); d.change("x") { $0.chooseAll() }; d.lift(); await time("free turning of the whole canvas") { if var f = d.form { f.angle = 17; d.pull(f) } }; d.cancelMoving(); d.undo()
        await time("turning all") { d.work("Turn", "") { try $0.turn(.right, $1) }; await h.done() }; d.undo()
        await rest(0.5); await expect("copy", within: 60) { !d.keeper.isDirty }
        let u = folder.appendingPathComponent("Large.npixel"); await time("saving, read back") { _ = await d.save(to: u, replacing: true) }
        print("     file", ((try? FileManager.default.attributesOfItem(atPath: u.path)[.size]) as? Int ?? 0) >> 20, "MB, memory", memory())
        await time("opening") { _ = try? await apart { try SpriteFile.open(u) } }
        await rest(0.5); d.drawer.content.previewPlays = false; await rest(1)
        var a = used(), b = d.screen.draws; await rest(5); print("     at rest", String(format: "%.2f %% of one core", (used() - a) / 5 * 100)); say("quiet at rest", used() - a < 0.1 && d.screen.draws == b)
        a = used(); b = d.screen.draws; d.startPlaying(); await rest(5); print("     playing at 30 frames in a second", String(format: "%.0f %% of one core,", (used() - a) / 5 * 100), Double(d.screen.draws - b) / 5, "pictures in a second"); d.stopPlaying()
        // A usual sprite
        await d.new(Demo.walker()); d.drawer.content.previewPlays = true; await rest(1.5); a = used(); await rest(5); print("     a small sprite plays in the preview", String(format: "%.1f %% of one core", (used() - a) / 5 * 100))
        a = used(); d.startPlaying(); await rest(5); print("     and on the canvas too", String(format: "%.1f %% of one core", (used() - a) / 5 * 100)); d.stopPlaying()
        d.drawer.content.previewPlays = false; await rest(3); a = used(); await rest(5); print("     at rest", String(format: "%.2f %% of one core", (used() - a) / 5 * 100)); say("quiet at rest", used() - a < 0.05)
    }
}
extension NSObject { func ask(_ s: String) -> Any? { responds(to: NSSelectorFromString(s)) ? value(forKey: s) : nil } }
#endif
