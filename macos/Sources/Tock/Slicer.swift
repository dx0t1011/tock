import AVFoundation
import Foundation

/// Режет сплошную запись печати на отдельные нажатия и складывает их файлами для пака.
/// Запускается вручную: Klats --slice запись.mp3 папка
enum Slicer {
    private struct Stroke {
        var start: Int
        var end: Int
        var peak: Float
        var low: Float
    }

    private static let frame = 96

    static func run(input: String, output: String) -> Bool {
        guard let raw = CustomPacks.decode(URL(fileURLWithPath: input), maxSeconds: 900) else {
            print("не удалось прочитать \(input)")
            return false
        }

        var filtered = Tone(samples: raw)
        filtered.highpass(70)
        let audio = filtered.s

        let energy = stride(from: 0, to: audio.count - frame, by: frame).map { start -> Float in
            var sum: Float = 0
            for i in start..<(start + frame) { sum += abs(audio[i]) }
            return sum / Float(frame)
        }
        let sorted = energy.sorted()
        let floor = sorted[sorted.count / 2]
        let loud = sorted[Int(Double(sorted.count) * 0.999)]
        let threshold = max(floor * 5, loud * 0.05)

        // Начало удара: резкий рост энергии над тем, что было прямо перед ним.
        var onsets: [Int] = []
        for i in 10..<energy.count {
            let before = energy[(i - 8)..<(i - 2)].reduce(0, +) / 6
            if energy[i] > threshold, energy[i] > before * 3, onsets.last.map({ i - $0 > 15 }) ?? true {
                onsets.append(i)
            }
        }

        let quiet = max(floor * 3, loud * 0.02)
        func isQuiet(_ range: Range<Int>) -> Bool {
            range.lowerBound >= 0 && range.upperBound <= energy.count && energy[range].allSatisfy { $0 < quiet }
        }

        func strength(_ onset: Int) -> Float {
            energy[onset..<min(onset + 10, energy.count)].max() ?? 0
        }

        // Одно нажатие — это удар и, если он услышан, отпускание. Перед ударом тишина,
        // а следующий символ в кусок попасть не должен.
        var strokes: [Stroke] = []
        for (index, onset) in onsets.enumerated() {
            guard isQuiet((onset - 22)..<(onset - 2)) else { continue }
            let first = index + 1 < onsets.count ? onsets[index + 1] : energy.count
            let second = index + 2 < onsets.count ? onsets[index + 2] : energy.count

            let end: Int
            if first - onset > 70 {
                end = onset + 65
            } else if first - onset >= 20, strength(first) < strength(onset) * 0.8, second - first >= 30 {
                end = min(first + 40, second - 2)
            } else {
                continue
            }
            guard end < energy.count else { continue }

            let start = onset * frame - 96
            let stop = end * frame
            let piece = audio[start..<stop]
            let peak = piece.map(abs).max() ?? 0
            var lowpassed = Tone(samples: Array(piece))
            lowpassed.lowpass(700)
            let low = lowpassed.s.map(abs).reduce(0, +) / max(0.0001, piece.map(abs).reduce(0, +))
            strokes.append(Stroke(start: start, end: stop, peak: peak, low: low))
        }

        print("ударов найдено: \(onsets.count), чистых: \(strokes.count)")
        guard strokes.count >= 8 else {
            print("слишком мало чистых нажатий")
            return false
        }

        // Обычные клавиши — самые типичные удары. Самый басовитый и сильный звук уходит на пробел.
        let medianPeak = strokes.map(\.peak).sorted()[strokes.count / 2]
        let medianLow = strokes.map(\.low).sorted()[strokes.count / 2]
        func distance(_ s: Stroke) -> Float {
            abs(s.peak / medianPeak - 1) + abs(s.low / medianLow - 1) * 2
        }
        let heavy = strokes.filter { $0.peak >= medianPeak }.sorted { $0.low > $1.low }
        let space = heavy[0]
        let enter = heavy[min(2, heavy.count - 1)]
        let delete = heavy[min(4, heavy.count - 1)]
        let reserved = Set([space.start, enter.start, delete.start])
        let keys = strokes.filter { !reserved.contains($0.start) }.sorted { distance($0) < distance($1) }.prefix(14)

        let folder = URL(fileURLWithPath: output, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        func save(_ stroke: Stroke, _ name: String) {
            var tail = Array(raw[stroke.start..<stroke.end])
            let fade = min(tail.count, Int(0.025 * SR))
            for i in 0..<fade {
                tail[tail.count - 1 - i] *= Float(i) / Float(fade)
            }
            let piece = Tone(samples: tail).finished()
            guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(SR), channels: 1),
                  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(piece.count)) else { return }
            buffer.frameLength = AVAudioFrameCount(piece.count)
            piece.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: piece.count) }
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: SR, AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            ]
            if let file = try? AVAudioFile(forWriting: folder.appendingPathComponent(name + ".wav"), settings: settings) {
                try? file.write(from: buffer)
            }
            print(String(format: "%@: %.0f мс, пик %.3f, доля низов %.2f", name, Double(stroke.end - stroke.start) / Double(SR) * 1000, stroke.peak, stroke.low))
        }

        save(space, "space")
        save(enter, "enter")
        save(delete, "delete")
        for (i, stroke) in keys.enumerated() {
            save(stroke, String(format: "key%02d", i + 1))
        }
        return true
    }
}
