import AppKit
import CoreML
import Observation
import SwiftUI

struct HotCue: Hashable {
    var time: Double
    var color: Color
    var loopEnd: Double?
    var darkText = true
}

enum DeckPanelTab { case pads, stems }

enum PadMode: String, CaseIterable, Identifiable {
    case hotCue = "HOT CUE", beatLoop = "BEAT LOOP", beatJump = "BEAT JUMP"
    var id: String { rawValue }
}

enum LoopMode { case auto, manual }

enum StemStatus: Equatable {
    case off
    case separating(Double)
    case ready
    case failed(String)
}

enum CrossfaderAssign: String, CaseIterable, Codable, Identifiable {
    case a = "A", thru = "THRU", b = "B"
    var id: String { rawValue }
}

@Observable @MainActor
final class Deck: Identifiable {
    let id: Int
    @ObservationIgnored let voice = DeckVoice()
    @ObservationIgnored weak var chain: DeckChain? { didSet { applyTempo(); applyMixer() } }
    /// Per-deck quantize (the deck's Q button). Starts from Settings.
    var quantize = true
    @ObservationIgnored var softwareMixing = true { didSet { applyMixer() } }
    /// Color FX knob → this deck's FX processor in the audio engine.
    @ObservationIgnored var fxState: FXState? { didSet { pushColorFX() } }
    /// False when the controller's own mixer should handle the CFX knob instead.
    @ObservationIgnored var colorFXActive = true { didSet { pushColorFX() } }
    @ObservationIgnored private var loadToken = UUID()
    @ObservationIgnored private var cuePreviewing = false
    @ObservationIgnored private var pendingLoopIn = false
    @ObservationIgnored private var loadedPCM: PCMData?
    @ObservationIgnored private var stemCancel: CancelFlag?
    @ObservationIgnored var autoStems = true
    @ObservationIgnored var stemComputeUnits: MLComputeUnits = .cpuAndGPU

    var track: Track?
    var analysis = TrackAnalysis()
    var waveform: WaveformData?
    var images: WaveformImages?
    var artwork: NSImage?
    var isLoading = false
    var loadError: String?

    var isPlaying = false
    var tempoPercent: Double = 0 { didSet { applyTempo() } }
    var tempoRange: Double = 8
    var keyLock = true { didSet { applyTempo() } }
    var cuePoint: Double = 0
    var hotCues: [HotCue?] = Array(repeating: nil, count: 8)
    var memoryCues: [Double] = []
    var loopActive = false
    var loopStart: Double = 0
    var loopEnd: Double = 0
    var loopBeats: Double = 4
    var isMaster = false
    var syncEnabled = false

    // On-screen panel state (pads/stems tab, pad mode, loop mode).
    var panelTab: DeckPanelTab = .pads
    var padMode: PadMode = .hotCue
    var loopMode: LoopMode = .auto

    // Stems
    var stemStatus: StemStatus = .off
    var stemActive: [Bool] = [true, true, true, true]

    // Mixer
    var trim: Double = 0.5 { didSet { applyMixer() } }
    var eqHigh: Double = 0.5 { didSet { applyMixer() } }
    var eqMid: Double = 0.5 { didSet { applyMixer() } }
    var eqLow: Double = 0.5 { didSet { applyMixer() } }
    var filter: Double = 0.5 { didSet { applyMixer() } }
    var fader: Double = 1
    var headphoneCue = false
    var crossfaderAssign: CrossfaderAssign = .thru

    init(id: Int) {
        self.id = id
        crossfaderAssign = id == 0 ? .a : id == 1 ? .b : .thru
    }

    var number: Int { id + 1 }
    var accent: Color { RekordboxPalette.deckAccent(id) }
    var isLoaded: Bool { voice.isLoaded }

    // Live values (read from the audio voice; refreshed by TimelineViews).
    var currentTime: Double { voice.seconds }
    var duration: Double { voice.durationSeconds }
    var tempoRate: Double { 1 + tempoPercent / 100 }

    var originalBPM: Double { bpm(at: currentTime) }
    var currentBPM: Double { originalBPM * tempoRate }

    // MARK: Loading

