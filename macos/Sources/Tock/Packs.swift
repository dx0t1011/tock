import Foundation

/// Сырые буферы пака. Mixer получает их уже как `Bank`.
struct RawBank {
    var keys: [[Float]]
    var release: [[Float]] = []
    var space: [Float]
    var enter: [Float]
    var delete: [Float]
    var click: [Float]
    var notes: [Int: [Float]] = [:]
    /// Разброс тона между клавишами. Живая запись от него портится сильнее синтеза.
    var pitchSpread = 0.09
}

enum PackGroup: String, CaseIterable {
    case recorded = "Настоящие записи"
    case keyboards = "Клавиатуры"
    case fun = "Весёлые"
    case custom = "Свои"
}

struct PackInfo: Identifiable {
    let id: String
    let name: String
    let note: String
    let group: PackGroup
    let symbol: String
    let tint: (r: Double, g: Double, b: Double)
    var musical = false
    let make: () -> RawBank
}

// MARK: - Модель механической клавиши

struct KeyModel {
    typealias Mode = (f: Float, a: Float, d: Float)

    var modes: [Mode]
    var tick: (a: Float, lo: Float, hi: Float, d: Float)
    var bottom: (delay: Float, a: Float)
    var ring: [Mode] = []
    var soften: Float? = nil
    var attack: Float = 0.0003
    var room: Float = 0.14
    var level: Float = 1
}

private func renderKey(_ m: KeyModel, rng: inout RNG, pitch: Float = 1, weight: Float = 1, length: Float = 0.16, rattle: Float = 0) -> [Float] {
    var t = Tone(length)
    let tilt = rng.jitter(1, 0.08)

    t.noise(d: m.tick.d, a: m.tick.a * weight, lo: m.tick.lo * tilt, hi: m.tick.hi * tilt, rng: &rng)
    for mode in m.modes {
        t.mode(f: rng.jitter(mode.f, 0.05) * pitch, a: rng.jitter(mode.a, 0.2) * 0.45 * weight, d: rng.jitter(mode.d, 0.15), attack: m.attack)
    }

    let hit = rng.jitter(m.bottom.delay, 0.25)
    t.noise(at: hit, d: m.tick.d * 1.5, a: m.tick.a * m.bottom.a * 0.7 * weight, lo: m.tick.lo * 0.7, hi: m.tick.hi * tilt, rng: &rng)
    for mode in m.modes {
        t.mode(at: hit, f: rng.jitter(mode.f, 0.05) * pitch, a: rng.jitter(mode.a, 0.2) * m.bottom.a * weight, d: rng.jitter(mode.d, 0.15) * pow(1 / pitch, 0.6), attack: m.attack)
    }

    for mode in m.ring {
        t.mode(f: rng.jitter(mode.f, 0.03) * pitch, a: rng.jitter(mode.a, 0.25) * weight, d: rng.jitter(mode.d, 0.1))
    }

    // Стабилизаторы длинных клавиш дребезжат чуть позже основного удара.
    if rattle > 0 {
        t.noise(at: hit + 0.011, d: 0.006, a: rattle * m.tick.a, lo: 1100, hi: 5200, rng: &rng)
        t.noise(at: hit + 0.024, d: 0.004, a: rattle * m.tick.a * 0.5, lo: 1500, hi: 6500, rng: &rng)
    }

    if let cutoff = m.soften { t.lowpass(cutoff) }
    t.room(m.room)
    return t.finished(level: m.level * min(weight, 1.15))
}

private func renderRelease(_ m: KeyModel, rng: inout RNG) -> [Float] {
    var t = Tone(0.07)
    t.noise(d: m.tick.d * 0.7, a: m.tick.a * 0.5, lo: m.tick.lo * 1.2, hi: m.tick.hi, rng: &rng)
    for mode in m.modes.prefix(3) {
        t.mode(f: rng.jitter(mode.f, 0.06) * 1.3, a: rng.jitter(mode.a, 0.2) * 0.4, d: mode.d * 0.5, attack: m.attack)
    }
    if let cutoff = m.soften { t.lowpass(cutoff) }
    t.room(m.room * 0.7)
    return t.finished(level: m.level * 0.38)
}

