import AppKit
import CoreML
import Observation
import SwiftUI

/// One of the four decks: its track, transport, cues, tempo, loops, stems and
/// mixer channel. The audio itself plays in `voice` on the audio thread.
@Observable @MainActor
final class Deck: Identifiable {
    // MARK: - Engine connections and settings

    /// 0…3 (deck 1 is 0).
    let id: Int
    /// The deck's playback on the audio thread.
    @ObservationIgnored let voice = DeckVoice()
    /// The deck's key lock and EQ chain in the audio engine, while it runs.
    @ObservationIgnored weak var chain: DeckChain? {
        didSet {
            applyTempo()
            applyMixer()
        }
    }
    /// Per-deck quantize (the deck's Q button). Starts from Settings.
    var quantize = true
    /// Color FX knob → this deck's FX processor in the audio engine.
    @ObservationIgnored var fxState: FXState? { didSet { pushColorFX() } }
    /// False while no Sound Color FX button is lit.
    @ObservationIgnored var colorFXSwitchedOn = true {
        didSet { if colorFXSwitchedOn != oldValue { pushColorFX() } }
    }
    /// Changes with every load, so a slow load that finishes late is ignored.
    @ObservationIgnored var loadToken = UUID()
    /// Holding CUE on the cue point plays the track until CUE is let go.
    @ObservationIgnored var cuePreviewing = false
    /// How close the playhead must be to the cue point to count as on it.
    static let cueTolerance = 0.03
    /// LOOP IN was pressed and the loop waits for LOOP OUT (see Deck+Loops).
    @ObservationIgnored var pendingLoopIn = false
    /// The loaded track's decoded audio (kept for stem separation).
    @ObservationIgnored var loadedPCM: PCMData?
    /// Cancels the stem separation running for this deck.
    @ObservationIgnored var stemCancel: CancelFlag?
    /// Separate stems as soon as a track loads (from Settings).
    @ObservationIgnored var autoStems = true
    /// What Core ML runs the stem model on (from Settings).
    @ObservationIgnored var stemComputeUnits: MLComputeUnits = .cpuAndGPU

    // MARK: - Track

    /// The loaded track.
    var track: Track?
    /// rekordbox's analysis of the track: its beat grid and waveform.
    var analysis = TrackAnalysis()
    /// The track's waveform data (rekordbox's, or computed from the audio).
    var waveform: WaveformData?
    /// The waveform drawn as images, for the views.
    var images: WaveformImages?
    /// The track's artwork.
    var artwork: NSImage?
    /// A track is being loaded.
    var isLoading = false
    /// Why the last track couldn't be loaded.
    var loadError: String?

    // MARK: - Transport, cues and loops

    /// The deck is playing.
    var isPlaying = false
    /// The tempo fader, in percent (0 is the track's own tempo).
    var tempoPercent: Double = 0 { didSet { applyTempo() } }
    /// How far the tempo fader goes, ± percent (100 is WIDE).
    var tempoRange: Double = 8
    /// MASTER TEMPO: the key stays the same whatever the tempo.
    var keyLock = true { didSet { applyTempo() } }
    /// The cue point, in seconds.
    var cuePoint: Double = 0
    /// Hot cues A–H; `nil` where a pad is empty.
    var hotCues: [HotCue?] = Array(repeating: nil, count: 8)
    /// The track's memory cues, in seconds, in order.
    var memoryCues: [Double] = []
    /// A loop is playing.
    var loopActive = false
    /// The loop's start, in seconds.
    var loopStart: Double = 0
    /// The loop's end, in seconds.
    var loopEnd: Double = 0
    /// The auto loop's length, in beats.
    var loopBeats: Double = 4
    /// This is the master deck (the one SYNC follows).
    var isMaster = false
    /// BEAT SYNC: the deck follows the master's tempo.
    var syncEnabled = false

    // MARK: - On-screen panel (pads/stems tab, pad mode, loop mode)

    var panelTab: DeckPanelTab = .pads
    var padMode: PadMode = .hotCue
    var loopMode: LoopMode = .auto

    // MARK: - Stems

    /// Where stem separation is.
    var stemStatus: StemStatus = .off
    /// Which stems play, as [drums, bass, other, vocals].
    var stemActive: [Bool] = [true, true, true, true]

    // MARK: - Mixer channel

    /// TRIM, 0…1 (0.5 is 0 dB).
    var trim: Double = 0.5 { didSet { applyMixer() } }
    /// EQ HI, 0…1 (0.5 is flat).
    var eqHigh: Double = 0.5 { didSet { applyMixer() } }
    /// EQ MID, 0…1 (0.5 is flat).
    var eqMid: Double = 0.5 { didSet { applyMixer() } }
    /// EQ LOW, 0…1 (0.5 is flat).
    var eqLow: Double = 0.5 { didSet { applyMixer() } }
    /// The COLOR knob, 0…1 (0.5 is off; either side drives the Color FX).
    var filter: Double = 0.5 { didSet { applyMixer() } }
    /// The channel fader, 0…1.
    var fader: Double = 1
    /// The channel's headphone CUE.
    var headphoneCue = false
    /// Which side of the crossfader the channel is on.
    var crossfaderAssign: CrossfaderAssign = .thru
    /// Audible on the mixer: channel fader up and not cut by the crossfader
    /// (CDJs light their jog ring red then).
    var onAir = false
    /// Channel meter (dBFS with meter ballistics): after EQ and FX, before the fader.
    @ObservationIgnored var meterDB: Float = MeterBallistics.floor

    // MARK: - Life cycle and live values

    /// A deck; `id` is 0…3. Decks 1 and 2 start on the crossfader's A and B sides.
    init(id: Int) {
        self.id = id
        crossfaderAssign = id == 0 ? .sideA : id == 1 ? .sideB : .thru
    }

    /// The deck's number as shown: 1…4.
    var number: Int { id + 1 }
    /// The deck's colour.
    var accent: Color { RekordboxPalette.deckAccent(id) }
    /// A track is loaded and ready to play.
    var isLoaded: Bool { voice.isLoaded }

    // Live values (read from the audio voice; refreshed by TimelineViews).
    /// Where the playhead is, in seconds of the track.
    var currentTime: Double { voice.seconds }
    /// The track's length, in seconds.
    var duration: Double { voice.durationSeconds }
    /// The playback speed: 1 is the track's own tempo.
    var tempoRate: Double { 1 + tempoPercent / 100 }

    /// The track's BPM here, before the tempo fader.
    var originalBPM: Double { bpm(at: currentTime) }
    /// The BPM playing now, with the tempo fader.
    var currentBPM: Double { originalBPM * tempoRate }
    /// The BPM every display shows, on the Mac and on the FLX10's jog screens:
    /// `currentBPM` to a tenth (Swiftbox shows one decimal).
    var displayedBPM: Double { (currentBPM * 10).rounded() / 10 }
    /// `displayedBPM` as the Mac's screens write it, such as "128.5".
    var bpmText: String { String(format: "%.1f", displayedBPM) }
}
