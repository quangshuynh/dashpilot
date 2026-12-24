import Foundation
import OSLog

/// Where unsaved entries are kept between launches. See ``EditorDraft``.
///
/// ## Outside the store, on purpose
///
/// A draft is not a record, so it does not live beside the records. Keeping it
/// in `UserDefaults` rather than in SwiftData means no schema change, and it
/// means nothing that reads the store (Money, History, Home, Insights, an
/// export, the Live Activity, an App Intent) can meet a draft by accident: none
/// of them is handed this type, and the only callers are the forms that keep
/// a draft (through ``EditorDraftKeeper``), the launch sweep in ``RootView``
/// and the screens that delete a record a draft was typed against.
///
/// `UserDefaults` is part of the app's container. It is included in the
/// device's backups like the store is, it is removed with the app, and it is
/// never sent anywhere by DashPilot.
///
/// ## One key
///
/// Every draft is kept under ``defaultsKey``, as a dictionary from the form's
/// ``EditorDraftForm/storageKey`` to that draft's JSON. One key is what lets a
/// launch over a throwaway store empty its suite in one step, and decoding each
/// entry on its own means one damaged entry costs that entry and nothing else.
///
/// ## Throwaway launches keep their own
///
/// A debug launch over a throwaway store (every UI journey's) keeps drafts in
/// the suite named ``throwawaySuiteName``, never in the driver's own defaults,
/// and empties it as it starts unless ``LaunchArgument/keepTestDrafts`` is
/// present. See ``location(forLaunchArguments:)``.
@MainActor
final class EditorDraftStore {
    /// Which defaults a launch keeps its drafts in.
    nonisolated enum Location: Equatable, Sendable {
        /// The app's own defaults: every release launch, and every debug launch
        /// over the real store.
        case standard
        /// A suite of its own, for a launch over a throwaway store.
        /// `clearedAtLaunch` is whether this launch started by emptying it.
        case throwaway(clearedAtLaunch: Bool)
    }

    /// The one key every draft is stored under.
    nonisolated static let defaultsKey = "editorDrafts.v1"

    /// The suite a throwaway launch keeps its drafts in.
    nonisolated static let throwawaySuiteName = "DashPilot.ThrowawayEditorDrafts"

    /// The store this process uses, chosen from its launch arguments.
    static let shared = EditorDraftStore.forLaunch(arguments: ProcessInfo.processInfo.arguments)

    /// Where this store keeps its drafts.
    let location: Location

    /// `nil` only if a throwaway suite could not be opened, in which case the
    /// store keeps nothing rather than falling back to the driver's defaults.
    private let defaults: UserDefaults?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(defaults: UserDefaults?, location: Location = .standard) {
        self.defaults = defaults
        self.location = location
    }

    /// Which defaults a launch with these arguments keeps its drafts in.
    ///
    /// The same rule ``AppModelContainer`` follows for the store: a throwaway
    /// launch is a debug build's, so a release build always keeps drafts in its
    /// own defaults beside its own store.
    nonisolated static func location(forLaunchArguments arguments: [String]) -> Location {
        #if DEBUG
        if LaunchArgument.throwawayStoreArguments.contains(where: arguments.contains) {
            return .throwaway(clearedAtLaunch: !arguments.contains(LaunchArgument.keepTestDrafts))
        }
        #endif
        return .standard
    }

    /// The store a launch with these arguments uses, emptied first when the
    /// launch is a throwaway one that does not keep its drafts.
    static func forLaunch(
        arguments: [String],
        standard: UserDefaults = .standard,
        throwawaySuiteName: String = EditorDraftStore.throwawaySuiteName
    ) -> EditorDraftStore {
        let location = location(forLaunchArguments: arguments)
        switch location {
        case .standard:
            return EditorDraftStore(defaults: standard, location: location)
        case let .throwaway(clearedAtLaunch):
            let store = EditorDraftStore(defaults: UserDefaults(suiteName: throwawaySuiteName), location: location)
            if clearedAtLaunch { store.discardAll() }
            return store
        }
    }

    // MARK: Reading

    /// The forms that currently have a draft, whatever state it is in.
    var storedForms: [EditorDraftForm] {
        storedDrafts().map(\.form).sorted { $0.storageKey < $1.storageKey }
    }

