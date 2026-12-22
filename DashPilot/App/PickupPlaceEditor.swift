import SwiftData
import SwiftUI

/// Names, changes or removes the place one delivery was picked up from.
///
/// ## One field, and a shorter path than the field
///
/// The only thing asked for is a name. No address, no city, no phone number, no
/// store number, no category and no note: a pickup place exists so the driver
/// can recognise a recurring pickup later, and every extra field is more typing
/// at a kerb for something the app has no use for.
///
/// Above the field sit the places recently used, because the second time a
/// driver picks up from somewhere the honest interaction is **one tap, no
/// keyboard**. Tapping one records it and closes the sheet; the field is for a
/// place that is not there yet. Both are a single deliberate action, and both
/// are undoable — the place can be changed or removed afterwards.
///
/// ## Nothing here is required
///
/// This sheet is never in the way of the lifecycle. It is reached from a
/// secondary control on a delivery card or from a completed shift's history, and
/// a delivery with no pickup place is a complete, ordinary delivery.
///
/// ## Editing is a draft
///
/// The typed text is view state; the store is written once, when the driver taps
/// Save, Remove, or a recent place. Cancelling — or dismissing the sheet —
/// leaves what was recorded exactly as it was.
struct PickupPlaceEditor: View {
    let numbered: NumberedDelivery

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    /// The draft. Seeded from the recorded place, and never read by anything but
    /// ``save()``.
    @State private var text = ""
    @State private var message: String?

    /// Read once when the sheet appears rather than in `body`, and held as
    /// values the list can render without re-querying on every keystroke.
    @State private var recentPlaces: [PickupPlace] = []

    /// Whether the draft has been seeded from the record. Seeded once, so an
    /// appearance after the first cannot put the recorded name back over what
    /// the driver has typed.
    @State private var hasSeeded = false

    /// Whether Remove is waiting for the driver to confirm it.
    @State private var isConfirmingRemoval = false

    @FocusState private var isNameFocused: Bool

    private var delivery: Delivery { numbered.delivery }

    private var recordedPlace: PickupPlace? { delivery.pickupPlace }

    var body: some View {
        NavigationStack {
            Form {
                if !offeredRecentPlaces.isEmpty {
                    recentSection
                }
                nameSection
                if recordedPlace != nil {
                    removeSection
                }
            }
            .navigationTitle(recordedPlace == nil ? "Add Pickup Place" : "Change Pickup Place")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                        .accessibilityIdentifier("cancelPickupPlaceButton")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .accessibilityIdentifier("savePickupPlaceButton")
                }
            }
        }
        .onAppear {
            guard !hasSeeded else { return }
            hasSeeded = true
            text = recordedPlace?.displayName ?? ""
            recentPlaces = (try? PickupPlaceService(context: modelContext).recentPlaces()) ?? []
        }
        // Asked before anything is removed, naming the delivery it is removed
        // from. An alert rather than a dialog, as the app's other removals
        // are: a dialog is a popover in some layouts, where iOS drops its
        // explicit way back.
        .alert(numbered.removePickupPlaceQuestion, isPresented: $isConfirmingRemoval) {
            Button("Remove Pickup Place", role: .destructive, action: remove)
                .accessibilityIdentifier("confirmRemovePickupPlaceButton")
            Button("Keep Pickup Place", role: .cancel) {}
                .accessibilityIdentifier("keepPickupPlaceButton")
        } message: {
            Text(numbered.removePickupPlaceConsequence)
        }
    }

    // MARK: Recent places

    /// The places worth offering: recently used, minus the one already recorded
    /// on this delivery, which would be a button that does nothing.
    private var offeredRecentPlaces: [PickupPlace] {
        recentPlaces.filter { $0.id != recordedPlace?.id }
    }

    private var recentSection: some View {
        Section {
            ForEach(offeredRecentPlaces) { place in
                Button {
                    use(place)
                } label: {
                    Label(place.displayName, systemImage: "clock.arrow.circlepath")
                        .dashFont(.body)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                // The name alone would be read as a heading rather than as a
                // control that does something when tapped.
                .accessibilityLabel("Use \(place.displayName) as the pickup place for \(numbered.title)")
                // Voice Control answers to the printed name.
                .accessibilityInputLabels([Text(place.displayName)])
                .accessibilityIdentifier("recentPickupPlaceButton")
            }
        } header: {
            Text("Recent")
        } footer: {
            Text("Places you have picked up from recently, most recent first. Tapping one records it.")
        }
    }

    // MARK: Name

    private var nameSection: some View {
        Section {
            TextField("Pickup place name", text: $text)
                .dashFont(.body)
                .focused($isNameFocused)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit(save)
                .accessibilityIdentifier("pickupPlaceNameField")
                .accessibilityLabel("Pickup place for \(numbered.title)")
                .onChange(of: text) { _, _ in
                    // The message describes the text that produced it, so it
                    // goes as soon as the text does.
                    message = nil
                }

            if let message {
                DashValidationMessage(message: message, identifier: "pickupPlaceValidationMessage")
            }
        } header: {
            Text("Pickup Place")
        } footer: {
            Text(
                """
                The name you know this pickup by, kept on this device. DashPilot looks nothing up: no \
                address, no map, no platform. A name matching one you used before, ignoring \
                capitalisation and spacing, records the same place.
                """
            )
        }
    }

    // MARK: Removal

    private var removeSection: some View {
        Section {
            Button(role: .destructive) {
                isConfirmingRemoval = true
            } label: {
                Text("Remove Pickup Place")
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .dashFont(.body)
            .accessibilityLabel("Remove pickup place from \(numbered.title)")
            .accessibilityHint("Asks you to confirm first.")
            .accessibilityInputLabels([Text("Remove Pickup Place")])
            .accessibilityIdentifier("removePickupPlaceButton")
        } footer: {
            Text(
                """
                Removes the place from this delivery only. The delivery and its recorded times are \
                kept, and the place stays available for your other deliveries.
                """
            )
        }
    }

    // MARK: Actions

    private func save() {
        perform { service in
            try service.assignPlace(named: text, to: delivery)
        }
    }

    private func use(_ place: PickupPlace) {
        perform { service in
            try service.assign(place, to: delivery)
        }
    }

    private func remove() {
        perform { service in
            try service.removePlace(from: delivery)
        }
    }

    /// Runs one store operation, closing the sheet on success and keeping it
    /// open with what the driver typed on failure.
    private func perform(_ operation: (PickupPlaceService) throws -> Void) {
        do {
            try operation(PickupPlaceService(context: modelContext))
            dismiss()
        } catch {
            // A name that could not be saved is not a reason to make the driver
            // type it again. Focus goes back to the field so the correction is
            // one tap closer.
            message = (error as? any LocalizedError)?.errorDescription
                ?? "That pickup place could not be saved."
            isNameFocused = true
        }
    }
}

#if DEBUG
#Preview("Add a pickup place") {
    PreviewSupport.pickupPlaceEditor(withRecordedPlace: false)
}

#Preview("Change a pickup place") {
    PreviewSupport.pickupPlaceEditor(withRecordedPlace: true)
}
#endif
