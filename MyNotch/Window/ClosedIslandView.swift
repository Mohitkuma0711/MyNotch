import SwiftUI

/// What the closed island shows in its side wings, highest priority first.
enum ClosedActivity: Equatable {
    case none
    case live(LiveEvent)
    case countdown
    case focus
    case nowPlaying

    var wingWidth: CGFloat {
        switch self {
        case .none: 0
        case .live: 46
        case .countdown, .focus: 50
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
    @Environment(ActivityCenter.self) private var activities
    @Environment(TimerService.self) private var timer
    @Environment(FocusService.self) private var focus

    private var activity: ClosedActivity {
        if let event = activities.current { return .live(event) }
        if timer.isActive { return .countdown }
        if focus.isRunning { return .focus }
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
        case .live(let event): LiveEventWings.Leading(event: event)
        case .countdown: CountdownWings.Leading(symbol: "timer", tint: .orange)
        case .focus: CountdownWings.Leading(symbol: focus.phase.symbol, tint: focus.phase.tint)
        case .nowPlaying: NowPlayingWings.Leading(namespace: namespace)
        }
    }

    @ViewBuilder private var trailing: some View {
        switch activity {
        case .none: EmptyView()
        case .live(let event): LiveEventWings.Trailing(event: event)
        case .countdown: CountdownWings.Trailing(remaining: { timer.remaining() }, tint: .orange)
        case .focus: CountdownWings.Trailing(remaining: { focus.remaining() }, tint: focus.phase.tint)
        case .nowPlaying: NowPlayingWings.Trailing(namespace: namespace)
        }
    }
}
