import SwiftData
import SwiftUI

/// Records or changes what a completed shift paid.
///
/// Presented only from a finished shift in history. Typing an amount is the
/// kind of task that must happen while stopped, so nothing anywhere in the app
/// offers earnings entry during a running shift — and the model refuses it as
/// well, because a screen that is merely never presented is not a rule.
///
/// The store is written once, when the driver taps Save or Remove. Cancel
/// leaves the recorded amount exactly as it was.
///
/// What the driver types is also kept as an ``EditorDraft`` outside the store,
/// so an amount typed and then lost to the app being closed is offered back
/// the next time this form opens for the same shift, unless it is more than
/// seven days old or the shift's recorded amount has changed since. It counts
/// toward nothing until it is saved, and a swipe down cannot dismiss the sheet
/// while it holds an unsaved change.
struct ShiftEarningsEditor: View {
    let shift: Shift

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @Environment(\.scenePhase) private var scenePhase

    /// The typed amount. Seeded once from the stored amount or a kept draft,
    /// and never read by anything but ``save()`` and the draft.
    @State private var text = ""
    @State private var message: String?
    @State private var drafts = EditorDraftKeeper()
    @FocusState private var isAmountFocused: Bool

    private var hasRecordedEarnings: Bool { shift.grossEarnings != nil }

    var body: some View {
        NavigationStack {
            Form {
                if let restored = drafts.restored {
                    RestoredDraftNotice(
                        draft: restored,
                        discardHint: "Puts back what is saved for this shift.",
                        discard: discardRestored
                    )
                }

                Section {
                    // A decimal pad: the field holds an amount, and a full
                    // keyboard would offer a driver in a parked car a lot of
                    // keys that can only produce a validation message.
                    TextField(placeholder, text: $text)
                        .keyboardType(.decimalPad)
                        .focused($isAmountFocused)
                        .dashFont(.metric)
                        .monospacedDigit()
                        .accessibilityIdentifier("earningsAmountField")
                        .accessibilityLabel("Gross earnings")
                        .onChange(of: text) { _, _ in
                            // The message describes the text that produced it,
                            // so it goes as soon as the text does.
                            message = nil
                        }

                    if let message {
                        DashValidationMessage(message: message, identifier: "earningsValidationMessage")
                    }
                } header: {
                    Text("Gross Earnings")
                } footer: {
                    Text(
                        """
                        What this shift paid, as you record it. Nothing is imported or checked; it is \
                        your own figure, kept on this device.
                        """
                    )
                }

                if hasRecordedEarnings {
                    Section {
                        Button("Remove Earnings", role: .destructive, action: remove)
                            .dashFont(.body)
                            .frame(maxWidth: .infinity)
                            .accessibilityIdentifier("removeEarningsButton")
                    } footer: {
                        Text("Removes the amount entirely. A shift with no amount recorded is not the same as one that paid $0.00.")
                    }
                }
            }
            .dashCanvas()
            .navigationTitle(hasRecordedEarnings ? "Edit Earnings" : "Add Earnings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel, action: cancel)
                        .accessibilityIdentifier("cancelEarningsButton")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .accessibilityIdentifier("saveEarningsButton")
                }
            }
        }
        // A swipe would lose the typed amount with no way back. Cancel stays
        // one tap.
        .interactiveDismissDisabled(drafts.hasChanges(.amount(text)))
        .onAppear(perform: seed)
        .onChange(of: text) { _, text in drafts.keep(.amount(text)) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { drafts.keep(.amount(text)) }
        }
    }

    private var placeholder: String { MoneyInput(locale: locale).placeholder }

    /// Fills the field once per presentation: from a draft that may be offered
    /// back, otherwise from the recorded amount. An empty draft stays empty; it
    /// is never shown as zero.
    private func seed() {
        let recorded = shift.grossEarnings.map { MoneyInput(locale: locale).text(for: $0) } ?? ""
        guard let opening = drafts.open(
            .shiftEarnings(shift.id),
            baseline: EditorDraftBaseline(earningsOf: shift),
            initialFields: .amount(recorded)
        ) else { return }
        text = opening.amountText
        isAmountFocused = true
    }

    private func discardRestored() {
        guard let initial = drafts.discardRestored() else { return }
        message = nil
        text = initial.amountText
    }

    private func cancel() {
        drafts.finish()
        dismiss()
    }

    private func save() {
        do {
            let earnings = try MoneyInput(locale: locale).amount(from: text)
            try ShiftService(context: modelContext).setGrossEarnings(earnings, on: shift)
            drafts.finish()
            dismiss()
        } catch {
            // The sheet stays open with the text the driver typed: an amount
            // that could not be saved is not a reason to make them type it
            // again. Focus goes back to the field so the correction is one tap
            // closer.
            message = (error as? any LocalizedError)?.errorDescription
                ?? "That amount could not be saved."
            isAmountFocused = true
        }
    }

    private func remove() {
        do {
            try ShiftService(context: modelContext).clearGrossEarnings(on: shift)
            drafts.finish()
            dismiss()
        } catch {
            message = (error as? any LocalizedError)?.errorDescription
                ?? "The amount could not be removed."
        }
    }
}

#if DEBUG
#Preview("Add earnings") {
    PreviewSupport.earningsEditor(withRecordedEarnings: false)
}

#Preview("Edit earnings") {
    PreviewSupport.earningsEditor(withRecordedEarnings: true)
}
#endif
