import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum SettingsPage: String, CaseIterable, Identifiable {
    case sounds, behavior, mascot, stats

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sounds: return "Звуки"
        case .behavior: return "Поведение"
        case .mascot: return "Маскот"
        case .stats: return "Статистика"
        }
    }

    var icon: String {
        switch self {
        case .sounds: return "waveform"
        case .behavior: return "slider.horizontal.3"
        case .mascot: return "face.smiling"
        case .stats: return "chart.bar.fill"
        }
    }
}

final class SettingsWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let selection = PageSelection()

    var isVisible: Bool { window?.isVisible ?? false }

    func show(page: SettingsPage? = nil) {
        if let page { selection.page = page }
        if window == nil {
            let created = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 880, height: 640),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            created.title = "Tock"
            created.titlebarAppearsTransparent = true
            created.titleVisibility = .hidden
            created.isReleasedWhenClosed = false
            created.minSize = NSSize(width: 720, height: 480)
            created.contentView = NSHostingView(rootView: SettingsRoot(selection: selection))
            created.center()
            created.delegate = self
            window = created
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

final class PageSelection: ObservableObject {
    @Published var page: SettingsPage = .sounds
}

struct SettingsRoot: View {
    @ObservedObject var selection: PageSelection
    @ObservedObject private var services = AppServices.shared

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !services.hasKeyAccess { AccessBanner() }
                    switch selection.page {
                    case .sounds: SoundsPage()
                    case .behavior: BehaviorPage()
                    case .mascot: MascotPage()
                    case .stats: StatsPage()
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 34)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 720, minHeight: 480)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    /// Сам файл значка: системная версия перекрашивается под стиль значков macOS.
    private var appIcon: NSImage {
        Bundle.main.url(forResource: "AppIcon", withExtension: "icns").flatMap(NSImage.init(contentsOf:)) ?? NSApp.applicationIconImage
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(nsImage: appIcon)
                    .resizable()
                    .frame(width: 38, height: 38)
                Text("Tock").font(.title2.weight(.bold))
            }
            .padding(.horizontal, 10)
            .padding(.top, 34)
            .padding(.bottom, 14)

            ForEach(SettingsPage.allCases) { page in
                Button {
                    selection.page = page
                } label: {
                    Label(page.title, systemImage: page.icon)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .contentShape(Rectangle())
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(selection.page == page ? Color.accentColor.opacity(0.18) : .clear)
                        )
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .frame(width: 190)
        .background(.regularMaterial)
    }
}

private struct AccessBanner: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "keyboard.badge.ellipsis")
                .font(.title2)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Нужен доступ к клавиатуре").font(.headline)
                Text("Пока доступа нет, звук играет только при выборе пака. Включи Tock в разделе «Мониторинг ввода». Если тумблер уже включён, а это сообщение не пропало, нажми «Сбросить доступ» и включи его заново. Приложение видит только положение клавиш, текст не читается и никуда не отправляется.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            VStack(spacing: 6) {
                Button("Открыть настройки") {
                    AppServices.shared.openInputMonitoringPane()
                }
                Button("Сбросить доступ") {
                    AppServices.shared.resetKeyAccess()
                }
            }
            .fixedSize()
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.12)))
    }
}

private struct MascotImage: View {
    let pose: MascotPose
    let height: CGFloat

    var body: some View {
        if let image = MascotPainter.image(pose: pose, scale: 3) {
            Image(decorative: image, scale: 3)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(height: height)
        }
    }
}

extension Int {
    /// Разряды по-русски: 12 340.
    var grouped: String {
        formatted(.number.locale(Locale(identifier: "ru_RU")))
    }
}

// MARK: - Звуки

private struct SoundsPage: View {
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var library = SoundLibrary.shared
    @State private var testText = ""
    @State private var importFailed = false

