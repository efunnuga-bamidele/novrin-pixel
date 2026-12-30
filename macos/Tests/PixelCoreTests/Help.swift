import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import PixelCore

/// Chance that is the same in every run.
struct Dice: RandomNumberGenerator {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
    mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s &* 0x2545_F491_4F6C_DD1D }
    mutating func int(_ r: ClosedRange<Int>) -> Int { Int.random(in: r, using: &self) }
    mutating func chance(_ n: Int) -> Bool { int(1...n) == 1 }
}

/// A folder of its own for one test, gone afterwards.
final class Bed {
    let url: URL
    init() throws { url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("pixel-test-\(UUID().uuidString)", isDirectory: true); try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }
    func file(_ n: String) -> URL { url.appendingPathComponent(n) }
    var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).sorted() }
}
private final class Here {}
/// The app itself, built with the tests; it is its own helper. `PIXEL_PROGRAM=<file>` tries the helper of a packaged app instead.
let host = ReaderHost(ProcessInfo.processInfo.environment["PIXEL_PROGRAM"].map { URL(fileURLWithPath: $0) } ?? Bundle(for: Here.self).bundleURL.deletingLastPathComponent().appendingPathComponent("NovrinPixel"))

/// Spots and runs of numbers from 0 to `top`, as drawn pictures have them.
func cells(_ n: Int, _ top: Int, _ d: inout Dice) -> [UInt16] {
    var o: [UInt16] = []
    while o.count < n { o += Array(repeating: UInt16(d.chance(3) ? 0 : d.int(0...top)), count: min(n - o.count, d.int(1...9))) }
    return o
}
func random(_ d: inout Dice, w: Int? = nil, h: Int? = nil, layers: Int = 3, frames: Int = 4, soft: Bool = true, tiles: Bool = true) -> Sprite {
    let w = w ?? d.int(1...150), h = h ?? d.int(1...150), n = d.int(1...256)
    var seen = Set<Colour>(), list: [Colour] = []
    while list.count < n { let c = Colour(UInt8(d.int(0...255)), UInt8(d.int(0...255)), UInt8(d.int(0...255)), soft && d.chance(4) ? UInt8(d.int(1...254)) : 255); if seen.insert(c).inserted { list.append(c) } }
    var s = Sprite(w, h, Colours("Test", list))
    for _ in 1..<layers { try! s.addLayer() }
    for _ in 1..<frames { try! s.addFrame() }
    for l in 0..<layers { for f in 0..<frames where !d.chance(4) { s.go(layer: l, frame: f); s.set(Sheet.make(w, h, cells(w * h, n, &d))) } }
    for f in 0..<frames { s.setTime(d.int(10...900), f...f) }
    if tiles {
        let tw = d.int(4...20), th = d.int(4...20)
        s.setTiles(TileSet(tw, th, (0..<d.int(1...30)).map { _ in Tile(cells(tw * th, n, &d)) }))
        try! s.addLayer(isTiles: true)
        let (mw, mh) = s.mapSize, count = s.tiles!.tiles.count
        for f in 0..<frames { s.go(frame: f); s.set(Sheet.make(mw, mh, (0..<mw * mh).map { _ in d.chance(3) ? 0 : Place(d.int(1...count), .init(across: d.chance(2), down: d.chance(2), turned: tw == th && d.chance(2))).raw })) }
    }
    if soft { for i in s.layers.indices where d.chance(2) { s.change(layer: i) { $0.strength = d.int(1...100) } } }
    try! s.addPart("walk", 0...min(2, frames - 1), .both)
    s.go(layer: 0, frame: 0)
    return s
}
extension Sprite { func same(_ o: Sprite) -> Bool { Sprite.isSame(self, o) } }

/// The frames of a file as macOS itself reads them: another program's opinion.
func system(_ d: Data) -> (frames: [[UInt32]], w: Int, h: Int, times: [Int])? {
    guard let s = CGImageSourceCreateWithData(d as CFData, nil) else { return nil }
    var frames: [[UInt32]] = [], times: [Int] = [], size = (0, 0)
    for i in 0..<CGImageSourceGetCount(s) {
        guard let g = CGImageSourceCreateImageAtIndex(s, i, nil) else { return nil }
        size = (g.width, g.height)
        // In the space of the picture itself, so nothing is converted; full and clear dots stay exact
        var o = [UInt32](repeating: 0, count: g.width * g.height)
        let space = g.colorSpace?.model == .rgb ? g.colorSpace! : CGColorSpace(name: CGColorSpace.sRGB)!
        let c = CGContext(data: &o, width: g.width, height: g.height, bitsPerComponent: 8, bytesPerRow: g.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setBlendMode(.copy); c.interpolationQuality = .none
        c.draw(g, in: CGRect(x: 0, y: 0, width: g.width, height: g.height))
        frames.append(o)
        let p = CGImageSourceCopyPropertiesAtIndex(s, i, nil) as? [CFString: Any]
        let t = (p?[kCGImagePropertyGIFDictionary] as? [CFString: Any])?[kCGImagePropertyGIFUnclampedDelayTime] ?? (p?[kCGImagePropertyPNGDictionary] as? [CFString: Any])?[kCGImagePropertyAPNGUnclampedDelayTime]
        times.append(Int((((t as? Double) ?? 0) * 1000).rounded()))
    }
    return (frames, size.0, size.1, times)
}
func readAll(_ d: Data) throws -> (head: Head, shots: [Shot]) {
    var h = Head(width: 0, height: 0), s: [Shot] = []
    try Reader.read(d, side: 8_192, start: { h = $0 }) { s.append($0) }
    return (h, s)
}
func larger(_ d: [UInt32], _ w: Int, _ k: Int) -> [UInt32] { let h = d.count / w; return (0..<h * k).flatMap { y in (0..<w * k).map { d[y / k * w + $0 / k] } } }
