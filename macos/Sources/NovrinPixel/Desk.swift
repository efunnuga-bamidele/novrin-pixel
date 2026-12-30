import AppKit
import NovrinKit
import Observation
import PixelCore

enum Tool: String, CaseIterable {
    case pencil, rubber, pick, fill, gradient, line, box, ellipse, shade, area, lasso, like, move, hand
    var title: String { switch self { case .pencil: "Pencil"; case .rubber: "Rubber"; case .pick: "Eyedropper"; case .fill: "Fill"; case .gradient: "Gradient"; case .line: "Line"; case .box: "Box"; case .ellipse: "Ellipse"; case .shade: "Shade along the colour row"; case .area: "Choose a box"; case .lasso: "Lasso"; case .like: "Choose by colour"; case .move: "Move, turn, enlarge"; case .hand: "Hand" } }
    var key: String { switch self { case .pencil: "b"; case .rubber: "e"; case .pick: "i"; case .fill: "g"; case .gradient: "d"; case .line: "l"; case .box: "r"; case .ellipse: "o"; case .shade: "s"; case .area: "m"; case .lasso: "q"; case .like: "w"; case .move: "v"; case .hand: "h" } }
    var symbol: String { switch self { case .pencil: "pencil"; case .rubber: "eraser.fill"; case .pick: "eyedropper.halffull"; case .fill: "drop.fill"; case .gradient: "square.lefthalf.filled"; case .line: "line.diagonal"; case .box: "square"; case .ellipse: "circle"; case .shade: "circle.lefthalf.filled"; case .area: "rectangle.dashed"; case .lasso: "lasso"; case .like: "wand.and.stars"; case .move: "arrow.up.and.down.and.arrow.left.and.right"; case .hand: "hand.raised.fill" } }
    var draws: Bool { [.pencil, .rubber, .fill, .gradient, .line, .box, .ellipse, .shade].contains(self) }
    var hasTip: Bool { [.pencil, .rubber, .line, .box, .ellipse, .shade].contains(self) }
    var chooses: Bool { [.area, .lasso, .like].contains(self) }
}

/// The open sprite and everything that is done with it.
@MainActor @Observable final class Desk {
    enum Page { case start, work }
    private(set) var page = Page.start
    private(set) var editor = Editor(Sprite(16, 16, Colours.ready[0]))
    /// The file of the user it belongs to.
    private(set) var origin: Origin?
    /// Before it has a file.
    private(set) var copy: WorkCopy?
    var sprite: Sprite { editor.sprite }

    var tool = Tool.pencil { didSet { if tool != oldValue { toolChanged(oldValue) } } }
    /// While a key is held, another tool takes its place.
    var borrowed: Tool?
    var hand: Tool { borrowed ?? tool }

    // What the hand holds. Colours are numbers of the palette; 0 is clear
    var first: UInt16 = 1
    var second: UInt16 = 2
    /// Neighbours in the palette, for shading and gradients.
    var row: ClosedRange<Int>?
    var join = Sprite.Join.new
    var mirrors = Mirrors()
    /// The frames that are chosen in the table.
    var chosenFrames: ClosedRange<Int>?
    var frames: ClosedRange<Int> { chosenFrames.map { min($0.lowerBound, sprite.times.count - 1)...min($0.upperBound, sprite.times.count - 1) } ?? sprite.frame...sprite.frame }
    /// On a tile layer: whole tiles, or dots on them.
    var placesTiles = true
    var tile = 1
    var lies = Lie.plain
    var isRepeated = false

    /// The piece that is being moved.
    struct Lifted { let base: Sprite, piece: Piece, start: Piece.Form, chooses: Bool, isNew: Bool, name: String }
    @ObservationIgnored var lifted: Lifted?
    var form: Piece.Form?
    /// The picture with it.
    @ObservationIgnored var laid: (sprite: Sprite, outside: Int)?
    /// What the tool does while the button is held.
    @ObservationIgnored var pull: Pull?

    // What the window shows
    private(set) var said = ""
    private(set) var busy: String?
    private(set) var isReady = false
    var zoom = 8.0
    var sheet: SheetKind?
    var progress: Double?
    /// The Mac shows itself dark.
    var isDark = false { didSet { if isDark != oldValue { canvas()?.followLook() } } }
    /// The file was changed by something else while it is open here.
    private(set) var isOutdated = false
    /// The frame that is seen while it plays on the canvas.
    private(set) var playing: Int?
    @ObservationIgnored private var clock: Timer?

