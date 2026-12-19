import Foundation

/// The real-time playback voice of one deck: variable-speed playback, scratching,
/// pitch bend and loops. Rendered from the audio thread; controlled from UI and MIDI.
final class DeckVoice: @unchecked Sendable {
    /// Guards everything here: held by the audio thread while it renders and by the
    /// main thread only for quick changes.
    let lock = UnfairLock()

    // MARK: - Track

    private var pcm: PCMData?
    /// The track's length, in source frames.
    private(set) var frameCount = 0
    /// The track's sample rate, in Hz.
    private(set) var fileSampleRate: Double = 44_100
    /// The audio device's sample rate, in Hz.
    var outputSampleRate: Double = 44_100

    // MARK: - Transport (guarded by `lock` when changed together)

    /// The playhead, in source frames.
    var position: Double = 0
    /// The deck is playing.
    var playing = false
    /// The tempo fader's speed: 1 + the pitch percentage.
    var tempoRate: Double = 1
    /// The jog ring's nudge (−0.9…0.9), from how fast the ring turns.
    var bend: Double = 0
    /// A loop is playing.
    var loopActive = false
    /// The loop's start, in source frames.
    var loopStart: Double = 0
    /// The loop's end, in source frames.
    var loopEnd: Double = 0
    /// Playback reached the end of the track (the main thread clears it).
    var reachedEnd = false
    /// The speed playback is moving at right now, in source frames per output
    /// frame; it glides toward the wanted speed.
    private var currentRate: Double = 0
    /// The loudest sample of recent buffers, for the deck's meter.
    private(set) var peak: Float = 0

    // MARK: - Jog wheel

    /// Jog ring turns since the last render.
    private var jogTurns: Double = 0
    /// The ring's smoothed speed, in turns a second.
    private var jogSpeed: Double = 0
    /// Seconds of track a full turn of the jog ring nudges by (CDJ-like: about
    /// half a beat at 128 BPM), however fast it turns.
    static let nudgeSecondsPerTurn = 0.25
    /// The jog top is held in vinyl mode: playback follows the platter.
    var scratching = false
    /// Where the platter has moved the record to, in source frames.
    var scratchTarget: Double = 0

    // MARK: - Stems

    private var stems: StemData?
    /// Each stem's wanted gain (0 muted … 1 full).
    private(set) var stemGains = StemLevels(all: 1)
    /// Each stem's gain in use now, gliding toward `stemGains`.
    private var currentStemGains = StemLevels(all: 1)
    /// FX Part Select: how much of each stem goes through the effects (1) or
    /// past them (0). All 1 means the whole track gets the effects.
    private var fxSend = StemLevels(all: 1)
    /// The FX send in use now, gliding toward `fxSend`.
    private var currentFXSend = StemLevels(all: 1)

    #if DEBUG
        /// The FX send's target and current values, for the FX test's log.
        var debugFXSend: String {
            lock.withLock { "target \(fxSend) now \(currentFXSend)" }
        }
    #endif

    /// The track's stems (or `nil`: play the original).
    func setStems(_ data: StemData?) {
        lock.withLock {
            stems = data
            currentStemGains = stemGains
        }
    }

    /// Turns one stem up or down (0 muted … 1 full); changes glide to avoid clicks.
    func setStemGain(_ kind: StemKind, _ gain: Float) {
        lock.withLock { stemGains[kind] = gain }
    }

    /// How much of each stem goes through the FX (FX Part Select).
    func setFXSend(_ send: StemLevels) {
        lock.withLock { fxSend = send }
    }

    // MARK: - Loading, seeking and loops (main thread)

    /// Where the playhead is, in seconds.
    var seconds: Double { position / fileSampleRate }
    /// The track's length, in seconds.
    var durationSeconds: Double { Double(frameCount) / fileSampleRate }
    /// A track is loaded.
    var isLoaded: Bool { frameCount > 0 }

    /// A newly loaded track (or `nil`), from the start and paused.
    func setTrack(_ data: PCMData?) {
        lock.withLock {
            pcm = data
            stems = nil
            frameCount = data?.frames ?? 0
            fileSampleRate = data?.sampleRate ?? 44_100
            position = 0
            playing = false
            scratching = false
            loopActive = false
            currentRate = 0
            bend = 0
            jogTurns = 0
            jogSpeed = 0
            reachedEnd = false
        }
    }

