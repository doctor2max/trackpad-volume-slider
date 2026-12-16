import Foundation
import Cocoa
import ApplicationServices

enum SlideMode: String, CaseIterable {
    case volume = "volume"
    case brightness = "brightness"
    case timeline = "timeline"

    var arabicTitle: String {
        switch self {
        case .volume: return "الصوت (Volume)"
        case .brightness: return "سطوع الشاشة (Brightness)"
        case .timeline: return "شريط التايملاين (Timeline)"
        }
    }

    var shortArabic: String {
        switch self {
        case .volume: return "الصوت"
        case .brightness: return "السطوع"
        case .timeline: return "التايملاين"
        }
    }
}

struct TouchPointInfo {
    let id: Int32
    let state: Int32
    let x: Float
    let y: Float
    let isControlling: Bool
}

final class TrackpadManager {
    static let shared = TrackpadManager()

    private enum GestureState {
        case idle
        case armed(
            fingerIDs: Set<Int32>,
            startX: Float,
            startY: Float,
            startValue: Float,
            armedAt: CFAbsoluteTime
        )
        case sliding(
            fingerIDs: Set<Int32>,
            anchorX: Float,
            anchorValue: Float,
            lastSentValue: Float,
            timelineStepAnchorX: Float,
            timelineSteps: Int,
            lastUpdatedAt: CFAbsoluteTime
        )
    }

    private let lock = NSLock()
    private var state: GestureState = .idle
    private var previousActiveIDs: Set<Int32> = []
    private var isMonitoring: Bool = false

    // Cached settings (safe for lock-free high-frequency HID callback reads)
    private let defaults = UserDefaults.standard
    private var _isEnabled: Bool
    private var _stripHeight: Float
    private var _sensitivity: Float
    private var _invertDirection: Bool
    private var _showHUD: Bool
    private var _freezeCursor: Bool
    private var _requiredFingers: Int
    private var _slideMode: SlideMode
    private var _hotKeyPreset: HotKeyPreset

    // Cursor & scroll freeze event tap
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

    /// Sensitivity multiplier: 1.0 means full trackpad width = 100% travel.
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

    /// Number of fingers required on the top strip: 2 (default, prevents accidental touches) or 1.
    var requiredFingers: Int {
        get { _requiredFingers }
        set {
            let clamped = (newValue == 1) ? 1 : 2
            _requiredFingers = clamped
            defaults.set(clamped, forKey: "tvs_requiredFingers")
            resetGesture()
            DispatchQueue.main.async { self.onStateChanged?() }
        }
    }

    /// Target action controlled by the top strip: volume, brightness, or timeline scrubbing.
    var slideMode: SlideMode {
        get { _slideMode }
        set {
            _slideMode = newValue
            defaults.set(newValue.rawValue, forKey: "tvs_slideMode")
            resetGesture()
            DispatchQueue.main.async { self.onStateChanged?() }
        }
    }

    /// Global keyboard shortcut to toggle Enable / Pause.
    var hotKeyPreset: HotKeyPreset {
        get { _hotKeyPreset }
        set {
            _hotKeyPreset = newValue
            defaults.set(newValue.rawValue, forKey: "tvs_hotKeyPreset")
            HotKeyManager.shared.register(preset: newValue)
            DispatchQueue.main.async { self.onStateChanged?() }
        }
    }

    private(set) var connectedDeviceCount: Int = 0

    // Callbacks (invoked on Main Queue)
    var onHUDUpdate: ((HUDDisplayState) -> Void)?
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

        let savedFingers = defaults.integer(forKey: "tvs_requiredFingers")
        _requiredFingers = (savedFingers == 1 || savedFingers == 2) ? savedFingers : 2

        if let rawMode = defaults.string(forKey: "tvs_slideMode"), let mode = SlideMode(rawValue: rawMode) {
            _slideMode = mode
        } else {
            _slideMode = .volume
        }

        if let rawHK = defaults.string(forKey: "tvs_hotKeyPreset"), let hk = HotKeyPreset(rawValue: rawHK) {
            _hotKeyPreset = hk
        } else {
            _hotKeyPreset = .optCmdV
        }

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
        _ = BrightnessController.shared.refreshCache()
        HotKeyManager.shared.register(preset: _hotKeyPreset)

