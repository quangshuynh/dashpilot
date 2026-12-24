import Foundation

/// How long delivered deliveries took, from accepting each one to recording it
/// delivered, as a distribution rather than a total.
///
/// ## One delivery at a time, never summed
///
/// Stacked deliveries overlap, so their durations are never added together:
/// two orders carried side by side for 30 minutes are two 30-minute
/// deliveries, not an hour of delivery time. A shift's delivery active time is
/// the union of its deliveries and stays the figure every time total uses. This
/// type answers a different question, "how long does one delivery take", and
/// counts each delivered delivery once.
///
/// ## Delivered only
///
/// A cancelled delivery is left out, for the reason
/// ``DeliveryLifecycleRecord/completedDuration`` gives: it ended without being
/// delivered, so its length is not a delivery duration. A delivered row whose
/// recorded delivery precedes its acceptance is excluded rather than clamped to
/// zero, because a distribution counts samples and a zero nobody recorded would
/// be one. The lifecycle refuses such a row, so this only guards a store that
/// somehow holds one.
///
/// ## Coverage
///
/// The eligible records are the delivered deliveries; the contributing ones are
/// those with a usable duration. On data the app wrote the two are equal.
nonisolated struct DeliveryDurationDistribution: Equatable, Sendable {
    /// One range of durations and how many deliveries fell in it.
    nonisolated struct Bin: Equatable, Sendable, Identifiable {
        /// The inclusive lower bound, in whole minutes.
        let lowerMinutes: Int
        /// The exclusive upper bound, in whole minutes, or `nil` for the last,
        /// open-ended range.
        let upperMinutes: Int?
        /// Delivered deliveries whose duration falls in the range.
        let count: Int

        var id: Int { lowerMinutes }

        /// The range as the interface prints it. Each range includes its lower
        /// bound and stops short of its upper one, and says so, because a
        /// delivery of exactly 30 minutes must have one home.
        var title: String {
            switch (lowerMinutes, upperMinutes) {
            case (0, let upper?): "Under \(upper) min"
            case (let lower, let upper?): "\(lower) to under \(upper) min"
            case (let lower, nil): "\(lower) min or longer"
            }
        }

        /// The same range for VoiceOver, with the unit spelled out.
        var spokenTitle: String {
            switch (lowerMinutes, upperMinutes) {
            case (0, let upper?): "under \(upper) minutes"
            case (let lower, let upper?): "\(lower) to under \(upper) minutes"
            case (let lower, nil): "\(lower) minutes or longer"
            }
        }

        func contains(_ duration: TimeInterval) -> Bool {
            let minutes = duration / 60
            guard minutes >= Double(lowerMinutes) else { return false }
            guard let upperMinutes else { return true }
            return minutes < Double(upperMinutes)
        }
    }

    /// The lower bounds of the ranges, in minutes. The last range is open.
    static let binLowerBounds = [0, 15, 30, 45, 60]

    /// Delivered deliveries in the period: what the distribution could have
    /// described.
    let deliveredCount: Int

    /// Every usable duration, in seconds, shortest first.
    let durations: [TimeInterval]

    init(durations: [TimeInterval], deliveredCount: Int) {
        let usable = durations.filter { $0.isFinite && $0 >= 0 }.sorted()
        self.durations = usable
        // A caller cannot report fewer delivered deliveries than it measured.
        self.deliveredCount = max(deliveredCount, usable.count)
    }

    /// Nothing delivered, or nothing read.
    static let none = DeliveryDurationDistribution(durations: [], deliveredCount: 0)

    /// Whether any delivered delivery has a usable duration.
    var isAvailable: Bool { !durations.isEmpty }

    /// How many delivered deliveries the figures below describe.
    var coverage: MetricCoverage {
        MetricCoverage(contributingCount: durations.count, eligibleCount: deliveredCount)
    }

    /// The middle duration, by the one median rule the app uses for waits.
    var median: TimeInterval? { PickupWaitCalculator.median(of: durations) }

    var shortest: TimeInterval? { durations.first }
    var longest: TimeInterval? { durations.last }

    /// Every range, empty ones included, so a chart and its text alternative
    /// always show the same five rows.
    var bins: [Bin] {
        let bounds = Self.binLowerBounds
        return bounds.enumerated().map { index, lower in
            let upper = index + 1 < bounds.count ? bounds[index + 1] : nil
            let probe = Bin(lowerMinutes: lower, upperMinutes: upper, count: 0)
            return Bin(lowerMinutes: lower, upperMinutes: upper, count: durations.filter(probe.contains).count)
        }
    }

    /// The duration one recorded delivery contributes, or `nil`.
    ///
    /// Only a delivery in the delivered state contributes, and only when its
    /// delivery does not precede its acceptance. Taking the derived state as an
    /// input keeps the terminal-state rule in ``DeliveryLifecycleRecord``.
    static func sample(state: DeliveryState, acceptedAt: Date, deliveredAt: Date?) -> TimeInterval? {
        guard state == .delivered, let deliveredAt, deliveredAt >= acceptedAt else { return nil }
        return deliveredAt.timeIntervalSince(acceptedAt)
    }
}

// MARK: Wording

nonisolated extension DeliveryDurationDistribution {
    /// `"Median 24 min across 42 of 42 delivered deliveries"`, or `nil` when
    /// there is nothing to describe.
    var medianStatement: String? {
        guard let median else { return nil }
        return "Median \(DurationText.short(median))"
    }

    /// The basis line: `"42 of 42 delivered deliveries"`.
    var coverageStatement: String {
        coverage.statement(noun: "delivered delivery", pluralNoun: "delivered deliveries")
    }

    /// `"Shortest 9 min · longest 1 hr 12 min"`.
    var rangeStatement: String? {
        guard let shortest, let longest else { return nil }
        return "Shortest \(DurationText.short(shortest)) · longest \(DurationText.short(longest))"
    }

    /// What VoiceOver hears for the whole distribution.
    var spokenStatement: String {
        guard let median, let shortest, let longest else {
            return deliveredCount == 0
                ? "No delivered deliveries in this period."
                : "No delivered delivery has a usable duration."
        }
        return "Median delivery duration, \(DurationText.spoken(median)), \(coverage.spokenStatement(noun: "delivered delivery", pluralNoun: "delivered deliveries")). Shortest \(DurationText.spoken(shortest)), longest \(DurationText.spoken(longest))."
    }
}
