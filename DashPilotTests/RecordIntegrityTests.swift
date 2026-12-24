import Foundation
import SwiftData
import Testing
@testable import DashPilot

/// A correction to an authoritative record reaches every figure derived from
/// it, together: Money's totals, its activity slices, work patterns and the
/// export all read the same records, so none of them can disagree after an
/// edit, a deletion or a cancellation. Derived figures are never stored, so
/// there is nothing to fall out of step.
///
/// Every date is fixed, in New York, with a Sunday-first calendar so the
/// Monday-Sunday reporting week is what holds.
@MainActor
@Suite("Record integrity across derived figures")
struct RecordIntegrityTests {
    private let container: ModelContainer
    private let context: ModelContext
    private let calendar: Calendar

    init() throws {
        container = try ModelContainerFactory.makeInMemoryContainer()
        context = container.mainContext
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.firstWeekday = 1
        self.calendar = calendar
    }

    // MARK: Helpers

    private func date(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private func period(_ unit: ReportingPeriodUnit, containing date: Date) throws -> ReportingPeriod {
        try #require(ReportingPeriod(unit: unit, containing: date, calendar: calendar))
    }

    @discardableResult
    private func completedShift(from start: Date, hours: Double, gross: Decimal?) throws -> Shift {
        let shift = Shift(startedAt: start)
        context.insert(shift)
        try shift.end(at: start.addingTimeInterval(hours * 3_600))
        if let gross { try shift.setGrossEarnings(Money(amount: gross)) }
        try context.save()
        return shift
    }

    /// Everything Money, its activity chart and Work Patterns read, in one load.
    private func load(_ period: ReportingPeriod) async throws -> PeriodDataSnapshot {
        let container = container
        let request = PeriodLoadRequest(period: period, includesRouteDetails: true, includesExpenseRows: true,
                                        activityCalendar: calendar, patternsCalendar: calendar)
        return try await Task.detached { try PeriodDataLoader.load(request, in: container) }.value
    }

    private func export(_ period: ReportingPeriod) throws -> ExportDocument {
        try ShiftExportService(context: context, calendar: calendar).document(for: .period(period))
    }

    private func shiftCount(_ snapshot: PeriodDataSnapshot, weekday: Int) -> Int? {
        snapshot.patterns?.groups(.weekday).first { $0.key == .weekday(weekday) }?.metrics.completedShiftCount
    }

    private func activityGross(_ snapshot: PeriodDataSnapshot, on day: Date) -> Money? {
        snapshot.money?.activity?.buckets.first { $0.period.contains(day) }?.metrics.recordedGrossEarnings
    }

    // MARK: Corrections

    @Test("A start corrected across a week boundary moves the shift out of every figure of one week and into the next")
    func startCorrectedAcrossWeekBoundary() async throws {
        // Sunday November 8, 23:00 to Monday 01:00.
        let shift = try completedShift(from: date(11, 8, 23), hours: 2, gross: 60)
        let first = try period(.week, containing: date(11, 8, 12))
        let second = try period(.week, containing: date(11, 9, 12))

        var before = try await load(first)
        #expect(before.money?.metrics.recordedGrossEarnings == Money(amount: 60))
        #expect(shiftCount(before, weekday: 1) == 1, "Counted on Sunday, the day it started")
        #expect(activityGross(before, on: date(11, 8, 12)) == Money(amount: 60))
        let firstIDs: [UUID] = try export(first).shifts.map { $0.id }
        #expect(firstIDs == [shift.id])
        before = try await load(second)
        #expect(before.money?.metrics.completedShiftCount == 0)
        #expect(throws: ShiftExportError.noCompletedShiftsInScope, "An empty week is refused, not exported empty") {
            _ = try self.export(second)
        }

        try ShiftTimeCorrectionService(context: context, now: { self.date(12, 1, 12) })
            .correct(shift, start: date(11, 9, 0, 30))

        let left = try await load(first)
        #expect(left.money?.metrics.completedShiftCount == 0)
        #expect(left.money?.metrics.recordedGrossEarnings == nil, "Nothing is left behind, and nothing reads as zero")
        #expect(shiftCount(left, weekday: 1) == 0)
        #expect(throws: ShiftExportError.noCompletedShiftsInScope) { _ = try self.export(first) }
        let joined = try await load(second)
        #expect(joined.money?.metrics.recordedGrossEarnings == Money(amount: 60))
        #expect(joined.money?.metrics.workingDuration == TimeInterval(1_800))
        #expect(shiftCount(joined, weekday: 2) == 1, "Now counted on Monday")
        #expect(activityGross(joined, on: date(11, 9, 12)) == Money(amount: 60))
        #expect(joined.patterns?.overall == joined.current, "Patterns and Money read the same records")
        let secondIDs: [UUID] = try export(second).shifts.map { $0.id }
        #expect(secondIDs == [shift.id])
    }