    /// Moves the playhead to `seconds`.
    func seek(seconds: Double) {
        lock.withLock {
            position = clampedToTrack(seconds * fileSampleRate)
            if scratching { scratchTarget = position }
        }
    }

    /// Turns the loop on or off, between `start` and `end` (seconds).
    func setLoop(active: Bool, start: Double, end: Double) {
        lock.withLock {
            loopActive = active && end > start
            loopStart = start * fileSampleRate
            loopEnd = end * fileSampleRate
        }
    }

    /// `frame` limited to the track: from its first frame to its last.
    private func clampedToTrack(_ frame: Double) -> Double {
        max(0, min(Double(max(0, frameCount - 1)), frame))
    }

    // MARK: - Jog wheel (called from the MIDI thread)

    /// The jog top touched (`isTouched`) or let go: in vinyl mode a touch holds the
    /// record for scratching.
    func jogTouch(_ isTouched: Bool, vinylMode: Bool) {
        lock.withLock {
            if isTouched && vinylMode {
                scratching = true
                scratchTarget = position
            } else if !isTouched {
                scratching = false
            }
        }
    }

    /// Platter movement while touched: moves the record under the needle.
    func jogScratch(seconds: Double, turns: Double) {
        lock.withLock {
            if scratching {
                scratchTarget = max(0, scratchTarget + seconds * fileSampleRate)
            } else if !playing {
                position = clampedToTrack(position + seconds * fileSampleRate)
            } else {
                jogTurns += turns
            }
        }
    }

    /// Jog ring: bends the tempo while playing, by how fast it turns (as on
    /// CDJs: turning faster bends more, letting go ends it); searches while paused.
    func jogNudge(turns: Double, searchSeconds: Double) {
        lock.withLock {
            if playing {
                jogTurns += turns
            } else {
                position = clampedToTrack(position + searchSeconds * fileSampleRate)
                if scratching { scratchTarget = position }
            }
        }
    }

    // MARK: - Render (audio thread)

    /// Renders the next `bufferLength` frames. `effectsLeft`/`effectsRight` get
    /// the parts that FX Part Select sends to the effects (normally everything);
    /// `dryLeft`/`dryRight` get the rest.
    func render(
        frames bufferLength: Int,
        left effectsLeft: UnsafeMutablePointer<Float>,
        right effectsRight: UnsafeMutablePointer<Float>,
        dryLeft: UnsafeMutablePointer<Float>,
        dryRight: UnsafeMutablePointer<Float>,
    ) {
        lock.lock()
        defer { lock.unlock() }

        dryLeft.update(repeating: 0, count: bufferLength)
        dryRight.update(repeating: 0, count: bufferLength)
        guard let pcm, frameCount > 1 else {
            outputSilence(effectsLeft, effectsRight, count: bufferLength)
            return
        }
        let plan = stemPlan()
        if !playing && !scratching && abs(currentRate) < 1e-6 {
            outputSilence(effectsLeft, effectsRight, count: bufferLength)
            return
        }

        updateJogBend(bufferSeconds: Double(bufferLength) / outputSampleRate)

        let lastFrame = Double(frameCount - 1)
        var stemGainsNow = currentStemGains
        var fxSendNow = currentFXSend
        var bufferPeak: Float = 0
        for frame in 0..<bufferLength {
            updateCurrentRate()
            let sample = sampleAtPosition(
                pcm,
                lastFrame: lastFrame,
                plan: plan,
                stemGains: &stemGainsNow,
                fxSend: &fxSendNow,
            )
            effectsLeft[frame] = sample.effects.left
            effectsRight[frame] = sample.effects.right
            dryLeft[frame] = sample.dry.left
            dryRight[frame] = sample.dry.right
            bufferPeak = max(
                bufferPeak,
                abs(sample.effects.left + sample.dry.left),
                abs(sample.effects.right + sample.dry.right),
            )
            advancePosition(lastFrame: lastFrame)
        }

        // Keep the glides where they got to.
        currentStemGains = plan.mixStems || plan.splitForEffects ? stemGainsNow : stemGains
        if plan.splitForEffects {
            currentFXSend = fxSendNow
        } else if plan.haveStems {
            currentFXSend = fxSend
        }
        peak = max(bufferPeak, peak * 0.85)  // falls back a little each buffer
    }

    /// What a buffer needs from the stems.
    private struct StemPlan {
        /// The stems are loaded and fit the track.
        var haveStems = false
        /// A stem is turned down (or gliding back up), so the stems are mixed.
        var mixStems = false
        /// FX Part Select sends only some stems to the effects.
        var splitForEffects = false
        /// The stems' sample buffers, when they are needed.
        var channels: [UnsafeMutablePointer<Float16>] = []
    }

