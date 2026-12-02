import Carbon.HIToolbox
import AppKit

extension Notification.Name {
    static let toggleTockPanel = Notification.Name("toggleTockPanel")
}

/// Global ⌘⇧T shortcut. Carbon hot keys do not require Input Monitoring permission.
enum HotKey {
    private static var reference: EventHotKeyRef?

    static func install() {
        var id = EventHotKeyID(signature: OSType(0x544F434B), id: 1)
        RegisterEventHotKey(
            UInt32(kVK_ANSI_T),
            UInt32(cmdKey | shiftKey),
            id,
            GetApplicationEventTarget(),
            0,
            &reference
        )

        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, _ -> OSStatus in
                NotificationCenter.default.post(name: .toggleTockPanel, object: nil)
                return noErr
            },
            1,
            &spec,
            nil,
            nil
        )
    }
}
