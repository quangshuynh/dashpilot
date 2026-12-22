import Foundation
import SwiftData
import Testing
@testable import DashPilot

/// Unsaved entries: what a draft keeps, when one is offered back, when it is
/// thrown away instead, where it is kept, and that nothing that counts ever
/// reads one.
///
/// Every store here is a defaults suite of the test's own, except in
/// ``draftsAreNotRecords()``, which has to use the one the app uses and puts it
/// back as it found it. Every amount, date and note is invented.
@MainActor
@Suite("Unsaved entries", .serialized)
struct EditorDraftTests {
    /// Wednesday, 17 June 2026, midnight UTC.
    private let now = Date(timeIntervalSince1970: 1_781_654_400)

    private func money(_ text: String) throws -> Money {
        try #require(Money(exact: text))
    }

    /// A defaults suite of this test's own, emptied when the test ends.
    private func makeDefaults() throws -> (defaults: UserDefaults, name: String, cleanUp: () -> Void) {
        let name = "DashPilotTests.EditorDrafts.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        return (defaults, name, { defaults.removePersistentDomain(forName: name) })
    }

    private func newExpenseDraft(amount: String, updatedAt: Date? = nil) -> EditorDraft {
        EditorDraft(
            form: .newExpense,
            fields: .expense(amountText: amount, category: .parkingAndTolls, occurredAt: now, noteText: "Garage"),
            baseline: nil,
            startedAt: updatedAt ?? now,
            updatedAt: updatedAt ?? now
        )
    }

    // MARK: What is kept

    @Test("A draft comes back exactly as it was kept, from a store reopened over the same defaults")
    func roundTrip() throws {
        let (defaults, name, cleanUp) = try makeDefaults()
        defer { cleanUp() }
        let store = EditorDraftStore(defaults: defaults)

        // A moment with a fraction of a second in it, as a date picker left
        // untouched holds.
        let occurredAt = Date(timeIntervalSinceReferenceDate: 803_123_456.789_123)
        let expenseID = UUID()
        let drafts: [EditorDraft] = [
            newExpenseDraft(amount: "18.40"),
            EditorDraft(
                form: .expense(expenseID),
                fields: .expense(amountText: "42,10", category: .fuel, occurredAt: occurredAt, noteText: ""),
                baseline: .expense(amount: try money("42.10"), category: .fuel, occurredAt: occurredAt, note: nil),
                startedAt: now,
                updatedAt: now.addingTimeInterval(30)
            ),
            EditorDraft(
                form: .shiftEarnings(UUID()),
                fields: .amount("86.25"),
                baseline: .amount(nil),
                startedAt: now,
                updatedAt: now
            ),
            EditorDraft(
                form: .deliveryPay(UUID()),
                fields: .amount("9.5"),
                baseline: .amount(try money("8.50")),
                startedAt: now,
                updatedAt: now
            )
        ]
        for draft in drafts { store.save(draft) }

        // A second store over the same suite, as the next launch opens it.
        let sameSuite = try #require(UserDefaults(suiteName: name))
        let reopened = EditorDraftStore(defaults: sameSuite)
        for draft in drafts {
            #expect(reopened.draft(for: draft.form) == draft)
        }
        let forms = Set(reopened.storedForms)
        let expected = Set(drafts.map(\.form))
        #expect(forms == expected)
    }

    @Test("Each form has one stable key, and a key this build does not know is refused")
    func storageKeys() {
        let id = UUID()
        let forms: [EditorDraftForm] = [.newExpense, .expense(id), .shiftEarnings(id), .deliveryPay(id)]
        for form in forms {
            #expect(EditorDraftForm(storageKey: form.storageKey) == form)
        }
        let keys = Set(forms.map(\.storageKey))
        #expect(keys.count == forms.count, "One record's forms never share a key")
        #expect(EditorDraftForm.newExpense.storageKey == "expense/new")
        #expect(EditorDraftForm(storageKey: "tip/\(id.uuidString)") == nil)
        #expect(EditorDraftForm(storageKey: "expense/not-an-identifier") == nil)
        #expect(EditorDraftForm(storageKey: "expense") == nil)
    }

