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

    var subtitle: String {
        switch self {
        case .sounds: return "Клавиатуры, громкость и пробная печать"
        case .behavior: return "Что звучит, как и куда выводится"
        case .mascot: return "Компаньон на рабочем столе"
        case .stats: return "Только счётчики, без текста"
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
                contentRect: NSRect(x: 0, y: 0, width: 900, height: 720),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            created.title = "Tock"
            created.titlebarAppearsTransparent = true
            created.titleVisibility = .hidden
            created.isReleasedWhenClosed = false
            created.minSize = NSSize(width: 780, height: 600)
            created.backgroundColor = Theme.windowBackground
            created.appearance = NSAppearance(named: .darkAqua)
            created.contentView = NSHostingView(rootView: SettingsRoot(selection: selection))
            created.center()
            created.delegate = self
            window = created
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        // macOS 14 не отдаёт фокус фоновому приложению: окно поднимаем принудительно.
        window?.orderFrontRegardless()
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
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if !services.hasKeyAccess { AccessBanner() }
                    page
                }
                .padding(.horizontal, 30)
                .padding(.top, 30)
                .padding(.bottom, 30)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.black)
        }
        .frame(minWidth: 780, minHeight: 600)
        .background(Theme.black)
        .accentColor(Theme.burgundy)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var page: some View {
        switch selection.page {
        case .sounds: SoundsPage()
        case .behavior: BehaviorPage()
        case .mascot: MascotPage()
        case .stats: StatsPage()
        }
    }

    private var appIcon: NSImage? {
        Bundle.main.url(forResource: "AppIcon", withExtension: "icns").flatMap(NSImage.init(contentsOf:))
    }

    /// Узкая колонка с круглыми кнопками — как в UI Experiment #014.
    private var sidebar: some View {
        VStack(spacing: 10) {
            Button {
                selection.page = .sounds
            } label: {
                Group {
                    if let appIcon {
                        Image(nsImage: appIcon).resizable().interpolation(.high)
                    } else {
                        Image(systemName: "square.grid.2x2.fill").resizable().scaledToFit().padding(9)
                    }
                }
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.bottom, 14)

            ForEach(SettingsPage.allCases) { page in
                Button {
                    withAnimation(.easeOut(duration: 0.16)) { selection.page = page }
                } label: {
                    SidebarIcon(systemName: page.icon, isActive: selection.page == page, title: page.title)
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 0)

            Text("1.0")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.tertiary)
                .padding(.bottom, 6)
        }
        .padding(.top, 30)
        .padding(.bottom, 18)
        .frame(width: 76)
        .frame(maxHeight: .infinity)
        .background {
            Rectangle()
                .fill(Theme.graphite)
                .overlay(alignment: .trailing) {
                    Rectangle().fill(Theme.hairline).frame(width: 1)
                }
        }
    }
}

private struct AccessBanner: View {
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "keyboard.badge.ellipsis")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.burgundyGlow)
            VStack(alignment: .leading, spacing: 4) {
                Text("Нужен доступ к клавиатуре")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text("Пока доступа нет, звук играет только при выборе клавиатуры. Включи Tock в «Мониторинге ввода». Если тумблер уже включён, а сообщение не пропало — нажми «Сбросить доступ» и включи заново. Видно только положение клавиш, текст не читается.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 8) {
                Button("Открыть настройки") { AppServices.shared.openInputMonitoringPane() }
                    .buttonStyle(AccentButtonStyle())
                Button("Сбросить доступ") { AppServices.shared.resetKeyAccess() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.secondary)
            }
            .fixedSize()
        }
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                .fill(Theme.burgundy.opacity(0.22))
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                .strokeBorder(Theme.burgundyGlow.opacity(0.45), lineWidth: 1)
        }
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

    private let columns = [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 14)]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PageHeader(title: "Звуки", subtitle: SettingsPage.sounds.subtitle)

            GlassCard {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 14) {
                        Image(systemName: "speaker.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.tertiary)
                        Slider(value: $prefs.volume, in: 0...1)
                            .tint(Theme.burgundyGlow)
                        Image(systemName: "speaker.wave.3.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.secondary)
                        Text("\(Int(prefs.volume * 100))%")
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(Theme.secondary)
                            .frame(width: 40, alignment: .trailing)
                    }

                    Divider().overlay(Theme.hairline)

                    HStack(spacing: 20) {
                        switchRow("Звуки", "Общий выключатель", $prefs.soundOn)
                        switchRow("Звук мыши", "Щелчок на кнопки мыши и трекпада", $prefs.clicks)
                    }
                }
            }

            TextField("Попробуй здесь: просто печатай", text: $testText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 20)
                .padding(.vertical, 13)
                .background {
                    Capsule().fill(Theme.surface)
                }
                .overlay {
                    Capsule().strokeBorder(Theme.hairline, lineWidth: 1)
                }

            if library.info(prefs.packID)?.musical == true {
                SongSection()
            }

            let keyboards = library.packs.filter { $0.group == .recorded }
            if !keyboards.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(text: "Клавиатуры")
                    VStack(spacing: 10) {
                        ForEach(families(keyboards), id: \.name) { family in
                            FamilyRow(family: family)
                        }
                    }
                }
            } else {
                Text("Записи не установлены: положи паки в Resources/Packs или добавь свой пак ниже.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.tertiary)
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionLabel(text: "Свои паки")
                    Spacer()
                    Button("Добавить пак…", action: addPack)
                        .buttonStyle(PillButtonStyle())
                }
                let custom = library.packs.filter { $0.group == .custom }
                if custom.isEmpty {
                    Text("Выбери папку с аудиофайлами (wav, mp3, m4a, aif) или zip-пак. В папке файлы space, enter, delete, click и up* звучат на своих клавишах, остальные идут на обычные.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(custom) { pack in
                            PackCard(pack: pack)
                        }
                    }
                }
            }
        }
        .alert("Здесь нет аудиофайлов", isPresented: $importFailed) {
            Button("Понятно", role: .cancel) {}
        }
    }

    private func switchRow(_ title: String, _ note: String, _ value: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text)
                Text(note).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
            }
            Spacer(minLength: 6)
            Toggle("", isOn: value)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Theme.burgundy)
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

