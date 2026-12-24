#if DEBUG
import Foundation
import SwiftData
import SwiftUI

/// Synthetic data and services for SwiftUI previews. Never contains real driver
/// history, and never a real coordinate.
enum PreviewSupport {
    static func emptyContainer() -> ModelContainer {
        // Previews cannot meaningfully recover from a container failure.
        try! ModelContainerFactory.makeInMemoryContainer()
    }

    /// The instant the seeded-history fixtures hang their offsets from: **09:00
    /// on the Tuesday of the current History week**.
    ///
    /// ## Why these fixtures stopped being pinned to an epoch constant
    ///
    /// History is scoped to the current Monday-to-Sunday week, so a fixture
    /// dated in 2025 now opens the app on an empty week with everything it
    /// seeded behind View Older Weeks. That is the same problem the period
    /// fixtures already had, and this is the same answer they gave: keep the
    /// offsets fixed and move only the anchor.
    ///
    /// ## Why the Tuesday, and why 09:00
    ///
    /// The offsets below reach as far as 30 hours back, so the anchor has to sit
    /// at least that far into the week for everything to land inside it.
    /// Tuesday 09:00 is 33 hours after Monday 00:00, which clears it, and it is
    /// derived from the week rather than from `now`, so a fixture holds the same
    /// shape whichever day of the week the suite is run on.
    ///
    /// It is a whole hour of wall-clock time in the driver's own calendar, which
    /// is what the paused-history fixture needs for its pauses to land on clean
    /// minutes.
    ///
    /// One consequence, and it is deliberate: a suite run in the first hours of
    /// a Monday seeds synthetic shifts a little way into the future. Determinism
    /// is worth more here than a fixture that would otherwise have to choose
    /// between straddling the week boundary and changing shape by weekday, and
    /// nothing in the app reads a completed shift's date as a claim about the
    /// past.
    static func historyWeekReference(
        now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Date {
        guard let week = HistoryWeek(containing: now, calendar: calendar),
              let anchor = HistoryWeek.mondayFirst(calendar)
                  .date(byAdding: DateComponents(day: 1, hour: 9), to: week.start) else { return now }
        return anchor
    }

    /// The instant the fixtures holding a **running** shift hang their offsets
    /// from: **now**.
    ///
    /// ## Why this is not ``historyWeekReference(now:calendar:)``
    ///
    /// It was, and it was wrong in a way nothing noticed until a figure derived
    /// from a running delivery's own age went on screen. The history anchor is
    /// Tuesday 09:00 of the current week, so a suite run on a Thursday opened
    /// these fixtures on a shift that had been "running" for two days, with
    /// deliveries accepted two days ago. Nothing read those ages, so nothing
    /// failed; the moment anything does, a fixture's shape depends on which
    /// weekday the suite happens to run.
    ///
    /// Anchoring on `now` keeps every offset below fixed **relative to the
    /// launch**, which is the determinism these fixtures actually need: the same
    /// shift length, the same delivery ages and the same lifecycle spacing every
    /// run. Nothing here asserts an absolute clock time, and a running shift
    /// belongs to no reporting period until it ends.
    ///
    /// ## What the old anchor was protecting, and why `now` protects it too
    ///
    /// A journey that **ends** one of these shifts finalises a shift carrying
    /// this `startedAt`, and History shows the current Monday-to-Sunday week
    /// only, so a shift dated outside it lands behind `View Older Weeks` instead
    /// of in the list the journey is about to read. `now` is inside the current
    /// week by definition, which is a stronger guarantee than the old `min`
    /// gave: it also removes the window in the first 90 minutes of a Monday
    /// where the offsets reached back past the week's own start, and the case
    /// where a running shift was dated in the future.
    ///
    /// It takes no calendar, unlike the history anchor: there is no week to
    /// derive a Tuesday from any more.
    static func runningShiftReference(now: Date = .now) -> Date { now }

    static func populatedContainer(
        referenceDate: Date = historyWeekReference(),
        includingActiveShift: Bool = true
    ) -> ModelContainer {
        // Previews cannot meaningfully recover from a container failure.
        try! seededHistoryContainer(referenceDate: referenceDate, includingActiveShift: includingActiveShift)
    }

    /// The same synthetic history, built through a throwing call so a UI test
    /// launch can report a store failure rather than trapping inside it.
    static func seededHistoryContainer(
        referenceDate: Date = historyWeekReference(),
        includingActiveShift: Bool = true
    ) throws -> ModelContainer {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)

        let completed = Shift(startedAt: referenceDate.addingTimeInterval(-4 * 3600))
        try? completed.end(at: referenceDate.addingTimeInterval(-3600))

        let earlier = Shift(startedAt: referenceDate.addingTimeInterval(-30 * 3600))
        try? earlier.end(at: referenceDate.addingTimeInterval(-25 * 3600))

        // One shift with an amount recorded and one without, so both the
        // recorded figure and the "Add Earnings" affordance are visible. The
        // amount is invented for the preview, like every other value here.
        try? completed.setGrossEarnings(Money(minorUnits: 8625))

        var shifts = [completed, earlier]
        if includingActiveShift {
            shifts.append(Shift(startedAt: referenceDate.addingTimeInterval(-1800)))
        }

        for shift in shifts {
            context.insert(shift)
        }

        // The most recent completed shift gets a short synthetic route in two
        // capture sessions, so the history row shows a measured, partial
        // distance. The older one keeps no route, so the "nothing to measure"
        // wording is visible too.
        for sample in syntheticRoute(from: completed.startedAt) {
            context.insert(sample.attached(to: completed))
        }

        // Two completed deliveries and one cancelled, so the detail screen shows
        // a delivered lifecycle, a cancelled one, both derived intervals, and a
        // pair whose lifecycles overlap. Every timestamp is an invented offset
        // from the fixture's start.
        let deliveries = syntheticDeliveries(in: completed, from: completed.startedAt, context: context)
        for delivery in deliveries {
            context.insert(delivery)
        }

        // Two of the three name the same pickup place, which is what a reused
        // local place looks like in history.
        attachPickupPlaces(to: deliveries, in: context, at: completed.startedAt)

        // Two of the three carry an invented amount and one carries none, so
        // the three states a delivery can be in — recorded, not recorded, and
        // recorded on a delivery that overlapped another — are all on screen.
        attachDeliveryEarnings(to: deliveries)

        try? context.save()

        return container
    }

    /// A throwaway store holding a running shift with **two** deliveries in
    /// progress at once, at different points in their lifecycles.
    ///
    /// This is the state a relaunch recovers into for a driver working stacked
    /// orders, and the shape that makes the interesting claims assertable
    /// through the interface: two cards, each offering its own next step,
    /// advancing one leaving the other alone, and a shift end refused while
    /// either is unfinished.
    /// A delivery in a one-delivery offer of its own, which is exactly what one
    /// tap on Start Delivery records.
    ///
    /// Every fixture below goes through it rather than building a `Delivery`
    /// directly, so a seeded store has the shape a real one has: no delivery in
    /// it is left holding no offer. It records through
    /// ``Shift/beginOffer(deliveryCount:sharing:at:)``, the app's own creation path, so
    /// a fixture cannot drift into a grouping the app could not produce.
    ///
    /// The offer is inserted here and the delivery is returned for the caller to
    /// insert, which is the shape every fixture already reads in.
    ///
    /// The pair is built directly rather than through
    /// ``Shift/beginOffer(deliveryCount:sharing:at:)`` because many of the fixtures
    /// below assemble a shift that has **already ended**, which that method
    /// rightly refuses: they describe the stored state of work that happened
    /// rather than replaying it. What the method guarantees is kept here by
    /// construction, since the offer and its delivery are made together and
    /// share the shift and the instant.
    @discardableResult
    private static func insertedDelivery(
        on shift: Shift,
        acceptedAt: Date,
        in context: ModelContext
    ) -> Delivery {
        let offer = Offer(shift: shift, acceptedAt: acceptedAt)
        context.insert(offer)
        return Delivery(shift: shift, offer: offer, acceptedAt: acceptedAt)
    }

    /// One offer holding several deliveries, all inserted, which is what the
    /// driver records when they say an accepted offer contained more than one.
    ///
    /// They are returned **in the order the shift numbers them**, not in the
    /// order they were created. The deliveries of one offer share an acceptance
    /// instant, so their order is settled by the identity tie-break in
    /// ``Delivery/acceptedBefore(_:_:)``, and a fixture that advanced
    /// `deliveries[0]` by creation order would be advancing a delivery whose
    /// number changes from run to run.
    @discardableResult
    private static func insertedOffer(
        on shift: Shift,
        deliveryCount: Int,
        acceptedAt: Date,
        in context: ModelContext
    ) -> [Delivery] {
        let offer = Offer(shift: shift, acceptedAt: acceptedAt)
        context.insert(offer)
        let deliveries = (0..<deliveryCount).map { _ in
            Delivery(shift: shift, offer: offer, acceptedAt: acceptedAt)
        }
        for delivery in deliveries { context.insert(delivery) }
        return deliveries.sorted(by: Delivery.acceptedBefore)
    }

    static func activeDeliveryContainer(
        referenceDate: Date = runningShiftReference()
    ) -> ModelContainer {
        // Previews cannot meaningfully recover from a container failure.
        try! seededActiveDeliveryContainer(referenceDate: referenceDate)
    }

    /// The same fixture, built through a throwing call so a UI test launch can
    /// report a store failure rather than trapping inside it.
    ///
    /// The three deliveries are numbered by acceptance, so the shift holds
    /// `Delivery 1` delivered, `Delivery 2` accepted and `Delivery 3` picked up.
    /// Every timestamp is an invented offset from the fixture's reference date.
    static func seededActiveDeliveryContainer(
        referenceDate: Date = runningShiftReference()
    ) throws -> ModelContainer {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)

        let shift = Shift(startedAt: referenceDate.addingTimeInterval(-5400))
        context.insert(shift)

        // One delivery already completed in this shift, so the status line has a
        // count to state alongside the two still running.
        let finished = insertedDelivery(on: shift, acceptedAt: referenceDate.addingTimeInterval(-5000), in: context)
        try? finished.markArrivedAtPickup(at: referenceDate.addingTimeInterval(-4700))
        try? finished.markPickedUp(at: referenceDate.addingTimeInterval(-4300))
        try? finished.markDelivered(at: referenceDate.addingTimeInterval(-3800))
        context.insert(finished)

        // Accepted and no further: its next step is arriving at the pickup.
        let accepted = insertedDelivery(on: shift, acceptedAt: referenceDate.addingTimeInterval(-1500), in: context)
        context.insert(accepted)

        // Accepted later but already in the car, which is exactly why the two
        // cards cannot share one control: the later delivery is further along.
        let carrying = insertedDelivery(on: shift, acceptedAt: referenceDate.addingTimeInterval(-900), in: context)
        try? carrying.markArrivedAtPickup(at: referenceDate.addingTimeInterval(-600))
        try? carrying.markPickedUp(at: referenceDate.addingTimeInterval(-240))
        context.insert(carrying)

        // One of the running deliveries already names a place and one does not,
        // so both states of the card's secondary control are on screen at once.
        if let name = try? PickupPlaceName(SyntheticPickupPlace.noodles) {
            let place = PickupPlace(name: name, createdAt: referenceDate.addingTimeInterval(-5000))
            context.insert(place)
            carrying.setPickupPlace(place)
        }

        try? context.save()

