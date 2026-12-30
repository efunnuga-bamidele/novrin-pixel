import Darwin
import Foundation

/// Something the user is told, in plain words.
public struct Trouble: Error, Equatable, LocalizedError, Sendable {
    public enum Kind: Sendable { case plain, damaged, newer, changedOutside, tooLarge, stopped }
    public let text: String, kind: Kind
    public init(_ text: String, _ kind: Kind = .plain) { self.text = text; self.kind = kind }
    public var errorDescription: String? { text }
    static let damaged = Trouble("The file is damaged or not complete.", .damaged)
    public static let stopped = Trouble("Stopped.", .stopped)
    static func system(_ code: Int32 = errno) -> Trouble {
        switch code {
        case ENOSPC, EDQUOT: Trouble("The disk is full.")
        case EACCES, EPERM: Trouble("macOS does not allow it there.")
        case EROFS: Trouble("This disk can only be read.")
        case ENAMETOOLONG: Trouble("The name is too long.")
        case ENOENT, ENOTDIR: Trouble("It is not there any more.")
        case EDEADLK: Trouble("It is only in iCloud. Download it in the Finder first.")
        case EIO, ENXIO, ENODEV, ESTALE, ETIMEDOUT: Trouble("The disk does not answer or has a fault.")
        default: Trouble(String(cString: strerror(code)) + ".")
        }
    }
}

public enum Limits {
    public static let side = 1_024, layers = 100, frames = 2_000, cels = 20_000, colours = 256, tiles = 4_095, parts = 200
    public static let tile = 4...128, times = 10...60_000, brush = 64
    public static let name = 100
    /// Files from outside.
    public static let importBytes = 100 << 20, sheetSide = 8_192, work = 1_000_000_000
    public static let outSide = 16_384
    /// Own files. Larger than anything the limits above allow with the memory of today's Macs.
    static let fileBytes = 16 << 30, infoBytes = 64 << 20
    static func name(_ s: String) -> String { String(s.map { $0.isNewline ? " " : $0 }.prefix(name)) }
    /// How much memory the dots may take before nothing more can be added.
    public static let memory = Int(clamping: ProcessInfo.processInfo.physicalMemory) / 2
}

/// One colour as it stands in a file: four numbers from 0 to 255. The strength is not multiplied into the others.
public struct Colour: Hashable, Sendable, Codable {
    /// Red in the lowest byte, then green, blue and strength.
    public var bits: UInt32
    public init(bits: UInt32) { self.bits = bits }
    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8 = 255) { bits = UInt32(r) | UInt32(g) << 8 | UInt32(b) << 16 | UInt32(a) << 24 }
    public init(hex: UInt32) { self.init(UInt8(truncatingIfNeeded: hex >> 16), UInt8(truncatingIfNeeded: hex >> 8), UInt8(truncatingIfNeeded: hex)) }
    public var r: UInt8 { UInt8(truncatingIfNeeded: bits) }
    public var g: UInt8 { UInt8(truncatingIfNeeded: bits >> 8) }
    public var b: UInt8 { UInt8(truncatingIfNeeded: bits >> 16) }
    public var a: UInt8 { UInt8(truncatingIfNeeded: bits >> 24) }
    public static let clear = Colour(bits: 0), black = Colour(0, 0, 0), white = Colour(255, 255, 255)
    /// `8A2BE2`, with the strength behind it when it is not full.
    public var hex: String { let s = [r, g, b].map(Self.two).joined(); return a == 255 ? s : s + Self.two(a) }
    private static func two(_ v: UInt8) -> String { let s = String(v, radix: 16, uppercase: true); return s.count < 2 ? "0" + s : s }
    /// `#8A2BE2`, `8a2be2`, `8A2BE2FF` or `f0c`.
    public init?(text: String) {
        var t = text.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("#") { t.removeFirst() }
        if t.count == 3 { t = t.map { "\($0)\($0)" }.joined() }
        guard t.count == 6 || t.count == 8, t.allSatisfy({ $0.isASCII && $0.isHexDigit }), let v = UInt32(t, radix: 16) else { return nil }
        if t.count == 6 { self.init(hex: v) } else { self.init(UInt8(v >> 24), UInt8(v >> 16 & 255), UInt8(v >> 8 & 255), UInt8(v & 255)) }
    }
    public init(from d: any Decoder) throws { bits = try d.singleValueContainer().decode(UInt32.self) }
    public func encode(to e: any Encoder) throws { var c = e.singleValueContainer(); try c.encode(bits) }

    /// The place in OKLab, where equal distances look equal, and the strength.
    public var lab: SIMD4<Float> {
        let r = Self.curve[Int(r)], g = Self.curve[Int(g)], b = Self.curve[Int(b)]
        let l = cbrtf(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b), m = cbrtf(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b), s = cbrtf(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return SIMD4(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s, 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s, 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s, Float(a) / 255)
    }
    static let curve: [Float] = (0...255).map { let v = Float($0) / 255; return v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4) }
    init(lab p: SIMD4<Float>) {
        let l = p.x + 0.3963377774 * p.y + 0.2158037573 * p.z, m = p.x - 0.1055613458 * p.y - 0.0638541728 * p.z, s = p.x - 0.0894841775 * p.y - 1.2914855480 * p.z
        let l3 = l * l * l, m3 = m * m * m, s3 = s * s * s
        func byte(_ v: Float) -> UInt8 { let v = min(max(v, 0), 1); return UInt8(min(max((v <= 0.0031308 ? v * 12.92 : 1.055 * powf(v, 1 / 2.4) - 0.055) * 255 + 0.5, 0), 255)) }
        self.init(byte(4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3), byte(-1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3), byte(-0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3), UInt8(min(max(p.w * 255 + 0.5, 1), 255)))
    }
    public var hsb: (h: Double, s: Double, b: Double) {
        let r = Double(r) / 255, g = Double(g) / 255, b = Double(b) / 255, top = max(r, g, b), low = min(r, g, b), d = top - low
        var h = 0.0
        if d > 0 { h = top == r ? (g - b) / d : top == g ? 2 + (b - r) / d : 4 + (r - g) / d; h /= 6; if h < 0 { h += 1 } }
        return (h, top == 0 ? 0 : d / top, top)
    }
    public init(h: Double, s: Double, b: Double, a: UInt8 = 255) {
        let x = (h - h.rounded(.down)) * 6, i = Int(x) % 6, f = x - x.rounded(.down), p = b * (1 - s), q = b * (1 - s * f), t = b * (1 - s * (1 - f))
        let (r, g, u) = [(b, t, p), (q, b, p), (p, b, t), (p, q, b), (t, p, b), (b, p, q)][i]
        func byte(_ v: Double) -> UInt8 { UInt8(min(max(v * 255 + 0.5, 0), 255)) }
        self.init(byte(r), byte(g), byte(u), a)
    }
}

