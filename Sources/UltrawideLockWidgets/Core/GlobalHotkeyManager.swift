import Carbon
import Foundation

/// Registers global macOS hotkeys via Carbon so you can enter Live Studio Customize Mode (`⌥⌘E`)
/// or toggle Lock Layer 400 Preview (`⌥⌘L`) from anywhere without switching apps.
@MainActor
public final class GlobalHotkeyManager {
    public static let shared = GlobalHotkeyManager()

    public var onToggleStudioMode: (() -> Void)?
    public var onToggleLockPreview: (() -> Void)?

    private var studioHotKeyRef: EventHotKeyRef?
    private var previewHotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    private init() {}

    public func registerDefaults() {
        unregister()

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, eventRef, _ -> OSStatus in
            guard let eventRef else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let err = GetEventParameter(
                eventRef,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard err == noErr else { return err }

            Task { @MainActor in
                switch hotKeyID.id {
                case 1:
                    GlobalHotkeyManager.shared.onToggleStudioMode?()
                case 2:
                    GlobalHotkeyManager.shared.onToggleLockPreview?()
                default:
                    break
                }
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventSpec,
            nil,
            &eventHandlerRef
        )

        let signature: OSType = 0x554C5753 // 'ULWS'
        let modifiers = UInt32(cmdKey | optionKey)

        // ⌥⌘E -> Toggle Studio Customize Mode (kVK_ANSI_E = 14)
        let studioID = EventHotKeyID(signature: signature, id: 1)
        RegisterEventHotKey(UInt32(kVK_ANSI_E), modifiers, studioID, GetApplicationEventTarget(), 0, &studioHotKeyRef)

        // ⌥⌘L -> Toggle Lock Screen Layer 400 Preview (kVK_ANSI_L = 37)
        let previewID = EventHotKeyID(signature: signature, id: 2)
        RegisterEventHotKey(UInt32(kVK_ANSI_L), modifiers, previewID, GetApplicationEventTarget(), 0, &previewHotKeyRef)
    }

    public func unregister() {
        if let ref = studioHotKeyRef { UnregisterEventHotKey(ref); studioHotKeyRef = nil }
        if let ref = previewHotKeyRef { UnregisterEventHotKey(ref); previewHotKeyRef = nil }
        if let h = eventHandlerRef { RemoveEventHandler(h); eventHandlerRef = nil }
    }
}
