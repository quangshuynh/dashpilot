import Foundation
import Observation
import SwiftData

/// A bounded read request. Home deliberately requests no routes or deliveries.
nonisolated struct PeriodLoadRequest: Equatable, Sendable {
    let period: ReportingPeriod
    var previous: ReportingPeriod?
    var includesRouteDetails = false
    var includesExpenseRows = false
    var includesFuelEstimates = false
    var insightsWindow: InsightsWindow?
    /// When set with ``includesExpenseRows``, Money's activity slices are built
    /// in this calendar from the same records as the period's figures.
    var activityCalendar: Calendar?
    /// When set with ``includesRouteDetails``, the period's completed shifts are
    /// also grouped by weekday and start time in this calendar, from the same
    /// records as the period's figures.
    var patternsCalendar: Calendar?
}

/// Only the facts Home requested. Unread routes cannot become missing-mileage claims.
nonisolated struct HomePeriodSummary: Equatable, Sendable {
    let period: ReportingPeriod
    let completedShiftCount: Int
    let earnings: Money?
    let earningsCoverage: MetricCoverage
    let workingDuration: TimeInterval?
    let workingCoverage: MetricCoverage
    let hourlyRate: PeriodRate
    let target: PeriodHourlyTargetSummary
    let expenseCount: Int

    init(_ metrics: PeriodMetrics) {
        period = metrics.period
        completedShiftCount = metrics.completedShiftCount
        earnings = metrics.recordedGrossEarnings
        earningsCoverage = metrics.earningsCoverage
        workingDuration = metrics.workingDuration
        workingCoverage = metrics.workingCoverage
        hourlyRate = metrics.grossPerWorkingHour
        target = metrics.hourlyTarget
        expenseCount = metrics.expenses.recordCount
    }
}

nonisolated struct PeriodDataSnapshot: Equatable, Sendable {
    let overview: HomePeriodSummary
    let current: PeriodMetrics?
    let previous: PeriodMetrics?
    let money: MoneyPeriodSummary?
    let insights: InsightsSeries?
    let patterns: WorkingPatterns?
    /// Whether the store holds any completed shift at all, in any period. It
    /// tells a driver who has not finished a shift yet from one whose chosen
    /// period is empty, and is read in the same load as the figures, so the
    /// two never disagree.
    let hasAnyCompletedShift: Bool

    init(overview: HomePeriodSummary, current: PeriodMetrics?, previous: PeriodMetrics?,
         money: MoneyPeriodSummary?, insights: InsightsSeries? = nil, patterns: WorkingPatterns? = nil,
         hasAnyCompletedShift: Bool) {
        self.overview = overview
        self.current = current
        self.previous = previous
        self.money = money
        self.insights = insights
        self.patterns = patterns
        self.hasAnyCompletedShift = hasAnyCompletedShift
    }
}

