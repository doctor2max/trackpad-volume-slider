import Foundation
import CoreAudio
import AudioToolbox

final class VolumeController {
    static let shared = VolumeController()

    private let audioQueue = DispatchQueue(label: "com.max.trackpadvolumeslider.audio", qos: .userInteractive)
    private let stateLock = NSLock()
    private var pendingVolume: Float? = nil
    private var isDrainScheduled: Bool = false
    private var lastAppliedVolume: Float = -1.0
    private var lastKnownMuted: Bool = false
    private var cachedDeviceID: AudioDeviceID = kAudioObjectUnknown
    private var cachedUseVirtualMain: Bool = true

    private init() {}

    func refreshDeviceCache() -> (volume: Float, muted: Bool) {
        guard let deviceID = defaultOutputDeviceID() else {
            return (0.5, false)
        }
        let useVirtual = supportsSettableVirtualMain(deviceID: deviceID)
        let muted = readMuted(deviceID: deviceID)
        let vol = readVolume(deviceID: deviceID, useVirtual: useVirtual)

        stateLock.lock()
        cachedDeviceID = deviceID
        cachedUseVirtualMain = useVirtual
        lastKnownMuted = muted
        lastAppliedVolume = muted ? 0.0 : vol
        pendingVolume = nil
        stateLock.unlock()

        return (vol, muted)
    }

    func getVolume() -> Float {
        guard let deviceID = defaultOutputDeviceID() else { return 0.5 }
        return readVolume(deviceID: deviceID, useVirtual: supportsSettableVirtualMain(deviceID: deviceID))
    }

    func isMuted() -> Bool {
        guard let deviceID = defaultOutputDeviceID() else { return false }
        return readMuted(deviceID: deviceID)
    }

    /// Non-blocking, coalesced volume update. Safe to call from high-frequency HID callbacks.
    /// Drops intermediate values so CoreAudio can NEVER build up a backlog.
    func setVolumeCoalesced(_ targetVolume: Float, completion: ((Float, Bool) -> Void)? = nil) {
        let clamped = max(0.0, min(1.0, targetVolume))

        stateLock.lock()
        pendingVolume = clamped
        let shouldSchedule = !isDrainScheduled
        if shouldSchedule {
            isDrainScheduled = true
        }
        stateLock.unlock()

        if shouldSchedule {
            audioQueue.async { [weak self] in
                self?.drainPendingVolume(completion: completion)
            }
        }
    }

    private func drainPendingVolume(completion: ((Float, Bool) -> Void)?) {
        while true {
            stateLock.lock()
            guard let target = pendingVolume else {
                isDrainScheduled = false
                stateLock.unlock()
                return
            }
            pendingVolume = nil
            var deviceID = cachedDeviceID
            var useVirtual = cachedUseVirtualMain
            let prevMuted = lastKnownMuted
            let prevApplied = lastAppliedVolume
            stateLock.unlock()

            if deviceID == kAudioObjectUnknown {
                if let fresh = defaultOutputDeviceID() {
                    deviceID = fresh
                    useVirtual = supportsSettableVirtualMain(deviceID: fresh)
                    stateLock.lock()
                    cachedDeviceID = deviceID
                    cachedUseVirtualMain = useVirtual
                    stateLock.unlock()
                } else {
                    continue
                }
            }

            if abs(target - prevApplied) < 0.002 && (target > 0.002 || prevMuted) {
                continue
            }

            writeVolume(target, deviceID: deviceID, useVirtual: useVirtual)

            let shouldMute = target <= 0.002
            if shouldMute != prevMuted {
                writeMuted(shouldMute, deviceID: deviceID)
            }

            stateLock.lock()
            lastAppliedVolume = target
            lastKnownMuted = shouldMute
            stateLock.unlock()

            if let completion = completion {
                DispatchQueue.main.async {
                    completion(target, shouldMute)
                }
            }
        }
    }

    // MARK: - CoreAudio Helpers

    private func defaultOutputDeviceID() -> AudioDeviceID? {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )

        guard status == noErr, deviceID != kAudioObjectUnknown else {
            return nil
        }
        return deviceID
    }

    private func supportsSettableVirtualMain(deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(deviceID, &address)
            && AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr
            && settable.boolValue
    }

    private func readVolume(deviceID: AudioDeviceID, useVirtual: Bool) -> Float {
        var volume = Float32(0.0)
        var size = UInt32(MemoryLayout<Float32>.size)

        if useVirtual {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &volume) == noErr {
                return max(0.0, min(1.0, volume))
            }
        }

        var chAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: 1
        )
        if AudioObjectHasProperty(deviceID, &chAddress),
           AudioObjectGetPropertyData(deviceID, &chAddress, 0, nil, &size, &volume) == noErr {
            return max(0.0, min(1.0, volume))
        }
        return 0.5
    }

    private func writeVolume(_ value: Float, deviceID: AudioDeviceID, useVirtual: Bool) {
        var vol = Float32(value)
        let size = UInt32(MemoryLayout<Float32>.size)

        if useVirtual {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &vol) == noErr {
                return
            }
        }

        for channel: UInt32 in [1, 2] {
            var chAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: channel
            )
            var chSettable: DarwinBoolean = false
            if AudioObjectHasProperty(deviceID, &chAddress),
               AudioObjectIsPropertySettable(deviceID, &chAddress, &chSettable) == noErr,
               chSettable.boolValue {
                AudioObjectSetPropertyData(deviceID, &chAddress, 0, nil, size, &vol)
            }
        }
    }

    private func readMuted(deviceID: AudioDeviceID) -> Bool {
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &address),
           AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted) == noErr {
            return muted != 0
        }
        return false
    }

    private func writeMuted(_ mute: Bool, deviceID: AudioDeviceID) {
        var muted: UInt32 = mute ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var settable: DarwinBoolean = false
        if AudioObjectHasProperty(deviceID, &address),
           AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr,
           settable.boolValue {
            AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &muted)
        }
    }
}