private func renderClick(_ m: KeyModel, rng: inout RNG) -> [Float] {
    var t = Tone(0.06)
    t.noise(d: 0.0012, a: 0.5, lo: 1400, hi: 7000, rng: &rng)
    for mode in m.modes.suffix(3) {
        t.mode(f: rng.jitter(mode.f, 0.04) * 1.5, a: mode.a * 0.5, d: min(mode.d, 0.01))
    }
    if let cutoff = m.soften { t.lowpass(cutoff * 1.4) }
    t.room(m.room * 0.6)
    return t.finished(level: m.level * 0.62)
}

private func keyboard(seed: UInt64, _ m: KeyModel) -> RawBank {
    var rng = RNG(seed: seed)
    var keys: [[Float]] = []
    for _ in 0..<8 { keys.append(renderKey(m, rng: &rng)) }
    var release: [[Float]] = []
    for _ in 0..<4 { release.append(renderRelease(m, rng: &rng)) }
    return RawBank(
        keys: keys,
        release: release,
        space: renderKey(m, rng: &rng, pitch: 0.74, weight: 1.2, length: 0.24, rattle: 0.4),
        enter: renderKey(m, rng: &rng, pitch: 0.85, weight: 1.25, length: 0.2, rattle: 0.22),
        delete: renderKey(m, rng: &rng, pitch: 0.93, weight: 1.05, rattle: 0.1),
        click: renderClick(m, rng: &rng)
    )
}

// MARK: - Инструменты

private let noteRange = 48...84

private func piano(_ midi: Int, rng: inout RNG) -> [Float] {
    let f = hz(midi)
    let base = 0.62 * pow(220 / f, 0.35)
    var t = Tone(0.95)
    for (i, a) in ([1, 0.6, 0.34, 0.2, 0.12, 0.08, 0.05, 0.03] as [Float]).enumerated() {
        let n = Float(i + 1)
        let partial = f * n * (1 + 0.0004 * n * n).squareRoot()
        guard partial < 12_000 else { break }
        let d = base / (1 + 0.5 * (n - 1))
        t.mode(f: partial, a: a * 0.6, d: d, attack: 0.0018)
        t.mode(f: partial * 1.0009, a: a * 0.4, d: d * 0.8, attack: 0.0018)
    }
    t.noise(d: 0.006, a: 0.14, lo: 700, hi: 4800, rng: &rng)
    return t.finished(level: 0.82)
}

private func kalimba(_ midi: Int, rng: inout RNG) -> [Float] {
    let f = hz(midi)
    var t = Tone(0.8)
    t.mode(f: f, a: 1, d: 0.34 * pow(330 / f, 0.25), attack: 0.0012)
    t.mode(f: f * 5.4, a: 0.28, d: 0.05, attack: 0.0006)
    t.mode(f: f * 9.1, a: 0.09, d: 0.018, attack: 0.0004)
    t.noise(d: 0.0025, a: 0.2, lo: 900, hi: 6000, rng: &rng)
    t.room(0.1)
    return t.finished(level: 0.8)
}

private func marimba(_ midi: Int, rng: inout RNG) -> [Float] {
    let f = hz(midi)
    var t = Tone(0.55)
    t.mode(f: f, a: 1, d: 0.2 * pow(330 / f, 0.4), attack: 0.0014)
    t.mode(f: f * 3.93, a: 0.3, d: 0.05, attack: 0.0008)
    t.mode(f: f * 9.2, a: 0.07, d: 0.014, attack: 0.0005)
    t.noise(d: 0.003, a: 0.2, lo: 300, hi: 1800, rng: &rng)
    t.room(0.12)
    return t.finished(level: 0.85)
}

private func chip(_ midi: Int, rng: inout RNG) -> [Float] {
    var t = Tone(0.13)
    t.pulse(f: hz(midi), a: 0.5, length: 0.05, duty: 0.25)
    t.pulse(at: 0.05, f: hz(midi + 12), a: 0.32, length: 0.07, duty: 0.5)
    return t.finished(level: 0.62)
}

