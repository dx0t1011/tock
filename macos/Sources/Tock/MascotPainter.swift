import AppKit
import ImageIO

enum Mood {
    case calm, happy, fast, fire, oops, shout, sleepy, asleep, party, poke
}

enum Accessory: String, CaseIterable, Identifiable {
    case none, glasses, bowtie, headphones, ushanka, tophat, halo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Ничего"
        case .glasses: return "Очки"
        case .bowtie: return "Бабочка"
        case .headphones: return "Наушники"
        case .ushanka: return "Ушанка"
        case .tophat: return "Цилиндр"
        case .halo: return "Нимб"
        }
    }

    var unlockLevel: Int {
        switch self {
        case .none: return 1
        case .glasses: return 2
        case .bowtie: return 4
        case .headphones: return 6
        case .ushanka: return 8
        case .tophat: return 10
        case .halo: return 15
        }
    }
}

struct MascotPose: Equatable {
    var mood: Mood = .calm
    var accessory: Accessory = .none
    var handLeft: CGFloat = 0
    var handRight: CGFloat = 0
    var bounce: CGFloat = 0
    var blink: CGFloat = 0
    var breath: CGFloat = 0
    var time: Double = 0
    var confetti: CGFloat = 0
    var litKey: Int? = nil
    var tag: String? = nil
    var tagIsGold = false
}

/// Девочка за мини-клавиатурой. Акварель взята из art/girl.png (см. scripts/make_art.py),
/// а выражения лица, руки и эффекты рисуются поверх. Координаты 140×172, ось Y вниз.
enum MascotPainter {
    static let canvas = CGSize(width: 140, height: 172)

    /// Рисунок вырезан из кадра 950×880 исходника. Эти числа связывают его точки с точками маскота.
    private static let artScale: CGFloat = 0.135
    private static let artRect = CGRect(x: 6, y: 12, width: 950 * artScale, height: 880 * artScale)

    /// Лицо на рисунке наклонено, поэтому всё на нём рисуется в своей системе координат:
    /// начало между глазами, ось X вдоль линии глаз.
    private static let faceFrame = CGAffineTransform(translationX: 73.9, y: 73.7).rotated(by: -0.165)
    private static let eyeGap: CGFloat = 11.6
    /// На рисунке рот стоит почти на подбородке, поэтому открытые рты сидят выше, иначе вылезут за лицо.
    private static let mouthY: CGFloat = 16.5
    private static let openMouthY: CGFloat = 11.5

    private static let base = loadArt("base.png")
    private static let eyesLayer = loadArt("eyes.png")

    static var hasArt: Bool { base != nil && eyesLayer != nil }

