import AVFoundation
import Foundation

/// Паки из файлов: встроенные записи и то, что добавил пользователь.
/// Папки читаются как есть, файлы внутри не меняются.
enum CustomPacks {
    static var root: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("Tock/Packs", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Корни паков: публичные и локальные. Локальные записи (маскот, паки с
    /// лицензией «только для личного использования») в репозиторий не попадают
    /// и лежат только на этой машине.
    ///
    /// В собранном приложении берём Resources бандла, при запуске из .build —
    /// папку проекта. Один корень, без дублей.
    private static func root(folder name: String) -> URL? {
        if let bundle = Bundle.main.resourceURL?.appendingPathComponent(name), hasPacks(bundle) {
            return bundle
        }
        let local = URL(fileURLWithPath: "Resources").appendingPathComponent(name)
        return hasPacks(local) ? local : nil
    }

    /// Общий каталог записей: packs/ в репозитории, он же уходит в бандл.
    private static var packedRoot: URL? {
        if let bundle = Bundle.main.resourceURL?.appendingPathComponent("Packs"), hasPacks(bundle) {
            return bundle
        }
        for candidate in ["../../packs", "../packs", "packs"] {
            let url = URL(fileURLWithPath: candidate)
            if hasPacks(url) { return url }
        }
        return nil
    }

    private static var bundledRoots: [URL] {
        [packedRoot].compactMap { $0 }
    }

    private static var localRoots: [URL] {
        [root(folder: "Packs-Local")].compactMap { $0 }
    }

    private static func hasPacks(_ folder: URL) -> Bool {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return items.contains { isFolder($0) }
    }

    private static let extensions: Set<String> = ["wav", "aif", "aiff", "caf", "mp3", "m4a", "flac"]

    private static func audioFiles(in folder: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return items
            .filter { extensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func mechvibesConfig(in folder: URL) -> [String: Any]? {
        guard let raw = try? Data(contentsOf: folder.appendingPathComponent("config.json")) else { return nil }
        return (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any]
    }

    static func slug(_ text: String) -> String {
        let allowed = text.lowercased().map { ch -> Character in
            if ch.isLetter || ch.isNumber { return ch }
            return "-"
        }
        return String(allowed).split(separator: "-").joined(separator: "")
    }

    /// Встроенные записи: каталог packs/ с манифестами плюс локальные папки.
    /// Варианты одной клавиатуры сливаются в одну семью.
    static func bundled() -> [PackInfo] {
        var families: [String: [PackInfo]] = [:]

        // 1. Общий каталог: один пак = один вариант записи.
        if let root = packedRoot {
            let items = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
            for item in items where isFolder(item) {
                guard let pack = manifestPack(in: item) else { continue }
                let name = pack.family.isEmpty ? pack.name : pack.family
                families[name, default: []].append(pack)
            }
        }

        // 2. Локальные паки: папка клавиатуры, внутри — папки-варианты.
        for root in localRoots {
            let items = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
            for family in items where isFolder(family) {
                let name = family.lastPathComponent
                let familyID = slug(name)
                let variants = ((try? FileManager.default.contentsOfDirectory(at: family, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
                    .filter { isFolder($0) && !audioFiles(in: $0).isEmpty }
                    .sorted { $0.lastPathComponent < $1.lastPathComponent }

                if variants.isEmpty {
                    guard !audioFiles(in: family).isEmpty else { continue }
                    families[name, default: []].append(PackInfo(
                        id: familyID,
                        name: name,
                        note: credit(folder: family, count: audioFiles(in: family).count),
                        group: .recorded,
                        symbol: "keyboard.fill",
                        tint: (0.45, 0.42, 0.58),
                        make: { load(family) },
                        family: name
                    ))
                } else {
                    for variant in variants {
                        let variantName = variant.lastPathComponent
                        families[name, default: []].append(PackInfo(
                            id: familyID + "." + slug(variantName),
                            name: variantName,
                            note: credit(folder: variant, count: audioFiles(in: variant).count),
                            group: .recorded,
                            symbol: "keyboard.fill",
                            tint: (0.45, 0.42, 0.58),
                            make: { load(variant) },
                            family: name,
                            variant: variantName
                        ))
                    }
                }
            }
        }

        func familyRank(_ name: String) -> (Int, String) {
            (preferredFamilies.firstIndex(of: name) ?? preferredFamilies.count, name)
        }
        func variantRank(_ name: String?) -> (Int, String) {
            let title = name ?? ""
            return (preferredVariants.firstIndex(of: title) ?? preferredVariants.count, title)
        }

        var packs: [PackInfo] = []
        for name in families.keys.sorted(by: { familyRank($0) < familyRank($1) }) {
            let variants = (families[name] ?? []).sorted { variantRank($0.variant) < variantRank($1.variant) }
            if variants.count == 1, let only = variants.first, only.variant == nil {
                packs.append(only)
            } else {
                packs.append(contentsOf: variants)
            }
        }
        return packs
    }

    /// Пак из общего каталога: manifest.json с категориями клавиш.
    private static func manifestPack(in folder: URL) -> PackInfo? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let keys = json["keys"] as? [String: [String]],
              !(keys["down.regular"] ?? []).isEmpty else { return nil }

        let id = json["id"] as? String ?? folder.lastPathComponent
        let name = json["name"] as? String ?? id
        let family = json["family"] as? String ?? name
        let variant = json["variant"] as? String
        var parts: [String] = []
        if let author = json["author"] as? String, !author.isEmpty, author != "unknown" {
            parts.append("Автор: \(author)")
        }
        if let license = json["license"] as? String, !license.isEmpty {
            parts.append(license)
        }

        return PackInfo(
            id: id,
            name: name,
            note: parts.isEmpty ? "Живая запись" : parts.joined(separator: " · "),
            group: .recorded,
            symbol: "keyboard.fill",
            tint: (0.45, 0.42, 0.58),
            make: { loadManifest(folder, keys: keys) },
            family: family,
            variant: variant
        )
    }

    private static func loadManifest(_ folder: URL, keys: [String: [String]]) -> RawBank {
        func sample(_ category: String) -> [[Float]] {
            (keys["down." + category] ?? keys["down.regular"] ?? []).compactMap { name in
                decode(folder.appendingPathComponent(name), maxSeconds: 3).map(prepared)
            }
        }
        let regular = sample("regular")
        let space = sample("space")
        let enter = sample("enter")
        let backspace = sample("backspace")
        let release = (keys["up.regular"] ?? []).compactMap { name in
            decode(folder.appendingPathComponent(name), maxSeconds: 3).map(prepared)
        }
        var rng = RNG(seed: 600)
        let fallback = regular.first ?? [0, 0]
        return RawBank(
            keys: regular.isEmpty ? [fallback] : regular,
            release: release,
            space: space.first ?? fallback,
            enter: enter.first ?? fallback,
            delete: backspace.first ?? fallback,
            click: softTick(&rng),
            pitchSpread: 0.025
        )
    }

    /// Первыми идут клавиатура пользователя и привычные варианты её записи.
    private static let preferredFamilies = ["Rainy 75"]
    private static let preferredVariants = ["Creamy", "Clacky", "Thocky", "Recorded"]

    private static func isFolder(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
    }

    /// Подпись: автор и лицензия записи.
    private static func credit(folder: URL, count: Int) -> String {
        // Паки с лицензией «только для личного использования» живут локально.
        if let text = licenseText(in: folder), text.lowercased().contains("personal use") {
            return "Только для личного использования"
        }
        var parts: [String] = []
        if let config = mechvibesConfig(in: folder),
           let author = config["author"] as? String,
           !author.isEmpty {
            parts.append("Автор: \(author)")
        }
        if let line = licenseLine(in: folder) {
            parts.append(line)
        }
        if parts.isEmpty {
            parts.append("Живая запись, файлов: \(count)")
        }
        return parts.joined(separator: " · ")
    }

    private static func licenseText(in folder: URL) -> String? {
        for name in ["LICENSE.txt", "LICENSE-MIT.txt", "CREDITS.txt"] {
            if let text = try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) {
                return text
            }
        }
        return nil
    }

    /// Строка про лицензию из LICENSE.txt или CREDITS.txt рядом с записью.
    private static func licenseLine(in folder: URL) -> String? {
        for name in ["LICENSE.txt", "LICENSE-MIT.txt", "CREDITS.txt"] {
            guard let text = try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) else { continue }
            for raw in text.split(separator: "\n") {
                let line = raw.trimmingCharacters(in: .whitespaces)
                let lower = line.lowercased()
                if lower.contains("лиценз") || lower.contains("license") || lower.contains("cc0") || lower.contains("cc by") {
                    var compact = line.replacingOccurrences(of: "Лицензия:", with: "")
                        .replacingOccurrences(of: "License:", with: "")
                        .trimmingCharacters(in: .whitespaces)
                    if let bracket = compact.firstIndex(of: "(") {
                        compact = String(compact[..<bracket]).trimmingCharacters(in: .whitespaces)
                    }
                    compact = compact
                        .replacingOccurrences(of: "Creative Commons 0", with: "CC0")
                        .replacingOccurrences(of: "Creative Commons Attribution 4.0 International", with: "CC BY 4.0")
                    return String(compact.prefix(34))
                }
            }
        }
        return nil
    }

    static func scan() -> [PackInfo] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return folders
            .filter { !audioFiles(in: $0).isEmpty }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { folder in
                let config = mechvibesConfig(in: folder)
                return PackInfo(
                    id: "custom:" + folder.lastPathComponent,
                    name: folder.lastPathComponent,
                    note: config.map { credit($0, folder: folder) } ?? "Своя папка, файлов: \(audioFiles(in: folder).count)",
                    group: config == nil ? .custom : .recorded,
                    symbol: config == nil ? "folder.fill" : "waveform.circle.fill",
                    tint: (0.35, 0.6, 0.55),
                    make: { load(folder) }
                )
            }
    }

    private static func credit(_ config: [String: Any], folder: URL) -> String {
        let author = config["author"] as? String ?? "неизвестен"
        let license = (try? String(contentsOf: folder.appendingPathComponent("LICENSE.txt"), encoding: .utf8)) ?? ""
        let isPersonal = license.lowercased().contains("personal use")
        return "Автор: \(author)" + (isPersonal ? ". Только для личного использования" : "")
    }

    /// Копирует папку или zip к себе. Возвращает id нового пака, если в нём нашёлся звук.
    static func importItem(_ source: URL) -> String? {
        guard source.pathExtension.lowercased() == "zip" else {
            return importFolder(source, title: source.lastPathComponent)
        }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }

        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", source.path, temp.path]
        guard (try? unzip.run()) != nil else { return nil }
        unzip.waitUntilExit()
        guard unzip.terminationStatus == 0 else { return nil }

        let title = (mechvibesConfig(in: temp)?["name"] as? String) ?? source.deletingPathExtension().lastPathComponent
        return importFolder(temp, title: title)
    }

    private static func importFolder(_ source: URL, title: String) -> String? {
        guard !audioFiles(in: source).isEmpty else { return nil }
        let clean = String(title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").prefix(40))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var target = root.appendingPathComponent(clean, isDirectory: true)
        var suffix = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = root.appendingPathComponent("\(clean) \(suffix)", isDirectory: true)
            suffix += 1
        }
        do {
            try FileManager.default.copyItem(at: source, to: target)
            return "custom:" + target.lastPathComponent
        } catch {
            NSLog("Tock: пак не скопирован: \(error)")
            return nil
        }
    }

    static func remove(_ id: String) {
        let name = id.replacingOccurrences(of: "custom:", with: "")
        try? FileManager.default.trashItem(at: root.appendingPathComponent(name, isDirectory: true), resultingItemURL: nil)
    }

    private static func load(_ folder: URL) -> RawBank {
        if let config = mechvibesConfig(in: folder), let bank = loadMechvibes(config, folder: folder) {
            return bank
        }

        var keys: [[Float]] = []
        var release: [[Float]] = []
        var named: [String: [Float]] = [:]

        for url in audioFiles(in: folder) {
            guard let samples = readClip(url) else { continue }
            let name = url.deletingPathExtension().lastPathComponent.lowercased()
            if name.hasPrefix("space") {
                named["space"] = samples
            } else if name.hasPrefix("enter") || name.hasPrefix("return") {
                named["enter"] = samples
            } else if name.hasPrefix("delete") || name.hasPrefix("backspace") {
                named["delete"] = samples
            } else if name.hasPrefix("click") || name.hasPrefix("mouse") {
                named["click"] = samples
            } else if name.hasPrefix("up") || name.hasPrefix("release") {
                release.append(samples)
            } else {
                keys.append(samples)
            }
        }

        if keys.isEmpty { keys = Array(named.values) }
        let fallback = keys.first ?? [0, 0]
        var rng = RNG(seed: 400)
        return RawBank(
            keys: keys.isEmpty ? [fallback] : keys,
            release: release,
            space: named["space"] ?? fallback,
            enter: named["enter"] ?? fallback,
            delete: named["delete"] ?? fallback,
            click: named["click"] ?? softTick(&rng),
            pitchSpread: 0.025
        )
    }

    /// Формат Mechvibes: один файл и разметка в миллисекундах. Версия 2 размечает по имени клавиши
    /// и задаёт [начало, конец], первая — по скан-коду и задаёт [начало, длительность].
    private static func loadMechvibes(_ config: [String: Any], folder: URL) -> RawBank? {
        guard let definitions = config["definitions"] as? [String: [String: Any]] else {
            return loadV1(config, folder: folder)
        }

        // Пак V2: либо один файл с таймингами, либо отдельный файл на клавишу.
        var fileCache: [String: [Float]] = [:]
        func sample(_ file: String) -> [Float]? {
            let key = (file as NSString).lastPathComponent
            if let cached = fileCache[key] { return cached }
            guard let audio = decode(folder.appendingPathComponent(key), maxSeconds: 60) else { return nil }
            let ready = prepared(audio)
            fileCache[key] = ready
            return ready
        }

        let sharedName = (config["audio_file"] ?? config["sound"]) as? String
        let sharedAudio = sharedName.flatMap { name -> [Float]? in
            decode(folder.appendingPathComponent((name as NSString).lastPathComponent), maxSeconds: 300)
        }

        func cut(_ range: [Double]) -> [Float]? {
            guard let audio = sharedAudio else { return nil }
            let start = max(0, Int(range[0] * Double(SR) / 1000))
            let end = min(audio.count, Int(range[1] * Double(SR) / 1000))
            guard start < end else { return nil }
            let ready = prepared(Array(audio[start..<end]))
            return ready.count > 2 ? ready : nil
        }

        // Ключ дедупликации: один и тот же отрезок записи не должен звучать дважды.
        func identify(_ definition: [String: Any]) -> String? {
            if let file = definition["audio_file"] as? String { return "f:" + file }
            if let timing = definition["timing"] as? [[Double]], let first = timing.first, first.count == 2 {
                return "t:\(first[0])-\(first[1])"
            }
            return nil
        }

        func take(_ definition: [String: Any]) -> [Float]? {
            if let file = definition["audio_file"] as? String { return sample(file) }
            guard let timing = definition["timing"] as? [[Double]], let first = timing.first else { return nil }
            return cut(first)
        }

        var values: [String: [Float]] = [:]
        var seen: Set<String> = []
        var keys: [[Float]] = []
        var space: [Float]?
        var enter: [Float]?
        var delete: [Float]?
        var release: [[Float]] = []

        let order = definitions.keys.sorted()
        for code in order {
            guard let definition = definitions[code], let value = take(definition) else { continue }
            values[code] = value
            if code == "Space" || code == "57" { space = value }
            if code == "Enter" || code == "28" { enter = value }
            if code == "Backspace" || code == "14" { delete = value }
            if let identity = identify(definition), !seen.contains(identity) {
                seen.insert(identity)
                keys.append(value)
            }
            if let timing = definition["timing"] as? [[Double]], timing.count > 1, sharedAudio != nil,
               timing[1].count == 2, timing[1] != timing[0], let value = cut(timing[1]) {
                release.append(value)
            }
        }

        guard let first = values.values.first else { return nil }
        var rng = RNG(seed: 400)
        return RawBank(
            keys: keys.isEmpty ? [first] : keys,
            release: release,
            space: space ?? first,
            enter: enter ?? first,
            delete: delete ?? first,
            click: softTick(&rng),
            pitchSpread: 0.025
        )
    }

    /// V1: `defines` — диапазоны внутри одного файла.
    private static func loadV1(_ config: [String: Any], folder: URL) -> RawBank? {
        guard let name = (config["audio_file"] ?? config["sound"]) as? String,
              let audio = decode(folder.appendingPathComponent((name as NSString).lastPathComponent), maxSeconds: 300) else {
            return nil
        }
        var down: [String: [Double]] = [:]
        if let defines = config["defines"] as? [String: Any] {
            for (code, value) in defines {
                if let range = value as? [Double], range.count == 2 {
                    down[code] = [range[0], range[0] + range[1]]
                }
            }
        }
        func cut(_ range: [Double]) -> [Float] {
            let start = max(0, Int(range[0] * Double(SR) / 1000))
            let end = min(audio.count, Int(range[1] * Double(SR) / 1000))
            guard start < end else { return [0, 0] }
            return prepared(Array(audio[start..<end]))
        }
        guard let first = down.first?.value else { return nil }
        let distinct = Set(down.values.filter { $0 != down["Space"] }).sorted { $0[0] < $1[0] }
        let keys = distinct.map(cut)
        var rng = RNG(seed: 400)
        return RawBank(
            keys: keys.isEmpty ? [cut(first)] : keys,
            space: down["Space"].map(cut) ?? keys[0],
            enter: (down["Enter"] ?? down["28"]).map(cut) ?? keys[0],
            delete: (down["Backspace"] ?? down["14"]).map(cut) ?? keys[0],
            click: softTick(&rng),
            pitchSpread: 0.025
        )
    }

    /// Читает файл и сводит его в моно 48 кГц.
    static func decode(_ url: URL, maxSeconds: Double) -> [Float]? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let input = file.processingFormat
        let frames = AVAudioFrameCount(min(file.length, Int64(input.sampleRate * maxSeconds)))
        guard frames > 0,
              let source = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: frames),
              (try? file.read(into: source, frameCount: frames)) != nil,
              let output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(SR), channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: input, to: output) else { return nil }
        converter.downmix = true

