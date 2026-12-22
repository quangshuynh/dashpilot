import Foundation
import Testing
@testable import DashPilot

/// The words the running shift's own controls print and speak.
///
/// Pinned here because a driver who never looks at the screen relies on them,
/// and because two of these controls, Park and Pause, do very different things
/// to the same shift and must never sound alike.
@Suite("Shift control wording")
struct ShiftControlWordingTests {
    @Test("Each control prints its own title")
    func titles() {
        let expected: [ShiftControl: String] = [
            .start: "Start Shift",
            .pause: "Pause Shift",
            .resume: "Resume Shift",
            .end: "End Shift",
            .park: "Park Vehicle",
            .resumeDriving: "Resume Driving"
        ]
        for control in ShiftControl.allCases {
            #expect(control.title == expected[control], "\(control)")
        }
        let titles = Set(ShiftControl.allCases.map(\.title))
        #expect(titles.count == ShiftControl.allCases.count, "No two controls print the same words")
    }

    @Test("What VoiceOver hears contains what is printed")
    func spokenLabelsContainTheirTitles() {
        for control in ShiftControl.allCases {
            #expect(
                control.spokenLabel.localizedCaseInsensitiveContains(control.title),
                "Label in name: \(control.spokenLabel) should contain \(control.title)"
            )
        }
    }

    @Test("Voice Control answers to the printed title first")
    func inputLabelsLeadWithTheTitle() {
        for control in ShiftControl.allCases {
            let labels = control.inputLabels
            #expect(labels.first == control.title, "\(control)")
            #expect(Set(labels).count == labels.count, "No repeated input label for \(control)")
        }
    }

    @Test("No spoken command reaches two controls")
    func inputLabelsAreUnique() {
        let all: [String] = ShiftControl.allCases.flatMap(\.inputLabels).map { $0.lowercased() }
        #expect(Set(all).count == all.count, "Input labels: \(all)")
    }

    @Test("Every control says what pressing it does")
    func hintsExist() {
        for control in ShiftControl.allCases {
            #expect(control.hint.count > 20, "\(control): \(control.hint)")
            #expect(control.hint.hasSuffix("."), "A hint is a sentence: \(control.hint)")
            #expect(control.hint != control.spokenLabel)
        }
    }

    @Test("Park is about the vehicle and keeps the shift running")
    func parkSaysWhatKeepsCounting() {
        let park = ShiftControl.park
        #expect(park.spokenLabel.contains("vehicle"))
        #expect(!park.spokenLabel.lowercased().contains("pause"))
        #expect(!park.spokenLabel.lowercased().contains("shift"))
        #expect(park.hint.contains("Your shift keeps running"))
        #expect(park.hint.contains("working time keeps counting"))
        #expect(park.hint.contains("route"))
    }

    @Test("Pause is about the shift and stops working time")
    func pauseSaysWhatStops() {
        let pause = ShiftControl.pause
        #expect(pause.spokenLabel.contains("shift"))
        #expect(!pause.spokenLabel.lowercased().contains("park"))
        #expect(!pause.spokenLabel.lowercased().contains("vehicle"))
        #expect(pause.hint.contains("Stops working time"))
        #expect(pause.hint.contains("delivery is in progress"), "Says when it is unavailable")
    }

    @Test("Leaving each state names the clock that comes back")
    func resumingNamesItsClock() {
        #expect(ShiftControl.resume.hint.contains("Working time"))
        #expect(ShiftControl.resumeDriving.hint.contains("route"))
        #expect(
            ShiftControl.resumeDriving.hint.contains("Working time kept counting"),
            "Driving again does not claim working time stopped"
        )
    }

    @Test("End says it asks first, and when it cannot end")
    func endSaysItAsks() {
        #expect(ShiftControl.end.hint.hasPrefix("Asks you to confirm"))
        #expect(ShiftControl.end.hint.contains("delivered or cancelled"))
    }

    @Test("The app and the Lock Screen call each control the same thing")
    func matchesTheLiveActivity() {
        let pairs: [(ShiftControl, ShiftActivityControl)] = [
            (.pause, .pause),
            (.resume, .resume),
            (.end, .end),
            (.park, .park),
            (.resumeDriving, .resumeDriving)
        ]
        for (app, card) in pairs {
            #expect(app.title == card.title, "\(app)")
            #expect(app.spokenLabel == card.spokenLabel, "\(app)")
        }
    }

    @Test("The end confirmation names what ends and what keeps it running")
    func endConfirmation() {
        #expect(ShiftEndConfirmation.title == "End This Shift?")
        #expect(ShiftEndConfirmation.confirmTitle == ShiftControl.end.title)
        #expect(ShiftEndConfirmation.keepTitle == "Keep Shift Running")
        #expect(!ShiftEndConfirmation.keepTitle.contains("Cancel"), "Beside deliveries, Cancel reads as cancelling one")
        #expect(ShiftEndConfirmation.message.contains("cannot be resumed"))
    }

    @Test("Nothing here uses an em dash")
    func noEmDash() {
        let strings: [String] = ShiftControl.allCases.flatMap { control in
            [control.title, control.spokenLabel, control.hint] + control.inputLabels
        } + [
            ShiftEndConfirmation.title,
            ShiftEndConfirmation.message,
            ShiftEndConfirmation.confirmTitle,
            ShiftEndConfirmation.keepTitle
        ]
        for string in strings {
            #expect(!string.contains("\u{2014}"), "\(string)")
        }
    }
}