    let drawer: Drawer, keeper = Keeper()
    let screen: Screen, folder: AppFolder
    @ObservationIgnored var canvas: () -> CanvasView? = { nil }
    @ObservationIgnored var ask: (NSAlert) -> NSApplication.ModalResponse = { $0.runModal() }
    @ObservationIgnored private var saying: Task<Void, Never>?
    @ObservationIgnored private(set) var stop: Flag?
    private(set) var isWorking = false
    /// Something is read or written beside the work, which goes on.
    private(set) var aside: String?
    @ObservationIgnored private var asideStop: Flag?
    func begin(_ label: String, _ f: Flag) { aside = label; asideStop = f; progress = nil }
    func end() { aside = nil; asideStop = nil; progress = nil }
    func stopWork() { if let stop { stop.set() } else { asideStop?.set() } }
    var works: URL { folder.file("Work") }

    init(_ f: AppFolder, _ s: Screen) {
        folder = f; drawer = Drawer(f); screen = s
        drawer.onTrouble = { [weak self] in self?.say($0, long: true) }
    }

    // MARK: Words

    func say(_ words: String, long: Bool = false, stays: Bool = false) {
        // What was lost must not disappear behind “Saved.”
        if stays { kept = (words, .now + 20) } else if words.isEmpty || kept.until < .now { kept = ("", .distantPast) }
        let t = kept.words.isEmpty || stays ? words : kept.words + " " + words, long = long || !kept.words.isEmpty
        said = t
        saying?.cancel()
        guard !t.isEmpty else { return }
        saying = Task { [weak self] in try? await Task.sleep(for: .seconds(long ? 20 : 5)); if !Task.isCancelled { self?.said = "" } }
    }
    @ObservationIgnored private var kept = (words: "", until: Date.distantPast)
    /// They were about a step or a sprite that is not there any more.
    private func forgetWords() { if !kept.words.isEmpty { kept = ("", .distantPast); said = "" } }
    func tell(_ title: String, _ text: String) { let a = NSAlert(); a.messageText = title; a.informativeText = text; _ = ask(a) }
    static func words(_ e: any Error) -> String { (e as? Trouble)?.text ?? e.localizedDescription }
    /// One question with a yes. The yes says what happens.
    func agree(_ title: String, _ text: String, _ yes: String, harms: Bool = false) -> Bool {
        let a = NSAlert()
        a.messageText = title; a.informativeText = text
        a.addButton(withTitle: yes).hasDestructiveAction = harms; a.addButton(withTitle: "Cancel")
        return ask(a) == .alertFirstButtonReturn
    }
    var name: String { origin.map { URL(fileURLWithPath: $0.path).deletingPathExtension().lastPathComponent } ?? "Untitled sprite" }
    var file: URL? { origin.map { URL(fileURLWithPath: $0.path) } }
    /// Something is not in a file of the user yet.
    var isUnsaved: Bool { page == .work && (origin?.isChanged ?? true) }

    // MARK: Showing

    /// Draws again what is different now.
    func show(live: Live? = nil, _ other: Sprite? = nil) {
        guard page == .work else { return }
        let s = other ?? laid?.sprite ?? sprite
        screen.show(s, min(playing ?? s.frame, s.times.count - 1), live: live)
        canvas()?.refresh()
    }
    @ObservationIgnored private var onionMark = 0
    func showOnion() {
        let s = sprite, o = drawer.content.onion
        guard page == .work, o.isOn, playing == nil, s.times.count > 1 else { screen.show(onion: nil, 0, 0); canvas()?.refresh(); return }
        // Beside the work; only the newest counts
        onionMark += 1
        let mark = onionMark, frame = s.frame
        Task {
            let i = try? await apart { o.image(s, frame) }
            if mark == onionMark, let i, page == .work, playing == nil { screen.show(onion: i, s.width, s.height); canvas()?.refresh() }
        }
    }

    // MARK: Changing

