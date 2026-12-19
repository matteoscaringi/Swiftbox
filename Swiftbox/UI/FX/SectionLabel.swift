import SwiftUI

/// A small capitalised heading in the FX bar.
struct SectionLabel: View {
    let text: String
    /// A label showing `text`.
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .heavy))
            .tracking(0.8)
            .foregroundStyle(.secondary)
            .fixedSize()
            .rotationEffect(.degrees(-90))
            .frame(width: 12)
    }
}
