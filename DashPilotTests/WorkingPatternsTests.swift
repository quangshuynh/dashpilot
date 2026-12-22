import Foundation
import SwiftData
import Testing
@testable import DashPilot

/// Work patterns: a period's completed shifts grouped by the weekday and the
/// part of the day they started in, and how long delivered deliveries took.
/// Every amount and time is synthetic.
@Suite("Work patterns")
struct WorkingPatternsTests {
    private let calendar: Calendar = Self.calendar(zone: "America/New_York")

    private static func calendar(zone: String, firstWeekday: Int = 1) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0,
                      in calendar: Calendar? = nil) -> Date {
        (calendar ?? self.calendar).date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func shift(_ start: Date, hours: Double = 2, gross: Decimal? = 50, completed: Bool = true,
                       miles: Double? = nil) -> PeriodShiftRecord {
        PeriodShiftRecord(startedAt: start, isCompleted: completed,
                          workingDuration: completed ? hours * 3_600 : nil,
                          grossEarnings: gross.map(Money.init(amount:)),
                          recordedDistance: miles.map {
                              RouteDistance(metres: $0 * 1_609.344, segmentCount: 1, gapCount: 0,
                                            usableSampleCount: 2, usesInferredContinuity: false)
                          } ?? .none)
    }

    private func month(_ year: Int, _ month: Int) throws -> ReportingPeriod {
        try #require(ReportingPeriod(unit: .month, containing: date(year, month, 15), calendar: calendar))
    }

    private func build(_ shifts: [PeriodShiftRecord], _ period: ReportingPeriod,
                       calendar: Calendar? = nil) throws -> WorkingPatterns {
        try WorkingPatternsBuilder.build(shifts: shifts, in: period, calendar: calendar ?? self.calendar)
    }

    private func group(_ patterns: WorkingPatterns, weekday: Int) throws -> WorkingPatternGroup {
        try #require(patterns.weekdays.first { $0.key == .weekday(weekday) })
    }

    private func group(_ patterns: WorkingPatterns, _ part: ShiftStartDaypart) throws -> WorkingPatternGroup {
        try #require(patterns.startTimes.first { $0.key == .startTime(part) })
    }

    // MARK: Start times

    @Test("Every hour belongs to exactly one part of the day, at the stated boundaries")
    func daypartBoundaries() {
        let expected: [(Int, ShiftStartDaypart)] = [
            (0, .lateNight), (4, .lateNight), (5, .morning), (10, .morning), (11, .midday),
            (13, .midday), (14, .afternoon), (16, .afternoon), (17, .evening), (20, .evening),
            (21, .lateNight), (23, .lateNight)
        ]
        for (hour, part) in expected { #expect(ShiftStartDaypart(hour: hour) == part, "hour \(hour)") }
        let counts = (0..<24).reduce(into: [ShiftStartDaypart: Int]()) { $0[ShiftStartDaypart(hour: $1), default: 0] += 1 }
        #expect(counts.values.reduce(0, +) == 24)
        #expect(counts[.lateNight] == 8)
        #expect(counts[.morning] == 6)
    }

    @Test("Start-time ranges name the last minute of each part, in the driver's clock format")
    func hoursStatements() {
        let locale = Locale(identifier: "en_US")
        #expect(ShiftStartDaypart.morning.hoursStatement(calendar: calendar, locale: locale) == "5:00\u{202F}AM to 10:59\u{202F}AM")
        #expect(ShiftStartDaypart.lateNight.hoursStatement(calendar: calendar, locale: locale) == "9:00\u{202F}PM to 4:59\u{202F}AM")
        let british = ShiftStartDaypart.evening.hoursStatement(calendar: calendar, locale: Locale(identifier: "en_GB"))
        #expect(british == "17:00 to 20:59")
    }

    @Test("A shift that runs past midnight belongs to the day and the part of the day it started in")
    func crossMidnightShiftStaysWhereItStarted() throws {
        // Friday October 9, 2026, 22:30 to Saturday 02:30.
        let period = try month(2026, 10)
        let patterns = try build([shift(date(2026, 10, 9, 22, 30), hours: 4, gross: 96)], period)
        #expect(try group(patterns, weekday: 6).metrics.completedShiftCount == 1)
        #expect(try group(patterns, weekday: 7).metrics.completedShiftCount == 0)
        #expect(try group(patterns, .lateNight).metrics.recordedGrossEarnings == Money(amount: 96))
        #expect(try group(patterns, .lateNight).metrics.workingDuration == TimeInterval(4 * 3_600))
    }

    @Test("Hours are read in the reporting calendar's zone, so one instant can start a different part elsewhere")
    func timeZoneDecidesTheHour() throws {
        // 20:30 in New York is 17:30 in Los Angeles, both on Wednesday.
        let instant = date(2026, 10, 14, 20, 30)
        let newYork = try build([shift(instant)], try month(2026, 10))
        let pacific = Self.calendar(zone: "America/Los_Angeles")
        let losAngeles = try build([shift(instant)], try #require(ReportingPeriod(unit: .month, containing: instant, calendar: pacific)),
                                   calendar: pacific)
        #expect(try group(newYork, .evening).metrics.completedShiftCount == 1)
        #expect(try group(losAngeles, .evening).metrics.completedShiftCount == 1)
        // 23:30 in New York is still Wednesday in Los Angeles, 20:30.
        let late = date(2026, 10, 14, 23, 30)
        let lateNewYork = try build([shift(late)], try month(2026, 10))
        let latePacific = try build([shift(late)], try #require(ReportingPeriod(unit: .month, containing: late, calendar: pacific)),
                                    calendar: pacific)
        #expect(try group(lateNewYork, .lateNight).metrics.completedShiftCount == 1)
        #expect(try group(latePacific, .evening).metrics.completedShiftCount == 1)
        #expect(try group(latePacific, weekday: 4).metrics.completedShiftCount == 1)
    }

    @Test("Shifts on both daylight-saving changeover nights keep their local weekday and hour")
    func daylightSavingNights() throws {
        // Clocks go forward 02:00 -> 03:00 on Sunday March 8, 2026, and back
        // 02:00 -> 01:00 on Sunday November 1, 2026, in New York.
        let springForward = date(2026, 3, 8, 3, 15)
        let fallBack = date(2026, 11, 1, 1, 30)
        let march = try build([shift(springForward, hours: 3)], try month(2026, 3))
        let november = try build([shift(fallBack, hours: 3)], try month(2026, 11))
        #expect(try group(march, weekday: 1).metrics.completedShiftCount == 1)
        #expect(try group(march, .lateNight).metrics.completedShiftCount == 1)
        #expect(try group(november, weekday: 1).metrics.completedShiftCount == 1)
        #expect(try group(november, .lateNight).metrics.completedShiftCount == 1)
        #expect(try group(november, .lateNight).metrics.workingDuration == TimeInterval(3 * 3_600))
    }

    // MARK: Weekdays

    @Test("Weekdays run Monday to Sunday whatever the locale's first weekday, with every day present")
    func weekdayOrderIsTheReportingWeek() throws {
        for firstWeekday in [1, 2, 7] {
            let calendar = Self.calendar(zone: "America/New_York", firstWeekday: firstWeekday)
            let period = try #require(ReportingPeriod(unit: .month, containing: date(2026, 6, 15), calendar: calendar))
            let patterns = try WorkingPatternsBuilder.build(shifts: [], in: period, calendar: calendar)
            #expect(patterns.weekdays.map(\.key) == [2, 3, 4, 5, 6, 7, 1].map { .weekday($0) })
            #expect(patterns.startTimes.map(\.key) == ShiftStartDaypart.allCases.map { .startTime($0) })
            #expect(patterns.weekdays.allSatisfy { !$0.hasShifts })
        }
        let names = WorkingPatternsBuilder.weekdayOrder.map {
            WorkingPatternKey.weekday($0).title(calendar: calendar, locale: Locale(identifier: "en_US"))
        }
        #expect(names == ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"])
    }

    // MARK: Reconciliation

    @Test("Each dimension partitions the period, so counts, gross, time and miles add back to the period")
    func groupsReconcileWithThePeriod() throws {
        let period = try month(2026, 10)
        var shifts: [PeriodShiftRecord] = []
        for day in 1...31 {
            let hour = [6, 11, 15, 18, 22][day % 5]
            let gross: Decimal? = day % 7 == 0 ? nil : Decimal(40 + day)
            shifts.append(shift(date(2026, 10, day, hour, 10), hours: Double(day % 4 + 1), gross: gross,
                                miles: day % 3 == 0 ? nil : Double(day)))
        }
        // Outside the month, and a running shift inside it: neither belongs.
        shifts.append(shift(date(2026, 9, 30, 23, 59), gross: 999))
        shifts.append(shift(date(2026, 11, 1, 0, 0), gross: 999))
        shifts.append(shift(date(2026, 10, 20, 12), gross: 999, completed: false))

        let patterns = try build(shifts, period)
        let overall = PeriodMetricsCalculator().metrics(of: shifts, in: period)
        #expect(patterns.overall == overall)
        #expect(overall.completedShiftCount == 31)
        for dimension in WorkingPatternDimension.allCases {
            let groups = patterns.groups(dimension)
            #expect(groups.map(\.metrics.completedShiftCount).reduce(0, +) == overall.completedShiftCount)
            #expect(groups.compactMap(\.metrics.recordedGrossEarnings).reduce(Money.zero, +) == overall.recordedGrossEarnings)
            #expect(groups.map(\.metrics.earningsCoverage.contributingCount).reduce(0, +) == overall.earningsCoverage.contributingCount)
            #expect(groups.compactMap(\.metrics.workingDuration).reduce(0, +) == overall.workingDuration)
            let miles = groups.map(\.metrics.recordedDistance.miles).reduce(0, +)
            #expect(abs(miles - overall.recordedDistance.miles) < 0.000_001)
        }
    }

    @Test("A group's rate is its own paired sum over its own hours, never an average of shift rates")
    func groupRatesArePairedSums() throws {
        // Two Friday evening shifts: $100 over 2 hours and $30 over 1 hour.
        // The paired rate is $130 / 3 h = $43.33; the mean of rates would be $40.
        // A third Friday shift has no amount and stays out of the rate.
        let period = try month(2026, 10)
        let patterns = try build([
            shift(date(2026, 10, 2, 18), hours: 2, gross: 100),
            shift(date(2026, 10, 9, 18), hours: 1, gross: 30),
            shift(date(2026, 10, 16, 18), hours: 5, gross: nil)
        ], period)
        let friday = try group(patterns, weekday: 6)
        let paired = ShiftMetricsCalculator.grossPerHour(of: Money(amount: 130), over: 3 * 3_600)
        let meanOfRates = Money(amount: 40)
        #expect(friday.metrics.grossPerWorkingHour.amount == paired)
        #expect(friday.metrics.grossPerWorkingHour.amount != meanOfRates)
        #expect(paired.map { $0 > Money(amount: Decimal(string: "43.33")!) && $0 < Money(amount: Decimal(string: "43.34")!) } == true)
        #expect(friday.metrics.grossPerWorkingHour.coverage == MetricCoverage(contributingCount: 2, eligibleCount: 3))
        #expect(friday.metrics.recordedGrossEarnings == Money(amount: 130))
        #expect(friday.metrics.earningsCoverage == MetricCoverage(contributingCount: 2, eligibleCount: 3))
        #expect(friday.metrics.workingDuration == TimeInterval(8 * 3_600))
    }

    @Test("Missing earnings stay missing in a group, and a recorded zero stays zero")
    func missingIsNotZero() throws {
        let period = try month(2026, 10)
        let patterns = try build([
            shift(date(2026, 10, 5, 9), gross: nil),
            shift(date(2026, 10, 6, 9), gross: 0)
        ], period)
        let monday = try group(patterns, weekday: 2)
        let tuesday = try group(patterns, weekday: 3)
        let wednesday = try group(patterns, weekday: 4)
        #expect(monday.hasShifts && monday.metrics.recordedGrossEarnings == nil)
        #expect(!monday.metrics.grossPerWorkingHour.isAvailable)
        #expect(tuesday.metrics.recordedGrossEarnings == Money.zero)
        #expect(tuesday.metrics.grossPerWorkingHour.amount == Money.zero)
        #expect(!wednesday.hasShifts && wednesday.metrics.recordedGrossEarnings == nil && wednesday.metrics.workingDuration == nil)
        #expect(!wednesday.metrics.expenses.hasRecords)
    }

    // MARK: Highlight

    @Test("The highest rate is named only with two shifts behind it and another group to compare")
    func highlightNeedsEvidence() throws {
        let period = try month(2026, 10)
        // Friday: $60/h over two shifts. Saturday: $90/h over ONE shift.
        // Monday: $40/h over two shifts.
        let shifts = [
            shift(date(2026, 10, 2, 18), hours: 2, gross: 120),
            shift(date(2026, 10, 9, 18), hours: 1, gross: 60),
            shift(date(2026, 10, 3, 18), hours: 1, gross: 90),
            shift(date(2026, 10, 5, 9), hours: 2, gross: 80),
            shift(date(2026, 10, 12, 9), hours: 1, gross: 40)
        ]
        let highlight = try #require(try build(shifts, period).highlight(.weekday))
        #expect(highlight.group.key == .weekday(6), "Saturday's single shift cannot carry the claim")
        #expect(highlight.rate.amount == Money(amount: 60))
        #expect(highlight.comparedGroupCount == 2)

        // Only one group with two shifts: nothing to compare it with.
        #expect(try build(Array(shifts.prefix(3)), period).highlight(.weekday) == nil)
        // A tie names nobody.
        let tie = [shift(date(2026, 10, 2, 18), gross: 100), shift(date(2026, 10, 9, 18), gross: 100),
                   shift(date(2026, 10, 5, 18), gross: 100), shift(date(2026, 10, 12, 18), gross: 100)]
        #expect(try build(tie, period).highlight(.weekday) == nil)
        // An empty period has none either.
        #expect(try build([], period).highlight(.startTime) == nil)
    }

    @Test("Shifts without earnings do not qualify a group for the highlight")
    func highlightCountsContributingShiftsOnly() throws {
        let period = try month(2026, 10)
        let shifts = [
            // Morning: two shifts, but only one with an amount.
            shift(date(2026, 10, 5, 7), gross: 500), shift(date(2026, 10, 6, 7), gross: nil),
            shift(date(2026, 10, 5, 18), gross: 40), shift(date(2026, 10, 6, 18), gross: 40),
            shift(date(2026, 10, 5, 12), gross: 30), shift(date(2026, 10, 6, 12), gross: 30)
        ]
        let highlight = try #require(try build(shifts, period).highlight(.startTime))
        #expect(highlight.group.key == .startTime(.evening))
        #expect(highlight.comparedGroupCount == 2)
    }

    // MARK: Wording

    @Test("Each figure names its basis, and a group with nothing recorded says so in words")
    func metricWording() throws {
        let period = try month(2026, 10)
        let locale = Locale(identifier: "en_US")
        let patterns = try build([
            shift(date(2026, 10, 2, 18), hours: 2, gross: 100),
            shift(date(2026, 10, 9, 18), hours: 1, gross: nil)
        ], period)
        let friday = try group(patterns, weekday: 6).metrics
        let monday = try group(patterns, weekday: 2).metrics

        #expect(WorkingPatternMetric.grossPerWorkingHour.value(friday, locale: locale).text == "$50.00")
        #expect(WorkingPatternMetric.grossPerWorkingHour.basis(friday) == "1 of 2 shifts with both earnings and working time")
        #expect(WorkingPatternMetric.grossPerWorkingHour.isPartial(friday))
        #expect(WorkingPatternMetric.recordedGross.basis(friday) == "1 of 2 shifts with an amount recorded")
        #expect(WorkingPatternMetric.workingTime.value(friday, locale: locale).text == "3 hr")
        #expect(!WorkingPatternMetric.workingTime.isPartial(friday))
        #expect(WorkingPatternMetric.completedShifts.basis(friday) == "2 completed shifts · 3 hr working")
        #expect(WorkingPatternMetric.grossPerWorkingHour.spokenStatement(group: "Friday", metrics: friday, locale: locale)
                == "Friday, $50.00 gross earnings per working hour, based on 1 of 2 shifts with both earnings and working time. 2 completed shifts.")

        for metric in WorkingPatternMetric.allCases {
            let value = metric.value(monday, locale: locale)
            #expect(value.text == "No completed shifts" && !value.isFigure)
            #expect(metric.chartValue(monday) == nil, "A day nobody worked has no bar, not a zero")
            #expect(metric.basis(monday) == nil)
            #expect(metric.spokenStatement(group: "Monday", metrics: monday, locale: locale) == "Monday, no completed shifts.")
        }

        let unpaid = try build([shift(date(2026, 10, 2, 18), gross: nil)], period)
        let unpaidFriday = try group(unpaid, weekday: 6).metrics
        #expect(WorkingPatternMetric.grossPerWorkingHour.value(unpaidFriday, locale: locale).text == "Not available")
        #expect(WorkingPatternMetric.recordedGross.value(unpaidFriday, locale: locale).text == "Not recorded")
        #expect(WorkingPatternMetric.grossPerWorkingHour.spokenStatement(group: "Friday", metrics: unpaidFriday, locale: locale)
                == "Friday, no gross earnings per working hour. None of its 1 completed shift has both a recorded amount and working time.")
    }

    @Test("The highest rate is stated as an observation from this period's records, never as advice")
    func highlightWording() throws {
        let period = try month(2026, 10)
        let patterns = try build([
            shift(date(2026, 10, 2, 18), hours: 2, gross: 120), shift(date(2026, 10, 9, 18), hours: 1, gross: 60),
            shift(date(2026, 10, 5, 9), hours: 2, gross: 80), shift(date(2026, 10, 12, 9), hours: 1, gross: 40)
        ], period)
        let highlight = try #require(patterns.highlight(.weekday))
        #expect(highlight.statement(calendar: calendar, locale: Locale(identifier: "en_US"))
                == "Friday recorded the highest gross earnings per working hour: $60.00, based on 2 of 2 shifts with both earnings and working time.")
        #expect(patterns.basisStatement == "4 completed shifts, each counted on the day and at the time it started.")
        let wording = [highlight.statement(calendar: calendar, locale: Locale(identifier: "en_US")),
                       WorkingPatternHighlight.caution,
                       WorkingPatternHighlight.unavailableExplanation(.weekday),
                       WorkingPatternHighlight.unavailableExplanation(.startTime),
                       WorkingPatterns.durationNote] + WorkingPatterns.methodNotes
        for sentence in wording {
            for advice in ["best", "should", "will earn", "guarantee", "worst"] {
                #expect(!sentence.lowercased().contains(advice), "\(sentence)")
            }
            #expect(!sentence.contains("\u{2014}"), "No em dashes in shown wording")
        }
    }

    // MARK: Delivery durations

    @Test("Durations fall in half-open ranges, so a delivery of exactly 15 or 60 minutes has one home")
    func durationBins() {
        let minutes: [Double] = [14 + 59.0 / 60, 15, 29 + 59.0 / 60, 30, 59, 60, 180]
        let distribution = DeliveryDurationDistribution(durations: minutes.map { $0 * 60 }, deliveredCount: 7)
        let counts: [Int] = distribution.bins.map { $0.count }
        let titles: [String] = distribution.bins.map { $0.title }
        #expect(counts == [1, 2, 1, 1, 2])
        #expect(titles == ["Under 15 min", "15 to under 30 min", "30 to under 45 min",
                           "45 to under 60 min", "60 min or longer"])
        #expect(counts.reduce(0, +) == distribution.coverage.contributingCount)
        #expect(distribution.median == 1_800)
        #expect(distribution.shortest == 899)
        #expect(distribution.longest == 10_800)
    }

    @Test("The median uses the app's one median rule, and nothing becomes a zero")
    func durationMedianAndAbsence() {
        let samples: [TimeInterval] = [600, 1_200, 1_800, 2_460]
        let even = DeliveryDurationDistribution(durations: samples, deliveredCount: 5)
        #expect(even.median == 1_500)
        #expect(even.median == PickupWaitCalculator.median(of: samples))
        #expect(even.coverage == MetricCoverage(contributingCount: 4, eligibleCount: 5))
        #expect(even.coverageStatement == "4 of 5 delivered deliveries")

        let none = DeliveryDurationDistribution.none
        #expect(!none.isAvailable && none.median == nil && none.shortest == nil)
        let noneCounts: [Int] = none.bins.map { $0.count }
        #expect(noneCounts == [0, 0, 0, 0, 0])
        #expect(none.spokenStatement == "No delivered deliveries in this period.")
        let unusableSamples: [TimeInterval] = [-60, .infinity, .nan]
        let unusable = DeliveryDurationDistribution(durations: unusableSamples, deliveredCount: 3)
        #expect(!unusable.isAvailable && unusable.coverage == MetricCoverage(contributingCount: 0, eligibleCount: 3))
        #expect(unusable.spokenStatement == "No delivered delivery has a usable duration.")
    }

    @Test("Only a delivered delivery whose delivery follows its acceptance is a sample")
    func durationSamples() {
        let accepted = date(2026, 10, 5, 12)
        #expect(DeliveryDurationDistribution.sample(state: .delivered, acceptedAt: accepted,
                                                    deliveredAt: accepted.addingTimeInterval(1_500)) == 1_500)
        #expect(DeliveryDurationDistribution.sample(state: .cancelled, acceptedAt: accepted,
                                                    deliveredAt: accepted.addingTimeInterval(1_500)) == nil)
        #expect(DeliveryDurationDistribution.sample(state: .pickedUp, acceptedAt: accepted, deliveredAt: nil) == nil)
        #expect(DeliveryDurationDistribution.sample(state: .delivered, acceptedAt: accepted,
                                                    deliveredAt: accepted.addingTimeInterval(-60)) == nil)
        #expect(DeliveryDurationDistribution.sample(state: .delivered, acceptedAt: accepted, deliveredAt: accepted) == 0)
    }

    @Test("A period's distribution counts each delivered delivery once, from completed shifts only")
    func periodDistributionFromRecords() throws {
        let period = try month(2026, 10)
        func record(_ start: Date, durations: [TimeInterval], delivered: Int, cancelled: Int, completed: Bool = true) -> PeriodShiftRecord {
            PeriodShiftRecord(startedAt: start, isCompleted: completed, workingDuration: completed ? 7_200 : nil,
                              deliverySummary: DeliverySummary(completed: delivered, cancelled: cancelled),
                              deliveryDurations: durations)
        }
        let metrics = PeriodMetricsCalculator().metrics(of: [
            record(date(2026, 10, 5, 12), durations: [1_200, 1_800], delivered: 2, cancelled: 1),
            record(date(2026, 10, 6, 12), durations: [2_400], delivered: 1, cancelled: 0),
            record(date(2026, 10, 7, 12), durations: [9_000], delivered: 1, cancelled: 0, completed: false)
        ], in: period)
        #expect(metrics.deliveryDurations.durations == [1_200, 1_800, 2_400])
        #expect(metrics.deliveryDurations.coverage == MetricCoverage(contributingCount: 3, eligibleCount: 3))
        #expect(metrics.deliveryDurations.median == 1_800)
        #expect(PeriodMetrics.empty(period).deliveryDurations == .none)
    }
}