    private let columns = [GridItem(.adaptive(minimum: 148, maximum: 220), spacing: 12)]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Звуки").font(.largeTitle.weight(.bold))
                Spacer()
                Toggle("Звук мыши", isOn: $prefs.clicks)
                    .toggleStyle(.switch)
                    .padding(.trailing, 10)
                Toggle("Звуки", isOn: $prefs.soundOn)
                    .toggleStyle(.switch)
            }

            HStack(spacing: 10) {
                Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                Slider(value: $prefs.volume, in: 0...1)
                Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                Text("\(Int(prefs.volume * 100))%")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 42, alignment: .trailing)
            }

            TextField("Попробуй здесь: просто печатай", text: $testText)
                .textFieldStyle(.roundedBorder)

            if library.info(prefs.packID)?.musical == true {
                SongSection()
            }

            ForEach(PackGroup.allCases, id: \.self) { group in
                let packs = library.packs.filter { $0.group == group }
                if group == .custom || !packs.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(group.rawValue).font(.title3.weight(.semibold))
                            Spacer()
                            if group == .custom {
                                Button("Добавить пак…", action: addPack)
                            }
                        }
                        if group == .custom && packs.isEmpty {
                            Text("Выбери папку с аудиофайлами (wav, mp3, m4a, aif) или zip-пак с mechvibes.com. В папке файлы space, enter, delete, click и up* звучат на своих клавишах, остальные идут на обычные клавиши.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(packs) { pack in
                                PackCard(pack: pack)
                            }
                        }
                    }
                }
            }
        }
        .alert("Здесь нет аудиофайлов", isPresented: $importFailed) {
            Button("Понятно", role: .cancel) {}
        }
    }

    private func addPack() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.zip, .folder]
        panel.prompt = "Добавить"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let id = CustomPacks.importItem(url) else {
            importFailed = true
            return
        }
        library.reloadCustom()
        prefs.packID = id
        library.select(id) { AppServices.shared.director.preview() }
    }
}

private struct SongSection: View {
    @ObservedObject private var prefs = Prefs.shared

    var body: some View {
        HStack(spacing: 14) {
            Toggle("Каждая клавиша играет следующую ноту", isOn: $prefs.songMode)
                .toggleStyle(.switch)
            Spacer()
            Picker("", selection: $prefs.tuneID) {
                ForEach(Tune.all) { tune in
                    Text(tune.name).tag(tune.id)
                }
            }
            .labelsHidden()
            .frame(width: 220)
            .disabled(!prefs.songMode)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.08)))
    }
}

private struct PackCard: View {
    let pack: PackInfo
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var library = SoundLibrary.shared

    private var isSelected: Bool { prefs.packID == pack.id }
    private var isPinned: Bool { prefs.pinned.contains(pack.id) }
    private var tint: Color { Color(.sRGB, red: pack.tint.r, green: pack.tint.g, blue: pack.tint.b) }

    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    Keycap(symbol: pack.symbol, tint: tint)
                    Spacer()
                    Button {
                        prefs.togglePin(pack.id)
                    } label: {
                        Image(systemName: isPinned ? "pin.fill" : "pin")
                            .foregroundStyle(isPinned ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(isPinned ? "Убрать из меню" : "Показывать в меню (до шести)")
                }
                Text(pack.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(pack.note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3, reservesSpace: true)
                    .multilineTextAlignment(.leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.055)))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 2 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .contextMenu {
            if pack.id.hasPrefix("custom:") {
                Button("Убрать пак в Корзину") {
                    if isSelected {
                        prefs.packID = PackCatalog.defaultID
                        library.select(PackCatalog.defaultID)
                    }
                    CustomPacks.remove(pack.id)
                    library.reloadCustom()
                }
            }
        }
    }

    private func choose() {
        prefs.packID = pack.id
        library.select(pack.id) { AppServices.shared.director.preview() }
    }
}

private struct Keycap: View {
    let symbol: String
    let tint: Color

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9)
                .fill(tint)
                .frame(width: 42, height: 42)
            RoundedRectangle(cornerRadius: 7)
                .fill(LinearGradient(colors: [.white.opacity(0.32), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom))
                .frame(width: 32, height: 30)
                .offset(y: -3)
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .offset(y: -3)
        }
    }
}

// MARK: - Поведение

private struct BehaviorPage: View {
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var services = AppServices.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Поведение").font(.largeTitle.weight(.bold))

            Group {
                section("Клавиши") {
                    row("Стерео по положению клавиши", "Левые клавиши слева, правые справа", $prefs.stereo)
                    Divider()
                    row("Звук отпускания", "Тихий отклик, когда клавиша возвращается вверх", $prefs.release)
                    Divider()
                    row("Shift, Cmd и другие модификаторы", "Звучат тише обычных клавиш", $prefs.modifiers)
                }
                section("Мышь и трекпад") {
                    row("Звук мыши", "Щелчок на нажатие кнопок мыши и трекпада", $prefs.clicks)
                }
                section("Вывод") {
                    row("Тихо во время созвонов", "Молчит, пока любое приложение использует микрофон", $prefs.quietInCalls)
                    Divider()
                    row("Всегда через динамики Mac", "Убирает задержку Bluetooth-наушников", $prefs.builtInSpeakers)
                }
                section("Система") {
                    row("Запускать при входе", "Tock стартует вместе с Mac", $prefs.launchAtLogin)
                    Divider()
                    row("Значок в Dock и Cmd+Tab", "Если выключить, Tock останется только в строке меню", $prefs.showInDock)
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Доступ к клавиатуре")
                            Text(services.hasKeyAccess ? "Есть, клавиши слышно" : "Нет, клавиши молчат")
                                .font(.caption)
                                .foregroundStyle(services.hasKeyAccess ? Color.green : Color.orange)
                        }
                        Spacer()
                        Button("Мониторинг ввода…") { services.openInputMonitoringPane() }
                    }
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).foregroundStyle(.secondary)
            VStack(spacing: 10) { content() }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.055)))
        }
    }

    private func row(_ title: String, _ note: String, _ value: Binding<Bool>) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: value)
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }
}