    func load(_ track: Track, cues: [CuePoint], style: WaveformStyle) {
        guard let url = track.fileURL else {
            loadError = "\(track.displayTitle) is a streaming track and can't be played offline."
            return
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            loadError = "File not found: \(url.path)"
            return
        }

        pause()
        let token = UUID()
        loadToken = token
        self.track = track
        isLoading = true
        loadError = nil
        images = nil
        waveform = nil
        artwork = nil
        analysis = TrackAnalysis()
        hotCues = Array(repeating: nil, count: 8)
        memoryCues = []
        exitLoop()
        syncEnabled = false
        voice.setTrack(nil)
        loadedPCM = nil
        stemCancel?.cancel()
        stemCancel = nil
        stemStatus = .off
        stemActive = [true, true, true, true]
        for kind in StemKind.allCases { voice.setStemGain(kind, 1) }

        Task.detached(priority: .userInitiated) {
            do {
                let pcm = try PCMData.load(url: url)
                var analysis = track.analysisPath.map { ANLZParser.analysis(forDAT: $0) } ?? TrackAnalysis()
                let waveform = analysis.waveform
                    ?? WaveformData.analyze(left: pcm.left, right: pcm.right, frames: pcm.frames, sampleRate: pcm.sampleRate)
                analysis.waveform = waveform
                let images = WaveformRenderer.render(waveform, style: style)
                let artwork = track.artworkPath.flatMap { NSImage(contentsOfFile: $0) }
                let result = analysis
                await MainActor.run {
                    guard self.loadToken == token else { return }
                    self.finishLoading(pcm: pcm, analysis: result, images: images, artwork: artwork, cues: cues)
                }
            } catch {
                await MainActor.run {
                    guard self.loadToken == token else { return }
                    self.isLoading = false
                    self.loadError = "Couldn't open \(url.lastPathComponent): \(error.localizedDescription)"
                }
            }
        }
    }

    private func finishLoading(pcm: PCMData, analysis: TrackAnalysis, images: WaveformImages,
                               artwork: NSImage?, cues: [CuePoint]) {
        voice.setTrack(pcm)
        loadedPCM = pcm
        self.analysis = analysis
        self.waveform = analysis.waveform
        self.images = images
        self.artwork = artwork
        for cue in cues {
            switch cue.kind {
            case .hot(let slot) where slot >= 0 && slot < 8:
                hotCues[slot] = HotCue(time: cue.time,
                                       color: RekordboxPalette.hotCueColor(slot: slot, colorIndex: cue.colorIndex),
                                       loopEnd: cue.loopEnd,
                                       darkText: RekordboxPalette.prefersDarkText(colorIndex: cue.colorIndex))
            case .memory:
                memoryCues.append(cue.time)
            default:
                break
            }
        }
        memoryCues.sort()
        // Like rekordbox's default auto-cue: load at the first beat; memory cues stay as markers.
        cuePoint = analysis.beats.first?.time ?? memoryCues.first ?? 0
        isLoading = false
        applyTempo()
        seek(to: cuePoint)
        if autoStems { separateStems() }
    }

    // MARK: Stems

    var stemsReady: Bool { stemStatus == .ready }

