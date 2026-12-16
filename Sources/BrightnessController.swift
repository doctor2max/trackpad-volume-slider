import Foundation
import CoreGraphics

final class BrightnessController {
    static let shared = BrightnessController()

    private typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private var handle: UnsafeMutableRawPointer?
    private var getFn: GetBrightnessFn?
    private var setFn: SetBrightnessFn?

    private let queue = DispatchQueue(label: "com.max.trackpadvolumeslider.brightness", qos: .userInteractive)
    private let stateLock = NSLock()
    private var pendingBrightness: Float? = nil
    private var isDrainScheduled: Bool = false
    private var lastApplied: Float = -1.0

    private init() {
        loadDisplayServices()
    }

    private func loadDisplayServices() {
        guard handle == nil else { return }
        handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
        guard let h = handle else { return }
        if let sym = dlsym(h, "DisplayServicesGetBrightness") {
            getFn = unsafeBitCast(sym, to: GetBrightnessFn.self)
        }
        if let sym = dlsym(h, "DisplayServicesSetBrightness") {
            setFn = unsafeBitCast(sym, to: SetBrightnessFn.self)
        }
    }

    func getBrightness() -> Float {
        if let getFn = getFn {
            var val: Float = 0.5
            let err = getFn(CGMainDisplayID(), &val)
            if err == 0 {
                return max(0.0, min(1.0, val))
            }
        }
        return 0.5
    }

    func refreshCache() -> Float {
        let current = getBrightness()
        stateLock.lock()
        lastApplied = current
        pendingBrightness = nil
        stateLock.unlock()
        return current
    }

    func setBrightnessCoalesced(_ target: Float, completion: ((Float) -> Void)? = nil) {
        let clamped = max(0.0, min(1.0, target))

        stateLock.lock()
        pendingBrightness = clamped
        let shouldSchedule = !isDrainScheduled
        if shouldSchedule {
            isDrainScheduled = true
        }
        stateLock.unlock()

        if shouldSchedule {
            queue.async { [weak self] in
                self?.drainPending(completion: completion)
            }
        }
    }

    private func drainPending(completion: ((Float) -> Void)?) {
        while true {
            stateLock.lock()
            guard let target = pendingBrightness else {
                isDrainScheduled = false
                stateLock.unlock()
                return
            }
            pendingBrightness = nil
            let prev = lastApplied
            stateLock.unlock()

            if abs(target - prev) < 0.004 {
                continue
            }

            if let setFn = setFn {
                _ = setFn(CGMainDisplayID(), target)
            }

            stateLock.lock()
            lastApplied = target
            stateLock.unlock()

            if let completion = completion {
                DispatchQueue.main.async {
                    completion(target)
                }
            }
        }
    }
}
