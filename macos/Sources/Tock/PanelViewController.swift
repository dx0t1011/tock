import AppKit

/// Rounded translucent capsule used across the panel.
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
        rebuild()
    }

    @objc private func rebuild() {
        view.subviews.forEach { $0.removeFromSuperview() }

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        view.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        scroll.documentView = document
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            stack.topAnchor.constraint(equalTo: document.topAnchor),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])

        let title = NSTextField(labelWithString: "Sounds")
        title.font = .systemFont(ofSize: 22, weight: .semibold)
        title.textColor = NSColor(calibratedWhite: 0.10, alpha: 1)
        stack.addArrangedSubview(title)

        let subtitle = NSTextField(labelWithString: "Mechanical keyboard feedback")
        subtitle.font = .systemFont(ofSize: 11.5, weight: .regular)
        subtitle.textColor = NSColor(calibratedWhite: 0.38, alpha: 1)
        stack.addArrangedSubview(subtitle)
        stack.setCustomSpacing(14, after: subtitle)

        for group in PackGroup.allCases {
            let packs = SoundLibrary.shared.packs.filter { $0.group == group }
            guard !packs.isEmpty else { continue }
            let header = NSTextField(labelWithString: group.rawValue.uppercased())
            header.font = .systemFont(ofSize: 10, weight: .semibold)
            header.textColor = NSColor(calibratedWhite: 0.45, alpha: 1)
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
}