    /// May something be changed now? Says why not.
    func mayWork() -> Bool {
        if isWorking { say("Wait a moment, something is still being worked out."); return false }
        guard page == .work else { return false }
        // A stroke belongs to the layer and frame where it began: it ends before anything else happens
        if pull != nil { up() }
        return true
    }
    /// A change that takes no time. Changes with the same `key` right after each other are one step.
    @discardableResult func change(_ name: String, key: String? = nil, _ body: (inout Sprite) throws -> Void) -> Bool {
        guard mayWork() else { return false }
        leaveMoving()
        var s = sprite
        do { try body(&s) } catch { say(Self.words(error), long: true); return false }
        return commit(name, s, key: key)
    }
    /// A change that may take long. It runs beside the window and can be stopped; nothing else is changed meanwhile.
    func work(_ name: String, _ label: String, done: @escaping (Bool) -> Void = { _ in }, _ body: @escaping @Sendable (inout Sprite, Flag) throws -> Void) {
        guard mayWork() else { return done(false) }
        leaveMoving(); stopPlaying()
        let s = sprite, flag = Flag(), mine = copy
        isWorking = true; stop = flag
        let slow = Task { [weak self] in try? await Task.sleep(for: .milliseconds(250)); if !Task.isCancelled { self?.busy = label } }
        Task {
            let r: Result<Sprite, any Error>
            do { r = .success(try await apart { var q = s; try body(&q, flag); return q }) } catch { r = .failure(error) }
            slow.cancel(); isWorking = false; stop = nil; busy = nil
            guard copy === mine else { return done(false) }
            switch r {
            case .success(let q): done(commit(name, q))
            case .failure(let e): if (e as? Trouble)?.kind != .stopped { say(Self.words(e), long: true) } else { say("Stopped. Nothing was changed.") }; done(false)
            }
        }
    }
    /// Counts something in the sprite beside the window, then goes on with it here. Nothing can be changed meanwhile.
    func count<T: Sendable>(_ body: @escaping @Sendable (Sprite) -> T, then: @escaping (T) -> Void) {
        guard mayWork() else { return }
        leaveMoving(); stopPlaying()
        let s = sprite, mine = copy
        isWorking = true
        let slow = Task { [weak self] in try? await Task.sleep(for: .milliseconds(250)); if !Task.isCancelled { self?.busy = "Counting…" } }
        Task {
            let r = try? await apart { body(s) }
            slow.cancel(); isWorking = false; busy = nil
            if let r, copy === mine, !isQuitting { then(r) }
        }
    }
    /// Another layer, frame or choice of what to see: no step.
    func set(_ body: (inout Sprite) -> Void) {
        guard mayWork() else { return }
        leaveMoving()
        editor.set(body)
        after(counts: false)
    }
    func go(layer: Int? = nil, frame: Int? = nil, keeps: Bool = false) {
        guard mayWork() else { return }
        stopPlaying()
        if !keeps { chosenFrames = nil }
        set { $0.go(layer: layer, frame: frame) }
    }
    /// `always`: a piece from the hand is laid down also when the memory is full, so that it is not lost.
    @discardableResult func commit(_ name: String, _ s: Sprite, key: String? = nil, always: Bool = false) -> Bool {
        guard always || !isFull(s) else { return false }
        let old = sprite
        editor.commit(name, s, key: key)
        if old.width != s.width || old.height != s.height { mirrors = Mirrors(x2: mirrors.x2.map { _ in s.width - 1 }, y2: mirrors.y2.map { _ in s.height - 1 }); canvas()?.sizeChanged() }
        after()
        return true
    }
    /// Nothing more goes in when there is too little memory; what is there stays.
    private func isFull(_ s: Sprite) -> Bool {
        guard Block.living > most else { return false }
        let a = Self.weight(sprite), b = Self.weight(s)
        if b < a { return false }
        if b == a {
            // Nothing new is drawn, or something was taken out
            let old = Set(sprite.cels.joined().compactMap { $0.map(ObjectIdentifier.init) })
            if s.colours.list.count < sprite.colours.list.count || (s.tiles?.tiles.count ?? 0) < (sprite.tiles?.tiles.count ?? 0) { return false }
            if (s.tiles?.tiles.count ?? 0) == (sprite.tiles?.tiles.count ?? 0), s.cels.joined().allSatisfy({ $0.map { old.contains(ObjectIdentifier($0)) } ?? true }) { return false }
        }
        show()
        say("There is not enough memory for more. Forget the undo steps (menu Edit), or make the sprite smaller.", long: true)
        return true
    }
    /// Less than before is always possible, otherwise there would be no way out.
    private static func weight(_ s: Sprite) -> Int { s.width * s.height * s.cels.reduce(0) { $0 + $1.reduce(0) { $0 + ($1 == nil ? 0 : 1) } } }
    @ObservationIgnored var most = Limits.memory
    /// Goes up with everything that belongs into the file.
    @ObservationIgnored private(set) var changes = 0
    private func after(counts: Bool = true) {
        let s = sprite, n = UInt16(s.colours.list.count)
        if first > n { first = n }
        if second > n { second = n }
        if let r = row, r.upperBound >= Int(n) { row = nil }
        if let t = s.tiles { tile = min(max(tile, 1), max(1, t.tiles.count)); if !t.isSquare { lies.turned = false } } else { tile = 1; lies = .plain }
        if let c = chosenFrames, c.upperBound >= s.times.count { chosenFrames = nil }
        if counts { changes += 1; if origin?.isChanged == false { origin!.isChanged = true } }
        keeper.changed(Work(sprite: s, origin: origin))
        show(); showOnion()
        if tool == .move, lifted == nil, !isLaying { lift() }
    }
    /// A piece is being laid down; it is not taken up again at once.
    @ObservationIgnored var isLaying = false
    /// A piece in the hand is not a step yet, but a crash must not lose it.
    func keepPiece() { let s = laid?.sprite ?? sprite; keeper.changed(Work(sprite: s, origin: origin.map { var o = $0; if laid != nil { o.isChanged = true }; return o })) }
    func undo() { step { $0.undo() } }
    func redo() {
        // A piece in the hand is newer than everything that could come back
        if lifted != nil, form != lifted?.start || lifted?.isNew == true { return say("Lay the piece down first (↩).") }
        step { $0.redo() }
    }
    private func step(_ f: (inout Editor) -> Bool) {
        guard pull == nil, mayWork() else { return }
        if lifted != nil, form != lifted?.start || lifted?.isNew == true { return cancelMoving() }
        dropPiece()
        stopPlaying()
        let old = sprite
        guard f(&editor) else { return }
        forgetWords()
        if old.width != sprite.width || old.height != sprite.height { canvas()?.sizeChanged() }
        after()
    }
    func forgetUndo() { guard mayWork() else { return }; leaveMoving(); editor.forget(); say("The steps before are forgotten.") }

