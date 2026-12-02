import AppKit

/// Значок в строке меню и его меню.
final class StatusMenu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()

    override init() {
        super.init()
        menu.delegate = self
        item.menu = menu
        item.button?.toolTip = "Tock"
        updateIcon()
    }

    private func updateIcon() {
        item.button?.image = StatusMenu.icon(isOn: Prefs.shared.soundOn)
    }

    /// Крестовина свича в корпусе. Шаблонный значок сам подстраивается под тему меню.
    static func icon(isOn: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setFill()
            NSColor.black.setStroke()

            let housing = NSBezierPath(roundedRect: NSRect(x: 2, y: 2, width: 14, height: 14), xRadius: 4, yRadius: 4)
            let stem = NSBezierPath(roundedRect: NSRect(x: 7.6, y: 4.8, width: 2.8, height: 8.4), xRadius: 0.8, yRadius: 0.8)
            stem.append(NSBezierPath(roundedRect: NSRect(x: 4.8, y: 7.6, width: 8.4, height: 2.8), xRadius: 0.8, yRadius: 0.8))
            if isOn {
                housing.fill()
                NSGraphicsContext.current?.compositingOperation = .destinationOut
                stem.fill()
            } else {
                housing.lineWidth = 1.4
                housing.stroke()
                stem.fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuild()
    }

    private func add(_ title: String, action: Selector?, checked: Bool = false, key: String = "", to target: NSMenu? = nil, represented: Any? = nil) {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
        entry.target = self
        entry.state = checked ? .on : .off
        entry.representedObject = represented
        (target ?? menu).addItem(entry)
    }

    private func rebuild() {
        menu.removeAllItems()
        let prefs = Prefs.shared
        let library = SoundLibrary.shared
        let services = AppServices.shared

        if !services.hasKeyAccess {
            add("⚠️ Дать доступ к клавиатуре…", action: #selector(openAccess))
            menu.addItem(.separator())
        }

        add("Звуки включены", action: #selector(toggleSound), checked: prefs.soundOn)
        add("Звук мыши", action: #selector(toggleMouse), checked: prefs.clicks)
        if services.inCall && prefs.quietInCalls {
            let note = NSMenuItem(title: "Тихо: микрофон занят (\(services.micUser))", action: nil, keyEquivalent: "")
            note.isEnabled = false
            menu.addItem(note)
        }

        let volume = NSMenuItem()
        volume.view = VolumeRow()
        menu.addItem(volume)
        menu.addItem(.separator())

        for id in prefs.pinned {
            if let pack = library.info(id) {
                add(pack.name, action: #selector(pickPack(_:)), checked: pack.id == prefs.packID, represented: pack.id)
            }
        }

        let all = NSMenuItem(title: "Все звуки", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for group in PackGroup.allCases {
            let packs = library.packs.filter { $0.group == group }
            guard !packs.isEmpty else { continue }
            if submenu.numberOfItems > 0 { submenu.addItem(.separator()) }
            submenu.addItem(NSMenuItem.sectionHeader(title: group.rawValue))
            for pack in packs {
                add(pack.name, action: #selector(pickPack(_:)), checked: pack.id == prefs.packID, to: submenu, represented: pack.id)
            }
        }
        all.submenu = submenu
        menu.addItem(all)

        if library.info(prefs.packID)?.musical == true {
            add("Играть мелодию", action: #selector(toggleSong), checked: prefs.songMode)
        }
        menu.addItem(.separator())

        add("Маскот на экране", action: #selector(toggleMascot), checked: prefs.mascotOn)
        let stats = Stats.shared
        let line = NSMenuItem(title: "Сегодня: \(stats.today.keys.grouped) нажатий · уровень \(stats.level)", action: nil, keyEquivalent: "")
        line.isEnabled = false
        menu.addItem(line)
        menu.addItem(.separator())

        add("Настройки…", action: #selector(openSettings), key: ",")
        add("Выйти из Tock", action: #selector(quit), key: "q")
    }

    @objc private func toggleSound() {
        Prefs.shared.soundOn.toggle()
        updateIcon()
    }

    @objc private func toggleMouse() {
        Prefs.shared.clicks.toggle()
    }

    @objc private func toggleSong() {
        Prefs.shared.songMode.toggle()
    }

    @objc private func toggleMascot() {
        Prefs.shared.mascotOn.toggle()
    }

    @objc private func pickPack(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        Prefs.shared.packID = id
        SoundLibrary.shared.select(id) { AppServices.shared.director.preview() }
    }

    @objc private func openAccess() {
        AppServices.shared.settings.show(page: .behavior)
        AppServices.shared.openInputMonitoringPane()
    }

    @objc private func openSettings() {
        AppServices.shared.settings.show()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

private final class VolumeRow: NSView {
    private let slider = NSSlider(value: Prefs.shared.volume, minValue: 0, maxValue: 1, target: nil, action: nil)

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 240, height: 30))
        let low = NSImageView(image: NSImage(systemSymbolName: "speaker.fill", accessibilityDescription: "Тише") ?? NSImage())
        let high = NSImageView(image: NSImage(systemSymbolName: "speaker.wave.3.fill", accessibilityDescription: "Громче") ?? NSImage())
        low.frame = NSRect(x: 14, y: 7, width: 16, height: 16)
        high.frame = NSRect(x: 208, y: 7, width: 22, height: 16)
        low.contentTintColor = .secondaryLabelColor
        high.contentTintColor = .secondaryLabelColor
        slider.frame = NSRect(x: 36, y: 4, width: 166, height: 22)
        slider.target = self
        slider.action = #selector(changed)
        slider.isContinuous = true
        addSubview(low)
        addSubview(slider)
        addSubview(high)
    }

    required init?(coder: NSCoder) {
        nil
    }

    @objc private func changed() {
        Prefs.shared.volume = slider.doubleValue
    }
}
