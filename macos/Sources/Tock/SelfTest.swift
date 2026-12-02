import AVFoundation
import AppKit
import SwiftUI

/// Проверки и служебные рендеры без окон и разрешений: запускаются из build.sh и вручную.
enum SelfTest {
    private static func centroid(_ s: [Float]) -> Float {
        let count = min(s.count, 4096)
        var weighted: Float = 0
        var total: Float = 0
        var f: Float = 60
        while f < 16_000 {
            let w = 2 * Float.pi * f / SR
            var re: Float = 0
            var im: Float = 0
            for i in 0..<count {
                let window = 0.5 - 0.5 * cos(2 * Float.pi * Float(i) / Float(count))
                re += s[i] * window * cos(w * Float(i))
                im += s[i] * window * sin(w * Float(i))
            }
            let power = re * re + im * im
            weighted += power * f
            total += power
            f *= 1.12
        }
        return total > 0 ? weighted / total : 0
    }

    /// Доля энергии по полосам: ниже 120 Гц ноутбук не воспроизводит, а 300–3000 Гц — это и есть «стук».
    private static func bands(_ s: [Float]) -> [Int] {
        let edges: [Float] = [120, 300, 1000, 3000, 20_000]
        var power = [Float](repeating: 0, count: edges.count)
        let count = min(s.count, 6144)
        var f: Float = 40
        while f < 18_000 {
            let w = 2 * Float.pi * f / SR
            var re: Float = 0
            var im: Float = 0
            for i in 0..<count {
                let window = 0.5 - 0.5 * cos(2 * Float.pi * Float(i) / Float(count))
                re += s[i] * window * cos(w * Float(i))
                im += s[i] * window * sin(w * Float(i))
            }
            power[edges.firstIndex { f < $0 } ?? edges.count - 1] += (re * re + im * im) * f * 0.06
            f *= 1.06
        }
        let total = max(power.reduce(0, +), 1e-9)
        return power.map { Int($0 / total * 100) }
    }

    private static func analyse(_ s: [Float]) -> (peak: Float, onsetMs: Float, tailMs: Float, valid: Bool) {
        let peak = s.map(abs).max() ?? 0
        let onset = s.firstIndex { abs($0) > peak * 0.1 } ?? s.count
        let tail = s.lastIndex { abs($0) > peak * 0.01 } ?? 0
        return (peak, Float(onset) / SR * 1000, Float(tail) / SR * 1000, s.allSatisfy(\.isFinite))
    }

