import NovrinUI
import PixelCore
import SwiftUI

struct RootView: View {
    @Bindable var desk: Desk
    let canvas: CanvasView, table: TableView, actions: Actions
    var body: some View {
        ZStack(alignment: .top) {
            Backdrop(.arcade)
            if desk.page == .work {
                VStack(spacing: 7) {
                    TopBar(desk: desk, actions: actions).frame(height: 36)
                    Notices(desk: desk, actions: actions)
                    HStack(alignment: .top, spacing: 8) {
                        VStack(spacing: 8) {
                            HStack(alignment: .top, spacing: 8) {
                                ToolColumn(desk: desk, canvas: canvas)
                                VStack(spacing: 6) { OptionBar(desk: desk); CanvasArea(desk: desk, canvas: canvas) }
                            }
                            FramePanel(desk: desk, table: table, actions: actions).frame(height: height)
                        }
                        VStack(spacing: 8) { SidePanel(desk: desk, actions: actions).disabled(desk.isWorking); PreviewPanel(desk: desk).frame(minHeight: 110) }.frame(width: 236)
                    }
                }
                .padding(EdgeInsets(top: 6, leading: 10, bottom: 11, trailing: 11))
            } else { StartPage(desk: desk, actions: actions) }
        }
        .ignoresSafeArea()
        .sheet(item: $desk.sheet) { k in SheetView(kind: k, desk: desk, actions: actions).padding(24).background(Backdrop(.arcade)).foregroundStyle(.white).tint(Palette.arcade.bright).environment(\.palette, .arcade).environment(\.colorScheme, .dark) }
        .foregroundStyle(.white).tint(Palette.arcade.bright).environment(\.palette, .arcade).environment(\.colorScheme, .dark)
    }
    /// As many rows as there are layers, between two and seven.
    private var height: Double { let s = desk.sprite; return 14 + 26 + 5 + TableView.heads + (s.parts.isEmpty ? 0 : TableView.lane) + Double(min(max(s.layers.count, 3), 7)) * TableView.line + 6 }
}