/// The same figures read from a real store: stacked deliveries each contribute
/// their own duration and a cancelled one contributes none.
@MainActor
@Suite("Work patterns from the store")
struct WorkingPatternsStoreTests {
    @Test("Stacked deliveries each count once and a cancelled delivery is left out")
    func storeDurations() async throws {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = container.mainContext
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Chicago"))
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 9, hour: 17)))
        let shifts = ShiftService(context: context)
        let deliveries = DeliveryService(context: context)

        _ = try shifts.startShift(at: start)
        let first = try deliveries.startDelivery(at: start.addingTimeInterval(600))
        let second = try deliveries.startDelivery(at: start.addingTimeInterval(900))
        let third = try deliveries.startDelivery(at: start.addingTimeInterval(1_000))
        for (delivery, offset) in [(first, 600.0), (second, 900.0)] {
            _ = try deliveries.markArrivedAtPickup(delivery, at: start.addingTimeInterval(offset + 300))
            _ = try deliveries.markPickedUp(delivery, at: start.addingTimeInterval(offset + 600))
        }
        _ = try deliveries.markDelivered(first, at: start.addingTimeInterval(600 + 1_800))
        _ = try deliveries.markDelivered(second, at: start.addingTimeInterval(900 + 2_700))
        _ = try deliveries.cancelDelivery(third, at: start.addingTimeInterval(1_200))
        _ = try shifts.endActiveShift(at: start.addingTimeInterval(7_200))

        let period = try #require(ReportingPeriod(unit: .week, containing: start, calendar: calendar))
        let request = PeriodLoadRequest(period: period, includesRouteDetails: true)
        let snapshot = try await Task.detached { try PeriodDataLoader.load(request, in: container) }.value
        let metrics = try #require(snapshot.current)
        #expect(metrics.deliveryDurations.durations == [1_800, 2_700])
        #expect(metrics.deliveryDurations.coverage == MetricCoverage(contributingCount: 2, eligibleCount: 2))
        #expect(metrics.deliverySummary.cancelled == 1)

        let financial = try await Task.detached {
            try PeriodDataLoader.load(PeriodLoadRequest(period: period, patternsCalendar: calendar), in: container)
        }.value
        #expect(financial.current == nil, "A financial read reports no delivery figures at all")
        #expect(financial.patterns == nil, "Patterns need the deliveries only a detailed read realizes")

        let patternsRequest = PeriodLoadRequest(period: period, includesRouteDetails: true, patternsCalendar: calendar)
        let withPatterns = try await Task.detached { try PeriodDataLoader.load(patternsRequest, in: container) }.value
        let patterns = try #require(withPatterns.patterns)
        #expect(patterns.overall == withPatterns.current, "Patterns are grouped from the period's own records")
        #expect(patterns.weekdays.first { $0.key == .weekday(6) }?.metrics.completedShiftCount == 1)
        #expect(patterns.startTimes.first { $0.key == .startTime(.evening) }?.metrics.deliveryDurations.durations == [1_800, 2_700])
        #expect(snapshot.patterns == nil, "Nothing is grouped unless a calendar is asked for")
    }
}