    // MARK: Playing on the canvas

    /// The frames that play: the shortest part around the frame where the work is, or all.
    var round: Reel {
        let s = sprite, p = s.parts.filter { $0.from <= s.frame && s.frame <= $0.to }.min { $0.to - $0.from < $1.to - $1.from }
        return Reel(s, part: p?.id)
    }
    func togglePlaying() { if playing == nil { startPlaying() } else { stopPlaying() } }
    func startPlaying() {
        guard mayWork(), sprite.times.count > 1 else { return }
        leaveMoving()
        let r = round, begin = CACurrentMediaTime()
        guard r.frames.count > 1 else { return }
        playing = r.frames[0]
        showOnion()
        tick(r, begin)
    }
    private func tick(_ r: Reel, _ begin: Double) {
        let (i, left) = r.at((CACurrentMediaTime() - begin) * 1000)
        playing = r.frames[i]
        show()
        // One shot each time: at rest nothing runs, and what comes too late leaves frames out
        let t = Timer(timeInterval: max(left / 1000, 0.002), repeats: false) { [weak self] _ in MainActor.assumeIsolated { if self?.playing != nil { self?.tick(r, begin) } } }
        t.tolerance = 0.001
        RunLoop.main.add(t, forMode: .common)
        clock = t
    }
    func stopPlaying() { clock?.invalidate(); clock = nil; if playing != nil { playing = nil; show(); showOnion() } }

    // MARK: Sprites

