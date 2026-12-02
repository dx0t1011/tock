import AppKit

/// Borderless floating panel, shown near the menu bar. Used instead of a popover so it
/// does not depend on a visible status item anchor.
final class PanelWindow: NSPanel {
    init(content: NSViewController) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 560),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        contentViewController = content
        setContentSize(NSSize(width: 380, height: 560))
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovableByWindowBackground = true
        appearance = NSAppearance(named: .aqua)
    }

    override var canBecomeKey: Bool { true }
}
