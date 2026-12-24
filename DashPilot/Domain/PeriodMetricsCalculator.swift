import Foundation

/// One completed shift, reduced to the facts a period summary needs.
///
/// A plain value rather than a `Shift`, for the reason ``ShiftMetricsCalculator``
/// takes plain values: the aggregation can then be tested — every coverage case,
/// every paired-subset rule, every calendar boundary — without a store, a
/// container or a rendered view. ``Shift/periodRecord(for:)`` is the adapter that
/// reads a model into one.
///
/// It carries results rather than raw rows. Delivery active time arrives already
/// unioned for its shift, and the route already measured, because both are
/// answers this app has already defined elsewhere and re-deriving them here
/// would be a second definition free to drift.
nonisolated struct PeriodShiftRecord: Equatable, Sendable {
    /// What decides which period the shift belongs to. See
    /// ``ReportingPeriod/contains(_:)``.
    let startedAt: Date

    /// Whether the shift has ended. A running shift never enters a historical
    /// period total.
    let isCompleted: Bool

    /// The shift's working length, meaning elapsed time less the time the driver
    /// had it paused, or `nil` when it has none to contribute: a running shift,
    /// or a stored row whose duration is not a usable measurement.
    ///
    /// Working rather than elapsed, so that a period's hours and the hourly rate
    /// over them describe time the driver was working. A shift with no pauses
    /// contributes exactly what it always did.
    let workingDuration: TimeInterval?

    /// What the driver recorded the shift paid, or `nil` if they have not.
    /// Never read as zero.
    let grossEarnings: Money?

    /// What the shift's retained route measured.
    let recordedDistance: RouteDistance

    /// The union of the shift's own delivery intervals, already counting
    /// deliveries worked at the same time once.
    let deliveryActiveTime: DeliveryActiveTime

    /// How many deliveries the shift recorded, and how they ended.
    let deliverySummary: DeliverySummary

    /// Every recorded pickup wait in the shift, as individual samples.
    ///
    /// Samples rather than a median: a period's median is taken over all of its
    /// pickups, and a median of per-shift medians is the middle of nothing.
    let pickupWaits: [PickupWaitSample]

    /// The distinct pickup places the shift's deliveries named.
    let pickupPlaceIDs: Set<UUID>

    /// What this shift's recorded miles are estimated to have consumed, and what
    /// that cost, under the assumptions **this shift** recorded.
    ///
    /// Already derived rather than the assumptions plus the route, for the
    /// reason the delivery active time arrives already unioned: the arithmetic
    /// is defined once, by ``FuelEstimateCalculator``, and a period that worked
    /// it out again would be the second definition this project designs
    /// against.
    ///
    /// The default is an estimate that is **unavailable**, which is what a shift
    /// recording no fuel economy genuinely has, so a caller that says nothing
    /// about fuel says nothing rather than `$0.00`.
    let fuelEstimate: FuelEstimate

    /// What individual finished deliveries actually paid, one entry each.
    ///
    /// Each entry is a delivery's **effective** earnings: the platform-recorded
    /// amount plus every additional tip recorded against it. A delivery with no
    /// platform amount contributes no entry, never a zero and never the tips
    /// alone, because a delivery holding a tip and no platform figure paid the
    /// tip plus something nobody has written down. See
    /// ``EffectiveDeliveryEarnings``.
    let recordedDeliveryEarnings: [Money]

    /// The additional tips already inside ``recordedDeliveryEarnings``, one
    /// entry per recorded tip.
    ///
    /// Only tips on deliveries whose platform pay was recorded, so the tips are
    /// always a part of the delivery subtotal and never a second amount beside
    /// it. Tips on a delivery with no platform pay are excluded for the reason
    /// that delivery is: its total is unknown. Nothing adds these to the shift's
    /// own gross, which may or may not already include them.
    let recordedAdditionalTips: [Money]

    /// Finished deliveries in the shift, whether or not they carry an amount.
    /// The denominator of the delivery-earnings coverage.
    let terminalDeliveryCount: Int

    /// Whether the shift recorded a target hourly earnings when it started.
    let hasHourlyTarget: Bool

    /// The shift's own rate against its own target, or `nil` when either is
    /// missing. Already compared, by ``HourlyTargetComparison``, so a period
    /// counts standings rather than working out a second rate.
    let hourlyTargetComparison: HourlyTargetComparison?

    /// The shift's whole duration, start to end, pauses included, or `nil`.
    let elapsedDuration: TimeInterval?

    /// How long each delivered delivery took, accepted to delivered, one entry
    /// per delivery with a usable duration. Stacked deliveries each contribute
    /// their own; nothing here is a total. See ``DeliveryDurationDistribution``.
    /// Empty when the read did not realize deliveries.
    let deliveryDurations: [TimeInterval]

    init(
        startedAt: Date,
        isCompleted: Bool = true,
        workingDuration: TimeInterval?,
        grossEarnings: Money? = nil,
        recordedDistance: RouteDistance = .none,
        deliveryActiveTime: DeliveryActiveTime = .none,
        deliverySummary: DeliverySummary = DeliverySummary(completed: 0, cancelled: 0),
        pickupWaits: [PickupWaitSample] = [],
        pickupPlaceIDs: Set<UUID> = [],
        recordedDeliveryEarnings: [Money] = [],
        recordedAdditionalTips: [Money] = [],
        terminalDeliveryCount: Int = 0,
        fuelEstimate: FuelEstimate = .unavailable(.milesPerGallonNotRecorded),
        hasHourlyTarget: Bool = false,
        hourlyTargetComparison: HourlyTargetComparison? = nil,
        elapsedDuration: TimeInterval? = nil,
        deliveryDurations: [TimeInterval] = []
    ) {
        self.startedAt = startedAt
        self.isCompleted = isCompleted
        self.workingDuration = workingDuration
        self.grossEarnings = grossEarnings
        self.recordedDistance = recordedDistance
        self.deliveryActiveTime = deliveryActiveTime
        self.deliverySummary = deliverySummary
        self.pickupWaits = pickupWaits
        self.pickupPlaceIDs = pickupPlaceIDs
        self.recordedDeliveryEarnings = recordedDeliveryEarnings
        self.recordedAdditionalTips = recordedAdditionalTips
        self.terminalDeliveryCount = terminalDeliveryCount
        self.fuelEstimate = fuelEstimate
        self.hasHourlyTarget = hasHourlyTarget
        self.hourlyTargetComparison = hourlyTargetComparison
        self.elapsedDuration = elapsedDuration
        self.deliveryDurations = deliveryDurations
    }

    /// The elapsed duration where it is a duration at all.
    var usableElapsedDuration: TimeInterval? {
        guard let elapsedDuration, elapsedDuration.isFinite, elapsedDuration >= 0 else { return nil }
        return elapsedDuration
    }

    /// The shift's working time, but only when it is a usable measurement.
    ///
    /// A duration that is not finite, or is negative, describes a stored row the
    /// app cannot have written. It is excluded rather than clamped to zero: a
    /// zero would enter the period's total as a real shift of no length and would
    /// drag every rate derived from it.
    var usableWorkingDuration: TimeInterval? {
        guard let workingDuration, workingDuration.isFinite, workingDuration >= 0 else { return nil }
        return workingDuration
    }

    /// The shift's delivery active time, when it was measurable at all.
    var measuredDeliveryActiveDuration: TimeInterval? {
        guard deliveryActiveTime.isAvailable, deliveryActiveTime.duration.isFinite else { return nil }
        return max(0, deliveryActiveTime.duration)
    }

    /// The part of the shift no recorded delivery covers, by the one rule that
    /// defines it.
    var nonDeliveryDuration: TimeInterval? {
        deliveryActiveTime.nonDeliveryDuration(inElapsed: usableWorkingDuration)
    }

    /// The shift's recorded miles, when its route measured a positive distance.
    ///
    /// A measured zero is a real measurement and is *not* returned here: a rate
    /// cannot divide by it, and this property exists to answer "can this shift be
    /// half of a per-mile rate".
    var positiveRecordedMiles: Double? {
        guard recordedDistance.isMeasured else { return nil }
        let miles = recordedDistance.miles
        guard miles.isFinite, miles > 0 else { return nil }
        return miles
    }
}