    /// Shows a sprite. What was open before is closed already.
    private func place(_ c: WorkCopy, _ w: Work) {
        copy = c
        editor = Editor(w.sprite)
        origin = w.origin
        isOutdated = false; isBlank = false
        forgetWords()
        keeper.open(c)
        page = .work
        lifted = nil; form = nil; laid = nil; pull = nil; chosenFrames = nil; row = nil; mirrors = Mirrors(); isRepeated = false
        placesTiles = true; tile = 1; lies = .plain
        first = 1; second = UInt16(min(2, w.sprite.colours.list.count))
        if tool == .move { tool = .pencil }
        canvas()?.opened()
        remember()
        keeper.changed(w)
        show(); showOnion()
    }
    /// A new sprite in which nothing was done yet.
    @ObservationIgnored private var isBlank = false
    func new(_ s: Sprite) async {
        guard !isOpening, leave() else { return }
        do { place(try WorkCopy.new(in: works), Work(sprite: s, origin: nil)); isBlank = s.cels.allSatisfy { $0.allSatisfy { $0 == nil } }; changes = 0 } catch { tell("A new sprite could not be made.", Self.words(error)) }
    }
    /// The sprite that was open when the app was quit, or when it stopped by itself.
    func start() async {
        await findLefts()
        let asked = try? String(contentsOf: folder.file("open"), encoding: .utf8)
        // If opening it should ever stop the app, the next start shows the first page
        remember()
        if let l = lefts.first(where: { $0.id == asked }) { await reopen(l) }
        isReady = true
        if let n = drawer.notice { drawer.notice = nil; tell("Something is wrong with your brushes or palettes.", n) }
    }
    /// A working copy that nobody has open.
    struct Left: Identifiable {
        let about: WorkCopy.About
        var id: String { about.folder.lastPathComponent }
        var name: String { about.origin.map { URL(fileURLWithPath: $0.path).deletingPathExtension().lastPathComponent } ?? "Untitled sprite" }
        var look: URL { about.folder.appendingPathComponent("look.png") }
    }
    private(set) var lefts: [Left] = []
    func findLefts() async { let root = works; lefts = ((try? await apart { WorkCopy.left(in: root) }) ?? []).map { Left(about: $0) } }
    func reopen(_ l: Left) async {
        guard !isOpening, leave() else { return }
        isOpening = true; defer { isOpening = false }
        let f = l.about.folder
        do {
            let r = try await apart { try WorkCopy.reopen(f) }
            place(r.copy, Work(sprite: r.sprite, origin: r.origin))
            lefts.removeAll { $0.id == l.id }
            if r.missing > 0 { tell("Some parts of this sprite are missing.", "\(r.missing) part\(r.missing == 1 ? "" : "s") could not be read and \(r.missing == 1 ? "is" : "are") empty now. Everything else is here." + (l.about.origin == nil ? "" : " It is a new sprite now; the file it came from was not changed.")) }
            lookOutside()
        } catch { tell("“\(l.name)” could not be opened.", Self.words(error) + "\n\nNothing was deleted.") }
    }
    func delete(_ l: Left) {
        guard agree("Delete “\(l.name)”?", l.about.origin == nil ? "It was never saved as a file. This cannot be undone." : "Only the changes since it was last saved are deleted. The file stays.", "Delete", harms: true) else { return }
        guard WorkCopy.delete(left: l.about.folder) else { return tell("“\(l.name)” was not deleted.", "It is open in another copy of the app.") }
        lefts.removeAll { $0.id == l.id }
    }
    private(set) var isOpening = false
    /// Waits until nothing else is going on, so that what was read is not thrown away.
    func settle(opening: Bool = true) async { while isWorking || isSaving || opening && isOpening { try? await Task.sleep(for: .milliseconds(50)) } }
    /// Which working copy opens by itself at the next start.
    private func remember() { try? folder.write(Data((copy?.folder.lastPathComponent ?? "").utf8), to: "open") }

