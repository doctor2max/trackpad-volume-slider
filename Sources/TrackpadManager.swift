import Foundation
import Cocoa
import ApplicationServices

struct TouchPointInfo {
    let id: Int32
    let state: Int32
    let x: Float
    let y: Float
    let isControllingVolume: Bool
}

final class TrackpadManager {
    static let shared = TrackpadManager()

    private enum GestureState {
        case idle
        case armed(fingerID: Int32, startX: Float, startY: Float, startVolume: Float, armedAt: CFAbsoluteTime)
        case sliding(fingerID: Int32, anchorX: Float, anchorVolume: Float, lastSentVolume: Float, lastUpdatedAt: CFAbsoluteTime)
    }

    private let lock = NSLock()
    private var state: GestureState = .idle
    private var previousActiveIDs: Set<Int32> = []
    private var isMonitoring: Bool = false

    // Cached settings (read on main/settings write, read lock-free in HID callback)
    private let defaults = UserDefaults.standard
    private var _isEnabled: Bool
    private var _stripHeight: Float
    private var _sensitivity: Float
    private var _invertDirection: Bool
    private var _showHUD: Bool
    private var _freezeCursor: Bool

    // Cursor freeze event tap
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    var isEnabled: Bool {
        get { _isEnabled }
        set {
            _isEnabled = newValue
            defaults.set(newValue, forKey: "tvs_enabled")
            if !newValue { resetGesture() }
            DispatchQueue.main.async { self.onStateChanged?() }
        }
    }

    /// Fraction of trackpad height from the top edge (0.05 ... 0.30). Default 0.12 (12% thin strip).
    var stripHeight: Float {
        get { _stripHeight }
        set {
            let clamped = max(0.05, min(0.30, newValue))
            _stripHeight = clamped
            defaults.set(clamped, forKey: "tvs_stripHeight")
            DispatchQueue.main.async { self.onStateChanged?() }
        }
    }

    /// Sensitivity multiplier: 1.0 means full trackpad width = 100% volume change.
    var sensitivity: Float {
        get { _sensitivity }
        set {
            let clamped = max(0.4, min(2.5, newValue))
            _sensitivity = clamped
            defaults.set(clamped, forKey: "tvs_sensitivity")
            DispatchQueue.main.async { self.onStateChanged?() }
        }
    }

    var invertDirection: Bool {
        get { _invertDirection }
        set {
            _invertDirection = newValue
            defaults.set(newValue, forKey: "tvs_invertDirection")
            DispatchQueue.main.async { self.onStateChanged?() }
        }
    }

    var showHUD: Bool {
        get { _showHUD }
        set {
            _showHUD = newValue
            defaults.set(newValue, forKey: "tvs_showHUD")
            DispatchQueue.main.async { self.onStateChanged?() }
        }
    }

    var freezeCursor: Bool {
        get { _freezeCursor }
        set {
            _freezeCursor = newValue
            defaults.set(newValue, forKey: "tvs_freezeCursor")
            updateEventTap()
            DispatchQueue.main.async { self.onStateChanged?() }
        }
    }

    private(set) var connectedDeviceCount: Int = 0

    // Callbacks (invoked on Main Queue)
    var onVolumeChanged: ((Float, Bool) -> Void)?
    var onTouchesUpdated: (([TouchPointInfo], Bool) -> Void)?
    var onStateChanged: (() -> Void)?

    private init() {
        _isEnabled = defaults.object(forKey: "tvs_enabled") as? Bool ?? true
        let savedStrip = defaults.float(forKey: "tvs_stripHeight")
        _stripHeight = savedStrip > 0.01 ? max(0.05, min(0.30, savedStrip)) : 0.12
        let savedSens = defaults.float(forKey: "tvs_sensitivity")
        _sensitivity = savedSens > 0.01 ? max(0.4, min(2.5, savedSens)) : 1.15
        _invertDirection = defaults.bool(forKey: "tvs_invertDirection")
        _showHUD = defaults.object(forKey: "tvs_showHUD") as? Bool ?? true
        _freezeCursor = defaults.bool(forKey: "tvs_freezeCursor")

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleSystemWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
    }

