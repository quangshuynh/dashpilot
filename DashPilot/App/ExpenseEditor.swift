import SwiftData
import SwiftUI

/// Records a new operating cost, or corrects one already recorded.
///
/// ## A record, saved once
///
/// Nothing on this sheet reaches the store until the driver taps Save, which
/// is the same rule the earnings editors follow. Cancel writes nothing.
///
/// ## An unsaved entry survives the app being closed
///
/// What the driver has typed is kept as an ``EditorDraft`` outside the store as
/// they type it, so iOS ending the app in the background does not lose it.
/// The next time this form opens for the same expense (or for a new one) it is
/// offered back with a notice and a Discard Changes button, unless it is more
/// than seven days old or the expense has changed or gone since. A draft is
/// never a record: no total, list or export reads one. Save and Cancel both
/// forget it, and a swipe down cannot dismiss the sheet while it holds
/// unsaved changes, so Cancel is the one way to throw them away.
///
/// ## Not a driving surface
///
/// Typing an amount and a note is a stopped-vehicle task, and this sheet is
/// reached from the expense list rather than from the shift controls. It is
/// never presented during a delivery flow and never interrupts one.
///
/// ## What it does not ask for
///
/// Which shift the cost belongs to. There is no such field because there is no
/// such fact: an expense carries the date it happened, and DashPilot does not
/// attach one to a shift or divide it across work. See ``Expense``.
struct ExpenseEditor: View {
    /// The expense being corrected, or `nil` when recording a new one.
    let expense: Expense?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase

    @State private var amountText = ""
    @State private var category: ExpenseCategory = .fuel
    @State private var occurredAt = Date.now
    @State private var noteText = ""
    @State private var message: String?
    @State private var isConfirmingDelete = false
    @State private var deletionFailure: String?
    @State private var drafts = EditorDraftKeeper()
    @State private var submission = SubmissionGate()

    /// The present, for the bound on the date picker.
    ///
    /// Read when the sheet appears and again on returning to the foreground,
    /// rather than continuously: the bound must not move under the driver while
    /// they are choosing, but a sheet left open across a midnight must not go on
    /// refusing the day it is now. Only the bound moves; ``occurredAt`` is the
    /// driver's own choice and is never rewritten.
    @State private var now = Date.now

    @FocusState private var isAmountFocused: Bool

    private var isEditing: Bool { expense != nil }

