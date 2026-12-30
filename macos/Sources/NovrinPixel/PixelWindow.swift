import AppKit
import NovrinKit
import NovrinUI
import PixelCore
import UniformTypeIdentifiers

/// What the views ask of the window.
@MainActor final class Actions {
    var run: (Command) -> Void = { _ in }, export: (Out) -> Void = { _ in }, palette: (PaletteFile) -> Void = { _ in }
    var bring: (Incoming, Cutting?, Reduction?, Sprite.Into?) -> Void = { _, _, _, _ in }
}

/// The one window of the app.
@MainActor final class PixelWindow: NSObject, NSWindowDelegate {
    let desk: Desk, canvas: CanvasView, table: TableView, window: NSWindow, actions = Actions()
    /// Asks for a place. Tests answer by themselves.
    var askPlace: (NSSavePanel) -> URL? = { $0.runModal() == .OK ? $0.url : nil }
    var askFile: (NSOpenPanel) -> [URL] = { $0.runModal() == .OK ? $0.urls : [] }
    var host = ReaderHost()
    static let type = UTType(filenameExtension: SpriteFile.ending) ?? .data
    static let pictures: [UTType] = [.png, .gif]

    init?(_ folder: AppFolder) {
        guard let d = MTLCreateSystemDefaultDevice(), let s = Screen(d) else { return nil }
        desk = Desk(folder, s)
        canvas = CanvasView(desk)
        table = TableView(desk)
        window = AppWindow.make(title: "Novrin Pixel", minimum: NSSize(width: 1080, height: 700), content: RootView(desk: desk, canvas: canvas, table: table, actions: actions))
        super.init()
        window.delegate = self
        window.tabbingMode = .disallowed
        desk.canvas = { [weak canvas] in canvas }
        desk.askPlace = { [weak self] n in self?.place(n, Self.type, "One file with all layers and frames, to go on drawing later.") }
        canvas.onDrop = { [weak self] u in if let u = u.first { self?.open(u, asks: true) } }
        actions.run = { [weak self] c in self.map { c.run($0.desk, $0) } }
        actions.export = { [weak self] in self?.export($0) }
        actions.palette = { [weak self] in self?.save(palette: $0) }
        actions.bring = { [weak self] in self?.bring($0, $1, $2, $3) }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { NSApp.terminate(nil); return false }
    /// A Mac that is switched to another app may be put to sleep next.
    func windowDidResignKey(_ notification: Notification) { canvas.letGo(); desk.keeper.saveSoon(); desk.drawer.save() }
    func windowDidBecomeKey(_ notification: Notification) { desk.lookOutside() }

    // MARK: Files

    static func safe(_ s: String) -> String { let t = s.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: .whitespaces); return t.isEmpty || t.hasPrefix(".") ? "Sprite" : t }
    private func place(_ name: String, _ type: UTType, _ words: String) -> URL? { let p = NSSavePanel(); p.allowedContentTypes = [type]; p.nameFieldStringValue = Self.safe(name); p.message = words; return askPlace(p) }
    private func folder(_ words: String) -> URL? { let p = NSOpenPanel(); p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true; p.prompt = "Choose"; p.message = words; return askFile(p).first }
    func open() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [Self.type] + Self.pictures
        p.message = "A sprite, or a PNG or GIF that becomes one."
        if let u = askFile(p).first { open(u) }
    }
    func bring() {
        let p = NSOpenPanel()
        p.allowedContentTypes = Self.pictures
        p.message = "A picture, an animation or a sprite sheet. Its file is not changed."
        if let u = askFile(p).first { look(u) }
    }
    /// Pictures are looked at first: a small one with few colours opens at once, for all others the sheet asks.
    func open(_ u: URL) { open(u, asks: false) }
    private func open(_ u: URL, asks: Bool) {
        switch u.pathExtension.lowercased() {
        case SpriteFile.ending: Task { await desk.open(u) }
        case "gpl", "pal", "hex": if desk.page == .work { read(palette: u) } else { desk.say("Start a sprite first, then open the palette.") }
        default: look(u)
        }
    }
    private var isLooking = false
    private func look(_ u: URL) {
        guard !isLooking, !desk.isOpening else { return }
        isLooking = true
        Task {
            defer { isLooking = false }
            do {
                let h = host, i = try await apart { let d = try Disk.read(u, most: Limits.importBytes).data; let r = try h.look(d); return Incoming(name: u.deletingPathExtension().lastPathComponent, data: d, look: r.look, view: r.view) }
                desk.leaveMoving()
                desk.sheet = .bring(i)
            } catch { desk.tell("“\(u.lastPathComponent)” could not be read.", Desk.words(error)) }
        }
    }
    func bring(_ i: Incoming, _ c: Cutting?, _ r: Reduction?, _ into: Sprite.Into?) {
        let h = host, size = (w: i.look.head.width, h: i.look.head.height)
        guard let into else {
            guard !isLooking else { return }
            guard desk.aside == nil else { return desk.say("Wait until the last file is ready.") }
            isLooking = true
            let flag = Flag()
            desk.begin("Bringing in “\(i.name)”…", flag)
            Task {
                defer { isLooking = false }
                let s: Result<Sprite, any Error>
                do { s = .success(try await apart { try h.take(i.data, cutting: c, reduction: r, size: size, stop: flag).sprite(i.name) }) } catch { s = .failure(error) }
                desk.end()
                switch s {
                case .success(let s): await desk.settle(); await desk.new(s)
                case .failure(let e): if (e as? Trouble)?.kind != .stopped { desk.tell("“\(i.name)” could not be brought in.", Desk.words(e)) }
                }
            }
            return
        }
        let n = Count()
        desk.work("Bring In", "Bringing in “\(i.name)”…", done: { [desk] ok in if ok { let t = Desk.words(n.added, n.changed); if !t.isEmpty { desk.say(t, long: true) } } }) { s, stop in
            let t = try h.take(i.data, cutting: c, reduction: r, size: size, stop: stop), k = try s.add(t, into, name: i.name)
            n.set(k.added, k.changed)
        }
    }

    // MARK: Palettes

    func openPalette() {
        let p = NSOpenPanel()
        p.allowedContentTypes = PaletteFile.allCases.compactMap { UTType(filenameExtension: $0.rawValue) }
        p.message = "A palette file: .gpl, .pal or .hex."
        if let u = askFile(p).first { read(palette: u) }
    }
    private func read(palette u: URL) {
        Task {
            do {
                let r = try await apart { try PaletteFile.read(Disk.read(u, most: 4 << 20).data, name: u.deletingPathExtension().lastPathComponent) }
                if r.all > r.colours.list.count { desk.tell("Only the first \(r.colours.list.count) colours are used.", "“\(u.lastPathComponent)” has \(r.all). A sprite has room for \(Limits.colours).") }
                desk.sheet = .palette(r.colours)
            } catch { desk.tell("“\(u.lastPathComponent)” could not be read.", Desk.words(error)) }
        }
    }
    private func save(palette k: PaletteFile) {
        let c = desk.sprite.colours
        guard let u = place(c.name.isEmpty ? "Palette" : c.name, UTType(filenameExtension: k.rawValue) ?? .data, "The colours of this sprite.") else { return }
        send("Writing “\(u.lastPathComponent)”…", u.lastPathComponent) { _, _ in try Disk.save(k.data(c), to: u, .replacing); return u.lastPathComponent }
    }

    // MARK: Export

    private let queue = DispatchQueue(label: "org.novrin.pixel.export", qos: .userInitiated), results = Results()
    private(set) var isSending = false
    private final class Results: @unchecked Sendable {
        private let lock = NSLock()
        private var one: Result<String, any Error>?
        func put(_ r: Result<String, any Error>) { lock.withLock { one = r } }
        var isThere: Bool { lock.withLock { one != nil } }
        func take() -> Result<String, any Error>? { lock.withLock { defer { one = nil }; return one } }
    }
    private var sent = ""
    /// Writes something beside the window. One at a time.
    private func send(_ label: String, _ name: String, _ body: @escaping @Sendable (Flag, @escaping (Double) -> Void) throws -> String) {
        guard !isSending, desk.aside == nil else { return desk.say("Wait until the last file is ready.") }
        isSending = true; sent = name
        let flag = Flag()
        desk.begin(label, flag)
        queue.async { [results, weak self] in
            // The picture moves on in the words only when a whole percent more is done
            var last = 0
            results.put(Result { try body(flag) { p in let n = Int(p * 100); if n > last { last = n; Task { @MainActor in self?.desk.progress = p } } } })
            Task { @MainActor in self?.report() }
        }
    }
    /// Says what became of the file, once. False when it was not written.
    @discardableResult private func report() -> Bool {
        guard let r = results.take() else { return true }
        isSending = false
        desk.end()
        switch r {
        case .success(let n): desk.say("Saved as “\(n)”."); return true
        case .failure(let e):
            if (e as? Trouble)?.kind == .stopped { desk.say(Desk.words(e)); return true }
            desk.tell("“\(sent)” could not be written.", Desk.words(e)); return false
        }
    }
    func export(_ o: Out) {
        guard !isSending, desk.aside == nil else { return desk.say("Wait until the last file is ready.") }
        desk.leaveMoving()
        let s = desk.sprite, f = s.frame, name = Self.safe(desk.name), r = Reel(s, part: o.part)
        switch o.kind {
        case .png, .gif, .apng:
            let isGif = o.kind == .gif
            guard let u = place(name, isGif ? .gif : .png, o.kind == .png ? "Frame \(f + 1)." : "The sprite itself stays as it is.") else { return }
            send("Writing “\(u.lastPathComponent)”…", u.lastPathComponent) { stop, p in
                let d = switch o.kind { case .png: try Export.png(s, f, scale: o.scale); case .gif: try Export.gif(s, r, scale: o.scale, loops: o.loops, stop: stop, progress: p); default: try Export.apng(s, r, scale: o.scale, loops: o.loops, stop: stop, progress: p) }
                try Disk.save(d, to: u, .replacing)
                return u.lastPathComponent
            }
        case .sheet:
            guard let u = place(name, .png, o.hasText ? "The JSON file is put beside it, with the same name." : "All frames in one picture.") else { return }
            let j = u.deletingPathExtension().appendingPathExtension("json")
            // The panel asked about the picture only
            if o.hasText, FileManager.default.fileExists(atPath: j.path), !desk.agree("Replace “\(j.lastPathComponent)” too?", "A file with this name stands beside the picture already.", "Replace It", harms: true) { return }
            var k = o.sheet
            k.scale = o.scale
            send("Writing “\(u.lastPathComponent)”…", u.lastPathComponent) { [k] stop, p in
                let d = try Export.sheet(s, k, part: o.part, stop: stop, progress: p)
                let t = o.hasText ? try Export.describe(s, k, part: o.part, name: name, image: u.lastPathComponent) : nil
                try Disk.save(d, to: u, .replacing)
                if let t { do { try Disk.save(t, to: j, .replacing) } catch { throw Trouble("The picture was written, but not “\(j.lastPathComponent)”. " + ((error as? Trouble)?.text ?? error.localizedDescription)) } }
                return u.lastPathComponent
            }
        case .frames:
            guard let u = folder("A new folder with the frames is made here.") else { return }
            send("Writing the frames…", name + " frames") { stop, p in try Export.writeFrames(s, r, name: name, scale: o.scale, in: u, stop: stop, progress: p).lastPathComponent }
        case .icon:
            guard let u = folder("A new folder with the icon is made here.") else { return }
            send("Writing the icon…", name + " icon") { _, _ in try Export.writeIcons(s, f, name: name, in: u).lastPathComponent }
        }
    }
    /// Files that are being written are waited for, then the user decides.
    func mayQuit() -> Bool {
        let end = Date().addingTimeInterval(4)
        while desk.isSaving || (isSending && !results.isThere), Date() < end { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        if !desk.isSaving, !isSending || results.isThere { return report() }
        let a = NSAlert()
        a.messageText = "A file is still being written."; a.informativeText = "Without waiting it will be missing or old. The sprite itself is kept in the app."
        a.addButton(withTitle: "Wait"); a.addButton(withTitle: "Quit Anyway").hasDestructiveAction = true
        return desk.ask(a) == .alertSecondButtonReturn
    }
}
