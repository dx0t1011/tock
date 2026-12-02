import Foundation

let SR: Float = 48_000

/// Детерминированный генератор: паки звучат одинаково при каждом запуске.
struct RNG {
    private var state: UInt64

    init(seed: UInt64) {
        state = (seed &+ 1) &* 0x9E37_79B9_7F4A_7C15 | 1
    }

    mutating func next() -> UInt64 {
        state ^= state >> 12
        state ^= state << 25
        state ^= state >> 27
        return state &* 2_685_821_657_736_338_717
    }

    mutating func unit() -> Float { Float(next() >> 40) / Float(1 << 24) }
    mutating func bipolar() -> Float { unit() * 2 - 1 }
    mutating func range(_ lo: Float, _ hi: Float) -> Float { lo + (hi - lo) * unit() }
    mutating func jitter(_ value: Float, _ amount: Float) -> Float { value * (1 + bipolar() * amount) }
}

struct Biquad {
    private var b0: Float, b1: Float, b2: Float, a1: Float, a2: Float
    private var z1: Float = 0, z2: Float = 0

    private init(b0: Float, b1: Float, b2: Float, a0: Float, a1: Float, a2: Float) {
        self.b0 = b0 / a0
        self.b1 = b1 / a0
        self.b2 = b2 / a0
        self.a1 = a1 / a0
        self.a2 = a2 / a0
    }

    static func lowpass(_ freq: Float, q: Float = 0.707) -> Biquad {
        let w = 2 * Float.pi * min(freq, SR * 0.45) / SR
        let alpha = sin(w) / (2 * q)
        let c = cos(w)
        return Biquad(b0: (1 - c) / 2, b1: 1 - c, b2: (1 - c) / 2, a0: 1 + alpha, a1: -2 * c, a2: 1 - alpha)
    }

    static func highpass(_ freq: Float, q: Float = 0.707) -> Biquad {
        let w = 2 * Float.pi * min(freq, SR * 0.45) / SR
        let alpha = sin(w) / (2 * q)
        let c = cos(w)
        return Biquad(b0: (1 + c) / 2, b1: -(1 + c), b2: (1 + c) / 2, a0: 1 + alpha, a1: -2 * c, a2: 1 - alpha)
    }

    mutating func process(_ x: Float) -> Float {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }
}

/// Моно-буфер, в который складываются части звука.
struct Tone {
    var s: [Float]

    init(_ seconds: Float) {
        s = [Float](repeating: 0, count: max(1, Int(seconds * SR)))
    }

    init(samples: [Float]) {
        s = samples
    }

    /// Затухающая синусоида: один резонанс корпуса, струны или пластины.
    mutating func mode(at start: Float = 0, f: Float, a: Float, d: Float, attack: Float = 0.0003, glide: Float = 0) {
        var i = Int(start * SR)
        let dt = 1 / SR
        let step = exp(-dt / d)
        var env: Float = 1
        var phase: Float = 0
        var t: Float = 0
        let twoPi = 2 * Float.pi
        while i < s.count && env > 0.0002 {
            let freq = glide == 0 ? f : f * exp(glide * t)
            phase += twoPi * freq * dt
            if phase > twoPi { phase -= twoPi }
            let rise = t < attack ? t / attack : 1
            s[i] += a * rise * env * sin(phase)
            env *= step
            t += dt
            i += 1
        }
    }

    /// Короткий шумовой всплеск в полосе lo...hi.
    mutating func noise(at start: Float = 0, d: Float, a: Float, lo: Float, hi: Float, attack: Float = 0.0002, rng: inout RNG) {
        var i = Int(start * SR)
        let dt = 1 / SR
        let step = exp(-dt / d)
        var env: Float = 1
        var t: Float = 0
        var hp1 = Biquad.highpass(lo), hp2 = Biquad.highpass(lo)
        var lp1 = Biquad.lowpass(hi), lp2 = Biquad.lowpass(hi)
        while i < s.count && env > 0.0005 {
            let x = lp2.process(lp1.process(hp2.process(hp1.process(rng.bipolar()))))
            let rise = t < attack ? t / attack : 1
            s[i] += a * rise * env * x
            env *= step
            t += dt
            i += 1
        }
    }

    /// Прямоугольная волна с заданной скважностью — основа 8-битного звука.
    mutating func pulse(at start: Float = 0, f: Float, a: Float, length: Float, duty: Float = 0.25, glide: Float = 0) {
        var i = Int(start * SR)
        let end = min(s.count, i + Int(length * SR))
        let total = Float(max(1, end - i))
        var phase: Float = 0
        var n: Float = 0
        while i < end {
            let freq = glide == 0 ? f : f * exp(glide * n / SR)
            phase += freq / SR
            if phase >= 1 { phase -= 1 }
            let shape: Float = phase < duty ? 1 : -1
            let env = min(1, n / 48) * min(1, (total - n) / (total * 0.35))
            s[i] += a * shape * env
            n += 1
            i += 1
        }
    }

    mutating func add(_ other: [Float], at start: Float = 0, gain: Float = 1) {
        let offset = Int(start * SR)
        guard offset < s.count else { return }
        for i in 0..<min(other.count, s.count - offset) {
            s[offset + i] += other[i] * gain
        }
    }

    mutating func lowpass(_ freq: Float) {
        var a = Biquad.lowpass(freq), b = Biquad.lowpass(freq)
        for i in s.indices { s[i] = b.process(a.process(s[i])) }
    }

    mutating func highpass(_ freq: Float) {
        var a = Biquad.highpass(freq)
        for i in s.indices { s[i] = a.process(s[i]) }
    }

    /// Несколько ранних отражений — звук перестаёт быть «сухим» и садится на стол.
    mutating func room(_ amount: Float) {
        guard amount > 0 else { return }
        let dry = s
        for (delay, gain, damp) in [(0.0071, 0.8, 5200), (0.0133, 0.55, 3600), (0.0219, 0.35, 2400), (0.0347, 0.2, 1500)] as [(Float, Float, Float)] {
            var lp = Biquad.lowpass(damp)
            let offset = Int(delay * SR)
            guard offset < s.count else { continue }
            for i in 0..<(s.count - offset) {
                s[i + offset] += lp.process(dry[i]) * gain * amount
            }
        }
    }

    /// Убирает постоянку и хвост тишины, выравнивает громкость по первым 40 мс.
    func finished(level: Float = 1) -> [Float] {
        var out = s
        var dc = Biquad.highpass(28)
        for i in out.indices { out[i] = dc.process(out[i]) }

        var end = out.count
        while end > 64 && abs(out[end - 1]) < 0.0006 { end -= 1 }
        out.removeLast(out.count - end)

        let window = min(out.count, Int(0.04 * SR))
        var energy: Float = 0
        var peak: Float = 0
        for i in 0..<window { energy += out[i] * out[i] }
        for x in out { peak = max(peak, abs(x)) }
        guard peak > 0 else { return out }

        let rms = (energy / Float(window)).squareRoot()
        let gain = min(0.17 * level / max(rms, 0.0001), 0.92 / peak)
        for i in out.indices { out[i] *= gain }

        let fade = min(out.count, Int(0.003 * SR))
        for i in 0..<fade {
            out[out.count - 1 - i] *= Float(i) / Float(fade)
        }
        return out
    }
}

func hz(_ midi: Int) -> Float {
    440 * pow(2, (Float(midi) - 69) / 12)
}
