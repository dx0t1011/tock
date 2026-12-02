import AppKit
import Carbon.HIToolbox

/// Flips `live.inCall` while a password field or a known call app is in front.
final class SilenceWatcher {
    private var timer: Timer?
    private let callApps: Set<String> = [
        "us.zoom.xos",
        "com.microsoft.teams2",
        "com.microsoft.teams",
        "com.apple.FaceTime",
        "com.webex.meetingmanager",
    ]

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { _ in
            self.tick()
        }
        tick()
    }

    private func tick() {
        let secure = IsSecureEventInputEnabled()
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        live.pointee.inCall = secure || callApps.contains(front)
    }
}
