import Foundation
import ServiceManagement

/// То, что читает поток перехвата клавиш. Меняется только из главного потока.
struct LiveConfig {
    var soundOn = true
    var volume: Float = 0.7
    var stereo = true
    var release = false
    var clicks = true
    var modifiers = true
    var songMode = false
    var quietInCalls = true
    var inCall = false
}

let live: UnsafeMutablePointer<LiveConfig> = {
    let pointer = UnsafeMutablePointer<LiveConfig>.allocate(capacity: 1)
    pointer.initialize(to: LiveConfig())
    return pointer
}()

final class Prefs: ObservableObject {
    static let shared = Prefs()
    private let store = UserDefaults.standard

    @Published var soundOn: Bool { didSet { store.set(soundOn, forKey: "soundOn"); sync() } }
    @Published var volume: Double { didSet { store.set(volume, forKey: "volume"); sync() } }
    @Published var stereo: Bool { didSet { store.set(stereo, forKey: "stereo"); sync() } }
    @Published var release: Bool { didSet { store.set(release, forKey: "release"); sync() } }
    @Published var clicks: Bool { didSet { store.set(clicks, forKey: "clicks"); sync() } }
    @Published var modifiers: Bool { didSet { store.set(modifiers, forKey: "modifiers"); sync() } }
    @Published var songMode: Bool { didSet { store.set(songMode, forKey: "songMode"); sync() } }
    @Published var quietInCalls: Bool { didSet { store.set(quietInCalls, forKey: "quietInCalls"); sync() } }
    @Published var builtInSpeakers: Bool {
        didSet {
            store.set(builtInSpeakers, forKey: "builtInSpeakers")
            AudioOut.shared.setPreferBuiltIn(builtInSpeakers)
        }
    }
    @Published var packID: String { didSet { store.set(packID, forKey: "packID") } }
    @Published var tuneID: String {
        didSet {
            store.set(tuneID, forKey: "tuneID")
            AppServices.shared.director.setTune(tuneID)
        }
    }
    @Published var pinned: [String] { didSet { store.set(pinned, forKey: "pinned") } }

    @Published var mascotOn: Bool { didSet { store.set(mascotOn, forKey: "mascotOn"); MascotController.shared.refresh() } }
    @Published var mascotScale: Double { didSet { store.set(mascotScale, forKey: "mascotScale"); MascotController.shared.refresh() } }
    @Published var showSpeed: Bool { didSet { store.set(showSpeed, forKey: "showSpeed") } }
    @Published var accessory: String { didSet { store.set(accessory, forKey: "accessory") } }

    @Published var showInDock: Bool {
        didSet {
            store.set(showInDock, forKey: "showInDock")
            AppServices.shared.applyDockPolicy()
        }
    }

    @Published var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != (SMAppService.mainApp.status == .enabled) else { return }
            do {
                if launchAtLogin {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                NSLog("Klats: автозапуск не изменён: \(error)")
                launchAtLogin = SMAppService.mainApp.status == .enabled
            }
        }
    }

    private init() {
        store.register(defaults: [
            "soundOn": true, "volume": 0.7, "stereo": true, "release": false, "clicks": true,
            "modifiers": true, "songMode": false, "quietInCalls": true, "builtInSpeakers": false,
            "packID": PackCatalog.defaultID, "tuneID": Tune.all[0].id,
            "pinned": ["rainy75", "deep", "creamy", "clicky", "typewriter", "piano"],
            "mascotOn": true, "mascotScale": 1.0, "showSpeed": true, "accessory": "none", "showInDock": true,
        ])
        soundOn = store.bool(forKey: "soundOn")
        volume = store.double(forKey: "volume")
        stereo = store.bool(forKey: "stereo")
        release = store.bool(forKey: "release")
        clicks = store.bool(forKey: "clicks")
        modifiers = store.bool(forKey: "modifiers")
        songMode = store.bool(forKey: "songMode")
        quietInCalls = store.bool(forKey: "quietInCalls")
        builtInSpeakers = store.bool(forKey: "builtInSpeakers")
        packID = store.string(forKey: "packID") ?? PackCatalog.defaultID
        tuneID = store.string(forKey: "tuneID") ?? Tune.all[0].id
        pinned = store.stringArray(forKey: "pinned") ?? []
        mascotOn = store.bool(forKey: "mascotOn")
        mascotScale = store.double(forKey: "mascotScale")
        showSpeed = store.bool(forKey: "showSpeed")
        accessory = store.string(forKey: "accessory") ?? "none"
        showInDock = store.bool(forKey: "showInDock")
        launchAtLogin = SMAppService.mainApp.status == .enabled
        sync()
    }

    private func sync() {
        live.pointee.soundOn = soundOn
        live.pointee.volume = Float(volume)
        live.pointee.stereo = stereo
        live.pointee.release = release
        live.pointee.clicks = clicks
        live.pointee.modifiers = modifiers
        live.pointee.songMode = songMode
        live.pointee.quietInCalls = quietInCalls
    }

    func togglePin(_ id: String) {
        if let index = pinned.firstIndex(of: id) {
            pinned.remove(at: index)
        } else if pinned.count < 6 {
            pinned.append(id)
        }
    }
}
