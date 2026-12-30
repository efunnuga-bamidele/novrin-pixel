import Foundation

/// The sprite with its steps back and forward.
public struct Editor: Sendable {
    struct Step: Sendable { let name: String, before: Sprite, after: Sprite }
    public private(set) var sprite: Sprite
    private var past: [Step] = [], future: [Step] = []
    private var key: String?, time = Date.distantPast
    /// Goes up with every change, also with undo.
    public private(set) var version = 0
    /// How many bytes everything together may take before the oldest steps go.
    public var limit = Limits.memory / 2
    static let least = 100

    public init(_ s: Sprite) { sprite = s }
    public var undoName: String? { past.last?.name }
    public var redoName: String? { future.last?.name }
    public var steps: Int { past.count }

    /// A step. Changes with the same `key` right after each other are one.
    public mutating func commit(_ name: String, _ s: Sprite, key k: String? = nil, now: Date = .now) {
        if let k, k == key, now.timeIntervalSince(time) < 1.5, let p = past.popLast() { past.append(Step(name: name, before: p.before, after: s)) } else { past.append(Step(name: name, before: sprite, after: s)) }
        key = k; time = now
        future = []
        sprite = s
        version += 1
        if past.count > Self.least, past.count % 16 == 0 { trim() }
    }
    private mutating func trim() {
        let each = sprite.times.count * 8 + 2_000 + Sheet.across(sprite.width) * Sheet.across(sprite.height) * 8
        func size() -> Int { Block.living + past.count * each }
        while past.count > Self.least, size() > limit { past.removeFirst(max(1, (past.count - Self.least) / 8)) }
    }
    /// Another layer, frame or choice of what to see; no step.
    public mutating func set(_ f: (inout Sprite) -> Void) { f(&sprite); key = nil }
    private func going(_ s: Sprite, to p: Sprite) -> Sprite { var s = s; s.go(layer: p.layer, frame: p.frame); return s }
    /// Goes to the place where the step was made, so that one sees what changes.
    public mutating func undo() -> Bool {
        guard let s = past.popLast() else { return false }
        future.append(s); key = nil; version += 1
        sprite = s.before.cels.count == s.after.cels.count && s.before.times.count == s.after.times.count ? going(s.before, to: s.after) : s.before
        return true
    }
    public mutating func redo() -> Bool {
        guard let s = future.popLast() else { return false }
        past.append(s); key = nil; version += 1
        sprite = s.after
        return true
    }
    public mutating func forget() { past = []; future = []; key = nil }
}
