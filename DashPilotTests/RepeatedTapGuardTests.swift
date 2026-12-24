import Foundation
import Testing
@testable import DashPilot

/// The guard that keeps a double tap from recording two lifecycle events.
///
/// Every instant is fixed: the guard takes its clock as an argument, so these
/// run without a view, a timer or a sleep.
@Suite("Repeated tap guard")
struct RepeatedTapGuardTests {
    private let start = Date(timeIntervalSince1970: 1_756_000_000)

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    @Test("The first press of a control acts")
    func firstPressActs() {
        var tapGuard = RepeatedTapGuard()
        let admitted = tapGuard.admit(.startShift, at: at(0))
        #expect(admitted)
    }

    @Test("A second press inside the window is ignored")
    func secondPressIsIgnored() {
        var tapGuard = RepeatedTapGuard()
        let first = tapGuard.admit(.startDelivery, at: at(0))
        let bounce = tapGuard.admit(.startDelivery, at: at(0.15))
        let late = tapGuard.admit(.startDelivery, at: at(0.99))
        #expect(first)
        #expect(!bounce, "A double tap records one delivery")
        #expect(!late)
    }

    @Test("A press once the window has passed acts again")
    func pressAfterTheWindowActs() {
        var tapGuard = RepeatedTapGuard()
        let first = tapGuard.admit(.startShift, at: at(0))
        let atTheEdge = tapGuard.admit(.startShift, at: at(RepeatedTapGuard.defaultWindow))
        #expect(first)
        #expect(atTheEdge, "The window is half-open: a press exactly one window later acts")
    }

    @Test("The window is a second")
    func defaultWindow() {
        #expect(RepeatedTapGuard.defaultWindow == 1)
        #expect(RepeatedTapGuard().window == 1)
    }

    @Test("An ignored press does not hold the control off for longer")
    func ignoredPressesDoNotExtendTheWindow() {
        var tapGuard = RepeatedTapGuard()
        let first = tapGuard.admit(.deliveryStep, at: at(0))
        let second = tapGuard.admit(.deliveryStep, at: at(0.6))
        let third = tapGuard.admit(.deliveryStep, at: at(0.9))
        let fourth = tapGuard.admit(.deliveryStep, at: at(1.05))
        #expect(first)
        #expect(!second)
        #expect(!third)
        #expect(fourth, "Measured from the press that acted, not from the last one ignored")
    }

    @Test("Different controls never block each other")
    func keysAreIndependent() {
        var tapGuard = RepeatedTapGuard()
        let shift = tapGuard.admit(.startShift, at: at(0))
        let entry = tapGuard.admit(.startDelivery, at: at(0.1))
        let step = tapGuard.admit(.deliveryStep, at: at(0.2))
        let stepAgain = tapGuard.admit(.deliveryStep, at: at(0.3))
        let entryAgain = tapGuard.admit(.startDelivery, at: at(0.4))
        #expect(shift)
        #expect(entry, "Starting a delivery is not a repeat of starting the shift")
        #expect(step, "A step is not a repeat of starting a delivery")
        #expect(!stepAgain, "Any step a moment after a step is the second half of a double tap")
        #expect(!entryAgain)
    }

    @Test("A clock moved backwards does not lock a control")
    func clockMovedBackwardsAdmits() {
        var tapGuard = RepeatedTapGuard()
        let first = tapGuard.admit(.startShift, at: at(100))
        let earlier = tapGuard.admit(.startShift, at: at(50))
        let shortlyAfter = tapGuard.admit(.startShift, at: at(50.5))
        #expect(first)
        #expect(earlier, "An instant before the last press cannot be inside its window")
        #expect(!shortlyAfter, "And the window then runs from the press that acted")
    }

    @Test("The window can be set")
    func customWindow() {
        var tapGuard = RepeatedTapGuard(window: 0.3)
        let first = tapGuard.admit(.startShift, at: at(0))
        let inside = tapGuard.admit(.startShift, at: at(0.2))
        let outside = tapGuard.admit(.startShift, at: at(0.5))
        #expect(first)
        #expect(!inside)
        #expect(outside)
    }

    @Test("A key long forgotten acts at once")
    func staleKeysAreForgotten() {
        var tapGuard = RepeatedTapGuard()
        let first = tapGuard.admit(.deliveryStep, at: at(0))
        let other = tapGuard.admit(.startShift, at: at(5))
        let again = tapGuard.admit(.deliveryStep, at: at(5.2))
        #expect(first)
        #expect(other)
        #expect(again)
    }
}