/// Клавиатура и её варианты записи: один пункт списка, внутри — подвыбор.
private struct Family: Identifiable {
    let name: String
    let variants: [PackInfo]
    var id: String { name }
}

private func families(_ packs: [PackInfo]) -> [Family] {
    var order: [String] = []
    var grouped: [String: [PackInfo]] = [:]
    for pack in packs {
        let name = pack.family.isEmpty ? pack.name : pack.family
        if grouped[name] == nil { order.append(name) }
        grouped[name, default: []].append(pack)
    }
    return order.map { Family(name: $0, variants: grouped[$0] ?? []) }
}

private struct FamilyRow: View {
    let family: Family
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var library = SoundLibrary.shared

    private var current: PackInfo? {
        family.variants.first { $0.id == prefs.packID }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            Image(systemName: "keyboard")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(current == nil ? Theme.tertiary : Theme.text)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 3) {
                Text(family.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(current?.note ?? family.variants.first?.note ?? "")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(minWidth: 180, alignment: .leading)

            Spacer(minLength: 8)

            if family.variants.count > 1 {
                HStack(spacing: 6) {
                    ForEach(family.variants) { variant in
                        VariantChip(
                            title: variant.variant ?? variant.name,
                            isActive: current?.id == variant.id
                        ) {
                            prefs.packID = variant.id
                            library.select(variant.id) { AppServices.shared.director.preview() }
                        }
                    }
                }
            }

            Button {
                if let id = (current ?? family.variants.first)?.id {
                    prefs.togglePin(id)
                }
            } label: {
                Image(systemName: isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 11))
                    .foregroundStyle(isPinned ? Theme.burgundyGlow : Theme.tertiary)
            }
            .buttonStyle(.plain)
            .help(isPinned ? "Убрать из меню" : "Показывать в меню")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Theme.cornerSmall, style: .continuous)
                .fill(current != nil ? Theme.burgundy.opacity(0.20) : Theme.surface)
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cornerSmall, style: .continuous)
                .strokeBorder(current != nil ? Theme.burgundyGlow.opacity(0.6) : Theme.hairline, lineWidth: 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: Theme.cornerSmall, style: .continuous))
        .onTapGesture {
            guard let first = family.variants.first else { return }
            prefs.packID = first.id
            library.select(first.id) { AppServices.shared.director.preview() }
        }
    }

    private var isPinned: Bool {
        guard let id = (current ?? family.variants.first)?.id else { return false }
        return prefs.pinned.contains(id)
    }
}

