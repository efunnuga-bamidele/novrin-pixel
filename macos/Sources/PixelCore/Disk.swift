import Darwin
import Foundation

/// Knows a file again: another one under the same name, or the same one with other contents, is not it.
public struct Stamp: Codable, Equatable, Sendable {
    // Without the disk's number: macOS gives a new one each time a disk is connected
    let number: UInt64, size: Int64, seconds: Int, nanoseconds: Int
    init(_ s: stat) { number = s.st_ino; size = s.st_size; seconds = s.st_mtimespec.tv_sec; nanoseconds = s.st_mtimespec.tv_nsec }
    public init?(_ u: URL) { var s = stat(); guard stat(u.path, &s) == 0 else { return nil }; self.init(s) }
}

/// The few things done to files, each in a way that a crash or another program cannot spoil.
public enum Disk {
    static let partial = ".novrin-pixel-partial-"

    static func open(_ path: String, _ flags: Int32, mode: mode_t = 0o644) throws -> Int32 {
        let f = Darwin.open(path, flags | O_CLOEXEC, mode)
        guard f >= 0 else { throw Trouble.system() }
        return f
    }
    static func write(_ f: Int32, _ d: Data) throws {
        try d.withUnsafeBytes { b in
            var at = 0
            while at < b.count {
                let n = Darwin.write(f, b.baseAddress! + at, min(b.count - at, 1 << 26))
                if n < 0, errno == EINTR { continue }
                if n <= 0 { throw Trouble.system(n < 0 ? errno : ENOSPC) }
                at += n
            }
        }
    }
    static func sync(_ f: Int32) throws { if fcntl(f, F_FULLFSYNC) != 0, fsync(f) != 0 { throw Trouble.system() } }

    /// Reads a plain file whole, never more than `most`.
    public static func read(_ u: URL, most: Int) throws -> (data: Data, stamp: Stamp) {
        // Not waiting for the other end of a pipe
        let f = try open(u.path, O_RDONLY | O_NONBLOCK)
        defer { close(f) }
        var s = stat()
        guard fstat(f, &s) == 0 else { throw Trouble.system() }
        guard s.st_mode & S_IFMT == S_IFREG else { throw Trouble("This is not a file.") }
        guard s.st_size <= most else { throw Trouble("The file is too large.", .tooLarge) }
        var d = Data(count: Int(s.st_size)), at = 0
        let size = d.count
        while at < size {
            let n = d.withUnsafeMutableBytes { Darwin.read(f, $0.baseAddress! + at, min(size - at, 1 << 26)) }
            if n < 0, errno == EINTR { continue }
            if n < 0 { throw Trouble.system() }
            if n == 0 { throw Trouble("The file became shorter while it was read.", .damaged) }
            at += n
        }
        return (d, Stamp(s))
    }

    /// The file itself, also when the name is only a link to it.
    static func real(_ u: URL) -> URL { realpath(u.path, nil).map { h in defer { Darwin.free(h) }; return URL(fileURLWithPath: String(cString: h)) } ?? u }

    /// How a file may take its place.
    public enum Rule: Equatable, Sendable {
        /// Nothing may be there.
        case fresh
        /// The user has agreed to replace whatever is there.
        case replacing
        /// Only the file that was read or written last.
        case expected(Stamp?)
    }
    /// Writes beside the target, checks what arrived on the disk, and swaps it in, in one step.
    @discardableResult public static func save(to target: URL, _ rule: Rule, _ write: (Int32) throws -> Void, check: (URL) throws -> Void) throws -> Stamp {
        let u = real(target), half = u.deletingLastPathComponent().appendingPathComponent(partial + UUID().uuidString)
        func look() throws {
            let now = Stamp(u)
            switch rule {
            case .replacing: break
            case .fresh: if now != nil { throw Trouble("There is something with this name already.", .changedOutside) }
            case .expected(let s): if now != s { throw Trouble(now == nil ? "The file was moved or deleted." : "Something else has changed the file since it was opened.", .changedOutside) }
            }
        }
        try look()
        let f = try open(half.path, O_WRONLY | O_CREAT | O_EXCL)
        do {
            do { try write(f); try sync(f) } catch { close(f); throw error }
            guard close(f) == 0 else { throw Trouble.system() }
            try check(half)
            // Rights and labels of the old file stay
            var s = stat()
            if stat(u.path, &s) == 0 { chmod(half.path, s.st_mode & 0o777); copyfile(u.path, half.path, nil, copyfile_flags_t(COPYFILE_XATTR | COPYFILE_ACL)) }
            guard let stamp = Stamp(half) else { throw Trouble.system() }
            // Once more: writing a large file takes a while
            try look()
            if rule == .fresh {
                if renamex_np(half.path, u.path, UInt32(RENAME_EXCL)) != 0 {
                    guard errno == ENOTSUP || errno == EINVAL, Stamp(u) == nil, rename(half.path, u.path) == 0 else { throw errno == EEXIST ? Trouble("There is something with this name already.", .changedOutside) : Trouble.system() }
                }
            } else { guard rename(half.path, u.path) == 0 else { throw Trouble.system() } }
            let folder = Darwin.open(u.deletingLastPathComponent().path, O_RDONLY | O_CLOEXEC)
            if folder >= 0 { fsync(folder); close(folder) }
            return Stamp(u) ?? stamp
        } catch { unlink(half.path); throw error }
    }
    /// The same for data that stands ready.
    @discardableResult public static func save(_ d: Data, to u: URL, _ rule: Rule) throws -> Stamp {
        try save(to: u, rule, { try write($0, d) }) { guard try read($0, most: d.count).data == d else { throw Trouble("The disk did not keep what was written.") } }
    }
    /// A new folder; when the name is taken, with a number behind it.
    public static func folder(_ name: String, in place: URL) throws -> URL {
        for n in 1...10_000 {
            let u = place.appendingPathComponent(n == 1 ? name : "\(name) \(n)", isDirectory: true)
            if mkdir(u.path, 0o755) == 0 { return u }
            guard errno == EEXIST else { throw Trouble.system() }
        }
        throw Trouble("There are too many folders with this name.")
    }
    static func free(_ u: URL) -> Int? { var s = statfs(); return statfs(u.path, &s) == 0 ? Int(s.f_bavail) * Int(s.f_bsize) : nil }
}

/// Does something with files on a thread of its own.
/// `Task.detached` has only as many threads as the Mac has cores: a few files on a server that does not answer would hold up everything else, also the safety copies.
public func apart<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { (c: CheckedContinuation<T, any Error>) in
        let t = Thread { c.resume(with: autoreleasepool { Result { try body() } }) }
        t.stackSize = 8 << 20
        t.qualityOfService = .userInitiated
        t.start()
    }
}
