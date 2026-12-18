import SwiftUI

/// What the closed island shows in its side wings, highest priority first.
enum ClosedActivity: Equatable {
    case none
    case nowPlaying

    var wingWidth: CGFloat {
        switch self {
        case .none: 0
        case .nowPlaying: 34
        }
    }
}

/// Closed state: hardware notch in the middle, optional wings either side.
struct ClosedIslandView: View {
    let model: IslandModel
    let namespace: Namespace.ID
    @Environment(AppSettings.self) private var settings
    @Environment(NowPlayingService.self) private var player

    private var activity: ClosedActivity {
        if settings.showMusicWhenClosed, player.isPlaying, player.hasTrack { return .nowPlaying }
        return .none
    }

    var body: some View {
        HStack(spacing: 0) {
            leading
                .frame(width: model.closedWingWidth, alignment: .leading)
            Color.clear
                .frame(width: model.notchWidth)
            trailing
                .frame(width: model.closedWingWidth, alignment: .trailing)
        }
        .frame(height: model.notchHeight)
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { model.closedWingWidth = activity.wingWidth }
        .onChange(of: activity) { _, new in
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                model.closedWingWidth = new.wingWidth
            }
        }
    }

    @ViewBuilder private var leading: some View {
        switch activity {
        case .none: EmptyView()
        case .nowPlaying: NowPlayingWings.Leading(namespace: namespace)
        }
    }

    @ViewBuilder private var trailing: some View {
        switch activity {
        case .none: EmptyView()
        case .nowPlaying: NowPlayingWings.Trailing(namespace: namespace)
        }
    }
}
