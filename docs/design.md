# Novrin Pixel for Mac: first version

Pixel art and sprite animation, for games, icons and fun. Painting with natural brushes is the work of Novrin Paint, photos that of Novrin Studio.

A **dot** is one point of the picture. A **picture** here is one layer in one frame.

## Safety rules

These come before every feature. When a rule and a feature disagree, the feature goes.

1. **A crash loses at most a few seconds.** Everything that changes is written into a working copy in the app's own folder two seconds after the last change, and at least every five seconds while work goes on. After a crash the app opens it again by itself.
2. **Saving writes a new file beside the old one, reads it back completely, compares every dot, and only then swaps them**, in one step.
3. **A file that is damaged or from a newer version is never overwritten**, also not when its name is chosen in the save panel. What can still be read of a damaged one is offered as a new sprite without a file. The number of lost parts is kept with it, also after a restart, and saving it over any existing file asks once more.
4. **A file that something else has changed since it was opened or saved is not overwritten without a yes.** The app compares file number, size and time before each save. When the file is gone or has other contents, the safety copy stays also after leaving the sprite.
5. **No colour and no dot changes without a word.** Colours are numbers from 0 to 255 and are passed on exactly as they are; nothing is colour managed on the way in or out. Where a format cannot hold something (GIF has no half-clear colours and counts in hundredths of a second; a picture has more than 256 colours), the app says what will change before it does it.
6. **Files from strangers have limits on size and on work.** PNG and GIF are read by a helper that macOS locks in.
7. **Nothing hangs the window.** What takes longer than a moment runs beside it and can be stopped.
8. **No network.**

## Dots and colours

A sprite has **one palette** of 1 to 256 colours. Each colour is red, green, blue and strength (1 to 255). A dot is a number: 0 is clear, n is colour n of the palette. When a palette colour is changed, every dot with its number changes. There are no dots outside the palette.

- Taking a colour out of the palette asks when dots use it, and gives them the closest of the others. Sorting and moving colours renumbers the dots, so the picture stays the same.
- Another palette can be put in two ways: the dots keep their numbers (the picture takes other colours; refused when the palette is too short for the numbers in use), or they get the closest colour.
- **Fewer colours**: a new palette of the wished size is made of what is drawn, and every dot gets the closest colour.
- **Colour row**: neighbouring colours in the palette, chosen with ⇧. Shading and gradients walk along it.
- Ready palettes are made for this app. Files: `.gpl` (GIMP), `.pal` (JASC text; the Microsoft form can be read too), `.hex`. These formats have no strength; the app says so when a palette has half-clear colours.
- **Reducing** a picture with more than 256 colours: to a new palette of 2 to 256 colours (median cut, then moved to the middle of its dots, measured in OKLab), or to the palette of the sprite, plain or with ordered dots. A colour that is in the palette exactly is always kept.
- The colour behind a fully clear dot in a PNG is not kept.

## How dots are kept

- **Block**: 64 × 64 numbers that never change. One value for all, 4 bits with a small table (up to 16 different values), 8 bits, or 16 bits.
- **Sheet**: the blocks of one picture. It never changes either. An empty picture is no sheet at all. Frames that are the same share one sheet.
- **Sprite**: size, palette, layers, frames, the table of sheets (layer × frame), parts, tile set, the chosen area. A value; copying it costs next to nothing.

So undo, saving and exporting beside the work cannot mix two states, and a step costs only the blocks that are new in it.

**Undo** keeps whole sprites. There is no number of steps at which it ends; only when everything together takes more than a quarter of the Mac's memory are the oldest steps forgotten, down to the last 100. It is forgotten when the sprite is closed. Changes to the same thing right after each other (a slider that is pulled) are one step.

**Limits**: canvas 1 to 1,024 dots on a side; up to 100 layers, 2,000 frames, and 20,000 pictures (layers × frames); names up to 100 letters. When the dots take more than half of the Mac's memory, nothing more can be added, and the app says so; making the sprite smaller always works, and a piece in the hand can always be laid down.

## Tools

While a tool is pulled, the picture shows the real result, worked out from the state before it began. One pull is one step.

