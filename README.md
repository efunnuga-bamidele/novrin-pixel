# Novrin Pixel

Pixel art and sprites that move, on the Mac: for games, icons and fun.

- **Canvas** from 1 × 1 to 1,024 × 1,024 dots, always sharp. Grids for dots and tiles.
- **Tools:** pencil with clean lines, own brushes, rubber, fill, line, box, ellipse, gradient with ordered dots, shading along a row of colours, eyedropper, mirrors.
- **Choose** by box, lasso or colour. **Move, turn and mirror** without loss, enlarge by whole numbers, or turn freely with clean dots.
- **Palette** of up to 256 colours: change a colour and the picture changes with it. Ready palettes, `.gpl`, `.pal` and `.hex` files, and fewer colours for pictures that have too many.
- **Layers and frames** in one table. Each frame has its own length. Onion skin. Named parts such as “walk” that play forward, backward or both ways. A preview that plays while you draw.
- **Tiles:** draw a map with a tile set. Change a tile, and it changes everywhere. See a tile repeated on all sides.
- **Export** as PNG, GIF, APNG, sprite sheet with a JSON description, single frames, and app icons. PNG, GIF, APNG and sprite sheets can be brought in.
- **Undo** without a fixed number of steps.

To paint with natural brushes, use Novrin Paint. To change photos, use Novrin Studio.

## Your sprites

- While you draw, the app writes a safety copy every few seconds. After a crash the sprite opens again by itself.
- A sprite that you leave without saving stays on the first page until you save or delete it.
- A saved file is written completely and read back before it takes the place of the old one.
- When something else has changed the file, the app asks before it saves over it.
- A file that is damaged, or from a newer version, is never changed. The app can read what is left of a damaged one as a new sprite.
- No colour and no dot changes without a word.

Files end in `.npixel` and keep everything but the undo steps. The format is described in [docs/design.md](docs/design.md).

## Keys

| Key | Does |
|---|---|
| B E I | pencil, rubber, eyedropper |
| G D S | fill, gradient, shade |
| L R O | line, box, ellipse |
| M Q W | choose by box, lasso, colour |
| V H | move, hand |
| [ ] | smaller and larger tip |
| 1 to 9, 0 | the first ten colours; with ⇧ as the second colour |
| X | change the two colours over |
| Right button | draws with the second colour |
| ⇧ | straight line from the last dot; even boxes and ellipses |
| ⌥ | take a colour while drawing |
| Space and pull | move the view |
| , . and arrows | frame before, next frame; up and down change the layer. With the move tool, the arrows move the piece |
| ↩ | play and stop; lays a moved piece down |
| + − ⌘0 ⌘1 | zoom in, zoom out, real size, whole canvas |
| ⌥⌘N ⇧⌘N ⇧⌘T | new frame, new layer, new tile layer |
| ⌘J ⌘E | duplicate a layer, merge it with the one below |
| ⌘T ⇧⌘P ⌥⌘O | length of frames, make a part, onion skin |
| ⌘D, Esc | choose nothing |
| ⌘K ⌘B | size of the canvas, make a brush |
| ⌘Z and ⇧⌘Z | undo, redo |
| ⌘S ⇧⌘E ⇧⌘I | save, export, bring in a picture |

## Limits

- One sprite is open at a time. Undo is forgotten when you leave it. When the steps need more than a quarter of the Mac's memory, the oldest are forgotten.
- Up to 100 layers, 2,000 frames, and 20,000 pictures (layers × frames).
- A sprite has one palette and one tile set. Pieces cannot be moved on a tile layer yet.
- GIF has no half-clear colours and counts in hundredths of a second. The app says so before it exports.
- It does not read Aseprite files.
- It has been tried on one Mac with Apple silicon, with invented sprites. It does not run on Intel.

## Privacy

It never uses the internet and needs no password. Safety copies, brushes and palettes stay in `~/Library/Application Support/Novrin Pixel`. PNG and GIF files are read by a helper that macOS locks in.

## Install

Needs macOS 14 or later and Apple silicon. The app is not signed with a paid Apple account, so macOS blocks it the first time. Try to open it once, then choose **Open Anyway** in System Settings, Privacy & Security.

## Build

- `macos/Sources/PixelCore`: drawing, colours, frames, tiles, undo, files and exports, without the window.
- `macos/Sources/NovrinPixel`: the app. It uses `novrin-kit`, which must be in the folder next to this one.

```bash
cd macos && swift test
```

```bash
macos/package.sh
```

The app and the disk image are then in `macos/dist`. The tests work only with invented sprites in temporary folders.

For trying things out, in a debug build only:

| Setting | Does |
|---|---|
| `NOVRIN_DATA=<folder>` | keeps everything there |
| `NOVRIN_DEMO=1` | shows an invented sprite in a folder of its own |
| `NOVRIN_SNAPSHOT=<file>` | draws the window into files and quits; `NOVRIN_SCENE` names the scenes in `Demo.swift`, `NOVRIN_SIZE` is `1440x900` or `smallest`, `NOVRIN_LOOK` is `light` or `dark` |
| `NOVRIN_SELFTEST=<empty folder>` | drives the app with an invented mouse, keys, menus and buttons, and ends with code 0 when all was right. `NOVRIN_PART` 1 to 6 runs only that part; `NOVRIN_MEASURE=1` measures the speed instead |
