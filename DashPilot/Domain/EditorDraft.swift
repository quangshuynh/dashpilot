import Foundation

/// What a driver had typed into one money form when it was interrupted, kept so
/// the form can offer it back.
///
/// ## Why it exists
///
/// Every editor in DashPilot is a draft held in view state until Save. That is
/// the right rule for what reaches the store, and on its own it means that iOS
/// ending the app in the background, a crash or a swipe away in the app switcher
/// throws away an amount the driver had already typed. A draft is the copy of
/// those fields that survives the process, for four forms only: a new expense,
/// a correction to an existing one, a completed shift's earnings and one
/// delivery's pay.
///
/// ## A draft is never a record
///
/// Nothing here is a fact about the driver's work. No figure, total, rate,
/// coverage statement, History row, Money summary, export, Live Activity or App
/// Intent reads a draft, and none of them can: drafts live outside the SwiftData
/// store, in ``EditorDraftStore``, and the only reader is the form a draft
/// belongs to. A draft becomes a record in exactly one way, the way every
/// record is made: the driver presses Save and the form's ordinary write path
/// accepts what the fields hold.
///
/// ## When one is offered back, and when it is thrown away
///
/// The fields are kept **as typed**, as text. An amount field left empty comes
/// back empty, never as `0`, and a date comes back as the date the form showed:
/// today is never substituted for it, so a restored entry cannot drift into a
/// different day or reporting period. ``verdict(for:asOf:)`` discards a draft,
/// and never applies it, when it is older than ``maximumAge``, when the record
/// it was typed against no longer exists, or when that record's stored values
/// no longer match ``baseline``, because applying it then would overwrite a
/// value the driver did not see while typing.
nonisolated struct EditorDraft: Equatable, Sendable, Codable {
    /// How long a draft is kept after it last changed: seven days.
    ///
    /// Long enough to cover a weekend away from the app, short enough that an
    /// amount typed for a week nobody remembers does not reappear in a form.
    static let maximumAge: TimeInterval = 7 * 24 * 60 * 60

    /// The form, and the record it edits.
    let form: EditorDraftForm

    /// What the form's fields held, exactly as the driver left them.
    var fields: EditorDraftFields

    /// What the record held when the form opened, which is what the draft was
    /// typed against. `nil` for a new expense, which has no record yet.
    let baseline: EditorDraftBaseline?

    /// When the driver first changed this form.
    let startedAt: Date

    /// When the fields last changed. Age is measured from here.
    var updatedAt: Date

    /// What the record a draft belongs to looks like now.
    nonisolated enum RecordState: Equatable, Sendable {
        /// There is no record to compare against: the form records a new one.
        case new
        /// The record the draft was typed against no longer exists.
        case missing
        /// The record exists and currently holds these values.
        case present(EditorDraftBaseline)
    }

    /// Whether a stored draft may be offered back.
    nonisolated enum Verdict: Equatable, Sendable {
        case restore
        case discard(DiscardReason)
    }

    /// Why a stored draft was thrown away rather than offered back.
    nonisolated enum DiscardReason: Equatable, Sendable {
        /// It last changed more than ``EditorDraft/maximumAge`` ago.
        case expired
        /// The record it was typed against has been deleted.
        case recordMissing
        /// The record's stored values have changed since the draft was typed.
        case recordChanged
        /// It does not describe the form it was found under. A store written by
        /// a later build, or damaged, rather than anything this build writes.
        case malformed
    }

    /// Whether this draft is older than ``maximumAge`` at `now`.
    ///
    /// A clock that has moved behind the draft does not age it: a draft whose
    /// last change reads as later than `now` is not expired.
    func isExpired(asOf now: Date) -> Bool {
        now.timeIntervalSince(updatedAt) > Self.maximumAge
    }

    /// Whether this draft may be offered back to its form, given what the
    /// record holds now.
    func verdict(for record: RecordState, asOf now: Date) -> Verdict {
        if isExpired(asOf: now) { return .discard(.expired) }
        guard fields.fits(form) else { return .discard(.malformed) }

        guard form.recordID != nil else {
            // A new expense has no record to have changed under it.
            return baseline == nil ? .restore : .discard(.malformed)
        }
        guard let baseline else { return .discard(.malformed) }
        switch record {
        case .new:
            // A form for an existing record that was asked about as a new one:
            // there is nothing to compare, so nothing is applied.
            return .discard(.malformed)
        case .missing:
            return .discard(.recordMissing)
        case let .present(current):
            return current == baseline ? .restore : .discard(.recordChanged)
        }
    }

    /// The sentence a form shows above restored fields.
    ///
    /// Names when the changes were last made, with the day as well whenever it
    /// was not today, so a driver reading it can tell an entry from this
    /// morning from one left last week.
    func restoredStatement(asOf now: Date, calendar: Calendar, locale: Locale) -> String {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let moment = calendar.isDate(updatedAt, inSameDayAs: now)
            ? updatedAt.formatted(style.hour().minute())
            : updatedAt.formatted(style.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
        return "Restored unsaved changes from \(moment)."
    }
}

/// One presentation of a form that keeps a draft: what it opened with, what it
/// last kept, and whether it has finished.
///
/// The form's fields stay the form's own view state. This decides what each
/// change to them means for the kept copy, so the rules are the same on every
/// form that keeps one and can be checked without a screen.
nonisolated struct EditorDraftSession: Equatable, Sendable {
    /// What a change to the fields asks of the store.
    nonisolated enum Change: Equatable, Sendable {
        /// Nothing: the fields are what was last kept.
        case none
        /// Keep this draft, replacing the form's earlier one.
        case save(EditorDraft)
        /// Forget the form's draft: the fields are back to where they started.
        case discard
    }

    let form: EditorDraftForm

    /// What the record held when the form opened, or `nil` for a new expense.
    let baseline: EditorDraftBaseline?

    /// What the fields held before the driver changed anything: the record's
    /// values, or a blank form.
    let initialFields: EditorDraftFields

    /// The draft this presentation offered back, while it is still offered.
    private(set) var restored: EditorDraft?

    /// Whether the form was saved, cancelled or deleted from, after which
    /// nothing it does keeps a draft.
    private(set) var isFinished = false

    private var keptFields: EditorDraftFields
    private var startedAt: Date?

    init(
        form: EditorDraftForm,
        baseline: EditorDraftBaseline?,
        initialFields: EditorDraftFields,
        restored: EditorDraft?
    ) {
        self.form = form
        self.baseline = baseline
        self.initialFields = initialFields
        self.restored = restored
        keptFields = restored?.fields ?? initialFields
        startedAt = restored?.startedAt
    }

    /// What the record behind `form` looks like, given the values the form
    /// read from it as it opened.
    static func record(for form: EditorDraftForm, baseline: EditorDraftBaseline?) -> EditorDraft.RecordState {
        guard form.recordID != nil else { return .new }
        return baseline.map(EditorDraft.RecordState.present) ?? .missing
    }

    /// The fields to show as the form opens: the restored draft's, or the
    /// starting values.
    var openingFields: EditorDraftFields { restored?.fields ?? initialFields }

    /// Whether `fields` hold anything the driver would lose by closing the form
    /// without saving. What decides whether a swipe may dismiss it.
    func hasChanges(_ fields: EditorDraftFields) -> Bool {
        !isFinished && fields != initialFields
    }

    /// What the fields now holding `fields` asks of the store.
    ///
    /// Only a real change is kept, so opening a form and looking at a restored
    /// draft does not make it newer than it is. A draft's start is the first
    /// change of this run of changes; returning to the starting values ends
    /// the run.
    mutating func change(to fields: EditorDraftFields, at now: Date) -> Change {
        guard !isFinished, fields != keptFields else { return .none }
        keptFields = fields
        guard fields != initialFields else {
            startedAt = nil
            return .discard
        }
        let started = startedAt ?? now
        startedAt = started
        return .save(EditorDraft(form: form, fields: fields, baseline: baseline, startedAt: started, updatedAt: now))
    }

    /// The form was saved, cancelled or deleted from.
    mutating func finish() {
        isFinished = true
        restored = nil
    }

    /// The driver chose Discard Changes: the form goes back to
    /// ``initialFields`` and nothing is offered any more.
    mutating func discardRestored() {
        restored = nil
        keptFields = initialFields
        startedAt = nil
    }
}

/// Which form a draft belongs to, and which record that form edits.
///
/// One draft per key. Opening the same form for the same record finds it,
/// whichever screen opened the form.
nonisolated enum EditorDraftForm: Hashable, Sendable {
    /// Recording an expense that does not exist yet. There is one Add Expense
    /// form, so there is at most one of these.
    case newExpense
    /// Correcting the expense with this identifier.
    case expense(UUID)
    /// What the completed shift with this identifier paid.
    case shiftEarnings(UUID)
    /// What the delivery with this identifier paid.
    ///
    /// The history editor and the confirmation raised when the delivery is
    /// marked delivered record the same fact, so they share this one draft.
    case deliveryPay(UUID)

    /// The record the form edits, or `nil` for a new expense.
    var recordID: UUID? {
        switch self {
        case .newExpense: nil
        case let .expense(id), let .shiftEarnings(id), let .deliveryPay(id): id
        }
    }

    /// Whether the form edits an expense's amount, category, date and note,
    /// rather than an amount alone.
    var editsExpense: Bool {
        switch self {
        case .newExpense, .expense: true
        case .shiftEarnings, .deliveryPay: false
        }
    }

    /// The stable text this key is stored under: a kind, then the record's
    /// identifier or `new`.
    var storageKey: String {
        switch self {
        case .newExpense: "expense/new"
        case let .expense(id): "expense/\(id.uuidString)"
        case let .shiftEarnings(id): "shift-earnings/\(id.uuidString)"
        case let .deliveryPay(id): "delivery-pay/\(id.uuidString)"
        }
    }

    /// The key a stored text names, or `nil` for one this build does not know.
    init?(storageKey: String) {
        let parts = storageKey.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let kind = String(parts[0])
        let record = String(parts[1])
        if kind == "expense", record == "new" {
            self = .newExpense
            return
        }
        guard let id = UUID(uuidString: record) else { return nil }
        switch kind {
        case "expense": self = .expense(id)
        case "shift-earnings": self = .shiftEarnings(id)
        case "delivery-pay": self = .deliveryPay(id)
        default: return nil
        }
    }
}

nonisolated extension EditorDraftForm: Codable {
    init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let form = EditorDraftForm(storageKey: text) else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Not a draft form this build knows.")
            )
        }
        self = form
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(storageKey)
    }
}

