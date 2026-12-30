import NovrinUI
import PixelCore
import SwiftUI

struct StartPage: View {
    let desk: Desk, actions: Actions
    var body: some View {
        HStack(spacing: 44) {
            VStack(alignment: .leading, spacing: 0) {
                EmblemView(.pixel).frame(width: 168).padding(.bottom, 16)
                Text("Novrin Pixel").font(.system(size: 38, weight: .light)).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
                Text("Pixel art and sprites that move.").font(.system(size: 16, weight: .light)).foregroundStyle(Tone.secondary).fixedSize(horizontal: false, vertical: true).padding(.bottom, 26)
                HStack(spacing: 22) {
                    GoButton("New") { desk.sheet = .new }.disabled(!desk.isReady || desk.isOpening)
                    Button("Open…") { actions.run(.open) }.buttonStyle(.chip).disabled(!desk.isReady || desk.isOpening)
                }
                if desk.isOpening || desk.aside != nil { HStack(spacing: 8) { ProgressView().controlSize(.small); Text(desk.aside ?? "Opening…").font(.system(size: 13)); if desk.aside != nil { Button("Stop") { desk.stopWork() }.buttonStyle(.chip) } }.padding(.top, 18) }
                else if !desk.said.isEmpty { Words(desk.said).padding(.top, 18) }
            }
            .frame(width: 270, alignment: .leading)
            VStack(alignment: .leading, spacing: 12) {
                if desk.lefts.isEmpty, desk.drawer.content.recents.isEmpty {
                    Card { VStack(alignment: .leading, spacing: 12) {
                        Text("Your sprites will stand here.").font(.system(size: 16, weight: .medium))
                        Words("While you draw, the app keeps a safety copy. A sprite that you leave without saving waits here too.")
                        Words("You can also open a PNG or a GIF, or cut a sprite sheet into frames.")
                    } }.frame(height: 190)
                } else {
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 14) {
                            if !desk.lefts.isEmpty {
                                Heading("Go on drawing")
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 12)], alignment: .leading, spacing: 12) { ForEach(desk.lefts) { LeftCard(desk: desk, left: $0) } }
                            }
                            if !desk.drawer.content.recents.isEmpty {
                                Heading("Saved files").padding(.top, 4)
                                VStack(spacing: 4) { ForEach(desk.drawer.content.recents) { r in RecentLine(desk: desk, recent: r) } }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxWidth: 620, maxHeight: .infinity, alignment: .leading).padding(.vertical, 60)
        }
        .padding(.horizontal, 46).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
private struct LeftCard: View {
    let desk: Desk, left: Desk.Left
    @State private var image: NSImage?
    @State private var isOver = false
    var body: some View {
        Button { Task { await desk.reopen(left) } } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack { RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.08)); if let image { Image(nsImage: image).interpolation(.none).resizable().aspectRatio(contentMode: .fit).padding(8) } else { Image(systemName: "square.grid.3x3.fill").font(.system(size: 26)).opacity(0.5) } }.frame(height: 120)
                Text(left.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(left.about.date.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 11.5)).foregroundStyle(Tone.secondary).lineLimit(1)
            }
            .padding(9).background(.white.opacity(isOver ? 0.18 : 0.1), in: .rect(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Tone.edge)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(desk.isOpening).onHover { isOver = $0 }.accessibilityLabel("Go on with “\(left.name)”, \(left.about.date.formatted(date: .abbreviated, time: .shortened))")
        .contextMenu { Button("Delete…", role: .destructive) { desk.delete(left) } }
        .overlay(alignment: .topTrailing) { Sign(symbol: "trash", help: "Delete “\(left.name)”", size: 11, width: 24, height: 24) { desk.delete(left) }.background(Color(hex: 0x14243A).opacity(0.8), in: .rect(cornerRadius: 8)).padding(14).opacity(isOver ? 1 : 0.55) }
        .task { image = NSImage(contentsOf: left.look) }
    }
}
private struct RecentLine: View {
    let desk: Desk, recent: Recent
    @State private var isOver = false
    var body: some View {
        let u = URL(fileURLWithPath: recent.path)
        Button { Task { await desk.open(u) } } label: {
            HStack(spacing: 10) {
                Image(systemName: recent.frames > 1 ? "square.stack.3d.down.right" : "square.grid.3x3").font(.system(size: 14)).opacity(0.8)
                VStack(alignment: .leading, spacing: 1) { Text(u.deletingPathExtension().lastPathComponent).font(.system(size: 13, weight: .medium)).lineLimit(1); Text(u.deletingLastPathComponent().lastPathComponent).font(.system(size: 11.5)).foregroundStyle(Tone.secondary).lineLimit(1) }
                Spacer(minLength: 0)
                Text(verbatim: "\(recent.width) × \(recent.height)" + (recent.frames > 1 ? ", \(recent.frames) frames" : "")).font(.system(size: 11.5)).monospacedDigit().foregroundStyle(Tone.secondary)
            }
            .padding(.horizontal, 12).frame(height: 42).background(.white.opacity(isOver ? 0.16 : 0.07), in: .rect(cornerRadius: 10)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(desk.isOpening).onHover { isOver = $0 }.accessibilityLabel("Open “\(u.deletingPathExtension().lastPathComponent)”")
        .contextMenu { Button("Take Out of This List") { desk.drawer.content.recents.removeAll { $0.id == recent.id } } }
    }
}
