import Foundation

/// What a guarded control acts on, so one press of it can be told from a
/// second press of the same thing.
nonisolated enum RepeatedTapKey: Hashable, Sendable {
    /// The running shift's Start Shift, on Home and on Work.
    case startShift
    /// Start Delivery and Add Delivery, which are one key: the first press turns
    /// the first into the second, and a bounce must not record two deliveries.
    case startDelivery
    /// Every delivery's next step, from its card or from a reminder.
    ///
    /// One key for all of them rather than one per delivery, because a step
    /// recorded can move another delivery's step under the finger: Delivered
    /// removes its card, the card below moves up into its place, and the
    /// second press of a double tap would record a step on that other
    /// delivery. Two deliberate steps on two cards a second apart are rare,
    /// and the cost of holding one back is one more press, not a correction.
    case deliveryStep
}

/// Ignores a press of a control that arrives within a moment of the last press
/// it acted on.
///
/// ## Why it exists
///
/// A lifecycle button redraws as soon as it has recorded its event: Start Shift
/// becomes the running shift, Start Delivery becomes Add Delivery, and a
/// delivery's Arrived at Pickup becomes Picked Up. A second press from a double
/// tap, a bounce in a moving car or a thumb that landed twice therefore lands
/// on a **different** action, and records something the driver did not do: a
/// second delivery, a step the driver has not reached, or a refusal saying a
/// shift is already running. Each of those is a correction the driver has to
/// notice and make later, which is the failure this project designs against.
///
/// ## What it decides, and what it does not
///
/// Only whether a press acts. The key is what the press is **about** (the
/// shift, the entry bar, the deliveries' steps), never what the button says,
/// because by the time the second press lands the button says something else.
/// Different keys never block each other, so starting a delivery never delays
/// a step, and a step never delays starting one.
///
/// The window is measured from the last press that **acted**, never from an
/// ignored one, so a control pressed repeatedly still acts again once the
/// window has passed: it is a throttle, not a debounce, and it can never hold a
/// control off indefinitely. A clock that has moved backwards admits the
/// press, for the same reason.
///
/// A second is shorter than any repeat a driver means: nobody reaches a
/// delivery's next stop within one, and a driver recording several deliveries
/// accepted together has `Several` for it.
///
/// Pure and clock-injected, so it is tested with fixed instants and no view.
nonisolated struct RepeatedTapGuard: Sendable {
    /// How long after an acted-on press a second press of the same key is
    /// ignored.
    static let defaultWindow: TimeInterval = 1

    let window: TimeInterval

    /// When each key last acted, kept only while it can still block a press.
    private var lastAdmitted: [RepeatedTapKey: Date] = [:]

    init(window: TimeInterval = RepeatedTapGuard.defaultWindow) {
        self.window = window
    }

    /// Whether a press of `key` at `now` should act, recording it when it does.
    mutating func admit(_ key: RepeatedTapKey, at now: Date) -> Bool {
        // Forget what can no longer block anything, so the record stays as
        // small as the presses of the last second.
        lastAdmitted = lastAdmitted.filter { _, last in isWithinWindow(last, now) }
        if let last = lastAdmitted[key], isWithinWindow(last, now) {
            return false
        }
        lastAdmitted[key] = now
        return true
    }

    /// Whether `now` is inside the window that opened at `last`. An instant
    /// before `last`, which a clock moved backwards produces, is not.
    private func isWithinWindow(_ last: Date, _ now: Date) -> Bool {
        let elapsed = now.timeIntervalSince(last)
        return elapsed >= 0 && elapsed < window
    }
}