/// Aggregates completed shifts into what a calendar period can honestly be said
/// to show.
///
/// ## The two rules this type exists for
///
/// **1. A missing input never becomes a zero.** A shift with no amount recorded
/// does not enter the earnings total as `$0.00`, and a shift with no measurable
/// route does not enter the mileage total as zero miles. Each figure carries the
/// count of shifts that actually contributed to it, so a subtotal can never be
/// read as a total.
///
/// **2. A rate is an aggregate over an aggregate, never a mean of rates.** Each
/// rate sums the amounts of the shifts that carry *both* halves of it and
/// divides by the sum of those same shifts' denominators. Averaging the shifts'
/// own rates would weight a 30-minute shift the same as an eight-hour one and
/// would answer a question nobody asked; the tests construct fixtures where the
/// two give visibly different answers.
///
/// ## What it does not do
///
/// - **No store access.** It takes values, holds no context and runs no fetch.
/// - **No forecasting, scoring or ranking.** There is no projection to the end of
///   the week, no comparison against another period, no best or worst shift and
///   no merchant analysis.
/// - **No cross-shift union.** Delivery active time is summed from per-shift
///   unions. Two shifts are two recorded work sessions, and merging their clock
///   times would silently repair a store holding overlapping shifts instead of
///   leaving the anomaly visible.
nonisolated struct PeriodMetricsCalculator: Equatable, Sendable {
    /// The one definition of a recorded-expense total, reused rather than
    /// restated here.
    private let expenseCalculator = ExpenseTotalsCalculator()

    init() {}

    /// The period's shifts, summarised with **no expense records in play**.
    ///
    /// For a caller that holds none: the result reports no recorded expenses and
    /// no net figure, which is exactly what such a caller is entitled to say.
    /// The screen and the export both pass their expenses.
    func metrics(of records: some Sequence<PeriodShiftRecord>, in period: ReportingPeriod) -> PeriodMetrics {
        metrics(of: records, expenses: [ExpenseRecord](), in: period)
    }

    /// Derives everything a period summary shows from the records it is given.
    ///
    /// - Parameters:
    ///   - records: candidate shifts, in any order. Records that are not
    ///     completed, and records whose `startedAt` falls outside `period`, are
    ///     excluded here — a caller may pre-filter for cost, but the rule is
    ///     applied here so it holds however the calculator is called.
    ///   - expenses: candidate expenses, in any order, selected by their own
    ///     timestamps. Independent of the shifts: an expense is never attached
    ///     to one, and a period can hold expenses with no shift beside them.
    ///   - period: the calendar span being summarised.
    func metrics(
        of records: some Sequence<PeriodShiftRecord>,
        expenses expenseRecords: some Sequence<ExpenseRecord>,
        in period: ReportingPeriod
    ) -> PeriodMetrics {
        let shifts = records.filter { $0.isCompleted && period.contains($0.startedAt) }
        let expenses = expenseCalculator.totals(of: expenseRecords, in: period)
        // A period with no completed shift still reports what it cost: a driver
        // can buy fuel on a day they did not drive, and dropping the record
        // because no shift shares its date would lose a fact they entered.
        guard !shifts.isEmpty else { return .empty(period, expenses: expenses) }

        let shiftCount = shifts.count

        let working = total(of: shifts, using: \.usableWorkingDuration, eligibleCount: shiftCount)
        let elapsed = total(of: shifts, using: \.usableElapsedDuration, eligibleCount: shiftCount)
        let active = total(of: shifts, using: \.measuredDeliveryActiveDuration, eligibleCount: shiftCount)
        let nonDelivery = total(of: shifts, using: \.nonDeliveryDuration, eligibleCount: shiftCount)

        let earnings = shifts.compactMap(\.grossEarnings)
        // The subtotal and its coverage are built once and used twice: the
        // period's own earnings figure, and the earnings half of the net after
        // recorded expenses. Deriving the second from anything else would let
        // the two disagree.
        let recordedGrossEarnings = earnings.isEmpty ? nil : earnings.reduce(Money.zero, +)
        let earningsCoverage = MetricCoverage(contributingCount: earnings.count, eligibleCount: shiftCount)

        let waits = shifts.flatMap(\.pickupWaits)
        let waitMetrics = PickupWaitCalculator().metrics(of: waits)
        let deliveryEarnings = shifts.flatMap(\.recordedDeliveryEarnings)
        let tips = shifts.flatMap(\.recordedAdditionalTips)

        return PeriodMetrics(
            period: period,
            completedShiftCount: shiftCount,
            workingDuration: working.value,
            workingCoverage: working.coverage,
            // The sum of the amounts that were recorded, over the count that
            // recorded them. Absent — not zero — when nobody recorded one.
            recordedGrossEarnings: recordedGrossEarnings,
            earningsCoverage: earningsCoverage,
            deliveryActiveDuration: active.value,
            deliveryActiveCoverage: active.coverage,
            nonDeliveryDuration: nonDelivery.value,
            nonDeliveryCoverage: nonDelivery.coverage,
            recordedDistance: Self.distance(of: shifts),
            routeCoverage: Self.routeCoverage(of: shifts),
            deliverySummary: DeliverySummary(combining: shifts.map(\.deliverySummary)),
            pickupPlaceCount: shifts.reduce(into: Set<UUID>()) { $0.formUnion($1.pickupPlaceIDs) }.count,
            medianPickupWait: waitMetrics.medianDuration,
            pickupWaitSampleCount: waitMetrics.sampleCount,
            parkRecordedPickupCount: waitMetrics.parkRecordedPickupCount,
            resumeRecordedPickupCount: waitMetrics.resumeRecordedPickupCount,
            recordedDeliveryEarnings: deliveryEarnings.isEmpty ? nil : deliveryEarnings.reduce(Money.zero, +),
            deliveryEarningsCoverage: MetricCoverage(
                contributingCount: deliveryEarnings.count,
                eligibleCount: shifts.reduce(0) { $0 + $1.terminalDeliveryCount }
            ),
            expenses: expenses,
            // The shift subtotal less the recorded costs, and only when both
            // halves exist. Nothing here divides an expense among shifts,
            // deliveries or miles — see ``ExpenseTotalsCalculator``.
            netAfterRecordedExpenses: expenseCalculator.net(
                of: recordedGrossEarnings,
                coverage: earningsCoverage,
                after: expenses
            ),
            grossPerWorkingHour: Self.hourlyRate(
                of: shifts,
                eligibleCount: shiftCount,
                seconds: \.usableWorkingDuration
            ),
            grossPerDeliveryActiveHour: Self.hourlyRate(
                of: shifts,
                eligibleCount: shiftCount,
                seconds: \.measuredDeliveryActiveDuration
            ),
            grossPerRecordedMile: Self.mileageRate(of: shifts, eligibleCount: shiftCount),
            // The subset that recorded enough to be estimated, and the subset of
            // *that* which also recorded an amount. Neither is assumed to be the
            // period, which is the whole point of both types.
            fuel: Self.fuel(of: shifts),
            estimatedNetAfterFuel: Self.estimatedNet(of: shifts),
            hourlyTarget: PeriodHourlyTargetSummary(
                withTarget: shifts.filter(\.hasHourlyTarget).count,
                compared: shifts.filter { $0.hourlyTargetComparison != nil }.count,
                atOrAbove: shifts.filter { $0.hourlyTargetComparison.map { $0.standing != .below } == true }.count
            ),
            recordedAdditionalTips: tips.isEmpty ? nil : tips.reduce(Money.zero, +),
            additionalTipCount: tips.count,
            elapsedDuration: elapsed.value,
            elapsedCoverage: elapsed.coverage,
            // Each delivered delivery once, by the same delivered count the
            // delivery summary reports, so the two can never disagree.
            deliveryDurations: DeliveryDurationDistribution(
                durations: shifts.flatMap(\.deliveryDurations),
                deliveredCount: shifts.reduce(0) { $0 + $1.deliverySummary.completed }
            )
        )
    }

    // MARK: Fuel

    /// The period's estimated fuel, over the shifts that have an estimate.
    ///
    /// **Nothing is estimated here.** Each shift arrives carrying the estimate
    /// ``FuelEstimateCalculator`` derived for it, under the assumptions that
    /// shift recorded, so this adds up figures rather than working any out. A
    /// shift with no estimate contributes nothing and is counted as uncovered;
    /// it never contributes a zero.
    private static func fuel(of shifts: [PeriodShiftRecord]) -> PeriodFuelEstimate {
        let covered = shifts.filter { $0.fuelEstimate.consumption != nil }
        let consumptions = covered.compactMap(\.fuelEstimate.consumption)

        return PeriodFuelEstimate(
            estimatedCost: consumptions.isEmpty ? nil : consumptions.map(\.cost).reduce(Money.zero, +),
            estimatedGallons: consumptions.isEmpty ? nil : consumptions.reduce(Decimal.zero) { $0 + $1.gallons },
            shiftCoverage: MetricCoverage(contributingCount: covered.count, eligibleCount: shifts.count),
            coveredDistance: distance(of: covered),
            totalDistance: distance(of: shifts),
            isAnyRoutePartial: consumptions.contains { $0.isRoutePartial },
            assumptions: PeriodFuelAssumptions(consumptions: consumptions)
        )
    }

    /// The period's estimated net after fuel, over the shifts that recorded
    /// **both** an amount and enough to be estimated.
    ///
    /// The paired-subset rule, which every rate in this app already follows,
    /// applied to a subtraction. `period earnings - period estimated fuel` is
    /// the tempting alternative and is wrong exactly when the two have different
    /// coverage: it takes a figure from four shifts off a figure from six.
    ///
    /// **No expense is in it.** An `Expense` has no shift, and a recorded `fuel`
    /// purchase may describe the same fuel this estimates, so subtracting both
    /// under one label would count it twice. Net after recorded expenses stays
    /// its own figure, beside this one and never combined with it.
    private static func estimatedNet(of shifts: [PeriodShiftRecord]) -> PeriodEstimatedNet {
        guard !shifts.isEmpty else { return .none }

        let paired = shifts.filter { $0.grossEarnings != nil && $0.fuelEstimate.consumption != nil }
        let coverage = MetricCoverage(contributingCount: paired.count, eligibleCount: shifts.count)

        guard !paired.isEmpty else {
            return PeriodEstimatedNet(
                recordedEarnings: nil,
                estimatedFuel: nil,
                amount: nil,
                coverage: coverage,
                unavailability: .noShiftHasBoth,
                isAnyRoutePartial: false
            )
        }

        let earnings = paired.compactMap(\.grossEarnings).reduce(Money.zero, +)
        let consumptions = paired.compactMap(\.fuelEstimate.consumption)
        let fuel = consumptions.map(\.cost).reduce(Money.zero, +)

        return PeriodEstimatedNet(
            recordedEarnings: earnings,
            estimatedFuel: fuel,
            amount: earnings - fuel,
            coverage: coverage,
            unavailability: nil,
            isAnyRoutePartial: consumptions.contains { $0.isRoutePartial },
            perWorkingHour: estimatedNetHourlyRate(of: shifts),
            perRecordedMile: estimatedNetMileageRate(of: shifts)
        )
    }

    /// The paired net after fuel per working hour: shifts with an amount, an
    /// estimate and working time, summed before dividing.
    private static func estimatedNetHourlyRate(of shifts: [PeriodShiftRecord]) -> PeriodRate {
        var net = Money.zero
        var seconds: TimeInterval = 0
        var contributing = 0
        for shift in shifts {
            guard let earnings = shift.grossEarnings, let fuel = shift.fuelEstimate.cost,
                  let working = shift.usableWorkingDuration, working > 0 else { continue }
            net = net + (earnings - fuel)
            seconds += working
            contributing += 1
        }
        let coverage = MetricCoverage(contributingCount: contributing, eligibleCount: shifts.count)
        guard contributing > 0, let rate = ShiftMetricsCalculator.grossPerHour(of: net, over: seconds) else {
            return PeriodRate(amount: nil, coverage: coverage)
        }
        return PeriodRate(amount: rate, coverage: coverage)
    }

    /// The paired net after fuel per recorded mile: shifts with an amount, an
    /// estimate and miles greater than zero, summed before dividing. The miles
    /// are the estimate's own, so both halves describe the same route.
    private static func estimatedNetMileageRate(of shifts: [PeriodShiftRecord]) -> PeriodRate {
        var net = Money.zero
        var miles = Decimal.zero
        var contributing = 0
        for shift in shifts {
            guard let earnings = shift.grossEarnings, let consumption = shift.fuelEstimate.consumption,
                  consumption.recordedMiles > 0 else { continue }
            net = net + (earnings - consumption.cost)
            miles += consumption.recordedMiles
            contributing += 1
        }
        let coverage = MetricCoverage(contributingCount: contributing, eligibleCount: shifts.count)
        guard contributing > 0, let rate = net.divided(by: miles, scale: ShiftMetricsCalculator.rateScale) else {
            return PeriodRate(amount: nil, coverage: coverage)
        }
        return PeriodRate(amount: rate, coverage: coverage)
    }

    // MARK: Durations

    /// Adds up one duration across the shifts that have it, keeping the count
    /// that did.
    ///
    /// Absent rather than zero when nothing contributed: a period whose shifts
    /// recorded no measurable delivery active time is not a period in which no
    /// time was spent on deliveries.
    private func total(
        of shifts: [PeriodShiftRecord],
        using duration: (PeriodShiftRecord) -> TimeInterval?,
        eligibleCount: Int
    ) -> (value: TimeInterval?, coverage: MetricCoverage) {
        let durations = shifts.compactMap(duration)
        let coverage = MetricCoverage(contributingCount: durations.count, eligibleCount: eligibleCount)
        return (durations.isEmpty ? nil : durations.reduce(0, +), coverage)
    }

    // MARK: Mileage

    /// The period's route, summed from its shifts' routes.
    ///
    /// The counts are added as well as the metres: segments and gaps are facts
    /// about capture, and a period's totals of them are facts about the period's
    /// capture. A shift with nothing measurable contributes a zero distance
    /// because it *has* nothing, and ``PeriodMetrics/routeCoverage`` is what
    /// keeps that from reading as a shift that drove nowhere.
    private static func distance(of shifts: [PeriodShiftRecord]) -> RouteDistance {
        RouteDistance(
            metres: shifts.reduce(0) { $0 + $1.recordedDistance.metres },
            segmentCount: shifts.reduce(0) { $0 + $1.recordedDistance.segmentCount },
            gapCount: shifts.reduce(0) { $0 + $1.recordedDistance.gapCount },
            usableSampleCount: shifts.reduce(0) { $0 + $1.recordedDistance.usableSampleCount },
            usesInferredContinuity: shifts.contains { $0.recordedDistance.usesInferredContinuity }
        )
    }

    private static func routeCoverage(of shifts: [PeriodShiftRecord]) -> PeriodRouteCoverage {
        let measured = shifts.filter(\.recordedDistance.isMeasured)
        return PeriodRouteCoverage(
            measuredShiftCount: measured.count,
            // Only a route that measured something can be *partial*: a shift
            // with no usable route is missing entirely, which the unmeasurable
            // count already states and which "partial" would understate.
            partialShiftCount: measured.filter(\.recordedDistance.isPartial).count,
            unmeasurableShiftCount: shifts.count - measured.count,
            totalShiftCount: shifts.count
        )
    }

    // MARK: Rates

    /// Gross earnings per hour, over the shifts that carry both an amount and a
    /// positive duration.
    ///
    /// The paired subset is the whole point: a shift whose amount is missing
    /// contributes neither its amount nor its hours, and a shift whose hours
    /// cannot be measured contributes neither either. Taking one half from one
    /// shift and the other from another would produce a figure describing no
    /// period at all.
    ///
    /// A recorded `$0.00` is a real numerator and stays in. A duration of zero
    /// is not a denominator and takes its shift out with it.
    private static func hourlyRate(
        of shifts: [PeriodShiftRecord],
        eligibleCount: Int,
        seconds: (PeriodShiftRecord) -> TimeInterval?
    ) -> PeriodRate {
        var total = Money.zero
        var duration: TimeInterval = 0
        var contributing = 0

        for shift in shifts {
            guard let earnings = shift.grossEarnings, let shiftSeconds = seconds(shift), shiftSeconds > 0 else {
                continue
            }
            total = total + earnings
            duration += shiftSeconds
            contributing += 1
        }

        let coverage = MetricCoverage(contributingCount: contributing, eligibleCount: eligibleCount)
        guard contributing > 0, let rate = ShiftMetricsCalculator.grossPerHour(of: total, over: duration) else {
            return PeriodRate(amount: nil, coverage: coverage)
        }
        return PeriodRate(amount: rate, coverage: coverage)
    }

    /// Gross earnings per recorded mile, over the shifts that carry both an
    /// amount and a positive measurable recorded distance.
    private static func mileageRate(of shifts: [PeriodShiftRecord], eligibleCount: Int) -> PeriodRate {
        var total = Money.zero
        var miles: Double = 0
        var contributing = 0

        for shift in shifts {
            guard let earnings = shift.grossEarnings, let shiftMiles = shift.positiveRecordedMiles else { continue }
            total = total + earnings
            miles += shiftMiles
            contributing += 1
        }

        let coverage = MetricCoverage(contributingCount: contributing, eligibleCount: eligibleCount)
        guard contributing > 0, let rate = ShiftMetricsCalculator.grossPerMile(of: total, over: miles) else {
            return PeriodRate(amount: nil, coverage: coverage)
        }
        return PeriodRate(amount: rate, coverage: coverage)
    }
}

