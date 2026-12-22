import SwiftUI

/// Speaks a sentence to VoiceOver once a change the driver asked for has been
/// recorded.
///
/// The words are the domain's, in ``LifecycleAnnouncement``; this is only the
/// posting, kept in one place so every lifecycle control speaks the same way.
///
/// High priority, because each sentence is the confirmation of a tap, and the
/// control that was tapped has usually just been redrawn or removed: at the
/// default priority the screen change that follows can cut the sentence off
/// before it is heard. Without VoiceOver running nothing is spoken and the
/// call costs nothing.
enum LifecycleAnnouncer {
    static func announce(_ text: String) {
        var sentence = AttributedString(text)
        sentence.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(sentence).post()
    }
}

extension LifecycleAnnouncement {
    /// Speaks ``text`` to VoiceOver.
    func post() {
        LifecycleAnnouncer.announce(text)
    }
}