        let capacity = AVAudioFrameCount(Double(frames) * Double(SR) / input.sampleRate) + 1024
        guard let result = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return nil }

        var supplied = false
        var error: NSError?
        converter.convert(to: result, error: &error) { _, status in
            if supplied {
                status.pointee = .endOfStream
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return source
        }
        guard error == nil, let channel = result.floatChannelData?[0] else { return nil }
        return Array(UnsafeBufferPointer(start: channel, count: Int(result.frameLength)))
    }

    /// Короткий файл-клавиша на общей громкости.
    private static func readClip(_ url: URL) -> [Float]? {
        guard let samples = decode(url, maxSeconds: 2), !samples.isEmpty else { return nil }
        return prepared(samples)
    }

    /// В живых записях много гула от стола ниже 120 Гц. Динамики ноутбука его не воспроизводят,
    /// а громкость выравнивалась бы по нему, поэтому убираем перед выравниванием.
    private static func prepared(_ samples: [Float]) -> [Float] {
        var tone = Tone(samples: samples)
        tone.highpass(120)
        tone.highpass(120)

        // Тишину в начале срезаем уже после фильтра: иначе звук опаздывает за нажатием.
        let peak = tone.s.map(abs).max() ?? 0
        if let onset = tone.s.firstIndex(where: { abs($0) > peak * 0.1 }) {
            tone.s.removeFirst(max(0, onset - 48))
        }
        return tone.finished()
    }
}
