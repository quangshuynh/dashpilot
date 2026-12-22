import Foundation
import SwiftData
import Testing
@testable import DashPilot

/// What returning to DashPilot must never do: start a second shift, bring an
/// ended one back, record one tap's worth of data twice, or put an amount typed
/// for one shift into another.
///
/// The lifecycle rules themselves are proved in `ShiftServiceTests` and are not
/// repeated. What is proved here is that they hold across the ways the app is
/// re-entered: a fresh read of the store as on returning to the foreground, a
/// store reopened as after the app was terminated, a second entry point (an App
/// Intent) asking for the same thing, and a Save tapped again while its sheet
/// is leaving.
///
/// Every operation is given its timestamp, and every amount is invented.
@MainActor
@Suite("Shift lifecycle reliability")
struct ShiftLifecycleReliabilityTests {
    private let start = Date(timeIntervalSince1970: 1_756_000_000)

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    private func money(_ text: String) throws -> Money {
        try #require(Money(exact: text))
    }

    private func unfinishedShifts(in container: ModelContainer) throws -> [Shift] {
        try ModelContext(container).fetch(FetchDescriptor<Shift>(predicate: #Predicate { $0.endedAt == nil }))
    }

    private func shiftCount(in container: ModelContainer) throws -> Int {
        try ModelContext(container).fetchCount(FetchDescriptor<Shift>())
    }

    /// A store location that is deleted when the test finishes.
    private func makeStoreURL() throws -> (url: URL, cleanUp: () -> Void) {
        let directory = URL.temporaryDirectory
            .appending(path: "DashPilotLifecycleReliability-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return (
            directory.appending(path: "DashPilot.store"),
            { try? FileManager.default.removeItem(at: directory) }
        )
    }

    // MARK: Starting

    @Test("A second start leaves exactly one running shift")
    func secondStartIsRefused() throws {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let service = ShiftService(context: ModelContext(container))
        let first = try service.startShift(at: start)

        #expect(throws: ShiftLifecycleError.shiftAlreadyActive(startedAt: start)) {
            try service.startShift(at: at(60))
        }
        let running = try unfinishedShifts(in: container)
        #expect(running.map(\.id) == [first.id])
        #expect(try shiftCount(in: container) == 1)
    }

    @Test("Reading the store again after starting finds the same shift, and nothing can start another")
    func foregroundReloadDoesNotDuplicate() throws {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let started = try ShiftService(context: ModelContext(container)).startShift(at: start)

        // Returning to the foreground reads the store through a context that
        // did not make the shift, as a relaunch does.
        let returning = ShiftService(context: ModelContext(container))
        let found = try returning.activeShift()
        #expect(found?.id == started.id)

        // A Start tapped again from that screen, and the same request from an
        // App Intent, both meet the one rule.
        #expect(throws: ShiftLifecycleError.shiftAlreadyActive(startedAt: start)) {
            try returning.startShift(at: at(1_800))
        }
        let intents = IntentLifecycleService(context: ModelContext(container))
        #expect(throws: IntentLifecycleError.shift(.shiftAlreadyActive(startedAt: start))) {
            try intents.startShift(at: at(1_860))
        }

