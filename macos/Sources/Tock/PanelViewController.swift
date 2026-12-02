import AppKit

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

class GlassCapsule: NSView {
    init(radius: CGFloat = 16) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.55).cgColor
        layer?.cornerRadius = radius
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.75).cgColor
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.10
        layer?.shadowRadius = 12
        layer?.shadowOffset = CGSize(width: 0, height: 4)
    }

    required init?(coder: NSCoder) { nil }
}

final class PackRow: GlassCapsule {
    let packID: String
    var onPick: ((String) -> Void)?

    init(pack: PackInfo, selected: Bool) {
        packID = pack.id
        super.init()
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 56).isActive = true

        if selected {
            layer?.backgroundColor = NSColor(calibratedRed: 0.36, green: 0.55, blue: 0.94, alpha: 0.22).cgColor
            layer?.borderColor = NSColor(calibratedRed: 0.36, green: 0.55, blue: 0.94, alpha: 0.55).cgColor
        }

        let title = NSTextField(labelWithString: pack.name)
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.textColor = NSColor(calibratedWhite: 0.10, alpha: 1)
        title.translatesAutoresizingMaskIntoConstraints = false

        let detail = NSTextField(labelWithString: pack.note)
        detail.font = .systemFont(ofSize: 10.5, weight: .regular)
        detail.textColor = NSColor(calibratedWhite: 0.42, alpha: 1)
        detail.translatesAutoresizingMaskIntoConstraints = false

        addSubview(title)
        addSubview(detail)
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            title.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            detail.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            detail.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 1),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override func mouseDown(with event: NSEvent) {
        onPick?(packID)
    }
}

final class PanelViewController: NSViewController {
    private let tabs = NSSegmentedControl(
        labels: ["Sounds", "Keys", "Silence", "About"],
        trackingMode: .selectOne,
        target: nil,
        action: nil
    )
    private var selected = 0

    override func loadView() {
        let root = NSVisualEffectView()
        root.material = .underWindowBackground
        root.blendingMode = .behindWindow
        root.state = .active
        root.appearance = NSAppearance(named: .aqua)
        root.wantsLayer = true
        root.layer?.cornerRadius = 24
        root.layer?.masksToBounds = true
        view = root
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if let raw = ProcessInfo.processInfo.environment["TOCK_TAB"], let tab = Int(raw), (0...3).contains(tab) {
            selected = tab
        }
        rebuild()
    }

    @objc private func closePanel() {
        view.window?.orderOut(nil)
    }

    @objc private func pickTab() {
        selected = tabs.selectedSegment
        rebuild()
    }

    private func rebuild() {
        view.subviews.forEach { $0.removeFromSuperview() }

        let header = NSTextField(labelWithString: "Tock")
        header.font = .systemFont(ofSize: 20, weight: .semibold)
        header.textColor = NSColor(calibratedWhite: 0.10, alpha: 1)
        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)

        let subtitle = NSTextField(labelWithString: "Keyboard sounds")
        subtitle.font = .systemFont(ofSize: 11, weight: .regular)
        subtitle.textColor = NSColor(calibratedWhite: 0.40, alpha: 1)
        subtitle.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(subtitle)