nonisolated enum PeriodDataLoader {
    static func shifts(in period: ReportingPeriod) -> FetchDescriptor<Shift> {
        let start = period.start
        let end = period.end
        return FetchDescriptor(predicate: #Predicate {
            $0.endedAt != nil && $0.startedAt >= start && $0.startedAt < end
        }, sortBy: [SortDescriptor(\Shift.startedAt, order: .reverse), SortDescriptor(\Shift.id)])
    }

    static func expenses(in period: ReportingPeriod) -> FetchDescriptor<Expense> {
        let start = period.start
        let end = period.end
        return FetchDescriptor(predicate: #Predicate { $0.occurredAt >= start && $0.occurredAt < end },
                               sortBy: [SortDescriptor(\Expense.occurredAt, order: .reverse), SortDescriptor(\Expense.id)])
    }

    /// One completed shift at most: enough to tell a driver who has never
    /// completed a shift from one whose chosen period is empty.
    ///
    /// Read inside ``load(_:in:)`` rather than by a view's `@Query`. A screen
    /// that pushes another re-creates it on every update, and two such queries
    /// on one context kept invalidating each other's views without end.
    static var anyCompletedShift: FetchDescriptor<Shift> {
        var descriptor = FetchDescriptor<Shift>(predicate: #Predicate { $0.endedAt != nil })
        descriptor.fetchLimit = 1
        return descriptor
    }

    static var recentShifts: FetchDescriptor<Shift> {
        var descriptor = FetchDescriptor<Shift>(predicate: #Predicate { $0.endedAt != nil },
            sortBy: [SortDescriptor(\Shift.startedAt, order: .reverse), SortDescriptor(\Shift.id)])
        descriptor.fetchLimit = 3
        return descriptor
    }

    /// Called off main. Models live and die inside this separate read context.
    static func load(_ request: PeriodLoadRequest, in container: ModelContainer) throws -> PeriodDataSnapshot {
        try Task.checkCancellation()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        if let window = request.insightsWindow {
            let shifts = try context.fetch(shifts(in: window.fetchPeriod))
            var records: [PeriodShiftRecord] = []
            for shift in shifts {
                try Task.checkCancellation()
                records.append(financialRecord(shift, fuel: false))
            }
            let expenses = try context.fetch(expenses(in: window.fetchPeriod))
            let series = try InsightsSeriesBuilder.build(shifts: records, expenses: expenses.map(\.expenseRecord), window: window)
            try Task.checkCancellation()
            guard let latest = series.weeks.last else { throw CancellationError() }
            let hasAnyCompletedShift = try !shifts.isEmpty || context.fetchCount(anyCompletedShift) > 0
            return PeriodDataSnapshot(overview: HomePeriodSummary(latest.metrics), current: nil,
                                      previous: nil, money: nil, insights: series,
                                      hasAnyCompletedShift: hasAnyCompletedShift)
        }
        let currentExpenses = try context.fetch(expenses(in: request.period))
        let currentRecords = try records(in: request.period, details: request.includesRouteDetails,
                                         fuel: request.includesFuelEstimates, context: context)
        let currentExpenseRecords = currentExpenses.map(\.expenseRecord)
        let current = PeriodMetricsCalculator().metrics(of: currentRecords, expenses: currentExpenseRecords, in: request.period)
        let previous = try request.previous.map { period in
            try PeriodMetricsCalculator().metrics(
                of: records(in: period, details: request.includesRouteDetails, fuel: false, context: context),
                expenses: context.fetch(expenses(in: period)).map(\.expenseRecord), in: period)
        }
        try Task.checkCancellation()
        var money: MoneyPeriodSummary?
        if request.includesExpenseRows {
            var anyExpense = FetchDescriptor<Expense>()
            anyExpense.fetchLimit = 1
            let hasAnyExpense = try !currentExpenses.isEmpty || !context.fetch(anyExpense).isEmpty
            let activity = try request.activityCalendar.flatMap { calendar in
                try MoneyActivityBuilder.build(shifts: currentRecords, expenses: currentExpenseRecords,
                                               in: request.period, calendar: calendar)
            }
            money = MoneyPeriodSummary(metrics: current, rows: currentExpenses.map(\.presentation), hasAnyExpense: hasAnyExpense,
                                       includesFuelEstimates: request.includesFuelEstimates || request.includesRouteDetails,
                                       previous: previous, activity: activity)
        }
        try Task.checkCancellation()
        // Patterns need deliveries, which only a detailed read realizes, and are
        // grouped from exactly the records the period's own figures came from.
        let patterns = try request.includesRouteDetails ? request.patternsCalendar.map { calendar in
            try WorkingPatternsBuilder.build(shifts: currentRecords, in: request.period, calendar: calendar)
        } : nil
        try Task.checkCancellation()
        let hasAnyCompletedShift = try !currentRecords.isEmpty || context.fetchCount(anyCompletedShift) > 0
        return PeriodDataSnapshot(overview: HomePeriodSummary(current),
                                  current: request.includesRouteDetails ? current : nil,
                                  previous: request.includesRouteDetails ? previous : nil, money: money,
                                  patterns: patterns, hasAnyCompletedShift: hasAnyCompletedShift)
    }

    private static func records(in period: ReportingPeriod, details: Bool, fuel: Bool, context: ModelContext) throws -> [PeriodShiftRecord] {
        try Task.checkCancellation()
        let shifts = try context.fetch(shifts(in: period))
        var records: [PeriodShiftRecord] = []
        records.reserveCapacity(shifts.count)
        for shift in shifts {
            try Task.checkCancellation()
            if details {
                records.append(shift.periodRecord(for: shift.recordedDistance()))
            } else {
                records.append(financialRecord(shift, fuel: fuel))
            }
        }
        return records
    }

    /// The shared financial path never realizes deliveries and reads routes only
    /// for an explicit fuel request. Working time retains pause subtraction.
    private static func financialRecord(_ shift: Shift, fuel: Bool) -> PeriodShiftRecord {
        let duration = shift.completedWorkingDuration
        let distance = fuel ? shift.recordedDistance() : RouteDistance.none
        return PeriodShiftRecord(
            startedAt: shift.startedAt, workingDuration: duration,
            grossEarnings: shift.grossEarnings, recordedDistance: distance,
            fuelEstimate: fuel ? shift.fuelEstimate(for: distance) : .unavailable(.milesPerGallonNotRecorded),
            hasHourlyTarget: shift.hourlyTarget != nil,
            hourlyTargetComparison: HourlyTargetComparison(
                rate: duration.flatMap { duration in
                    shift.grossEarnings.flatMap { ShiftMetricsCalculator.grossPerHour(of: $0, over: duration) }
                }, target: shift.hourlyTarget),
            elapsedDuration: shift.completedDuration
        )
    }
}

