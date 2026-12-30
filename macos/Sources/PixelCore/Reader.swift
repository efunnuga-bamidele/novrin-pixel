import Darwin
import Foundation

/// How a sprite sheet is cut: the size of one frame, the edge around all, and the gap between them.
public struct Cutting: Equatable, Sendable, Codable {
    public var width: Int, height: Int, edge = 0, gap = 0
    public init(_ w: Int, _ h: Int, edge: Int = 0, gap: Int = 0) { width = w; height = h; self.edge = edge; self.gap = gap }
    /// How many whole frames fit.
    public func count(_ w: Int, _ h: Int) -> (across: Int, down: Int) {
        guard width > 0, height > 0, edge >= 0, gap >= 0 else { return (0, 0) }
        return (max(0, (w - 2 * edge + gap) / (width + gap)), max(0, (h - 2 * edge + gap) / (height + gap)))
    }
}
/// What a picture file holds, found out before it is taken in.
public struct Look: Sendable, Codable {
    public var head: Head, times: [Int]
    /// Different colours, clear not counted; more than 65,536 are not counted further.
    public var colours: Int
    /// A smaller view of the first frame: every `step`th dot.
    public var step: Int
    public var isAnimation: Bool { times.count > 1 }
}

/// What the app and its helper say to each other: a letter, a length, and that many bytes.
enum Wire {
    struct Order: Codable { var cutting: Cutting?, reduction: Reduction?, isLook = false }
    struct End: Codable { var width: Int, height: Int, colours: [Colour], frames: Int }
    static let end = UInt8(ascii: "E"), trouble = UInt8(ascii: "T"), order = UInt8(ascii: "O"), data = UInt8(ascii: "D"), frame = UInt8(ascii: "F"), view = UInt8(ascii: "V")
    static func head(_ kind: UInt8, _ count: Int) -> Data { var d = Data([kind]); for k in 0..<8 { d.append(UInt8(truncatingIfNeeded: count >> (8 * k))) }; return d }
    static func count(_ d: Data) -> Int { d.dropFirst().reversed().reduce(0) { $0 << 8 | Int($1) } }
}

/// The helper: the app started with `--reader`, locked in by macOS. It gets the contents of one file through a pipe and gives back what is in it.
public enum Reader {
    public static let word = "--reader"
    static let helper = "NovrinPixelReader"

    static func read(_ d: Data, side: Int, start: (Head) throws -> Void, _ each: (Shot) throws -> Void) throws {
        if d.starts(with: PNG.mark) { try PNG.read(d, side: side, frames: Limits.frames, start: start, each) } else if d.starts(with: Data("GIF8".utf8)) { try GIF.read(d, side: side, frames: Limits.frames, start: start, each) } else { throw Trouble("This is not a PNG or GIF picture.") }
    }
    static func look(_ d: Data) throws -> (Look, [UInt32]) {
        var head = Head(width: 0, height: 0), times: [Int] = [], c = Counter(), view: [UInt32] = [], step = 1
        try read(d, side: Limits.sheetSide, start: { head = $0 }) { s in
            if times.isEmpty {
                step = max(1, (max(head.width, head.height) + 1_023) / 1_024)
                for y in stride(from: 0, to: head.height, by: step) { for x in stride(from: 0, to: head.width, by: step) { view.append(s.dots[y * head.width + x]) } }
            }
            times.append(s.time); c.add(s.dots)
        }
        return (Look(head: head, times: times, colours: c.isOver ? Counter.most + 1 : c.count, step: step), view)
    }
    /// Reads twice when the colours have to be known before the first dot can get its number.
    static func take(_ d: Data, _ o: Wire.Order, _ each: (Int, [UInt16]) throws -> Void) throws -> Wire.End {
        var c = Counter(), head = Head(width: 0, height: 0)
        try read(d, side: Limits.sheetSide, start: { head = $0 }) { c.add($0.dots) }
        let list: [Colour], dots: Bool
        if case .these(let l)? = o.reduction?.aim { list = l; dots = o.reduction!.hasDots } else if case .new(let n)? = o.reduction?.aim { list = c.reduced(to: min(max(n, 1), Limits.colours)); dots = o.reduction!.hasDots } else {
            guard let p = c.palette else { throw Trouble("It has more than \(Limits.colours) colours.") }
            list = p; dots = false
        }
        var m = Matcher(list, hasDots: dots), n = 0
        let w = o.cutting?.width ?? head.width, h = o.cutting?.height ?? head.height
        guard (1...Limits.side).contains(w), (1...Limits.side).contains(h) else { throw Trouble("A canvas has at most \(Limits.side) dots on a side.") }
        try read(d, side: Limits.sheetSide, start: { _ in }) { s in
            guard let k = o.cutting else { n += 1; return try each(s.time, m.numbers(s.dots, w)) }
            // Only the first picture of a file is cut
            guard n == 0 else { return }
            let (across, down) = k.count(head.width, head.height)
            guard across * down > 0 else { throw Trouble("Not even one frame of this size fits.") }
            var empty = 0
            for i in 0..<across * down {
                let x0 = k.edge + i % across * (w + k.gap), y0 = k.edge + i / across * (h + k.gap)
                let c = (0..<h).flatMap { s.dots[(y0 + $0) * head.width + x0..<(y0 + $0) * head.width + x0 + w] }
                // Empty places at the end are filling; between frames they are frames
                if c.allSatisfy({ $0 == 0 }) { empty += 1; continue }
                while empty > 0 { empty -= 1; n += 1; try each(100, Array(repeating: 0, count: w * h)) }
                n += 1
                guard n <= Limits.tiles else { throw Trouble("This would make more than \(Limits.tiles) pieces.") }
                try each(100, m.numbers(c, w))
            }
            if n == 0 { n = 1; try each(100, Array(repeating: 0, count: w * h)) }
        }
        return Wire.End(width: w, height: h, colours: list.isEmpty ? [.black] : list, frames: n)
    }

