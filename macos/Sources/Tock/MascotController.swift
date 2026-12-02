import AppKit

private final class MascotPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class MascotView: NSView {
    var pose = MascotPose() {
        didSet { needsDisplay = true }
    }
    var onPoke: (() -> Void)?
    var onMoved: ((NSPoint) -> Void)?
    var makeMenu: (() -> NSMenu)?

    private var grabPoint: NSPoint?
    private var didDrag = false

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        let scale = bounds.width / MascotPainter.canvas.width
        ctx.scaleBy(x: scale, y: scale)
        MascotPainter.draw(ctx, pose: pose)
    }

    /// Прозрачные углы окна пропускают клики к тому, что под маскотом.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        let scale = bounds.width / MascotPainter.canvas.width
        let x = local.x / scale
        let y = local.y / scale
        let dx = (x - 70) / 64
        let dy = (y - 70) / 62
        let inBody = dx * dx + dy * dy <= 1
        let inKeyboard = x >= 14 && x <= 126 && y >= 112 && y <= 154
        return inBody || inKeyboard ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        grabPoint = event.locationInWindow
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let grab = grabPoint, let window else { return }
        let mouse = NSEvent.mouseLocation
        window.setFrameOrigin(NSPoint(x: mouse.x - grab.x, y: mouse.y - grab.y))
        didDrag = true
    }

    override func mouseUp(with event: NSEvent) {
        if didDrag, let origin = window?.frame.origin {
            onMoved?(origin)
        } else {
            onPoke?()
        }
        grabPoint = nil
    }

    override func rightMouseDown(with event: NSEvent) {
        if let menu = makeMenu?() {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }
}

/// Окно с маскотом и её поведение. Всё здесь работает в главном потоке.
final class MascotController: NSObject {
    static let shared = MascotController()

    var director: SoundDirector?
    var openSettings: (() -> Void)?

    private let view = MascotView()
    private var panel: MascotPanel?
    private var timer: Timer?
    private var interval: TimeInterval = 0
    private var last = Date.timeIntervalSinceReferenceDate
    private var pose = MascotPose()
    private var drawnPose = MascotPose()

    private var lastKey = Date.timeIntervalSinceReferenceDate
    private var capsOn = false
    private var nextBlink = Date.timeIntervalSinceReferenceDate + 3
    private var blinkUntil: TimeInterval = 0
    private var pokeUntil: TimeInterval = 0
    private var partyUntil: TimeInterval = 0
    private var recordUntil: TimeInterval = 0
    private var oopsUntil: TimeInterval = 0
    private var deletes: [TimeInterval] = []
    private var keyLitUntil: TimeInterval = 0
    private var levelFlash: String?

    private static let fastCPM = 300
    private static let fireCPM = 450

    func refresh() {
        let prefs = Prefs.shared
        guard prefs.mascotOn else {
            panel?.orderOut(nil)
            timer?.invalidate()
            timer = nil
            return
        }

        let size = NSSize(width: MascotPainter.canvas.width * prefs.mascotScale, height: MascotPainter.canvas.height * prefs.mascotScale)
        if panel == nil { makePanel(size: size) }
        guard let panel else { return }

        let origin = savedOrigin(size: size)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        view.frame = NSRect(origin: .zero, size: size)
        panel.orderFrontRegardless()
        schedule(1.0 / 10)
    }

    private func makePanel(size: NSSize) {
        let window = MascotPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .floating
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        window.contentView = view

        view.onPoke = { [weak self] in self?.poke() }
        view.onMoved = { origin in
            UserDefaults.standard.set(origin.x, forKey: "mascotX")
            UserDefaults.standard.set(origin.y, forKey: "mascotY")
        }
        view.makeMenu = { [weak self] in self?.contextMenu() ?? NSMenu() }
        panel = window
    }

