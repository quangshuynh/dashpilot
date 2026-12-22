import Foundation

/// The figure a work-patterns chart and its rows compare across groups.
///
/// Every value is read from a group's ``PeriodMetrics``, so a figure here is
/// the same figure, with the same coverage, as the period's own. A group with
/// no completed shift has no figure at all rather than a zero: a weekday nobody
/// worked did not earn nothing, it holds no record.
nonisolated enum WorkingPatternMetric: String, CaseIterable, Identifiable, Sendable {
    case grossPerWorkingHour
    case recordedGross
    case workingTime
    case completedShifts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .grossPerWorkingHour: "Gross per working hour"
        case .recordedGross: "Recorded gross"
        case .workingTime: "Working time"
        case .completedShifts: "Completed shifts"
        }
    }

    /// The figure for a chart, or `nil` where the group holds no completed
    /// shift or the figure was not recorded. Chart geometry only: the rows
    /// state every authoritative amount from `Money`.
    func chartValue(_ metrics: PeriodMetrics) -> Double? {
        guard metrics.completedShiftCount > 0 else { return nil }
        switch self {
        case .grossPerWorkingHour: return metrics.grossPerWorkingHour.amount.map(Self.chartDouble)
        case .recordedGross: return metrics.recordedGrossEarnings.map(Self.chartDouble)
        case .workingTime: return metrics.workingDuration.map { $0 / 3_600 }
        case .completedShifts: return Double(metrics.completedShiftCount)
        }
    }

    /// Whether the group's figure stands on fewer of its shifts than it holds.
    func isPartial(_ metrics: PeriodMetrics) -> Bool {
        guard metrics.completedShiftCount > 0 else { return false }
        switch self {
        case .grossPerWorkingHour:
            return metrics.grossPerWorkingHour.amount != nil && !metrics.grossPerWorkingHour.coverage.isComplete
        case .recordedGross:
            return metrics.recordedGrossEarnings != nil && !metrics.earningsCoverage.isComplete
        case .workingTime:
            return metrics.workingDuration != nil && !metrics.workingCoverage.isComplete
        case .completedShifts:
            return false
        }
    }

    /// The figure as the row writes it, and whether it is a figure at all or
    /// the words standing in for one.
    func value(_ metrics: PeriodMetrics, locale: Locale) -> (text: String, isFigure: Bool) {
        guard metrics.completedShiftCount > 0 else { return ("No completed shifts", false) }
        switch self {
        case .grossPerWorkingHour:
            return metrics.grossPerWorkingHour.amount.map { ($0.formatted(locale: locale), true) } ?? ("Not available", false)
        case .recordedGross:
            return metrics.recordedGrossEarnings.map { ($0.formatted(locale: locale), true) } ?? ("Not recorded", false)
        case .workingTime:
            return metrics.workingDuration.map { (DurationText.short($0), true) } ?? ("Not recorded", false)
        case .completedShifts:
            return ("\(metrics.completedShiftCount)", true)
        }
    }

    /// What stands behind the figure: `"3 of 4 shifts with both earnings and
    /// working time"`, or `nil` for a group with no completed shift.
    func basis(_ metrics: PeriodMetrics) -> String? {
        guard metrics.completedShiftCount > 0 else { return nil }
        let shifts = metrics.completedShiftCount == 1 ? "1 completed shift" : "\(metrics.completedShiftCount) completed shifts"
        switch self {
        case .grossPerWorkingHour:
            let kind = PeriodRateKind.perWorkingHour
            return metrics.grossPerWorkingHour.coverage.statement(noun: kind.basisNoun, pluralNoun: kind.basisPluralNoun)
        case .recordedGross:
            return "\(metrics.earningsCoverage.statement()) with an amount recorded"
        case .workingTime:
            return "\(metrics.workingCoverage.statement()) with working time"
        case .completedShifts:
            return metrics.workingDuration.map { "\(shifts) · \(DurationText.short($0)) working" } ?? shifts
        }
    }

    /// One sentence for VoiceOver, naming the group, the figure and its basis.
    func spokenStatement(group: String, metrics: PeriodMetrics, locale: Locale) -> String {
        guard metrics.completedShiftCount > 0 else { return "\(group), no completed shifts." }
        let shifts = metrics.completedShiftCount == 1 ? "1 completed shift" : "\(metrics.completedShiftCount) completed shifts"
        switch self {
        case .grossPerWorkingHour:
            guard metrics.grossPerWorkingHour.amount != nil else {
                return "\(group), no gross earnings per working hour. None of its \(shifts) has both a recorded amount and working time."
            }
            return "\(group), \(metrics.spokenRateStatement(.perWorkingHour, locale: locale)) \(shifts)."
        case .recordedGross:
            guard let amount = metrics.recordedGrossEarnings else {
                return "\(group), no recorded gross earnings on \(shifts)."
            }
            return "\(group), recorded gross \(amount.formatted(locale: locale)), \(metrics.earningsCoverage.spokenStatement())."
        case .workingTime:
            guard let working = metrics.workingDuration else { return "\(group), no recorded working time on \(shifts)." }
            return "\(group), working time \(DurationText.spoken(working)), \(metrics.workingCoverage.spokenStatement())."
        case .completedShifts:
            return "\(group), \(shifts)."
        }
    }

    private static func chartDouble(_ money: Money) -> Double { NSDecimalNumber(decimal: money.amount).doubleValue }
}

// MARK: Highlight wording

nonisolated extension WorkingPatternHighlight {
    /// `"Friday recorded the highest gross per working hour: $31.20, based on
    /// 3 of 3 shifts with both earnings and working time."`
    func statement(calendar: Calendar, locale: Locale) -> String {
        let name = group.key.title(calendar: calendar, locale: locale)
        let amount = rate.amount?.formatted(locale: locale) ?? ""
        let basis = rate.coverage.statement(noun: kind.basisNoun, pluralNoun: kind.basisPluralNoun)
        return "\(name) recorded the highest \(kind.spokenTitle): \(amount), based on \(basis)."
    }

    /// What keeps the observation from being read as advice.
    static let caution = "From your records in this period. Not a prediction of what any day or time will pay."

    /// Why no group is named, for a period that holds completed shifts.
    static func unavailableExplanation(_ dimension: WorkingPatternDimension) -> String {
        let groups = dimension == .weekday ? "days" : "start times"
        return "No highest rate is named. That needs at least two \(groups) with two or more shifts that recorded both earnings and working time, and no tie."
    }
}

// MARK: Screen wording

nonisolated extension WorkingPatterns {
    /// `"12 completed shifts, each counted on the day and at the time it started."`
    var basisStatement: String {
        let count = overall.completedShiftCount
        let shifts = count == 1 ? "1 completed shift" : "\(count) completed shifts"
        return "\(shifts), each counted on the day and at the time it started."
    }

    /// The sentences that keep every figure on this screen honest.
    static let methodNotes = [
        "A shift counts on the day and in the part of the day it started, even when it ran past midnight.",
        "Gross is recorded once per shift, so it is never split across the hours a shift covered.",
        "Each rate divides recorded gross by working time over the shifts that have both, so a group's rate is not an average of shift rates.",
        "Expenses are not grouped. An expense has its own date and belongs to no shift.",
        "Nothing here predicts future earnings or recommends when to work."
    ]

    /// The note under the delivery durations.
    static let durationNote = "Each delivered delivery counts once, from accepting it to marking it delivered. Stacked deliveries overlap, so their durations are never added together. Cancelled deliveries are not included."
}