private func musical(seed: UInt64, note: (Int, inout RNG) -> [Float], click: (inout RNG) -> [Float]) -> RawBank {
    var rng = RNG(seed: seed)
    var notes: [Int: [Float]] = [:]
    for midi in noteRange { notes[midi] = note(midi, &rng) }

    var chord = Tone(1.1)
    chord.add(note(60, &rng), gain: 0.7)
    chord.add(note(64, &rng), at: 0.045, gain: 0.7)
    chord.add(note(67, &rng), at: 0.09, gain: 0.7)
    chord.add(note(72, &rng), at: 0.135, gain: 0.7)

    return RawBank(
        keys: [notes[60]!, notes[64]!, notes[67]!, notes[72]!],
        space: note(43, &rng),
        enter: chord.finished(level: 0.85),
        delete: note(46, &rng),
        click: click(&rng),
        notes: notes
    )
}

func softTick(_ rng: inout RNG) -> [Float] {
    var t = Tone(0.04)
    t.noise(d: 0.0016, a: 0.6, lo: 1200, hi: 6000, rng: &rng)
    t.mode(f: 1900, a: 0.2, d: 0.006)
    return t.finished(level: 0.5)
}

// MARK: - Весёлые паки

private func typewriterBank() -> RawBank {
    var rng = RNG(seed: 101)

    func strike(_ rng: inout RNG, pitch: Float = 1) -> [Float] {
        var t = Tone(0.16)
        t.noise(d: 0.0026, a: 0.9, lo: 1100, hi: 7500, rng: &rng)
        t.mode(f: rng.jitter(980, 0.07) * pitch, a: 0.5, d: 0.012)
        t.mode(f: rng.jitter(2350, 0.06) * pitch, a: 0.38, d: 0.009)
        t.mode(f: rng.jitter(3720, 0.05) * pitch, a: 0.2, d: 0.016)
        let back = rng.range(0.024, 0.034)
        t.noise(at: back, d: 0.005, a: 0.32, lo: 300, hi: 2200, rng: &rng)
        t.mode(at: back, f: rng.jitter(420, 0.06) * pitch, a: 0.4, d: 0.018)
        t.room(0.2)
        return t.finished(level: 1)
    }

    var keys: [[Float]] = []
    for _ in 0..<8 { keys.append(strike(&rng)) }

    var space = Tone(0.12)
    space.noise(d: 0.003, a: 0.4, lo: 300, hi: 2200, rng: &rng)
    space.mode(f: 240, a: 0.8, d: 0.028)
    space.mode(f: 610, a: 0.3, d: 0.012)
    space.room(0.2)

    var carriage = Tone(0.72)
    carriage.mode(f: 2380, a: 0.5, d: 0.2)
    carriage.mode(f: 3610, a: 0.22, d: 0.13)
    carriage.mode(f: 5290, a: 0.1, d: 0.07)
    for i in 0..<16 {
        let at = 0.13 + Float(i) * 0.024
        carriage.noise(at: at, d: 0.004, a: 0.34 * (1 - Float(i) / 20), lo: 900, hi: 6000, rng: &rng)
        carriage.mode(at: at, f: rng.range(420, 620), a: 0.13, d: 0.01)
    }
    carriage.mode(at: 0.54, f: 180, a: 0.6, d: 0.05)
    carriage.noise(at: 0.54, d: 0.006, a: 0.35, lo: 300, hi: 3000, rng: &rng)
    carriage.room(0.16)

    return RawBank(
        keys: keys,
        space: space.finished(level: 0.8),
        enter: carriage.finished(level: 0.9),
        delete: strike(&rng, pitch: 0.8),
        click: softTick(&rng)
    )
}