        return container
    }

    // MARK: Expected pay

    /// A throwaway store holding a running shift with **two** deliveries waiting
    /// at their pickups, alike in every way except that one of them records what
    /// it is expected to pay.
    ///
    /// The shift holds, in acceptance order, `Delivery 1` with an expected
    /// `$8.50` and `Delivery 2` with no expected amount at all. Neither has been
    /// picked up, so each is two taps from delivered, and neither can carry a
    /// recorded gross amount yet: a running delivery is refused one.
    ///
    /// Why the pair rather than a single delivery. An expectation can only be
    /// entered while the delivery is in progress, so it cannot be reached from
    /// any completed-shift fixture; and what the feature has to be judged on is
    /// the difference between a delivery that carries one and a delivery that
    /// does not, at the same moment in the same shift. Two identical deliveries
    /// are the smallest state that holds both, and they are deliberately left at
    /// the same lifecycle point so that nothing but the amount can explain a
    /// difference in what the app does with them.
    ///
    /// No preview twin, because no preview needs one: this fixture exists for
    /// the expected-pay journeys and the editors have their own previews
    /// already. Debug builds only, and in memory, like every fixture here. The
    /// amount and the offsets are invented.
    static func seededExpectedPayContainer(
        referenceDate: Date = runningShiftReference()
    ) throws -> ModelContainer {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)

        let shift = Shift(startedAt: referenceDate.addingTimeInterval(-5400))
        context.insert(shift)

        // Waiting at the pickup with an amount recorded: the state the feature
        // was designed around, since the figure an offer showed is on the phone
        // at the kerb and gone by the evening.
        //
        // Twenty minutes at the pickup, comfortably inside
        // `DeliveryProgressAssistance`'s half-hour threshold. Both of these
        // deliveries sat there for over an hour until the reminders existed,
        // which would have put an assistance card above every one of these
        // journeys and made each of them partly a journey about assistance.
        // The dedicated fixture below is where a stale delivery lives.
        let expecting = insertedDelivery(on: shift, acceptedAt: referenceDate.addingTimeInterval(-1500), in: context)
        try? expecting.markArrivedAtPickup(at: referenceDate.addingTimeInterval(-1200))
        try? expecting.setExpectedEarnings(Money(minorUnits: 850))
        context.insert(expecting)

        // The same state, with nothing recorded. A driver who never uses the
        // feature works exactly this delivery, and the journeys use it both to
        // enter an amount and to prove that a delivery without one finishes the
        // way it always did.
        let plain = insertedDelivery(on: shift, acceptedAt: referenceDate.addingTimeInterval(-1200), in: context)
        try? plain.markArrivedAtPickup(at: referenceDate.addingTimeInterval(-900))
        context.insert(plain)

        try? context.save()

        return container
    }

    /// The stacked-offer fixture, for a preview, which cannot recover from a
    /// container failure.
    static func stackedOfferContainer(
        referenceDate: Date = runningShiftReference()
    ) -> ModelContainer {
        try! seededStackedOfferContainer(referenceDate: referenceDate)
    }

    /// A throwaway store holding a running shift with **two offers**: one that
    /// contained two deliveries, and a later one that contained a single
    /// delivery.
    ///
    /// The shift holds, in acceptance order, `Delivery 1` and `Delivery 2` from
    /// one offer, and `Delivery 3` from an add-on offer accepted twenty minutes
    /// later. `Delivery 1` is already waiting at its pickup and `Delivery 2` has
    /// not arrived yet, which is the whole claim about grouping: two deliveries
    /// accepted in one act still advance on their own.
    ///
    /// Why the add-on offer is in it. One grouped offer alone would leave the
    /// heading looking like part of the panel. With a second offer on the same
    /// screen, a journey can assert that exactly one heading exists, that it
    /// names the offer it belongs to, and that the single delivery below carries
    /// none.
    ///
    /// Grouping is the one state a journey cannot reach by tapping through the
    /// app in a way that leaves it observable afterwards, which is why it is
    /// seeded rather than recorded. Debug builds only, and in memory, like every
    /// fixture here. Every offset is invented.
    static func seededStackedOfferContainer(
        referenceDate: Date = runningShiftReference()
    ) throws -> ModelContainer {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)

        let shift = Shift(startedAt: referenceDate.addingTimeInterval(-5400))
        context.insert(shift)

        // One acceptance, two deliveries, recorded through the app's own
        // creation path so the fixture cannot hold a grouping the app could not
        // produce.
        // Accepted twenty-five minutes ago and arrived at twenty, both inside
        // `DeliveryProgressAssistance`'s half-hour thresholds: a fixture that
        // tripped one would put a reminder above every journey that reads this
        // store, and each of them would become partly a journey about reminders.
        let stacked = insertedOffer(
            on: shift,
            deliveryCount: 2,
            acceptedAt: referenceDate.addingTimeInterval(-1500),
            in: context
        )
        if let first = stacked.first {
            try? first.markArrivedAtPickup(at: referenceDate.addingTimeInterval(-1200))
        }

        // Accepted later, on its own: an add-on offer is a second acceptance and
        // never an addition to the one above.
        let addOn = insertedDelivery(on: shift, acceptedAt: referenceDate.addingTimeInterval(-900), in: context)
        context.insert(addOn)

        try? context.save()

        return container
    }

    // MARK: Missed lifecycle events

    /// The missed-lifecycle fixture, for a preview, which cannot recover from a
    /// container failure.
    static func missedLifecycleContainer(
        referenceDate: Date = runningShiftReference()
    ) -> ModelContainer {
        try! seededMissedLifecycleContainer(referenceDate: referenceDate)
    }

    /// A throwaway store holding a running shift whose two deliveries have both
    /// recorded nothing for well over half an hour, in **different** states.
    ///
    /// `Delivery 1` reached its pickup 70 minutes ago and records no pickup;
    /// `Delivery 2` was accepted 55 minutes ago and records no arrival. A third,
    /// `Delivery 3`, was picked up 40 minutes ago and is the negative: a
    /// delivery already in the car is never the subject of a reminder, however
    /// long it has been carried, and a fixture without one would leave that
    /// silence untested end to end.
    ///
    /// Why a fixture rather than taps. A reminder's whole input is elapsed time,
    /// and a journey cannot wait half an hour. The states are deliberately
    /// different so that one launch shows both reminders the app has, each
    /// naming its own delivery and its own step, which is also the claim that a
    /// reminder never crosses delivery identity.
    ///
    /// Every time is invented. Debug builds only, and in memory, so it can never
    /// touch a real store.
    static func seededMissedLifecycleContainer(
        referenceDate: Date = runningShiftReference()
    ) throws -> ModelContainer {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)

        let shift = Shift(startedAt: referenceDate.addingTimeInterval(-9000))
        context.insert(shift)

        // Waiting at a pickup since long before any threshold: the reminder
        // offers `Picked Up`.
        let waiting = insertedDelivery(on: shift, acceptedAt: referenceDate.addingTimeInterval(-4500), in: context)
        try? waiting.markArrivedAtPickup(at: referenceDate.addingTimeInterval(-4200))
        context.insert(waiting)

        // Accepted and no further: the reminder offers `Arrived at Pickup`.
        let heading = insertedDelivery(on: shift, acceptedAt: referenceDate.addingTimeInterval(-3300), in: context)
        context.insert(heading)

        // Already in the car, and older than either threshold. Nothing is
        // offered for it, which is the decision the type documents: with stacked
        // orders, carrying one for an hour while delivering another is ordinary
        // work rather than a missed tap.
        let carrying = insertedDelivery(on: shift, acceptedAt: referenceDate.addingTimeInterval(-3000), in: context)
        try? carrying.markArrivedAtPickup(at: referenceDate.addingTimeInterval(-2700))
        try? carrying.markPickedUp(at: referenceDate.addingTimeInterval(-2400))
        context.insert(carrying)

        try? context.save()

        return container
    }

    static func malformedOfferContainer(
        referenceDate: Date = runningShiftReference()
    ) -> ModelContainer {
        try! seededMalformedOfferContainer(referenceDate: referenceDate)
    }

    /// A throwaway store holding a running shift with one offer of two
    /// deliveries **and an offer holding no deliveries at all**.
    ///
    /// The second is a row the app cannot produce. An offer is recorded together
    /// with its deliveries, and a correction that empties one removes it in the
    /// same write, so this shape reaches a store only through a fault or a
    /// migration this build has not met. It is seeded anyway, because the
    /// correction screen has to read whatever the store actually holds: an
    /// interface that falls over on an anomalous row turns a recoverable fault
    /// into a driver who cannot reach their own history.
    ///
    /// It is accepted **after** the real offer, so the real one is still the
    /// shift's first offer and everything numbered reads as it does elsewhere.
    ///
    /// Debug builds only, and in memory. Every offset is invented.
    static func seededMalformedOfferContainer(
        referenceDate: Date = runningShiftReference()
    ) throws -> ModelContainer {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)

        let shift = Shift(startedAt: referenceDate.addingTimeInterval(-5400))
        context.insert(shift)

        // Inside the assistance thresholds, for the reason the fixture above is.
        let stacked = insertedOffer(
            on: shift,
            deliveryCount: 2,
            acceptedAt: referenceDate.addingTimeInterval(-1500),
            in: context
        )
        if let first = stacked.first {
            try? first.markArrivedAtPickup(at: referenceDate.addingTimeInterval(-1200))
        }

        // The anomaly, inserted directly, which is the only way to reach one.
        context.insert(Offer(shift: shift, acceptedAt: referenceDate.addingTimeInterval(-900)))

        try? context.save()

        return container
    }

    // MARK: Period summaries

    /// A throwaway store holding a week of synthetic completed shifts, built
    /// around **today** rather than a fixed instant.
    ///
    /// Every other fixture in this file is pinned to one epoch date, which is
    /// what makes them repeatable. A period summary cannot be: the screen shows
    /// the day and week the driver is actually in, so a fixture anchored to 2025
    /// would open on an empty period and prove nothing. The offsets below are
    /// still fixed — only their anchor moves.
    ///
    /// What the fixture is built to show:
    ///
    /// | Shift | When | Amount | Route | Deliveries |
    /// | --- | --- | --- | --- | --- |
    /// | 1 | today, 3 hours | `$86.25` | measured, partial | 3 delivered, 1 cancelled |
    /// | 2 | today, 2 hours | none | none recorded | none |
    /// | 3 | earlier this week, 5 hours | `$120.00` | measured, partial | 2 delivered |
    ///
    /// Both measured routes are partial, and that is not an accident of the
    /// fixture: a short synthetic route inside a multi-hour shift leaves the rest
    /// of the shift unaccounted for, which is exactly what an interrupted
    /// recording does to a real one.
    ///
    /// So the day shows an amount over **1 of 2** shifts and the week over
    /// **2 of 3** — coverage that is visibly incomplete, which is the state the
    /// screen exists to report honestly. The recorded waits are 6, 11 and 41
    /// minutes today and 8 and 20 more across the week, so the median is 11
    /// minutes either way while the sample count changes.
    ///
    /// Three invented expenses sit alongside, dated rather than attached to any
    /// of those shifts:
    ///
    /// | Expense | When | Category |
    /// | --- | --- | --- |
    /// | `$42.10` | today | fuel |
    /// | `$6.50` | today | parking and tolls |
    /// | `$89.99` | earlier this week | maintenance |
    ///
    /// The day therefore records `$48.60` of costs against `$86.25` of gross
    /// earnings — `$37.65` net after recorded expenses — and the week `$138.59`
    /// against `$206.25`, leaving `$67.66`.
    ///
    /// **Only the first shift records fuel assumptions** (an invented `28.5` MPG
    /// at an invented `$3.19` a gallon), so the period's estimated fuel covers
    /// one of the day's two completed shifts and one of the week's three. That
    /// partial coverage is the point: it is what the screen has to state rather
    /// than round off. The recorded fuel expense above sits beside the estimate
    /// and is never added to it.
    static func periodSummaryContainer(now: Date = .now) -> ModelContainer {
        // Previews cannot meaningfully recover from a container failure.
        try! seededPeriodSummaryContainer(now: now)
    }

    /// Bounded Insights fixture, with sparse earnings, explicit zero and active work.
    static func seededInsightsContainer(now: Date = .now) throws -> ModelContainer {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = container.mainContext
        let calendar = Calendar.autoupdatingCurrent
        guard let window = InsightsWindow(endingAt: now, calendar: calendar) else { return container }
        for (index, week) in window.weeks.enumerated() where index != 2 {
            for item in 0..<3 {
                let start = week.start.addingTimeInterval(Double(item * 18000))
                let shift = Shift(startedAt: start)
                context.insert(shift)
                try shift.end(at: start.addingTimeInterval(14400))
                if item < 2 || index != 7 {
                    try shift.setGrossEarnings(index == 6 ? .zero : Money(amount: Decimal((index + 1) * 15)))
                }
            }
            for (categoryIndex, category) in ExpenseCategory.allCases.enumerated() {
                context.insert(try Expense(occurredAt: week.start, amount: Money(minorUnits: categoryIndex * 2550), category: category))
            }
        }
        context.insert(Shift(startedAt: now.addingTimeInterval(-120)))
        try context.save()
        return container
    }

    /// The period fixture throws so a UI launch can report a store failure.
    static func seededPeriodSummaryContainer(
        now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) throws -> ModelContainer {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)

        let today = calendar.startOfDay(for: now)

        // A day in this week that is not today, so the day and the week views
        // differ. Derive it from the shared Monday-to-Sunday reporting policy.
        let otherDay = otherDayThisWeek(from: today, now: now, calendar: calendar)

        // Today, three hours, with an amount and a partial route.
        //
        // **The only shift here that records fuel assumptions**, which is what
        // makes the period's estimated fuel partially covered: the day holds two
        // completed shifts and the week three, and exactly one of them can be
        // estimated. A fixture where every shift were covered would let a
        // coverage bug pass unnoticed.
        let first = shift(startingAt: today.addingTimeInterval(9 * 3600), hours: 3, in: context)
        try? first.setGrossEarnings(Money(minorUnits: 8625))
        try? first.setFuelAssumptions(
            milesPerGallon: Decimal(string: "28.5", locale: Locale(identifier: "en_US_POSIX")),
            gasPricePerGallon: Money(minorUnits: 319)
        )
        for sample in syntheticRoute(from: first.startedAt) {
            context.insert(sample.attached(to: first))
        }
        seedDeliveries(
            in: first,
            waitsInMinutes: [6, 11, 41],
            cancelling: true,
            placeNames: [SyntheticPickupPlace.noodles, SyntheticPickupPlace.diner],
            context: context
        )

        // Today, two hours, with neither an amount nor a route: the shift that
        // makes every coverage figure on the screen incomplete.
        _ = shift(startingAt: today.addingTimeInterval(14 * 3600), hours: 2, in: context)

        // Earlier this week, five hours, with an amount and a route of its own.
        let third = shift(startingAt: otherDay.addingTimeInterval(10 * 3600), hours: 5, in: context)
        try? third.setGrossEarnings(Money(minorUnits: 12_000))
        for sample in syntheticRoute(from: third.startedAt, sessions: 1) {
            context.insert(sample.attached(to: third))
        }
        // The same two invented places again, so the period counts places rather
        // than deliveries: five deliveries here name two places between them.
        seedDeliveries(
            in: third,
            waitsInMinutes: [8, 20],
            cancelling: false,
            placeNames: [SyntheticPickupPlace.noodles],
            context: context
        )

        // Three invented costs, dated rather than attached to any of the shifts
        // above: two today and one earlier in the week, in three categories.
        //
        // The figures are chosen so the day and the week say different things
        // and neither is a round number that could be mistaken for a
        // placeholder. Today: $42.10 + $6.50 = $48.60 recorded, against $86.25
        // of recorded gross earnings, so the net after recorded expenses is
        // $37.65. The week adds $89.99, so $138.59 against $206.25 leaves
        // $67.66.
        seedExpenses(
            [
                (
                    today.addingTimeInterval(8 * 3600 + 1_800),
                    Money(minorUnits: 4_210),
                    .fuel,
                    "Half tank before the lunch rush"
                ),
                (today.addingTimeInterval(12 * 3600), Money(minorUnits: 650), .parkingAndTolls, ""),
                (otherDay.addingTimeInterval(9 * 3600), Money(minorUnits: 8_999), .maintenance, "Oil change")
            ],
            in: context
        )

        try? context.save()

        return container
    }

    /// Inserts synthetic expenses.
    ///
    /// Every amount, date and note here is invented. An expense carries no shift
    /// and no delivery, which is why this takes none: the fixture dates them and
    /// nothing else relates them to the work above.
    static func periodComparisonContainer(now: Date = .now) -> ModelContainer {
        // Previews cannot meaningfully recover from a container failure.
        try! seededPeriodComparisonContainer(now: now)
    }

    /// Three consecutive days of synthetic completed shifts, anchored to today,
    /// for reading a period beside the one before it.
    ///
    /// Separate from the period-summary fixture because that one is pinned by
    /// the journeys asserting its exact figures and holds nothing before this
    /// week. The days here are chosen so that each of the three answers a
    /// comparison differently:
    ///
    /// - **today**: four hours paying `$100.00`, plus a two-hour shift with no
    ///   amount. The day is still in progress and its earnings cover one shift
    ///   of two, so no percentage may be stated against it.
    /// - **yesterday**: five hours paying `$80.00`, the whole of the day's
    ///   record. Complete on both counts, and finished.
    /// - **the day before**: five hours paying `$64.00`, also complete, so
    ///   stepping back once gives `$80.00` against `$64.00` — a change of a
    ///   quarter, which is the one case a percentage is shown in.
    /// - **the day before that**: nothing, so stepping back twice shows what an
    ///   empty previous day is said to be rather than a day that earned zero.
    ///
    /// No route and no expense anywhere: mileage and cost comparisons have their
    /// own coverage rules, and this fixture is about the earnings and count
    /// rules. Debug builds only, and in memory.
    static func seededPeriodComparisonContainer(
        now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) throws -> ModelContainer {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)

        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let dayBefore = calendar.date(byAdding: .day, value: -2, to: today) ?? today

        let paid = shift(startingAt: today.addingTimeInterval(9 * 3600), hours: 4, in: context)
        try? paid.setGrossEarnings(Money(minorUnits: 10_000))
        _ = shift(startingAt: today.addingTimeInterval(15 * 3600), hours: 2, in: context)

        let earlier = shift(startingAt: yesterday.addingTimeInterval(9 * 3600), hours: 5, in: context)
        try? earlier.setGrossEarnings(Money(minorUnits: 8_000))

        let earliest = shift(startingAt: dayBefore.addingTimeInterval(9 * 3600), hours: 5, in: context)
        try? earliest.setGrossEarnings(Money(minorUnits: 6_400))

        try? context.save()

        return container
    }

    private static func seedExpenses(
        _ expenses: [(Date, Money, ExpenseCategory, String)],
        in context: ModelContext
    ) {
        for (occurredAt, amount, category, note) in expenses {
            guard let expense = try? Expense(
                occurredAt: occurredAt,
                amount: amount,
                category: category,
                noteText: note
            ) else { continue }
            context.insert(expense)
        }
    }

    /// The start of a day in the same week as `today` that is not `today`.
    ///
    /// Falls back to `today` only if the calendar cannot describe the week at
    /// all, which would make the fixture's day and week views identical rather
    /// than wrong.
    private static func otherDayThisWeek(from today: Date, now: Date, calendar: Calendar) -> Date {
        guard let week = ReportingPeriod(unit: .week, containing: now, calendar: calendar) else { return today }
        let weekStart = calendar.startOfDay(for: week.start)
        guard weekStart == today else { return weekStart }
        // Today is the first day of the week, so the second day is the one that
        // is still in this week and is not today.
        return calendar.date(byAdding: .day, value: 1, to: weekStart) ?? today
    }

    /// One completed synthetic shift, inserted and returned.
    /// A throwaway store holding completed shifts in **three different weeks**,
    /// for reading what History shows by default and what it keeps behind View
    /// Older Weeks.
    ///
    /// No other fixture can answer this. Every one of them is anchored inside
    /// one week on purpose, and a journey cannot tap its way into a shift dated
    /// last month: ending a shift records the clock. Seeding three weeks is the
    /// only way to assert end to end that the default list is scoped, that a
    /// shift outside the week is genuinely absent from it rather than merely
    /// scrolled past, and that the same shift is reachable one tap away.
    ///
    /// The amounts are what the journeys read, so each one is distinct and none
    /// of them is a figure another fixture uses:
    ///
    /// | Week | Shifts | Recorded |
    /// | --- | --- | --- |
    /// | this week, Tuesday | one | `$70.00` |
    /// | last week, Wednesday | one | `$55.00` |
    /// | three weeks ago, Tuesday and Thursday | two | `$41.00`, `$33.00` |
    ///
    /// The gap between last week and three weeks ago is deliberate: a week
    /// holding nothing must not appear as an empty group, and two shifts in one
    /// older week must appear under one heading rather than two.
    ///
    /// No route, no delivery and no expense anywhere. What is under test is
    /// which rows are on which screen, and a row's other figures have their own
    /// fixtures and their own journeys.
    ///
    /// - Parameter includingCurrentWeek: `false` seeds the older weeks alone,
    ///   which is the empty-current-week state. It is a parameter rather than a
    ///   second fixture so that both launches describe the same store minus one
    ///   shift, and a journey asserting an empty week is asserting the absence
    ///   of exactly that row.
    ///
    /// Every time and amount is invented. Debug builds only, and in memory, so
    /// it can never touch a real store.
    static func olderWeeksContainer(
        now: Date = .now,
        includingCurrentWeek: Bool = true
    ) -> ModelContainer {
        // Previews cannot meaningfully recover from a container failure.
        try! seededOlderWeeksContainer(now: now, includingCurrentWeek: includingCurrentWeek)
    }

    /// The same fixture, built through a throwing call so a UI test launch can
    /// report a store failure rather than trapping inside it.
    static func seededOlderWeeksContainer(
        now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent,
        includingCurrentWeek: Bool = true
    ) throws -> ModelContainer {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)

        let mondayFirst = HistoryWeek.mondayFirst(calendar)
        guard let thisWeek = HistoryWeek(containing: now, calendar: calendar) else { return container }

        /// A whole number of calendar days and hours from a week's Monday, asked
        /// of the calendar rather than added as seconds, so a week holding a
        /// daylight-saving transition still lands on the hour named here.
        func moment(weeksAgo: Int, day: Int, hour: Int) -> Date? {
            guard let weekStart = mondayFirst.date(byAdding: .weekOfYear, value: -weeksAgo, to: thisWeek.start) else {
                return nil
            }
            return mondayFirst.date(byAdding: DateComponents(day: day, hour: hour), to: weekStart)
        }

        func seed(weeksAgo: Int, day: Int, hour: Int, hours: Double, amount: Int) {
            guard let start = moment(weeksAgo: weeksAgo, day: day, hour: hour) else { return }
            let shift = shift(startingAt: start, hours: hours, in: context)
            try? shift.setGrossEarnings(Money(minorUnits: amount))
        }

        if includingCurrentWeek {
            seed(weeksAgo: 0, day: 1, hour: 9, hours: 3, amount: 7_000)
        }
        seed(weeksAgo: 1, day: 2, hour: 10, hours: 4, amount: 5_500)
        seed(weeksAgo: 3, day: 1, hour: 11, hours: 2, amount: 4_100)
        seed(weeksAgo: 3, day: 3, hour: 16, hours: 3, amount: 3_300)

        try? context.save()

        return container
    }

    /// About two and a half years of synthetic work, for the journeys that need
    /// History to be long. See ``LaunchArgument/seededLongHistory``.
    ///
    /// | When | What |
    /// | --- | --- |
    /// | This week, Tuesday | `$70.00`, no route |
    /// | Last week, Monday | `$80.00`, measured route, `Synthetic Hatchback` at 25 MPG and `$4.00`, 3 delivered and 1 cancelled |
    /// | Last week, Wednesday | `$60.00`, measured route, no fuel assumptions, 2 delivered |
    /// | Last week, Friday | `$45.00`, measured route, `Synthetic Van` at 20 MPG and a recorded `$0.00` |
    /// | 3 weeks ago, Tuesday | `$50.03`, measured route, `Synthetic Hatchback` at 25 MPG and `$4.00`: the one older week whose fuel is estimated over every shift |
    /// | Every other week from 2 to 128 weeks ago | `$50.00` plus the week number in cents, no route |
    /// | 4 weeks ago, instead | also 30 MPG typed by hand: no name and no price |
    /// | 130 weeks ago | `$12.34`, the oldest, recording no vehicle |
    ///
    /// Every shift is two hours long. Last week's routes cover each whole shift with no gap, so the week's
    /// fuel is estimated over two of its three shifts and no route is partial.
    static func seededLongHistoryContainer(
        now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) throws -> ModelContainer {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)

        let mondayFirst = HistoryWeek.mondayFirst(calendar)
        guard let thisWeek = HistoryWeek(containing: now, calendar: calendar) else { return container }

        func moment(weeksAgo: Int, day: Int, hour: Int) -> Date? {
            guard let weekStart = mondayFirst.date(byAdding: .weekOfYear, value: -weeksAgo, to: thisWeek.start) else {
                return nil
            }
            return mondayFirst.date(byAdding: DateComponents(day: day, hour: hour), to: weekStart)
        }

        @discardableResult
        func seed(weeksAgo: Int, day: Int, hour: Int, amount: Int, routed: Bool = false) -> Shift? {
            guard let start = moment(weeksAgo: weeksAgo, day: day, hour: hour) else { return nil }
            let shift = shift(startingAt: start, hours: 2, in: context)
            try? shift.setGrossEarnings(Money(minorUnits: amount))
            if routed {
                // One sample a minute for the whole two hours, 400 m apart: one
                // unbroken capture session, so the route is measured and not
                // partial.
                let session = UUID()
                for step in 0...120 {
                    context.insert(
                        RouteSample(
                            shift: shift,
                            timestamp: start.addingTimeInterval(Double(step) * 60),
                            latitude: 40.0 + Double(step) * 400 / 111_320.0,
                            longitude: -75.0,
                            horizontalAccuracy: 8,
                            captureSessionID: session
                        )
                    )
                }
            }
            return shift
        }

        seed(weeksAgo: 0, day: 1, hour: 9, amount: 7_000)

        if let hatchback = seed(weeksAgo: 1, day: 0, hour: 10, amount: 8_000, routed: true) {
            try? hatchback.setFuelAssumptions(
                milesPerGallon: 25,
                gasPricePerGallon: Money(minorUnits: 400),
                vehicleName: "Synthetic Hatchback"
            )
            seedDeliveries(in: hatchback, waitsInMinutes: [4, 6, 8], cancelling: true, context: context)
        }
        if let unfuelled = seed(weeksAgo: 1, day: 2, hour: 17, amount: 6_000, routed: true) {
            seedDeliveries(in: unfuelled, waitsInMinutes: [5, 7], cancelling: false, context: context)
        }
        if let van = seed(weeksAgo: 1, day: 4, hour: 12, amount: 4_500, routed: true) {
            try? van.setFuelAssumptions(
                milesPerGallon: 20,
                gasPricePerGallon: .zero,
                vehicleName: "Synthetic Van"
            )
        }

        // A week whose fuel covers every shift, so complete coverage is stated
        // on a card rather than only ever the partial kind. Its amount follows
        // the fixture's `$50.00` plus weeks-ago rule, so newest first still means
        // the cents only grow.
        if let covered = seed(weeksAgo: 3, day: 1, hour: 9, amount: 5_003, routed: true) {
            try? covered.setFuelAssumptions(
                milesPerGallon: 25,
                gasPricePerGallon: Money(minorUnits: 400),
                vehicleName: "Synthetic Hatchback"
            )
        }

        for weeksAgo in stride(from: 2, through: 128, by: 2) {
            let shift = seed(weeksAgo: weeksAgo, day: 3, hour: 11, amount: 5_000 + weeksAgo)
            if weeksAgo == 4 {
                try? shift?.setFuelAssumptions(milesPerGallon: 30, gasPricePerGallon: nil)
            }
        }

        seed(weeksAgo: 130, day: 1, hour: 8, amount: 1_234)

        try? context.save()
        return container
    }

    /// Five weeks of invented work for Work Patterns, ending yesterday.
    ///
    /// A regular schedule, so a pattern is there to be seen: Monday mornings,
    /// Wednesday middays, Thursday and Friday evenings, Saturday midday and late
    /// night, Sunday afternoons, and no Tuesday at all. Hours are set through
    /// the calendar, so a shift on a daylight-saving day starts at the local
    /// hour it says. Every ninth shift records no amount, some days cancel a
    /// delivery, and a few deliveries run long, so coverage, cancellations and
    /// every duration range are on screen. A weekly fuel purchase and one
    /// supplies receipt give Money expenses that patterns deliberately do not
    /// group.
    static func seededWorkPatternsContainer(
        now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) throws -> ModelContainer {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)
        let today = calendar.startOfDay(for: now)

        struct Slot {
            let hour: Int
            let minute: Int
            let hours: Double
            let cents: Int
            let waits: [Double]
        }
        let schedule: [Int: [Slot]] = [
            2: [Slot(hour: 7, minute: 0, hours: 3, cents: 5_400, waits: [2, 19, 6])],
            4: [Slot(hour: 11, minute: 0, hours: 3, cents: 6_150, waits: [7, 22, 1, 29])],
            5: [Slot(hour: 17, minute: 0, hours: 4, cents: 9_200, waits: [6, 24, 8, 55])],
            6: [Slot(hour: 17, minute: 30, hours: 5, cents: 13_850, waits: [3, 9, 38, 17, 26])],
            7: [Slot(hour: 11, minute: 30, hours: 4, cents: 8_800, waits: [8, 21, 13]),
                Slot(hour: 21, minute: 0, hours: 3, cents: 7_100, waits: [1, 30, 6])],
            1: [Slot(hour: 14, minute: 0, hours: 4, cents: 8_400, waits: [9, 25, 2, 15])]
        ]

        for daysAgo in 1...35 {
            guard let day = calendar.date(byAdding: .day, value: -daysAgo, to: today) else { continue }
            let weekday = calendar.component(.weekday, from: day)
            for (index, slot) in (schedule[weekday] ?? []).enumerated() {
                guard let start = calendar.date(bySettingHour: slot.hour, minute: slot.minute, second: 0, of: day),
                      start.addingTimeInterval(slot.hours * 3600) <= now else { continue }
                let shift = shift(startingAt: start, hours: slot.hours, in: context)
                if (daysAgo + index) % 9 != 4 {
                    try? shift.setGrossEarnings(Money(minorUnits: slot.cents + (daysAgo % 4) * 275))
                }
                seedDeliveries(in: shift, waitsInMinutes: slot.waits.map { $0 + Double(daysAgo % 3) * 4 },
                               cancelling: daysAgo % 5 == 0, context: context)
            }
            if weekday == 2 {
                context.insert(try Expense(occurredAt: day.addingTimeInterval(6 * 3600),
                                           amount: Money(minorUnits: 3_890 + (daysAgo % 3) * 310), category: .fuel))
            }
            if daysAgo == 12 {
                context.insert(try Expense(occurredAt: day.addingTimeInterval(10 * 3600),
                                           amount: Money(minorUnits: 2_450), category: .supplies))
            }
        }
        try context.save()
        return container
    }

    private static func shift(startingAt start: Date, hours: Double, in context: ModelContext) -> Shift {
        let shift = Shift(startedAt: start)
        try? shift.end(at: start.addingTimeInterval(hours * 3600))
        context.insert(shift)
        return shift
    }

    /// Deliveries for a period fixture: one delivered per recorded wait, plus an
    /// optional cancellation that never reached a pickup.
    ///
    /// The cancelled one is what keeps the delivery counts from collapsing into
    /// a single figure on screen, and it deliberately contributes no wait: the
    /// app was never told the order was collected.
    private static func seedDeliveries(
        in shift: Shift,
        waitsInMinutes waits: [Double],
        cancelling: Bool,
        placeNames: [String] = [],
        context: ModelContext
    ) {
        let start = shift.startedAt
        var offset: TimeInterval = 300

        let places = placeNames.compactMap { name -> PickupPlace? in
            guard let name = try? PickupPlaceName(name) else { return nil }
            let place = PickupPlace(name: name, createdAt: start)
            context.insert(place)
            return place
        }

        for (index, wait) in waits.enumerated() {
            let accepted = start.addingTimeInterval(offset)
            let delivery = insertedDelivery(on: shift, acceptedAt: accepted, in: context)
            try? delivery.markArrivedAtPickup(at: accepted.addingTimeInterval(180))
            try? delivery.markPickedUp(at: accepted.addingTimeInterval(180 + wait * 60))
            try? delivery.markDelivered(at: accepted.addingTimeInterval(600 + wait * 60))
            if !places.isEmpty {
                delivery.setPickupPlace(places[index % places.count])
            }
            context.insert(delivery)

            // Two of them carry an invented amount and the rest carry none, so
            // the delivery subtotal on screen is visibly short of its deliveries.
            if index == 0 {
                try? delivery.setGrossEarnings(Money(minorUnits: 1475))
            } else if index == 1 {
                try? delivery.setGrossEarnings(Money(minorUnits: 950))
            }

            offset += 900 + wait * 60
        }

        guard cancelling else { return }
        let accepted = start.addingTimeInterval(offset)
        let cancelled = insertedDelivery(on: shift, acceptedAt: accepted, in: context)
        try? cancelled.markArrivedAtPickup(at: accepted.addingTimeInterval(180))
        try? cancelled.cancel(at: accepted.addingTimeInterval(900))
        context.insert(cancelled)
    }

    // MARK: Pickup wait history

    /// A throwaway store holding one completed shift whose deliveries give two
    /// pickup places deliberately different amounts of history.
    ///
    /// The seeded history fixture cannot serve this: its three deliveries are
    /// pinned by the active-time and rate journeys that assert exact figures
    /// over them, and a place needs several recorded waits — plus one delivery
    /// that recorded none — before the median, the sample count and the
    /// insufficient-history wording are all reachable through the interface.
    ///
    /// Every timestamp is an invented offset. What the fixture is built to show:
    ///
    /// | Place | Deliveries | Recorded waits |
    /// | --- | --- | --- |
    /// | `Nowhere Noodles` | four | 6 min, 11 min, 41 min — median 11 min |
    /// | `Example Diner` | one | 20 min — one sample, not a typical wait |
    ///
    /// The fourth Noodles delivery was cancelled after arriving and before any
    /// pickup, so it contributes nothing; the last delivery names no place at
    /// all, so it offers no history to open. The 41-minute wait is kept rather
    /// than trimmed, which is the whole reason the median is the headline.
    static func pickupHistoryContainer(
        referenceDate: Date = historyWeekReference()
    ) -> ModelContainer {
        // Previews cannot meaningfully recover from a container failure.
        try! seededPickupHistoryContainer(referenceDate: referenceDate)
    }

    /// The same fixture, built through a throwing call so a UI test launch can
    /// report a store failure rather than trapping inside it.
    static func seededPickupHistoryContainer(
        referenceDate: Date = historyWeekReference()
    ) throws -> ModelContainer {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)

        let start = referenceDate.addingTimeInterval(-5 * 3600)
        let shift = Shift(startedAt: start)
        try? shift.end(at: start.addingTimeInterval(4 * 3600))
        context.insert(shift)

        let noodles = place(named: SyntheticPickupPlace.noodles, at: start, in: context)
        let diner = place(named: SyntheticPickupPlace.diner, at: start.addingTimeInterval(60), in: context)

        // accepted, arrived, picked up, delivered — offsets in seconds from the
        // shift's start. The wait each one records is the gap between the second
        // and third columns.
        let waits: [(place: PickupPlace?, offsets: (TimeInterval, TimeInterval, TimeInterval?, TimeInterval?))] = [
            (noodles, (300, 600, 960, 1_500)),       // 6 min
            (noodles, (1_800, 2_100, 2_760, 3_300)), // 11 min
            (noodles, (3_600, 3_900, 6_360, 7_200)), // 41 min, kept
            (diner, (8_400, 8_700, 9_900, 10_500)),  // 20 min
            (nil, (10_800, 11_100, 11_400, 12_000))  // 5 min, at no place
        ]

        for wait in waits {
            let delivery = insertedDelivery(on: shift, acceptedAt: start.addingTimeInterval(wait.offsets.0), in: context)
            try? delivery.markArrivedAtPickup(at: start.addingTimeInterval(wait.offsets.1))
            if let pickedUp = wait.offsets.2 {
                try? delivery.markPickedUp(at: start.addingTimeInterval(pickedUp))
            }
            if let delivered = wait.offsets.3 {
                try? delivery.markDelivered(at: start.addingTimeInterval(delivered))
            }
            delivery.setPickupPlace(wait.place)
            context.insert(delivery)
        }

        // Cancelled after arriving and before any pickup: it names the place and
        // records an arrival, and still contributes no wait to it.
        let abandoned = insertedDelivery(on: shift, acceptedAt: start.addingTimeInterval(7_500), in: context)
        try? abandoned.markArrivedAtPickup(at: start.addingTimeInterval(7_800))
        try? abandoned.cancel(at: start.addingTimeInterval(8_100))
        abandoned.setPickupPlace(noodles)
        context.insert(abandoned)

        try? context.save()

        return container
    }

    // MARK: A finished shift that was paused

    /// The anchor this fixture's offsets hang from: a **whole hour**, which is
    /// what ``historyWeekReference(now:calendar:)`` gives it.
    ///
    /// Every offset below is a whole number of minutes, so a pause lands on a
    /// clean clock minute in any time zone whose offset is a whole number of
    /// minutes, which is all of them. That is what lets a journey set a minute
    /// wheel to `45` and know exactly what the corrected pause is, rather than
    /// inheriting the seconds a round-ish epoch constant would carry.
    static func pausedHistoryReference(now: Date = .now) -> Date {
        historyWeekReference(now: now)
    }

    static func pausedHistoryContainer(
        referenceDate: Date = pausedHistoryReference()
    ) -> ModelContainer {
        // Previews cannot meaningfully recover from a container failure.
        try! seededPausedHistoryContainer(referenceDate: referenceDate)
    }

    /// A throwaway store holding one **completed** shift that was paused twice,
    /// with one delivery recorded between the two pauses.
    ///
    /// No other fixture reaches this state, and it cannot be reached by tapping
    /// either: a journey would have to pause a live shift, wait a measurable
    /// number of minutes and end it, which is a journey about the clock rather
    /// than about the screen. Seeding it is what lets the completed shift's
    /// `Paused` and `Working` rows, its pause list and every correction offered
    /// there be asserted end to end.
    ///
    /// The shape is chosen for what the corrections have to be checked against:
    ///
    /// - **two** pauses, so one can be corrected, deleted or renumbered while
    ///   the other is watched for not moving, and so an overlap between two rows
    ///   can actually be proposed,
    /// - **a delivery between them**, so a correction that would swallow
    ///   recorded work can be proposed and refused,
    /// - **a gap between the deliveries and the shift's end**, so a missed pause
    ///   can be added somewhere truthful.
    ///
    /// The shift is four hours long: it is paused from 01:00 to 01:30 and again
    /// from 02:45 to 03:05, and its one delivery runs from 02:00 to 02:30. The
    /// second pause begins a quarter of an hour after the delivery ends, which
    /// is what lets a journey move one picker and meet the delivery refusal.
    /// Every time is invented. Debug builds only, and in memory, so it can never
    /// touch a real store.
    static func seededPausedHistoryContainer(
        referenceDate: Date = pausedHistoryReference()
    ) throws -> ModelContainer {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)

        let start = referenceDate.addingTimeInterval(-6 * 3600)
        func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

        let shift = Shift(startedAt: start)
        context.insert(shift)

        // Built directly rather than through `ShiftService`, for the reason
        // every other fixture here builds a finished shift directly: this
        // describes the stored state of work that happened rather than
        // replaying it in real time.
        context.insert(ShiftPause(shift: shift, startedAt: at(3_600), endedAt: at(5_400)))
        context.insert(ShiftPause(shift: shift, startedAt: at(9_900), endedAt: at(11_100)))

        let delivery = insertedDelivery(on: shift, acceptedAt: at(7_200), in: context)
        try? delivery.markArrivedAtPickup(at: at(7_500))
        try? delivery.markPickedUp(at: at(7_800))
        try? delivery.markDelivered(at: at(9_000))
        delivery.setPickupPlace(place(named: SyntheticPickupPlace.noodles, at: start, in: context))
        context.insert(delivery)

        try? shift.end(at: at(4 * 3600))
        // An invented amount, so the hourly figure the working duration divides
        // has something to divide.
        try? shift.setGrossEarnings(Money(minorUnits: 9_600))

        try? context.save()

        return container
    }

    // MARK: A finished shift whose end was recorded late

    /// A throwaway store holding one **completed** shift that DashPilot recorded
    /// as ending later than the driver actually stopped, with route recorded
    /// after the moment they stopped.
    ///
    /// This is the shape the end-time correction exists for and the one no other
    /// fixture holds: a journey cannot produce it by tapping, because ending a
    /// shift records the clock and a simulator cannot be driven into recording a
    /// route. It is also the one shape where correcting the end **destroys**
    /// something, which is the part that has to be reachable end to end.
    ///
    /// The story it describes: the driver stopped working at `start + 3 hr 20`,
    /// DashPilot was not reachable, and the shift was ended at `start + 3 hr 40`
    /// after the drive home — which is the third capture session below.
    ///
    /// | Offset from the start | What it holds |
    /// | --- | --- |
    /// | 30 min | Ten positions, twenty seconds and 400 m apart: 3,600 m |
    /// | 3 hr 5 min | Ten more, in a second session: another 3,600 m |
    /// | 3 hr 5 min to 3 hr 10 min | One delivery, accepted and delivered |
    /// | 3 hr 25 min | Ten more, in a third session: another 3,600 m |
    /// | 3 hr 40 min | The recorded end |
    ///
    /// So it records `6.7 mi` over three segments before a correction, and
    /// `4.5 mi` over two once the end is corrected to `3 hr 20` and the third
    /// session leaves the shift. Its elapsed time goes from `3 hr 40 min` to
    /// `3 hr 20 min`, and with an invented `$100.00` recorded its hourly figure
    /// goes from `$27.27` to exactly `$30.00`.
    ///
    /// The delivery is there so a journey can also meet a refusal: an end
    /// corrected to before `3 hr 10` would put recorded delivery work outside the
    /// shift.
    ///
    /// The anchor is a whole hour, for the reason the paused-history fixture's
    /// is: every offset is a whole number of minutes, so a journey can set a
    /// minute wheel and know exactly what it chose.
    ///
    /// Every time, amount and coordinate is invented. Debug builds only, and in
    /// memory, so it can never touch a real store.
    static func seededLateEndHistoryContainer(
        referenceDate: Date = pausedHistoryReference()
    ) throws -> ModelContainer {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)

        let start = referenceDate.addingTimeInterval(-5 * 3600)
        func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

        let shift = Shift(startedAt: start)
        context.insert(shift)

        // Built directly rather than through `ShiftService`, for the reason
        // every other completed-shift fixture here is: it describes the stored
        // state of work that happened rather than replaying it in real time.
        for sample in lateEndRoute(from: start) {
            context.insert(sample.attached(to: shift))
        }

        let delivery = insertedDelivery(on: shift, acceptedAt: at(185), in: context)
        try? delivery.markArrivedAtPickup(at: at(187))
        try? delivery.markPickedUp(at: at(189))
        try? delivery.markDelivered(at: at(190))
        delivery.setPickupPlace(place(named: SyntheticPickupPlace.noodles, at: start, in: context))
        context.insert(delivery)

        try? shift.end(at: at(220))
        // An invented amount, so the hourly figure the corrected duration
        // divides has something to divide.
        try? shift.setGrossEarnings(Money(minorUnits: 10_000))

        try? context.save()

        return container
    }

    // MARK: A finished shift with a stretch recorded parked

    /// The parked-history fixture, for a preview, which cannot recover from a
    /// container failure.
    static func parkedHistoryContainer(
        referenceDate: Date = pausedHistoryReference()
    ) -> ModelContainer {
        try! seededParkedHistoryContainer(referenceDate: referenceDate)
    }

    /// A throwaway store holding one **completed** shift with a stretch recorded
    /// parked between its two capture sessions.
    ///
    /// No sequence of taps reaches this shape: a UI test cannot drive a
    /// simulator into recording a route, and a live journey that parks and
    /// resumes records a stretch measured in seconds rather than one a driver
    /// would recognise. This is what lets the **consequences** of parking be
    /// asserted end to end — a partial route whose wording says some of it was
    /// the driver's own doing, the count and duration stated beside it, and a
    /// working duration the suspension did not touch.
    ///
    /// | Offset from the start | What it holds |
    /// | --- | --- |
    /// | 30 min | Ten positions, twenty seconds and 400 m apart: 3,600 m |
    /// | 1 hr 00 min to 1 hr 25 min | Recorded parked, capture stopped |
    /// | 1 hr 30 min | Ten more, in a second session: another 3,600 m |
    /// | 2 hr 00 min | The recorded end |
    ///
    /// So it records **4.5 mi** over two segments with one gap between them, and
    /// says that 25 minutes of the shift were recorded parked. Its **working
    /// duration is the whole two hours**, which is the claim the fixture exists
    /// to make visible: shopping is working, and nothing subtracts a suspension
    /// from anything.
    ///
    /// Every time, amount and coordinate is invented. Debug builds only, and in
    /// memory, so it can never touch a real store.
    static func seededParkedHistoryContainer(
        referenceDate: Date = pausedHistoryReference()
    ) throws -> ModelContainer {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)

        let start = referenceDate.addingTimeInterval(-4 * 3_600)
        func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

        let shift = Shift(startedAt: start)
        context.insert(shift)

        for sample in parkedRoute(from: start) {
            context.insert(sample.attached(to: shift))
        }

        // Built directly, for the reason the paused fixture's rows are: this
        // describes the stored state of work that happened rather than replaying
        // it in real time.
        context.insert(RouteSuspension(shift: shift, startedAt: at(60), endedAt: at(85)))

        let delivery = insertedDelivery(on: shift, acceptedAt: at(55), in: context)
        try? delivery.markArrivedAtPickup(at: at(58))
        try? delivery.markPickedUp(at: at(86))
        try? delivery.markDelivered(at: at(100))
        try? delivery.setGrossEarnings(Money(minorUnits: 1_800))
        delivery.setPickupPlace(place(named: SyntheticPickupPlace.noodles, at: start, in: context))
        context.insert(delivery)

        try? shift.end(at: at(120))
        try? shift.setGrossEarnings(Money(minorUnits: 8_000))

        try? context.save()

        return container
    }

    /// Two capture sessions with a stretch of nothing between them, which is
    /// what a shift recorded parked actually stores.
    ///
    /// Each session contributes 3,600 m, so the whole route measures 4.5 mi and
    /// the figure is one a journey can state rather than approximate. The second
    /// session begins further north than the first ended, which is what a
    /// vehicle that was driven away from its parking space looks like; the
    /// distance between the two is never counted.
    private static func parkedRoute(from start: Date) -> [PreviewRouteSample] {
        let metresPerDegreeLatitude = 111_320.0

        return [30.0, 90.0].enumerated().flatMap { index, startMinute -> [PreviewRouteSample] in
            let session = UUID()
            let originMetres = Double(index) * 9_000
            return (0..<10).map { step in
                PreviewRouteSample(
                    timestamp: start.addingTimeInterval(startMinute * 60 + Double(step) * 20),
                    latitude: 40.0 + (originMetres + Double(step) * 400) / metresPerDegreeLatitude,
                    longitude: -75.0,
                    captureSessionID: session
                )
            }
        }
    }

    /// A **completed** shift holding a delivery whose recorded completion is two
    /// hours later than the food actually reached the door.
    ///
    /// The real recovery case this whole correction exists for, seeded exactly
    /// as it happened: DashPilot became unreachable near the end of a shift, the
    /// driver kept delivering, and the delivery's completion landed in the app
    /// only once a new build was installed. The shift's own end is late with it.
    ///
    /// No sequence of taps reaches this shape — recording a completion records
    /// the clock — so it is the only way a journey can drive the whole recovery:
    /// the end correction refuses and **names the blocking delivery and event**,
    /// the delivery's times are corrected, and the same end correction is then
    /// accepted.
    ///
    /// It is deliberately the late-end fixture's shift with its delivery moved:
    /// the same start, the same three equal capture sessions, the same recorded
    /// end and the same invented `$100.00`, so a journey that corrects the end
    /// to 3 hr 20 min reads the same `4.5 mi` and `$30.00` per shift hour the
    /// late-end journeys already pin. What differs is the one fact under test.
    ///
    /// The delivery runs from 2 hr 00 min (accepted) through 2 hr 05 min
    /// (arrived) and 2 hr 10 min (picked up) to a recorded completion at
    /// 3 hr 30 min, and records `$12.00`. As it stands it reports 1 hr 30 min
    /// accepted to delivered and `$8.00` per recorded delivery hour; corrected
    /// to a completion at 3 hr 15 min it reports 1 hr 15 min and `$9.60`, with
    /// the 5-minute pickup wait untouched.
    ///
    /// Every time, amount and coordinate is invented. Debug builds only, and in
    /// memory, so it can never touch a real store.
    static func seededLateDeliveryHistoryContainer(
        referenceDate: Date = pausedHistoryReference()
    ) throws -> ModelContainer {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)

        let start = referenceDate.addingTimeInterval(-5 * 3600)
        func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

        let shift = Shift(startedAt: start)
        context.insert(shift)

        for sample in lateEndRoute(from: start) {
            context.insert(sample.attached(to: shift))
        }

        let delivery = insertedDelivery(on: shift, acceptedAt: at(120), in: context)
        try? delivery.markArrivedAtPickup(at: at(125))
        try? delivery.markPickedUp(at: at(130))
        // The late one. Two hours of wall clock after the order was handed over,
        // because that is when the app could next be told.
        try? delivery.markDelivered(at: at(210))
        try? delivery.setGrossEarnings(Money(minorUnits: 1_200))
        delivery.setPickupPlace(place(named: SyntheticPickupPlace.noodles, at: start, in: context))
        context.insert(delivery)

        try? shift.end(at: at(220))
        try? shift.setGrossEarnings(Money(minorUnits: 10_000))

        try? context.save()

        return container
    }

    /// The stack editor over the active-delivery fixture: two deliveries in
    /// progress, recorded as two separate offers.
    @MainActor
    static func stackEditor() -> some View {
        let container = activeDeliveryContainer()
        let shift = (try? container.mainContext.fetch(FetchDescriptor<Shift>()))?.first
        return Group {
            if let shift {
                StackEditorView(shift: shift)
            } else {
                Text("No synthetic shift")
            }
        }
        .modelContainer(container)
    }

    /// One finished shift in the current week holding one delivered delivery,
    /// with no amount, tip, pickup place or route anywhere.
    ///
    /// The shape a driver reaches by starting a shift, recording one delivery
    /// through every step and ending it, which is what the earnings and tip
    /// journeys need and what two of them still do by hand. The shift runs from
    /// the history anchor for an hour; the delivery is accepted 10 minutes in,
    /// arrives at 15, is picked up at 20 and delivered at 35. Debug builds
    /// only, and in memory.
    static func seededFinishedDeliveryContainer(
        referenceDate: Date = historyWeekReference()
    ) throws -> ModelContainer {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)
        func at(_ minutes: Double) -> Date { referenceDate.addingTimeInterval(minutes * 60) }

        let shift = Shift(startedAt: referenceDate)
        context.insert(shift)

        let delivery = insertedDelivery(on: shift, acceptedAt: at(10), in: context)
        try? delivery.markArrivedAtPickup(at: at(15))
        try? delivery.markPickedUp(at: at(20))
        try? delivery.markDelivered(at: at(35))
        context.insert(delivery)

        try? shift.end(at: at(60))
        try context.save()
        return container
    }

    /// Three capture sessions of ten positions each, twenty seconds and 400 m
    /// apart, beginning 30 minutes, 3 hours 5 minutes and 3 hours 25 minutes
    /// into the shift.
    ///
    /// Each session contributes 3,600 m, which is what makes the arithmetic
    /// after a correction something a journey can state rather than approximate.
    /// The origin is the same round number in open country every other fixture
    /// here uses, and every position is an explicit offset north of it.
    private static func lateEndRoute(from start: Date) -> [PreviewRouteSample] {
        let metresPerDegreeLatitude = 111_320.0

        return [30.0, 185.0, 205.0].enumerated().flatMap { index, startMinute -> [PreviewRouteSample] in
            let session = UUID()
            // Each session starts further north than the last one ended, which
            // is what a driver who kept moving while nothing was recorded looks
            // like. The distance between sessions is never counted.
            let originMetres = Double(index) * 9_000
            return (0..<10).map { step in
                PreviewRouteSample(
                    timestamp: start.addingTimeInterval(startMinute * 60 + Double(step) * 20),
                    latitude: 40.0 + (originMetres + Double(step) * 400) / metresPerDegreeLatitude,
                    longitude: -75.0,
                    captureSessionID: session
                )
            }
        }
    }

    // MARK: A finished shift for correcting its times

    /// One finished shift from 9:15 AM to 2:15 PM on the current week's
    /// Tuesday. See ``LaunchArgument/seededShiftTimeHistory``.
    static func seededShiftTimeHistoryContainer(
        referenceDate: Date = historyWeekReference()
    ) throws -> ModelContainer {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let context = ModelContext(container)

        // The reference is Tuesday 09:00.
        func at(_ minutes: Double) -> Date { referenceDate.addingTimeInterval(minutes * 60) }

        let shift = Shift(startedAt: at(15))
        context.insert(shift)
        for (index, minute) in [60.0, 240.0].enumerated() {
            let session = UUID()
            for step in 0..<10 {
                context.insert(
                    PreviewRouteSample(
                        timestamp: at(minute).addingTimeInterval(Double(step) * 20),
                        latitude: 40.0 + (Double(index) * 9_000 + Double(step) * 400) / 111_320.0,
                        longitude: -75.0,
                        captureSessionID: session
                    ).attached(to: shift)
                )
            }
        }

        let delivery = insertedDelivery(on: shift, acceptedAt: at(40), in: context)
        try? delivery.markArrivedAtPickup(at: at(50))
        try? delivery.markPickedUp(at: at(55))
        try? delivery.markDelivered(at: at(70))
        try? delivery.setGrossEarnings(Money(minorUnits: 1_400))
        context.insert(delivery)

        try? shift.end(at: at(315))
        try? shift.setGrossEarnings(Money(minorUnits: 12_000))
        try? context.save()
        return container
    }

    /// The time editor over the fixture above.
    @MainActor
    static func shiftTimeCorrectionEditor() -> some View {
        // Previews cannot meaningfully recover from a container failure.
        let container = try! seededShiftTimeHistoryContainer()
        let context = container.mainContext
        let shift = (try? context.fetch(FetchDescriptor<Shift>()))?.first

        return Group {
            if let shift {
                ShiftTimeCorrectionEditor(shift: shift)
            } else {
                Text("No synthetic shift")
            }
        }
        .modelContainer(container)
    }

    /// The delivery time editor over the late-delivery fixture's one delivery.
    @MainActor
    static func deliveryTimeCorrectionEditor() -> some View {
        // Previews cannot meaningfully recover from a container failure.
        let container = try! seededLateDeliveryHistoryContainer()
        let context = container.mainContext
        let numbered = (try? context.fetch(FetchDescriptor<Shift>()))?.first?.numberedDeliveries.first

        return Group {
            if let numbered {
                DeliveryTimeCorrectionEditor(numbered: numbered)
            } else {
                Text("No synthetic delivery")
            }
        }
        .modelContainer(container)
    }

    /// The pause editor over the fixture above, correcting its first pause or
    /// adding one.
    @MainActor
    static func shiftPauseEditor(correctingFirstPause: Bool) -> some View {
        let container = pausedHistoryContainer()
        let context = container.mainContext
        let shift = (try? context.fetch(FetchDescriptor<Shift>()))?.first

        return Group {
            if let shift {
                ShiftPauseEditor(
                    shift: shift,
                    pause: correctingFirstPause ? shift.numberedPauses.first : nil
                )
            } else {
                Text("No synthetic shift")
            }
        }
        .modelContainer(container)
    }

    /// The shapes of pickup-wait history the sheet has to handle.
    enum PickupHistoryFixture {
        /// Enough recorded waits for a median, including one long one.
        case severalRecordedWaits
        /// Exactly one, which is a fact but not a typical wait.
        case oneRecordedWait
        /// A place every delivery reached without recording a pickup.
        case noRecordedWaits
    }

    /// The pickup-place history sheet over a synthetic place.
    @MainActor
    static func pickupPlaceHistory(_ fixture: PickupHistoryFixture) -> some View {
        let container = emptyContainer()
        let context = container.mainContext
        let start = Date(timeIntervalSince1970: 1_756_000_000)

        let shift = Shift(startedAt: start)
        try? shift.end(at: start.addingTimeInterval(4 * 3600))
        context.insert(shift)

        let subject = place(named: SyntheticPickupPlace.noodles, at: start, in: context)

        // Arrival-to-pickup gaps, in seconds. `nil` is a delivery that arrived
        // and never recorded a pickup, which records no wait.
        let waits: [TimeInterval?] = switch fixture {
        case .severalRecordedWaits: [360, 660, 2_460, 900]
        case .oneRecordedWait: [1_200]
        case .noRecordedWaits: [nil, nil]
        }

        for (index, wait) in waits.enumerated() {
            let accepted = start.addingTimeInterval(Double(index) * 3_000 + 300)
            let delivery = insertedDelivery(on: shift, acceptedAt: accepted, in: context)
            try? delivery.markArrivedAtPickup(at: accepted.addingTimeInterval(300))
            if let wait {
                try? delivery.markPickedUp(at: accepted.addingTimeInterval(300 + wait))
                try? delivery.markDelivered(at: accepted.addingTimeInterval(900 + wait))
            } else {
                try? delivery.cancel(at: accepted.addingTimeInterval(1_200))
            }
            delivery.setPickupPlace(subject)
            context.insert(delivery)
        }
        try? context.save()

        return PickupPlaceHistoryView(place: subject).modelContainer(container)
    }

    /// One synthetic place, inserted and returned.
    ///
    /// Force-unwrapped for the reason the containers above are: every name in
    /// this file is an invented literal that validates, and a fixture cannot
    /// meaningfully carry on without the place it is built around.
    private static func place(named name: String, at date: Date, in context: ModelContext) -> PickupPlace {
        let place = PickupPlace(name: try! PickupPlaceName(name), createdAt: date)
        context.insert(place)
        return place
    }

    /// Invented pickup-place names, obviously fictional and used everywhere a
    /// fixture needs one.
    ///
    /// No real business is named in this repository. These exist so a preview,
    /// a screenshot and a UI test can show that a delivery carries a pickup
    /// place — and that two deliveries can share one — without putting a
    /// merchant, or a driver's actual working area, into the project.
    enum SyntheticPickupPlace {
        static let noodles = "Nowhere Noodles"
        static let diner = "Example Diner"
    }

    /// A pickup place attached to the deliveries that name it.
    ///
    /// Built directly rather than through ``PickupPlaceService`` because a
    /// fixture is describing a store that already exists, not performing the
    /// driver's action. Reuse is expressed the way the service would leave it:
    /// one place object, referenced by two deliveries.
    private static func attachPickupPlaces(to deliveries: [Delivery], in context: ModelContext, at date: Date) {
        guard let noodles = try? PickupPlaceName(SyntheticPickupPlace.noodles),
              let diner = try? PickupPlaceName(SyntheticPickupPlace.diner) else { return }

        let shared = PickupPlace(name: noodles, createdAt: date)
        let other = PickupPlace(name: diner, createdAt: date.addingTimeInterval(60))
        context.insert(shared)
        context.insert(other)

        // The first and third share a place, so the history screen shows a
        // repeated pickup; the second carries a different one and any further
        // delivery carries none, which is the ordinary case.
        if deliveries.indices.contains(0) { deliveries[0].setPickupPlace(shared) }
        if deliveries.indices.contains(1) { deliveries[1].setPickupPlace(other) }
        if deliveries.indices.contains(2) { deliveries[2].setPickupPlace(shared) }
    }

    /// Invented per-delivery amounts for the seeded history.
    ///
    /// The first delivery ran 25 minutes for `$14.75` and the third 30 minutes
    /// for `$9.50`, which are `$35.40` and `$19.00` per recorded delivery hour.
    /// The cancelled one in between is left with **no** amount rather than with
    /// zero: a delivery nobody recorded a figure for and one recorded as paying
    /// nothing are different states, and a fixture that showed only one of them
    /// would let the difference go untested on screen.
    ///
    /// Nothing here relates to the shift's own `$86.25`. The two figures are
    /// independent by design, they deliberately do not add up, and no screen
    /// reconciles them.
    private static func attachDeliveryEarnings(to deliveries: [Delivery]) {
        if deliveries.indices.contains(0) {
            try? deliveries[0].setGrossEarnings(Money(minorUnits: 1475))
        }
        if deliveries.indices.contains(2) {
            try? deliveries[2].setGrossEarnings(Money(minorUnits: 950))
        }
    }

    /// Three made-up deliveries for one shift: two delivered and one cancelled
    /// after the driver had already waited at the pickup.
    ///
    /// The second and third overlap — the driver accepted the third while the
    /// second was still open — so the history screen has a stacked pair to
    /// present, with each delivery's own intervals and no total across them.
    ///
    /// Offsets only, plus an invented pickup place attached separately. No
    /// customer and no address appears anywhere in DashPilot, so there is none
    /// to invent here either.
    private static func syntheticDeliveries(in shift: Shift, from start: Date, context: ModelContext) -> [Delivery] {
        func delivery(
            acceptedAfter: TimeInterval,
            arrivedAfter: TimeInterval?,
            pickedUpAfter: TimeInterval?,
            deliveredAfter: TimeInterval?,
            cancelledAfter: TimeInterval? = nil
        ) -> Delivery {
            let delivery = insertedDelivery(on: shift, acceptedAt: start.addingTimeInterval(acceptedAfter), in: context)
            if let arrivedAfter {
                try? delivery.markArrivedAtPickup(at: start.addingTimeInterval(arrivedAfter))
            }
            if let pickedUpAfter {
                try? delivery.markPickedUp(at: start.addingTimeInterval(pickedUpAfter))
            }
            if let deliveredAfter {
                try? delivery.markDelivered(at: start.addingTimeInterval(deliveredAfter))
            }
            if let cancelledAfter {
                try? delivery.cancel(at: start.addingTimeInterval(cancelledAfter))
            }
            return delivery
        }

        return [
            delivery(acceptedAfter: 300, arrivedAfter: 600, pickedUpAfter: 1_020, deliveredAfter: 1_800),
            // Cancelled after a wait at the pickup: the arrival it did record is
            // kept, and the intervals it cannot support are simply absent.
            delivery(
                acceptedAfter: 2_400,
                arrivedAfter: 2_700,
                pickedUpAfter: nil,
                deliveredAfter: nil,
                cancelledAfter: 3_600
            ),
            // Accepted while the one above was still open, and delivered after
            // it was cancelled: two overlapping lifecycles, both valid.
            delivery(acceptedAfter: 3_000, arrivedAfter: 3_300, pickedUpAfter: 3_900, deliveredAfter: 4_800)
        ]
    }

    /// The shapes of completed shift a detail screen has to handle.
    enum DetailFixture {
        /// An amount recorded and a measured route with a gap in it, which is
        /// the ordinary case and the one where every figure exists.
        case withEarningsAndRoute
        /// Neither, which is the case where the screen has to explain absences
        /// rather than show numbers.
        case withoutEarningsOrRoute
    }

    /// A short made-up route: by default two capture sessions with a gap
    /// between them.
    ///
    /// The origin is a round number in open country chosen for arithmetic, not a
    /// place anyone has driven, and every position is an explicit offset north
    /// of it. No preview contains a real coordinate.
    ///
    /// `sessions: 1` produces one unbroken stretch instead, so a fixture can
    /// hold a route with no detected gap beside one that has them — which is
    /// what lets a period summary show a partial count that is neither none nor
    /// all of its shifts.
    private static func syntheticRoute(from start: Date, sessions: Int = 2) -> [PreviewRouteSample] {
        let firstSession = UUID()
        let secondSession = UUID()
        let metresPerDegreeLatitude = 111_320.0

        func sample(secondsIn: TimeInterval, northMetres: Double, session: UUID) -> PreviewRouteSample {
            PreviewRouteSample(
                timestamp: start.addingTimeInterval(secondsIn),
                latitude: 40.0 + northMetres / metresPerDegreeLatitude,
                longitude: -75.0,
                captureSessionID: session
            )
        }

        let first = (0..<12).map { step in
            sample(secondsIn: Double(step) * 20, northMetres: Double(step) * 400, session: firstSession)
        }
        guard sessions > 1 else { return first }

        return first + (0..<8).map { step in
            // Half an hour later and further along: the driver had DashPilot in
            // the background in between, and that distance is not recorded.
            sample(
                secondsIn: 1800 + Double(step) * 20,
                northMetres: 9_000 + Double(step) * 400,
                session: secondSession
            )
        }
    }

    /// A position waiting to be attached to a shift.
    private struct PreviewRouteSample {
        let timestamp: Date
        let latitude: Double
        let longitude: Double
        let captureSessionID: UUID

        func attached(to shift: Shift) -> RouteSample {
            RouteSample(
                shift: shift,
                timestamp: timestamp,
                latitude: latitude,
                longitude: longitude,
                horizontalAccuracy: 8,
                captureSessionID: captureSessionID
            )
        }
    }

    /// The root screen with both location services stubbed.
    ///
    /// Previews get the stub tracking provider, so no preview ever starts a
    /// `CLLocationManager` or reads a position.
    @MainActor
    static func rootView(
        container: ModelContainer,
        status: LocationAuthorizationStatus = .authorizedWhenInUse
    ) -> some View {
        let authorization = LocationAuthorizationService(
            provider: StubLocationAuthorizationProvider(status: status)
        )
        let routeCapture = LocationTrackingService(
            context: container.mainContext,
            authorization: authorization,
            provider: StubLocationTrackingProvider()
        )
        // Presenting nothing, for the reason the debug launch fixtures present
        // nothing: a preview's data is synthetic, and a Live Activity is a real
        // system surface that would outlive the preview that requested it.
        let liveActivity = ShiftLiveActivityService(
            context: container.mainContext,
            presenter: SuppressedShiftActivityPresenter()
        )
        return RootView()
            .modelContainer(container)
            .environment(authorization)
            .environment(routeCapture)
            .environment(liveActivity)
    }

    /// The completed shift detail screen over a synthetic shift.
    ///
    /// Wrapped in its own `NavigationStack` so the title and the destructive
    /// confirmation appear the way they do when a history row pushes it.
    @MainActor
    static func completedShiftDetail(_ fixture: DetailFixture) -> some View {
        let container = emptyContainer()
        let start = Date(timeIntervalSince1970: 1_756_000_000)
        let shift = Shift(startedAt: start)
        try? shift.end(at: start.addingTimeInterval(3 * 3600))

        if fixture == .withEarningsAndRoute {
            try? shift.setGrossEarnings(Money(minorUnits: 8625))
        }
        container.mainContext.insert(shift)
        if fixture == .withEarningsAndRoute {
            for sample in syntheticRoute(from: start) {
                container.mainContext.insert(sample.attached(to: shift))
            }
            let deliveries = syntheticDeliveries(in: shift, from: start, context: container.mainContext)
            for delivery in deliveries {
                container.mainContext.insert(delivery)
            }
            attachPickupPlaces(to: deliveries, in: container.mainContext, at: start)
            attachDeliveryEarnings(to: deliveries)
        }
        try? container.mainContext.save()

        return NavigationStack {
            CompletedShiftDetailView(shift: shift)
        }
        .modelContainer(container)
    }

    /// The earnings editor over a synthetic completed shift.
    @MainActor
    static func earningsEditor(withRecordedEarnings: Bool) -> some View {
        let container = emptyContainer()
        let shift = Shift(startedAt: Date(timeIntervalSince1970: 1_756_000_000))
        try? shift.end(at: Date(timeIntervalSince1970: 1_756_000_000 + 4 * 3600))
        if withRecordedEarnings {
            try? shift.setGrossEarnings(Money(minorUnits: 8625))
        }
        container.mainContext.insert(shift)

        return ShiftEarningsEditor(shift: shift).modelContainer(container)
    }

    /// The fuel assumptions editor over a synthetic completed shift.
    ///
    /// The recorded case carries an invented fuel economy and gas price, like
    /// every other value here.
    @MainActor
    static func fuelAssumptionsEditor(withRecordedAssumptions: Bool) -> some View {
        let container = emptyContainer()
        let shift = Shift(startedAt: Date(timeIntervalSince1970: 1_756_000_000))
        try? shift.end(at: Date(timeIntervalSince1970: 1_756_000_000 + 4 * 3600))
        if withRecordedAssumptions {
            try? shift.setFuelAssumptions(
                milesPerGallon: Decimal(string: "28.5", locale: Locale(identifier: "en_US_POSIX")),
                gasPricePerGallon: Money(minorUnits: 329)
            )
        }
        container.mainContext.insert(shift)

        return FuelAssumptionsEditor(shift: shift).modelContainer(container)
    }

    /// The settings screen, with or without vehicles already recorded.
    ///
    /// The vehicles, the fuel economies and the price are invented, like every
    /// other value here.
    @MainActor
    static func settingsView(withVehicles: Bool) -> some View {
        let container = emptyContainer()
        let context = container.mainContext
        if withVehicles {
            let service = SettingsService(context: context)
            _ = try? service.addVehicle(
                name: "2020 Honda Civic",
                milesPerGallon: Decimal(string: "34", locale: Locale(identifier: "en_US_POSIX")) ?? 34,
                createdAt: Date(timeIntervalSince1970: 1_756_000_000)
            )
            _ = try? service.addVehicle(
                name: "2012 Toyota Camry",
                milesPerGallon: Decimal(string: "28", locale: Locale(identifier: "en_US_POSIX")) ?? 28,
                createdAt: Date(timeIntervalSince1970: 1_756_000_100)
            )
            try? service.setGasPricePerGallon(Money(minorUnits: 319))
        }

        // Presenting nothing, for the reason `rootView` presents nothing.
        let liveActivity = ShiftLiveActivityService(
            context: container.mainContext,
            presenter: SuppressedShiftActivityPresenter()
        )
        return NavigationStack { SettingsView() }
            .modelContainer(container)
            .environment(liveActivity)
    }

    /// The vehicle editor, empty or over one synthetic profile.
    @MainActor
    static func vehicleProfileEditor(existing: Bool) -> some View {
        let container = emptyContainer()
        let profile = try? VehicleProfile(
            name: "2020 Honda Civic",
            milesPerGallon: Decimal(string: "34", locale: Locale(identifier: "en_US_POSIX")) ?? 34,
            createdAt: Date(timeIntervalSince1970: 1_756_000_000)
        )
        if existing, let profile {
            container.mainContext.insert(profile)
        }

        return VehicleProfileEditor(vehicle: existing ? profile : nil).modelContainer(container)
    }

    /// The expense editor, empty or over one synthetic recorded cost.
    @MainActor
    static func expenseEditor(editingExisting: Bool) -> some View {
        let container = emptyContainer()
        let expense = try? Expense(
            occurredAt: Date(timeIntervalSince1970: 1_756_000_000),
            amount: Money(minorUnits: 4_210),
            category: .fuel,
            noteText: "Half tank before the lunch rush"
        )
        if editingExisting, let expense {
            container.mainContext.insert(expense)
        }

        return ExpenseEditor(expense: editingExisting ? expense : nil).modelContainer(container)
    }

    /// The delivery earnings editor over a synthetic delivered delivery.
    ///
    /// The delivery is finished, because a delivery still in progress is one the
    /// editor is never presented for and the model refuses an amount on.
    @MainActor
    static func deliveryEarningsEditor(withRecordedEarnings: Bool) -> some View {
        let container = emptyContainer()
        let context = container.mainContext
        let start = Date(timeIntervalSince1970: 1_756_000_000)

        let shift = Shift(startedAt: start)
        try? shift.end(at: start.addingTimeInterval(4 * 3600))
        context.insert(shift)

        let delivery = insertedDelivery(on: shift, acceptedAt: start.addingTimeInterval(300), in: context)
        try? delivery.markArrivedAtPickup(at: start.addingTimeInterval(600))
        try? delivery.markPickedUp(at: start.addingTimeInterval(1_020))
        try? delivery.markDelivered(at: start.addingTimeInterval(1_800))
        context.insert(delivery)

        if withRecordedEarnings {
            try? delivery.setGrossEarnings(Money(minorUnits: 1475))
        }

        return DeliveryEarningsEditor(numbered: NumberedDelivery(number: 1, delivery: delivery))
            .modelContainer(container)
    }

    /// The additional-tips screen over a synthetic delivered delivery.
    ///
    /// The delivery records a platform amount either way, because the screen's
    /// point is the relationship between that amount and the tips beside it.
    /// With tips it shows two of them, one by each method, which is the shape
    /// the summary's three figures are worth looking at on.
    @MainActor
    static func deliveryTipsEditor(withRecordedTips: Bool) -> some View {
        let (container, delivery) = tippedDelivery(recordingTips: withRecordedTips)
        return DeliveryTipsEditor(numbered: NumberedDelivery(number: 1, delivery: delivery))
            .modelContainer(container)
    }

    /// The tip entry sheet, adding one or correcting one already recorded.
    @MainActor
    static func deliveryTipEntryEditor(correctingExisting: Bool) -> some View {
        let (container, delivery) = tippedDelivery(recordingTips: correctingExisting)
        return DeliveryTipEntryEditor(
            numbered: NumberedDelivery(number: 1, delivery: delivery),
            tip: correctingExisting ? delivery.additionalTipsInOrder.first : nil
        )
        .modelContainer(container)
    }

    /// One finished delivery paying `$10.00`, optionally carrying a `$3.00` cash
    /// tip and a `$5.00` platform tip.
    ///
    /// Invented amounts, like every other figure here, and chosen so the three
    /// summary figures are all different: `$10.00` platform, `$8.00` in tips and
    /// `$18.00` recorded altogether.
    @MainActor
    private static func tippedDelivery(recordingTips: Bool) -> (ModelContainer, Delivery) {
        let container = emptyContainer()
        let context = container.mainContext
        let start = Date(timeIntervalSince1970: 1_756_000_000)

        let shift = Shift(startedAt: start)
        try? shift.end(at: start.addingTimeInterval(4 * 3600))
        context.insert(shift)

        let delivery = insertedDelivery(on: shift, acceptedAt: start.addingTimeInterval(300), in: context)
        try? delivery.markArrivedAtPickup(at: start.addingTimeInterval(600))
        try? delivery.markPickedUp(at: start.addingTimeInterval(1_020))
        try? delivery.markDelivered(at: start.addingTimeInterval(1_800))
        context.insert(delivery)
        try? delivery.setGrossEarnings(Money(minorUnits: 1_000))

        if recordingTips {
            for (minorUnits, method, offset) in [
                (300, DeliveryTipMethod.cash, 1_860.0),
                (500, DeliveryTipMethod.platform, 5_400.0)
            ] {
                guard let tip = try? delivery.recordAdditionalTip(
                    Money(minorUnits: minorUnits),
                    method: method,
                    at: start.addingTimeInterval(offset)
                ) else { continue }
                context.insert(tip)
            }
        }

        try? context.save()
        return (container, delivery)
    }

    /// The expected-pay editor over a synthetic delivery **in progress**.
    ///
    /// Still active, because a finished delivery is one this editor is never
    /// presented for and the model refuses an expected amount on.
    @MainActor
    static func deliveryExpectedEarningsEditor(withExpectedEarnings: Bool) -> some View {
        let container = emptyContainer()
        let context = container.mainContext
        let start = Date(timeIntervalSince1970: 1_756_000_000)

        let shift = Shift(startedAt: start)
        context.insert(shift)

        let delivery = insertedDelivery(on: shift, acceptedAt: start.addingTimeInterval(300), in: context)
        try? delivery.markArrivedAtPickup(at: start.addingTimeInterval(600))
        context.insert(delivery)

        if withExpectedEarnings {
            try? delivery.setExpectedEarnings(Money(minorUnits: 850))
        }

        return DeliveryExpectedEarningsEditor(numbered: NumberedDelivery(number: 1, delivery: delivery))
            .modelContainer(container)
    }

    /// The confirmation raised when a delivery carrying an expectation is
    /// marked delivered.
    ///
    /// The delivery is delivered and has **no** recorded gross amount, which is
    /// the only state the sheet is ever presented in.
    @MainActor
    static func deliveryEarningsConfirmation() -> some View {
        let container = emptyContainer()
        let context = container.mainContext
        let start = Date(timeIntervalSince1970: 1_756_000_000)

        let shift = Shift(startedAt: start)
        context.insert(shift)

        let delivery = insertedDelivery(on: shift, acceptedAt: start.addingTimeInterval(300), in: context)
        try? delivery.setExpectedEarnings(Money(minorUnits: 850))
        try? delivery.markArrivedAtPickup(at: start.addingTimeInterval(600))
        try? delivery.markPickedUp(at: start.addingTimeInterval(1_020))
        try? delivery.markDelivered(at: start.addingTimeInterval(1_800))
        context.insert(delivery)

        return DeliveryEarningsConfirmation(
            numbered: NumberedDelivery(number: 1, delivery: delivery),
            expected: Money(minorUnits: 850)
        )
        .modelContainer(container)
    }

    // MARK: Export

    /// The scopes the export sheet has to present.
    enum ExportFixture {
        /// One completed shift, with an amount, a route and its deliveries.
        case singleShift
        /// The week the synthetic period fixture covers.
        case week
    }

    /// The export sheet over a synthetic store.
    ///
    /// The file it writes goes into the app's temporary export directory like
    /// any other, and holds only invented amounts, offsets and place names.
    @MainActor
    static func exportSheet(_ fixture: ExportFixture) -> some View {
        let container = periodSummaryContainer()
        let scope: ExportScope

        switch fixture {
        case .singleShift:
            let descriptor = FetchDescriptor<Shift>(
                predicate: #Predicate { $0.endedAt != nil },
                sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
            )
            let shift = (try? container.mainContext.fetch(descriptor))?.first
            // A fixture with no shift cannot demonstrate the sheet, but it can
            // still show the refusal, which is a state worth seeing.
            scope = .shift(shift?.id ?? UUID())
        case .week:
            scope = ReportingPeriod(unit: .week, containing: .now)
                .map(ExportScope.period) ?? .allHistory
        }

        return ShiftExportSheet(scope: scope).modelContainer(container)
    }

    /// The custom range selector, opened on this week's dates.
    ///
    /// No store: the sheet chooses dates and nothing else. What the chosen range
    /// then holds is ``PeriodSummaryView``'s question.
    @MainActor
    static func customRangeSheet() -> some View {
        let now = Date.now
        let calendar = Calendar.autoupdatingCurrent
        let start = ReportingPeriod(unit: .week, containing: now, calendar: calendar)?.start ?? now
        return CustomRangeSheet(start: start, end: now, latestSelectableDay: now) { _, _ in }
    }

    /// The pickup-place editor over a synthetic delivery.
    ///
    /// The store is seeded with a second delivery that already names a place, so
    /// the sheet has a recent place to offer as well as an empty field.
    @MainActor
    static func pickupPlaceEditor(withRecordedPlace: Bool) -> some View {
        let container = emptyContainer()
        let context = container.mainContext
        let start = Date(timeIntervalSince1970: 1_756_000_000)

        let shift = Shift(startedAt: start)
        context.insert(shift)

        let earlier = insertedDelivery(on: shift, acceptedAt: start.addingTimeInterval(300), in: context)
        let subject = insertedDelivery(on: shift, acceptedAt: start.addingTimeInterval(1_800), in: context)
        context.insert(earlier)
        context.insert(subject)

        if let name = try? PickupPlaceName(SyntheticPickupPlace.diner) {
            let place = PickupPlace(name: name, createdAt: start)
            context.insert(place)
            earlier.setPickupPlace(place)
        }
        if withRecordedPlace, let name = try? PickupPlaceName(SyntheticPickupPlace.noodles) {
            let place = PickupPlace(name: name, createdAt: start.addingTimeInterval(60))
            context.insert(place)
            subject.setPickupPlace(place)
        }
        try? context.save()

        let numbered = NumberedDelivery(number: 2, delivery: subject)
        return PickupPlaceEditor(numbered: numbered).modelContainer(container)
    }

    /// The rename sheet over a synthetic place that a delivery already names.
    ///
    /// A second place exists in the store so the preview exercises the screen a
    /// collision is actually reachable from.
    @MainActor
    static func pickupPlaceRename() -> some View {
        let (container, subject, _) = twoPlacesSharingAShift()
        return PickupPlaceRenameView(place: subject).modelContainer(container)
    }

    /// The merge sheet over a synthetic place, with one destination to choose.
    @MainActor
    static func pickupPlaceMerge() -> some View {
        let (container, subject, _) = twoPlacesSharingAShift()
        return PickupPlaceMergeView(source: subject, onMerged: {}).modelContainer(container)
    }

    /// One completed shift, two synthetic places, and a delivery at each.
    ///
    /// Enough for both correction screens: the first place is the one being
    /// renamed or merged away, and the second is what a rename could collide
    /// with and what a merge can be pointed at.
    @MainActor
    private static func twoPlacesSharingAShift() -> (ModelContainer, PickupPlace, PickupPlace) {
        let container = emptyContainer()
        let context = container.mainContext
        let start = Date(timeIntervalSince1970: 1_756_000_000)

        let shift = Shift(startedAt: start)
        try? shift.end(at: start.addingTimeInterval(4 * 3600))
        context.insert(shift)

        let subject = place(named: SyntheticPickupPlace.diner, at: start, in: context)
        let other = place(named: SyntheticPickupPlace.noodles, at: start.addingTimeInterval(60), in: context)

        for (index, attached) in [subject, other].enumerated() {
            let accepted = start.addingTimeInterval(Double(index) * 3_000 + 300)
            let delivery = insertedDelivery(on: shift, acceptedAt: accepted, in: context)
            try? delivery.markArrivedAtPickup(at: accepted.addingTimeInterval(300))
            try? delivery.markPickedUp(at: accepted.addingTimeInterval(900))
            try? delivery.markDelivered(at: accepted.addingTimeInterval(1_800))
            delivery.setPickupPlace(attached)
            context.insert(delivery)
        }
        try? context.save()

        return (container, subject, other)
    }
}
#endif
