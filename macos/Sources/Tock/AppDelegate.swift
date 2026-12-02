import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var panel: PanelWindow!
    private var monitor: KeyMonitor?
    private let silence = SilenceWatcher()
    private let services = AppServices.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        AudioOut.shared.setup(preferBuiltIn: Prefs.shared.builtInSpeakers)
        services.director.setTune(Prefs.shared.tuneID)
        SoundLibrary.shared.reloadCustom()
        SoundLibrary.shared.select(Prefs.shared.packID)
        Stats.shared.start()

        let monitor = KeyMonitor(director: services.director)
        _ = monitor.start()
        self.monitor = monitor
        silence.start()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = TrayIcon.make()
            button.toolTip = nil
            button.action = #selector(togglePanel)
            button.target = self
        }

        panel = PanelWindow(content: PanelViewController())

        HotKey.install()
        NotificationCenter.default.addObserver(
            self, selector: #selector(togglePanel), name: .toggleTockPanel, object: nil
        )

        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.showPanel()
        }
    }

    @objc private func togglePanel() {
        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            showPanel()
        }
    }

    private func showPanel() {
        guard let screen = NSScreen.main else { return }
        let frame = screen.visibleFrame
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: frame.maxX - size.width - 12, y: frame.maxY - size.height - 12))
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }
}