        let running = try unfinishedShifts(in: container)
        #expect(running.map(\.id) == [started.id])
        #expect(try shiftCount(in: container) == 1)
    }

    @Test("A store reopened after the app was terminated holds the one running shift and refuses another")
    func relaunchDoesNotDuplicate() throws {
        let (storeURL, cleanUp) = try makeStoreURL()
        defer { cleanUp() }

        let startedID: UUID
        do {
            let container = try ModelContainerFactory.makeContainer(at: storeURL)
            startedID = try ShiftService(context: ModelContext(container)).startShift(at: start).id
        }

        let reopened = try ModelContainerFactory.makeContainer(at: storeURL)
        let service = ShiftService(context: ModelContext(reopened))
        #expect(try service.activeShift()?.id == startedID)
        #expect(throws: ShiftLifecycleError.shiftAlreadyActive(startedAt: start)) {
            try service.startShift(at: at(3_600))
        }
        #expect(try shiftCount(in: reopened) == 1)
    }

    // MARK: Ending

    @Test("Ending and then resuming does not bring the shift back or make a new one")
    func endingThenResumingDoesNotRecreate() throws {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let service = ShiftService(context: ModelContext(container))
        let shift = try service.startShift(at: start)
        try service.endActiveShift(at: at(7_200))

        // A resume reaching the store after the end, as a stale control or a
        // repeated request would.
        let returning = ShiftService(context: ModelContext(container))
        #expect(throws: ShiftLifecycleError.noActiveShift) {
            try returning.resumeActiveShift(at: at(7_260))
        }
        #expect(try returning.activeShift() == nil)
        #expect(try unfinishedShifts(in: container).isEmpty)

        let all = try ModelContext(container).fetch(FetchDescriptor<Shift>())
        #expect(all.map(\.id) == [shift.id])
        #expect(all.first?.endedAt == at(7_200))
    }

    // MARK: Saving twice

    @Test("A second Save while an Add Expense sheet is leaving records nothing more")
    func expenseSavedOnce() throws {
        let context = ModelContext(try ModelContainerFactory.makeInMemoryContainer())
        let service = ExpenseService(context: context)
        var gate = SubmissionGate()

        let first = try gate.submit { _ = try service.record(amount: try money("42.10"), category: .fuel, occurredAt: start) }
        let second = try gate.submit { _ = try service.record(amount: try money("42.10"), category: .fuel, occurredAt: start) }
        #expect(first)
        #expect(!second)
        #expect(gate.isClosed)
        #expect(try context.fetchCount(FetchDescriptor<Expense>()) == 1)
    }

    @Test("A refused Save leaves the sheet able to save the corrected entry, once")
    func refusedSaveReopens() throws {
        let context = ModelContext(try ModelContainerFactory.makeInMemoryContainer())
        let service = ExpenseService(context: context)
        var gate = SubmissionGate()

        var refusal: ExpenseRecordingError?
        do {
            try gate.submit { _ = try service.record(amount: try money("-5.00"), category: .fuel, occurredAt: start) }
        } catch let error as ExpenseRecordingError {
            refusal = error
        }
        #expect(refusal == .invalidExpense(.negativeAmount))
        #expect(!gate.isClosed, "A refusal keeps the sheet open, so the driver can correct it")

        let corrected = try gate.submit { _ = try service.record(amount: try money("5.00"), category: .fuel, occurredAt: start) }
        let again = try gate.submit { _ = try service.record(amount: try money("5.00"), category: .fuel, occurredAt: start) }
        #expect(corrected)
        #expect(!again)
        #expect(try context.fetchCount(FetchDescriptor<Expense>()) == 1)
    }

    @Test("A second Save while an Add a Tip sheet is leaving records one tip")
    func tipSavedOnce() throws {
        let fixture = try ExportFixture()
        let shift = try fixture.completedShift()
        let delivery = try fixture.delivered(in: shift, acceptedAfter: 600)
        try fixture.context.save()
        let service = DeliveryService(context: fixture.context)
        var gate = SubmissionGate()

        for _ in 0..<2 {
            try gate.submit {
                _ = try service.addAdditionalTip(try money("3.00"), method: .cash, on: delivery, at: fixture.at(13))
            }
        }
        #expect(delivery.additionalTips.count == 1)
    }

    @Test("A second Save while an Add Vehicle sheet is leaving adds one vehicle")
    func vehicleSavedOnce() throws {
        let context = ModelContext(try ModelContainerFactory.makeInMemoryContainer())
        let service = SettingsService(context: context)
        var gate = SubmissionGate()

        for _ in 0..<2 {
            try gate.submit { _ = try service.addVehicle(name: "Test Hatchback", milesPerGallon: 32, createdAt: start) }
        }
        #expect(service.vehicleProfiles().count == 1)
    }

    @Test("A new presentation of a form can save again, which is how a second real expense is recorded")
    func newPresentationSavesAgain() throws {
        let context = ModelContext(try ModelContainerFactory.makeInMemoryContainer())
        let service = ExpenseService(context: context)

        for amount in ["42.10", "6.50"] {
            // Each sheet holds its own gate.
            var gate = SubmissionGate()
            try gate.submit { _ = try service.record(amount: try money(amount), category: .fuel, occurredAt: start) }
        }
        #expect(try context.fetchCount(FetchDescriptor<Expense>()) == 2)
    }

    // MARK: A draft and its shift

    @Test("A shift's earnings draft is offered back to that shift only, and never once it has changed")
    func earningsDraftStaysWithItsShift() throws {
        let suiteName = "DashPilotTests.LifecycleDrafts.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = EditorDraftStore(defaults: defaults)
        let now = start.addingTimeInterval(86_400)

        let fixture = try ExportFixture()
        let first = try fixture.completedShift(startedAfter: 9)
        let second = try fixture.completedShift(startedAfter: 14)
        try fixture.context.save()

        let typing = EditorDraftKeeper(store: store)
        _ = typing.open(.shiftEarnings(first.id), baseline: EditorDraftBaseline(earningsOf: first),
                        initialFields: .amount(""), asOf: now)
        typing.keep(.amount("120.00"), at: now)

        // The other shift's form finds nothing.
        let other = EditorDraftKeeper(store: store)
        let otherFields = other.open(.shiftEarnings(second.id), baseline: EditorDraftBaseline(earningsOf: second),
                                     initialFields: .amount(""), asOf: now)
        #expect(otherFields == .amount(""))
        #expect(other.restored == nil)

        // Its own does.
        let own = EditorDraftKeeper(store: store)
        let ownFields = own.open(.shiftEarnings(first.id), baseline: EditorDraftBaseline(earningsOf: first),
                                 initialFields: .amount(""), asOf: now)
        #expect(ownFields == .amount("120.00"))

        // Opening it wrote nothing to either shift: only Save does.
        #expect(first.grossEarnings == nil)
        #expect(second.grossEarnings == nil)

        // Once the shift's amount is recorded some other way, the draft was
        // typed against a value that is no longer there: it is not offered,
        // and it is gone.
        try ShiftService(context: fixture.context).setGrossEarnings(try money("80.00"), on: first)
        let afterChange = EditorDraftKeeper(store: store)
        let changedFields = afterChange.open(.shiftEarnings(first.id), baseline: EditorDraftBaseline(earningsOf: first),
                                             initialFields: .amount("80.00"), asOf: now)
        #expect(changedFields == .amount("80.00"))
        #expect(afterChange.restored == nil)
        #expect(store.draft(for: .shiftEarnings(first.id)) == nil)
    }
}