    func separateStems() {
        guard let track, let pcm = loadedPCM else { return }
        switch stemStatus {
        case .separating, .ready: return
        case .off, .failed: break
        }
        guard StemService.shared.isModelInstalled else {
            stemStatus = .failed("Stem model not installed")
            return
        }
        let cancel = CancelFlag()
        stemCancel = cancel
        let token = loadToken
        stemStatus = .separating(0)
        let units = stemComputeUnits
        let started = Date()
        Task {
            do {
                let data = try await StemService.shared.stems(for: track, pcm: pcm, units: units, cancel: cancel) { fraction in
                    Task { @MainActor in
                        if self.loadToken == token, case .separating = self.stemStatus {
                            self.stemStatus = .separating(fraction)
                        }
                    }
                }
                guard self.loadToken == token else { return }
                self.voice.setStems(data)
                self.stemStatus = .ready
                #if DEBUG
                print("[stems] deck \(self.id + 1): \(track.title) ready in \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
                #endif
            } catch is CancellationError {
                // A new track was loaded.
            } catch {
                if self.loadToken == token { self.stemStatus = .failed(error.localizedDescription) }
                #if DEBUG
                print("[stems] deck \(self.id + 1) failed: \(error)")
                #endif
            }
        }
    }

    func toggleStem(_ kind: StemKind) {
        setStem(kind, active: !stemActive[kind.rawValue])
    }

    func setStem(_ kind: StemKind, active: Bool) {
        guard stemsReady else {
            if case .off = stemStatus { separateStems() }
            return
        }
        stemActive[kind.rawValue] = active
        voice.setStemGain(kind, active ? 1 : 0)
    }

    func rerenderWaveform(style: WaveformStyle) {
        guard let waveform, images?.style != style else { return }
        let token = loadToken
        Task.detached(priority: .userInitiated) {
            let images = WaveformRenderer.render(waveform, style: style)
            await MainActor.run {
                if self.loadToken == token { self.images = images }
            }
        }
    }

    // MARK: Transport

    func togglePlay() {
        guard isLoaded else { return }
        if cuePreviewing {
            cuePreviewing = false   // latch playback started from the cue button
            return
        }
        isPlaying ? pause() : play()
    }

    func play() {
        guard isLoaded else { return }
        voice.lock.withLock { voice.playing = true }
        isPlaying = true
    }

    func pause() {
        voice.lock.withLock { voice.playing = false }
        isPlaying = false
    }

    /// CDJ-style cue: set the cue while paused, preview while held, return when playing.
    func cueDown() {
        guard isLoaded else { return }
        if isPlaying {
            pause()
            seek(to: cuePoint)
        } else if abs(currentTime - cuePoint) < 0.03 {
            cuePreviewing = true
            play()
        } else {
            cuePoint = quantized(currentTime)
            seek(to: cuePoint)
        }
    }

    func cueUp() {
        guard cuePreviewing else { return }
        cuePreviewing = false
        pause()
        seek(to: cuePoint)
    }

    func seek(to seconds: Double) {
        voice.seek(seconds: seconds)
    }

    func syncPlayState() {
        if voice.reachedEnd {
            voice.reachedEnd = false
            isPlaying = false
        }
        if isPlaying != voice.playing && !cuePreviewing {
            isPlaying = voice.playing
        }
    }

    // MARK: Hot cues

    func triggerHotCue(_ slot: Int) {
        guard isLoaded, slot >= 0, slot < 8 else { return }
        if let cue = hotCues[slot] {
            seek(to: cue.time)
            if let end = cue.loopEnd, end > cue.time {
                setLoop(start: cue.time, end: end)
            }
            if !isPlaying { play() }
        } else {
            hotCues[slot] = HotCue(time: quantized(currentTime),
                                   color: RekordboxPalette.hotCueColor(slot: slot, colorIndex: nil))
        }
    }

    func deleteHotCue(_ slot: Int) {
        guard slot >= 0, slot < 8 else { return }
        hotCues[slot] = nil
    }

    // MARK: Tempo & sync

    func setTempo(percent: Double) {
        tempoPercent = max(-100, min(100, percent))
    }

    private func applyTempo() {
        let rate = tempoRate
        voice.tempoRate = rate
        chain?.setKeyLockCents(keyLock ? Float(-1200 * log2(rate)) : 0)
    }

    func sync(to master: Deck) {
        guard isLoaded, master.isLoaded, master !== self else { return }
        let base = originalBPM
        guard base > 0, master.currentBPM > 0 else { return }
        var target = master.currentBPM
        // Allow half/double-time matching (e.g. 87 ↔ 174).
        while target / base > 1.5 { target /= 2 }
        while target / base < 0.67 { target *= 2 }
        tempoPercent = (target / base - 1) * 100

        // Phase-align to the master's beat.
        let delta = master.beatPhase(at: master.currentTime) - beatPhase(at: currentTime)
        var shift = delta
        if shift > 0.5 { shift -= 1 }
        if shift < -0.5 { shift += 1 }
        seek(to: currentTime + shift * beatLength(at: currentTime))
    }

    // MARK: Beat grid

    func bpm(at time: Double) -> Double {
        if let beat = beatIndex(at: time).map({ analysis.beats[$0] }), beat.bpm > 0 { return beat.bpm }
        return track?.bpm ?? 0
    }

    func beatLength(at time: Double) -> Double {
        let bpm = bpm(at: time)
        return bpm > 0 ? 60 / bpm : 0.5
    }

    /// Index of the last beat at or before `time`.
    func beatIndex(at time: Double) -> Int? {
        let beats = analysis.beats
        guard !beats.isEmpty else { return nil }
        var lo = 0, hi = beats.count - 1
        if time < beats[0].time { return 0 }
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if beats[mid].time <= time { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    /// Position on the beat grid in beats (fractional), or nil without a grid.
    func beatPosition(at time: Double) -> Double? {
        guard let index = beatIndex(at: time) else { return nil }
        return Double(index) + (time - analysis.beats[index].time) / beatLength(at: time)
    }

    /// Next memory cue ahead of the playhead: whole beats left on the beat grid
    /// (counting the beat you're in, like a CDJ), or seconds without a grid.
    func nextMemoryCueCountdown(at now: Double) -> (beats: Int?, seconds: Double)? {
        guard let cue = memoryCues.first(where: { $0 > now + 0.02 }) else { return nil }
        var beats: Int?
        if let a = beatPosition(at: now), let b = beatPosition(at: cue) {
            beats = max(0, Int((b - a - 0.001).rounded(.up)))
        }
        return (beats, cue - now)
    }

    func beatPhase(at time: Double) -> Double {
        let length = beatLength(at: time)
        let anchor: Double
        if let index = beatIndex(at: time) { anchor = analysis.beats[index].time } else { anchor = 0 }
        let phase = (time - anchor) / length
        return phase - floor(phase)
    }

    func quantized(_ time: Double) -> Double {
        guard quantize else { return time }
        let beats = analysis.beats
        guard let index = beatIndex(at: time) else {
            let length = beatLength(at: time)
            return (time / length).rounded() * length
        }
        let candidates = [index, min(index + 1, beats.count - 1)].map { beats[$0].time }
        return candidates.min { abs($0 - time) < abs($1 - time) } ?? time
    }

    // MARK: Loops

    func autoLoop(beats: Double) {
        guard isLoaded else { return }
        if loopActive && loopBeats == beats {
            exitLoop()
            return
        }
        loopBeats = beats
        let start: Double
        if quantize, let index = beatIndex(at: currentTime) {
            start = analysis.beats[index].time
        } else {
            start = currentTime
        }
        setLoop(start: start, end: start + beats * beatLength(at: start))
    }

    func loopIn() {
        guard isLoaded else { return }
        loopStart = quantized(currentTime)
        pendingLoopIn = true
        if loopActive { exitLoop() }
    }

    func loopOut() {
        guard isLoaded, pendingLoopIn else { return }
        let end = quantized(currentTime)
        guard end > loopStart + 0.01 else { return }
        pendingLoopIn = false
        loopBeats = ((end - loopStart) / beatLength(at: loopStart) * 4).rounded() / 4
        setLoop(start: loopStart, end: end)
    }

    func reloopExit() {
        if loopActive {
            exitLoop()
        } else if loopEnd > loopStart {
            setLoop(start: loopStart, end: loopEnd)
            seek(to: loopStart)
        }
    }

    func resizeLoop(by factor: Double) {
        let newBeats = max(1.0 / 32, min(64, loopBeats * factor))
        loopBeats = newBeats
        guard loopActive else { return }
        setLoop(start: loopStart, end: loopStart + newBeats * beatLength(at: loopStart))
        if currentTime > loopEnd { seek(to: loopStart) }
    }

    func beatJump(_ beats: Double) {
        guard isLoaded else { return }
        let offset = beats * beatLength(at: currentTime)
        if loopActive { setLoop(start: loopStart + offset, end: loopEnd + offset) }
        seek(to: max(0, currentTime + offset))
    }

    func setLoop(start: Double, end: Double) {
        loopStart = start
        loopEnd = end
        loopActive = true
        voice.setLoop(active: true, start: start, end: end)
    }

    func exitLoop() {
        loopActive = false
        voice.setLoop(active: false, start: loopStart, end: loopEnd)
    }

    // MARK: Mixer

    /// Trim knob → linear gain (−∞ … 0 dB … +9 dB).
    var trimGain: Float {
        if trim < 0.01 { return 0 }
        let db = trim < 0.5 ? -24 * (1 - trim / 0.5) : 9 * (trim - 0.5) / 0.5
        return Float(pow(10, db / 20))
    }

    private func eqDecibels(_ value: Double) -> Float {
        if value < 0.02 { return -96 }               // kill
        if value < 0.5 { return Float(-26 * (1 - value / 0.5)) }
        return Float(6 * (value - 0.5) / 0.5)
    }

    func applyMixer() {
        guard let chain else { return }
        if softwareMixing {
            chain.setEQ(low: eqDecibels(eqLow), mid: eqDecibels(eqMid), high: eqDecibels(eqHigh))
        } else {
            // The FLX10's hardware mixer handles EQ.
            chain.setEQ(low: 0, mid: 0, high: 0)
        }
        pushColorFX()
    }

    /// CFX knob (0…1, centre 0.5) → −1…1 with a small centre dead zone, so a
    /// hardware knob resting a hair off-centre leaves the sound untouched.
    var colorFXAmount: Float {
        let v = Float((filter - 0.5) * 2)
        let dead: Float = 0.03
        guard abs(v) > dead else { return 0 }
        return (v - (v > 0 ? dead : -dead)) / (1 - dead)
    }

    func pushColorFX() {
        let amount = colorFXAmount
        let active = colorFXActive
        fxState?.setColorFX(id) {
            $0.amount = amount
            $0.enabled = active
        }
    }
}
