import Foundation
import NovrinKit
import Observation
import PixelCore

/// A sprite that was open lately.
struct Recent: Codable, Equatable, Identifiable { var path: String, width: Int, height: Int, frames: Int, date: Date; var id: String { path } }
/// A palette that the user has kept.
struct Kept: Codable, Equatable, Identifiable { var id = UUID(); var colours: Colours }
/// A form for the pencil that was made from a piece of a picture. It holds colours, not numbers, so that it fits every palette.
struct OwnBrush: Codable, Equatable, Identifiable {
    var id = UUID(); var name: String, width: Int, height: Int, dots: [UInt32]
    var isRight: Bool { (1...Limits.brush).contains(width) && (1...Limits.brush).contains(height) && dots.count == width * height && dots.contains { $0 >> 24 != 0 } }
}

/// What belongs to the hand and not to a sprite.
@MainActor @Observable final class Drawer {
    enum Form: String, Codable { case square, round, own }
    enum Slope: String, Codable { case straight, round }
    struct Content: Codable, Equatable {
        var brushes: [OwnBrush] = [], brush: UUID?, palettes: [Kept] = [], recents: [Recent] = []
        var form = Form.square, size = 1, rubber = 1, isClean = true, keepsColours = true
        var isFilled = false, isJoined = true, looksAtAll = false
        var slope = Slope.straight, pattern = 4, takesRow = false
        var onion = Onion(), showsDots = true, showsTiles = true, shade = 1
        var preview = 2, previewPlays = true, previewRepeats = false
        init() {}
        init(from d: any Decoder) throws {
            // What cannot be read is left out; the rest stays
            struct Soft<T: Decodable>: Decodable { let v: T?; init(from d: any Decoder) { v = try? T(from: d) } }
            let c = try d.container(keyedBy: CodingKeys.self)
            func get<T: Decodable>(_ k: CodingKeys, _ v: T) -> T { (try? c.decode(T.self, forKey: k)) ?? v }
            brushes = Array(get(.brushes, [Soft<OwnBrush>]()).compactMap(\.v).filter(\.isRight).prefix(Drawer.most))
            brush = get(.brush, brush)
            palettes = Array(get(.palettes, [Soft<Kept>]()).compactMap(\.v).filter { (1...Limits.colours).contains($0.colours.list.count) && !$0.colours.list.contains { $0.a == 0 } }.prefix(Drawer.most))
            recents = Array(get(.recents, [Soft<Recent>]()).compactMap(\.v).prefix(30))
            form = get(.form, form); size = min(max(get(.size, size), 1), Limits.brush); rubber = min(max(get(.rubber, rubber), 1), Limits.brush)
            isClean = get(.isClean, isClean); keepsColours = get(.keepsColours, keepsColours); isFilled = get(.isFilled, isFilled); isJoined = get(.isJoined, isJoined); looksAtAll = get(.looksAtAll, looksAtAll)
            slope = get(.slope, slope); pattern = [0, 2, 4, 8].contains(get(.pattern, 4)) ? get(.pattern, 4) : 4; takesRow = get(.takesRow, takesRow)
            onion = get(.onion, onion); onion.before = min(max(onion.before, 0), 3); onion.after = min(max(onion.after, 0), 3)
            showsDots = get(.showsDots, showsDots); showsTiles = get(.showsTiles, showsTiles); shade = get(.shade, 1) < 0 ? -1 : 1
            preview = min(max(get(.preview, preview), 1), 8); previewPlays = get(.previewPlays, previewPlays); previewRepeats = get(.previewRepeats, previewRepeats)
        }
    }
    var content: Content { didSet { if content != oldValue { saveSoon() } } }
    private let store: JSONStore<Content>
    private var waiting: Task<Void, Never>?
    /// The file was there but could not be read: nothing is written over it.
    private var isKept = false
    /// What the user should know about brushes and palettes, once.
    var notice: String?
    nonisolated static let most = 300

    init(_ folder: AppFolder) {
        store = JSONStore(folder: folder, name: "drawer.json")
        let old = try? Data(contentsOf: folder.file("drawer.json"))
        do {
            switch try store.load() {
            case .value(let v):
                content = v
                // Something in it is not understood here: the file as it was stays beside the new one
                if let old, let all = try? JSONSerialization.jsonObject(with: old) as? [String: Any], Self.misses(all["brushes"], v.brushes.count) || Self.misses(all["palettes"], v.palettes.count) {
                    let name = "drawer.json.kept-\(UUID().uuidString.prefix(8))"
                    do { try folder.write(old, to: name); notice = "Some brushes or palettes could not be read. They are kept in “\(name)” in the app's folder." } catch { isKept = true; notice = "Some brushes or palettes could not be read. So that they are not lost, changes to them are not kept this time." }
                }
            case .missing: content = Content()
            case .damaged(let u): content = Content(); notice = "The file with your brushes and palettes is damaged. It was kept as “\(u.lastPathComponent)” in the app's folder."
            }
        } catch { content = Content(); isKept = true; notice = "Your brushes and palettes could not be read. So that they are not lost, changes to them are not kept this time." }
    }
    private static func misses(_ a: Any?, _ here: Int) -> Bool { guard let a else { return false }; return (a as? [Any])?.count != here }
    private func saveSoon() { waiting?.cancel(); waiting = Task { [weak self] in try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { self?.save() } } }
    func save() { waiting?.cancel(); waiting = nil; guard !isKept else { return }; do { try store.save(content); hasFailed = false } catch { if !hasFailed { hasFailed = true; onTrouble("Your brushes and palettes could not be kept. \(error.localizedDescription)") } } }
    private var hasFailed = false
    @ObservationIgnored var onTrouble: (String) -> Void = { _ in }

    var own: OwnBrush? { content.brushes.first { $0.id == content.brush } }
    /// False when the drawer is full.
    func keep(_ b: OwnBrush) -> Bool { guard b.isRight, content.brushes.count < Self.most else { return false }; content.brushes.append(b); content.brush = b.id; content.form = .own; return true }
    func delete(brush id: UUID) { content.brushes.removeAll { $0.id == id }; if content.brush == id { content.brush = nil; if content.form == .own { content.form = .square } } }
    func keep(_ c: Colours) -> Bool { guard content.palettes.count < Self.most else { return false }; content.palettes.append(Kept(colours: c)); return true }
    func opened(_ u: URL, _ s: Sprite) { content.recents.removeAll { $0.path == u.path }; content.recents.insert(Recent(path: u.path, width: s.width, height: s.height, frames: s.times.count, date: .now), at: 0); if content.recents.count > 30 { content.recents.removeLast() } }
}
