import Foundation

/// The values a form opened with, recorded once per presentation.
///
/// ## The seed-once guard
///
/// A sheet's `onAppear` is not "the sheet opened". It runs again when the sheet
/// reappears: after a picker or a confirmation closes over it, and after the
/// app returns from the background. A form that fills its fields there on every
/// appearance overwrites what the driver typed with the record's values, and
/// the driver finds the correction they were halfway through quietly undone.
/// ``seed(_:)`` accepts the first set of values and refuses every later one.
///
/// ## What counts as unsaved
///
/// The first values are also what the fields are compared against to decide
/// whether a swipe may dismiss the sheet. Changing a field and changing it
/// back is not a change.
nonisolated struct FormSeed<Value: Equatable>: Equatable {
    /// The values the form opened with, once it has.
    private(set) var initial: Value?

    init() {}

    /// Records `value` as the form's starting point, the first time only.
    ///
    /// - Returns: `true` when this was the first call and the form should show
    ///   `value`; `false` when the form has already been filled and must keep
    ///   what it holds.
    mutating func seed(_ value: Value) -> Bool {
        guard initial == nil else { return false }
        initial = value
        return true
    }

    /// Whether `current` differs from what the form opened with. A form that
    /// has not opened yet has nothing to lose.
    func hasChanges(_ current: Value) -> Bool {
        guard let initial else { return false }
        return current != initial
    }
}