    @Test("A correction that would overlap another shift is refused and changes no figure")
    func overlappingCorrectionIsRefused() async throws {
        try completedShift(from: date(11, 10, 10), hours: 2, gross: 40)
        let later = try completedShift(from: date(11, 10, 13), hours: 2, gross: 50)
        let week = try period(.week, containing: date(11, 10, 12))
        let before = try await load(week)
        let service = ShiftTimeCorrectionService(context: context, now: { self.date(12, 1, 12) })
        #expect(throws: (any Error).self) {
            try service.correct(later, start: self.date(11, 10, 11))
        }
        #expect(later.startedAt == date(11, 10, 13))
        let after = try await load(week)
        #expect(after.money?.metrics == before.money?.metrics)
        #expect(after.patterns == before.patterns)
    }

    @Test("An amount recorded later fills coverage and the rate; until then it is missing, never zero")
    func missingAmountRecordedLater() async throws {
        let shift = try completedShift(from: date(11, 11, 9), hours: 4, gross: nil)
        let week = try period(.week, containing: date(11, 11, 12))
        let missing = try await load(week)
        let missingMetrics = try #require(missing.money?.metrics)
        #expect(missingMetrics.recordedGrossEarnings == nil)
        #expect(missingMetrics.earningsCoverage.contributingCount == 0)
        #expect(missingMetrics.earningsCoverage.eligibleCount == 1)
        #expect(missingMetrics.grossPerWorkingHour.amount == nil)
        #expect(try export(week).shifts.first?.grossEarnings == nil)

        try ShiftService(context: context).setGrossEarnings(Money(amount: 80), on: shift)
        let recordedLoad = try await load(week)
        let recorded = try #require(recordedLoad.money?.metrics)
        #expect(recorded.recordedGrossEarnings == Money(amount: 80))
        #expect(recorded.earningsCoverage.contributingCount == 1)
        #expect(recorded.grossPerWorkingHour.amount == Money(amount: 20))
        #expect(try export(week).shifts.first?.grossEarnings != nil)
    }

    @Test("A delivered delivery corrected to cancelled leaves counts, durations and export in agreement")
    func completionCorrectedToCancellation() async throws {
        let start = date(11, 12, 17)
        let shifts = ShiftService(context: context)
        let deliveries = DeliveryService(context: context)
        _ = try shifts.startShift(at: start)
        let kept = try deliveries.startDelivery(at: start.addingTimeInterval(600))
        let corrected = try deliveries.startDelivery(at: start.addingTimeInterval(900))
        for delivery in [kept, corrected] {
            _ = try deliveries.markArrivedAtPickup(delivery, at: start.addingTimeInterval(1_200))
            _ = try deliveries.markPickedUp(delivery, at: start.addingTimeInterval(1_500))
        }
        _ = try deliveries.markDelivered(kept, at: start.addingTimeInterval(2_400))
        _ = try deliveries.markDelivered(corrected, at: start.addingTimeInterval(3_000))
        _ = try shifts.endActiveShift(at: start.addingTimeInterval(3_600))
        let week = try period(.week, containing: start)

        let beforeLoad = try await load(week)
        let before = try #require(beforeLoad.current)
        #expect(before.deliverySummary.completed == 2)
        #expect(before.deliveryDurations.coverage.contributingCount == 2)

        try deliveries.correctCompletionToCancellation(corrected)

        let after = try await load(week)
        let metrics = try #require(after.current)
        #expect(metrics.deliverySummary.completed == 1)
        #expect(metrics.deliverySummary.cancelled == 1)
        #expect(metrics.deliveryDurations.coverage.contributingCount == 1, "A cancelled delivery has no duration")
        #expect(metrics.deliveryDurations.median == TimeInterval(1_800))
        #expect(after.patterns?.deliveryDurations == metrics.deliveryDurations)
        let exported = try #require(try export(week).shifts.first)
        #expect(exported.deliveredCount == 1)
        #expect(exported.cancelledCount == 1)
    }

    // MARK: Deletions and moves

    @Test("Deleting a completed shift removes it from every figure and leaves expenses alone")
    func deletingAShift() async throws {
        try completedShift(from: date(11, 16, 9), hours: 3, gross: 50)
        let removed = try completedShift(from: date(11, 18, 17), hours: 4, gross: 70)
        _ = try ExpenseService(context: context).record(amount: Money(amount: 12), category: .fuel, occurredAt: date(11, 18, 12))
        let week = try period(.week, containing: date(11, 17, 12))

        try ShiftService(context: context).deleteCompletedShift(removed)

        let after = try await load(week)
        let metrics = try #require(after.money?.metrics)
        #expect(metrics.completedShiftCount == 1)
        #expect(metrics.recordedGrossEarnings == Money(amount: 50))
        #expect(metrics.expenses.recordedTotal == Money(amount: 12), "An expense belongs to no shift")
        #expect(shiftCount(after, weekday: 4) == 0)
        #expect(activityGross(after, on: date(11, 18, 12)) == nil)
        let document = try export(week)
        #expect(document.shifts.count == 1)
        #expect(document.expenses.count == 1)
    }

    @Test("An expense moved to another month leaves one month's totals and joins the other's")
    func expenseMovedAcrossMonths() async throws {
        let service = ExpenseService(context: context)
        let expense = try service.record(amount: Money(amount: 20), category: .fuel, occurredAt: date(10, 31, 20))
        let october = try period(.month, containing: date(10, 15, 12))
        let november = try period(.month, containing: date(11, 15, 12))
        let octoberBefore = try await load(october)
        let novemberBefore = try await load(november)
        #expect(octoberBefore.money?.metrics.expenses.recordCount == 1)
        #expect(novemberBefore.money?.metrics.expenses.recordCount == 0)

        try service.update(expense, amount: Money(amount: 20), category: .fuel, occurredAt: date(11, 1, 9), noteText: "")

        let octoberAfter = try await load(october)
        let left = try #require(octoberAfter.money)
        #expect(left.metrics.expenses.recordCount == 0)
        #expect(left.metrics.expenses.recordedTotal == nil, "No recorded expense is not a zero expense")
        #expect(left.hasAnyExpense, "The store still holds an expense, so Money is not a first run")
        let novemberAfter = try await load(november)
        let joined = try #require(novemberAfter.money)
        #expect(joined.metrics.expenses.recordedTotal == Money(amount: 20))
        #expect(joined.rows.count == 1)
        #expect(throws: ShiftExportError.noCompletedShiftsInScope, "October now holds nothing to export") {
            _ = try self.export(october)
        }
        #expect(try export(november).expenses.count == 1, "An expense-only month is still exported")
    }

    // MARK: Cross-midnight

    @Test("A shift past midnight counts once, on the day it started, in every view of it")
    func crossMidnightCountsOnce() async throws {
        // Tuesday November 10, 22:00 to Wednesday 02:00.
        try completedShift(from: date(11, 10, 22), hours: 4, gross: 80)
        let tuesday = try period(.day, containing: date(11, 10, 12))
        let wednesday = try period(.day, containing: date(11, 11, 12))
        let week = try period(.week, containing: date(11, 10, 12))

        let tuesdayLoad = try await load(tuesday)
        let wednesdayLoad = try await load(wednesday)
        #expect(tuesdayLoad.money?.metrics.completedShiftCount == 1)
        #expect(wednesdayLoad.money?.metrics.completedShiftCount == 0)
        let weekly = try await load(week)
        #expect(weekly.money?.metrics.completedShiftCount == 1)
        #expect(weekly.money?.metrics.workingDuration == TimeInterval(4 * 3_600))
        #expect(activityGross(weekly, on: date(11, 10, 12)) == Money(amount: 80))
        #expect(activityGross(weekly, on: date(11, 11, 12)) == nil)
        #expect(shiftCount(weekly, weekday: 3) == 1)
        #expect(shiftCount(weekly, weekday: 4) == 0)
        let lateNight = weekly.patterns?.groups(.startTime).first { $0.key == .startTime(.lateNight) }
        #expect(lateNight?.metrics.completedShiftCount == 1)
        #expect(try export(week).shifts.count == 1)
        #expect(throws: ShiftExportError.noCompletedShiftsInScope, "Wednesday holds no shift of its own") {
            _ = try self.export(wednesday)
        }
    }
}