    public static func serve() -> Never {
        let parent = getppid()
        // Ends with the app, also in the middle of a file
        let watch = Thread { while true { sleep(1); if getppid() != parent { _exit(0) } } }
        watch.stackSize = 1 << 19
        watch.start()
        // What frameworks print must not get into the answers
        let out = dup(STDOUT_FILENO)
        dup2(open("/dev/null", O_WRONLY), STDOUT_FILENO)
        dup2(open("/dev/null", O_WRONLY), STDERR_FILENO)
        func put(_ d: Data) { d.withUnsafeBytes { p in var at = 0; while at < p.count { let n = write(out, p.baseAddress! + at, p.count - at); if n <= 0 { if n < 0, errno == EINTR { continue }; _exit(0) }; at += n } } }
        func say(_ k: UInt8, _ d: Data) { put(Wire.head(k, d.count)); put(d) }
        func take(_ want: UInt8) -> Data {
            func get(_ n: Int) -> Data { var d = Data(count: n), at = 0; while at < n { let k = d.withUnsafeMutableBytes { Darwin.read(STDIN_FILENO, $0.baseAddress! + at, n - at) }; if k < 0, errno == EINTR { continue }; if k <= 0 { _exit(0) }; at += k }; return d }
            let h = get(9)
            guard h[0] == want else { _exit(2) }
            return get(Wire.count(h))
        }
        guard let o = try? JSONDecoder().decode(Wire.Order.self, from: take(Wire.order)) else { _exit(2) }
        let d = take(Wire.data)
        do {
            if o.isLook {
                let (l, v) = try look(d)
                say(Wire.view, v.withUnsafeBytes { Data($0) })
                say(Wire.end, try JSONEncoder().encode(l))
            } else {
                let e = try Reader.take(d, o) { t, c in say(Wire.frame, withUnsafeBytes(of: UInt32(t)) { Data($0) } + c.withUnsafeBytes { Data($0) }) }
                say(Wire.end, try JSONEncoder().encode(e))
            }
        } catch { say(Wire.trouble, Data(((error as? Trouble)?.text ?? Trouble.damaged.text).utf8)) }
        _exit(0)
    }
}

/// The packaged app has the helper as a second program in `Contents/Helpers`.
public func readerProgram(of app: Bundle = .main) -> URL {
    let own = app.bundleURL.appendingPathComponent("Contents/Helpers/\(Reader.helper)")
    return FileManager.default.isExecutableFile(atPath: own.path) ? own : app.executableURL!
}

/// Starts the helper for one file, checks what it says, and ends it when it takes too long.
public struct ReaderHost: Sendable {
    let program: URL
    var patience = 60.0, memory: UInt64 = 2 << 30
    public init(_ p: URL = readerProgram()) { program = p }

