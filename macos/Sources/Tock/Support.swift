import AppKit

/// Minimal placeholders so the reused sound engine compiles without the original UI layer.
final class MascotController {
    static let shared = MascotController()
    func refresh() {}
    func levelUp(_ level: Int) {}
    func newRecord() {}
    func key(_ info: KeyInfo) {}
    func capsLock(_ isOn: Bool) {}
}

final class AppServices {
    static let shared = AppServices()
    let director = SoundDirector()
    func applyDockPolicy() {
        NSApp.setActivationPolicy(Prefs.shared.showInDock ? .regular : .accessory)
    }
}