        tabs.selectedSegment = selected
        tabs.target = self
        tabs.action = #selector(pickTab)
        tabs.segmentStyle = .rounded
        tabs.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tabs)

        let close = NSButton(title: "✕", target: self, action: #selector(closePanel))
        close.isBordered = false
        close.font = .systemFont(ofSize: 13, weight: .medium)
        close.contentTintColor = NSColor(calibratedWhite: 0.35, alpha: 1)
        close.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(close)

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        view.addSubview(scroll)

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        scroll.documentView = document

        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            header.topAnchor.constraint(equalTo: view.topAnchor, constant: 16),
            subtitle.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            subtitle.topAnchor.constraint(equalTo: header.bottomAnchor, constant: -1),
            tabs.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            tabs.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            tabs.topAnchor.constraint(equalTo: subtitle.bottomAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: tabs.bottomAnchor, constant: 10),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: document.topAnchor),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            close.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            close.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])

        switch selected {
        case 0: buildSounds(stack)
        case 1: buildKeys(stack)
        case 2: buildSilence(stack)
        default: buildAbout(stack)
        }
    }

    // MARK: Sounds

    private func buildSounds(_ stack: NSStackView) {
        for group in PackGroup.allCases {
            let packs = SoundLibrary.shared.packs.filter { $0.group == group }
            guard !packs.isEmpty else { continue }
            let header = sectionHeader(group.rawValue.uppercased())
            stack.addArrangedSubview(header)
            for pack in packs {
                let row = PackRow(pack: pack, selected: pack.id == Prefs.shared.packID)
                row.onPick = { id in
                    SoundLibrary.shared.select(id)
                    Prefs.shared.packID = id
                    self.rebuild()
                }
                stack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalToConstant: 344).isActive = true
            }
            stack.setCustomSpacing(14, after: stack.arrangedSubviews.last!)
        }
    }

    // MARK: Keys

    private func buildKeys(_ stack: NSStackView) {
        stack.addArrangedSubview(sectionHeader("PLAYBACK"))
        stack.addArrangedSubview(toggleRow("Release sounds", isOn: Prefs.shared.release) { Prefs.shared.release = $0 })
        stack.addArrangedSubview(toggleRow("Modifier sounds", isOn: Prefs.shared.modifiers) { Prefs.shared.modifiers = $0 })
        stack.addArrangedSubview(toggleRow("Mouse clicks", isOn: Prefs.shared.clicks) { Prefs.shared.clicks = $0 })
        stack.addArrangedSubview(toggleRow("Stereo width", isOn: Prefs.shared.stereo) { Prefs.shared.stereo = $0 })

        stack.setCustomSpacing(16, after: stack.arrangedSubviews.last!)
        stack.addArrangedSubview(sectionHeader("VOLUME"))
        stack.addArrangedSubview(sliderRow(value: Prefs.shared.volume) { Prefs.shared.volume = $0 })
    }

    // MARK: Silence

    private func buildSilence(_ stack: NSStackView) {
        stack.addArrangedSubview(sectionHeader("AUTOMATIC SILENCE"))
        stack.addArrangedSubview(toggleRow("Silence in calls and passwords", isOn: Prefs.shared.quietInCalls) {
            Prefs.shared.quietInCalls = $0
        })
        let note = NSTextField(wrappingLabelWithString:
            "Tock mutes while a password field is focused or a supported call app is in front. "
            + "No screen contents or typed characters are read.")
        note.font = .systemFont(ofSize: 11)
        note.textColor = NSColor(calibratedWhite: 0.40, alpha: 1)
        note.translatesAutoresizingMaskIntoConstraints = false
        note.widthAnchor.constraint(equalToConstant: 344).isActive = true
        stack.addArrangedSubview(note)
    }

    // MARK: About

    private func buildAbout(_ stack: NSStackView) {
        stack.addArrangedSubview(sectionHeader("ABOUT"))
        let version = NSTextField(wrappingLabelWithString: "Tock 0.2.0 · MIT licence\nRecorded packs keep their own licences (see CREDITS.md).")
        version.font = .systemFont(ofSize: 11)
        version.textColor = NSColor(calibratedWhite: 0.35, alpha: 1)
        version.translatesAutoresizingMaskIntoConstraints = false
        version.widthAnchor.constraint(equalToConstant: 344).isActive = true
        stack.addArrangedSubview(version)
        stack.setCustomSpacing(16, after: version)

        let reset = NSButton(title: "Reset settings", target: self, action: #selector(resetSettings))
        reset.bezelStyle = .rounded
        stack.addArrangedSubview(reset)
    }

    @objc private func resetSettings() {
        let defaults = UserDefaults.standard
        for key in ["soundOn", "volume", "stereo", "release", "clicks", "modifiers", "quietInCalls"] {
            defaults.removeObject(forKey: key)
        }
        rebuild()
    }

    // MARK: Helpers

    private func sectionHeader(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 10, weight: .semibold)
        label.textColor = NSColor(calibratedWhite: 0.45, alpha: 1)
        return label
    }

    private func toggleRow(_ title: String, isOn: Bool, onChange: @escaping (Bool) -> Void) -> GlassCapsule {
        let row = ToggleRow(title: title, isOn: isOn, onChange: onChange)
        row.translatesAutoresizingMaskIntoConstraints = false
        row.heightAnchor.constraint(equalToConstant: 52).isActive = true
        row.widthAnchor.constraint(equalToConstant: 344).isActive = true
        return row
    }

    private func sliderRow(value: Double, onChange: @escaping (Double) -> Void) -> GlassCapsule {
        let row = SliderRow(value: value, onChange: onChange)
        row.translatesAutoresizingMaskIntoConstraints = false
        row.heightAnchor.constraint(equalToConstant: 52).isActive = true
        row.widthAnchor.constraint(equalToConstant: 344).isActive = true
        return row
    }
}

final class ToggleRow: GlassCapsule {
    private let onChange: (Bool) -> Void

    init(title: String, isOn: Bool, onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        super.init()
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 12.5, weight: .medium)
        label.textColor = NSColor(calibratedWhite: 0.12, alpha: 1)
        label.translatesAutoresizingMaskIntoConstraints = false
        let toggle = NSSwitch()
        toggle.state = isOn ? .on : .off
        toggle.target = self
        toggle.action = #selector(changed(_:))
        toggle.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        addSubview(toggle)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            toggle.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            toggle.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    @objc private func changed(_ sender: NSSwitch) {
        onChange(sender.state == .on)
    }
}

final class SliderRow: GlassCapsule {
    private let onChange: (Double) -> Void

    init(value: Double, onChange: @escaping (Double) -> Void) {
        self.onChange = onChange
        super.init()
        let slider = NSSlider(value: value, minValue: 0, maxValue: 1, target: self, action: #selector(changed(_:)))
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.isContinuous = true
        addSubview(slider)
        NSLayoutConstraint.activate([
            slider.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            slider.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            slider.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    @objc private func changed(_ sender: NSSlider) {
        onChange(sender.doubleValue)
    }
}