    /// `again`: the file that is open now, as something else has changed it.
    func open(_ u: URL, rescue: Bool = false, again: Bool = false) async {
        guard !isOpening else { return }
        if !again, page == .work, let o = origin, URL(fileURLWithPath: o.path).resolvingSymlinksInPath() == u.resolvingSymlinksInPath() { return }
        if !rescue, !again {
            await findLefts()
            if let l = lefts.first(where: { $0.about.origin?.path == u.path && $0.about.origin?.isChanged == true }) {
                let a = NSAlert()
                a.messageText = "“\(l.name)” has changes that are not in the file yet."; a.informativeText = "The app kept them. Go on with them, or open the file as it was last saved? Nothing is deleted."
                a.addButton(withTitle: "Go On with the Changes"); a.addButton(withTitle: "Open the File"); a.addButton(withTitle: "Cancel")
                switch ask(a) { case .alertFirstButtonReturn: return await reopen(l); case .alertSecondButtonReturn: break; default: return }
            }
        }
        guard !isOpening, !isWorking, !isSaving else { say("Wait a moment, something is still being worked out."); return }
        isOpening = true
        // What is open now stays open until the other one could be read
        let r: Result<(sprite: Sprite, stamp: Stamp, missing: Int), any Error>
        do { r = .success(try await apart { try SpriteFile.open(u, rescue: rescue) }) } catch { r = .failure(error) }
        await settle(opening: false)
        isOpening = false
        switch r {
        case .success(let f):
            // Never a match against the file that is left: the one read now takes over as a whole
            guard placeFile(f.sprite, rescue ? nil : Origin(path: u.path, stamp: f.stamp)) else { return }
            if !rescue { drawer.opened(u, f.sprite) }
            if f.missing > 0 { tell("Most of this sprite could be read.", "\(f.missing) part\(f.missing == 1 ? "" : "s") could not be read and \(f.missing == 1 ? "is" : "are") empty. It is a new sprite now; the damaged file was not changed.") }
        case .failure(let e):
            if (e as? Trouble)?.kind == .damaged, !rescue {
                if agree("“\(u.lastPathComponent)” is damaged.", "\(Self.words(e)) The app can try to read the rest of it as a new sprite. The file itself is not changed.", "Read What Is Left") { await open(u, rescue: true) }
            } else { tell("“\(u.lastPathComponent)” could not be opened.", Self.words(e)) }
        }
    }
    private func placeFile(_ s: Sprite, _ o: Origin?) -> Bool {
        guard leave() else { return false }
        do { place(try WorkCopy.new(in: works), Work(sprite: s, origin: o)); return true } catch { tell("The sprite could not be opened.", Self.words(error)); return false }
    }
    /// Has something else changed the file since it was read or written here?
    func lookOutside() { guard page == .work, !isSaving, let o = origin, let was = o.stamp else { isOutdated = false; return }; isOutdated = Stamp(URL(fileURLWithPath: o.path)) != was }
    func readAgain() async {
        guard let o = origin else { return }
        let u = URL(fileURLWithPath: o.path)
        guard FileManager.default.fileExists(atPath: u.path) else { return tell("“\(u.lastPathComponent)” is not there any more.", "It was moved or deleted. The sprite is still here, and stays in the app when you leave it; save it as another file.") }
        if o.isChanged, !agree("Read the file again?", "The sprite here has changes that are not in the file. They stay in the app, on the first page.", "Read It Again") { return }
        await open(u, again: true)
    }

    // MARK: Saving

    enum Saved { case saved, stopped, failed }
    @ObservationIgnored private var saves = 0
    var isSaving: Bool { saves > 0 }
    @ObservationIgnored var askPlace: (String) -> URL? = { _ in nil }
    /// Saves into a file. The sprite can be worked on meanwhile.
    func save(to u: URL, replacing: Bool) async -> Saved {
        guard page == .work, let mine = copy else { return .failed }
        leaveMoving()
        // One save after the other: the second must know the file that the first one made
        while isWorking || isSaving { try? await Task.sleep(for: .milliseconds(10)) }
        // The name was chosen for this sprite, not for one that came meanwhile
        guard page == .work, copy === mine else { tell("“\(u.lastPathComponent)” was not saved.", "Another sprite was opened before it could begin. The one before is kept in the app, on the first page."); return .failed }
        let s = sprite, version = changes, isOwn = origin?.path == u.path
        if s.lost > 0, !isOwn, FileManager.default.fileExists(atPath: u.path), !agree("Replace “\(u.lastPathComponent)” with an incomplete sprite?", "\(s.lost) part\(s.lost == 1 ? "" : "s") of this sprite could not be read earlier and \(s.lost == 1 ? "is" : "are") empty. A new name keeps the older file as it is.", "Replace It", harms: true) { return .stopped }
        let rule: Disk.Rule = replacing ? .replacing : isOwn ? .expected(origin?.stamp) : .fresh
        saves += 1
        let slow = Task { [weak self] in try? await Task.sleep(for: .milliseconds(250)); if !Task.isCancelled { self?.busy = "Saving…" } }
        let r: Result<Stamp, any Error>
        do { r = .success(try await apart { if rule == .replacing { try SpriteFile.mayReplace(u) }; return try SpriteFile.save(s, to: u, rule) }) } catch { r = .failure(error) }
        saves -= 1
        slow.cancel(); if !isWorking { busy = nil }
        guard copy === mine else { return .failed }
        switch r {
        case .success(let stamp):
            origin = Origin(path: u.path, stamp: stamp, isChanged: changes != version)
            isOutdated = false
            keepPiece()
            drawer.opened(u, s)
            say("Saved.")
            return .saved
        case .failure(let e):
            let a = NSAlert(), isOutside = (e as? Trouble)?.kind == .changedOutside
            a.messageText = isOutside ? "“\(u.lastPathComponent)” was changed by something else." : "“\(u.lastPathComponent)” could not be saved."
            a.informativeText = Self.words(e) + (isOutside ? " Saving here would remove those changes." : "\n\nThe sprite is still safe in the app, and the file was not touched.")
            a.addButton(withTitle: "Save as Another File…")
            if isOutside { a.addButton(withTitle: "Replace It").hasDestructiveAction = true }
            a.addButton(withTitle: "Cancel")
            let answer = ask(a)
            if answer == .alertFirstButtonReturn { return await saveAs() }
            if isOutside, answer == .alertSecondButtonReturn { return await save(to: u, replacing: true) }
            return isOutside ? .stopped : .failed
        }
    }
    func save() async -> Saved { if let f = file { return await save(to: f, replacing: false) }; return await saveAs() }
    func saveAs() async -> Saved { guard page == .work, let u = askPlace(name) else { return .stopped }; return await save(to: u, replacing: true) }

