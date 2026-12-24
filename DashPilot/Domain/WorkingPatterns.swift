import Foundation

/// The part of the day a shift started in.
///
/// ## Grouped by start, like every period
///
/// A shift belongs wholly to the reporting period containing its `startedAt`,
/// and a shift is grouped here by the same instant: an evening shift that runs
/// past midnight is an evening shift. Its earnings are never spread across the
/// hours it covered, because DashPilot records one gross amount per shift and
/// dividing it by the clock would invent an allocation the driver never
/// recorded. The interface therefore says "started", every time.
///
/// ## Hours, in the reporting calendar
///
/// The hour comes from the calendar the period was built in, so a shift is
/// grouped by the local time the device shows now. DashPilot stores instants,
/// not the time zone a shift was worked in; a shift recorded while travelling
/// is grouped by the current zone, exactly as its day is.
nonisolated enum ShiftStartDaypart: String, CaseIterable, Sendable, Hashable, Identifiable {
    case morning
    case midday
    case afternoon
    case evening
    case lateNight

    var id: String { rawValue }

    /// The first hour of the part, on a 24-hour clock.
    var startHour: Int {
        switch self {
        case .morning: 5
        case .midday: 11
        case .afternoon: 14
        case .evening: 17
        case .lateNight: 21
        }
    }

    /// The first hour after the part. Late night runs past midnight to 5:00.
    var endHour: Int {
        switch self {
        case .morning: 11
        case .midday: 14
        case .afternoon: 17
        case .evening: 21
        case .lateNight: 5
        }
    }

    /// The part containing an hour of the day, `0...23`. Every hour has
    /// exactly one part.
    init(hour: Int) {
        switch hour {
        case 5..<11: self = .morning
        case 11..<14: self = .midday
        case 14..<17: self = .afternoon
        case 17..<21: self = .evening
        default: self = .lateNight
        }
    }

    /// The part `date` falls in, read in `calendar`'s time zone.
    init(of date: Date, calendar: Calendar) {
        self.init(hour: calendar.component(.hour, from: date))
    }

    var title: String {
        switch self {
        case .morning: "Morning"
        case .midday: "Midday"
        case .afternoon: "Afternoon"
        case .evening: "Evening"
        case .lateNight: "Late night"
        }
    }

    /// The clock times the part covers, in the driver's own time format:
    /// `"5:00 AM to 10:59 AM"`. Written to the last minute rather than to the
    /// next part's first hour, so no boundary reads as belonging to two parts.
    func hoursStatement(calendar: Calendar, locale: Locale) -> String {
        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale,
                                     calendar: calendar, timeZone: calendar.timeZone)
        // A fixed day with no clock change, so every hour exists exactly once.
        func time(_ hour: Int, _ minute: Int) -> String {
            let components = DateComponents(year: 2001, month: 1, day: 10, hour: hour, minute: minute)
            return calendar.date(from: components).map { $0.formatted(style) } ?? "\(hour):\(minute)"
        }
        let lastHour = (endHour + 23) % 24
        return "\(time(startHour, 0)) to \(time(lastHour, 59))"
    }
}

/// Which way a period's shifts are grouped.
nonisolated enum WorkingPatternDimension: String, CaseIterable, Sendable, Hashable, Identifiable {
    case weekday
    case startTime

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weekday: "By day of week"
        case .startTime: "By start time"
        }
    }

    /// The group noun, for sentences: "day", "start time".
    var groupNoun: String {
        switch self {
        case .weekday: "day"
        case .startTime: "start time"
        }
    }
}