private func bubblesBank() -> RawBank {
    var rng = RNG(seed: 102)

    func bubble(_ rng: inout RNG, f: Float, size: Float = 1) -> [Float] {
        var t = Tone(0.16 * size)
        t.mode(f: f, a: 1, d: 0.028 * size, attack: 0.0025, glide: 8 / size)
        t.mode(at: 0.022 * size, f: f * rng.range(1.3, 1.7), a: 0.3, d: 0.016 * size, attack: 0.002, glide: 10 / size)
        return t.finished(level: 0.8)
    }

    var keys: [[Float]] = []
    for _ in 0..<8 { keys.append(bubble(&rng, f: rng.range(520, 1250))) }

    var trio = Tone(0.3)
    trio.add(bubble(&rng, f: 420, size: 1.4))
    trio.add(bubble(&rng, f: 640), at: 0.06, gain: 0.8)
    trio.add(bubble(&rng, f: 930), at: 0.11, gain: 0.7)

    var pop = Tone(0.06)
    pop.mode(f: 1500, a: 1, d: 0.009, attack: 0.0006, glide: -18)
    pop.noise(d: 0.002, a: 0.3, lo: 1800, hi: 8000, rng: &rng)

    return RawBank(
        keys: keys,
        space: bubble(&rng, f: 300, size: 1.8),
        enter: trio.finished(level: 0.85),
        delete: pop.finished(level: 0.7),
        click: bubble(&rng, f: 1500, size: 0.6)
    )
}

private func rainBank() -> RawBank {
    var rng = RNG(seed: 103)

    func drop(_ rng: inout RNG, f: Float, big: Float = 1) -> [Float] {
        var t = Tone(0.16 * big)
        t.noise(d: 0.003 * big, a: 0.26, lo: 1800, hi: 9000, rng: &rng)
        t.mode(at: 0.002, f: f, a: 1, d: 0.016 * big, attack: 0.0012, glide: 10)
        t.noise(at: 0.016, d: 0.018 * big, a: 0.05, lo: 3000, hi: 11_000, rng: &rng)
        t.room(0.18)
        return t.finished(level: 0.72)
    }

    var keys: [[Float]] = []
    for _ in 0..<10 { keys.append(drop(&rng, f: rng.range(1300, 3300))) }

    var splash = Tone(0.4)
    splash.add(drop(&rng, f: 700, big: 2.2))
    splash.noise(at: 0.01, d: 0.09, a: 0.16, lo: 1500, hi: 10_000, rng: &rng)
    for _ in 0..<5 {
        splash.add(drop(&rng, f: rng.range(1800, 3600)), at: rng.range(0.04, 0.22), gain: 0.35)
    }

    return RawBank(
        keys: keys,
        space: drop(&rng, f: 900, big: 1.8),
        enter: splash.finished(level: 0.8),
        delete: drop(&rng, f: 620, big: 1.2),
        click: drop(&rng, f: 3800, big: 0.7)
    )
}

private func glassBank() -> RawBank {
    var rng = RNG(seed: 104)

    func clink(_ rng: inout RNG, f: Float, ring: Float = 1) -> [Float] {
        var t = Tone(0.32 * ring)
        t.noise(d: 0.0012, a: 0.4, lo: 3000, hi: 13_000, rng: &rng)
        for (ratio, a, d) in [(1, 1, 0.075), (1.58, 0.6, 0.05), (2.21, 0.4, 0.034), (3.1, 0.22, 0.02)] as [(Float, Float, Float)] {
            t.mode(f: rng.jitter(f * ratio, 0.012), a: a, d: d * ring)
        }
        t.room(0.08)
        return t.finished(level: 0.6)
    }

    var keys: [[Float]] = []
    for _ in 0..<8 { keys.append(clink(&rng, f: rng.range(2300, 3500))) }

    var cheers = Tone(0.5)
    cheers.add(clink(&rng, f: 1900, ring: 1.3))
    cheers.add(clink(&rng, f: 2500, ring: 1.3), at: 0.07, gain: 0.8)

    return RawBank(
        keys: keys,
        space: clink(&rng, f: 1500, ring: 1.3),
        enter: cheers.finished(level: 0.7),
        delete: clink(&rng, f: 1800, ring: 0.8),
        click: clink(&rng, f: 4200, ring: 0.6)
    )
}

