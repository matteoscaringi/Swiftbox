import SwiftUI

/// CUE and PLAY/PAUSE, lit as on the FLX10.
struct TransportButtons: View {
    let deck: Deck
    var size: CGFloat
    @State private var cueHeld = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            // CUE is press-and-hold, so it's a gesture rather than a Button.
            Text("CUE")
                .font(.system(size: size * 0.24, weight: .semibold))
                .foregroundStyle(Color.orange.opacity(deck.isLoaded ? 0.95 : 0.5))
                .frame(width: size, height: size)
                .background(Circle().fill(Color.orange.opacity(cueHeld ? 0.3 : 0.04)))
                .overlay(
                    Circle().strokeBorder(
                        Color.orange.opacity(deck.isLoaded && !deck.isPlaying ? 0.9 : 0.4),
                        lineWidth: 2,
                    )
                )
                .contentShape(Circle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            if !cueHeld {
                                cueHeld = true
                                deck.cueDown()
                            }
                        }
                        .onEnded { _ in
                            cueHeld = false
                            deck.cueUp()
                        }
                )
            Spacer(minLength: 0)
            Button {
                deck.togglePlay()
            } label: {
                Image(systemName: deck.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: size * 0.28, weight: .semibold))
                    .foregroundStyle(Color.green.opacity(deck.isLoaded ? 0.95 : 0.5))
                    .frame(width: size, height: size)
                    .background(Circle().fill(Color.green.opacity(deck.isPlaying ? 0.2 : 0.04)))
                    .overlay(
                        Circle().strokeBorder(Color.green.opacity(deck.isPlaying ? 0.95 : 0.4), lineWidth: 2)
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(PressableStyle())
            Spacer(minLength: 0)
        }
    }
}