    var body: some View {
        NavigationStack {
            Form {
                if let restored = drafts.restored {
                    RestoredDraftNotice(
                        draft: restored,
                        discardHint: isEditing ? "Puts back the expense as it is saved." : "Clears what you entered.",
                        discard: discardRestored
                    )
                }
                amountSection
                detailSection
                noteSection
                if isEditing { deleteSection }
            }
            .dashCanvas()
            .navigationTitle(isEditing ? "Edit Expense" : "Add Expense")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel, action: cancel)
                        .accessibilityIdentifier("cancelExpenseButton")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(submission.isClosed)
                        .accessibilityIdentifier("saveExpenseButton")
                }
            }
        }
        // A swipe would throw away what the driver typed with no way back, so
        // it is refused while there is anything to lose. Cancel stays one tap.
        .interactiveDismissDisabled(drafts.hasChanges(fields))
        .confirmationDialog("Delete Expense?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete Expense", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) {}
        } message: {
            if let expense {
                Text("Delete \(expense.category.title), \(expense.amount.formatted(locale: locale))? This cannot be undone.")
            }
        }
        .alert("Expense Not Deleted", isPresented: Binding(
            get: { deletionFailure != nil }, set: { if !$0 { deletionFailure = nil } }
        )) {
            Button("OK", role: .cancel) { deletionFailure = nil }
        } message: { Text(deletionFailure ?? "That expense could not be deleted.") }
        .onAppear(perform: seed)
        .onChange(of: fields) { _, fields in drafts.keep(fields) }
        .onChange(of: scenePhase) { _, phase in
            // `.active` only, for the reason the summary screen ignores
            // `.inactive`: the app switcher is not the driver leaving.
            if phase == .active { now = .now }
            // Kept as the app leaves too: iOS may end it in the background
            // without another chance to save anything.
            if phase == .background { drafts.keep(fields) }
        }
    }

    // MARK: Sections

    private var amountSection: some View {
        Section {
            // A decimal pad: the field holds an amount, and a full keyboard
            // offers a driver in a parked car a lot of keys that can only
            // produce a validation message.
            TextField(placeholder, text: $amountText)
                .keyboardType(.decimalPad)
                .focused($isAmountFocused)
                .dashFont(.metric)
                .accessibilityIdentifier("expenseAmountField")
                .accessibilityLabel("Expense amount")
                .onChange(of: amountText) { _, _ in message = nil }

            if let message {
                DashValidationMessage(message: message, identifier: "expenseValidationMessage")
            }
        } header: {
            Text("Amount")
        } footer: {
            Text(
                """
                What this cost, as you record it. DashPilot reads no card, receipt or app, and \
                estimates no cost from your mileage.
                """
            )
        }
    }

    private var detailSection: some View {
        Section {
            Picker("Category", selection: $category) {
                ForEach(ExpenseCategory.allCases) { category in
                    Label(category.title, systemImage: category.systemImage).tag(category)
                }
            }
            .accessibilityIdentifier("expenseCategoryPicker")

            // Date and time: two costs on one day are told apart by the time,
            // and the time is what puts a cost recorded around midnight in the
            // day the driver means.
            //
            // Bounded at the present. An expense is something that already
            // happened, and a mistyped year would silently drop the record out
            // of every period the driver looks at.
            DatePicker(
                "Date",
                selection: $occurredAt,
                in: ...latestSelectableMoment,
                displayedComponents: [.date, .hourAndMinute]
            )
            .accessibilityIdentifier("expenseDatePicker")
        } header: {
            Text("Details")
        } footer: {
            Text(
                """
                An expense belongs to the date you give it, not to a shift. DashPilot never attaches a \
                cost to a shift or delivery, or divides one across your work.
                """
            )
        }
    }

    private var noteSection: some View {
        Section {
            TextField("Optional", text: $noteText, axis: .vertical)
                .lineLimit(1...3)
                .accessibilityIdentifier("expenseNoteField")
                .accessibilityLabel("Expense note, optional")
                .onChange(of: noteText) { _, _ in message = nil }
        } header: {
            Text("Note")
        } footer: {
            Text(
                """
                A short reminder of the purchase, up to \(ExpenseNote.maximumLength) characters. It \
                stays on this device, is never logged, and is included in an export you share.
                """
            )
        }
    }

    private var deleteSection: some View {
        Section {
            Button("Delete Expense", role: .destructive) { isConfirmingDelete = true }
                .dashFont(.body)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("deleteExpenseButton")
        } footer: {
            Text("Removes this record entirely. Nothing else in DashPilot changes.")
        }
    }

    // MARK: Behaviour

    private var placeholder: String { MoneyInput(locale: locale).placeholder }

    /// Today is selectable in full; tomorrow is not. The same rule the custom
    /// range picker applies, for the same reason: DashPilot records what has
    /// already happened.
    private var latestSelectableMoment: Date { max(now, occurredAt) }

    /// What the form holds, exactly as typed: what a draft keeps.
    private var fields: EditorDraftFields {
        .expense(amountText: amountText, category: category, occurredAt: occurredAt, noteText: noteText)
    }

    private var draftForm: EditorDraftForm { expense.map { .expense($0.id) } ?? .newExpense }

    /// Fills the form once per presentation: from a draft that may be offered
    /// back, otherwise from the expense, otherwise blank.
    ///
    /// A restored draft keeps the date and time it showed. Today is never
    /// put in its place, so a restored cost stays in the day and period the
    /// driver gave it.
    private func seed() {
        let initial: EditorDraftFields
        if let expense {
            initial = .expense(
                amountText: MoneyInput(locale: locale).text(for: expense.amount),
                category: expense.category,
                occurredAt: expense.occurredAt,
                noteText: expense.note ?? ""
            )
        } else {
            initial = .expense(amountText: "", category: .fuel, occurredAt: occurredAt, noteText: "")
        }
        guard let opening = drafts.open(
            draftForm,
            baseline: expense.map(EditorDraftBaseline.init),
            initialFields: initial
        ) else { return }
        show(opening)
        if expense == nil { isAmountFocused = true }
    }

    private func show(_ fields: EditorDraftFields) {
        amountText = fields.amountText
        category = fields.expenseCategory ?? .fuel
        occurredAt = fields.occurredAt ?? occurredAt
        noteText = fields.noteText ?? ""
    }

    private func discardRestored() {
        guard let initial = drafts.discardRestored() else { return }
        message = nil
        show(initial)
    }

    private func cancel() {
        drafts.finish()
        dismiss()
    }

    private func save() {
        do {
            let amount = try MoneyInput(locale: locale).amount(from: amountText)
            let service = ExpenseService(context: modelContext)
            // One write per presentation: a second tap while the sheet is
            // leaving would otherwise record the same expense twice.
            let didSave = try submission.submit {
                if let expense {
                    try service.update(
                        expense,
                        amount: amount,
                        category: category,
                        occurredAt: occurredAt,
                        noteText: noteText
                    )
                } else {
                    try service.record(
                        amount: amount,
                        category: category,
                        occurredAt: occurredAt,
                        noteText: noteText
                    )
                }
            }
            guard didSave else { return }
            drafts.finish()
            dismiss()
        } catch let error as MoneyInputError {
            // The sheet stays open with what the driver typed: an amount that
            // could not be saved is not a reason to make them type it again.
            message = error.message(for: .expense)
            isAmountFocused = true
        } catch {
            message = (error as? any LocalizedError)?.errorDescription
                ?? "That expense could not be saved."
        }
    }

    private func delete() {
        guard let expense else { return }
        do {
            try ExpenseService(context: modelContext).delete(expense)
            // Nothing typed against a deleted expense is kept.
            drafts.finish()
            dismiss()
        } catch {
            deletionFailure = (error as? any LocalizedError)?.errorDescription
                ?? "That expense could not be deleted."
        }
    }
}

#if DEBUG
#Preview("Add expense") {
    PreviewSupport.expenseEditor(editingExisting: false)
}

#Preview("Edit expense") {
    PreviewSupport.expenseEditor(editingExisting: true)
}
#endif
