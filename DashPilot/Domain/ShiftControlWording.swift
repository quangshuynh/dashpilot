import Foundation

/// The running shift's own controls, and what each one says in print, to
/// VoiceOver and to Voice Control.
///
/// ## Why the wording lives here
///
/// For the reason ``DeliveryAction``'s does: a driver hears the spoken form and
/// says the printed one, and both have to be asserted by a test rather than
/// left to whichever view happens to draw the button. The Lock Screen card
/// prints the same titles through ``ShiftActivityControl``, and a test pins the
/// two together so a driver who learns a control in one place recognises it in
/// the other.
///
/// ## Three channels, one name
///
/// - ``title`` is printed on the button.
/// - ``spokenLabel`` is the button's name to VoiceOver. It always contains the
///   printed title, so what is heard and what is seen are the same name, and a
///   driver who asks someone to "tap Park Vehicle" is understood.
/// - ``inputLabels`` are the names Voice Control answers to, printed title
///   first, because that is the name Voice Control shows over the button.
///
/// The consequence of pressing a control is its ``hint``, which VoiceOver reads
/// after a pause and which a listener can turn off; nothing a driver needs in
/// order to choose the control is left only in the hint.
///
/// ## Park is not Pause
///
/// The two controls a driver must never confuse are named for different
/// subjects: Park is about the **vehicle**, and Pause is about the **shift**.
/// Parking stops the route and nothing else, so working time keeps counting and
/// deliveries keep running; pausing stops working time and the route, and no
/// delivery can be started until the shift is resumed. Each hint says which
/// clock keeps running, which is the fact that tells the two apart.
nonisolated enum ShiftControl: String, CaseIterable, Sendable {
    case start
    case pause
    case resume
    case end
    case park
    case resumeDriving

    /// The printed button title.
    var title: String {
        switch self {
        case .start: "Start Shift"
        case .pause: "Pause Shift"
        case .resume: "Resume Shift"
        case .end: "End Shift"
        case .park: "Park Vehicle"
        case .resumeDriving: "Resume Driving"
        }
    }

    /// What VoiceOver hears as the control's name: the printed title as a
    /// phrase, naming its subject.
    var spokenLabel: String {
        switch self {
        case .start: "Start shift"
        case .pause: "Pause shift"
        case .resume: "Resume shift"
        case .end: "End shift"
        case .park: "Park vehicle"
        case .resumeDriving: "Resume driving"
        }
    }

    /// What pressing the control does, read by VoiceOver after the name.
    var hint: String {
        switch self {
        case .start:
            "Starts counting working time. Your route is recorded while location access allows it."
        case .pause:
            """
            Stops working time and route recording until you resume. Not available while a delivery \
            is in progress.
            """
        case .resume:
            "Working time and route recording start again."
        case .end:
            """
            Asks you to confirm, then ends the shift. A shift with a delivery in progress cannot end \
            until each one is delivered or cancelled.
            """
        case .park:
            """
            Stops recording your route while you are away from the vehicle. Your shift keeps running \
            and working time keeps counting.
            """
        case .resumeDriving:
            "Starts recording your route again. Working time kept counting while you were parked."
        }
    }

    /// The names Voice Control answers to, the printed title first.
    ///
    /// The shorter forms are what a driver is likely to say with their hands
    /// full. None of them is shared between two controls that can be on screen
    /// together, so a spoken command never has two targets.
    var inputLabels: [String] {
        switch self {
        case .start: [title]
        case .pause: [title, "Pause"]
        case .resume: [title]
        case .end: [title]
        case .park: [title, "Park"]
        case .resumeDriving: [title, "Drive"]
        }
    }
}

/// The question End Shift asks before anything is written.
///
/// Asked only when the end would be accepted. A shift that still has a
/// delivery in progress is refused at once, by the rule the end itself
/// applies, so a driver is never asked to confirm an end that would then be
/// refused.
nonisolated enum ShiftEndConfirmation {
    /// The dialog's title, naming what is about to end.
    static let title = "End This Shift?"

    /// What ending changes, in the words of what cannot be taken back.
    static let message = "The shift ends now and moves to History. An ended shift cannot be resumed."

    /// The destructive choice. The same words as the button that asked, so the
    /// confirmation reads as the action rather than as a second decision.
    static let confirmTitle = ShiftControl.end.title

    /// The choice that leaves everything as it was, saying so rather than
    /// `Cancel`, which beside deliveries could be read as cancelling one.
    static let keepTitle = "Keep Shift Running"
}
