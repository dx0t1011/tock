import AVFoundation
import CoreAudio
import os

/// Буфер в постоянной памяти: аудиопоток читает его напрямую.
final class Sample {
    let data: UnsafeMutablePointer<Float>
    let count: Int

    init(_ source: [Float]) {
        count = max(source.count, 2)
        data = .allocate(capacity: count)
        data.initialize(repeating: 0, count: count)
        source.withUnsafeBufferPointer { buffer in
            if let base = buffer.baseAddress {
                data.update(from: base, count: source.count)
            }
        }
    }

    deinit {
        data.deallocate()
    }
}

final class Bank {
    let keys: [Sample]
    let release: [Sample]
    let space: Sample
    let enter: Sample
    let delete: Sample
    let click: Sample
    let notes: [Int: Sample]
    let pitchSpread: Double

    init(_ raw: RawBank) {
        keys = raw.keys.map(Sample.init)
        release = raw.release.map(Sample.init)
        space = Sample(raw.space)
        enter = Sample(raw.enter)
        delete = Sample(raw.delete)
        click = Sample(raw.click)
        notes = raw.notes.mapValues(Sample.init)
        pitchSpread = raw.pitchSpread
    }

    var isMusical: Bool { !notes.isEmpty }
}

struct Voice {
    var data: UnsafePointer<Float>?
    var count: Int
    var pos: Double
    var rate: Double
    var left: Float
    var right: Float
}

/// Смешивает голоса. `render` работает в аудиопотоке: без выделений памяти и без ожидания блокировок.
final class Mixer {
    static let maxVoices = 32
    static let queueSize = 64

    private let voices: UnsafeMutablePointer<Voice>
    private let queue: UnsafeMutablePointer<Voice>
    private let cursors: UnsafeMutablePointer<Int>
    private let lock: UnsafeMutablePointer<os_unfair_lock>

    /// Момент, когда голос последний раз попал в микс. Нужен только замеру задержки.
    let lastVoiceStart: UnsafeMutablePointer<UInt64>

    init() {
        let empty = Voice(data: nil, count: 0, pos: 0, rate: 1, left: 0, right: 0)
        voices = .allocate(capacity: Mixer.maxVoices)
        voices.initialize(repeating: empty, count: Mixer.maxVoices)
        queue = .allocate(capacity: Mixer.queueSize)
        queue.initialize(repeating: empty, count: Mixer.queueSize)
        cursors = .allocate(capacity: 2)
        cursors.initialize(repeating: 0, count: 2)
        lock = .allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
        lastVoiceStart = .allocate(capacity: 1)
        lastVoiceStart.initialize(to: 0)
    }

    func push(_ sample: Sample, gain: Float, pan: Float, rate: Double) {
        let angle = (pan + 1) * Float.pi / 4
        let voice = Voice(data: UnsafePointer(sample.data), count: sample.count, pos: 0, rate: rate, left: gain * cos(angle), right: gain * sin(angle))
        os_unfair_lock_lock(lock)
        let next = (cursors[1] + 1) % Mixer.queueSize
        if next != cursors[0] {
            queue[cursors[1]] = voice
            cursors[1] = next
        }
        os_unfair_lock_unlock(lock)
    }

    private func start(_ voice: Voice) {
        lastVoiceStart.pointee = mach_absolute_time()
        var slot = 0
        var furthest = -1.0
        for i in 0..<Mixer.maxVoices {
            if voices[i].data == nil {
                voices[i] = voice
                return
            }
            let progress = voices[i].pos / Double(voices[i].count)
            if progress > furthest {
                furthest = progress
                slot = i
            }
        }
        voices[slot] = voice
    }

    @discardableResult
    func render(frames: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) -> Bool {
        if os_unfair_lock_trylock(lock) {
            while cursors[0] != cursors[1] {
                start(queue[cursors[0]])
                cursors[0] = (cursors[0] + 1) % Mixer.queueSize
            }
            os_unfair_lock_unlock(lock)
        }

        left.update(repeating: 0, count: frames)
        right.update(repeating: 0, count: frames)

        var audible = false
        for v in 0..<Mixer.maxVoices {
            guard let data = voices[v].data else { continue }
            audible = true
            let last = voices[v].count - 1
            let rate = voices[v].rate
            let gl = voices[v].left
            let gr = voices[v].right
            var pos = voices[v].pos
            var i = 0
            while i < frames {
                let index = Int(pos)
                if index >= last {
                    voices[v].data = nil
                    break
                }
                let frac = Float(pos - Double(index))
                let x = data[index] + (data[index + 1] - data[index]) * frac
                left[i] += x * gl
                right[i] += x * gr
                pos += rate
                i += 1
            }
            voices[v].pos = pos
        }

        if audible {
            for i in 0..<frames {
                left[i] = Mixer.limit(left[i])
                right[i] = Mixer.limit(right[i])
            }
        }
        return audible
    }

    @inline(__always)
    private static func limit(_ x: Float) -> Float {
        let a = abs(x)
        if a <= 0.8 { return x }
        let over = a - 0.8
        let y = 0.8 + over / (1 + over * 5)
        return x < 0 ? -y : y
    }
}