private struct VariantChip: View {
    let title: String
    let isActive: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(isActive ? Color.white : Theme.secondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background {
                    Capsule().fill(isActive ? Theme.burgundy : Theme.surfaceHigh)
                }
                .overlay {
                    Capsule().strokeBorder(isActive ? Theme.burgundyGlow.opacity(0.8) : Theme.hairline, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }
}

private struct SongSection: View {
    @ObservedObject private var prefs = Prefs.shared

    var body: some View {
        HStack(spacing: 14) {
            Toggle("Каждая клавиша играет следующую ноту", isOn: $prefs.songMode)
                .toggleStyle(.switch)
                .tint(Theme.burgundy)
                .font(.system(size: 13))
            Spacer()
            Picker("", selection: $prefs.tuneID) {
                ForEach(Tune.all) { tune in
                    Text(tune.name).tag(tune.id)
                }
            }
            .labelsHidden()
            .frame(width: 200)
            .disabled(!prefs.songMode)
        }
        .glassCard(padding: 14, radius: Theme.cornerSmall)
    }
}

private struct PackCard: View {
    let pack: PackInfo
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var library = SoundLibrary.shared

    private var isSelected: Bool { prefs.packID == pack.id }
    private var isPinned: Bool { prefs.pinned.contains(pack.id) }

    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    Keycap(symbol: pack.symbol)
                    Spacer()
                    Button {
                        prefs.togglePin(pack.id)
                    } label: {
                        Image(systemName: isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 11))
                            .foregroundStyle(isPinned ? Theme.burgundyGlow : Theme.tertiary)
                    }
                    .buttonStyle(.plain)
                    .help(isPinned ? "Убрать из меню" : "Показывать в меню (до шести)")
                }
                Text(pack.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(pack.note)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(3, reservesSpace: true)
                    .multilineTextAlignment(.leading)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: Theme.cornerSmall, style: .continuous)
                    .fill(isSelected ? Theme.burgundy.opacity(0.30) : Theme.surface)
            }
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cornerSmall, style: .continuous)
                    .strokeBorder(isSelected ? Theme.burgundyGlow.opacity(0.8) : Theme.hairline, lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: Theme.cornerSmall, style: .continuous))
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

/// Клавиша-иконка: тёмный корпус и белая кепка, как на иконке приложения.
private struct Keycap: View {
    let symbol: String

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.black)
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Theme.hairlineStrong, lineWidth: 1)
                }
                .frame(width: 42, height: 42)
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white, Color(white: 0.80)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 28, height: 26)
                .offset(y: -3)
                .shadow(color: .black.opacity(0.5), radius: 2, y: 2)
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color.black.opacity(0.75))
                .offset(y: -3)
        }
    }
}

// MARK: - Поведение

private struct BehaviorPage: View {
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var services = AppServices.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PageHeader(title: "Поведение", subtitle: SettingsPage.behavior.subtitle)

            section("Клавиши") {
                row("Стерео по положению клавиши", "Левые клавиши слева, правые справа", $prefs.stereo)
                divider
                row("Звук отпускания", "Тихий отклик, когда клавиша возвращается вверх", $prefs.release)
                divider
                row("Shift, Cmd и другие модификаторы", "Звучат тише обычных клавиш", $prefs.modifiers)
            }
            section("Мышь и трекпад") {
                row("Звук мыши", "Щелчок на нажатие кнопок мыши и трекпада", $prefs.clicks)
            }
            section("Вывод") {
                row("Тихо во время созвонов", "Молчит, пока любое приложение использует микрофон", $prefs.quietInCalls)
                divider
                row("Всегда через динамики Mac", "Убирает задержку Bluetooth-наушников", $prefs.builtInSpeakers)
            }
            section("Система") {
                row("Запускать при входе", "Tock стартует вместе с Mac", $prefs.launchAtLogin)
                divider
                row("Значок в Dock и Cmd+Tab", "Если выключить, Tock останется только в строке меню", $prefs.showInDock)
                divider
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Доступ к клавиатуре")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.text)
                        Text(services.hasKeyAccess ? "Есть, клавиши слышно" : "Нет, клавиши молчат")
                            .font(.system(size: 11))
                            .foregroundStyle(services.hasKeyAccess ? Color(red: 0.42, green: 0.78, blue: 0.52) : Theme.burgundyGlow)
                    }
                    Spacer()
                    Button("Мониторинг ввода…") { services.openInputMonitoringPane() }
                        .buttonStyle(PillButtonStyle())
                }
            }
        }
    }

    private var divider: some View { Divider().overlay(Theme.hairline) }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: title)
            VStack(alignment: .leading, spacing: 12) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard(padding: 16, radius: Theme.corner)
        }
    }

    private func row(_ title: String, _ note: String, _ value: Binding<Bool>) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text)
                Text(note).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
            }
            Spacer(minLength: 10)
            Toggle("", isOn: value)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Theme.burgundy)
        }
    }
}

// MARK: - Маскот

private struct MascotPage: View {
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var stats = Stats.shared

    private var chosen: Accessory { Accessory(rawValue: prefs.accessory) ?? .none }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PageHeader(title: "Маскот", subtitle: SettingsPage.mascot.subtitle)