/// A form's fields, exactly as the driver left them.
///
/// Text stays text. The amount is never parsed on the way in, so a field left
/// empty is stored empty and comes back empty: an empty field and an amount of
/// zero are different facts, and a draft must not turn one into the other.
nonisolated struct EditorDraftFields: Equatable, Sendable, Codable {
    /// The amount field, character for character.
    var amountText: String

    /// Expense forms only: the chosen category's stored value.
    var category: String?

    /// Expense forms only: the moment the date picker showed.
    var occurredAt: Date?

    /// Expense forms only: the note, as typed.
    var noteText: String?

    /// The fields of a form that holds one amount.
    static func amount(_ text: String) -> EditorDraftFields {
        EditorDraftFields(amountText: text, category: nil, occurredAt: nil, noteText: nil)
    }

    /// The fields of an expense form.
    static func expense(
        amountText: String,
        category: ExpenseCategory,
        occurredAt: Date,
        noteText: String
    ) -> EditorDraftFields {
        EditorDraftFields(
            amountText: amountText,
            category: category.rawValue,
            occurredAt: occurredAt,
            noteText: noteText
        )
    }

    /// The category to show, or `nil` when this is not an expense form's draft.
    /// A stored value this build cannot name reads as ``ExpenseCategory/other``,
    /// the same rule a stored expense follows.
    var expenseCategory: ExpenseCategory? { category.map(ExpenseCategory.stored) }

    /// Whether these fields are the shape `form` keeps.
    func fits(_ form: EditorDraftForm) -> Bool {
        if form.editsExpense {
            return category != nil && occurredAt != nil && noteText != nil
        }
        return category == nil && occurredAt == nil && noteText == nil
    }
}

