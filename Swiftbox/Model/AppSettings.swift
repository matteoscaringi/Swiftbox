import Foundation

enum RoutingChoice: String, CaseIterable, Codable, Identifiable {
    case automatic = "Automatic"
    case controllerMixer = "Controller mixer (per-deck outputs)"
    case softwareMixer = "Software mixer (master + headphones)"
    var id: String { rawValue }
}

struct AppSettings: Codable, Equatable {
    var waveformStyle: WaveformStyle = .rgb
    var deckCount: Int = 2
    var quantize = true
    var zoomSeconds: Double = 10
    var routing: RoutingChoice = .automatic
    var preferredDeviceUID: String?
    var bufferFrames: Int = 256
    var rekordboxPath: String = LibraryLoader.defaultRoot.path
    var databaseKey: String = SQLCipherDecryptor.rekordboxKey
    var autoReload = true
    var vinylMode = true
    var invertTempoSlider = false
    var jogTicksPerRevolution: Double = 2048
    var defaultTempoRange: Double = 8
    var keyLockDefault = true
    var showMixer = false
    var autoSeparateStems = true
    var stemCompute: StemComputeChoice = .gpu
    var colorFXType: ColorFXType = .filter
    var colorFXParameter: Double = 0.5
    var beatFXType: BeatFXType = .echo
    var beatFXTarget: BeatFXTarget = .master
    var colorFXWithControllerMixer = true
    var showFX = true

    private static let storageKey = "settings.v1"

    static func load() -> AppSettings {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else { return AppSettings() }
        return settings
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

// Tolerant decoding: settings saved by an older version keep their values and new
// settings get their defaults instead of everything being reset.
extension AppSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        self.init()
        waveformStyle = value(.waveformStyle, d.waveformStyle)
        deckCount = value(.deckCount, d.deckCount)
        quantize = value(.quantize, d.quantize)
        zoomSeconds = value(.zoomSeconds, d.zoomSeconds)
        routing = value(.routing, d.routing)
        preferredDeviceUID = value(.preferredDeviceUID, d.preferredDeviceUID)
        bufferFrames = value(.bufferFrames, d.bufferFrames)
        rekordboxPath = value(.rekordboxPath, d.rekordboxPath)
        databaseKey = value(.databaseKey, d.databaseKey)
        autoReload = value(.autoReload, d.autoReload)
        vinylMode = value(.vinylMode, d.vinylMode)
        invertTempoSlider = value(.invertTempoSlider, d.invertTempoSlider)
        jogTicksPerRevolution = value(.jogTicksPerRevolution, d.jogTicksPerRevolution)
        defaultTempoRange = value(.defaultTempoRange, d.defaultTempoRange)
        keyLockDefault = value(.keyLockDefault, d.keyLockDefault)
        showMixer = value(.showMixer, d.showMixer)
        autoSeparateStems = value(.autoSeparateStems, d.autoSeparateStems)
        stemCompute = value(.stemCompute, d.stemCompute)
        colorFXType = value(.colorFXType, d.colorFXType)
        colorFXParameter = value(.colorFXParameter, d.colorFXParameter)
        beatFXType = value(.beatFXType, d.beatFXType)
        beatFXTarget = value(.beatFXTarget, d.beatFXTarget)
        colorFXWithControllerMixer = value(.colorFXWithControllerMixer, d.colorFXWithControllerMixer)
        showFX = value(.showFX, d.showFX)
    }
}
