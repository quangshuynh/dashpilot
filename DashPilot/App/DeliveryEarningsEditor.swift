import SwiftData
import SwiftUI

/// Records or changes what one finished delivery paid.
///
/// Presented only from a finished delivery in a completed shift's history.
/// Typing an amount is the kind of task that must happen while stopped, so
/// nothing on the running-shift screen offers earnings entry for a delivery in
/// progress — and ``Delivery/setGrossEarnings(_:)`` refuses it as well, because
/// a screen that is merely never presented is not a rule.
///
/// Deliberately a second small editor rather than a generalisation of
/// ``ShiftEarningsEditor``. The two share the parser, the money type and the
/// service rules — everything where a difference would be a bug — and differ in
/// what they say, which delivery or shift they name, and what removing an amount
/// means. Folding them into one configurable editor would trade a page of
/// shared sentences for a page of parameters, and make the shift's flow harder
/// to read in order to describe both.
///
/// The store is written once, when the driver taps Save or Remove. Cancel
/// leaves the recorded amount exactly as it was.
///
/// What the driver types is also kept as an ``EditorDraft`` outside the store,
/// shared with ``DeliveryEarningsConfirmation`` because both record the same
/// fact. An amount lost to the app being closed is offered back the next time
/// this form opens for the same delivery, unless it is more than seven days old
/// or the delivery's recorded amount has changed since. It counts toward
/// nothing until it is saved, and a swipe down cannot dismiss the sheet while
/// it holds an unsaved change.
///
/// ## Where the expected amount fits
///
/// A delivery may also carry what the driver expected it to pay, entered while
/// it was still in progress. This editor is the one place both amounts are on
/// screen together, and it keeps them apart in three ways: the expectation is
/// **stated** in its own section and cannot be typed into, the field below is
/// labelled and explained as the recorded gross, and the expectation is never
/// written by saving this sheet. Seeding the field from it is a convenience and
/// is said out loud in the footer; what gets recorded is whatever the field
/// holds when Save is pressed.
///
/// Removing the expectation lives here too, because this is where a terminal
/// delivery's money is edited and ``DeliveryExpectedEarningsEditor`` is
/// deliberately unreachable once the delivery has finished.
struct DeliveryEarningsEditor: View {
    let numbered: NumberedDelivery

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @Environment(\.scenePhase) private var scenePhase

    /// The typed amount. Seeded once from the stored amount, the expectation or
    /// a kept draft, and never read by anything but ``save()`` and the draft.
    @State private var text = ""
    @State private var message: String?
    @State private var drafts = EditorDraftKeeper()
    @State private var isConfirmingRemoveExpected = false
    @FocusState private var isAmountFocused: Bool

    private var delivery: Delivery { numbered.delivery }

    private var hasRecordedEarnings: Bool { delivery.grossEarnings != nil }