/// Вывод в колонки. Движок останавливается в простое, иначе coreaudiod не даёт Mac уснуть.
final class AudioOut {
    static let shared = AudioOut()

    let mixer = Mixer()
    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode?
    private let control = DispatchQueue(label: "klats.audio", qos: .userInteractive)
    private var idleTimer: DispatchSourceTimer?
    private var isRunning = false
    private var lastPlay = Date.distantPast
    private var preferBuiltIn = false
    private var observer: NSObjectProtocol?
    private(set) var configChanges = 0

    private static let idleSeconds = 12.0

    func setup(preferBuiltIn: Bool) {
        self.preferBuiltIn = preferBuiltIn
        let mixer = self.mixer
        let format = AVAudioFormat(standardFormatWithSampleRate: Double(SR), channels: 2)!
        let node = AVAudioSourceNode(format: format) { isSilence, _, frameCount, data -> OSStatus in
            let list = UnsafeMutableAudioBufferListPointer(data)
            guard list.count >= 2,
                  let left = list[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = list[1].mData?.assumingMemoryBound(to: Float.self) else {
                return noErr
            }
            let audible = mixer.render(frames: Int(frameCount), left: left, right: right)
            isSilence.pointee = ObjCBool(!audible)
            return noErr
        }
        source = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)

        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            self?.control.async {
                guard let self else { return }
                self.configChanges += 1
                self.isRunning = self.engine.isRunning
            }
        }

        let timer = DispatchSource.makeTimerSource(queue: control)
        timer.schedule(deadline: .now() + 4, repeating: 4)
        timer.setEventHandler { [weak self] in
            guard let self, self.isRunning else { return }
            if Date().timeIntervalSince(self.lastPlay) > AudioOut.idleSeconds {
                self.engine.pause()
                self.isRunning = false
            }
        }
        timer.resume()
        idleTimer = timer
    }

    func play(_ sample: Sample, gain: Float, pan: Float = 0, rate: Double = 1) {
        mixer.push(sample, gain: gain, pan: pan, rate: rate)
        control.async { [self] in
            lastPlay = Date()
            guard !engine.isRunning else {
                isRunning = true
                return
            }
            applyOutputDevice()
            engine.prepare()
            do {
                try engine.start()
                isRunning = true
            } catch {
                NSLog("Klats: не удалось запустить звук: \(error)")
            }
        }
    }

    var statusLine: String {
        control.sync {
            let device = AudioDevices.defaultOutput()
            let latency = engine.outputNode.presentationLatency * 1000
            return "флаг: \(isRunning), движок: \(engine.isRunning), смен конфигурации: \(configChanges), устройство: \(device), задержка вывода: \(String(format: "%.1f", latency)) мс"
        }
    }

    func setPreferBuiltIn(_ value: Bool) {
        control.async { [self] in
            preferBuiltIn = value
            engine.stop()
            isRunning = false
        }
    }

    private func applyOutputDevice() {
        guard let unit = engine.outputNode.audioUnit else { return }
        var device = (preferBuiltIn ? AudioDevices.builtInOutput() : nil) ?? AudioDevices.defaultOutput()
        guard device != 0 else { return }
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &device, UInt32(MemoryLayout<AudioDeviceID>.size))
        AudioDevices.requestBufferFrames(256, device: device)
    }
}

enum AudioDevices {
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func address(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func list(_ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var addr = address(selector)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private static func uint32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var addr = address(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    static func defaultOutput() -> AudioDeviceID {
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice)
        var device: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &device)
        return device
    }

    private static func hasOutput(_ device: AudioDeviceID) -> Bool {
        var addr = address(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(device, &addr, 0, nil, &size) == noErr && size > 0
    }

    static func builtInOutput() -> AudioDeviceID? {
        list(kAudioHardwarePropertyDevices).first { device in
            uint32(device, kAudioDevicePropertyTransportType) == kAudioDeviceTransportTypeBuiltIn && hasOutput(device)
        }
    }

    static func requestBufferFrames(_ frames: UInt32, device: AudioDeviceID) {
        var addr = address(kAudioDevicePropertyBufferFrameSize)
        var value = frames
        AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }

    /// Системные службы, которые держат микрофон сами по себе. CoreSpeech (Siri) включается
    /// и выключается без участия человека, и звонком это не считается.
    private static let backgroundListeners = ["corespeech", "siri", "assistant", "speechrecognition", "dictation"]

    /// Смотрит на процессы, а не на устройство: у гарнитуры вход и выход — одно устройство,
    /// и наш собственный звук выглядел бы как созвон.
    static func processesUsingMic() -> [String] {
        list(kAudioHardwarePropertyProcessObjectList).compactMap { process in
            guard uint32(process, kAudioProcessPropertyIsRunningInput) == 1 else { return nil }
            var addr = address(kAudioProcessPropertyBundleID)
            var name: Unmanaged<CFString>?
            var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(process, &addr, 0, nil, &size, &name) == noErr,
                  let id = name?.takeRetainedValue() as String? else { return "?" }
            let lowered = id.lowercased()
            return backgroundListeners.contains { lowered.contains($0) } ? nil : id
        }
    }
}