    /// В собранном приложении картинки лежат в Resources, при запуске из .build берём их из проекта.
    private static func loadArt(_ name: String) -> CGImage? {
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("Mascot/\(name)"),
            URL(fileURLWithPath: "Resources/Mascot/\(name)"),
        ]
        for case let url? in candidates {
            if let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                return image
            }
        }
        return nil
    }

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
    }

    private static let ink = rgb(40, 30, 34)
    private static let skin = rgb(247, 216, 184)
    private static let tongue = rgb(232, 130, 124)
    private static let accent = rgb(170, 124, 255)

    private static func oval(_ ctx: CGContext, _ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ color: CGColor) {
        ctx.setFillColor(color)
        ctx.fillEllipse(in: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2))
    }

    private static func line(_ ctx: CGContext, _ color: CGColor, width: CGFloat, _ build: (CGMutablePath) -> Void) {
        let path = CGMutablePath()
        build(path)
        ctx.addPath(path)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
    }

    private static func shape(_ ctx: CGContext, _ color: CGColor, _ build: (CGMutablePath) -> Void) {
        let path = CGMutablePath()
        build(path)
        ctx.addPath(path)
        ctx.setFillColor(color)
        ctx.fillPath()
    }

    private static func text(_ ctx: CGContext, _ string: String, at point: CGPoint, size: CGFloat, weight: NSFont.Weight = .bold, color: NSColor) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color,
        ]
        NSAttributedString(string: string, attributes: attributes).draw(at: point)
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func drawArt(_ ctx: CGContext, _ image: CGImage?) {
        guard let image else { return }
        ctx.saveGState()
        ctx.translateBy(x: artRect.minX, y: artRect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(origin: .zero, size: artRect.size))
        ctx.restoreGState()
    }

    private static func onFace(_ ctx: CGContext, _ draw: () -> Void) {
        ctx.saveGState()
        ctx.concatenate(faceFrame)
        draw()
        ctx.restoreGState()
    }

    /// Рисует слой глаз, но только внутри части лица: так получаются полуприкрытый глаз и подмигивание.
    private static func drawEyes(_ ctx: CGContext, clippedTo area: CGRect) {
        ctx.saveGState()
        ctx.concatenate(faceFrame)
        ctx.clip(to: area)
        ctx.concatenate(faceFrame.inverted())
        drawArt(ctx, eyesLayer)
        ctx.restoreGState()
    }

    static func draw(_ ctx: CGContext, pose p: MascotPose) {
        if p.accessory == .halo { halo(ctx, p) }
        if p.mood == .fire { flames(ctx, p) }

        // Приседает на каждое нажатие, дышит и клюёт носом, когда спит.
        let squash = p.bounce * 0.035
        let breath = sin(p.breath) * 0.01
        ctx.saveGState()
        ctx.translateBy(x: 70, y: 124)
        ctx.scaleBy(x: 1 + squash - breath * 0.5, y: 1 - squash + breath)
        if p.mood == .asleep { ctx.rotate(by: 0.04) }
        ctx.translateBy(x: -70, y: -124)
        drawArt(ctx, base)
        if p.accessory == .bowtie { bowtie(ctx) }
        face(ctx, p)
        if p.mood == .fast { sweat(ctx, p) }
        if p.mood == .shout { shoutLines(ctx) }
        if p.mood == .oops { worryTicks(ctx) }
        accessory(ctx, p)
        ctx.restoreGState()

        keyboard(ctx, p)
        hands(ctx, p)

        if p.mood == .asleep { snore(ctx, p) }
        if p.confetti > 0 { confetti(ctx, p) }
        if let tag = p.tag { speedTag(ctx, tag, gold: p.tagIsGold) }
    }

    // MARK: Лицо

    private static func face(_ ctx: CGContext, _ p: MascotPose) {
        if p.mood == .fast || p.mood == .fire {
            onFace(ctx) {
                oval(ctx, -eyeGap - 3, 10, 7, 4, rgb(236, 112, 96, 0.4))
                oval(ctx, eyeGap + 3, 10, 7, 4, rgb(236, 112, 96, 0.4))
            }
        }

        func arch(_ x: CGFloat, up: Bool) {
            line(ctx, ink, width: 1.8) { path in
                path.move(to: CGPoint(x: x - 6.5, y: up ? 3 : 0))
                path.addQuadCurve(to: CGPoint(x: x + 6.5, y: up ? 3 : 0), control: CGPoint(x: x, y: up ? -5 : 7))
            }
        }

        switch p.mood {
        case .party:
            onFace(ctx) {
                arch(-eyeGap, up: true)
                arch(eyeGap, up: true)
            }

        case .asleep:
            onFace(ctx) {
                arch(-eyeGap, up: false)
                arch(eyeGap, up: false)
            }

        case .sleepy:
            drawEyes(ctx, clippedTo: CGRect(x: -30, y: 1, width: 60, height: 14))
            onFace(ctx) {
                for x in [-eyeGap, eyeGap] {
                    line(ctx, ink, width: 1.8) { path in
                        path.move(to: CGPoint(x: x - 7.5, y: 1))
                        path.addLine(to: CGPoint(x: x + 7.5, y: 1))
                    }
                }
            }

        case .shout:
            onFace(ctx) {
                for (x, dir) in [(-eyeGap, CGFloat(1)), (eyeGap, CGFloat(-1))] {
                    line(ctx, ink, width: 2) { path in
                        path.move(to: CGPoint(x: x - 5 * dir, y: -4))
                        path.addLine(to: CGPoint(x: x + 5 * dir, y: 1))
                        path.addLine(to: CGPoint(x: x - 5 * dir, y: 6))
                    }
                }
            }

        case .poke:
            drawEyes(ctx, clippedTo: CGRect(x: -30, y: -14, width: 30, height: 30))
            onFace(ctx) { arch(eyeGap, up: true) }

        case .oops:
            onFace(ctx) {
                for x in [-eyeGap, eyeGap] {
                    oval(ctx, x, 1, 6.6, 7.2, ink)
                    oval(ctx, x, 1, 5.6, 6.2, rgb(255, 252, 246))
                    oval(ctx, x, 2, 2.4, 2.8, rgb(66, 36, 44))
                }
            }

        default:
            if p.blink > 0.55 {
                onFace(ctx) {
                    arch(-eyeGap, up: false)
                    arch(eyeGap, up: false)
                }
            } else {
                drawArt(ctx, eyesLayer)
            }
        }

        onFace(ctx) { mouth(ctx, p) }
    }

    private static func mouth(_ ctx: CGContext, _ p: MascotPose) {
        let y = mouthY

        let open = openMouthY

        func openSmile(width: CGFloat, depth: CGFloat) {
            shape(ctx, ink) { path in
                path.move(to: CGPoint(x: -width, y: open))
                path.addQuadCurve(to: CGPoint(x: width, y: open), control: CGPoint(x: 0, y: open + depth))
                path.closeSubpath()
            }
        }

        switch p.mood {
        case .calm, .sleepy:
            line(ctx, ink, width: 1.1) { path in
                path.move(to: CGPoint(x: -1.6, y: y + 0.6))
                path.addLine(to: CGPoint(x: 1.4, y: y))
            }

        case .asleep:
            line(ctx, ink, width: 1.1) { path in
                path.move(to: CGPoint(x: -2.4, y: y))
                path.addQuadCurve(to: CGPoint(x: 2.4, y: y), control: CGPoint(x: 0, y: y + 1.8))
            }

        case .happy, .poke:
            line(ctx, ink, width: 1.2) { path in
                path.move(to: CGPoint(x: -3.4, y: y - 2.4))
                path.addQuadCurve(to: CGPoint(x: 3.4, y: y - 2.4), control: CGPoint(x: 0, y: y + 1))
            }

        case .fast:
            oval(ctx, 0, open + 2, 2.2, 2.6, ink)
            oval(ctx, 0, open + 3, 1.4, 1.1, tongue)

        case .fire:
            openSmile(width: 5, depth: 8)
            shape(ctx, rgb(255, 255, 255)) { $0.addRect(CGRect(x: -3.8, y: open + 0.2, width: 7.6, height: 1.5)) }

        case .oops:
            line(ctx, ink, width: 1.2) { path in
                path.move(to: CGPoint(x: -4, y: y - 1.6))
                path.addCurve(to: CGPoint(x: 4, y: y - 1.6), control1: CGPoint(x: -1.4, y: y - 4.4), control2: CGPoint(x: 1.4, y: y + 1.2))
            }

        case .shout:
            oval(ctx, 0, open + 2.6, 3.6, 4.2, ink)
            oval(ctx, 0, open + 4.6, 2.2, 1.6, tongue)

        case .party:
            openSmile(width: 4.4, depth: 8.5)
            oval(ctx, 0, open + 2.8, 2, 1.1, tongue)
        }
    }

    private static func sweat(_ ctx: CGContext, _ p: MascotPose) {
        let y = 40 + CGFloat((p.time * 1.6).truncatingRemainder(dividingBy: 1)) * 18
        shape(ctx, rgb(120, 196, 240)) { path in
            path.move(to: CGPoint(x: 114, y: y))
            path.addQuadCurve(to: CGPoint(x: 114, y: y + 11), control: CGPoint(x: 107, y: y + 10))
            path.addQuadCurve(to: CGPoint(x: 114, y: y), control: CGPoint(x: 121, y: y + 10))
        }
    }

    private static func shoutLines(_ ctx: CGContext) {
        line(ctx, rgb(230, 80, 70), width: 2.6) { path in
            for (a, b) in [(CGPoint(x: 16, y: 44), CGPoint(x: 6, y: 36)), (CGPoint(x: 10, y: 66), CGPoint(x: 1, y: 64)), (CGPoint(x: 122, y: 40), CGPoint(x: 132, y: 32)), (CGPoint(x: 126, y: 62), CGPoint(x: 137, y: 60))] {
                path.move(to: a)
                path.addLine(to: b)
            }
        }
    }

    /// Такие же штрихи стоят рядом с головой на исходном рисунке.
    private static func worryTicks(_ ctx: CGContext) {
        line(ctx, ink, width: 1.6) { path in
            path.move(to: CGPoint(x: 112, y: 42))
            path.addLine(to: CGPoint(x: 118, y: 32))
            path.move(to: CGPoint(x: 116, y: 48))
            path.addLine(to: CGPoint(x: 126, y: 42))
        }
    }

    // MARK: Клавиатура и руки

    private static func keyboard(_ ctx: CGContext, _ p: MascotPose) {
        shape(ctx, ink) { $0.addRoundedRect(in: CGRect(x: 15, y: 123, width: 110, height: 29), cornerWidth: 8, cornerHeight: 8) }
        shape(ctx, rgb(58, 54, 68)) { $0.addRoundedRect(in: CGRect(x: 16.5, y: 124.5, width: 107, height: 24), cornerWidth: 7, cornerHeight: 7) }
        for row in 0..<3 {
            for col in 0..<10 {
                let index = row * 10 + col
                let color = index == p.litKey ? accent : rgb(112, 106, 126)
                shape(ctx, color) { path in
                    path.addRoundedRect(in: CGRect(x: 21.5 + CGFloat(col) * 9.9, y: 128 + CGFloat(row) * 6.6, width: 8.2, height: 5.2), cornerWidth: 1.5, cornerHeight: 1.5)
                }
            }
        }
    }

    private static func hands(_ ctx: CGContext, _ p: MascotPose) {
        func hand(from elbow: CGPoint, to palm: CGPoint) {
            line(ctx, ink, width: 7) { path in
                path.move(to: elbow)
                path.addLine(to: palm)
            }
            line(ctx, skin, width: 5.6) { path in
                path.move(to: elbow)
                path.addLine(to: palm)
            }
            oval(ctx, palm.x, palm.y, 6.2, 4.6, ink)
            oval(ctx, palm.x, palm.y, 5.4, 3.8, skin)
            line(ctx, ink, width: 0.7) { path in
                for dx in [CGFloat(-2.2), 0, 2.2] {
                    path.move(to: CGPoint(x: palm.x + dx, y: palm.y + 1.2))
                    path.addLine(to: CGPoint(x: palm.x + dx, y: palm.y + 3.6))
                }
            }
        }
        hand(from: CGPoint(x: 42, y: 119), to: CGPoint(x: 50, y: 125 + p.handLeft * 4))
        hand(from: CGPoint(x: 106, y: 119), to: CGPoint(x: 96, y: 125 + p.handRight * 4))
    }

    // MARK: Аксессуары

    private static func accessory(_ ctx: CGContext, _ p: MascotPose) {
        switch p.accessory {
        case .glasses:
            onFace(ctx) {
                line(ctx, rgb(50, 44, 70), width: 1.8) { path in
                    path.addEllipse(in: CGRect(x: -eyeGap - 10, y: -9, width: 20, height: 20))
                    path.addEllipse(in: CGRect(x: eyeGap - 10, y: -9, width: 20, height: 20))
                    path.move(to: CGPoint(x: -2, y: -1))
                    path.addQuadCurve(to: CGPoint(x: 2, y: -1), control: CGPoint(x: 0, y: -3))
                }
            }

        case .headphones:
            onFace(ctx) {
                line(ctx, rgb(62, 66, 84), width: 5) { path in
                    path.move(to: CGPoint(x: -46, y: -2))
                    path.addCurve(to: CGPoint(x: 42, y: -2), control1: CGPoint(x: -44, y: -78), control2: CGPoint(x: 40, y: -78))
                }
                for x in [CGFloat(-46), 42] {
                    shape(ctx, rgb(62, 66, 84)) { $0.addRoundedRect(in: CGRect(x: x - 8, y: -12, width: 16, height: 26), cornerWidth: 7, cornerHeight: 7) }
                    shape(ctx, accent) { $0.addRoundedRect(in: CGRect(x: x - 4.5, y: -7, width: 9, height: 16), cornerWidth: 4.5, cornerHeight: 4.5) }
                }
            }

        case .ushanka:
            onFace(ctx) {
                for x in [CGFloat(-38), 34] {
                    shape(ctx, rgb(92, 66, 50)) { $0.addRoundedRect(in: CGRect(x: x - 10, y: -36, width: 20, height: 40), cornerWidth: 9, cornerHeight: 9) }
                }
                shape(ctx, rgb(92, 66, 50)) { $0.addRoundedRect(in: CGRect(x: -36, y: -66, width: 70, height: 34), cornerWidth: 15, cornerHeight: 15) }
                shape(ctx, rgb(136, 104, 80)) { $0.addRoundedRect(in: CGRect(x: -41, y: -44, width: 80, height: 17), cornerWidth: 8, cornerHeight: 8) }
                oval(ctx, -1, -36, 6, 5, rgb(226, 62, 54))
            }

        case .tophat:
            onFace(ctx) {
                shape(ctx, rgb(36, 34, 44)) { path in
                    path.addRoundedRect(in: CGRect(x: -18, y: -72, width: 40, height: 30), cornerWidth: 4, cornerHeight: 4)
                    path.addRoundedRect(in: CGRect(x: -30, y: -46, width: 64, height: 7), cornerWidth: 3.5, cornerHeight: 3.5)
                }
                shape(ctx, accent) { $0.addRect(CGRect(x: -18, y: -52, width: 40, height: 6)) }
            }

        default:
            break
        }
    }

    private static func bowtie(_ ctx: CGContext) {
        let center = CGPoint(x: 72, y: 107)
        let color = rgb(208, 62, 88)
        shape(ctx, color) { path in
            path.move(to: center)
            path.addLine(to: CGPoint(x: center.x - 11, y: center.y - 6))
            path.addLine(to: CGPoint(x: center.x - 11, y: center.y + 6))
            path.closeSubpath()
            path.move(to: center)
            path.addLine(to: CGPoint(x: center.x + 11, y: center.y - 6))
            path.addLine(to: CGPoint(x: center.x + 11, y: center.y + 6))
            path.closeSubpath()
        }
        oval(ctx, center.x, center.y, 3, 3, rgb(160, 40, 64))
    }

    private static func halo(_ ctx: CGContext, _ p: MascotPose) {
        let lift = sin(p.time * 2) * 1.2
        ctx.setStrokeColor(rgb(250, 208, 84))
        ctx.setLineWidth(3.6)
        ctx.strokeEllipse(in: CGRect(x: 48, y: 4 + lift, width: 54, height: 12))
    }

    // MARK: Эффекты

    private static func flames(_ ctx: CGContext, _ p: MascotPose) {
        let tongues: [(x: CGFloat, h: CGFloat, w: CGFloat, speed: Double)] = [
            (40, 38, 13, 9), (52, 50, 15, 11), (65, 60, 16, 8), (79, 60, 16, 12), (91, 48, 14, 10), (99, 38, 11, 13),
        ]
        for (i, t) in tongues.enumerated() {
            let flick = 1 + CGFloat(sin(p.time * t.speed + Double(i) * 1.7)) * 0.14
            let top = 70 - t.h * flick
            for (scale, color) in [(CGFloat(1), rgb(248, 118, 48, 0.9)), (0.62, rgb(255, 200, 70, 0.95))] {
                let w = t.w * scale
                let tip = 70 - (70 - top) * scale
                shape(ctx, color) { path in
                    path.move(to: CGPoint(x: t.x - w, y: 78))
                    path.addQuadCurve(to: CGPoint(x: t.x, y: tip), control: CGPoint(x: t.x - w, y: tip + 16))
                    path.addQuadCurve(to: CGPoint(x: t.x + w, y: 78), control: CGPoint(x: t.x + w, y: tip + 16))
                    path.closeSubpath()
                }
            }
        }
    }

    private static func snore(_ ctx: CGContext, _ p: MascotPose) {
        for i in 0..<3 {
            let phase = CGFloat(((p.time * 0.35) + Double(i) / 3).truncatingRemainder(dividingBy: 1))
            let alpha = sin(phase * .pi)
            text(ctx, "z", at: CGPoint(x: 106 + phase * 20, y: 40 - phase * 34), size: 12 + phase * 9, weight: .heavy, color: NSColor(srgbRed: 0.5, green: 0.42, blue: 0.86, alpha: alpha))
        }
    }

    private static func confetti(_ ctx: CGContext, _ p: MascotPose) {
        let colors = [rgb(244, 86, 96), rgb(255, 196, 70), rgb(84, 190, 130), rgb(86, 150, 244), rgb(192, 110, 230)]
        var rng = RNG(seed: 7)
        let t = p.confetti
        for i in 0..<34 {
            let vx = CGFloat(rng.bipolar()) * 74
            let vy = CGFloat(rng.range(130, 250))
            let spin = CGFloat(rng.range(2, 9))
            let x = 70 + vx * t
            let y = 56 - vy * t + 300 * t * t
            ctx.saveGState()
            ctx.translateBy(x: x, y: y)
            ctx.rotate(by: spin * t * 3)
            ctx.setFillColor(colors[i % colors.count].copy(alpha: min(1, (1 - t) * 3)) ?? colors[0])
            ctx.fill(CGRect(x: -3, y: -2, width: 6, height: 4))
            ctx.restoreGState()
        }
    }

    private static func speedTag(_ ctx: CGContext, _ string: String, gold: Bool) {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .bold)
        let width = (string as NSString).size(withAttributes: [.font: font]).width + 16
        let rect = CGRect(x: 70 - width / 2, y: 154, width: width, height: 18)
        shape(ctx, gold ? rgb(250, 196, 72) : rgb(30, 30, 36, 0.86)) { $0.addRoundedRect(in: rect, cornerWidth: 9, cornerHeight: 9) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: gold ? NSColor.black : NSColor.white]).draw(at: CGPoint(x: rect.minX + 8, y: 156))
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: Растровые версии

    /// Картинка заданного размера для настроек и проверки.
    static func image(pose: MascotPose, scale: CGFloat = 2) -> CGImage? {
        let width = Int(canvas.width * scale)
        let height = Int(canvas.height * scale)
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: scale, y: -scale)
        draw(ctx, pose: pose)
        return ctx.makeImage()
    }
}