    /// The draft kept for `form`, without asking whether it may be used.
    ///
    /// Forms never call this: they ask ``restorableDraft(for:record:asOf:)``,
    /// which also throws away a draft that may not be offered back.
    func draft(for form: EditorDraftForm) -> EditorDraft? {
        guard let data = entries()[form.storageKey] else { return nil }
        guard let draft = try? decoder.decode(EditorDraft.self, from: data), draft.form == form else {
            AppLog.persistence.notice("Unsaved entry could not be read and was discarded")
            discard(form)
            return nil
        }
        return draft
    }

    /// The draft to offer back to `form`, or `nil`.
    ///
    /// A draft that may not be offered back (expired, typed against a record
    /// that is gone or has changed since) is discarded here, so it cannot be
    /// offered later either.
    func restorableDraft(
        for form: EditorDraftForm,
        record: EditorDraft.RecordState,
        asOf now: Date
    ) -> EditorDraft? {
        guard let draft = draft(for: form) else { return nil }
        switch draft.verdict(for: record, asOf: now) {
        case .restore:
            return draft
        case let .discard(reason):
            AppLog.persistence.info("Unsaved entry discarded: \(String(describing: reason), privacy: .public)")
            discard(form)
            return nil
        }
    }

    // MARK: Writing

    /// Keeps `draft`, replacing any draft kept for the same form.
    func save(_ draft: EditorDraft) {
        guard let data = try? encoder.encode(draft) else {
            AppLog.persistence.error("Unsaved entry could not be encoded")
            return
        }
        var entries = entries()
        entries[draft.form.storageKey] = data
        write(entries)
    }

    /// Forgets the draft kept for `form`, if there is one.
    func discard(_ form: EditorDraftForm) {
        discard([form])
    }

    /// Forgets the drafts kept for each of `forms`.
    ///
    /// Used when a record is deleted, so that nothing typed against it is left
    /// behind: deleting a shift forgets the drafts for its earnings and for
    /// each of its deliveries' pay.
    func discard(_ forms: some Sequence<EditorDraftForm>) {
        var entries = entries()
        let before = entries.count
        for form in forms {
            entries[form.storageKey] = nil
        }
        if entries.count != before { write(entries) }
    }

    /// Forgets every draft.
    func discardAll() {
        defaults?.removeObject(forKey: Self.defaultsKey)
    }

    /// Forgets every draft that may no longer be offered back: expired, damaged,
    /// or typed against a record that is gone or has changed since.
    ///
    /// Run once at launch, so a draft for a record deleted some other way does
    /// not wait out its seven days.
    ///
    /// - Parameter record: What the record a form edits looks like now.
    /// - Returns: How many drafts were discarded.
    @discardableResult
    func discardUnusable(
        asOf now: Date,
        record: (EditorDraftForm) -> EditorDraft.RecordState
    ) -> Int {
        let entries = entries()
        var kept: [String: Data] = [:]
        for (key, data) in entries {
            guard let form = EditorDraftForm(storageKey: key),
                  let draft = try? decoder.decode(EditorDraft.self, from: data),
                  draft.form == form,
                  draft.verdict(for: record(form), asOf: now) == .restore
            else { continue }
            kept[key] = data
        }
        let discarded = entries.count - kept.count
        if discarded > 0 {
            write(kept)
            AppLog.persistence.info("Unsaved entries discarded at launch: \(discarded, privacy: .public)")
        }
        return discarded
    }

    // MARK: Storage

    private func storedDrafts() -> [EditorDraft] {
        entries().compactMap { key, data in
            guard let draft = try? decoder.decode(EditorDraft.self, from: data), draft.form.storageKey == key else {
                return nil
            }
            return draft
        }
    }

    private func entries() -> [String: Data] {
        (defaults?.dictionary(forKey: Self.defaultsKey) ?? [:]).compactMapValues { $0 as? Data }
    }

    private func write(_ entries: [String: Data]) {
        if entries.isEmpty {
            defaults?.removeObject(forKey: Self.defaultsKey)
        } else {
            defaults?.set(entries, forKey: Self.defaultsKey)
        }
    }
}