    /// Works out whether this buffer needs the stems: only when a stem is turned
    /// down or FX Part Select splits the track.
    private func stemPlan() -> StemPlan {
        var plan = StemPlan()
        if let stems, stems.frames == frameCount {
            plan.haveStems = true
            plan.mixStems = !stemGains.isAllOne || !currentStemGains.isAllOne
            plan.splitForEffects = !fxSend.isAllOne || !currentFXSend.isAllOne
            if plan.mixStems || plan.splitForEffects { plan.channels = stems.channels }
        } else {
            // Without stems the whole track gets the effects.
            currentFXSend = StemLevels(all: 1)
        }
        return plan
    }

    /// The track's sample at the playhead, split into the part for the effects
    /// and the dry part (silence outside the track). Moves the stem gains and FX
    /// sends a step toward their targets.
    @inline(__always)
    private func sampleAtPosition(
        _ pcm: PCMData,
        lastFrame: Double,
        plan: StemPlan,
        stemGains stemGainsNow: inout StemLevels,
        fxSend fxSendNow: inout StemLevels,
    ) -> (effects: (left: Float, right: Float), dry: (left: Float, right: Float)) {
        // Stem and FX-send changes glide a little each sample (about 9 ms at
        // 44.1 kHz), so muting a stem never clicks.
        let glideAmount: Float = 0.0025
        guard position >= 0 && position < lastFrame else { return ((0, 0), (0, 0)) }
        let index = Int(position)
        let fraction = Float(position - Double(index))
        let mixLeft = Self.interpolate(pcm.left, at: index, fraction: fraction)
        let mixRight = Self.interpolate(pcm.right, at: index, fraction: fraction)
        if plan.splitForEffects {
            stemGainsNow.glide(toward: stemGains, by: glideAmount)
            fxSendNow.glide(toward: fxSend, by: glideAmount)
            let parts = Self.splitParts(
                plan.channels,
                at: index,
                fraction: fraction,
                mix: (mixLeft, mixRight),
                gains: stemGainsNow,
                fxSend: fxSendNow,
            )
            return ((parts.effects.0, parts.effects.1), (parts.dry.0, parts.dry.1))
        }
        if plan.mixStems {
            stemGainsNow.glide(toward: stemGains, by: glideAmount)
            let mixed = Self.mixParts(
                plan.channels,
                at: index,
                fraction: fraction,
                mix: (mixLeft, mixRight),
                gains: stemGainsNow,
            )
            return ((mixed.0, mixed.1), (0, 0))
        }
        return ((mixLeft, mixRight), (0, 0))
    }

    /// Fills the output with silence and lets the meter fall back.
    private func outputSilence(
        _ left: UnsafeMutablePointer<Float>,
        _ right: UnsafeMutablePointer<Float>,
        count: Int,
    ) {
        left.update(repeating: 0, count: count)
        right.update(repeating: 0, count: count)
        peak *= 0.8
    }

    /// Turns the jog ring's movement since the last buffer into a pitch bend:
    /// the ring's speed, smoothed over about 60 ms so its separate steps become
    /// one even bend, and at most ±90 %.
    private func updateJogBend(bufferSeconds: Double) {
        let speed = jogTurns / max(bufferSeconds, 0.0005)
        jogTurns = 0
        jogSpeed += (speed - jogSpeed) * (1 - exp(-bufferSeconds / 0.06))
        if abs(jogSpeed) < 0.0005 { jogSpeed = 0 }
        bend = max(-0.9, min(0.9, jogSpeed * Self.nudgeSecondsPerTurn))
    }

    /// Moves `currentRate` one sample toward the speed playback should have.
    @inline(__always)
    private func updateCurrentRate() {
        if scratching {
            // Follow the platter, catching up over about 18 ms, up to 10× speed either way.
            let catchUpFrames = 0.018 * outputSampleRate
            let target = max(-10, min(10, (scratchTarget - position) / catchUpFrames))
            currentRate += (target - currentRate) * 0.06
        } else {
            // Speed changes glide over about 6 ms (starting, stopping, bends),
            // like a turntable's motor rather than a click.
            let sourceFramesPerOutputFrame = fileSampleRate / outputSampleRate
            let target = playing ? tempoRate * sourceFramesPerOutputFrame * (1 + bend) : 0
            currentRate += (target - currentRate) * 0.004
        }
    }

