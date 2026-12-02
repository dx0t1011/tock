import AppKit

/// Решает, что и как прозвучит на каждое нажатие. Звук уходит прямо из потока клавиш,
/// а маскот и счётчики получают событие через главный поток.
final class SoundDirector {
    private var songIndex = 0
    private var rng = RNG(seed: UInt64(Date().timeIntervalSince1970))
    private var screenWidth: CGFloat = NSScreen.main?.frame.width ?? 1440
    private let songLock = NSLock()
    private var currentSong = Tune.all[0].notes

    private var songNotes: [Int] {
        songLock.lock()
        defer { songLock.unlock() }
        return currentSong
    }

    func setTune(_ id: String) {
        songLock.lock()
        currentSong = Tune.find(id).notes
        songIndex = 0
        songLock.unlock()
    }

    private var isAudible: Bool {
        live.pointee.soundOn && !(live.pointee.quietInCalls && live.pointee.inCall)
    }

    private var gain: Float {
        let v = live.pointee.volume
        return v * v
    }

    private func pan(_ x: Float) -> Float {
        live.pointee.stereo ? (x * 2 - 1) * 0.65 : 0
    }

    func keyDown(_ code: Int) {
        let info = KeyLayout.info(code)
        if isAudible, let bank = SoundLibrary.shared.currentBank(), info.kind != .modifier || live.pointee.modifiers {
            play(info, code: code, bank: bank)
        }
        DispatchQueue.main.async {
            Stats.shared.record(isTyping: info.isTyping)
            MascotController.shared.key(info)
        }
    }

    private func play(_ info: KeyInfo, code: Int, bank: Bank) {
        let position = pan(info.x)
        let humanize = rng.range(0.92, 1.05)

        if bank.isMusical && live.pointee.songMode && info.kind != .modifier {
            let notes = songNotes
            if info.kind == .delete { songIndex = max(0, songIndex - 2) }
            let midi = notes[songIndex % notes.count]
            songIndex = (songIndex + 1) % notes.count
            if let sample = bank.notes[midi] {
                AudioOut.shared.play(sample, gain: gain * humanize, pan: position * 0.5)
            }
            return
        }

        switch info.kind {
        case .space:
            AudioOut.shared.play(bank.space, gain: gain * humanize, pan: position)
        case .enter:
            AudioOut.shared.play(bank.enter, gain: gain * humanize, pan: position)
        case .delete:
            AudioOut.shared.play(bank.delete, gain: gain * humanize, pan: position)
        case .modifier:
            AudioOut.shared.play(bank.keys[code % bank.keys.count], gain: gain * 0.55, pan: position, rate: 0.92)
        case .regular, .function:
            if bank.isMusical, let sample = bank.notes[KeyLayout.note(for: info)] {
                AudioOut.shared.play(sample, gain: gain * humanize, pan: position)
            } else {
                // Своя запись и свой тон на каждую клавишу: иначе слух быстро ловит повтор.
                let sample = bank.keys[(code &* 7) % bank.keys.count]
                let tone = 1 + (Double((code &* 37) % 61) / 61 - 0.5) * bank.pitchSpread
                AudioOut.shared.play(sample, gain: gain * humanize, pan: position, rate: tone + Double(rng.bipolar()) * bank.pitchSpread * 0.09)
            }
        }
    }

    func keyUp(_ code: Int) {
        guard live.pointee.release, isAudible, let bank = SoundLibrary.shared.currentBank(), !bank.release.isEmpty else { return }
        let info = KeyLayout.info(code)
        if info.kind == .modifier && !live.pointee.modifiers { return }
        AudioOut.shared.play(bank.release[code % bank.release.count], gain: gain, pan: pan(info.x), rate: 1 + Double(rng.bipolar()) * 0.03)
    }

    func capsLock(_ isOn: Bool) {
        DispatchQueue.main.async { MascotController.shared.capsLock(isOn) }
    }

    func mouseDown(at point: CGPoint) {
        guard live.pointee.clicks, isAudible, let bank = SoundLibrary.shared.currentBank() else { return }
        let x = Float(max(0, min(1, point.x / screenWidth)))
        AudioOut.shared.play(bank.click, gain: gain * 0.8, pan: pan(x) * 0.7, rate: 1 + Double(rng.bipolar()) * 0.02)
    }

    /// Короткий проигрыш, чтобы услышать пак при выборе в настройках.
    func preview() {
        guard let bank = SoundLibrary.shared.currentBank(), Prefs.shared.soundOn else { return }
        let codes = [0, 14, 37, 49, 31, 5]
        for (i, code) in codes.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.11) { [self] in
                play(KeyLayout.info(code), code: code, bank: bank)
            }
        }
    }

    func poke() {
        guard live.pointee.clicks, isAudible, let bank = SoundLibrary.shared.currentBank() else { return }
        AudioOut.shared.play(bank.keys[0], gain: gain, rate: 1.25)
    }

    func celebrate() {
        guard isAudible else { return }
        AudioOut.shared.play(SoundLibrary.shared.fanfareSample, gain: gain * 0.8)
    }
}
