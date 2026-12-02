import AppKit

let arguments = CommandLine.arguments

func argument(after flag: String) -> String? {
    guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

if arguments.contains("--selftest") {
    exit(SelfTest.run() ? 0 : 1)
}
if let input = argument(after: "--slice"), arguments.count > 3 {
    exit(Slicer.run(input: input, output: arguments[3]) ? 0 : 1)
}
if arguments.contains("--watch") {
    SelfTest.watch()
    exit(0)
}
if arguments.contains("--latency") {
    SelfTest.latency()
    if let seconds = argument(after: "--latency").flatMap(Double.init) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        print(AudioOut.shared.statusLine)
    }
    exit(0)
}
if let path = argument(after: "--sheet") {
    SelfTest.sheet(to: path)
    exit(0)
}
if let folder = argument(after: "--icon") {
    SelfTest.iconSet(to: folder)
    exit(0)
}
if let folder = argument(after: "--snapshot") {
    SelfTest.snapshots(to: folder)
    exit(0)
}
if let pack = argument(after: "--demo"), arguments.count > 3 {
    SelfTest.demo(packID: pack, to: arguments[3])
    exit(0)
}

// Второй экземпляр не нужен: он дублировал бы каждый звук.
if let bundleID = Bundle.main.bundleIdentifier {
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
    if let running = others.first {
        running.activate()
        exit(0)
    }
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.regular)
application.run()
