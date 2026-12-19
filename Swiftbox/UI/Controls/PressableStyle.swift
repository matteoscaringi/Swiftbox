import SwiftUI

/// A plain button that brightens a little while pressed.
struct PressableStyle: ButtonStyle {
    /// The label, brightened while pressed.
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? 0.12 : 0)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}
