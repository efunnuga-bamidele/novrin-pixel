import Foundation

/// The palette of a sprite. Dot number n shows colour n - 1; 0 is clear.
public struct Colours: Equatable, Sendable, Codable {
    public var name: String
    public var list: [Colour]
    public init(_ name: String, _ list: [Colour]) { self.name = Limits.name(name); self.list = list }

    public subscript(_ v: UInt16) -> Colour { v == 0 || Int(v) > list.count ? .clear : list[Int(v) - 1] }
    /// The number of exactly this colour. All clear colours are the same.
    public func exact(_ c: Colour) -> UInt16? { c.a == 0 ? 0 : list.firstIndex(of: c).map { UInt16($0 + 1) } }
    public func closest(_ c: Colour, without: Set<UInt16> = []) -> UInt16 {
        if c.a == 0 { return 0 }
        if let e = exact(c), !without.contains(e) { return e }
        let p = c.lab
        var best: UInt16 = 0, least = Float.infinity
        for (i, k) in list.enumerated() where !without.contains(UInt16(i + 1)) { let d = Self.distance(p, k.lab); if d < least { least = d; best = UInt16(i + 1) } }
        return best
    }
    static func distance(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> Float { let d = a - b; return d.x * d.x + d.y * d.y + d.z * d.z + d.w * d.w * 0.5 }

    /// Steps between two colours, both ends included.
    public static func steps(_ a: Colour, _ b: Colour, _ n: Int) -> [Colour] {
        guard n > 2 else { return Array([a, b].prefix(max(n, 1))) }
        let p = a.lab, q = b.lab
        return [a] + (1..<n - 1).map { Colour(lab: p + (q - p) * (Float($0) / Float(n - 1))) } + [b]
    }

    /// A row from dark to light whose dark end leans to blue and whose light end leans to yellow, as light does.
    private static func row(_ hue: Double, _ n: Int, strength: Double = 0.7, dark: Double = 0.22, light: Double = 0.97, lean: Double = 0.09) -> [Colour] {
        (0..<n).map { i in
            let t = Double(i) / Double(max(n - 1, 1))
            // The short way round to blue (0.66) and to yellow (0.14)
            func toward(_ aim: Double) -> Double { var d = aim - hue; if d > 0.5 { d -= 1 }; if d < -0.5 { d += 1 }; return max(-1, min(1, d / 0.2)) }
            let h = hue + (t < 0.5 ? toward(0.66) * lean * (1 - 2 * t) : toward(0.14) * lean * (2 * t - 1))
            return Colour(h: h, s: strength * (1.12 - 0.72 * t * t), b: dark + (light - dark) * pow(t, 0.85))
        }
    }
    /// Made for this app from rows; none of them is the palette of a game, a computer or a website.
    public static let ready: [Colours] = [
        Colours("Novrin 32", [Colour(hex: 0x14101F)] + row(0.68, 4, strength: 0.16, dark: 0.3, light: 0.99) + row(0.02, 5) + row(0.08, 5, strength: 0.62) + row(0.34, 5, strength: 0.6) + row(0.55, 6, strength: 0.72) + row(0.82, 6, strength: 0.56)),
        Colours("Novrin 16", [Colour(hex: 0x17121F), Colour(hex: 0x4B4763), Colour(hex: 0x9C98B3), Colour(hex: 0xF7F3EA)] + row(0.99, 4) + row(0.31, 4, strength: 0.62) + row(0.58, 4, strength: 0.7)),
        Colours("Harbour 8", [0x101B2B, 0x24435C, 0x3E7C8C, 0x86BFB0, 0xEFE9CF, 0xE8A65B, 0xC2553F, 0x6B2A3A].map { Colour(hex: $0) }),
        Colours("Meadow 12", row(0.29, 6, strength: 0.66, dark: 0.2) + row(0.1, 6, strength: 0.58, dark: 0.24)),
        Colours("Ember 8", row(0.03, 8, strength: 0.86, dark: 0.13, light: 1, lean: 0.12)),
        Colours("Night Garden 24", row(0.72, 6, strength: 0.6, dark: 0.12) + row(0.9, 6, strength: 0.6, dark: 0.2) + row(0.45, 6, strength: 0.6, dark: 0.16) + row(0.12, 6, strength: 0.55, dark: 0.26)),
        Colours("Skin and Hair 18", row(0.07, 6, strength: 0.5, dark: 0.3) + row(0.055, 6, strength: 0.62, dark: 0.15, light: 0.78) + row(0.09, 6, strength: 0.72, dark: 0.12)),
        Colours("Greys 8", (0..<8).map { let v = UInt8($0 * 255 / 7); return Colour(v, v, v) }),
        Colours("Two", [Colour(hex: 0x1B1A24), Colour(hex: 0xF4F1E6)]),
    ]
}

/// Palettes in files that other programs know. None of them can hold half-clear colours.
public enum PaletteFile: String, CaseIterable, Sendable {
    case gpl, pal, hex
    public var title: String { switch self { case .gpl: "GIMP palette (.gpl)"; case .pal: "JASC palette (.pal)"; case .hex: "List of colours (.hex)" } }