    /// Before another sprite comes. What is not in a file is kept in the app; nothing gets lost without a word.
    /// False when something is still going on.
    @discardableResult func leave() -> Bool {
        guard page == .work else { return true }
        if pull != nil { up() }
        leaveMoving(); stopPlaying()
        if isWorking || isSaving { say("Wait a moment, something is still being worked out."); return false }
        let isEmpty = origin == nil && isBlank && changes == 0
        // When the file is gone or has other contents now, this is the only place that still has these dots
        lookOutside()
        if isOutdated { origin?.isChanged = true }
        if isUnsaved, !isEmpty {
            guard keep() else { tell("The sprite cannot be closed now.", "\(keeper.problem ?? "") Its latest changes are only in memory. Save it as a file first, or free some room on the disk."); return false }
            keeper.wait(); keeper.open(nil)
        } else { keeper.discard() }
        copy = nil
        page = .start
        editor = Editor(Sprite(16, 16, Colours.ready[0])); origin = nil; isOutdated = false
        remember()
        return true
    }
    /// Writes everything now, with a small picture for the first page.
    private func keep() -> Bool {
        guard keeper.finish(Work(sprite: sprite, origin: origin)) else { return false }
        copy?.note(sprite, origin, look: Preview.small(sprite))
        return true
    }
    func toStart() {
        Task {
            guard leave() else { return }
            await findLefts()
        }
    }
    @ObservationIgnored private var isQuitting = false
    /// Quitting: the sprite comes back at the next start.
    func quit() -> Bool {
        isQuitting = true
        defer { isQuitting = false }
        drawer.save()
        guard page == .work else { return true }
        if pull != nil { up() }
        leaveMoving()
        stop?.set()
        let end = Date().addingTimeInterval(20)
        while isWorking, Date() < end { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        remember()
        if keep() { return true }
        let a = NSAlert()
        a.messageText = "The latest changes are not on the disk."; a.informativeText = "\(keeper.problem ?? "") If you quit now, they are lost."
        a.addButton(withTitle: "Don’t Quit"); a.addButton(withTitle: "Quit Anyway").hasDestructiveAction = true
        return ask(a) == .alertSecondButtonReturn
    }
}

extension Reel {
    /// Which place is seen after so many milliseconds, and how long it stays.
    func at(_ ms: Double) -> (place: Int, left: Double) {
        let whole = times.reduce(0, +)
        guard whole > 0 else { return (0, 1000) }
        var t = ms.truncatingRemainder(dividingBy: Double(whole))
        for (i, d) in times.enumerated() { if t < Double(d) { return (i, Double(d) - t) }; t -= Double(d) }
        return (0, Double(times[0]))
    }
}
extension Desk {
    /// The next or the last frame, around the ends.
    func step(_ by: Int) { let n = sprite.times.count; guard n > 1 else { return }; go(frame: ((sprite.frame + by) % n + n) % n) }
    func size(by n: Int) {
        guard tool.hasTip else { return }
        if tool == .rubber { drawer.content.rubber = min(max(drawer.content.rubber + n, 1), Limits.brush) } else { if drawer.content.form == .own { drawer.content.form = .square }; drawer.content.size = min(max(drawer.content.size + n, 1), Limits.brush) }
        canvas()?.overlay.needsDisplay = true
    }
}
