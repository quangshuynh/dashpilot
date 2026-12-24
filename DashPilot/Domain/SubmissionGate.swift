import Foundation

/// Lets one form's Save write once.
///
/// ## The tap it exists for
///
/// A sheet stays on screen for its dismissal animation after a save succeeds,
/// and its Save button can still take a tap in that moment. For a form that
/// corrects a record, a second write repeats the first. For a form that **adds**
/// one (an expense, a tip, a vehicle) it is a second record the driver never
/// meant to make, and nothing afterwards can tell it apart from a real one.
///
/// ## The rule
///
/// One attempt runs at a time. A successful attempt closes the gate for the
/// life of the form, so every later tap is ignored. A refused attempt reopens
/// it, because the sheet stays open holding what the driver typed and they
/// have to be able to correct it and press Save again.
///
/// It belongs to one presentation of one form. Opening the form again builds a
/// new gate, so recording a second expense on purpose is never refused.
nonisolated struct SubmissionGate: Equatable, Sendable {
    /// An attempt is in progress.
    private(set) var isSubmitting = false

    /// An attempt has succeeded, so the form's write is done.
    private(set) var hasSucceeded = false

    /// Whether Save should be withheld.
    var isClosed: Bool { isSubmitting || hasSucceeded }

    /// Runs `write` if the gate is open, and closes it for good when the write
    /// succeeds.
    ///
    /// - Returns: `true` when `write` ran and succeeded, `false` when the gate
    ///   was closed and nothing ran.
    /// - Throws: Whatever `write` threw. The gate is open again afterwards.
    @discardableResult
    mutating func submit(_ write: () throws -> Void) rethrows -> Bool {
        guard !isClosed else { return false }
        isSubmitting = true
        do {
            try write()
        } catch {
            isSubmitting = false
            throw error
        }
        isSubmitting = false
        hasSucceeded = true
        return true
    }
}
