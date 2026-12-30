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
    /// A small star in large dots.
    static let pixel = Emblem(light: 0xD5FFE6, middle: 0x2FB3A0, dark: 0x173F78, body: square, marks: [
        .init("M108 48h24v24h24v24h36v24h-24v24h-12v36h-24v-12h-24v12h-24v-36h-12v-24h-24v-24h36v-24h24Z"),
        .init("M96 108h12v24h-12Z M132 108h12v24h-12Z", opacity: 0.35),
    ])
}