extension Shift {
    /// This shift, reduced to the facts a period summary aggregates.
    ///
    /// The adapter between the model and ``PeriodMetricsCalculator``, holding no
    /// rule of its own: it reads the shift's recorded facts and hands them over.
    ///
    /// `recordedDistance` is passed in rather than measured here for the reason
    /// ``Shift/metrics(for:using:)`` takes it — measuring a route walks every
    /// position it holds, and a period can hold a week of them, so the caller
    /// measures once, off the main path, and reuses the result.
    func periodRecord(for recordedDistance: RouteDistance) -> PeriodShiftRecord {
        let deliveries = deliveriesInOrder

        return PeriodShiftRecord(
            startedAt: startedAt,
            isCompleted: !isActive,
            workingDuration: completedWorkingDuration,
            grossEarnings: grossEarnings,
            recordedDistance: recordedDistance,
            deliveryActiveTime: deliveryActiveTime(),
            deliverySummary: deliverySummary,
            pickupWaits: deliveries.compactMap(PickupWaitSample.init),
            pickupPlaceIDs: Set(deliveries.compactMap { $0.pickupPlace?.id }),
            // Effective earnings, so a delivery's tips are counted as the
            // earnings they are. A delivery with no platform amount contributes
            // nothing at all and is counted as uncovered below, exactly as it
            // was before tips existed.
            recordedDeliveryEarnings: deliveries.compactMap { $0.effectiveEarnings.amount },
            // The same deliveries' tips, so the tip subtotal is always a part
            // of the delivery subtotal above.
            recordedAdditionalTips: deliveries.flatMap { delivery in
                let earnings = delivery.effectiveEarnings
                return earnings.isRecorded ? earnings.additionalTips : []
            },
            terminalDeliveryCount: deliveries.filter(\.state.isFinished).count,
            // The shift's own estimate, over the route measurement the caller
            // already has. Nothing here reads a current default: a finished
            // shift is estimated under the pair it recorded.
            fuelEstimate: fuelEstimate(for: recordedDistance),
            hasHourlyTarget: hourlyTarget != nil,
            // The shift's own rate, by the one definition, against the target
            // it recorded. Nothing here reads the current setting.
            hourlyTargetComparison: hourlyTargetComparison(for: recordedDistance),
            elapsedDuration: completedDuration,
            deliveryDurations: deliveries.compactMap {
                DeliveryDurationDistribution.sample(state: $0.state, acceptedAt: $0.acceptedAt, deliveredAt: $0.deliveredAt)
            }
        )
    }
}