/// One group's identity: a weekday, or a part of the day.
nonisolated enum WorkingPatternKey: Hashable, Sendable {
    /// A `Calendar` weekday, `1...7`, where 1 is Sunday in the Gregorian calendar.
    case weekday(Int)
    case startTime(ShiftStartDaypart)

    var dimension: WorkingPatternDimension {
        switch self {
        case .weekday: .weekday
        case .startTime: .startTime
        }
    }

    /// The group's name: `"Friday"`, `"Evening"`.
    func title(calendar: Calendar, locale: Locale) -> String {
        switch self {
        case let .weekday(weekday):
            var calendar = calendar
            calendar.locale = locale
            let symbols = calendar.standaloneWeekdaySymbols
            return symbols.indices.contains(weekday - 1) ? symbols[weekday - 1] : "Day \(weekday)"
        case let .startTime(part):
            return part.title
        }
    }

    /// A short name for a chart axis: `"Fri"`, `"Evening"`.
    func shortTitle(calendar: Calendar, locale: Locale) -> String {
        switch self {
        case let .weekday(weekday):
            var calendar = calendar
            calendar.locale = locale
            let symbols = calendar.shortStandaloneWeekdaySymbols
            return symbols.indices.contains(weekday - 1) ? symbols[weekday - 1] : "\(weekday)"
        case let .startTime(part):
            return part == .lateNight ? "Late" : part.title
        }
    }

    /// How a shift came to be in this group: `"started on Friday"`,
    /// `"started 5:00 PM to 8:59 PM"`.
    func membershipStatement(calendar: Calendar, locale: Locale) -> String {
        switch self {
        case .weekday:
            "started on \(title(calendar: calendar, locale: locale))"
        case let .startTime(part):
            "started \(part.hoursStatement(calendar: calendar, locale: locale))"
        }
    }
}

/// One group of a period's completed shifts and what they recorded.
///
/// The figures come from ``PeriodMetricsCalculator`` over the group's shifts,
/// so every total, coverage count and rate means exactly what the same figure
/// means for the whole period. No expense is attributed to a group: an expense
/// has its own date and no shift, and dividing costs by weekday or by start
/// time would put each one beside work it may not have paid for.
nonisolated struct WorkingPatternGroup: Equatable, Sendable, Identifiable {
    let key: WorkingPatternKey
    let metrics: PeriodMetrics

    var id: WorkingPatternKey { key }

    /// Whether any completed shift in the period belongs to the group.
    var hasShifts: Bool { metrics.completedShiftCount > 0 }
}

/// The group with the highest recorded rate, where the records can carry the
/// comparison.
///
/// ## A historical observation, never advice
///
/// "Fridays recorded the highest gross per working hour" says what the driver's
/// own entries show for the selected period. It does not say Fridays will pay
/// more, and the interface never words it as a recommendation.
///
/// ## Evidence first
///
/// A group qualifies only when at least ``minimumContributingShifts`` of its
/// shifts contributed to the rate, and a highlight needs at least two
/// qualifying groups: one shift is an anecdote, and a group compared with
/// nothing is not the highest of anything. A tie for the highest rate names no
/// group, because choosing one would be arbitrary.
nonisolated struct WorkingPatternHighlight: Equatable, Sendable {
    static let minimumContributingShifts = 2

    let group: WorkingPatternGroup
    let kind: PeriodRateKind
    /// How many groups had enough shifts to be compared.
    let comparedGroupCount: Int

    var rate: PeriodRate { group.metrics.rate(kind) }

    /// The highest qualifying rate among `groups`, or `nil` when the records
    /// cannot carry the claim.
    static func highest(_ kind: PeriodRateKind, among groups: [WorkingPatternGroup]) -> WorkingPatternHighlight? {
        let qualifying = groups.filter { group in
            let rate = group.metrics.rate(kind)
            return rate.amount != nil && rate.coverage.contributingCount >= minimumContributingShifts
        }
        guard qualifying.count >= 2 else { return nil }
        let ranked = qualifying.sorted { lhs, rhs in
            (lhs.metrics.rate(kind).amount ?? .zero) > (rhs.metrics.rate(kind).amount ?? .zero)
        }
        guard let first = ranked.first, let firstAmount = first.metrics.rate(kind).amount else { return nil }
        if ranked.count > 1, ranked[1].metrics.rate(kind).amount == firstAmount { return nil }
        return WorkingPatternHighlight(group: first, kind: kind, comparedGroupCount: qualifying.count)
    }
}