private func laserBank() -> RawBank {
    var rng = RNG(seed: 105)

    func pew(_ rng: inout RNG, f: Float, glide: Float = -22, d: Float = 0.06) -> [Float] {
        var t = Tone(0.2)
        t.mode(f: f, a: 1, d: d, attack: 0.0006, glide: glide)
        t.mode(f: f * 2.01, a: 0.24, d: d * 0.7, attack: 0.0006, glide: glide)
        t.mode(f: f * 0.5, a: 0.2, d: d, attack: 0.0006, glide: glide)
        return t.finished(level: 0.62)
    }

    var keys: [[Float]] = []
    for _ in 0..<8 { keys.append(pew(&rng, f: rng.range(2100, 3100))) }

    var double = Tone(0.3)
    double.add(pew(&rng, f: 2800))
    double.add(pew(&rng, f: 2200), at: 0.085, gain: 0.85)

    return RawBank(
        keys: keys,
        space: pew(&rng, f: 1500, glide: -14, d: 0.09),
        enter: double.finished(level: 0.65),
        delete: pew(&rng, f: 500, glide: 20, d: 0.05),
        click: pew(&rng, f: 3800, glide: -36, d: 0.024)
    )
}

private func drumsBank() -> RawBank {
    var rng = RNG(seed: 106)

    func hat(_ rng: inout RNG) -> [Float] {
        var t = Tone(0.07)
        t.noise(d: rng.range(0.012, 0.02), a: 1, lo: 7000, hi: 16_000, rng: &rng)
        return t.finished(level: 0.55)
    }

    func rim(_ rng: inout RNG) -> [Float] {
        var t = Tone(0.05)
        t.mode(f: rng.jitter(1720, 0.04), a: 1, d: 0.008)
        t.mode(f: rng.jitter(820, 0.04), a: 0.6, d: 0.012)
        t.noise(d: 0.0012, a: 0.5, lo: 2000, hi: 9000, rng: &rng)
        return t.finished(level: 0.6)
    }

    var keys: [[Float]] = []
    for _ in 0..<6 { keys.append(hat(&rng)) }
    for _ in 0..<2 { keys.append(rim(&rng)) }

    var kick = Tone(0.26)
    kick.mode(f: 135, a: 1, d: 0.09, attack: 0.0008, glide: -14)
    kick.noise(d: 0.002, a: 0.25, lo: 1500, hi: 6000, rng: &rng)

    var snare = Tone(0.26)
    snare.mode(f: 192, a: 0.7, d: 0.05, attack: 0.0006)
    snare.mode(f: 330, a: 0.3, d: 0.03, attack: 0.0006)
    snare.noise(d: 0.06, a: 0.75, lo: 1300, hi: 9500, rng: &rng)

    var tom = Tone(0.24)
    tom.mode(f: 150, a: 1, d: 0.08, attack: 0.0008, glide: -2.5)
    tom.noise(d: 0.003, a: 0.2, lo: 800, hi: 4000, rng: &rng)

    return RawBank(
        keys: keys,
        space: kick.finished(level: 1.1),
        enter: snare.finished(level: 1),
        delete: tom.finished(level: 0.95),
        click: rim(&rng)
    )
}

// MARK: - Каталог

enum PackCatalog {
    static let defaultID = "rainy75"