    @objc private func handleSystemWake() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.restartMonitoring()
        }
    }

    @discardableResult
    func startMonitoring() -> Int {
        _ = VolumeController.shared.refreshDeviceCache()
        let count = Int(mt_start_monitoring(globalMTCallback))
        connectedDeviceCount = max(0, count)
        isMonitoring = count > 0
        updateEventTap()
        DispatchQueue.main.async { self.onStateChanged?() }
        return count
    }

    func stopMonitoring() {
        mt_stop_monitoring()
        isMonitoring = false
        connectedDeviceCount = 0
        disableEventTap()
        resetGesture()
    }

    func restartMonitoring() {
        mt_stop_monitoring()
        resetGesture()
        _ = VolumeController.shared.refreshDeviceCache()
        let count = Int(mt_start_monitoring(globalMTCallback))
        connectedDeviceCount = max(0, count)
        isMonitoring = count > 0
        updateEventTap()
        DispatchQueue.main.async { self.onStateChanged?() }
    }

    private func resetGesture() {
        lock.lock()
        state = .idle
        previousActiveIDs.removeAll()
        lock.unlock()
    }

    // MARK: - Accessibility & Cursor Freeze

    func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func updateEventTap() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if self.freezeCursor && self.isAccessibilityTrusted(prompt: false) {
                self.enableEventTap()
            } else {
                self.disableEventTap()
            }
        }
    }

    private func enableEventTap() {
        guard eventTap == nil else { return }
        let mask = CGEventMask(1 << CGEventType.mouseMoved.rawValue)
        let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: globalEventTapCallback,
            userInfo: nil
        )
        guard let tap = tap else { return }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.eventTap = tap
        self.runLoopSource = source
    }

    private func disableEventTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            if let source = runLoopSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            }
            CFMachPortInvalidate(tap)
        }
        eventTap = nil
        runLoopSource = nil
    }

    fileprivate func shouldSuppressMouseMove() -> Bool {
        guard _isEnabled, _freezeCursor else { return false }
        lock.lock()
        defer { lock.unlock() }
        let now = CFAbsoluteTimeGetCurrent()
        switch state {
        case .sliding(_, _, _, _, let lastUpdatedAt):
            return (now - lastUpdatedAt) < 0.20
        case .armed(_, _, _, _, let armedAt):
            return (now - armedAt) < 0.14
        case .idle:
            return false
        }
    }

    fileprivate func reenableEventTapIfNeeded() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
    }

    // MARK: - Multitouch Frame Processing (Zero Blocking!)

    fileprivate func handleFrame(touches: UnsafePointer<MTSimpleTouch>?, count: Int32) {
        var activeTouches: [MTSimpleTouch] = []
        if let touches = touches, count > 0 {
            activeTouches.reserveCapacity(Int(count))
            for i in 0..<Int(count) {
                let t = touches[i]
                // States 3 (make touch) and 4 (touching) are active surface contacts
                if t.state == 3 || t.state == 4 {
                    activeTouches.append(t)
                }
            }
        }

        let enabled = _isEnabled
        let stripH = _stripHeight
        let topThreshold = 1.0 - stripH
        let sens = _sensitivity
        let invert = _invertDirection
        let now = CFAbsoluteTimeGetCurrent()

        var targetVolumeToApply: Float? = nil
        var isCurrentlySliding = false
        var activeFingerForVolume: Int32? = nil

        lock.lock()
        let currentIDs = Set(activeTouches.map { $0.identifier })

        if !enabled || activeTouches.count != 1 {
            state = .idle
        } else if let touch = activeTouches.first {
            switch state {
            case .idle:
                // Only arm if finger FIRST touched down inside the top thin strip
                let isNewTouch = !previousActiveIDs.contains(touch.identifier)
                if isNewTouch && touch.y >= topThreshold {
                    let snapshot = VolumeController.shared.refreshDeviceCache()
                    let startVol = snapshot.muted ? 0.0 : snapshot.volume
                    state = .armed(
                        fingerID: touch.identifier,
                        startX: touch.x,
                        startY: touch.y,
                        startVolume: startVol,
                        armedAt: now
                    )
                }

            case .armed(let fingerID, let startX, let startY, let startVol, _):
                if touch.identifier != fingerID || touch.y < (topThreshold - 0.08) {
                    state = .idle
                } else {
                    let dx = touch.x - startX
                    let dy = touch.y - startY
                    if abs(dx) >= 0.010 && abs(dx) > abs(dy) * 1.15 {
                        let rawVol = startVol + (invert ? -dx : dx) * sens
                        let clampedVol = max(0.0, min(1.0, rawVol))
                        state = .sliding(
                            fingerID: fingerID,
                            anchorX: startX,
                            anchorVolume: startVol,
                            lastSentVolume: clampedVol,
                            lastUpdatedAt: now
                        )
                        isCurrentlySliding = true
                        activeFingerForVolume = fingerID
                        targetVolumeToApply = clampedVol
                    } else if abs(dy) > 0.025 {
                        state = .idle
                    }
                }

            case .sliding(let fingerID, var anchorX, var anchorVolume, let lastSentVolume, _):
                if touch.identifier != fingerID || touch.y < (topThreshold - 0.14) {
                    state = .idle
                } else {
                    isCurrentlySliding = true
                    activeFingerForVolume = fingerID

                    // Pure position-based formula from anchorX: stops instantaneously with ZERO drift!
                    let dx = touch.x - anchorX
                    let rawVol = anchorVolume + (invert ? -dx : dx) * sens
                    let clampedVol = max(0.0, min(1.0, rawVol))

                    // Re-anchor smoothly if user pushes past 0% or 100% so reversing is instant
                    if rawVol < 0.0 || rawVol > 1.0 {
                        anchorX = touch.x
                        anchorVolume = clampedVol
                    }

                    if abs(clampedVol - lastSentVolume) >= 0.004 {
                        targetVolumeToApply = clampedVol
                        state = .sliding(
                            fingerID: fingerID,
                            anchorX: anchorX,
                            anchorVolume: anchorVolume,
                            lastSentVolume: clampedVol,
                            lastUpdatedAt: now
                        )
                    } else {
                        state = .sliding(
                            fingerID: fingerID,
                            anchorX: anchorX,
                            anchorVolume: anchorVolume,
                            lastSentVolume: lastSentVolume,
                            lastUpdatedAt: now
                        )
                    }
                }
            }
        }

        previousActiveIDs = currentIDs
        lock.unlock()

        if let targetVol = targetVolumeToApply {
            VolumeController.shared.setVolumeCoalesced(targetVol) { [weak self] vol, muted in
                self?.onVolumeChanged?(vol, muted)
            }
        }

        if onTouchesUpdated != nil {
            let infos = activeTouches.map { t in
                TouchPointInfo(
                    id: t.identifier,
                    state: t.state,
                    x: t.x,
                    y: t.y,
                    isControllingVolume: (activeFingerForVolume == t.identifier)
                )
            }
            DispatchQueue.main.async { [weak self] in
                self?.onTouchesUpdated?(infos, isCurrentlySliding)
            }
        }
    }
}

private let globalMTCallback: MTFrameCallback = { touches, count, _ in
    TrackpadManager.shared.handleFrame(touches: touches, count: count)
}

private let globalEventTapCallback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        TrackpadManager.shared.reenableEventTapIfNeeded()
        return Unmanaged.passUnretained(event)
    }
    if type == .mouseMoved && TrackpadManager.shared.shouldSuppressMouseMove() {
        return nil
    }
    return Unmanaged.passUnretained(event)
}
