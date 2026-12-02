import AppKit

/// Rounded translucent capsule used across the panel, matching the liquid-glass reference.
final class GlassCapsule: NSView {
    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.55).cgColor
        layer?.cornerRadius = 16
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.75).cgColor
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.10
        layer?.shadowRadius = 12
        layer?.shadowOffset = CGSize(width: 0, height: 4)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}

final class PanelViewController: NSViewController {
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
        buildUI()
    }

    private func buildUI() {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: view.topAnchor),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor),
        ])

        let title = NSTextField(labelWithString: "Sounds")
        title.font = .systemFont(ofSize: 22, weight: .semibold)
        title.textColor = NSColor(calibratedWhite: 0.10, alpha: 1)
        stack.addArrangedSubview(title)

        let subtitle = NSTextField(labelWithString: "Mechanical keyboard feedback")
        subtitle.font = .systemFont(ofSize: 12, weight: .regular)
        subtitle.textColor = NSColor(calibratedWhite: 0.35, alpha: 1)
        stack.addArrangedSubview(subtitle)
        stack.setCustomSpacing(18, after: subtitle)

        for (name, detail) in [
            ("Rainy 75 Creamy", "Recorded · 44.1 kHz"),
            ("Rainy 75 Thocky", "Recorded · 44.1 kHz"),
            ("Holy Panda", "Recorded · 48 kHz"),
        ] {
            stack.addArrangedSubview(packRow(name: name, detail: detail))
        }

        stack.setCustomSpacing(18, after: stack.arrangedSubviews.last!)

        let volume = GlassCapsule()
        volume.translatesAutoresizingMaskIntoConstraints = false
        volume.heightAnchor.constraint(equalToConstant: 52).isActive = true
        volume.widthAnchor.constraint(equalToConstant: 344).isActive = true
        let slider = NSSlider(value: 0.7, minValue: 0, maxValue: 1, target: nil, action: nil)
        slider.translatesAutoresizingMaskIntoConstraints = false
        volume.addSubview(slider)
        NSLayoutConstraint.activate([
            slider.leadingAnchor.constraint(equalTo: volume.leadingAnchor, constant: 14),
            slider.trailingAnchor.constraint(equalTo: volume.trailingAnchor, constant: -14),
            slider.centerYAnchor.constraint(equalTo: volume.centerYAnchor),
        ])
        stack.addArrangedSubview(volume)

        let silence = GlassCapsule()
        silence.translatesAutoresizingMaskIntoConstraints = false
        silence.heightAnchor.constraint(equalToConstant: 52).isActive = true
        silence.widthAnchor.constraint(equalToConstant: 344).isActive = true
        let label = NSTextField(labelWithString: "Silence in calls and passwords")
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = NSColor(calibratedWhite: 0.15, alpha: 1)
        label.translatesAutoresizingMaskIntoConstraints = false
        let toggle = NSSwitch()
        toggle.translatesAutoresizingMaskIntoConstraints = false
        toggle.state = .on
        silence.addSubview(label)
        silence.addSubview(toggle)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: silence.leadingAnchor, constant: 14),
            label.centerYAnchor.constraint(equalTo: silence.centerYAnchor),
            toggle.trailingAnchor.constraint(equalTo: silence.trailingAnchor, constant: -14),
            toggle.centerYAnchor.constraint(equalTo: silence.centerYAnchor),
        ])
        stack.addArrangedSubview(silence)
    }

    private func packRow(name: String, detail: String) -> GlassCapsule {
        let capsule = GlassCapsule()
        capsule.translatesAutoresizingMaskIntoConstraints = false
        capsule.heightAnchor.constraint(equalToConstant: 58).isActive = true
        capsule.widthAnchor.constraint(equalToConstant: 344).isActive = true

        let title = NSTextField(labelWithString: name)
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.textColor = NSColor(calibratedWhite: 0.10, alpha: 1)
        title.translatesAutoresizingMaskIntoConstraints = false

        let detailLabel = NSTextField(labelWithString: detail)
        detailLabel.font = .systemFont(ofSize: 11, weight: .regular)
        detailLabel.textColor = NSColor(calibratedWhite: 0.40, alpha: 1)
        detailLabel.translatesAutoresizingMaskIntoConstraints = false

        capsule.addSubview(title)
        capsule.addSubview(detailLabel)
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: capsule.leadingAnchor, constant: 16),
            title.topAnchor.constraint(equalTo: capsule.topAnchor, constant: 11),
            detailLabel.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            detailLabel.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
        ])
        return capsule
    }
}
