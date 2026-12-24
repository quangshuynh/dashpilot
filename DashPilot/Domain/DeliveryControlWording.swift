import Foundation

// What the running shift's delivery controls say beyond the step itself: where
// a card sits among the deliveries in progress, the names Voice Control answers
// to, why a control is unavailable, and what VoiceOver is told once a change
// has been recorded.
//
// Kept beside ``DeliveryAction`` and ``NumberedDelivery`` rather than in the
// views, for their reason: it is asserted by tests, and it is what a driver
// who does not look at the screen relies on.

nonisolated extension NumberedDelivery {
    /// Where one card sits among the deliveries in progress, as VoiceOver says
    /// it: `2 of 3 in progress`. `nil` when it is the only one, where a position
    /// would be noise.
    ///
    /// The **position** rather than the delivery's number, which already leads
    /// every label: numbers run over the whole shift, so `Delivery 3` may well
    /// be the first of two cards, and a listener moving between cards by swipe
    /// needs to know how many there are and how far through them they are.
    static func spokenStackPosition(_ position: Int, of count: Int) -> String? {
        guard count > 1, (1...count).contains(position) else { return nil }
        return "\(position) of \(count) in progress"
    }

    /// The card's spoken identity with its place among the deliveries in
    /// progress: `Delivery 3, 2 of 2 in progress, heading to the customer`.
    ///
    /// The name still leads, so a listener and a test that look for a card by
    /// its name find it exactly as before; a delivery on its own reads
    /// ``spokenStatus`` unchanged.
    func spokenStatus(position: Int, of count: Int) -> String {
        guard let place = Self.spokenStackPosition(position, of: count) else { return spokenStatus }
        return "\(title), \(place), \(delivery.state.statusDescription.lowercased())"
    }

    /// The names Voice Control answers to for this delivery's step control.
    ///
    /// The printed title first, because it is what the driver reads off the
    /// button and the name Voice Control shows over it; then the title with
    /// the delivery's name, for a screen holding two cards at the same step;
    /// then the spoken form, which is the control's VoiceOver name. The
    /// VoiceOver name itself stays ``spokenLabel(for:)``.
    func stepInputLabels(for action: DeliveryAction) -> [String] {
        [action.title, "\(title) \(action.title)", action.spokenLabel]
    }

    /// What the card's cancel control prints.
    var cancelTitle: String { "Cancel \(title)" }

    /// The names Voice Control answers to for that control: what it prints.
    /// Its VoiceOver name, ``spokenCancelLabel``, puts the delivery first and
    /// does not contain the printed words in order.
    var cancelInputLabels: [String] { [cancelTitle] }

    // MARK: Removals asked about first

    /// The question Remove Pickup Place asks, naming what goes and from which
    /// delivery, because the sheet it is asked from may be one of several a
    /// driver opened in a row.
    var removePickupPlaceQuestion: String { "Remove Pickup Place from \(title)?" }

    /// What removing it changes, and what it leaves alone.
    var removePickupPlaceConsequence: String {
        "\(title) and its recorded times are kept, and the place stays available for your other deliveries."
    }

    /// The question Remove Expected Pay asks.
    var removeExpectedEarningsQuestion: String { "Remove Expected Pay from \(title)?" }

    /// What removing it changes, and what it leaves alone.
    var removeExpectedEarningsConsequence: String {
        "The expected amount is removed entirely. \(title) and its recorded times are kept."
    }
}

/// The entry bar's two controls, beside the step wording they sit under.
nonisolated enum DeliveryEntryControl: CaseIterable, Sendable {
    /// One delivery: `Start Delivery`, or `Add Delivery` once one is in
    /// progress.
    case single
    /// An offer of several deliveries, through a sheet.
    case several

    /// The printed title.
    func title(hasDeliveryInProgress: Bool) -> String {
        switch self {
        case .single: hasDeliveryInProgress ? "Add Delivery" : DeliveryAction.start.title
        case .several: "Several"
        }
    }

    /// The VoiceOver name.
    func spokenLabel(hasDeliveryInProgress: Bool) -> String {
        switch self {
        case .single: hasDeliveryInProgress ? "Add another delivery" : DeliveryAction.start.spokenLabel
        case .several: "Start an offer containing several deliveries"
        }
    }

    /// What pressing it does.
    var hint: String {
        switch self {
        case .single: "Records an offer of one delivery, accepted now."
        case .several: "Opens a sheet to record an offer of more than one delivery."
        }
    }

    /// The names Voice Control answers to, the printed title first.
    func inputLabels(hasDeliveryInProgress: Bool) -> [String] {
        let printed = title(hasDeliveryInProgress: hasDeliveryInProgress)
        let spoken = spokenLabel(hasDeliveryInProgress: hasDeliveryInProgress)
        return printed.lowercased() == spoken.lowercased() ? [printed] : [printed, spoken]
    }
}