    public func data(_ c: Colours) -> Data {
        let name = c.name.isEmpty ? "Palette" : c.name
        let lines: [String] = switch self {
        case .gpl: ["GIMP Palette", "Name: \(name)", "Columns: 8", "#"] + c.list.map { "\(Self.right($0.r)) \(Self.right($0.g)) \(Self.right($0.b))\t\(Colour($0.r, $0.g, $0.b).hex)" }
        case .pal: ["JASC-PAL", "0100", "\(c.list.count)"] + c.list.map { "\($0.r) \($0.g) \($0.b)" }
        case .hex: c.list.map { Colour($0.r, $0.g, $0.b).hex.lowercased() }
        }
        let end = self == .pal ? "\r\n" : "\n"
        return Data((lines.joined(separator: end) + end).utf8)
    }
    private static func right(_ v: UInt8) -> String { let s = String(v); return String(repeating: " ", count: 3 - s.count) + s }

    /// Also says how many colours the file holds in all: a sprite has room for 256.
    public static func read(_ d: Data, name: String) throws -> (colours: Colours, all: Int) {
        guard d.count <= 4 << 20 else { throw Trouble("This is too large for a palette.") }
        var list: [Colour] = [], title = name, all = 0
        func add(_ c: Colour) { all += 1; if list.count < Limits.colours { list.append(c) } }
        if d.starts(with: Data("RIFF".utf8)) {
            // Microsoft: RIFF, length, "PAL ", then parts; "data" has a version, a count, and four bytes for each colour
            let b = [UInt8](d)
            func long(_ i: Int) -> Int { (0..<4).reduce(0) { $0 | Int(b[i + $1]) << (8 * $1) } }
            guard b.count >= 24, Array(b[8..<12]) == Array("PAL ".utf8) else { throw Trouble("This is not a palette the app knows.") }
            var i = 12
            while i + 8 <= b.count, Array(b[i..<i + 4]) != Array("data".utf8) { i += 8 + long(i + 4) + long(i + 4) % 2 }
            guard i + 12 <= b.count else { throw Trouble.damaged }
            let n = Int(b[i + 10]) | Int(b[i + 11]) << 8
            guard i + 12 + n * 4 <= b.count else { throw Trouble.damaged }
            for k in 0..<n { let p = i + 12 + k * 4; add(Colour(b[p], b[p + 1], b[p + 2])) }
        } else {
            guard let text = String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1) else { throw Trouble.damaged }
            let lines = text.split(omittingEmptySubsequences: false) { $0.isNewline }.map { $0.trimmingCharacters(in: .whitespaces.union(["\u{FEFF}"])) }
            func three(_ l: String) -> Colour? {
                let n = l.split { $0 == " " || $0 == "\t" }.prefix(3).map { UInt8($0) }
                return n.count == 3 && !n.contains(nil) ? Colour(n[0]!, n[1]!, n[2]!) : nil
            }
            if lines.first == "GIMP Palette" {
                for l in lines.dropFirst() {
                    if l.hasPrefix("Name:") { title = l.dropFirst(5).trimmingCharacters(in: .whitespaces) }
                    if l.isEmpty || l.hasPrefix("#") || l.hasPrefix("Name:") || l.hasPrefix("Columns:") { continue }
                    guard let c = three(l) else { throw Trouble("One line of this palette is not a colour: “\(l.prefix(40))”.", .damaged) }
                    add(c)
                }
            } else if lines.first == "JASC-PAL" {
                guard lines.count >= 3, let n = Int(lines[2]), n >= 0 else { throw Trouble.damaged }
                for l in lines.dropFirst(3) where !l.isEmpty { guard let c = three(l) else { throw Trouble("One line of this palette is not a colour: “\(l.prefix(40))”.", .damaged) }; add(c) }
                guard all == n else { throw Trouble("This palette says it has \(n) colours, but \(all) are in it.", .damaged) }
            } else {
                for l in lines where !l.isEmpty && !l.hasPrefix(";") { guard let c = Colour(text: l), c.a == 255 else { throw Trouble("This is not a palette the app knows.") }; add(c) }
            }
        }
        guard !list.isEmpty else { throw Trouble("There are no colours in this file.") }
        return (Colours(title, list), all)
    }
}