    @Test("An amount field left empty comes back empty, never as zero")
    func emptyStaysEmpty() throws {
        let (defaults, _, cleanUp) = try makeDefaults()
        defer { cleanUp() }
        let store = EditorDraftStore(defaults: defaults)
        let shiftID = UUID()
        let recorded = EditorDraftBaseline.amount(try money("86.25"))

        // A recorded amount cleared and left: the field is empty, which is a
        // different fact from an amount of zero.
        let typing = EditorDraftKeeper(store: store)
        let opened = typing.open(.shiftEarnings(shiftID), baseline: recorded, initialFields: .amount("86.25"), asOf: now)
        #expect(opened == .amount("86.25"))
        typing.keep(.amount(""), at: now)
        let kept = try #require(store.draft(for: .shiftEarnings(shiftID)))
        #expect(kept.fields.amountText.isEmpty)

        let reopened = EditorDraftKeeper(store: store)
        let restored = reopened.open(.shiftEarnings(shiftID), baseline: recorded, initialFields: .amount("86.25"), asOf: now)
        #expect(restored == .amount(""))
        #expect(restored?.amountText != "0")
        #expect(reopened.restored == kept)

        // A new expense whose amount was never typed keeps its empty amount
        // beside the choices that were made.
        let expense = EditorDraftKeeper(store: store)
        let blank = EditorDraftFields.expense(amountText: "", category: .fuel, occurredAt: now, noteText: "")
        _ = expense.open(.newExpense, baseline: nil, initialFields: blank, asOf: now)
        expense.keep(.expense(amountText: "", category: .maintenance, occurredAt: now, noteText: "Wipers"), at: now)
        let later = EditorDraftKeeper(store: store)
        let laterFields = later.open(.newExpense, baseline: nil, initialFields: blank, asOf: now.addingTimeInterval(60))
        #expect(laterFields?.amountText == "")
        #expect(laterFields?.expenseCategory == .maintenance)
    }

    @Test("A restored expense keeps the date it showed, never today's")
    func restoredDateIsKept() throws {
        let (defaults, _, cleanUp) = try makeDefaults()
        defer { cleanUp() }
        let store = EditorDraftStore(defaults: defaults)
        let lastSunday = now.addingTimeInterval(-3 * 24 * 3600 + 1234.5)

        let typing = EditorDraftKeeper(store: store)
        let blank = EditorDraftFields.expense(amountText: "", category: .fuel, occurredAt: lastSunday, noteText: "")
        _ = typing.open(.newExpense, baseline: nil, initialFields: blank, asOf: lastSunday)
        typing.keep(.expense(amountText: "31.75", category: .fuel, occurredAt: lastSunday, noteText: ""), at: lastSunday)

        // Opened again days later, the form's own blank values say today.
        let today = EditorDraftFields.expense(amountText: "", category: .fuel, occurredAt: now, noteText: "")
        let reopened = EditorDraftKeeper(store: store)
        let fields = reopened.open(.newExpense, baseline: nil, initialFields: today, asOf: now)
        #expect(fields?.occurredAt == lastSunday)
        #expect(fields?.amountText == "31.75")
    }

    // MARK: When one is thrown away

    @Test("A draft older than seven days is discarded, never applied")
    func sevenDayExpiry() throws {
        let (defaults, _, cleanUp) = try makeDefaults()
        defer { cleanUp() }
        let store = EditorDraftStore(defaults: defaults)
        let sevenDays: TimeInterval = 7 * 24 * 3600
        #expect(EditorDraft.maximumAge == sevenDays)

        let draft = newExpenseDraft(amount: "18.40")
        #expect(draft.verdict(for: .new, asOf: now.addingTimeInterval(sevenDays)) == .restore)
        #expect(draft.verdict(for: .new, asOf: now.addingTimeInterval(sevenDays + 1)) == .discard(.expired))
        // A clock that has moved behind the draft does not age it.
        #expect(draft.verdict(for: .new, asOf: now.addingTimeInterval(-3600)) == .restore)

        // Age runs from the last change, not the first.
        let longRunning = EditorDraft(
            form: .newExpense,
            fields: draft.fields,
            baseline: nil,
            startedAt: now.addingTimeInterval(-10 * 24 * 3600),
            updatedAt: now.addingTimeInterval(-2 * 24 * 3600)
        )
        #expect(longRunning.verdict(for: .new, asOf: now) == .restore)

        store.save(draft)
        let atTheLimit = store.restorableDraft(for: .newExpense, record: .new, asOf: now.addingTimeInterval(sevenDays))
        #expect(atTheLimit == draft)
        let pastIt = store.restorableDraft(for: .newExpense, record: .new, asOf: now.addingTimeInterval(sevenDays + 1))
        #expect(pastIt == nil)
        #expect(store.draft(for: .newExpense) == nil, "Discarded from the store, not merely withheld")
    }

