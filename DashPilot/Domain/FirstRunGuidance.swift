import Foundation

/// What an empty screen tells a driver who has not completed a shift yet.
///
/// An empty week means something different to a new driver than to one whose
/// week is merely quiet so far: the first needs to know where figures will come
/// from, the second only that this period holds nothing. The only signal is
/// whether any completed shift exists; nothing is predicted, no sample record
/// is shown and no figure is changed. Each notice names what the screen shows
/// once there is something to show, and stops there: DashPilot never suggests
/// when or where to work.
nonisolated enum FirstRunGuidance {
    enum Screen: CaseIterable, Sendable {
        case home, history, money, insights, periodSummary
    }

    struct Notice: Equatable, Sendable {
        let title: String
        let message: String
    }

    static let title = "No completed shifts yet"

    static func notice(for screen: Screen) -> Notice {
        let message = switch screen {
        case .home:
            "Start a shift when you begin working. When you end it, this week's recorded earnings, working time and gross per working hour appear here."
        case .history:
            "A shift appears here once you end it."
        case .money:
            "When you end your first shift, its recorded earnings and working time appear here for the period you choose. Expenses you add appear on the date they happened."
        case .insights:
            "Insights compares your recorded weeks side by side. It fills in as you complete shifts and add expenses."
        case .periodSummary:
            "A completed shift is counted in the day, week and month it started."
        }
        return Notice(title: title, message: message)
    }

    /// For a driver with completed shifts whose chosen period holds none.
    static let otherPeriodSuggestion = "Choose another period to see other records."
}
