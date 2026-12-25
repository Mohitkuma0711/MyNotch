import AppKit
import Carbon.HIToolbox

/// One global keyboard shortcut via Carbon's RegisterEventHotKey.
/// Unlike key-event monitors, this needs no Accessibility permission.
@MainActor
final class HotKeyService {
    var onPress: (() -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    func apply(_ preset: HotKeyPreset) {
        unregister()
        guard let (keyCode, modifiers) = Self.keys(for: preset) else { return }
        installHandlerIfNeeded()
        let id = EventHotKeyID(signature: OSType(0x4D594E54), id: 1) // "MYNT"
        RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            let service = Unmanaged<HotKeyService>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { MainActor.assumeIsolated { service.onPress?() } }
            return noErr
        }, 1, &spec, context, &handlerRef)
    }

    private static func keys(for preset: HotKeyPreset) -> (UInt32, UInt32)? {
        switch preset {
        case .off: nil
        case .controlOptionN: (UInt32(kVK_ANSI_N), UInt32(controlKey | optionKey))
        case .controlOptionSpace: (UInt32(kVK_Space), UInt32(controlKey | optionKey))
        case .optionCommandN: (UInt32(kVK_ANSI_N), UInt32(optionKey | cmdKey))
        case .controlOptionCommandN: (UInt32(kVK_ANSI_N), UInt32(controlKey | optionKey | cmdKey))
        }
    }
}