    @Test("A draft typed against values the record no longer holds is discarded")
    func baselineMismatch() throws {
        let (defaults, _, cleanUp) = try makeDefaults()
        defer { cleanUp() }
        let store = EditorDraftStore(defaults: defaults)
        let id = UUID()
        let occurredAt = now.addingTimeInterval(-3600)
        let baseline = EditorDraftBaseline.expense(
            amount: try money("42.10"), category: .fuel, occurredAt: occurredAt, note: "Half tank"
        )
        let draft = EditorDraft(
            form: .expense(id),
            fields: .expense(amountText: "45.00", category: .fuel, occurredAt: occurredAt, noteText: "Half tank"),
            baseline: baseline,
            startedAt: now,
            updatedAt: now
        )
        #expect(draft.verdict(for: .present(baseline), asOf: now) == .restore)

        // The same value written another way is the same value.
        let sameValue = EditorDraftBaseline.expense(
            amount: try money("42.1"), category: .fuel, occurredAt: occurredAt, note: "Half tank"
        )
        #expect(draft.verdict(for: .present(sameValue), asOf: now) == .restore)

        let changes: [EditorDraftBaseline] = [
            .expense(amount: try money("43.00"), category: .fuel, occurredAt: occurredAt, note: "Half tank"),
            .expense(amount: try money("42.10"), category: .maintenance, occurredAt: occurredAt, note: "Half tank"),
            .expense(amount: try money("42.10"), category: .fuel, occurredAt: occurredAt.addingTimeInterval(60), note: "Half tank"),
            .expense(amount: try money("42.10"), category: .fuel, occurredAt: occurredAt, note: nil)
        ]
        for changed in changes {
            #expect(draft.verdict(for: .present(changed), asOf: now) == .discard(.recordChanged))
        }

        // For an amount alone, one being recorded where there was none is a
        // change, and so is one being removed.
        let earnings = EditorDraft(
            form: .shiftEarnings(id), fields: .amount("86.25"), baseline: .amount(nil), startedAt: now, updatedAt: now
        )
        #expect(earnings.verdict(for: .present(.amount(try money("80.00"))), asOf: now) == .discard(.recordChanged))
        let recorded = EditorDraft(
            form: .shiftEarnings(id), fields: .amount("86.25"), baseline: .amount(try money("80.00")),
            startedAt: now, updatedAt: now
        )
        #expect(recorded.verdict(for: .present(.amount(nil)), asOf: now) == .discard(.recordChanged))

        store.save(draft)
        #expect(store.restorableDraft(for: .expense(id), record: .present(changes[0]), asOf: now) == nil)
        #expect(store.draft(for: .expense(id)) == nil)
    }

    @Test("A draft whose record has been deleted is discarded")
    func deletedRecord() throws {
        let (defaults, _, cleanUp) = try makeDefaults()
        defer { cleanUp() }
        let store = EditorDraftStore(defaults: defaults)
        let context = ModelContext(try ModelContainerFactory.makeInMemoryContainer())
        let service = ExpenseService(context: context)
        let expense = try service.record(amount: try money("42.10"), category: .fuel, occurredAt: now)
        let form = EditorDraftForm.expense(expense.id)
        let baseline = EditorDraftBaseline(expense)
        #expect(EditorDraftRecords.state(of: form, in: context) == .present(baseline))

        store.save(EditorDraft(
            form: form,
            fields: .expense(amountText: "45.00", category: .fuel, occurredAt: now, noteText: ""),
            baseline: baseline,
            startedAt: now,
            updatedAt: now
        ))
        try service.delete(expense)

        let state = EditorDraftRecords.state(of: form, in: context)
        #expect(state == .missing)
        #expect(store.restorableDraft(for: form, record: state, asOf: now) == nil)
        #expect(store.draft(for: form) == nil)
    }