    static let builtIn: [PackInfo] = [
        PackInfo(id: "deep", name: "Глубокий", note: "Тяжёлый низкий стук кастомной клавиатуры", group: .keyboards, symbol: "circle.bottomhalf.filled", tint: (0.36, 0.33, 0.62), make: {
            keyboard(seed: 1, KeyModel(
                modes: [(205, 1, 0.034), (335, 0.7, 0.024), (610, 0.34, 0.014), (1140, 0.12, 0.007)],
                tick: (0.22, 500, 2600, 0.0016), bottom: (0.0048, 1), soften: 5200, room: 0.17
            ))
        }),
        PackInfo(id: "creamy", name: "Кремовый", note: "Гладкий, мягкий, без острых краёв", group: .keyboards, symbol: "drop.halffull", tint: (0.86, 0.68, 0.46), make: {
            keyboard(seed: 2, KeyModel(
                modes: [(380, 1, 0.024), (640, 0.62, 0.018), (1210, 0.28, 0.01), (2380, 0.1, 0.006)],
                tick: (0.3, 700, 4200, 0.0014), bottom: (0.0052, 0.9), soften: 6200, room: 0.15
            ))
        }),
        PackInfo(id: "clicky", name: "Кликер", note: "Звонкий щелчок синих свитчей", group: .keyboards, symbol: "bolt.fill", tint: (0.2, 0.5, 0.92), make: {
            keyboard(seed: 3, KeyModel(
                modes: [(720, 0.5, 0.012), (1510, 0.6, 0.009), (3280, 0.55, 0.006)],
                tick: (0.95, 2200, 9000, 0.0009), bottom: (0.0125, 0.8), room: 0.12
            ))
        }),
        PackInfo(id: "hush", name: "Шёпот", note: "Почти неслышный, для ночи", group: .keyboards, symbol: "moon.fill", tint: (0.38, 0.44, 0.56), make: {
            keyboard(seed: 4, KeyModel(
                modes: [(255, 1, 0.012), (470, 0.6, 0.009), (880, 0.2, 0.005)],
                tick: (0.08, 300, 1400, 0.0016), bottom: (0.004, 0.75), soften: 1900, attack: 0.0012, room: 0.08, level: 0.5
            ))
        }),
        PackInfo(id: "laptop", name: "Ноутбук", note: "Сухой пластиковый тик ножниц", group: .keyboards, symbol: "laptopcomputer", tint: (0.5, 0.55, 0.6), make: {
            keyboard(seed: 5, KeyModel(
                modes: [(880, 1, 0.009), (1720, 0.7, 0.006), (3200, 0.32, 0.004)],
                tick: (0.45, 1400, 7000, 0.0009), bottom: (0.0028, 0.85), room: 0.07, level: 0.8
            ))
        }),
        PackInfo(id: "membrane", name: "Мембрана", note: "Глухая резинка офисной клавиатуры", group: .keyboards, symbol: "rectangle.compress.vertical", tint: (0.45, 0.42, 0.4), make: {
            keyboard(seed: 6, KeyModel(
                modes: [(320, 1, 0.018), (545, 0.68, 0.014), (910, 0.3, 0.009)],
                tick: (0.14, 500, 2200, 0.0034), bottom: (0.007, 0.8), soften: 3000, attack: 0.002, room: 0.09, level: 0.85
            ))
        }),
        PackInfo(id: "spring", name: "Пружина", note: "Лязг и пружинный звон из 80-х", group: .keyboards, symbol: "tornado", tint: (0.68, 0.6, 0.42), make: {
            keyboard(seed: 7, KeyModel(
                modes: [(1120, 1, 0.012), (2280, 0.72, 0.008), (540, 0.5, 0.018)],
                tick: (0.75, 1600, 8200, 0.0013), bottom: (0.0085, 1),
                ring: [(4180, 0.1, 0.05), (6120, 0.06, 0.036)], room: 0.18
            ))
        }),
        PackInfo(id: "metal", name: "Алюминий", note: "Металлический корпус с лёгким звоном", group: .keyboards, symbol: "cube.fill", tint: (0.55, 0.66, 0.72), make: {
            keyboard(seed: 8, KeyModel(
                modes: [(415, 1, 0.02), (760, 0.7, 0.014), (1480, 0.3, 0.008)],
                tick: (0.4, 900, 5600, 0.0012), bottom: (0.0052, 1),
                ring: [(2930, 0.07, 0.07), (4420, 0.05, 0.05), (5640, 0.03, 0.04)], room: 0.16
            ))
        }),
        PackInfo(id: "vintage", name: "Винтаж", note: "Бежевый терминал с полым корпусом", group: .keyboards, symbol: "desktopcomputer", tint: (0.76, 0.7, 0.56), make: {
            keyboard(seed: 9, KeyModel(
                modes: [(235, 0.7, 0.026), (520, 1, 0.016), (1040, 0.6, 0.011), (2100, 0.3, 0.007)],
                tick: (0.55, 1100, 6000, 0.0013), bottom: (0.0066, 0.95), room: 0.24
            ))
        }),
        PackInfo(id: "pillow", name: "Подушка", note: "Мягкий хлопок, как по маршмеллоу", group: .keyboards, symbol: "cloud.fill", tint: (0.72, 0.62, 0.8), make: {
            keyboard(seed: 10, KeyModel(
                modes: [(150, 1, 0.03), (262, 0.7, 0.022), (425, 0.3, 0.012)],
                tick: (0.06, 300, 1100, 0.0024), bottom: (0.006, 0.9), soften: 1500, attack: 0.0026, room: 0.12, level: 0.72
            ))
        }),

        PackInfo(id: "typewriter", name: "Машинка", note: "Печатная: удар литеры, звонок и каретка на Enter", group: .fun, symbol: "doc.text.fill", tint: (0.42, 0.36, 0.32), make: typewriterBank),
        PackInfo(id: "chip", name: "8-бит", note: "Приставочные писки. Умеет играть мелодии", group: .fun, symbol: "gamecontroller.fill", tint: (0.3, 0.72, 0.42), musical: true, make: {
            musical(seed: 201, note: chip) { rng in
                var t = Tone(0.04)
                t.pulse(f: 1760, a: 0.5, length: 0.03)
                return t.finished(level: 0.5)
            }
        }),
        PackInfo(id: "bubbles", name: "Пузыри", note: "Каждая клавиша — буль", group: .fun, symbol: "bubbles.and.sparkles.fill", tint: (0.3, 0.68, 0.9), make: bubblesBank),
        PackInfo(id: "piano", name: "Пианино", note: "Клавиатура становится инструментом", group: .fun, symbol: "pianokeys", tint: (0.2, 0.2, 0.24), musical: true, make: {
            musical(seed: 202, note: piano, click: softTick)
        }),
        PackInfo(id: "kalimba", name: "Калимба", note: "Тёплые металлические язычки", group: .fun, symbol: "music.note", tint: (0.84, 0.5, 0.3), musical: true, make: {
            musical(seed: 203, note: kalimba, click: softTick)
        }),
        PackInfo(id: "marimba", name: "Маримба", note: "Деревянные пластины, мягкий стук", group: .fun, symbol: "music.quarternote.3", tint: (0.62, 0.38, 0.22), musical: true, make: {
            musical(seed: 204, note: marimba, click: softTick)
        }),
        PackInfo(id: "rain", name: "Дождь", note: "Капли, а на Enter целая лужа", group: .fun, symbol: "cloud.rain.fill", tint: (0.36, 0.56, 0.76), make: rainBank),
        PackInfo(id: "glass", name: "Стекло", note: "Лёгкий звон бокалов", group: .fun, symbol: "wineglass.fill", tint: (0.5, 0.78, 0.8), make: glassBank),
        PackInfo(id: "laser", name: "Лазер", note: "Пиу-пиу на каждую букву", group: .fun, symbol: "sparkle", tint: (0.86, 0.26, 0.5), make: laserBank),
        PackInfo(id: "drums", name: "Барабаны", note: "Хэты на буквах, бочка на пробеле, снейр на Enter", group: .fun, symbol: "circle.circle.fill", tint: (0.82, 0.3, 0.26), make: drumsBank),
    ]
}

/// Короткая фанфара на новый уровень и рекорд.
func fanfare() -> [Float] {
    var rng = RNG(seed: 300)
    var t = Tone(0.9)
    for (i, midi) in [72, 76, 79, 84].enumerated() {
        t.add(kalimba(midi, rng: &rng), at: Float(i) * 0.085, gain: 0.8)
    }
    return t.finished(level: 0.9)
}
