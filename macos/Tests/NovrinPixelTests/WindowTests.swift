import AppKit
import Foundation
import NovrinKit
import PixelCore
import Testing
@testable import NovrinPixel

@Suite struct Cameras {
    @Test func dotsAreAlwaysWhole() {
        #expect(Camera.steps == Camera.steps.sorted())
        for s in Camera.steps { #expect(s >= 1 ? s == s.rounded() : (1 / s) == (1 / s).rounded()) }
        var c = Camera(); c.width = 1601; c.height = 903
        for (w, h) in [(1, 1), (16, 16), (1024, 1024), (1024, 1), (33, 500)] {
            c.fit(w, h)
            #expect(c.x == c.x.rounded() && c.y == c.y.rounded() && Camera.steps.contains(c.scale))
            #expect(c.x >= 0 && c.y >= 0 && c.x + Double(w) * c.scale <= c.width && c.y + Double(h) * c.scale <= c.height)
        }
    }
    @Test func theDotUnderTheMouseStays() {
        var c = Camera(); c.width = 1200; c.height = 800; c.fit(64, 64)
        for _ in 0..<3 { let s = Camera.step(c.scale, 1), p = c.at(431, 377); c.zoom(to: s, 431, 377); let q = c.at(431, 377); #expect(abs(p.x - q.x) * s <= 0.5 && abs(p.y - q.y) * s <= 0.5) }
        c.x = 1e9; c.y = -1e9; c.hold(64, 64); #expect(c.x < c.width && c.y + 64 * c.scale > 0)
        #expect(Camera.step(160, 5) == 160 && Camera.step(1 / 8, -1) == 1 / 8 && Camera.near(0.9) == 1)
    }
}
@Suite @MainActor struct Drawers {
    private func folder() throws -> URL { let u = FileManager.default.temporaryDirectory.appendingPathComponent("pixel-drawer-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }
    @Test func whatIsNotUnderstoodIsKeptBeside() throws {
        let u = try folder(); defer { try? FileManager.default.removeItem(at: u) }
        let old = Data(#"{"size":9999,"pattern":3,"form":"star","brushes":[{"id":"no"},7],"preview":-4}"#.utf8)
        try old.write(to: u.appendingPathComponent("drawer.json"))
        let d = Drawer(AppFolder(url: u))
        #expect(d.content.size == Limits.brush && d.content.pattern == 4 && d.content.form == .square && d.content.preview == 1 && d.content.brushes.isEmpty && d.notice != nil)
        d.save()
        let kept = try FileManager.default.contentsOfDirectory(atPath: u.path).filter { $0.contains("kept") }
        #expect(kept.count == 1); #expect(try Data(contentsOf: u.appendingPathComponent(kept[0])) == old)
    }
    @Test func brushesAndPalettesComeBack() throws {
        let u = try folder(); defer { try? FileManager.default.removeItem(at: u) }
        let d = Drawer(AppFolder(url: u)), b = OwnBrush(name: "Star", width: 2, height: 1, dots: [0xFF00_00FF, 0])
        #expect(d.keep(b)); #expect(d.keep(Colours("Mine", [.black, Colour(1, 2, 3, 4)]))); #expect(!d.keep(OwnBrush(name: "Empty", width: 1, height: 1, dots: [0])))
        d.save()
        let e = Drawer(AppFolder(url: u)); #expect(e.content == d.content && e.own == b && e.notice == nil)
    }
}
@Suite @MainActor struct Lines {
    /// Two commands with the same keys: only one of them would ever run.
    @Test func noKeyIsUsedTwice() {
        let keys = Tool.allCases.map(\.key); #expect(Set(keys).count == keys.count && !keys.contains("x"))
    }
}