    @Test("The launch sweep keeps only drafts that could still be offered back")
    func launchSweep() throws {
        let (defaults, _, cleanUp) = try makeDefaults()
        defer { cleanUp() }
        let store = EditorDraftStore(defaults: defaults)
        let fixture = try ExportFixture()
        let shift = try fixture.completedShift()
        let delivery = try fixture.delivered(in: shift, acceptedAfter: 600)
        let laterDelivery = try fixture.delivered(in: shift, acceptedAfter: 3_600)
        let unchanged = try fixture.expense("42.10", hoursAfterStart: 9.5)
        let changed = try fixture.expense("6.50", category: .parkingAndTolls, hoursAfterStart: 10)
        try fixture.context.save()

        func keep(_ form: EditorDraftForm, _ baseline: EditorDraftBaseline?, updatedAt: Date? = nil) {
            store.save(EditorDraft(
                form: form,
                fields: form.editsExpense
                    ? .expense(amountText: "1.00", category: .other, occurredAt: now, noteText: "")
                    : .amount("1.00"),
                baseline: baseline,
                startedAt: updatedAt ?? now,
                updatedAt: updatedAt ?? now
            ))
        }
        keep(.newExpense, nil)
        keep(.expense(unchanged.id), EditorDraftBaseline(unchanged))
        keep(.expense(changed.id), EditorDraftBaseline(changed))
        keep(.shiftEarnings(shift.id), EditorDraftBaseline(earningsOf: shift))
        keep(.deliveryPay(delivery.id), EditorDraftBaseline(earningsOf: delivery))
        keep(.deliveryPay(laterDelivery.id), EditorDraftBaseline(earningsOf: laterDelivery),
             updatedAt: now.addingTimeInterval(-8 * 24 * 3600))
        keep(.shiftEarnings(UUID()), .amount(nil))

        // Changed some other way after its draft was kept.
        try ExpenseService(context: fixture.context).update(
            changed, amount: try money("7.00"), category: .parkingAndTolls,
            occurredAt: changed.occurredAt, noteText: ""
        )

        let discarded = store.discardUnusable(asOf: now) { form in
            EditorDraftRecords.state(of: form, in: fixture.context)
        }
        #expect(discarded == 3)
        let remaining = Set(store.storedForms)
        let expected: Set<EditorDraftForm> = [
            .newExpense, .expense(unchanged.id), .shiftEarnings(shift.id), .deliveryPay(delivery.id)
        ]
        #expect(remaining == expected)
    }

    @Test("A damaged entry costs that entry and nothing else")
    func damagedEntry() throws {
        let (defaults, _, cleanUp) = try makeDefaults()
        defer { cleanUp() }
        let store = EditorDraftStore(defaults: defaults)
        let good = newExpenseDraft(amount: "18.40")
        store.save(good)

        // Bytes no build wrote, under a key naming a real form, and an entry
        // under a key this build does not know.
        let damaged = EditorDraftForm.shiftEarnings(UUID())
        var raw = defaults.dictionary(forKey: EditorDraftStore.defaultsKey) ?? [:]
        raw[damaged.storageKey] = Data("not a draft".utf8)
        raw["tip/unknown"] = Data("{}".utf8)
        defaults.set(raw, forKey: EditorDraftStore.defaultsKey)

        #expect(store.draft(for: damaged) == nil)
        #expect(store.draft(for: .newExpense) == good)
        #expect(store.storedForms == [.newExpense])

        store.discardUnusable(asOf: now) { _ in .new }
        let keys = defaults.dictionary(forKey: EditorDraftStore.defaultsKey)?.keys.sorted() ?? []
        #expect(keys == ["expense/new"])
    }

    // MARK: When one is forgotten on purpose

