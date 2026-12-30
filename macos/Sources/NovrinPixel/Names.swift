import NovrinUI
import PixelCore

// macOS and SwiftUI have things with the same names
typealias Layer = PixelCore.Layer
typealias Stroke = PixelCore.Stroke
typealias Part = PixelCore.Part
typealias Box = PixelCore.Box
typealias Tile = PixelCore.Tile
typealias Look = PixelCore.Look
typealias Render = PixelCore.Canvas
typealias Live = PixelCore.Canvas.Live
typealias Lie = PixelCore.Place.Lie

extension Palette { static let arcade = Palette(main: 0x2B7C8C, deep: 0x1E3C66, dark: 0x0A1424, bright: 0xBDF5DC) }
extension Emblem {
    /// A heart in large dots.
    static let pixel = Emblem(light: 0xD5FFE6, middle: 0x2FB3A0, dark: 0x173F78, body: square, marks: [
        .init("M75 68h36v18h-36Z M129 68h36v18h-36Z M57 86h126v18h-126Z M57 104h126v18h-126Z M75 122h90v18h-90Z M93 140h54v18h-54Z M111 158h18v18h-18Z"),
        .init("M75 86h18v18h-18Z M147 122h18v18h-18Z M129 140h18v18h-18Z M111 158h18v18h-18Z", opacity: 0.35),
    ])
}
