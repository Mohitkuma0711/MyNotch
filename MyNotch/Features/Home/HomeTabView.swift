import SwiftUI

/// Home: Now Playing on the left, a glanceable sidebar on the right.
struct HomeTabView: View {
    let namespace: Namespace.ID

    var body: some View {
        HStack(spacing: 14) {
            NowPlayingCard(namespace: namespace)
                .frame(maxWidth: .infinity)
            Divider()
                .overlay(Color.white.opacity(0.08))
            HomeSidebar()
                .frame(width: 168)
        }
    }
}

struct HomeSidebar: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                TimelineView(.everyMinute) { context in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(context.date.formatted(.dateTime.weekday(.wide)))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.orange)
                        Text(context.date.formatted(.dateTime.day().month(.abbreviated)))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                Spacer(minLength: 4)
                WeatherBadge()
            }
            NextEventCard()
            Spacer(minLength: 0)
            BatteryRow()
            QuickTimerRow()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
