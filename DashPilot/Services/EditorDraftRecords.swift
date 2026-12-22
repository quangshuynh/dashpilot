import Foundation
import SwiftData

/// What the record behind a draft holds now, read from the store.
///
/// The one place a draft is compared with the store. A form compares its own
/// record when it opens; the launch sweep compares every draft at once, so a
/// draft typed against a record that was deleted or changed some other way is
/// thrown away rather than left waiting for a form that will never open.
@MainActor
enum EditorDraftRecords {
    /// What the record `form` edits holds now in `context`.
    ///
    /// A record that cannot be read is reported missing: a draft is never
    /// applied to something the store cannot show.
    static func state(of form: EditorDraftForm, in context: ModelContext) -> EditorDraft.RecordState {
        switch form {
        case .newExpense:
            return .new
        case let .expense(id):
            var descriptor = FetchDescriptor<Expense>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            guard let expense = try? context.fetch(descriptor).first else { return .missing }
            return .present(EditorDraftBaseline(expense))
        case let .shiftEarnings(id):
            var descriptor = FetchDescriptor<Shift>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            guard let shift = try? context.fetch(descriptor).first else { return .missing }
            return .present(EditorDraftBaseline(earningsOf: shift))
        case let .deliveryPay(id):
            var descriptor = FetchDescriptor<Delivery>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            guard let delivery = try? context.fetch(descriptor).first else { return .missing }
            return .present(EditorDraftBaseline(earningsOf: delivery))
        }
    }
}

extension EditorDraftBaseline {
    /// The four values an expense's form would overwrite.
    nonisolated init(_ expense: Expense) {
        self = .expense(
            amount: expense.amount,
            category: expense.category,
            occurredAt: expense.occurredAt,
            note: expense.note
        )
    }

    /// The one value a shift's earnings form would overwrite: its recorded
    /// gross, or none.
    nonisolated init(earningsOf shift: Shift) {
        self = .amount(shift.grossEarnings)
    }

    /// The one value a delivery's pay form would overwrite: its recorded gross,
    /// or none.
    ///
    /// The expectation is deliberately not part of it. The form never writes
    /// an expectation, so removing one while a draft is kept leaves nothing the
    /// draft would overwrite unseen.
    nonisolated init(earningsOf delivery: Delivery) {
        self = .amount(delivery.grossEarnings)
    }
}

extension EditorDraftForm {
    /// Every form whose draft was typed against `shift` or one of its
    /// deliveries: the forms to forget when the shift is deleted.
    @MainActor
    static func forms(typedAgainst shift: Shift) -> [EditorDraftForm] {
        [.shiftEarnings(shift.id)] + shift.deliveries.map { .deliveryPay($0.id) }
    }
}
