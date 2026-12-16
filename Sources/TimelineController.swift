import Foundation
import CoreGraphics
import ApplicationServices

final class TimelineController {
    static let shared = TimelineController()

    private let queue = DispatchQueue(label: "com.max.trackpadvolumeslider.timeline", qos: .userInteractive)

    private init() {}

    /// Sends a Right Arrow (forward) or Left Arrow (backward) key event to scrub active video/timeline apps.
    /// Returns false if Accessibility permission is missing.
    @discardableResult
    func scrub(forward: Bool) -> Bool {
        guard AXIsProcessTrusted() else {
            return false
        }

        queue.async {
            let keyCode: CGKeyCode = forward ? 124 : 123 // 124 = Right Arrow, 123 = Left Arrow
            let src = CGEventSource(stateID: .combinedSessionState)
            guard let keyDown = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true),
                  let keyUp = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) else {
                return
            }
            keyDown.flags = []
            keyUp.flags = []
            keyDown.post(tap: .cghidEventTap)
            // Small hold delay so browsers (Chrome/Safari) and video players reliably register the key press
            usleep(15_000)
            keyUp.post(tap: .cghidEventTap)
        }
        return true
    }
}
