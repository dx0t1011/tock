import AppKit

enum TrayIcon {
    /// Four key caps, drawn as a template so macOS recolours it for light and dark menu bars.
    static func make() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setFill()
            let heights: [CGFloat] = [7, 11, 9, 13]
            for (index, height) in heights.enumerated() {
                let x = 3 + CGFloat(index) * 3.6
                let rect = NSRect(x: x, y: (18 - height) / 2, width: 2.4, height: height)
                NSBezierPath(roundedRect: rect, xRadius: 1.2, yRadius: 1.2).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
