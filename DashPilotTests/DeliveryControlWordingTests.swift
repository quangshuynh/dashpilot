import Foundation
import Testing
@testable import DashPilot

/// What the delivery controls say beyond the step: where a card sits among
/// the deliveries in progress, what Voice Control answers to, why a control is
/// unavailable, and what VoiceOver is told after a change.
@MainActor
@Suite("Delivery control wording")
struct DeliveryControlWordingTests {
    private let start = Date(timeIntervalSince1970: 1_756_000_000)

    private func numbered(_ number: Int, acceptedAfter seconds: TimeInterval = 0) -> NumberedDelivery {
        NumberedDelivery(
            number: number,
            delivery: Delivery(shift: Shift(startedAt: start), acceptedAt: start.addingTimeInterval(seconds))
        )
    }

    // MARK: Stacked cards

    @Test("A card among several says where it sits")
    func positionAmongSeveral() {
        #expect(NumberedDelivery.spokenStackPosition(1, of: 2) == "1 of 2 in progress")
        #expect(NumberedDelivery.spokenStackPosition(3, of: 3) == "3 of 3 in progress")
    }

    @Test("A card on its own says no position")
    func noPositionAlone() {
        #expect(NumberedDelivery.spokenStackPosition(1, of: 1) == nil)
        #expect(NumberedDelivery.spokenStackPosition(0, of: 2) == nil, "Positions count from one")
        #expect(NumberedDelivery.spokenStackPosition(3, of: 2) == nil)
    }

    @Test("The name still leads, then the position, then the state")
    func spokenStatusWithPosition() {
        let third = numbered(3)
        #expect(third.spokenStatus(position: 2, of: 2) == "Delivery 3, 2 of 2 in progress, heading to the pickup")
        #expect(third.spokenStatus(position: 1, of: 1) == third.spokenStatus, "Alone, it reads as it always did")
        #expect(third.spokenStatus(position: 2, of: 2).hasPrefix(third.title))
    }

    @Test("Stacked cards are told apart by what they say")
    func stackedCardsDiffer() {
        let cards = (1...3).map { index in
            numbered(index + 1, acceptedAfter: Double(index) * 60).spokenStatus(position: index, of: 3)
        }
        #expect(Set(cards).count == 3, "\(cards)")
    }

    // MARK: Voice Control

    @Test("A step answers to what its button prints")
    func stepInputLabels() {
        let second = numbered(2)
        for action in DeliveryAction.allCases {
            let labels = second.stepInputLabels(for: action)
            #expect(labels.first == action.title, "Voice Control shows the printed title over the button")
            #expect(labels.contains("Delivery 2 \(action.title)"), "And the delivery's name with it")
            #expect(labels.contains(action.spokenLabel))
            #expect(Set(labels).count == labels.count)
        }
        // The case the name has to rescue: `Delivered` is printed, and
        // VoiceOver's name for the control does not contain it.
        #expect(!second.spokenLabel(for: .complete).contains(DeliveryAction.complete.title))
        #expect(second.stepInputLabels(for: .complete).first == "Delivered")
    }

    @Test("Cancelling answers to what it prints")
    func cancelInputLabels() {
        let second = numbered(2)
        #expect(second.cancelTitle == "Cancel Delivery 2")
        #expect(second.cancelInputLabels == ["Cancel Delivery 2"])
        #expect(!second.spokenCancelLabel.contains(second.cancelTitle), "Why the input label is needed")
    }