    @Test("Saving, cancelling and Discard Changes each forget the draft")
    func clearedOnSaveCancelAndDiscard() throws {
        let (defaults, _, cleanUp) = try makeDefaults()
        defer { cleanUp() }
        let store = EditorDraftStore(defaults: defaults)
        let form = EditorDraftForm.deliveryPay(UUID())
        let baseline = EditorDraftBaseline.amount(nil)
        let seeded = EditorDraftFields.amount("8.50")

        // Save, then the sheet leaving: nothing it does afterwards keeps one.
        let saving = EditorDraftKeeper(store: store)
        _ = saving.open(form, baseline: baseline, initialFields: seeded, asOf: now)
        saving.keep(.amount("9.25"), at: now)
        #expect(store.draft(for: form) != nil)
        saving.finish()
        #expect(store.draft(for: form) == nil)
        saving.keep(.amount("9.30"), at: now)
        #expect(store.draft(for: form) == nil)
        #expect(!saving.hasChanges(.amount("9.30")), "A finished form no longer holds a swipe back")

        // Cancel is the same call, from a form that was never saved.
        let cancelling = EditorDraftKeeper(store: store)
        _ = cancelling.open(form, baseline: baseline, initialFields: seeded, asOf: now)
        cancelling.keep(.amount("7.00"), at: now)
        #expect(cancelling.hasChanges(.amount("7.00")))
        cancelling.finish()
        #expect(store.draft(for: form) == nil)

        // Discard Changes on a restored draft puts the starting values back.
        let typing = EditorDraftKeeper(store: store)
        _ = typing.open(form, baseline: baseline, initialFields: seeded, asOf: now)
        typing.keep(.amount("9.25"), at: now)
        let reopened = EditorDraftKeeper(store: store)
        #expect(reopened.open(form, baseline: baseline, initialFields: seeded, asOf: now) == .amount("9.25"))
        #expect(reopened.restored != nil)
        let putBack = reopened.discardRestored()
        #expect(putBack == seeded)
        #expect(reopened.restored == nil)
        #expect(store.draft(for: form) == nil)
        #expect(!reopened.hasChanges(seeded))
    }

    @Test("Opening a draft does not make it newer, and changing the fields back forgets it")
    func sessionChanges() {
        let form = EditorDraftForm.shiftEarnings(UUID())
        let restored = EditorDraft(
            form: form,
            fields: .amount("90.00"),
            baseline: .amount(nil),
            startedAt: now.addingTimeInterval(-7_200),
            updatedAt: now.addingTimeInterval(-3_600)
        )
        var session = EditorDraftSession(form: form, baseline: .amount(nil), initialFields: .amount(""), restored: restored)
        #expect(session.openingFields == .amount("90.00"))
        #expect(session.hasChanges(.amount("90.00")))

        // Showing what was restored is not a change.
        let shown = session.change(to: .amount("90.00"), at: now)
        #expect(shown == .none)

        // A real change keeps the start the draft already had.
        let edited = session.change(to: .amount("95.00"), at: now)
        let expected = EditorDraft(
            form: form, fields: .amount("95.00"), baseline: .amount(nil),
            startedAt: restored.startedAt, updatedAt: now
        )
        #expect(edited == .save(expected))

        // Back to the starting values: nothing left to keep.
        let reverted = session.change(to: .amount(""), at: now)
        #expect(reverted == .discard)

        // A new run of changes starts again.
        let later = now.addingTimeInterval(5)
        let resumed = session.change(to: .amount("1"), at: later)
        let restarted = EditorDraft(form: form, fields: .amount("1"), baseline: .amount(nil), startedAt: later, updatedAt: later)
        #expect(resumed == .save(restarted))

        session.finish()
        let afterFinish = session.change(to: .amount("2"), at: later)
        #expect(afterFinish == .none)
        #expect(!session.hasChanges(.amount("2")))
    }

    @Test("A draft whose fields match what the form would show anyway is not offered")
    func identicalDraftIsNotOffered() throws {
        let (defaults, _, cleanUp) = try makeDefaults()
        defer { cleanUp() }
        let store = EditorDraftStore(defaults: defaults)
        let form = EditorDraftForm.shiftEarnings(UUID())
        store.save(EditorDraft(form: form, fields: .amount("80.00"), baseline: .amount(nil), startedAt: now, updatedAt: now))

        let keeper = EditorDraftKeeper(store: store)
        let opened = keeper.open(form, baseline: .amount(nil), initialFields: .amount("80.00"), asOf: now)
        #expect(opened == .amount("80.00"))
        #expect(keeper.restored == nil)
        #expect(store.draft(for: form) == nil)
    }

