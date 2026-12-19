import Foundation

/// Everything the user can set, saved in `UserDefaults` as JSON. New settings
/// need a default here and a line in `init(from:)`, so older saved settings
/// still load.
struct AppSettings: Codable, Equatable {
    /// RGB or 3-Band waveforms.
    var waveformStyle: WaveformStyle = .rgb
    /// How many decks are shown: 2 or 4.
    var deckCount: Int = 2
    /// Quantize for newly loaded decks (each deck's Q button changes its own).
    var quantize = true
    /// Seconds of track across the stacked waveforms at 0 % tempo (2…40).
    var zoomSeconds: Double = 10
    /// The audio output the user picked (Core Audio's device UID); `nil` for automatic.
    var preferredDeviceUID: String?
    /// Audio buffer size in frames: smaller is lower latency but needs more CPU.
    var bufferFrames: Int = 256
    /// rekordbox's folder, holding `master.db`.
    var rekordboxPath: String = LibraryLoader.defaultRoot.path
    /// The passphrase rekordbox encrypts `master.db` with.
    var databaseKey: String = SQLCipherDecryptor.rekordboxKey
    /// Reload the library when rekordbox changes it.
    var autoReload = true
    /// Touching the jog top scratches (on) or bends the tempo (off).
    var vinylMode = true
    /// Pushing the tempo fader away from you speeds up instead of slowing down.
    var invertTempoSlider = false
    /// How many steps the jog wheel sends a turn (Settings › Controller › Calibrate).
    var jogTicksPerRevolution: Double = 2048
    /// The tempo range newly loaded decks start with, in percent (100 is WIDE).
    var defaultTempoRange: Double = 8
    /// Whether decks start with MASTER TEMPO (key lock) on.
    var keyLockDefault = true
    /// Show the on-screen mixer.
    var showMixer = false
    /// Separate every track into stems when it loads.
    var autoSeparateStems = true
    /// What Core ML runs the stem model on.
    var stemCompute: StemComputeChoice = .gpu
    /// The Sound Color FX selected (whether it's on is `AppState.colorFXOn`).
    var colorFXType: ColorFXType = .filter
    /// The Color FX's second parameter (PARAM), 0…1.
    var colorFXParameter: Double = 0.5
    /// The Beat FX selected.
    var beatFXType: BeatFXType = .echo
    /// The channel Beat FX is on (CH SELECT).
    var beatFXTarget: BeatFXTarget = .master
    /// Show the FX strip.
    var showFX = true

    private static let storageKey = "settings.v1"

    /// The saved settings, or the defaults when there are none (or they can't be read).
    static func load() -> AppSettings {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
            // Unreadable saved settings fall back to the defaults (see the doc comment).
            let settings = try? JSONDecoder().decode(AppSettings.self, from: data)
        else { return AppSettings() }
        return settings
    }

    /// Saves the settings to `UserDefaults`.
    func save() {
        // Encoding plain strings, numbers and enums can't fail.
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

// Tolerant decoding: settings saved by an older version keep their values and new
// settings get their defaults instead of everything being reset.
/// Reading saved settings.
extension AppSettings {
    /// Reads saved settings. A setting that is missing or unreadable (for example
    /// one added since the settings were saved) keeps its default instead of failing.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppSettings()
        /// The saved value for `key`, or `fallback` when it's missing or unreadable.
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            // An unreadable value is the case this decoder exists for: keep the default.
            (try? container.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        self.init()
        waveformStyle = value(.waveformStyle, defaults.waveformStyle)
        deckCount = value(.deckCount, defaults.deckCount)
        quantize = value(.quantize, defaults.quantize)
        zoomSeconds = value(.zoomSeconds, defaults.zoomSeconds)
        preferredDeviceUID = value(.preferredDeviceUID, defaults.preferredDeviceUID)
        bufferFrames = value(.bufferFrames, defaults.bufferFrames)
        rekordboxPath = value(.rekordboxPath, defaults.rekordboxPath)
        databaseKey = value(.databaseKey, defaults.databaseKey)
        autoReload = value(.autoReload, defaults.autoReload)
        vinylMode = value(.vinylMode, defaults.vinylMode)
        invertTempoSlider = value(.invertTempoSlider, defaults.invertTempoSlider)
        jogTicksPerRevolution = value(.jogTicksPerRevolution, defaults.jogTicksPerRevolution)
        defaultTempoRange = value(.defaultTempoRange, defaults.defaultTempoRange)
        keyLockDefault = value(.keyLockDefault, defaults.keyLockDefault)
        showMixer = value(.showMixer, defaults.showMixer)
        autoSeparateStems = value(.autoSeparateStems, defaults.autoSeparateStems)
        stemCompute = value(.stemCompute, defaults.stemCompute)
        colorFXType = value(.colorFXType, defaults.colorFXType)
        colorFXParameter = value(.colorFXParameter, defaults.colorFXParameter)
        beatFXType = value(.beatFXType, defaults.beatFXType)
        beatFXTarget = value(.beatFXTarget, defaults.beatFXTarget)
        showFX = value(.showFX, defaults.showFX)
    }
}