        let count = Int(mt_start_monitoring(globalMTCallback))
        connectedDeviceCount = max(0, count)
        isMonitoring = count > 0
        updateEventTap()
        DispatchQueue.main.async { self.onStateChanged?() }
        return count
    }

    func stopMonitoring() {
        mt_stop_monitoring()
        HotKeyManager.shared.unregister()
        isMonitoring = false
        connectedDeviceCount = 0
        disableEventTap()
        resetGesture()
    }

    func restartMonitoring() {
        mt_stop_monitoring()
        resetGesture()
        _ = VolumeController.shared.refreshDeviceCache()
        _ = BrightnessController.shared.refreshCache()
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

    // MARK: - Accessibility & Cursor/Scroll Freeze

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
        // Suppress both mouseMoved (1-finger) and scrollWheel (2-finger) while sliding on the top strip
        let mask = CGEventMask(1 << CGEventType.mouseMoved.rawValue)
            | CGEventMask(1 << CGEventType.scrollWheel.rawValue)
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

    fileprivate func shouldSuppressPointerOrScroll() -> Bool {
        guard _isEnabled, _freezeCursor else { return false }
        lock.lock()
        defer { lock.unlock() }
        let now = CFAbsoluteTimeGetCurrent()
        switch state {
        case .sliding(_, _, _, _, _, _, let lastUpdatedAt):
            return (now - lastUpdatedAt) < 0.22
        case .armed(_, _, _, _, let armedAt):
            return (now - armedAt) < 0.16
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
        let reqFingers = _requiredFingers
        let mode = _slideMode
        let now = CFAbsoluteTimeGetCurrent()

        var targetVolume: Float? = nil
        var targetBrightness: Float? = nil
        var timelineAction: (forward: Bool, stepCount: Int)? = nil
        var isCurrentlySliding = false
        var activeControlIDs: Set<Int32> = []

        lock.lock()
        let currentIDs = Set(activeTouches.map { $0.identifier })

        if !enabled || activeTouches.count != reqFingers {
            state = .idle
        } else {
            // Compute centroid across required fingers (works identically for 1 or 2 fingers)
            var sumX: Float = 0
            var sumY: Float = 0
            var minY: Float = 1.0
            for t in activeTouches {
                sumX += t.x
                sumY += t.y
                if t.y < minY { minY = t.y }
            }
            let cx = sumX / Float(reqFingers)
            let cy = sumY / Float(reqFingers)

            switch state {
            case .idle:
                // Anti-wander guard: at least one finger must have just touched down,
                // centroid must be inside top strip, and no finger far below the strip
                let hasNewTouch = !currentIDs.isSubset(of: previousActiveIDs)
                let minAllowedY = (reqFingers == 2) ? (topThreshold - 0.05) : topThreshold
                if hasNewTouch && cy >= topThreshold && minY >= minAllowedY {
                    let startVal: Float
                    switch mode {
                    case .volume:
                        let snap = VolumeController.shared.refreshDeviceCache()
                        startVal = snap.muted ? 0.0 : snap.volume
                    case .brightness:
                        startVal = BrightnessController.shared.refreshCache()
                    case .timeline:
                        startVal = 0.0
                    }
                    state = .armed(
                        fingerIDs: currentIDs,
                        startX: cx,
                        startY: cy,
                        startValue: startVal,
                        armedAt: now
                    )
                }

            case .armed(let fingerIDs, let startX, let startY, let startVal, _):
                if currentIDs != fingerIDs || cy < (topThreshold - 0.08) {
                    state = .idle
                } else {
                    let dx = cx - startX
                    let dy = cy - startY
                    if abs(dx) >= 0.010 && abs(dx) > abs(dy) * 1.15 {
                        isCurrentlySliding = true
                        activeControlIDs = fingerIDs
                        let signedDX = invert ? -dx : dx

                        switch mode {
                        case .volume:
                            let clamped = max(0.0, min(1.0, startVal + signedDX * sens))
                            targetVolume = clamped
                            state = .sliding(
                                fingerIDs: fingerIDs,
                                anchorX: startX,
                                anchorValue: startVal,
                                lastSentValue: clamped,
                                timelineStepAnchorX: cx,
                                timelineSteps: 0,
                                lastUpdatedAt: now
                            )
                        case .brightness:
                            let clamped = max(0.0, min(1.0, startVal + signedDX * sens))
                            targetBrightness = clamped
                            state = .sliding(
                                fingerIDs: fingerIDs,
                                anchorX: startX,
                                anchorValue: startVal,
                                lastSentValue: clamped,
                                timelineStepAnchorX: cx,
                                timelineSteps: 0,
                                lastUpdatedAt: now
                            )
                        case .timeline:
                            let fwd = signedDX > 0
                            timelineAction = (fwd, 1)
                            state = .sliding(
                                fingerIDs: fingerIDs,
                                anchorX: startX,
                                anchorValue: 0,
                                lastSentValue: 0,
                                timelineStepAnchorX: cx,
                                timelineSteps: 1,
                                lastUpdatedAt: now
                            )
                        }
                    } else if abs(dy) > 0.028 {
                        state = .idle
                    }
                }

            case .sliding(let fingerIDs, var anchorX, var anchorValue, var lastSentValue, var stepAnchorX, var stepCount, _):
                if currentIDs != fingerIDs || cy < (topThreshold - 0.14) {
                    state = .idle
                } else {
                    isCurrentlySliding = true
                    activeControlIDs = fingerIDs

                    switch mode {
                    case .volume, .brightness:
                        let dx = cx - anchorX
                        let raw = anchorValue + (invert ? -dx : dx) * sens
                        let clamped = max(0.0, min(1.0, raw))
                        if raw < 0.0 || raw > 1.0 {
                            anchorX = cx
                            anchorValue = clamped
                        }
                        if abs(clamped - lastSentValue) >= 0.004 {
                            lastSentValue = clamped
                            if mode == .volume {
                                targetVolume = clamped
                            } else {
                                targetBrightness = clamped
                            }
                        }

                    case .timeline:
                        // Discrete scrub step scaled by sensitivity (higher sensitivity = tighter steps)
                        let stepThreshold = max(0.018, 0.045 / sens)
                        let diff = cx - stepAnchorX
                        if abs(diff) >= stepThreshold {
                            let fwd = invert ? (diff < 0) : (diff > 0)
                            stepCount += 1
                            stepAnchorX = cx
                            timelineAction = (fwd, stepCount)
                        }
                    }

                    state = .sliding(
                        fingerIDs: fingerIDs,
                        anchorX: anchorX,
                        anchorValue: anchorValue,
                        lastSentValue: lastSentValue,
                        timelineStepAnchorX: stepAnchorX,
                        timelineSteps: stepCount,
                        lastUpdatedAt: now
                    )
                }
            }
        }

        previousActiveIDs = currentIDs
        lock.unlock()

        if let vol = targetVolume {
            VolumeController.shared.setVolumeCoalesced(vol) { [weak self] v, muted in
                self?.onHUDUpdate?(.volume(v, muted: muted))
            }
        } else if let bri = targetBrightness {
            BrightnessController.shared.setBrightnessCoalesced(bri) { [weak self] b in
                self?.onHUDUpdate?(.brightness(b))
            }
        } else if let tl = timelineAction {
            let posted = TimelineController.shared.scrub(forward: tl.forward)
            DispatchQueue.main.async { [weak self] in
                if posted {
                    self?.onHUDUpdate?(.timeline(forward: tl.forward, stepCount: tl.stepCount))
                } else {
                    self?.onHUDUpdate?(.permissionRequired("فعّل إذن إمكانية الوصول للتايملاين"))
                }
            }
        }

        if onTouchesUpdated != nil {
            let infos = activeTouches.map { t in
                TouchPointInfo(
                    id: t.identifier,
                    state: t.state,
                    x: t.x,
                    y: t.y,
                    isControlling: activeControlIDs.contains(t.identifier)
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
    if (type == .mouseMoved || type == .scrollWheel) && TrackpadManager.shared.shouldSuppressPointerOrScroll() {
        return nil
    }
    return Unmanaged.passUnretained(event)
}
