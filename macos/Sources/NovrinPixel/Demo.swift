#if DEBUG
import AppKit
@MainActor enum Demo { static func runIfAsked(_ a: AppDelegate) -> Bool { false } }
#endif