- **Pencil**: square, round, or an own brush, 1 to 64 dots. Between two places of the mouse runs a straight line (Bresenham). With one dot, **clean lines** leave out the corner dot of an L. ⇧ draws a straight line from the last end. The right button draws with the second colour.
- **Own brushes** are made from the chosen area. They keep their colours, or give their shape to the current one. Colours that the palette does not have become the closest ones, with a word.
- **Rubber**, **line**, **box**, **ellipse** (outline or filled; ⇧ makes them even). A dot belongs to an ellipse when its middle lies inside; the middle dots of every row and column always belong to it, so that it fills the box that was drawn. Its outline are the dots with a neighbour outside at one of the four sides, so it is never thicker than one dot.
- **Fill**: joined area of the same colour (four sides), or this colour everywhere; judged by the layer or by all layers.
- **Gradient**: straight or round, between the two colours or along the colour row, with ordered dots of 2 × 2, 4 × 4, 8 × 8, or none.
- **Shading**: each dot moves one step along the colour row, once in each pull. Dots of other colours stay.
- **Eyedropper**, also with ⌥ while drawing. **Mirrors**: left and right, top and bottom, both; the axis can be moved by half dots.
- **Choosing**: box, lasso, colour (joined or everywhere); new, added, taken away. All tools keep to it.
- **Move**: takes what is chosen, or the whole picture. The piece can be moved, turned by quarters, mirrored, made larger by whole numbers and turned freely. It is always worked out from the piece as it was taken, so many small changes do not wear it out. Clear dots of the piece do not cover. Whatever else is begun lays it down first. In the same way a line that is still being drawn ends before the layer, the frame or anything else changes. When it is laid down, dots outside the canvas are cut off, with a word.
- **Free turning** keeps the colours of the palette: the piece is enlarged with rounded steps (Scale2x, two or three times), turned, and one dot of each group is taken. Quarter turns are exact.
- **Whole sprite**: canvas size, cut to the chosen area or to what is drawn, mirror, quarter turns, larger and smaller by whole numbers. Smaller keeps one dot of each group; the app says before when that loses something.

## Frames and layers

One table: layers are rows, frames are columns. Each layer has a name, an eye, a lock and a strength (0 to 100 %). Each frame has a length of 10 to 60,000 ms. A new frame is a copy of the one before.

**Parts** are named runs of frames such as “walk”; they loop forward, backward, or both ways (1 2 3 2, without showing the ends twice). They may overlap. They grow and shrink when frames are added or taken out.

**Onion skin**: up to three frames before and after, weaker with distance, reddish and bluish or in their own colours; a small menu beside its button sets this. **Preview**: beside the canvas, at one screen point for each dot or larger, plays while drawing. ↩ plays on the canvas itself. A frame is shown for its time; when the Mac is too slow, frames are left out instead of playing slower.

**Merging** a layer with the one below keeps what is seen. Colours that come from half-clear dots are added to the palette while there is room; after that the closest ones are taken, with a word. Both layers must be visible and not locked.

Layers are blended with whole numbers: a colour that is not half clear covers exactly; a half-clear one on nothing stays exactly as it is.

## Tiles

A sprite can have one **tile set**: up to 4,095 tiles of the same size, 4 to 128 dots on a side. A **tile layer** is a map: each place holds the number of a tile, and whether it is mirrored or turned (turned only when tiles are square).

On a tile layer the tools do one of two things:

- **Place tiles**: pencil, rubber, fill, line, box and eyedropper work with whole tiles.
- **Draw on tiles**: the tools draw dots. They change the tile, and so every place that shows it, in all frames. Drawing on an empty place makes a new tile.

The preview shows the chosen tile, or a sprite without tiles, **repeated on all sides**. The canvas can be shown repeated as well. A layer of dots can be cut into tiles (the same ones once) and a tile layer made into dots. Mirroring, turning and cutting the whole sprite works with tile layers when the edges fit the tiles; otherwise the app says why not. Pieces cannot be moved on a tile layer yet.

## Document `.npixel`

One file. All numbers little endian.

```
"NOVRINPIXEL\n" · version (4 bytes) = 1
records: kind (4 bytes) · packing (4) · length packed (4) · length (4) · CRC-32 of the content as it stands (4) · content
    BLCK  one block: form (1 byte: 1 one value, 4 four bits, 8, 16) · for 4: count and table · dots
    SHET  one sheet: width, height (4 each) · place in the file of each block (8), 0 is empty
    TILE  one tile: its dots, 2 bytes each
    INFO  JSON: size, palette, layers, frames, parts, tile set, places of the sheets and tiles, lost parts
end: place of INFO (8) · its whole length (4) · CRC-32 of these 12 bytes (4) · "NPIXELED"
```

Packing: 0 as it is, 1 LZ4. The **working copy has the same form** and only grows: new records, a new INFO and a new end. A crash in the middle of writing leaves the end before it valid; the reader looks for the last valid one. When more than half of the file is no longer used (and at least 64 MB), a new one is written and swapped in.

A higher version is refused. Every length, place and number is checked before it is used; a dot with a number beyond the palette makes the file damaged. Each record is unpacked once, into room of a size that is known before. Reading needs no other program code than Swift and LZ4 with a fixed room, so the app reads its own files itself.

## Import