/// What the user has to know about the safety of the work.
private struct Notices: View {
    let desk: Desk, actions: Actions
    var body: some View {
        if let p = desk.keeper.problem { line("The sprite is only in memory now. \(p) The app tries again by itself.") { Button("Save as a File…") { actions.run(.saveAs) }.buttonStyle(.chip) } }
        else if desk.isOutdated { line("Something else has changed “\(desk.name)” since it was opened here.") { Button("Read It Again") { Task { await desk.readAgain() } }.buttonStyle(.chip); Button("Save as Another File…") { actions.run(.saveAs) }.buttonStyle(.chip) } }
    }
    private func line(_ t: String, @ViewBuilder _ b: () -> some View) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Tone.warning).accessibilityHidden(true)
            Text(t).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            b()
        }
        .padding(9).background(Palette.arcade.dark.opacity(0.8), in: .rect(cornerRadius: 12))
    }
}
private struct TopBar: View {
    let desk: Desk, actions: Actions
    var body: some View {
        let e = desk.editor, s = desk.sprite
        HStack(spacing: 4) {
            Color.clear.frame(width: 66, height: 1)
            Button { actions.run(.start) } label: {
                HStack(spacing: 6) { Image(systemName: "square.grid.2x2"); Text("Sprites") }.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 10).frame(height: 30).background(.white.opacity(0.13), in: .rect(cornerRadius: 9)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("All sprites").accessibilityLabel("Sprites")
            Text(desk.name).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle).padding(.leading, 6)
            Text(state).font(.system(size: 12)).foregroundStyle(desk.keeper.problem == nil ? Tone.secondary : Tone.warning).lineLimit(1).fixedSize()
            Spacer(minLength: 4)
            Button { desk.sheet = .size } label: { Text(verbatim: "\(s.width) × \(s.height)").font(.system(size: 12.5, weight: .medium)).monospacedDigit().padding(.horizontal, 9).frame(height: 26).background(.white.opacity(0.1), in: .rect(cornerRadius: 8)).contentShape(Rectangle()) }.buttonStyle(.plain).help("Size of the canvas").accessibilityLabel("Canvas \(s.width) by \(s.height) dots")
            Rule()
            Sign(symbol: "arrow.uturn.backward", help: "Undo" + (e.undoName.map { " \($0)" } ?? "") + " (⌘Z)") { desk.undo() }.disabled(e.undoName == nil && desk.form == nil)
            Sign(symbol: "arrow.uturn.forward", help: "Redo" + (e.redoName.map { " \($0)" } ?? "") + " (⇧⌘Z)") { desk.redo() }.disabled(e.redoName == nil)
            Rule()
            Sign(symbol: "photo.badge.plus", help: "Bring in a PNG, a GIF or a sprite sheet (⇧⌘I)") { actions.run(.bring) }
            Sign(symbol: "square.and.arrow.down", help: "Save (⌘S)") { actions.run(.save) }
            Button { actions.run(.export) } label: {
                HStack(spacing: 6) { Image(systemName: "square.and.arrow.up").font(.system(size: 11, weight: .bold)); Text("Export") }.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 12).frame(height: 30)
                    .background(LinearGradient(colors: [Color(hex: 0x3FAE9A), Color(hex: 0x1F6B8C)], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 9)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Export as PNG, GIF, APNG, sprite sheet, single frames or app icon (⇧⌘E)").accessibilityLabel("Export")
        }
        .disabled(desk.isWorking)
    }
    private var state: String { desk.keeper.problem != nil ? "not safe yet" : desk.origin == nil ? "kept in the app" : desk.origin!.isChanged ? "changed" : "saved" }
}
private struct ToolColumn: View {
    let desk: Desk, canvas: CanvasView
    private static let groups: [[Tool]] = [[.pencil, .rubber, .pick, .fill, .gradient, .shade], [.line, .box, .ellipse], [.area, .lasso, .like], [.move, .hand]]
    var body: some View { ViewThatFits(in: .vertical) { column(32); column(25); double } }
    private func sign(_ t: Tool, _ h: Double) -> some View { Sign(symbol: t.symbol, help: "\(t.title) (\(t.key.uppercased()))", isOn: desk.tool == t, size: h > 30 ? 15 : 13, width: 38, height: h) { desk.tool = t; canvas.focus() } }
    private func column(_ height: Double) -> some View {
        VStack(spacing: 1) {
            ForEach(Array(Self.groups.enumerated()), id: \.offset) { i, g in
                if i > 0 { Rectangle().fill(.white.opacity(0.16)).frame(width: 24, height: 1).padding(.vertical, height > 30 ? 4 : 1) }
                ForEach(g, id: \.self) { sign($0, height) }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5).frame(width: 46).modifier(Beside()).accessibilityElement(children: .contain).accessibilityLabel("Tools")
    }
    /// Low windows with many layers.
    private var double: some View {
        LazyVGrid(columns: [GridItem(.fixed(38), spacing: 1), GridItem(.fixed(38), spacing: 1)], spacing: 1) { ForEach(Self.groups.flatMap { $0 }, id: \.self) { sign($0, 30) } }
            .frame(maxHeight: .infinity, alignment: .top).padding(.vertical, 5).frame(width: 84).modifier(Beside()).accessibilityElement(children: .contain).accessibilityLabel("Tools")
    }
}
private struct CanvasFrame: NSViewRepresentable {
    let canvas: CanvasView
    final class Holder: NSView { override var isFlipped: Bool { true } }
    /// The canvas lives as long as the window; only its place comes and goes.
    func makeNSView(context: Context) -> Holder { let b = Holder(); put(b); return b }
    func updateNSView(_ b: Holder, context: Context) { if canvas.superview !== b { put(b) } }
    private func put(_ b: Holder) { canvas.removeFromSuperview(); canvas.frame = b.bounds; canvas.autoresizingMask = [.width, .height]; b.addSubview(canvas); let c = canvas; Task { @MainActor in c.focus() } }
}
/// Which dot is under the mouse. Its own model, so that only one line is drawn again.
@MainActor @Observable final class Where { var dot: Dot? }
private struct Place1: View {
    let desk: Desk, place: Where
    var body: some View {
        if let p = place.dot, desk.sprite.box.contains(p) { Text(verbatim: "\(p.x), \(p.y)").font(.system(size: 11.5, weight: .medium)).monospacedDigit().padding(.horizontal, 9).frame(height: 24).modifier(Floating()).allowsHitTesting(false).accessibilityHidden(true) }
    }
}
private struct CanvasArea: View {
    let desk: Desk, canvas: CanvasView
    @State private var place = Where()
    var body: some View {
        ZStack(alignment: .bottom) {
            CanvasFrame(canvas: canvas)
            HStack(alignment: .bottom, spacing: 8) {
                if let b = desk.busy ?? desk.aside { HStack(spacing: 8) { ProgressView().controlSize(.small); Text(b + (desk.busy == nil ? desk.progress.map { " \(Int($0 * 100)) %" } ?? "" : "")).font(.system(size: 13)).monospacedDigit(); if desk.isWorking || desk.aside != nil { Button("Stop") { desk.stopWork() }.buttonStyle(.chip) } }.padding(.horizontal, 12).frame(height: 38).modifier(Floating()) }
                else if !desk.said.isEmpty { Text(desk.said).font(.system(size: 13)).lineLimit(3).padding(.horizontal, 12).padding(.vertical, 8).modifier(Floating()).allowsHitTesting(false) }
                Spacer(minLength: 0)
                Place1(desk: desk, place: place)
                HStack(spacing: 0) {
                    Sign(symbol: "minus", help: "Zoom out (−)", size: 12, width: 28) { canvas.zoom(-1) }
                    Button { canvas.real() } label: { Text("\(Int((desk.zoom * 100).rounded())) %").font(.system(size: 12, weight: .semibold)).monospacedDigit().frame(width: 58, height: 30).contentShape(Rectangle()) }.buttonStyle(.plain).help("One point of the screen for each dot (⌘0)").accessibilityLabel("Zoom \(Int((desk.zoom * 100).rounded())) percent. Go to real size")
                    Sign(symbol: "plus", help: "Zoom in (+)", size: 12, width: 28) { canvas.zoom(1) }
                    Sign(symbol: "arrow.up.left.and.down.right.and.arrow.up.right.and.down.left", help: "Whole canvas (⌘1)", size: 11, width: 28) { canvas.fit() }
                }
                .modifier(Floating())
            }
            .padding(9)
        }
        .clipShape(.rect(cornerRadius: 14, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Tone.edge))
        .onAppear { let p = place; canvas.onHover = { d in if p.dot != d { p.dot = d } } }
    }
}
