import Foundation
import Testing
@testable import DashPilot

/// First-run notices say where figures will come from, and nothing more.
@Suite("First-run guidance")
struct FirstRunGuidanceTests {
    @Test("Every screen's notice says no completed shift exists yet and what will appear")
    func everyScreenExplainsWhatAppears() {
        for screen in FirstRunGuidance.Screen.allCases {
            let notice = FirstRunGuidance.notice(for: screen)
            #expect(notice.title == "No completed shifts yet")
            #expect(!notice.message.isEmpty)
        }
        #expect(FirstRunGuidance.notice(for: .home).message.contains("recorded earnings, working time and gross per working hour appear here"))
        #expect(FirstRunGuidance.notice(for: .money).message.contains("Expenses you add appear on the date they happened"))
        #expect(FirstRunGuidance.notice(for: .periodSummary).message == "A completed shift is counted in the day, week and month it started.")
    }

    @Test("No notice predicts, recommends or invents")
    func noticesStayFactual() {
        let texts = FirstRunGuidance.Screen.allCases.flatMap { screen -> [String] in
            let notice = FirstRunGuidance.notice(for: screen)
            return [notice.title, notice.message]
        } + [FirstRunGuidance.otherPeriodSuggestion]
        let forbidden = ["will earn", "should", "best", "predict", "expect", "sample", "example", "guarantee", "\u{2014}"]
        for text in texts {
            for word in forbidden {
                #expect(!text.lowercased().contains(word), "\(text) contains \(word)")
            }
        }
    }
}