    /// Moves the playhead on by one output frame: round the loop, and stopping
    /// at the track's end.
    @inline(__always)
    private func advancePosition(lastFrame: Double) {
        position += currentRate
        if loopActive && currentRate > 0 && position >= loopEnd {
            position -= (loopEnd - loopStart)
        }
        if position < 0 { position = 0 }
        if position >= lastFrame {
            position = lastFrame
            if playing && !scratching {
                playing = false
                reachedEnd = true
            }
        }
    }

    /// Every part separately (drums, bass, vocals and the rest, "other"), each
    /// at its gain, split between the effects and past them by the FX send.
    /// `stemChannels` is StemData's: drums L/R, bass L/R, vocals L/R.
    @inline(__always)
    private static func splitParts(
        _ stemChannels: [UnsafeMutablePointer<Float16>],
        at index: Int,
        fraction: Float,
        mix: (left: Float, right: Float),
        gains: StemLevels,
        fxSend: StemLevels,
    ) -> (effects: (Float, Float), dry: (Float, Float)) {
        let drumsLeft = interpolate(stemChannels[0], at: index, fraction: fraction)
        let drumsRight = interpolate(stemChannels[1], at: index, fraction: fraction)
        let bassLeft = interpolate(stemChannels[2], at: index, fraction: fraction)
        let bassRight = interpolate(stemChannels[3], at: index, fraction: fraction)
        let vocalsLeft = interpolate(stemChannels[4], at: index, fraction: fraction)
        let vocalsRight = interpolate(stemChannels[5], at: index, fraction: fraction)
        let otherLeft = mix.left - drumsLeft - bassLeft - vocalsLeft
        let otherRight = mix.right - drumsRight - bassRight - vocalsRight
        // How loud each part is through the effects, and past them.
        let throughEffects = gains * fxSend
        let pastEffects = gains - throughEffects
        let effects = (
            throughEffects.mix(drums: drumsLeft, bass: bassLeft, other: otherLeft, vocals: vocalsLeft),
            throughEffects.mix(drums: drumsRight, bass: bassRight, other: otherRight, vocals: vocalsRight),
        )
        let dry = (
            pastEffects.mix(drums: drumsLeft, bass: bassLeft, other: otherLeft, vocals: vocalsLeft),
            pastEffects.mix(drums: drumsRight, bass: bassRight, other: otherRight, vocals: vocalsRight),
        )
        return (effects, dry)
    }

    /// The parts at their gains, all through the effects. The mix is other +
    /// drums + bass + vocals, so the mix at the "other" gain, plus each stored
    /// stem at its gain's difference from that, gives every part its own gain.
    @inline(__always)
    private static func mixParts(
        _ stemChannels: [UnsafeMutablePointer<Float16>],
        at index: Int,
        fraction: Float,
        mix: (left: Float, right: Float),
        gains: StemLevels,
    ) -> (Float, Float) {
        let drumsDifference = gains.drums - gains.other
        let bassDifference = gains.bass - gains.other
        let vocalsDifference = gains.vocals - gains.other
        let left =
            gains.other * mix.left
            + drumsDifference * interpolate(stemChannels[0], at: index, fraction: fraction)
            + bassDifference * interpolate(stemChannels[2], at: index, fraction: fraction)
            + vocalsDifference * interpolate(stemChannels[4], at: index, fraction: fraction)
        let right =
            gains.other * mix.right
            + drumsDifference * interpolate(stemChannels[1], at: index, fraction: fraction)
            + bassDifference * interpolate(stemChannels[3], at: index, fraction: fraction)
            + vocalsDifference * interpolate(stemChannels[5], at: index, fraction: fraction)
        return (left, right)
    }

    /// The sample between `index` and `index + 1`, `fraction` of the way along.
    @inline(__always)
    private static func interpolate(
        _ samples: UnsafeMutablePointer<Float>,
        at index: Int,
        fraction: Float,
    ) -> Float {
        samples[index] + (samples[index + 1] - samples[index]) * fraction
    }

    /// The stem sample between `index` and `index + 1`, `fraction` of the way along.
    @inline(__always)
    private static func interpolate(
        _ samples: UnsafeMutablePointer<Float16>,
        at index: Int,
        fraction: Float,
    ) -> Float {
        let start = Float(samples[index])
        return start + (Float(samples[index + 1]) - start) * fraction
    }
}