    /// Прогоняет набор быстрых нажатий через настоящий микшер и возвращает стерео.
    private static func simulate(_ bank: Bank, seconds: Float = 3, perSecond: Float = 13) -> (left: [Float], right: [Float]) {
        let mixer = Mixer()
        let frames = Int(seconds * SR)
        var left = [Float](repeating: 0, count: frames)
        var right = [Float](repeating: 0, count: frames)
        let block = 256
        var rng = RNG(seed: 42)
        var position = 0
        var nextKey = 0
        while position < frames {
            while nextKey <= position {
                let pick = rng.unit()
                let sample: Sample
                if pick < 0.12 {
                    sample = bank.space
                } else if pick < 0.17 {
                    sample = bank.enter
                } else {
                    sample = bank.keys[Int(rng.next() % UInt64(bank.keys.count))]
                }
                mixer.push(sample, gain: 1, pan: rng.bipolar() * 0.65, rate: 1 + Double(rng.bipolar()) * 0.04)
                nextKey += Int(SR / perSecond * rng.range(0.6, 1.4))
            }
            let count = min(block, frames - position)
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    _ = mixer.render(frames: count, left: l.baseAddress! + position, right: r.baseAddress! + position)
                }
            }
            position += count
        }
        return (left, right)
    }

    static func run() -> Bool {
        var failures: [String] = []
        print("пак                   сэмплов  пик   старт,мс хвост,мс центр,Гц  микс-пик")

        for pack in CustomPacks.bundled() + PackCatalog.builtIn + CustomPacks.scan() {
            let failuresBefore = failures.count
            let started = Date()
            let raw = pack.make()
            let buildTime = Date().timeIntervalSince(started)
            var all = raw.keys + raw.release + [raw.space, raw.enter, raw.delete, raw.click]
            all += raw.notes.values

            for (i, s) in all.enumerated() {
                let a = analyse(s)
                if !a.valid { failures.append("\(pack.id)[\(i)]: не числа в буфере") }
                if a.peak < 0.03 { failures.append("\(pack.id)[\(i)]: почти тишина, пик \(a.peak)") }
                if a.peak > 1 { failures.append("\(pack.id)[\(i)]: перегруз, пик \(a.peak)") }
                if a.onsetMs > 6 { failures.append("\(pack.id)[\(i)]: звук запаздывает на \(a.onsetMs) мс") }
            }

            let bank = Bank(raw)
            let mix = simulate(bank)
            let mixPeak = max(mix.left.map(abs).max() ?? 0, mix.right.map(abs).max() ?? 0)
            if mixPeak > 1 { failures.append("\(pack.id): микс выше нуля") }
            if mixPeak < 0.05 { failures.append("\(pack.id): микс молчит") }
            if buildTime > 1.5 { failures.append("\(pack.id): собирается \(buildTime) с") }

            // Паки пользователя показываем, но сборку они не роняют.
            if pack.id.hasPrefix("custom:") {
                failures.removeLast(failures.count - failuresBefore)
            }

            let first = analyse(raw.keys[0])
            let name = pack.name.padding(toLength: 20, withPad: " ", startingAt: 0)
            print(String(format: "%@ %6d  %.2f  %6.2f  %7.0f  %7.0f   %.2f", name, all.count, first.peak, first.onsetMs, first.tailMs, centroid(raw.keys[0]), mixPeak))
            if pack.group == .recorded || pack.id == "deep" || pack.id == "creamy" {
                print("    полосы <120 / 300 / 1к / 3к / выше, %: \(bands(raw.keys[0])) пробел: \(bands(raw.space))")
            }
        }

        for tune in Tune.all {
            for note in tune.notes where !(48...84).contains(note) {
                failures.append("\(tune.id): нота \(note) вне диапазона")
            }
        }
        for code in 0..<128 {
            let note = KeyLayout.note(for: KeyLayout.info(code))
            if !(48...84).contains(note) { failures.append("клавиша \(code): нота \(note) вне диапазона") }
        }
        if !MascotPainter.hasArt {
            failures.append("нет картинок маскота в Resources/Mascot")
        }
        let drawStart = Date()
        for i in 0..<120 {
            _ = MascotPainter.image(pose: MascotPose(mood: .happy, handLeft: CGFloat(i % 2)), scale: 2)
        }
        print(String(format: "кадр маскота: %.2f мс", Date().timeIntervalSince(drawStart) / 120 * 1000))
        if Stats.level(for: 0) != 1 || Stats.level(for: 999) != 1 || Stats.level(for: 1000) != 2 {
            failures.append("уровни считаются неверно")
        }

        print("\nмикрофон сейчас используют: \(AudioDevices.processesUsingMic())")
        print("встроенные динамики: \(AudioDevices.builtInOutput().map(String.init) ?? "нет"), вывод по умолчанию: \(AudioDevices.defaultOutput())")

        if failures.isEmpty {
            print("\nОК: все паки в порядке")
            return true
        }
        print("\nОШИБКИ (\(failures.count)):")
        failures.prefix(40).forEach { print("  " + $0) }
        return false
    }

    /// Живой вывод: почти беззвучно проверяет старт движка, задержку и остановку в простое.
    static func latency() {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        func ms(_ ticks: UInt64) -> Double { Double(ticks) * Double(timebase.numer) / Double(timebase.denom) / 1_000_000 }

        let out = AudioOut.shared
        out.setup(preferBuiltIn: false)
        guard let pack = PackCatalog.builtIn.first else { return }
        let sample = Bank(pack.make()).keys[0]

        func measure(_ title: String) {
            let start = mach_absolute_time()
            out.play(sample, gain: 0.003)
            while out.mixer.lastVoiceStart.pointee < start {
                if ms(mach_absolute_time() - start) > 2000 {
                    print("\(title): голос не дошёл до микшера за 2 с")
                    return
                }
                usleep(100)
            }
            print(String(format: "%@: %.1f мс до микса", title, ms(out.mixer.lastVoiceStart.pointee - start)))
        }

        measure("холодный старт")
        for i in 1...5 {
            usleep(180_000)
            measure("прогретый \(i)")
        }
        print(out.statusLine)
    }

    /// Печать, пауза дольше простоя, снова печать. Показывает, доходит ли звук и кто занял микрофон.
    static func watch() {
        let out = AudioOut.shared
        out.setup(preferBuiltIn: false)
        guard let pack = PackCatalog.builtIn.first else { return }
        let sample = Bank(pack.make()).keys[0]

        func burst(_ title: String, seconds: Int) {
            print("--- \(title)")
            for second in 0..<seconds {
                var reached = 0
                for _ in 0..<5 {
                    let start = mach_absolute_time()
                    out.play(sample, gain: 0.003)
                    usleep(200_000)
                    if out.mixer.lastVoiceStart.pointee >= start { reached += 1 }
                }
                print("\(second)с: дошло \(reached)/5, микрофон \(AudioDevices.processesUsingMic()), \(out.statusLine)")
            }
        }

        burst("первая печать", seconds: 6)
        print("--- пауза 15 с")
        for _ in 0..<5 {
            sleep(3)
            print("простой: микрофон \(AudioDevices.processesUsingMic()), \(out.statusLine)")
        }
        burst("снова печать", seconds: 6)
    }

    static func demo(packID: String, to path: String) {
        guard let pack = SoundLibrary.shared.packs.first(where: { $0.id == packID }) else {
            print("нет пака \(packID)")
            return
        }
        let mix = simulate(Bank(pack.make()), seconds: 4, perSecond: 7)
        let format = AVAudioFormat(standardFormatWithSampleRate: Double(SR), channels: 2)!
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(mix.left.count)),
              let file = try? AVAudioFile(forWriting: URL(fileURLWithPath: path), settings: format.settings) else { return }
        buffer.frameLength = AVAudioFrameCount(mix.left.count)
        mix.left.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: mix.left.count) }
        mix.right.withUnsafeBufferPointer { buffer.floatChannelData![1].update(from: $0.baseAddress!, count: mix.right.count) }
        try? file.write(from: buffer)
    }

    private static func writePNG(_ image: CGImage, to url: URL) {
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    /// Лист всех настроений и аксессуаров для проверки глазами.
    static func sheet(to path: String) {
        let moods: [(Mood, String?)] = [
            (.calm, nil), (.happy, "212 зн/мин"), (.fast, "340 зн/мин"), (.fire, "512 зн/мин"), (.oops, nil),
            (.shout, nil), (.sleepy, nil), (.asleep, nil), (.party, "Уровень 5!"), (.poke, nil),
        ]
        var poses: [MascotPose] = moods.map { mood, tag in
            var pose = MascotPose(mood: mood, tag: tag)
            pose.time = 1.3
            if mood == .party {
                pose.confetti = 0.32
                pose.tagIsGold = true
            }
            if mood == .happy {
                pose.handLeft = 1
                pose.litKey = 13
            }
            return pose
        }
        poses += Accessory.allCases.dropFirst().map { MascotPose(mood: .calm, accessory: $0) }

        let scale: CGFloat = 2
        let cell = CGSize(width: MascotPainter.canvas.width * scale, height: MascotPainter.canvas.height * scale)
        let columns = 6
        let rows = (poses.count + columns - 1) / columns
        let width = Int(cell.width) * columns
        let height = Int(cell.height) * rows
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.setFillColor(CGColor(srgbRed: 0.92, green: 0.93, blue: 0.95, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for (i, pose) in poses.enumerated() {
            guard let image = MascotPainter.image(pose: pose, scale: scale) else { continue }
            let x = CGFloat(i % columns) * cell.width
            let y = CGFloat(height) - CGFloat(i / columns + 1) * cell.height
            ctx.draw(image, in: CGRect(origin: CGPoint(x: x, y: y), size: cell))
        }
        if let result = ctx.makeImage() {
            writePNG(result, to: URL(fileURLWithPath: path))
        }
    }

    /// Набор размеров значка из Resources/AppIcon.png. Сам файл готовит scripts/make_art.py.
    static func iconSet(to folder: String) {
        let url = URL(fileURLWithPath: folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        guard let file = CGImageSourceCreateWithURL(URL(fileURLWithPath: "Resources/AppIcon.png") as CFURL, nil),
              let source = CGImageSourceCreateImageAtIndex(file, 0, nil) else {
            print("нет Resources/AppIcon.png")
            return
        }
        let sizes: [(Int, String)] = [
            (16, "16x16"), (32, "16x16@2x"), (32, "32x32"), (64, "32x32@2x"), (128, "128x128"),
            (256, "128x128@2x"), (256, "256x256"), (512, "256x256@2x"), (512, "512x512"), (1024, "512x512@2x"),
        ]
        for (size, name) in sizes {
            guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            ctx.interpolationQuality = .high
            ctx.draw(source, in: CGRect(x: 0, y: 0, width: size, height: size))
            if let image = ctx.makeImage() {
                writePNG(image, to: url.appendingPathComponent("icon_\(name).png"))
            }
        }
    }

    /// Снимки страниц настроек без показа окна.
    static func snapshots(to folder: String) {
        let url = URL(fileURLWithPath: folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSApplication.shared.setActivationPolicy(.prohibited)
        for page in SettingsPage.allCases {
            let selection = PageSelection()
            selection.page = page
            let host = NSHostingView(rootView: SettingsRoot(selection: selection))
            let frame = NSRect(x: 0, y: 0, width: 880, height: 980)
            let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            host.frame = frame
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: url.appendingPathComponent("\(page.rawValue).png"))
            }
        }
    }
}
