import Observation
import SwiftUI

/// Connects one presentation of a money form to its draft in
/// ``EditorDraftStore``.
///
/// Held in `@State` by the form, so it lives exactly as long as one
/// presentation does. The form keeps its fields as its own view state and
/// reports them here; this decides, through ``EditorDraftSession``, whether
/// each change keeps a draft, forgets one or does nothing.
///
/// Nothing here writes a record. A draft becomes a record only through the
/// form's own Save, which calls ``finish()`` once the service has accepted it.
@MainActor
@Observable
final class EditorDraftKeeper {
    private(set) var session: EditorDraftSession?

    @ObservationIgnored private let store: EditorDraftStore

    /// - Parameter store: Where drafts are kept; the process's own store when
    ///   `nil`, which is every form's case. Tests pass one of their own.
    init(store: EditorDraftStore? = nil) {
        self.store = store ?? .shared
    }

    /// The draft this presentation offered back, while it is still offered.
    var restored: EditorDraft? { session?.restored }

    /// Whether `fields` hold anything the driver would lose by closing the form.
    func hasChanges(_ fields: EditorDraftFields) -> Bool {
        session?.hasChanges(fields) ?? false
    }

    /// Opens the form's draft, once per presentation.
    ///
    /// The seed-once guard: a form's `onAppear` runs again whenever the sheet
    /// reappears (after a picker, after the app returns to the foreground), and
    /// seeding again would overwrite what the driver had typed with the
    /// record's values.
    ///
    /// - Returns: The fields to show, which are a restored draft's when one may
    ///   be offered back and `initialFields` otherwise; `nil` if this
    ///   presentation has already opened.
    func open(
        _ form: EditorDraftForm,
        baseline: EditorDraftBaseline?,
        initialFields: EditorDraftFields,
        asOf now: Date = .now
    ) -> EditorDraftFields? {
        guard session == nil else { return nil }
        let record = EditorDraftSession.record(for: form, baseline: baseline)
        var restored = store.restorableDraft(for: form, record: record, asOf: now)
        if let draft = restored, draft.fields == initialFields {
            // Nothing in it differs from what the form would show anyway.
            store.discard(form)
            restored = nil
        }
        let opened = EditorDraftSession(form: form, baseline: baseline, initialFields: initialFields, restored: restored)
        session = opened
        return opened.openingFields
    }

    /// Keeps, forgets or leaves the draft for the fields the form now shows.
    ///
    /// Called on every change, and again as the app moves to the background,
    /// because a process ended while it is in the background is given no later
    /// moment to save in.
    func keep(_ fields: EditorDraftFields, at now: Date = .now) {
        guard var session else { return }
        let change = session.change(to: fields, at: now)
        self.session = session
        switch change {
        case .none:
            break
        case let .save(draft):
            store.save(draft)
        case .discard:
            store.discard(session.form)
        }
    }

    /// The form was saved, cancelled or deleted from: forget its draft, and keep
    /// nothing it does afterwards, including during its dismissal.
    func finish() {
        guard var session else { return }
        session.finish()
        self.session = session
        store.discard(session.form)
    }

    /// The driver chose Discard Changes.
    ///
    /// - Returns: The fields to show instead: the record's values, or a blank
    ///   form for a new expense.
    func discardRestored() -> EditorDraftFields? {
        guard var session else { return nil }
        session.discardRestored()
        self.session = session
        store.discard(session.form)
        return session.initialFields
    }
}

/// Says that a form is showing changes kept from an earlier visit, and offers
/// to put them away.
///
/// Inline rather than an alert: the restored amount is already in the field
/// below it, and the driver's next step is usually to finish it and save, not
/// to answer a question first.
///
/// Two rows rather than one, so the sentence is read on its own and the button
/// is a whole row of its own, at least 44 points tall at every text size.
struct RestoredDraftNotice: View {
    let draft: EditorDraft

    /// What VoiceOver adds after the button's name: what discarding leaves in
    /// the form.
    let discardHint: String

    let discard: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar

    var body: some View {
        Section {
            HStack(alignment: .firstTextBaseline, spacing: DashSpacing.md) {
                Image(systemName: "clock.arrow.circlepath")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(draft.restoredStatement(asOf: .now, calendar: calendar, locale: locale))
                    .dashFont(.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("restoredDraftNotice")
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(role: .destructive, action: discard) {
                Text("Discard Changes")
                    .dashFont(.body)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityHint(discardHint)
            .accessibilityIdentifier("discardRestoredDraftButton")
        }
    }
}
