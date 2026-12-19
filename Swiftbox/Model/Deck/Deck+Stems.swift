import Foundation

/// Stem separation and the ACTIVE PART buttons.
extension Deck {
    /// The stems are separated and playing.
    var stemsReady: Bool { stemStatus == .ready }

    /// Separates the loaded track into stems, or loads them from the cache.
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
                let data = try await StemService.shared.stems(
                    for: track,
                    pcm: pcm,
                    units: units,
                    cancel: cancel,
                ) { fraction in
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
                    print(
                        "[stems] deck \(self.id + 1): \(track.title) ready in \(String(format: "%.1f", Date().timeIntervalSince(started))) s"
                    )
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

    /// Mutes or unmutes one stem.
    func toggleStem(_ kind: StemKind) {
        setStem(kind, active: !stemActive[kind.rawValue])
    }

    /// Mutes or unmutes one stem; starts separation first if the stems aren't there.
    func setStem(_ kind: StemKind, active: Bool) {
        guard stemsReady else {
            if case .off = stemStatus { separateStems() }
            return
        }
        stemActive[kind.rawValue] = active
        voice.setStemGain(kind, active ? 1 : 0)
    }
}