/// A period's completed shifts grouped by the weekday and the part of the day
/// they started in, with how long its delivered deliveries took.
///
/// ## Reconciles with the period
///
/// The groups of each dimension partition the period's completed shifts: every
/// shift is in exactly one weekday and exactly one start time. Shift counts,
/// recorded gross, working time and recorded mileage therefore add back up to
/// ``overall``, which is the period's own figure from the same records. Rates
/// do not add up and are never averaged; each group's rate is its own paired
/// `sum(numerator) / sum(denominator)`.
nonisolated struct WorkingPatterns: Equatable, Sendable {
    let period: ReportingPeriod

    /// The period's figures over every completed shift it holds.
    let overall: PeriodMetrics

    /// Seven groups, Monday first, including days nobody worked.
    let weekdays: [WorkingPatternGroup]

    /// Five groups, morning first, including parts nobody started in.
    let startTimes: [WorkingPatternGroup]

    func groups(_ dimension: WorkingPatternDimension) -> [WorkingPatternGroup] {
        switch dimension {
        case .weekday: weekdays
        case .startTime: startTimes
        }
    }

    /// The highest gross per working hour by `dimension`, when the evidence
    /// allows one. See ``WorkingPatternHighlight``.
    func highlight(_ dimension: WorkingPatternDimension, kind: PeriodRateKind = .perWorkingHour) -> WorkingPatternHighlight? {
        WorkingPatternHighlight.highest(kind, among: groups(dimension))
    }

    /// Whether the period holds a completed shift at all.
    var hasShifts: Bool { !overall.isEmpty }

    /// How long delivered deliveries took across the whole period.
    var deliveryDurations: DeliveryDurationDistribution { overall.deliveryDurations }
}

nonisolated enum WorkingPatternsBuilder {
    /// Weekday order: Monday through Sunday, the reporting week every
    /// workspace uses, whatever the locale's first weekday.
    static let weekdayOrder = [2, 3, 4, 5, 6, 7, 1]

    /// Groups `shifts` by weekday and start time and summarises each group.
    ///
    /// - Parameters:
    ///   - shifts: candidate records in any order. Only completed shifts that
    ///     started inside `period` are grouped, by the rule every period uses.
    ///   - period: the selected period.
    ///   - calendar: the calendar whose weekdays and hours group the shifts.
    static func build(
        shifts: [PeriodShiftRecord],
        in period: ReportingPeriod,
        calendar: Calendar
    ) throws -> WorkingPatterns {
        let members = shifts.filter { $0.isCompleted && period.contains($0.startedAt) }
        var byWeekday: [Int: [PeriodShiftRecord]] = [:]
        var byStartTime: [ShiftStartDaypart: [PeriodShiftRecord]] = [:]
        for shift in members {
            try Task.checkCancellation()
            byWeekday[calendar.component(.weekday, from: shift.startedAt), default: []].append(shift)
            byStartTime[ShiftStartDaypart(of: shift.startedAt, calendar: calendar), default: []].append(shift)
        }

        let calculator = PeriodMetricsCalculator()
        let weekdays = weekdayOrder.map { weekday in
            WorkingPatternGroup(key: .weekday(weekday),
                                metrics: calculator.metrics(of: byWeekday[weekday] ?? [], in: period))
        }
        let startTimes = ShiftStartDaypart.allCases.map { part in
            WorkingPatternGroup(key: .startTime(part),
                                metrics: calculator.metrics(of: byStartTime[part] ?? [], in: period))
        }
        try Task.checkCancellation()
        return WorkingPatterns(
            period: period,
            overall: calculator.metrics(of: members, in: period),
            weekdays: weekdays,
            startTimes: startTimes
        )
    }
}
