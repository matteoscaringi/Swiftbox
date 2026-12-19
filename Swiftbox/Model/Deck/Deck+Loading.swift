import AppKit

/// Loading a track: decoding its audio, reading its analysis and cues,
/// and drawing its waveform.
extension Deck {
    /// Loads a track: decodes the audio, reads rekordbox's analysis (beat grid,
    /// waveform) and cues, and starts stem separation if it's on. Runs in the
    /// background; the deck shows the track when it's ready.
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
        clearForLoading(track)

        Task.detached(priority: .userInitiated) {
            do {
                let pcm = try PCMData.load(url: url)
                var analysis = track.analysisPath.map { ANLZParser.analysis(forDAT: $0) } ?? TrackAnalysis()
                let waveform =
                    analysis.waveform
                    ?? WaveformData.analyze(
                        left: pcm.left,
                        right: pcm.right,
                        frames: pcm.frames,
                        sampleRate: pcm.sampleRate,
                    )
                analysis.waveform = waveform
                let images = WaveformRenderer.render(waveform, style: style)
                let artwork = track.artworkPath.flatMap { NSImage(contentsOfFile: $0) }
                let result = analysis
                await MainActor.run {
                    guard self.loadToken == token else { return }
                    self.finishLoading(
                        pcm: pcm,
                        analysis: result,
                        images: images,
                        artwork: artwork,
                        cues: cues,
                    )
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

    /// Empties the deck for `track`, which is loading: everything about the old
    /// track goes (its audio, analysis, cues, loop, sync and stems).
    private func clearForLoading(_ track: Track) {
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
    }

    /// Puts a decoded track on the deck, on the main actor, once loading is done.
    private func finishLoading(
        pcm: PCMData,
        analysis: TrackAnalysis,
        images: WaveformImages,
        artwork: NSImage?,
        cues: [CuePoint],
    ) {
        voice.setTrack(pcm)
        loadedPCM = pcm
        self.analysis = analysis
        self.waveform = analysis.waveform
        self.images = images
        self.artwork = artwork
        for cue in cues {
            switch cue.kind {
            case .hot(let slot) where slot >= 0 && slot < 8:
                hotCues[slot] = HotCue(
                    time: cue.time,
                    color: RekordboxPalette.hotCueColor(slot: slot, colorIndex: cue.colorIndex),
                    loopEnd: cue.loopEnd,
                    darkText: RekordboxPalette.prefersDarkText(colorIndex: cue.colorIndex),
                )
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

    /// Draws the waveform again in another style (RGB or 3-Band).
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
}