/// A place on the canvas, in whole dots.
public struct Dot: Hashable, Sendable, Codable {
    public var x: Int, y: Int
    public init(_ x: Int, _ y: Int) { self.x = x; self.y = y }
    static func + (a: Dot, b: Dot) -> Dot { Dot(a.x + b.x, a.y + b.y) }
    static func - (a: Dot, b: Dot) -> Dot { Dot(a.x - b.x, a.y - b.y) }
}

/// Dots from `x0`, `y0` up to, but not with, `x1`, `y1`.
public struct Box: Hashable, Sendable, Codable {
    public var x0: Int, y0: Int, x1: Int, y1: Int
    public init(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) { (self.x0, self.y0, self.x1, self.y1) = (x0, y0, x1, y1) }
    /// The box that has both dots in it.
    public init(_ a: Dot, _ b: Dot) { self.init(min(a.x, b.x), min(a.y, b.y), max(a.x, b.x) + 1, max(a.y, b.y) + 1) }
    public static let none = Box(0, 0, 0, 0)
    public var width: Int { max(0, x1 - x0) }
    public var height: Int { max(0, y1 - y0) }
    public var isEmpty: Bool { x1 <= x0 || y1 <= y0 }
    public func contains(_ p: Dot) -> Bool { p.x >= x0 && p.x < x1 && p.y >= y0 && p.y < y1 }
    public func meet(_ o: Box) -> Box { let b = Box(max(x0, o.x0), max(y0, o.y0), min(x1, o.x1), min(y1, o.y1)); return b.isEmpty ? .none : b }
    public func join(_ o: Box) -> Box { isEmpty ? o : o.isEmpty ? self : Box(min(x0, o.x0), min(y0, o.y0), max(x1, o.x1), max(y1, o.y1)) }
}

/// Yes or no, for any thread.
public final class Flag: @unchecked Sendable {
    private let turn = NSLock()
    private var on = false
    public init() {}
    public var isSet: Bool { turn.withLock { on } }
    public func set() { turn.withLock { on = true } }
}

/// Numbers that are never given twice while the app runs.
enum Number {
    private static let turn = NSLock()
    nonisolated(unsafe) private static var last: UInt64 = 0
    static func next() -> UInt64 { turn.withLock { last += 1; return last } }
}

/// Does `body` for each number on all cores. The first error ends it.
func everywhere(_ n: Int, _ body: @Sendable (Int) throws -> Void) throws {
    if n < 2 { for i in 0..<n { try body(i) }; return }
    final class Fault: @unchecked Sendable { let turn = NSLock(); var error: (any Error)? }
    let fault = Fault()
    DispatchQueue.concurrentPerform(iterations: n) { i in
        if fault.turn.withLock({ fault.error != nil }) { return }
        do { try autoreleasepool { try body(i) } } catch { fault.turn.withLock { if fault.error == nil { fault.error = error } } }
    }
    if let e = fault.error { throw e }
}
/// Results from many cores, each at its own place.
final class Slots<T: Sendable>: @unchecked Sendable {
    private let turn = NSLock()
    private var all: [T?]
    init(_ n: Int) { all = Array(repeating: nil, count: n) }
    func put(_ i: Int, _ v: T) { turn.withLock { all[i] = v } }
    func take() -> [T] { turn.withLock { all.map { $0! } } }
}
