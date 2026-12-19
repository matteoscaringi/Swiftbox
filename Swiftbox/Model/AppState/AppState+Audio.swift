import Foundation

/// Audio devices, starting the audio engine, routing and the mixer state the
/// audio thread reads.
extension AppState {
    // MARK: - Audio

    /// Reads the list of audio output devices again.
    func refreshDevices() {
        devices = AudioDevices.outputDevices()
    }

    /// Called when an audio device appears or goes away. Restarts the audio when
    /// the device in use went away, the preferred device came back, or an FLX10
    /// was plugged in.
    func devicesChanged() {
        let previous = currentDevice
        refreshDevices()
        let preferredAvailable = devices.contains { $0.uid == settings.preferredDeviceUID }
        let flxArrived = devices.contains { $0.isFLX10 } && previous?.isFLX10 != true
        if previous == nil || !devices.contains(where: { $0.uid == previous?.uid })
            || preferredAvailable && previous?.uid != settings.preferredDeviceUID || flxArrived
        {
            startAudio()
        }
    }

    /// Makes `device` the preferred output and switches to it.
    func selectDevice(_ device: AudioDevice) {
        settings.preferredDeviceUID = device.uid
        startAudio()
    }

    /// Starts the audio engine on the best available device: the preferred one,
    /// else an FLX10, else the system default, else any.
    func startAudio() {
        let device =
            devices.first { $0.uid == settings.preferredDeviceUID }
            ?? devices.first { $0.isFLX10 }
            ?? devices.first { $0.id == AudioDevices.defaultOutputID() }
            ?? devices.first
        guard let device else {
            audioError = "No audio output device found."
            return
        }
        let wasPlaying = decks.map(\.isPlaying)
        for deck in decks { deck.pause() }
        do {
            try audio.start(device: device, bufferFrames: UInt32(settings.bufferFrames))
            currentDevice = device
            audioError = nil
            for (deck, chain) in zip(decks, audio.chains) { deck.chain = chain }
            configureRouting()
            for (deck, playing) in zip(decks, wasPlaying) where playing { deck.play() }
        } catch {
            audioError = "\(device.name): \(error.localizedDescription)"
        }
    }

    /// Swiftbox always mixes the decks itself. The FLX10's USB audio has only
    /// MASTER (outputs 1-2) and PHONES (3-4), as rekordbox uses it: the faders,
    /// EQ, TRIM and crossfader are MIDI controls that Swiftbox applies. On a
    /// device with only two outputs, the headphones share 1-2.
    func configureRouting() {
        let channels = currentDevice?.outputChannels ?? 2
        audio.mix.masterChannel = 0
        audio.mix.cueChannel = channels >= 4 ? 2 : 0
        audio.mix.hardwareMonitor = hardwareMonitoring
    }

    /// Sends each channel's gain (TRIM × fader × crossfader), cue and the master
    /// and headphone settings to the audio thread.
    func updateMixer() {
        let mix = audio.mix
        for deck in decks {
            // Constant-power crossfader curve, flat (×1) up to the centre.
            let crossfaderGain: Double
            switch deck.crossfaderAssign {
            case .thru: crossfaderGain = 1
            case .sideA: crossfaderGain = min(1, sqrt(2) * cos(crossfader * .pi / 2))
            case .sideB: crossfaderGain = min(1, sqrt(2) * sin(crossfader * .pi / 2))
            }
            let visible = deck.id < settings.deckCount || deck.isPlaying
            let trim = deck.trimGain
            // The fader is squared: a gentle curve at the top, a fast one at the bottom.
            mix.deckGain[deck.id] = visible ? trim * Float(deck.fader * deck.fader * crossfaderGain) : 0
            // On air: the fader above 2 % and the crossfader above 5 % open on its side.
            let onAir = deck.isLoaded && deck.fader > 0.02 && crossfaderGain > 0.05
            if deck.onAir != onAir { deck.onAir = onAir }
            mix.deckCueGain[deck.id] = trim
            mix.deckCue[deck.id] = deck.headphoneCue
        }
        mix.masterGain = Float(masterVolume * masterVolume)
        mix.headphoneMix = Float(headphoneMix)
        mix.masterCue = masterCue
    }
}