// MARK: - Маскот

private struct MascotPage: View {
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var stats = Stats.shared

    private var chosen: Accessory { Accessory(rawValue: prefs.accessory) ?? .none }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Маскот").font(.largeTitle.weight(.bold))

            HStack(alignment: .top, spacing: 24) {
                MascotImage(pose: MascotPose(mood: .happy, accessory: chosen), height: 190)
                    .frame(width: 170)
                VStack(alignment: .leading, spacing: 14) {
                    Toggle("Показывать на экране", isOn: $prefs.mascotOn)
                        .toggleStyle(.switch)
                    Toggle("Скорость печати под маскотом", isOn: $prefs.showSpeed)
                        .toggleStyle(.switch)
                    Picker("Размер", selection: $prefs.mascotScale) {
                        Text("Маленькая").tag(0.72)
                        Text("Средняя").tag(1.0)
                        Text("Большая").tag(1.35)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 320)
                    Text("Перетаскивай её мышкой, клик подмигивает, правая кнопка открывает меню. На левые клавиши она стучит левой рукой, на правые правой. От быстрой печати заводится, от Caps Lock кричит, а без дела засыпает.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Text("Гардероб").font(.title3.weight(.semibold))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 12)], spacing: 12) {
                ForEach(Accessory.allCases) { item in
                    AccessoryCard(item: item, isUnlocked: stats.level >= item.unlockLevel, isChosen: chosen == item) {
                        prefs.accessory = item.rawValue
                    }
                }
            }
        }
    }
}

private struct AccessoryCard: View {
    let item: Accessory
    let isUnlocked: Bool
    let isChosen: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 6) {
                MascotImage(pose: MascotPose(mood: .calm, accessory: item), height: 84)
                    .saturation(isUnlocked ? 1 : 0)
                    .opacity(isUnlocked ? 1 : 0.55)
                Text(item.title).font(.callout.weight(.medium))
                Text(isUnlocked ? " " : "С \(item.unlockLevel) уровня")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.055)))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isChosen ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isChosen ? 2 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(!isUnlocked)
    }
}

// MARK: - Статистика

private struct StatsPage: View {
    @ObservedObject private var stats = Stats.shared

    private let weekday: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "EE"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Статистика").font(.largeTitle.weight(.bold))

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Уровень \(stats.level)").font(.title3.weight(.semibold))
                    Spacer()
                    Text("\(stats.data.total.grouped) из \(Stats.xpNeeded(for: stats.level + 1).grouped) нажатий")
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: stats.levelProgress)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.055)))

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                tile("Сегодня", stats.today.keys.grouped, "нажатий")
                tile("Сейчас", "\(stats.cpm)", "знаков в минуту")
                tile("Рекорд", "\(stats.data.bestCPM)", "знаков в минуту")
                tile("Дней подряд", "\(stats.streak)", "от 100 нажатий в день")
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("Последние 7 дней").font(.headline)
                let week = stats.lastWeek()
                let top = max(1, week.map(\.stats.keys).max() ?? 1)
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(week, id: \.date) { day in
                        VStack(spacing: 6) {
                            Text(day.stats.keys > 0 ? day.stats.keys.formatted(.number.notation(.compactName).locale(Locale(identifier: "ru_RU"))) : "")
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            RoundedRectangle(cornerRadius: 5)
                                .fill(Color.accentColor.opacity(day.stats.keys > 0 ? 0.85 : 0.15))
                                .frame(height: max(5, 130 * CGFloat(day.stats.keys) / CGFloat(top)))
                            Text(weekday.string(from: day.date))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .help(day.stats.bestCPM > 0 ? "Лучшая скорость: \(day.stats.bestCPM) зн/мин" : "Скорость не замерялась")
                    }
                }
                .frame(height: 170, alignment: .bottom)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.055)))

            Text("Хранятся только счётчики нажатий и скорость, на этом Mac. Что именно ты печатаешь, не записывается.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func tile(_ title: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            Text(value).font(.title.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(unit).font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.055)))
    }
}