    private static let sandbox = "/usr/bin/sandbox-exec"
    /// The helper needs nothing but its own program, the libraries of macOS, and its two pipes.
    static func rules(_ program: String) -> String {
        let q = "\"" + program.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        return """
        (version 1)(deny default)
        (allow process-exec (literal \(q)))
        (allow file-read-metadata)
        (allow file-read* (literal \(q)) (literal "/") (subpath "/usr/lib") (subpath "/usr/share") (subpath "/System") (subpath "/Library/Apple") (subpath "/private/var/db/dyld") (subpath "/private/var/db/timezone") (literal "/dev/null") (literal "/dev/random") (literal "/dev/urandom"))
        (deny file-read-data (subpath "/System/Volumes/Data") (subpath "/Users") (subpath "/Volumes"))
        (allow file-read-data (literal \(q)))
        (allow file-write-data (literal "/dev/null"))
        (allow sysctl-read)
        """
    }

    /// What is in the file, with a small view of its first frame.
    public func look(_ d: Data, stop: Flag? = nil) throws -> (look: Look, view: [UInt32]) {
        var view = Data()
        let e = try run(d, Wire.Order(isLook: true), stop) { k, d in guard k == Wire.view, view.isEmpty else { throw Trouble.damaged }; view = d }
        guard let l = try? JSONDecoder().decode(Look.self, from: e), (1...Limits.sheetSide).contains(l.head.width), (1...Limits.sheetSide).contains(l.head.height), (1...Limits.frames).contains(l.times.count), l.times.allSatisfy({ $0 >= 0 }), l.colours >= 0, l.head.notes.count < 9, l.head.notes.allSatisfy({ $0.count < 400 }), (1...8).contains(l.step),
              case let w = (l.head.width + l.step - 1) / l.step, case let h = (l.head.height + l.step - 1) / l.step, view.count == w * h * 4 else { throw Trouble.damaged }
        return (l, view.withUnsafeBytes { b in (0..<w * h).map { b.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self) } })
    }
    /// The frames as sheets with their palette. Without `reduction` the file must have at most 256 colours.
    public func take(_ d: Data, cutting: Cutting? = nil, reduction: Reduction? = nil, size: (w: Int, h: Int), stop: Flag? = nil) throws -> Taken {
        let (w, h) = cutting.map { ($0.width, $0.height) } ?? size
        guard (1...Limits.side).contains(w), (1...Limits.side).contains(h) else { throw Trouble("A canvas has 1 to \(Limits.side) dots on a side.") }
        var sheets: [Sheet?] = [], times: [Int] = [], last: [UInt16] = [], top: UInt16 = 0
        let e = try run(d, Wire.Order(cutting: cutting, reduction: reduction), stop) { k, d in
            guard k == Wire.frame, d.count == 4 + w * h * 2, sheets.count < Limits.tiles else { throw Trouble.damaged }
            let t = d.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: 0, as: UInt32.self)) }
            let c = d.withUnsafeBytes { b in [UInt16](unsafeUninitializedCapacity: w * h) { o, n in memcpy(o.baseAddress!, b.baseAddress! + 4, w * h * 2); n = w * h } }
            top = max(top, c.max()!)
            // Frames that are the same share one picture
            if !sheets.isEmpty, c == last { sheets.append(sheets.last!) } else { sheets.append(Sheet.make(w, h, c, like: sheets.last ?? nil)); last = c }
            times.append(min(max(t, Limits.times.lowerBound), Limits.times.upperBound))
            if Block.living > Limits.memory { throw Trouble("This picture needs more memory than this Mac has.", .tooLarge) }
        }
        guard let i = try? JSONDecoder().decode(Wire.End.self, from: e), i.width == w, i.height == h, i.frames == sheets.count, !sheets.isEmpty, (1...Limits.colours).contains(i.colours.count), i.colours.allSatisfy({ $0.a > 0 }), Int(top) <= i.colours.count else { throw Trouble.damaged }
        return Taken(width: w, height: h, colours: i.colours, sheets: sheets, times: times)
    }

    private func run(_ file: Data, _ o: Wire.Order, _ stop: Flag?, _ each: (UInt8, Data) throws -> Void) throws -> Data {
        guard let real = realpath(program.path, nil).map({ h in defer { free(h) }; return String(cString: h) }) else { throw Trouble("The app was moved or deleted. Quit it and open it again.") }
        guard FileManager.default.isExecutableFile(atPath: Self.sandbox) else { throw Trouble("This macOS has no way to lock the reader in, so nothing is read.") }
        let p = Process(), i = Pipe(), a = Pipe()
        p.executableURL = URL(fileURLWithPath: Self.sandbox)
        p.arguments = ["-p", Self.rules(real), real, Reader.word]
        p.environment = ["PATH": "/usr/bin:/bin"]
        p.currentDirectoryURL = URL(fileURLWithPath: "/")
        p.standardInput = i; p.standardOutput = a; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { throw Trouble("The part of the app that reads pictures does not start. Quit the app and open it again.") }
        let input = i.fileHandleForWriting.fileDescriptor, output = a.fileHandleForReading.fileDescriptor
        for f in [input, output] { _ = fcntl(f, F_SETFL, fcntl(f, F_GETFL) | O_NONBLOCK) }
        _ = fcntl(input, F_SETNOSIGPIPE, 1)
        try? a.fileHandleForWriting.close()
        defer {
            if p.isRunning { kill(p.processIdentifier, SIGKILL) }
            try? i.fileHandleForWriting.close(); try? a.fileHandleForReading.close()
        }
        let begin = ProcessInfo.processInfo.systemUptime, slow = Trouble("Reading this picture takes too long, so it was stopped.", .tooLarge), fell = Trouble("The picture could not be read. It may be damaged.", .damaged)
        func wait(_ f: Int32, _ e: Int32) throws {
            while true {
                if stop?.isSet == true { throw Trouble.stopped }
                var q = pollfd(fd: f, events: Int16(e), revents: 0)
                if poll(&q, 1, 50) > 0 { return }
                if ProcessInfo.processInfo.systemUptime - begin > patience { throw slow }
                var r = rusage_info_v2()
                let ok = withUnsafeMutablePointer(to: &r) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(p.processIdentifier, RUSAGE_INFO_V2, $0) } }
                if ok == 0, r.ri_phys_footprint > memory { throw Trouble("Reading this picture needs too much memory, so it was stopped.", .tooLarge) }
            }
        }
        func send(_ d: Data) throws {
            try d.withUnsafeBytes { b in
                var at = 0
                while at < b.count {
                    let n = write(input, b.baseAddress! + at, min(b.count - at, 1 << 20))
                    if n > 0 { at += n } else if errno == EAGAIN { try wait(input, POLLOUT) } else if errno != EINTR { throw fell }
                }
            }
        }
        func get(_ n: Int) throws -> Data {
            var d = Data(count: n), at = 0
            while at < n {
                let k = d.withUnsafeMutableBytes { read(output, $0.baseAddress! + at, n - at) }
                if k > 0 { at += k } else if k < 0, errno == EAGAIN { try wait(output, POLLIN) } else if k == 0 || errno != EINTR { throw fell }
            }
            return d
        }
        let text = try JSONEncoder().encode(o)
        try send(Wire.head(Wire.order, text.count) + text)
        try send(Wire.head(Wire.data, file.count))
        try send(file)
        while true {
            if stop?.isSet == true { throw Trouble.stopped }
            if ProcessInfo.processInfo.systemUptime - begin > patience { throw slow }
            let h = try get(9), n = Wire.count(h)
            // The largest answer is a view of 1,024 × 1,024 dots
            guard n >= 0, n <= 8 << 20 else { throw fell }
            let d = try get(n)
            switch h[0] {
            case Wire.end: return d
            case Wire.trouble: throw Trouble(String(String(decoding: d, as: UTF8.self).prefix(300)))
            default: try autoreleasepool { try each(h[0], d) }
            }
        }
    }
}

