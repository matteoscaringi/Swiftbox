import SwiftUI

/// Deep, softly lit background so the Liquid Glass panels have something to refract.
struct Backdrop: View {
    var body: some View {
        LinearGradient(
            colors: [Color(white: 0.085), Color(white: 0.045)],
            startPoint: .top,
            endPoint: .bottom,
        )
        .ignoresSafeArea()
    }
}