            if !MascotPainter.hasArt {
                Text("В этой сборке картинки маскота не установлены: они лежат только в локальной версии, а не в публичном репозитории.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .glassCard(padding: 16, radius: Theme.cornerSmall)
            } else {
                HStack(alignment: .top, spacing: 24) {
                    ZStack {
                        RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                            .fill(Theme.surface)
                        MascotImage(pose: MascotPose(mood: .happy, accessory: chosen), height: 180)
                            .padding(12)
                    }
                    .frame(width: 190, height: 210)
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                            .strokeBorder(Theme.hairline, lineWidth: 1)
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        Toggle("Показывать на экране", isOn: $prefs.mascotOn)
                            .toggleStyle(.switch)
                            .tint(Theme.burgundy)
                            .font(.system(size: 13))
                        Toggle("Скорость печати под маскотом", isOn: $prefs.showSpeed)
                            .toggleStyle(.switch)
                            .tint(Theme.burgundy)
                            .font(.system(size: 13))
                        HStack(spacing: 12) {
                            Text("Размер")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.text)
                                .fixedSize()
                            Picker("", selection: $prefs.mascotScale) {
                                Text("Маленькая").tag(0.72)
                                Text("Средняя").tag(1.0)
                                Text("Большая").tag(1.35)
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(width: 260)
                        }
                        Text("Перетаскивай её мышкой, клик подмигивает, правая кнопка открывает меню. На левые клавиши она стучит левой рукой, на правые — правой. От быстрой печати заводится, от Caps Lock кричит, а без дела засыпает.")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                SectionLabel(text: "Гардероб")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 12)], spacing: 12) {
                    ForEach(Accessory.allCases) { item in
                        AccessoryCard(item: item, isUnlocked: stats.level >= item.unlockLevel, isChosen: chosen == item) {
                            prefs.accessory = item.rawValue
                        }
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
            VStack(spacing: 8) {
                MascotImage(pose: MascotPose(mood: .calm, accessory: item), height: 84)
                    .saturation(isUnlocked ? 1 : 0)
                    .opacity(isUnlocked ? 1 : 0.5)
                Text(item.title).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text)
                Text(isUnlocked ? " " : "С \(item.unlockLevel) уровня")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.tertiary)
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background {
                RoundedRectangle(cornerRadius: Theme.cornerSmall, style: .continuous)
                    .fill(isChosen ? Theme.burgundy.opacity(0.30) : Theme.surface)
            }
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cornerSmall, style: .continuous)
                    .strokeBorder(isChosen ? Theme.burgundyGlow.opacity(0.8) : Theme.hairline, lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: Theme.cornerSmall, style: .continuous))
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
        VStack(alignment: .leading, spacing: 20) {
            PageHeader(title: "Статистика", subtitle: SettingsPage.stats.subtitle)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Уровень \(stats.level)")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Text("\(stats.data.total.grouped) из \(Stats.xpNeeded(for: stats.level + 1).grouped) нажатий")
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(Theme.secondary)
                }
                ProgressView(value: stats.levelProgress)
                    .tint(Theme.burgundyGlow)
            }
            .glassCard(padding: 16, radius: Theme.corner)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                tile("Сегодня", stats.today.keys.grouped, "нажатий")
                tile("Сейчас", "\(stats.cpm)", "знаков в минуту")
                tile("Рекорд", "\(stats.data.bestCPM)", "знаков в минуту")
                tile("Дней подряд", "\(stats.streak)", "от 100 нажатий в день")
            }

            VStack(alignment: .leading, spacing: 14) {
                SectionLabel(text: "Последние 7 дней")
                let week = stats.lastWeek()
                let top = max(1, week.map(\.stats.keys).max() ?? 1)
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(week, id: \.date) { day in
                        VStack(spacing: 6) {
                            Text(day.stats.keys > 0 ? day.stats.keys.formatted(.number.notation(.compactName).locale(Locale(identifier: "ru_RU"))) : "")
                                .font(.system(size: 10))
                                .monospacedDigit()
                                .foregroundStyle(Theme.tertiary)
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: day.stats.keys > 0
                                            ? [Theme.burgundyGlow.opacity(0.95), Theme.burgundy]
                                            : [Theme.surfaceHigh, Theme.surfaceHigh],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .frame(height: max(5, 130 * CGFloat(day.stats.keys) / CGFloat(top)))
                            Text(weekday.string(from: day.date))
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.tertiary)
                        }
                        .frame(maxWidth: .infinity)
                        .help(day.stats.bestCPM > 0 ? "Лучшая скорость: \(day.stats.bestCPM) зн/мин" : "Скорость не замерялась")
                    }
                }
                .frame(height: 170, alignment: .bottom)
            }
            .glassCard(padding: 18, radius: Theme.corner)

            Text("Хранятся только счётчики нажатий и скорость, на этом Mac. Что именно ты печатаешь, не записывается.")
                .font(.system(size: 11))
                .foregroundStyle(Theme.tertiary)
        }
    }

    private func tile(_ title: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.tertiary)
            Text(value)
                .font(.system(size: 24, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(unit).font(.system(size: 10)).foregroundStyle(Theme.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: 16, radius: Theme.cornerSmall)
    }
}
