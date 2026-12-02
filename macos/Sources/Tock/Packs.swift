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
    case recorded = "Клавиатуры"
    case custom = "Свои паки"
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
    /// Клавиатура, к которой относится запись. Варианты одной клавиатуры делят это имя.
    var family: String = ""
    /// Название варианта записи внутри клавиатуры: Creamy, Clacky, Stock.
    var variant: String? = nil
}

extension PackInfo {
    /// Подпись для меню: клавиатура и вариант записи.
    var displayName: String {
        guard let variant, !variant.isEmpty, !family.isEmpty else { return name }
        return "\(family) · \(variant)"
    }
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
    static let defaultID = "rainy75.creamy"

    /// Синтезированных паков больше нет: звучат только реальные записи клавиатур.
    static let builtIn: [PackInfo] = []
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
