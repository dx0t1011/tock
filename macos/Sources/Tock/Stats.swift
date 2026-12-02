import Foundation

struct DayStats: Codable {
    var keys = 0
    var bestCPM = 0
}

struct StatsData: Codable {
    var total = 0
    var bestCPM = 0
    var days: [String: DayStats] = [:]
}

/// Только счётчики: сколько нажатий и как быстро. Какие именно клавиши — не хранится.
final class Stats: ObservableObject {
    static let shared = Stats()

    @Published private(set) var data = StatsData()
    @Published private(set) var cpm = 0

    var onLevelUp: ((Int) -> Void)?
    var onRecord: (() -> Void)?

    private var pending = StatsData()
    private var stamps: [TimeInterval] = []
    private var burstStart: TimeInterval = 0
    private var isDirty = false
    private var hasUnpublished = false
    private var tick: Timer?
    private var saveTimer: Timer?

    private static let window: TimeInterval = 6
    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    private var file: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("Klats", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("stats.json")
    }

    func start() {
        if let raw = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(StatsData.self, from: raw) {
            pending = saved
            data = saved
        }
        let refresh = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.publish() }
        RunLoop.main.add(refresh, forMode: .common)
        tick = refresh
        let autosave = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.save() }
        RunLoop.main.add(autosave, forMode: .common)
        saveTimer = autosave
    }

    func record(isTyping: Bool) {
        let levelBefore = Stats.level(for: pending.total)
        pending.total += 1
        pending.days[Stats.key(for: Date()), default: DayStats()].keys += 1
        isDirty = true
        hasUnpublished = true

        if isTyping {
            let now = Date.timeIntervalSinceReferenceDate
            if let last = stamps.last, now - last > 2.5 {
                stamps.removeAll(keepingCapacity: true)
            }
            if stamps.isEmpty { burstStart = now }
            stamps.append(now)
            stamps.removeAll { now - $0 > Stats.window }
        }

        let levelAfter = Stats.level(for: pending.total)
        if levelAfter > levelBefore { onLevelUp?(levelAfter) }
    }

    private func publish() {
        let now = Date.timeIntervalSinceReferenceDate
        let span = min(Stats.window, now - burstStart)
        let isAlive = (stamps.last.map { now - $0 < 2.5 } ?? false) && span >= 1.5 && stamps.count >= 6
        let current = isAlive ? Int(Double(stamps.count) / span * 60) : 0

        // Рекорд считается только на полном окне, иначе короткая серия нажатий даёт фантастику.
        if span >= Stats.window - 0.5, current > 0 {
            let key = Stats.key(for: Date())
            pending.days[key, default: DayStats()].bestCPM = max(pending.days[key]?.bestCPM ?? 0, current)
            if current > pending.bestCPM {
                let isFirst = pending.bestCPM == 0
                pending.bestCPM = current
                if !isFirst { onRecord?() }
            }
        }

        if cpm != current { cpm = current }
        if hasUnpublished {
            data = pending
            hasUnpublished = false
        }
    }

    func save() {
        guard isDirty, let raw = try? JSONEncoder().encode(pending) else { return }
        try? raw.write(to: file, options: .atomic)
        isDirty = false
    }

    // MARK: Производные значения

    static func key(for date: Date) -> String {
        dayFormat.string(from: date)
    }

    static func xpNeeded(for level: Int) -> Int {
        level <= 1 ? 0 : Int(1000 * pow(Double(level - 1), 2.2))
    }

    static func level(for xp: Int) -> Int {
        var level = 1
        while xp >= xpNeeded(for: level + 1) { level += 1 }
        return level
    }

    var level: Int { Stats.level(for: data.total) }

    var levelProgress: Double {
        let low = Stats.xpNeeded(for: level)
        let high = Stats.xpNeeded(for: level + 1)
        return Double(data.total - low) / Double(high - low)
    }

    var today: DayStats {
        data.days[Stats.key(for: Date())] ?? DayStats()
    }

    /// Дней подряд с заметной печатью. Сегодняшний ещё не потерян, пока он не закончился.
    var streak: Int {
        let calendar = Calendar.current
        var day = Date()
        if (data.days[Stats.key(for: day)]?.keys ?? 0) < 100 {
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }
        var count = 0
        while (data.days[Stats.key(for: day)]?.keys ?? 0) >= 100 {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    func lastWeek() -> [(date: Date, stats: DayStats)] {
        let calendar = Calendar.current
        return (0..<7).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: Date()) else { return nil }
            return (date, data.days[Stats.key(for: date)] ?? DayStats())
        }
    }
}