    private func savedOrigin(size: NSSize) -> NSPoint {
        let store = UserDefaults.standard
        if store.object(forKey: "mascotX") != nil {
            let point = NSPoint(x: store.double(forKey: "mascotX"), y: store.double(forKey: "mascotY"))
            let frame = NSRect(origin: point, size: size)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) }) {
                return point
            }
        }
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(x: visible.maxX - size.width - 24, y: visible.minY + 16)
    }

    private func contextMenu() -> NSMenu {
        let menu = NSMenu()
        let settings = NSMenuItem(title: "Настройки…", action: #selector(showSettings), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)
        let hide = NSMenuItem(title: "Спрятать маскота", action: #selector(hide), keyEquivalent: "")
        hide.target = self
        menu.addItem(hide)
        return menu
    }

    @objc private func showSettings() {
        openSettings?()
    }

    @objc private func hide() {
        Prefs.shared.mascotOn = false
    }

    private func schedule(_ seconds: TimeInterval) {
        guard interval != seconds || timer == nil else { return }
        interval = seconds
        timer?.invalidate()
        let next = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    // MARK: События

    func key(_ info: KeyInfo) {
        guard Prefs.shared.mascotOn else { return }
        let now = Date.timeIntervalSinceReferenceDate
        lastKey = now

        if info.x < 0.5 { pose.handLeft = 1 } else { pose.handRight = 1 }
        pose.bounce = 1
        pose.litKey = min(2, max(0, info.row - 1)) * 10 + min(9, Int(info.x * 10))
        keyLitUntil = now + 0.09

        if info.kind == .delete {
            deletes.append(now)
            deletes.removeAll { now - $0 > 2 }
            if deletes.count >= 6 { oopsUntil = now + 1.6 }
        }
        schedule(1.0 / 40)
    }

    func capsLock(_ isOn: Bool) {
        capsOn = isOn
    }

    private func poke() {
        pokeUntil = Date.timeIntervalSinceReferenceDate + 0.9
        pose.bounce = 1
        director?.poke()
        schedule(1.0 / 40)
    }

    func levelUp(_ level: Int) {
        partyUntil = Date.timeIntervalSinceReferenceDate + 2.6
        pose.confetti = 0.001
        levelFlash = "Уровень \(level)!"
        director?.celebrate()
        schedule(1.0 / 40)
    }

    func newRecord() {
        recordUntil = Date.timeIntervalSinceReferenceDate + 3
        director?.celebrate()
    }

    // MARK: Анимация

    private func currentMood(now: TimeInterval, cpm: Int) -> Mood {
        let idle = now - lastKey
        if now < partyUntil { return .party }
        if now < pokeUntil { return .poke }
        if capsOn { return .shout }
        if now < oopsUntil { return .oops }
        if idle > 300 { return .asleep }
        if idle > 90 { return .sleepy }
        if cpm >= MascotController.fireCPM { return .fire }
        if cpm >= MascotController.fastCPM { return .fast }
        if idle < 2 { return .happy }
        return .calm
    }

    private func tick() {
        let now = Date.timeIntervalSinceReferenceDate
        let dt = min(0.2, now - last)
        last = now

        let fade = CGFloat(exp(-dt * 16))
        pose.handLeft = pose.handLeft < 0.01 ? 0 : pose.handLeft * fade
        pose.handRight = pose.handRight < 0.01 ? 0 : pose.handRight * fade
        pose.bounce = pose.bounce < 0.01 ? 0 : pose.bounce * fade
        if now > keyLitUntil { pose.litKey = nil }

        if pose.confetti > 0 {
            pose.confetti += CGFloat(dt / 2.4)
            if pose.confetti >= 1 { pose.confetti = 0 }
        }

        if now >= nextBlink {
            blinkUntil = now + 0.13
            nextBlink = now + Double.random(in: 2.2...6)
        }
        pose.blink = now < blinkUntil ? 1 : 0

        let stats = Stats.shared
        pose.mood = currentMood(now: now, cpm: stats.cpm)
        pose.accessory = Accessory(rawValue: Prefs.shared.accessory) ?? .none

        // Живое движение только там, где оно видно: в спокойном состоянии перерисовки нет вообще.
        let isMoving = pose.mood == .fire || pose.mood == .fast || pose.mood == .asleep || pose.mood == .sleepy || pose.accessory == .halo
        if isMoving {
            pose.breath += dt * 1.8
            pose.time += dt
        }

        if now < partyUntil, let flash = levelFlash {
            pose.tag = flash
            pose.tagIsGold = true
        } else if now < recordUntil {
            pose.tag = "Рекорд!"
            pose.tagIsGold = true
        } else if Prefs.shared.showSpeed, stats.cpm > 0 {
            pose.tag = "\(stats.cpm) зн/мин"
            pose.tagIsGold = false
        } else {
            pose.tag = nil
        }

        if pose != drawnPose {
            view.pose = pose
            drawnPose = pose
        }

        let isBusy = pose.handLeft > 0 || pose.handRight > 0 || pose.confetti > 0 || pose.mood == .fire || pose.mood == .fast || now < pokeUntil
        schedule(isBusy ? 1.0 / 40 : pose.mood == .asleep ? 1.0 / 5 : 1.0 / 10)
    }
}