/// Pictures that came in, not yet part of a sprite.
public struct Taken: Sendable {
    public let width: Int, height: Int, colours: [Colour]
    let sheets: [Sheet?], times: [Int]
    public var count: Int { sheets.count }

    public func sprite(_ name: String) throws -> Sprite {
        guard sheets.count <= Limits.frames else { throw Trouble("A sprite has room for \(Limits.frames.formatted()) frames.") }
        return Sprite(width: width, height: height, colours: Colours(name, colours), layers: [Layer(id: 1, name: "Layer 1")], times: times, cels: [sheets])
    }
    /// The same dots with the numbers of another palette. New colours are added as long as there is room; `changed` says how many had to become the closest one.
    static func fit(_ from: [Colour], into c: Colours) -> (colours: Colours, table: [UInt16], added: Int, changed: Int) {
        var c = c, table: [UInt16] = [0], added = 0, changed = 0
        for k in from {
            if let e = c.exact(k) { table.append(e) } else if c.list.count < Limits.colours { c.list.append(k); added += 1; table.append(UInt16(c.list.count)) } else { changed += 1; table.append(c.closest(k)) }
        }
        return (c, table, added, changed)
    }
}
extension Sprite {
    public enum Into: Sendable, Equatable { case frames, layer, tiles }
    /// Puts pictures into this sprite. Gives back how many colours were added, and how many had to change because the palette is full.
    @discardableResult public mutating func add(_ t: Taken, _ into: Into, name: String) throws -> (added: Int, changed: Int) {
        let f = Taken.fit(t.colours, into: colours)
        func cells(_ s: Sheet?) -> [UInt16] { s?.flat().map { f.table[Int($0)] } ?? Array(repeating: 0, count: t.width * t.height) }
        if into == .tiles {
            guard Limits.tile.contains(t.width), Limits.tile.contains(t.height) else { throw Trouble("Tiles have \(Limits.tile.lowerBound) to \(Limits.tile.upperBound) dots on a side.") }
            if let s = tiles, s.width != t.width || s.height != t.height, !s.tiles.isEmpty { throw Trouble("The tiles of this sprite have \(s.width) × \(s.height) dots, the new ones \(t.width) × \(t.height).") }
            let new = t.sheets.map { Tile(cells($0)) }, old = tiles?.width == t.width && tiles?.height == t.height ? tiles!.tiles : []
            guard old.count + new.count <= Limits.tiles else { throw Trouble("A tile set has room for \(Limits.tiles) tiles.") }
            tiles = TileSet(t.width, t.height, old + new); colours = f.colours
            return (f.added, f.changed)
        }
        guard t.width <= width, t.height <= height else { throw Trouble("The picture has \(t.width) × \(t.height) dots and is larger than the canvas. Make the canvas larger first, or open the picture as a new sprite.") }
        // Smaller pictures stand in the middle
        let x0 = (width - t.width) / 2, y0 = (height - t.height) / 2, isWhole = t.width == width && t.height == height
        let w = width, h = height
        var last: (from: Sheet?, to: Sheet?)?
        let sheets = t.sheets.map { s -> Sheet? in
            guard let s else { return nil }
            if let last, last.from === s { return last.to }
            let c = cells(s)
            var o = isWhole ? c : [UInt16](repeating: 0, count: w * h)
            if !isWhole { for y in 0..<t.height { o.replaceSubrange((y0 + y) * w + x0..<(y0 + y) * w + x0 + t.width, with: c[y * t.width..<(y + 1) * t.width]) } }
            let r = Sheet.make(w, h, o, like: last?.to)
            last = (s, r)
            return r
        }
        var s = self
        switch into {
        case .layer:
            // One picture stands in all frames; an animation begins at the first frame and may add frames at the end
            let more = max(0, sheets.count - s.times.count)
            if more > 0 {
                guard s.times.count + more <= Limits.frames, s.times.count > 0, (s.layers.count + 1) * (s.times.count + more) <= Limits.cels else { throw Trouble("The animation has more frames than there is room for.") }
                s.insert(at: s.times.count, Array(t.times.suffix(more)), s.cels.map { _ in Array(repeating: nil, count: more) }, grows: false)
            }
            try s.addLayer(name)
            for i in s.times.indices { s.cels[s.layer][i] = sheets.count == 1 ? sheets[0] : i < sheets.count ? sheets[i] : nil }
        case .frames, .tiles:
            guard !s.current.isTiles else { throw Trouble("Choose a layer of dots first; this one is made of tiles.") }
            guard s.times.count + sheets.count <= Limits.frames, s.layers.count * (s.times.count + sheets.count) <= Limits.cels else { throw Trouble("There is no room for so many frames.") }
            let at = s.frame + 1, l = s.layer
            s.insert(at: at, t.times, s.cels.indices.map { $0 == l ? sheets : Array(repeating: nil, count: sheets.count) }, grows: false)
            s.go(frame: at)
        }
        s.colours = f.colours
        self = s
        return (f.added, f.changed)
    }
    /// The same for a piece from the clipboard, given in colours.
    public mutating func numbers(_ dots: [UInt32]) -> (cells: [UInt16], added: Int, changed: Int) {
        var c = Counter()
        c.add(dots)
        // With very many colours each takes the closest, without filling the palette first
        if c.isOver || c.count > Limits.colours {
            var m = Matcher(colours.list)
            return (dots.map { m.number($0, 0, 0) }, 0, c.count)
        }
        let list = c.order.map { Colour(bits: $0) }, f = Taken.fit(list, into: colours), t = Dictionary(uniqueKeysWithValues: zip(list.map(\.bits), f.table.dropFirst()))
        colours = f.colours
        return (dots.map { $0 >> 24 == 0 ? 0 : t[$0]! }, f.added, f.changed)
    }
}