    @Test("The entry bar's controls answer to what they print")
    func entryControls() {
        for hasDelivery in [false, true] {
            for control in DeliveryEntryControl.allCases {
                let printed = control.title(hasDeliveryInProgress: hasDelivery)
                let labels = control.inputLabels(hasDeliveryInProgress: hasDelivery)
                #expect(labels.first == printed)
                #expect(!control.hint.isEmpty)
            }
        }
        #expect(DeliveryEntryControl.single.title(hasDeliveryInProgress: false) == "Start Delivery")
        #expect(DeliveryEntryControl.single.title(hasDeliveryInProgress: true) == "Add Delivery")
        #expect(DeliveryEntryControl.single.spokenLabel(hasDeliveryInProgress: true) == "Add another delivery")
        #expect(DeliveryEntryControl.single.inputLabels(hasDeliveryInProgress: false) == ["Start Delivery"])
        #expect(
            DeliveryEntryControl.single.inputLabels(hasDeliveryInProgress: true) == ["Add Delivery", "Add another delivery"]
        )
        #expect(DeliveryEntryControl.several.inputLabels(hasDeliveryInProgress: false).first == "Several")
    }

    @Test("The review controls are named by their titles and explained by their hints")
    func reviewControls() {
        for control in DeliveryReviewControl.allCases {
            #expect(control.spokenLabel.localizedCaseInsensitiveContains(control.title), "\(control)")
            #expect(control.inputLabels.first == control.title)
            #expect(control.hint.hasSuffix("."))
            #expect(!control.hint.localizedCaseInsensitiveContains(control.title), "The hint adds, it does not repeat")
        }
    }

    // MARK: Removals

    @Test("A removal asks a question naming what goes and from which delivery")
    func removalQuestions() {
        let second = numbered(2)
        #expect(second.removePickupPlaceQuestion == "Remove Pickup Place from Delivery 2?")
        #expect(second.removeExpectedEarningsQuestion == "Remove Expected Pay from Delivery 2?")
        #expect(second.removePickupPlaceConsequence.contains("Delivery 2 and its recorded times are kept"))
        #expect(second.removeExpectedEarningsConsequence.contains("Delivery 2 and its recorded times are kept"))
        for sentence in [
            second.removePickupPlaceQuestion, second.removePickupPlaceConsequence,
            second.removeExpectedEarningsQuestion, second.removeExpectedEarningsConsequence
        ] {
            #expect(!sentence.contains("\u{2014}"), "\(sentence)")
            #expect(!sentence.contains("$"), "No amount: \(sentence)")
        }
    }

    // MARK: Unavailable controls

    @Test("An unavailable control says what would make it work")
    func unavailableHints() {
        #expect(UnavailableControlHint.sharedStopNeedsTwo == "Choose two or more deliveries first")
        #expect(UnavailableControlHint.sharedStopNeedsMarked(.pickup) == "Choose a delivery marked same pickup first")
        #expect(UnavailableControlHint.sharedStopNeedsMarked(.dropOff) == "Choose a delivery marked same drop-off first")
        #expect(UnavailableControlHint.mergeNeedsSecondPlace.contains("second pickup place"))
        #expect(UnavailableControlHint.saveRefused("A reason.").hasSuffix("A reason."))
    }

    // MARK: Announcements

    @Test("Shift changes are announced by what stopped or started")
    func shiftAnnouncements() {
        #expect(LifecycleAnnouncement.shiftStarted.text == "Shift started. Working time is counting.")
        #expect(LifecycleAnnouncement.shiftPaused.text == "Shift paused. Working time stopped.")
        #expect(LifecycleAnnouncement.shiftResumed.text == "Shift resumed. Working time is counting again.")
        #expect(LifecycleAnnouncement.shiftEnded.text == "Shift ended.")
        #expect(LifecycleAnnouncement.vehicleParked.text.contains("Your shift is still running"))
        #expect(!LifecycleAnnouncement.vehicleParked.text.contains("paused"), "Parked is not paused")
        #expect(LifecycleAnnouncement.drivingResumed.text.contains("Route recording"))
    }

    @Test("Delivery changes name the delivery and the event")
    func deliveryAnnouncements() {
        #expect(LifecycleAnnouncement.deliveriesStarted(numbers: [3]).text == "Delivery 3 started.")
        #expect(LifecycleAnnouncement.deliveriesStarted(numbers: [4, 3]).text == "Deliveries 3 and 4 started.")
        #expect(
            LifecycleAnnouncement.stepRecorded(number: 2, action: .arriveAtPickup).text
                == "Delivery 2 marked arrived at pickup."
        )
        #expect(LifecycleAnnouncement.stepRecorded(number: 2, action: .pickUp).text == "Delivery 2 marked picked up.")
        #expect(LifecycleAnnouncement.stepRecorded(number: 2, action: .complete).text == "Delivery 2 marked delivered.")
        #expect(LifecycleAnnouncement.stepRecorded(number: 2, action: .start).text == "Delivery 2 started.")
        #expect(
            LifecycleAnnouncement.undoOffered(statement: "Delivery 2 marked delivered").text
                == "Delivery 2 marked delivered. Undo is at the bottom of the screen."
        )
        #expect(LifecycleAnnouncement.deliveryCancelled(number: 2).text == "Delivery 2 cancelled.")
    }

    @Test("A stack edit is announced in the sentence the editor prints")
    func sharedStopAnnouncements() {
        let joined = LifecycleAnnouncement.sharedStopsEdited(.join, .pickup, numbers: [2, 3])
        let separated = LifecycleAnnouncement.sharedStopsEdited(.separate, .dropOff, numbers: [2])
        #expect(joined.text == "Delivery 2 and Delivery 3 marked same pickup.")
        #expect(separated.text == "Delivery 2 no longer marked same drop-off.")
        #expect(joined.text == LifecycleAnnouncement.sharedStopsStatement(.join, .pickup, numbers: [2, 3]))
    }

    @Test("No announcement carries an amount, a time or an em dash")
    func announcementsCarryNothingSensitive() {
        let announcements: [LifecycleAnnouncement] = [
            .shiftStarted, .shiftPaused, .shiftResumed, .shiftEnded, .vehicleParked, .drivingResumed,
            .deliveriesStarted(numbers: [1]), .deliveriesStarted(numbers: [1, 2, 3]),
            .stepRecorded(number: 1, action: .arriveAtPickup), .stepRecorded(number: 1, action: .pickUp),
            .stepRecorded(number: 1, action: .complete), .undoOffered(statement: "Delivery 1 marked delivered"),
            .deliveryCancelled(number: 1), .sharedStopsEdited(.join, .pickup, numbers: [1, 2])
        ]
        for announcement in announcements {
            let text = announcement.text
            #expect(!text.contains("$"), "\(text)")
            #expect(!text.contains(":"), "No clock time: \(text)")
            #expect(!text.contains("\u{2014}"), "\(text)")
            #expect(text.hasSuffix("."), "A sentence: \(text)")
            #expect(text.count < 90, "Concise: \(text)")
        }
    }

    @Test("Nothing the controls say uses an em dash")
    func noEmDash() {
        let second = numbered(2)
        var strings: [String] = DeliveryAction.allCases.flatMap { second.stepInputLabels(for: $0) }
        strings += second.cancelInputLabels
        strings += DeliveryReviewControl.allCases.flatMap { [$0.title, $0.spokenLabel, $0.hint] }
        strings += DeliveryEntryControl.allCases.flatMap { control in
            [true, false].flatMap { has in
                [control.title(hasDeliveryInProgress: has), control.spokenLabel(hasDeliveryInProgress: has)]
            } + [control.hint]
        }
        strings += [
            UnavailableControlHint.sharedStopNeedsTwo,
            UnavailableControlHint.sharedStopNeedsMarked(.pickup),
            UnavailableControlHint.mergeNeedsSecondPlace
        ]
        for string in strings {
            #expect(!string.contains("\u{2014}"), "\(string)")
        }
    }
}
