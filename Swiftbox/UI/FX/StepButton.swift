import SwiftUI

/// A small button with an SF Symbol, for stepping a value up or down.
struct StepButton: View {
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .bold))
                .frame(width: 24, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}
