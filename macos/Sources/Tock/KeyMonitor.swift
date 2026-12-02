import AppKit
import CoreGraphics

/// Слушает клавиши и кнопки мыши в отдельном потоке, только на чтение.
/// Отсюда наружу уходят лишь код позиции клавиши и счётчики, текст нигде не собирается.
final class KeyMonitor {
    var isRunning: Bool { tap != nil }

    private var tap: CFMachPort?
    private var thread: Thread?
    private var heldModifiers = Set<Int>()
    private let director: SoundDirector

    init(director: SoundDirector) {
        self.director = director
    }

    func start() -> Bool {
        guard tap == nil else { return true }

        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let callback: CGEventTapCallBack = { _, type, event, info in
            if let info {
                Unmanaged<KeyMonitor>.fromOpaque(info).takeUnretainedValue().handle(type, event)
            }
            return Unmanaged.passUnretained(event)
        }

        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        tap = port
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        let worker = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            CFRunLoopRun()
        }
        worker.name = "klats.keys"
        worker.qualityOfService = .userInteractive
        worker.start()
        thread = worker
        return true
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }

        case .keyDown:
            guard event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else { return }
            director.keyDown(Int(event.getIntegerValueField(.keyboardEventKeycode)))

        case .keyUp:
            director.keyUp(Int(event.getIntegerValueField(.keyboardEventKeycode)))

        case .flagsChanged:
            let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
            if code == 57 {
                director.capsLock(event.flags.contains(.maskAlphaShift))
                director.keyDown(code)
            } else if heldModifiers.remove(code) != nil {
                director.keyUp(code)
            } else {
                heldModifiers.insert(code)
                director.keyDown(code)
            }

        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            director.mouseDown(at: event.location)

        default:
            break
        }
    }
}
