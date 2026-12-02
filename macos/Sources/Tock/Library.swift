import Foundation

/// Каталог паков и текущий банк звуков.
final class SoundLibrary: ObservableObject {
    static let shared = SoundLibrary()

    @Published private(set) var packs: [PackInfo] = CustomPacks.bundled() + PackCatalog.builtIn

    private let lock = NSLock()
    private var bank: Bank?
    private var retired: [Bank] = []
    private let builder = DispatchQueue(label: "klats.packs", qos: .userInitiated)

    let fanfareSample = Sample(fanfare())

    init() {
        healSelection()
    }

    func currentBank() -> Bank? {
        lock.lock()
        defer { lock.unlock() }
        return bank
    }

    func info(_ id: String) -> PackInfo? {
        packs.first { $0.id == id }
    }

    func select(_ id: String, completion: (() -> Void)? = nil) {
        guard let pack = info(id) ?? info(PackCatalog.defaultID) ?? packs.first else { return }
        builder.async { [self] in
            let next = Bank(pack.make())
            lock.lock()
            // Старый банк живёт ещё немного: его могут доигрывать голоса микшера.
            let old = bank
            if let old { retired.append(old) }
            bank = next
            lock.unlock()
            if old != nil {
                builder.asyncAfter(deadline: .now() + 6) { [self] in
                    lock.lock()
                    retired.removeFirst()
                    lock.unlock()
                }
            }
            if let completion { DispatchQueue.main.async(execute: completion) }
        }
    }

    func reloadCustom() {
        packs = CustomPacks.bundled() + PackCatalog.builtIn + CustomPacks.scan()
        healSelection()
    }

    /// Пак могли удалить или переименовать: тогда возвращаемся к первой клавиатуре.
    func healSelection() {
        let id = Prefs.shared.packID
        if info(id) == nil, let fallback = packs.first(where: { $0.group == .recorded })?.id ?? packs.first?.id {
            Prefs.shared.packID = fallback
            select(fallback)
        }
    }
}
