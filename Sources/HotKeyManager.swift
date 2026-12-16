import Foundation
import Carbon

enum HotKeyPreset: String, CaseIterable {
    case optCmdV = "opt_cmd_v"
    case ctrlOptV = "ctrl_opt_v"
    case ctrlOptSpace = "ctrl_opt_space"
    case optCmdS = "opt_cmd_s"
    case disabled = "disabled"

    var displayTitle: String {
        switch self {
        case .optCmdV: return "⌥ ⌘ V (افتراضي)"
        case .ctrlOptV: return "⌃ ⌥ V"
        case .ctrlOptSpace: return "⌃ ⌥ Space"
        case .optCmdS: return "⌥ ⌘ S"
        case .disabled: return "معطّل (بدون اختصار)"
        }
    }

    var shortLabel: String {
        switch self {
        case .optCmdV: return "⌥⌘V"
        case .ctrlOptV: return "⌃⌥V"
        case .ctrlOptSpace: return "⌃⌥Space"
        case .optCmdS: return "⌥⌘S"
        case .disabled: return ""
        }
    }

    var keyCode: UInt32 {
        switch self {
        case .optCmdV, .ctrlOptV: return UInt32(kVK_ANSI_V)
        case .ctrlOptSpace: return UInt32(kVK_Space)
        case .optCmdS: return UInt32(kVK_ANSI_S)
        case .disabled: return 0
        }
    }

    var modifiers: UInt32 {
        switch self {
        case .optCmdV, .optCmdS: return UInt32(optionKey | cmdKey)
        case .ctrlOptV, .ctrlOptSpace: return UInt32(controlKey | optionKey)
        case .disabled: return 0
        }
    }
}

final class HotKeyManager {
    static let shared = HotKeyManager()

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    var onHotKeyPressed: (() -> Void)?

    private let hotKeyID = EventHotKeyID(signature: OSType(0x54565331), id: 1) // 'TVS1'

    private init() {
        installHandler()
    }

    private func installHandler() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            globalHotKeyCallback,
            1,
            &eventSpec,
            nil,
            &eventHandlerRef
        )
    }

    func register(preset: HotKeyPreset) {
        unregister()
        guard preset != .disabled else { return }

        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            preset.keyCode,
            preset.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr {
            self.hotKeyRef = ref
        }
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }

    fileprivate func handlePressed() {
        DispatchQueue.main.async { [weak self] in
            self?.onHotKeyPressed?()
        }
    }
}

private let globalHotKeyCallback: EventHandlerUPP = { _, _, _ in
    HotKeyManager.shared.handlePressed()
    return noErr
}