/// What a record held when its form opened: the values the form would
/// overwrite on Save.
///
/// It is the draft's fingerprint of its record. A draft is applied only while
/// the record still holds exactly these values, so restoring one can never
/// overwrite a change the driver did not see while typing.
nonisolated struct EditorDraftBaseline: Equatable, Sendable {
    /// The recorded amount, or `nil` when none is recorded. Missing and zero
    /// stay distinct here as everywhere.
    var amount: Money?

    /// Expense records only: the stored category.
    var category: String?

    /// Expense records only: when the expense was incurred.
    var occurredAt: Date?

    /// Expense records only: the stored note, `nil` when there is none.
    var note: String?

    /// A record whose one edited value is an amount: a shift's or a delivery's
    /// recorded gross.
    static func amount(_ money: Money?) -> EditorDraftBaseline {
        EditorDraftBaseline(amount: money, category: nil, occurredAt: nil, note: nil)
    }

    /// An expense record's four values.
    static func expense(
        amount: Money,
        category: ExpenseCategory,
        occurredAt: Date,
        note: String?
    ) -> EditorDraftBaseline {
        EditorDraftBaseline(amount: amount, category: category.rawValue, occurredAt: occurredAt, note: note)
    }
}

nonisolated extension EditorDraftBaseline: Codable {
    private enum CodingKeys: String, CodingKey {
        case amount, category, occurredAt, note
    }

    /// The amount is read from its canonical decimal text, so the comparison
    /// that decides whether a draft is applied compares exact `Decimal` values.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let text = try container.decodeIfPresent(String.self, forKey: .amount) {
            guard let money = Money(exact: text) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .amount,
                    in: container,
                    debugDescription: "Expected a canonical decimal amount."
                )
            }
            amount = money
        } else {
            amount = nil
        }
        category = try container.decodeIfPresent(String.self, forKey: .category)
        occurredAt = try container.decodeIfPresent(Date.self, forKey: .occurredAt)
        note = try container.decodeIfPresent(String.self, forKey: .note)
    }

    /// Writes the amount as canonical decimal text, never as a binary number.
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(amount.map { "\($0.amount)" }, forKey: .amount)
        try container.encodeIfPresent(category, forKey: .category)
        try container.encodeIfPresent(occurredAt, forKey: .occurredAt)
        try container.encodeIfPresent(note, forKey: .note)
    }
}
