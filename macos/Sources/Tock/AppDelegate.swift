import AppKit

/// Общие объекты приложения.
final class AppServices: ObservableObject {
    static let shared = AppServices()

    let director = SoundDirector()
    lazy var monitor = KeyMonitor(director: director)
    lazy var settings = SettingsWindow()

    @Published var hasKeyAccess = false
    @Published var inCall = false
    var micUser = ""

    func applyDockPolicy() {
        NSApp.setActivationPolicy(Prefs.shared.showInDock ? .regular : .accessory)
    }

    /// После пересборки система могла оставить запись от старой версии: тумблер включён, а доступа нет.
    /// Такую запись можно только удалить и выдать разрешение заново.
    func resetKeyAccess() {
        let reset = Process()
        reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        reset.arguments = ["reset", "ListenEvent", Bundle.main.bundleIdentifier ?? "io.github.dx0t1011.tock"]
        try? reset.run()
        reset.waitUntilExit()
        CGRequestListenEventAccess()
        openInputMonitoringPane()
    }

    func openInputMonitoringPane() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusMenu: StatusMenu?
    private var accessTimer: Timer?
    private var micTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let services = AppServices.shared
        let prefs = Prefs.shared

        installMainMenu()

        AudioOut.shared.setup(preferBuiltIn: prefs.builtInSpeakers)
        services.director.setTune(prefs.tuneID)
        SoundLibrary.shared.reloadCustom()
        SoundLibrary.shared.healSelection()
        SoundLibrary.shared.select(prefs.packID)

        Stats.shared.onLevelUp = { MascotController.shared.levelUp($0) }
        Stats.shared.onRecord = { MascotController.shared.newRecord() }
        Stats.shared.start()

        MascotController.shared.director = services.director
        MascotController.shared.openSettings = { services.settings.show() }
        MascotController.shared.refresh()

        statusMenu = StatusMenu()
        startKeyMonitoring()
        startMicWatch()

        if !services.hasKeyAccess {
            services.settings.show(page: .behavior)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Stats.shared.save()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        AppServices.shared.settings.show()
        return false
    }

    /// Переход через Cmd+Tab: иначе приложение активно, а на экране от него ничего нет.
    func applicationDidBecomeActive(_ notification: Notification) {
        guard Prefs.shared.showInDock, !AppServices.shared.settings.isVisible else { return }
        AppServices.shared.settings.show()
    }

    @objc private func showSettings() {
        AppServices.shared.settings.show()
    }

    /// Обычному приложению нужно своё меню: без него не работают Cmd+Q, Cmd+W и вставка текста.
    private func installMainMenu() {
        let main = NSMenu()

        let app = NSMenu()
        let settings = NSMenuItem(title: "Настройки…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        app.addItem(settings)
        app.addItem(.separator())
        app.addItem(withTitle: "Скрыть Tock", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Выйти из Tock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let edit = NSMenu(title: "Правка")
        edit.addItem(withTitle: "Вырезать", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Скопировать", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Вставить", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Выделить всё", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let window = NSMenu(title: "Окно")
        window.addItem(withTitle: "Свернуть", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Закрыть", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        for menu in [app, edit, window] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        NSApp.mainMenu = main
    }

    private func startKeyMonitoring() {
        let services = AppServices.shared
        if CGPreflightListenEventAccess() {
            services.hasKeyAccess = services.monitor.start()
        } else {
            CGRequestListenEventAccess()
        }

        guard !services.hasKeyAccess else { return }
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] timer in
            guard CGPreflightListenEventAccess(), services.monitor.start() else { return }
            services.hasKeyAccess = true
            timer.invalidate()
            self?.accessTimer = nil
        }
        RunLoop.main.add(timer, forMode: .common)
        accessTimer = timer
    }

    private func startMicWatch() {
        let check = {
            let users = AudioDevices.processesUsingMic()
            let inCall = !users.isEmpty
            live.pointee.inCall = inCall
            AppServices.shared.micUser = users.first ?? ""
            if AppServices.shared.inCall != inCall {
                AppServices.shared.inCall = inCall
            }
        }
        check()
        let timer = Timer(timeInterval: 3, repeats: true) { _ in check() }
        RunLoop.main.add(timer, forMode: .common)
        micTimer = timer
    }
}