A helper reads PNG and GIF: the app's own program, started with `--reader` and locked in by macOS (no files of the user, no writing, no network, no other programs, no services). It gets the contents through a pipe and gives back dots. It is ended after 60 seconds or at 2 GB of memory. What it says is checked like a file from a stranger.

The readers for PNG, APNG and GIF are written in Swift for this app, because the picture reader of macOS may convert colours. They know every colour kind of PNG (1 to 16 bits, interlaced), check numbers, and all ways in which GIF frames replace each other. 16 bits become 8 with a word. A colour profile in a file is not applied; the numbers are kept, with a word.

- One picture or an animation becomes a new sprite, or new frames or a layer of the open one.
- A **sprite sheet** is cut by a grid (size, edge, gap) into frames or tiles. Up to 8,192 dots on a side.
- Up to 256 colours come in exactly. More are reduced, after a question.
- Files up to 100 MB; animations up to 2,000 frames and 1,000 million dots together.

## Export

Every size is a whole-number multiple. A file is written beside, read back, and swapped in. Files that would be replaced without the save panel having asked are asked for.

- **PNG** of a frame. With up to 256 colours it is a PNG with a palette, otherwise with 32 bits. It carries the mark “sRGB” and no personal data.
- **APNG**: times in milliseconds, exact. Each frame replaces the changed box completely.
- **GIF**: 256 colours for each frame, one of them clear. Without clear dots each frame draws the changed box over the one before; with clear dots each frame is removed before the next one. Times are rounded so that the whole length stays right within half a hundredth of a second. Frames shorter than 20 ms become 20 ms, because viewers slow down what is faster; the others keep their length. The sheet says what changes before anything can be written.
- **Sprite sheet** with a JSON description (places, times, parts) in the form that many game tools read. In one row, one column, a grid, or one row for each part; with edge and gap. Up to 16,384 dots on a side.
- **Single frames** as numbered PNGs in a new folder.
- **App icon**: PNGs of 16 to 1,024 dots and an `.icns` in a new folder. Whole-number sizes are exact; when a size is no whole multiple, the picture stands in the middle with a clear rim; a smaller size takes the average of each group, and only when it fits exactly. The sheet names which is which.
- A part can be exported by itself, in the order in which it plays.

## Window

Tools at the left, settings of the tool above the canvas, colours, tiles and preview at the right, the table of layers and frames below. Dark like the family; the ground around the canvas is a quiet grey that follows light and dark.

The canvas is drawn by Metal from one texture. Enlarged dots are always whole numbers of screen dots, so they have sharp edges and the same size. Only blocks whose content changed are blended again. At rest nothing runs.

The canvas asks for its drawing itself, once at the end of each moment in which something changed, and not while nobody sees the window. AppKit's own way (`needsDisplay` and `updateLayer`) is not used: macOS does not call it for a view that brings its own Metal layer. The self-test reads the picture back that went to the screen and compares it.

**One sprite at a time**, as in Novrin Paint: what is not in a file stays in the app until it is saved or deleted on the first page. Leaving a sprite never asks.

## Measured

On a MacBook Pro with M1 Max, with 1,024 × 1,024 dots, 20 layers and 200 frames, a quarter of every picture filled with busy dots, drawn with 200 mouse moves in a second, while other work ran on the Mac:

| | |
|---|---|
| pictures while drawing, pencil or rubber, 1 or 64 dots wide | 120 in a second, as many as the screen can show |
| from one mouse move to the next (5 ms wanted) | half within 5 ms, 99 of 100 within 15 ms, worst 17 ms |
| a step when the button goes up; undo; another frame | 3 ms; 1 ms; 2 ms |
| fill; a palette colour changed | 13 ms; 2 ms |
| free turning, each step | 23 ms |
| turning all 4,000 pictures | 1.8 s, beside the window |
| saving 320 MB and reading it back; opening | 6.7 s; 1.9 s, beside the window |
| memory | 1.8 GB; up to 4.8 GB with a turned copy in the undo steps and while saving |
| playing at 30 frames in a second | 30 shown, half of one processor core |

A sprite of 96 × 64 dots with 5 layers and 12 frames: playing takes 4 % of one core. At rest: 0 to 0.2 %.

## Parts of the program

`PixelCore` (no window, tested) and `NovrinPixel` (the app, on NovrinKit and NovrinUI).

## Later

- When a safety copy itself is damaged, going back to the state before the last one instead of leaving holes.
- Aseprite files: its format is published, but there were no files here to test a reader with, so the app does not claim it.
- Moving pieces on tile layers, several tile sets, tile rules that choose borders by themselves.
- Moving a piece through several frames at once. Groups of layers, blend modes, text.
- Sheets that pack frames tightly; `.ico`.
- Several sprites side by side. Windows, Linux, Android, Web.