    var body: some View {
        NavigationStack {
            Form {
                if let restored = drafts.restored {
                    RestoredDraftNotice(
                        draft: restored,
                        discardHint: "Puts back what is saved for \(numbered.title).",
                        discard: discardRestored
                    )
                }

                // Above the field, stated and not editable, exactly as
                // ``DeliveryEarningsConfirmation`` states it: the driver has to
                // be able to see which figure is the reference and which one
                // they are recording, and a value that cannot be typed into
                // says so without a caption.
                if let expected = delivery.expectedEarnings {
                    Section {
                        LabeledContent("Expected pay") {
                            Text(expected.formatted(locale: locale))
                                .monospacedDigit()
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(spokenExpectedLabel(expected))
                        .accessibilityIdentifier("deliveryEarningsExpectedAmount")

                        // Asks first: the expectation was typed while the
                        // delivery was in progress, and once it has finished
                        // nothing can enter it again.
                        Button("Remove Expected Pay", role: .destructive) { isConfirmingRemoveExpected = true }
                            .dashFont(.body)
                            .accessibilityIdentifier("removeDeliveryExpectedEarningsButton")
                            .accessibilityLabel(numbered.spokenRemoveExpectedEarningsLabel)
                    } header: {
                        Text("What You Expected")
                    } footer: {
                        Text(
                            """
                            What you expected \(numbered.title) to pay while it was in progress. It is \
                            not earnings and no total includes it. Removing it leaves the amount below \
                            untouched.
                            """
                        )
                    }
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
                        .accessibilityIdentifier("deliveryEarningsAmountField")
                        .accessibilityLabel("Gross earnings for \(numbered.title)")
                        .onChange(of: text) { _, _ in
                            // The message describes the text that produced it,
                            // so it goes as soon as the text does.
                            message = nil
                        }

                    if let message {
                        DashValidationMessage(message: message, identifier: "deliveryEarningsValidationMessage")
                    }
                } header: {
                    Text("Gross Earnings")
                } footer: {
                    Text(grossEarningsExplanation)
                }

                // Stated, not editable, and only where there are any: the one
                // thing a driver might otherwise do on this screen is add a tip
                // they have already recorded into the amount above, and the way
                // to prevent that is to show them it is already recorded.
                if let tipsTotal = delivery.effectiveEarnings.additionalTipsTotal {
                    Section {
                        LabeledContent("Additional tips") {
                            Text(tipsTotal.formatted(locale: locale))
                                .monospacedDigit()
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(
                            numbered.spokenAdditionalTips(
                                tipsTotal.formatted(locale: locale),
                                tipCount: delivery.effectiveEarnings.additionalTipCount
                            )
                        )
                        .accessibilityIdentifier("deliveryEarningsAdditionalTips")
                    } header: {
                        Text("Already Recorded Separately")
                    } footer: {
                        Text(
                            """
                            Tips you recorded as reaching you outside the platform's amount. Do not \
                            add them into the field above as well. Edit them from Edit Tips on the \
                            delivery.
                            """
                        )
                    }
                }

                if hasRecordedEarnings {
                    Section {
                        Button("Remove Earnings", role: .destructive, action: remove)
                            .dashFont(.body)
                            .frame(maxWidth: .infinity)
                            .accessibilityIdentifier("removeDeliveryEarningsButton")
                            .accessibilityLabel(numbered.spokenRemoveEarningsLabel)
                    } footer: {
                        Text(
                            """
                            Removes the amount entirely. A delivery with no amount recorded is not the \
                            same as one that paid \(Money.zero.formatted(locale: locale)).
                            """
                        )
                    }
                }
            }
            .dashCanvas()
            .navigationTitle(numbered.earningsActionTitle(hasEarnings: hasRecordedEarnings))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel, action: cancel)
                        .accessibilityIdentifier("cancelDeliveryEarningsButton")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .accessibilityIdentifier("saveDeliveryEarningsButton")
                }
            }
        }
        // A swipe would lose the typed amount with no way back. Cancel stays
        // one tap.
        .interactiveDismissDisabled(drafts.hasChanges(.amount(text)))
        // The question a running delivery's Remove Expected Pay asks, in an
        // alert for the same reason: a dialog can become a popover, where iOS
        // drops its explicit way back. That way back is named for what it
        // keeps, because beside a delivery `Cancel` could read as cancelling it.
        .alert(numbered.removeExpectedEarningsQuestion, isPresented: $isConfirmingRemoveExpected) {
            Button("Remove Expected Pay", role: .destructive, action: removeExpected)
                .accessibilityIdentifier("confirmRemoveDeliveryExpectedEarningsButton")
            Button("Keep Expected Pay", role: .cancel) {}
                .accessibilityIdentifier("keepDeliveryExpectedEarningsButton")
        } message: {
            Text(removeExpectedStatement)
        }
        .onAppear(perform: seed)
        .onChange(of: text) { _, text in drafts.keep(.amount(text)) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { drafts.keep(.amount(text)) }
        }
    }

    private var placeholder: String { MoneyInput(locale: locale).placeholder }

    /// Fills the field once per presentation.
    ///
    /// A recorded amount wins: it is what this editor is for. Failing that, the
    /// field is **seeded** from the expectation, which saves a driver retyping a
    /// figure the app is already holding. A kept draft wins over both, because
    /// it is what the driver typed last; an empty one stays empty and is never
    /// shown as zero.
    ///
    /// Seeding is not recording. Nothing is written until Save is pressed, the
    /// expected figure is stated above the field so the number in it is not
    /// mistaken for something already stored, and what gets recorded is
    /// whatever the field says at that moment rather than the expectation it
    /// started from.
    private func seed() {
        let input = MoneyInput(locale: locale)
        let seeded = (delivery.grossEarnings ?? delivery.expectedEarnings).map { input.text(for: $0) } ?? ""
        guard let opening = drafts.open(
            .deliveryPay(delivery.id),
            baseline: EditorDraftBaseline(earningsOf: delivery),
            initialFields: .amount(seeded)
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

    /// What the confirmation says is about to go, and what is not.
    private var removeExpectedStatement: String {
        guard let expected = delivery.expectedEarnings else {
            return "The amount you expected is removed. Gross earnings are not changed."
        }
        return "The \(expected.formatted(locale: locale)) you expected \(numbered.title) to pay is removed. "
            + "Gross earnings are not changed."
    }

    /// What the amount being typed is, said in the terms of what the delivery
    /// already carries.
    ///
    /// The seeded case gets its own sentence because a field that is already
    /// full is the one arrangement a driver could mistake for something the app
    /// has recorded. Saying that nothing is recorded until Save is pressed is
    /// the whole distinction this screen exists to keep.
    private var grossEarningsExplanation: String {
        let shared = """
            Anything the platform already included, a tip included, is part of this amount; record a \
            tip separately only if it reached you outside it. It is separate from the shift's amount: \
            DashPilot never splits, adds up or reconciles the two.
            """

        if !hasRecordedEarnings, delivery.expectedEarnings != nil {
            return """
                What the platform paid for this delivery. It starts from what you expected, so change \
                it if it differs. Nothing is recorded until you save. \(shared)
                """
        }
        return "What the platform paid for this delivery, as you choose to record it. \(shared)"
    }

    /// The expected figure spoken with what it is not, in the phrasing that
    /// matches whether a recorded amount exists beside it.
    private func spokenExpectedLabel(_ expected: Money) -> String {
        let amount = expected.formatted(locale: locale)
        return hasRecordedEarnings
            ? numbered.spokenExpectedEarningsBesideRecorded(amount)
            : numbered.spokenExpectedEarnings(amount)
    }

    private func removeExpected() {
        do {
            try DeliveryService(context: modelContext).clearExpectedEarnings(on: delivery)
        } catch {
            message = (error as? any LocalizedError)?.errorDescription
                ?? "The expected amount could not be removed."
        }
    }

    private func save() {
        do {
            let earnings = try MoneyInput(locale: locale).amount(from: text)
            try DeliveryService(context: modelContext).setGrossEarnings(earnings, on: delivery)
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
            try DeliveryService(context: modelContext).clearGrossEarnings(on: delivery)
            drafts.finish()
            dismiss()
        } catch {
            message = (error as? any LocalizedError)?.errorDescription
                ?? "The amount could not be removed."
        }
    }
}

#if DEBUG
#Preview("Add delivery earnings") {
    PreviewSupport.deliveryEarningsEditor(withRecordedEarnings: false)
}

#Preview("Edit delivery earnings") {
    PreviewSupport.deliveryEarningsEditor(withRecordedEarnings: true)
}
#endif
