/// The five meters' peaks for one buffer (decks 1–4, then the master), kept in
/// a tuple so the audio thread doesn't allocate.
struct MeterPeaks {
    /// The master's meter, after the four decks'.
    static let master = 4

    /// The peaks, linear (1 = 0 dBFS).
    private var values: (Float, Float, Float, Float, Float) = (0, 0, 0, 0, 0)

    /// Meter `meter`'s peak: 0–3 the decks, 4 (`master`) the master.
    subscript(meter: Int) -> Float {
        get {
            switch meter {
            case 0: return values.0
            case 1: return values.1
            case 2: return values.2
            case 3: return values.3
            default: return values.4
            }
        }
        set {
            switch meter {
            case 0: values.0 = newValue
            case 1: values.1 = newValue
            case 2: values.2 = newValue
            case 3: values.3 = newValue
            default: values.4 = newValue
            }
        }
    }
}