    @Test("A form opens once per presentation, so reappearing never re-seeds it")
    func opensOnce() throws {
        let (defaults, _, cleanUp) = try makeDefaults()
        defer { cleanUp() }
        let keeper = EditorDraftKeeper(store: EditorDraftStore(defaults: defaults))
        let form = EditorDraftForm.shiftEarnings(UUID())
        #expect(keeper.open(form, baseline: .amount(nil), initialFields: .amount(""), asOf: now) == .amount(""))
        keeper.keep(.amount("64.00"), at: now)
        #expect(keeper.open(form, baseline: .amount(nil), initialFields: .amount(""), asOf: now) == nil)

        var seed = FormSeed<String>()
        #expect(!seed.hasChanges("anything"), "A form that has not opened has nothing to lose")
        let first = seed.seed("12.00")
        let second = seed.seed("15.00")
        #expect(first)
        #expect(!second)
        #expect(seed.initial == "12.00")
        #expect(seed.hasChanges("12.50"))
        #expect(!seed.hasChanges("12.00"))
    }

    // MARK: Where they are kept

    @Test("A throwaway launch keeps drafts in a suite of its own, emptied at launch unless told to keep them")
    func throwawaySuite() throws {
        let (standard, _, cleanUpStandard) = try makeDefaults()
        let throwawayName = "DashPilotTests.ThrowawayDrafts.\(UUID().uuidString)"
        defer {
            cleanUpStandard()
            UserDefaults(suiteName: throwawayName)?.removePersistentDomain(forName: throwawayName)
        }
        let inMemory = [LaunchArgument.inMemoryStore]
        let keeping = [LaunchArgument.inMemoryStore, LaunchArgument.keepTestDrafts]

        #expect(EditorDraftStore.location(forLaunchArguments: []) == .standard)
        #expect(
            EditorDraftStore.location(forLaunchArguments: [LaunchArgument.keepTestDrafts]) == .standard,
            "Keeping drafts is not, on its own, a throwaway launch"
        )
        #expect(EditorDraftStore.location(forLaunchArguments: inMemory) == .throwaway(clearedAtLaunch: true))
        #expect(EditorDraftStore.location(forLaunchArguments: keeping) == .throwaway(clearedAtLaunch: false))
        for argument in LaunchArgument.throwawayStoreArguments {
            #expect(EditorDraftStore.location(forLaunchArguments: [argument]) == .throwaway(clearedAtLaunch: true))
        }

        func launch(_ arguments: [String]) -> EditorDraftStore {
            EditorDraftStore.forLaunch(arguments: arguments, standard: standard, throwawaySuiteName: throwawayName)
        }

        // The driver's own draft, kept by an ordinary launch.
        let real = launch([])
        real.save(newExpenseDraft(amount: "12.00"))

        // A journey's launch neither sees it nor touches it.
        let journey = launch(inMemory)
        #expect(journey.draft(for: .newExpense) == nil)
        journey.save(newExpenseDraft(amount: "18.40"))
        #expect(real.draft(for: .newExpense)?.fields.amountText == "12.00")

        // Relaunched to keep them, the journey's draft is still there.
        let kept = launch(keeping)
        #expect(kept.draft(for: .newExpense)?.fields.amountText == "18.40")

        // Relaunched without, it is gone before anything can read it.
        let next = launch(inMemory)
        #expect(next.storedForms.isEmpty)