/// The three corrections reached from under the delivery cards.
///
/// Each one's VoiceOver name is its printed title, and what it is for is its
/// hint: a name that is a sentence long is a name nobody can say to Voice
/// Control.
nonisolated enum DeliveryReviewControl: CaseIterable, Sendable {
    case editStack
    case correctGrouping
    case reopen

    var title: String {
        switch self {
        case .editStack: "Edit Stack"
        case .correctGrouping: "Correct Grouping"
        case .reopen: "Reopen a Delivered Delivery"
        }
    }

    var spokenLabel: String {
        switch self {
        case .editStack: "Edit stack"
        case .correctGrouping: "Correct grouping"
        case .reopen: "Reopen a delivered delivery"
        }
    }

    var hint: String {
        switch self {
        case .editStack:
            "Mark which deliveries in progress share a pickup or a drop-off. No step is recorded."
        case .correctGrouping:
            "Correct which deliveries you recorded as accepted together. No step is recorded."
        case .reopen:
            "For a delivery you marked delivered by mistake. Asks before anything changes."
        }
    }

    var inputLabels: [String] { [title] }
}

/// Why a control is unavailable, said to VoiceOver as its hint.
///
/// A dimmed control tells a sighted driver nothing either; the reason sits in
/// the hint so a listener who lands on it learns what would make it work.
nonisolated enum UnavailableControlHint {
    /// Marking a shared stop needs two deliveries to share it.
    static let sharedStopNeedsTwo = "Choose two or more deliveries first"

    /// Taking a shared stop back needs a chosen delivery that has one.
    static func sharedStopNeedsMarked(_ kind: SharedStopKind) -> String {
        "Choose a delivery marked \(kind.title.lowercased()) first"
    }

    /// Merging a pickup place needs a second place to merge into.
    static let mergeNeedsSecondPlace = "Needs a second pickup place. This is the only one recorded so far."

    /// Saving a correction the domain would refuse, with the domain's reason.
    static func saveRefused(_ reason: String) -> String {
        "Unavailable until the times can be recorded. \(reason)"
    }
}

/// What VoiceOver is told once a change the driver asked for has been
/// recorded.
///
/// ## Why announce at all
///
/// Every one of these changes moves the screen away from where a listener's
/// focus is: a card disappears, a control is replaced by another, or the line
/// saying what happened is drawn at the bottom of the screen. Without a
/// sentence the driver has pressed a control and heard nothing about whether
/// it worked.
///
/// ## What it never says
///
/// No amount, no pickup place, no address and no time. An announcement is
/// spoken aloud, possibly through a car's speakers, and it is about the event,
/// which a delivery's number and the event's name say in full.
nonisolated enum LifecycleAnnouncement: Equatable, Sendable {
    case shiftStarted
    case shiftPaused
    case shiftResumed
    case shiftEnded
    case vehicleParked
    case drivingResumed
    /// One delivery started, or an offer of several, by the numbers the shift
    /// gives them.
    case deliveriesStarted(numbers: [Int])
    /// One delivery's step recorded from its card or from a reminder.
    case stepRecorded(number: Int, action: DeliveryAction)
    /// A statement the Undo line at the bottom of the screen makes, with its
    /// Undo still on offer.
    case undoOffered(statement: String)
    case deliveryCancelled(number: Int)
    /// Deliveries marked as sharing a stop, or no longer sharing one.
    case sharedStopsEdited(SharedStopEdit, SharedStopKind, numbers: [Int])

    /// The sentence VoiceOver speaks.
    var text: String {
        switch self {
        case .shiftStarted: "Shift started. Working time is counting."
        case .shiftPaused: "Shift paused. Working time stopped."
        case .shiftResumed: "Shift resumed. Working time is counting again."
        case .shiftEnded: "Shift ended."
        case .vehicleParked: "Vehicle parked. Route recording stopped. Your shift is still running."
        case .drivingResumed: "Driving. Route recording started again."
        case let .deliveriesStarted(numbers):
            "\(PickupWorkflowNotice.names(numbers)) started."
        case let .stepRecorded(number, action):
            action == .start
                ? "\(NumberedDelivery.title(number: number)) started."
                : "\(NumberedDelivery.title(number: number)) marked \(action.title.lowercased())."
        case let .undoOffered(statement):
            "\(statement). Undo is at the bottom of the screen."
        case let .deliveryCancelled(number):
            "\(NumberedDelivery.title(number: number)) cancelled."
        case let .sharedStopsEdited(edit, kind, numbers):
            Self.sharedStopsStatement(edit, kind, numbers: numbers)
        }
    }

    /// `Delivery 2 and Delivery 3 marked same pickup.`, which the stack editor
    /// also prints under its actions, so what is shown and what is heard are
    /// one sentence.
    static func sharedStopsStatement(_ edit: SharedStopEdit, _ kind: SharedStopKind, numbers: [Int]) -> String {
        let names = SharedStopDescription.list(numbers.map(NumberedDelivery.title(number:)))
        return switch edit {
        case .join: "\(names) marked \(kind.title.lowercased())."
        case .separate: "\(names) no longer marked \(kind.title.lowercased())."
        }
    }
}
