import Foundation
import CoreGraphics

final class TimelineController {
    static let shared = TimelineController()

    private let queue = DispatchQueue(label: "com.max.trackpadvolumeslider.timeline", qos: .userInteractive)

    private init() {}

    /// Sends a Right Arrow (forward) or Left Arrow (backward) key event to scrub active video/timeline apps.
    func scrub(forward: Bool) {
        queue.async {
            let keyCode: CGKeyCode = forward ? 124 : 123 // 124 = Right Arrow, 123 = Left Arrow
            guard let src = CGEventSource(stateID: .hidSystemState),
                  let keyDown = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true),
                  let keyUp = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) else {
                return
            }
            keyDown.flags = []
            keyUp.flags = []
            keyDown.post(tap: .cghidEventTap)
            keyUp.post(tap: .cghidEventTap)
        }
    }
}
