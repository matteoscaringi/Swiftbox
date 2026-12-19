import SwiftUI

/// The library browser: playlists in the sidebar and the track list.
struct BrowserView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        HStack(spacing: 0) {
            PlaylistSidebar()
                .frame(width: 250)
            Divider().opacity(0.4)
            VStack(spacing: 0) {
                BrowserHeader()
                TrackTable()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }
}