/// Scene-local state, with no persistence or global cache. A cancelled or superseded
/// request cannot publish, including when its underlying operation ignores cancellation.
///
/// A refresh of the request already on screen, after a save or on returning to
/// the app, keeps the figures it shows until the new ones arrive. Blanking them
/// for a read that usually takes milliseconds flashed a loading state, moved
/// VoiceOver focus and briefly hid figures the driver was reading. A different
/// request, such as another period, always starts from loading, so one
/// period's figures are never shown as another's.
@MainActor @Observable
final class PeriodLoadStore {
    enum State: Equatable {
        case loading
        case loaded(PeriodDataSnapshot)
        case failed
    }

    private(set) var state: State = .loading
    private var generation = 0
    private var completedKey: Key?
    /// The request the loaded figures were built for.
    private var loadedRequest: PeriodLoadRequest?

    struct Key: Equatable {
        let request: PeriodLoadRequest?
        var revision = 0
    }

    func load(key: Key, operation: @escaping @Sendable () async throws -> PeriodDataSnapshot) async {
        guard completedKey != key else { return }
        completedKey = nil
        generation += 1
        let ticket = generation
        let refreshesShownFigures = if case .loaded = state { loadedRequest == key.request } else { false }
        if !refreshesShownFigures {
            state = .loading
            loadedRequest = nil
        }
        let worker = Task.detached(priority: .userInitiated) { try await operation() }
        let result = await withTaskCancellationHandler {
            await worker.result
        } onCancel: {
            worker.cancel()
        }
        guard !Task.isCancelled, ticket == generation else { return }
        switch result {
        case .success(let snapshot):
            state = .loaded(snapshot)
            loadedRequest = key.request
            completedKey = key
        case .failure:
            state = .failed
            loadedRequest = nil
        }
    }
}

/// Route capture saves must not recalculate completed financial history. Other
/// persisted edits invalidate bounded reads, including writes through App Intents.
nonisolated enum PeriodSaveInvalidation {
    static func affectsPeriods(_ notification: Notification) -> Bool {
        let keys: [ModelContext.NotificationKey] = [.insertedIdentifiers, .updatedIdentifiers, .deletedIdentifiers]
        let identifiers = keys.flatMap { (notification.userInfo?[$0] ?? notification.userInfo?[$0.rawValue]) as? [PersistentIdentifier] ?? [] }
        // An SDK without identifiers gets a conservative refresh, never silently stale data.
        guard !identifiers.isEmpty else { return true }
        return identifiers.contains { affectsPeriods(entityName: $0.entityName) }
    }

    static func affectsPeriods(entityName: String) -> Bool {
        !["RouteSample", "DriverSettings", "VehicleProfile"].contains(entityName)
    }
}