        // And the driver's own is exactly where it was.
        #expect(launch([]).draft(for: .newExpense)?.fields.amountText == "12.00")
    }

    @Test("Deleting a shift names the drafts for its earnings and for each of its deliveries")
    func formsTypedAgainstAShift() throws {
        let fixture = try ExportFixture()
        let shift = try fixture.completedShift()
        let first = try fixture.delivered(in: shift, acceptedAfter: 600)
        let second = try fixture.cancelled(in: shift, acceptedAfter: 3_600)
        let forms = Set(EditorDraftForm.forms(typedAgainst: shift))
        let expected: Set<EditorDraftForm> = [.shiftEarnings(shift.id), .deliveryPay(first.id), .deliveryPay(second.id)]
        #expect(forms == expected)
    }

    // MARK: What a draft is not

    /// What the four reads that matter produce for one period.
    private struct Reading: Equatable {
        let snapshot: PeriodDataSnapshot
        let document: ExportDocument
        let json: Data
        let csv: Data
    }

    @Test("A kept draft changes no Money figure and no export")
    func draftsAreNotRecords() throws {
        let fixture = try ExportFixture()
        let paid = try fixture.completedShift(earnings: "86.25")
        let delivery = try fixture.delivered(in: paid, acceptedAfter: 600, earnings: "9.50")
        // No amount recorded: the gap a draft must never fill.
        let unpaid = try fixture.completedShift(startedAfter: 14, lasting: 2)
        let expense = try fixture.expense("42.10", hoursAfterStart: 9.5, note: "Half tank")
        try fixture.context.save()

        let period = try #require(ReportingPeriod(unit: .week, containing: fixture.at(9), calendar: ExportFixture.calendar))
        let request = PeriodLoadRequest(
            period: period,
            includesRouteDetails: true,
            includesExpenseRows: true,
            includesFuelEstimates: true,
            activityCalendar: ExportFixture.calendar,
            patternsCalendar: ExportFixture.calendar
        )
        let exporter = ShiftExportService(context: fixture.context, calendar: ExportFixture.calendar)
        let encoder = ExportDocumentEncoder()
        func read() throws -> Reading {
            let document = try exporter.document(for: .period(period), exportedAt: ExportFixture.start)
            return Reading(
                snapshot: try PeriodDataLoader.load(request, in: fixture.container),
                document: document,
                json: try encoder.data(for: document, as: .json),
                csv: try encoder.data(for: document, as: .csv)
            )
        }
        let before = try read()

        // The store this process uses, because that is the one anything
        // reading drafts by mistake would reach. What it held is put back.
        let store = EditorDraftStore.shared
        let previousNewExpense = store.draft(for: .newExpense)
        let drafts: [EditorDraft] = [
            EditorDraft(form: .shiftEarnings(unpaid.id), fields: .amount("120.00"),
                        baseline: EditorDraftBaseline(earningsOf: unpaid), startedAt: now, updatedAt: now),
            EditorDraft(form: .shiftEarnings(paid.id), fields: .amount("1000.00"),
                        baseline: EditorDraftBaseline(earningsOf: paid), startedAt: now, updatedAt: now),
            EditorDraft(form: .deliveryPay(delivery.id), fields: .amount("50.00"),
                        baseline: EditorDraftBaseline(earningsOf: delivery), startedAt: now, updatedAt: now),
            EditorDraft(
                form: .expense(expense.id),
                fields: .expense(amountText: "420.10", category: .maintenance, occurredAt: fixture.at(30), noteText: "Typed"),
                baseline: EditorDraftBaseline(expense), startedAt: now, updatedAt: now
            ),
            EditorDraft(
                form: .newExpense,
                fields: .expense(amountText: "18.40", category: .fuel, occurredAt: fixture.at(10), noteText: ""),
                baseline: nil, startedAt: now, updatedAt: now
            )
        ]
        defer {
            store.discard(drafts.map(\.form))
            if let previousNewExpense { store.save(previousNewExpense) }
        }
        for draft in drafts { store.save(draft) }

        let after = try read()

        // The drafts really were there while everything was read.
        let stored = Set(store.storedForms)
        #expect(stored.isSuperset(of: drafts.map(\.form)))

        #expect(after == before)
        let recordedEarnings = try money("86.25")
        #expect(after.snapshot.overview.earnings == recordedEarnings)
        #expect(after.snapshot.overview.earningsCoverage == MetricCoverage(contributingCount: 1, eligibleCount: 2))
        #expect(after.snapshot.overview.expenseCount == 1)
        #expect(after.document.expenses.map(\.amount.string) == ["42.10"])
        #expect(unpaid.grossEarnings == nil)
    }

    // MARK: What the notice says

    @Test("The notice names the time of the last change, and the day when it was not today")
    func restoredStatement() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let locale = Locale(identifier: "en_US")
        let morning = now.addingTimeInterval(9 * 3600 + 5 * 60)

        let today = EditorDraft(form: .newExpense, fields: .amount(""), baseline: nil, startedAt: morning, updatedAt: morning)
        let sameDay = today.restoredStatement(asOf: morning.addingTimeInterval(3600), calendar: calendar, locale: locale)
        #expect(sameDay.hasPrefix("Restored unsaved changes from "))
        #expect(sameDay.hasSuffix("."))
        #expect(sameDay.contains("9:05"))
        #expect(!sameDay.contains("Jun"))

        let lastWeek = today.restoredStatement(asOf: morning.addingTimeInterval(5 * 24 * 3600), calendar: calendar, locale: locale)
        #expect(lastWeek.hasPrefix("Restored unsaved changes from "))
        #expect(lastWeek.contains("Jun"))
        #expect(lastWeek.contains("17"))
        #expect(lastWeek.contains("9:05"))
    }
}
