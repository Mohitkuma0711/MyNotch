import SwiftUI

/// What the closed island shows in its side wings.
enum ClosedActivity: Equatable {
    case none

    var wingWidth: CGFloat {
        switch self {
        case .none: 0
        }
    }
}

/// Closed state: hardware notch in the middle, optional wings either side.
struct ClosedIslandView: View {
    let model: IslandModel
    let namespace: Namespace.ID

    private var activity: ClosedActivity { .none }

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
        }
    }

    @ViewBuilder private var trailing: some View {
        switch activity {
        case .none: EmptyView()
        }
    }
}
