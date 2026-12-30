import Foundation
import Observation
import PixelCore

/// What goes into the working copy.
struct Work: Sendable { var sprite: Sprite, origin: Origin? }

/// Writes the working copy: two seconds after the last change, and at the latest five seconds after the first one.
@MainActor @Observable final class Keeper {
    /// Why it cannot be written, in words for the user.
    private(set) var problem: String?
    private(set) var isDirty = false
    @ObservationIgnored var pause = 2.0
    @ObservationIgnored var most = 5.0
    @ObservationIgnored var retry = 8.0
    @ObservationIgnored private var copy: WorkCopy?
    @ObservationIgnored private var next: Work?
    @ObservationIgnored private var first: Date?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var isWriting = false
    /// Goes up with everything that was written while somebody waited: what began before that is old.
    @ObservationIgnored private var finished = 0
    /// Only for this: a file of the user on a slow disk can never hold it up.
    @ObservationIgnored private let queue = DispatchQueue(label: "org.novrin.pixel.keeper", qos: .utility)
    @ObservationIgnored var onWritten: () -> Void = {}

    func open(_ c: WorkCopy?) { timer?.cancel(); timer = nil; copy = c; next = nil; first = nil; isDirty = false; problem = nil }
    func changed(_ w: Work) {
        guard copy != nil else { return }
        next = w; isDirty = true
        if first == nil { first = .now }
        plan(problem == nil ? pause : retry)
    }
    private func plan(_ wait: Double) {
        guard !isWriting, next != nil else { return }
        timer?.cancel()
        let left = max(0, min(wait, problem == nil ? most - Date.now.timeIntervalSince(first ?? .now) : wait))
        timer = Task { [weak self] in try? await Task.sleep(for: .seconds(left)); if !Task.isCancelled { self?.write() } }
    }
    private func write() {
        guard let copy, let w = next, !isWriting else { return }
        timer?.cancel(); timer = nil
        next = nil; first = nil; isWriting = true
        let number = finished
        queue.async { [weak self] in
            let r = Result { try copy.save(w.sprite, w.origin) }
            Task { @MainActor in self?.wrote(copy, w, r, number) }
        }
    }
    private func wrote(_ c: WorkCopy, _ w: Work, _ r: Result<Void, any Error>, _ number: Int) {
        guard number == finished else { isWriting = false; return plan(problem == nil ? pause : retry) }
        guard c === copy else { isWriting = false; return plan(0) }
        isWriting = false
        switch r {
        case .success: problem = nil
        case .failure(let e): problem = (e as? Trouble)?.text ?? e.localizedDescription; if next == nil { next = w; first = .now }
        }
        isDirty = next != nil
        if next != nil { plan(problem == nil ? pause : retry) }
        onWritten()
    }
    func saveSoon() { if next != nil { write() } }
    /// Writes now and waits for it. True when all is on the disk.
    @discardableResult func finish(_ w: Work) -> Bool {
        guard let copy else { return true }
        timer?.cancel(); timer = nil
        let r = queue.sync { Result { try copy.save(w.sprite, w.origin) } }
        finished += 1
        next = nil; first = nil; isDirty = false
        if case .failure(let e) = r { problem = (e as? Trouble)?.text ?? e.localizedDescription; next = w; first = .now; isDirty = true; plan(retry); return false }
        problem = nil
        return true
    }
    /// Deletes the working copy, after what is being written.
    func discard() { guard let c = copy else { return }; open(nil); queue.async { c.discard() } }
    func wait() { queue.sync {} }
    #if DEBUG
    func pretend(_ t: String) { problem = t }
    #endif
}
