import Foundation
#if canImport(Darwin)
import Observation
#endif

/// Each tab owns a separate path. Review state belongs to this coordinator, not
/// to a destination or a changing recurrence-analysis result in the Today list.
// The coordinator is observable on Apple platforms. Portable tests exercise the
// same transitions without linking the Linux Observation runtime.
#if canImport(Darwin)
@Observable
#endif
@MainActor
public final class NativeNavigation {
    public init() {}
    public enum Section: String, CaseIterable, Identifiable, Hashable, Sendable {
        case today = "Today", tasks = "Tasks", academics = "Academics", trash = "Recently Deleted", projects = "Projects", calendar = "Calendar", inbox = "Inbox", overviews = "Overviews", conflicts = "Conflicts", recovery = "Recovery"
        public var id: String { rawValue }
    }
    public enum Tab: Hashable, Sendable { case home, tasks, work, calendar, settings }
    public enum Lane: Hashable, Sendable { case home, tasks, work, calendar, settings, split }
    public enum SettingsPage: String, Hashable, Sendable {
        case theme = "Theme color", pairing = "Server pairing", calendar = "Apple Calendar", ticktick = "TickTick", reminders = "Apple Reminders", chat = "ChatGPT", capture = "Scan & capture", notifications = "Notifications", intelligence = "Local intelligence", macAnalysis = "Mac Analysis", mail = "Apple Mail"
    }
    public enum Route: Hashable, Sendable {
        case section(Section)
        case settings(SettingsPage)
        case recurrence(RecurrenceAnalysis.Candidate)
        case dailyPlan(String)
        case project(String)
        case evidence, occurrences
        case occurrence(RecurrenceAnalysis.Occurrence)

        var candidate: RecurrenceAnalysis.Candidate? {
            if case let .recurrence(candidate) = self { return candidate }
            return nil
        }
    }
    private enum Exit {
        case path(Lane, [Route])
        case tab(Tab)
        case section(Section?)
        case recovery(phone: Bool)
    }

    public private(set) var tab: Tab = .home
    public var work: Section = .academics
    public private(set) var section: Section? = .today
    private var paths: [Lane: [Route]] = [:]
    public private(set) var review: RecurrenceReviewDraft?
    private var reviewLane: Lane?
    private var pendingExit: Exit?
    public private(set) var saving = false
    public private(set) var saveError: String?
    public var asksToDiscard = false

    private func requestDiscard(_ exit: Exit) {
        pendingExit = exit
        asksToDiscard = true
    }

    public func path(_ lane: Lane) -> [Route] { paths[lane] ?? [] }

    public func setPath(_ next: [Route], lane: Lane, records: [Record], workspaceVersion: UUID) {
        guard next != path(lane) else { return }
        let previousCandidate = path(lane).compactMap(\.candidate).first
        let nextCandidate = next.compactMap(\.candidate).first
        if reviewLane == lane, previousCandidate?.id != nextCandidate?.id, review?.isDirty == true {
            requestDiscard(.path(lane, next))
            return
        }
        applyPath(next, lane: lane, records: records, workspaceVersion: workspaceVersion)
    }

    private func applyPath(_ next: [Route], lane: Lane, records: [Record], workspaceVersion: UUID) {
        let candidate = next.compactMap(\.candidate).first
        if let candidate, reviewLane != lane || review?.candidate.id != candidate.id {
            review = RecurrenceReviewDraft(candidate: candidate, records: records, workspaceVersion: workspaceVersion)
            reviewLane = lane
            saveError = nil
        } else if candidate == nil, reviewLane == lane {
            clearReview()
        }
        paths[lane] = next
    }

    public func selectTab(_ value: Tab) {
        guard value != tab else { return }
        if review?.isDirty == true { requestDiscard(.tab(value)) }
        else { tab = value }
    }

    public func selectSection(_ value: Section?) {
        guard value != section else { return }
        if review?.isDirty == true { requestDiscard(.section(value)) }
        else { paths[.split] = []; if reviewLane == .split { clearReview() }; section = value }
    }

    public func requestRecovery(phone: Bool) {
        if review?.isDirty == true { requestDiscard(.recovery(phone: phone)) }
        else { openRecovery(phone: phone) }
    }

    private func openRecovery(phone: Bool) {
        if phone { paths[.home] = [.section(.recovery)]; tab = .home }
        else { paths[.split] = []; if reviewLane == .split { clearReview() }; section = .recovery }
    }

    public func choose(_ decision: RecurrenceReviewDraft.Decision) {
        review?.decision = decision
        saveError = nil
    }

    public func suggestCategory(_ category: RecurrenceReviewDraft.Category) { review?.suggestCategory(category) }

    public func chooseCategory(_ category: RecurrenceReviewDraft.Category?) {
        review?.category = category
        saveError = nil
    }
    public func editSeries(title: String? = nil, schedule: String? = nil, profile: RecurrenceReviewDraft.Profile? = nil, appleApproved: Bool? = nil, appleTarget: RecurrenceReviewDraft.AppleTarget? = nil, dates: RecurrenceReviewDraft.Dates? = nil) {
        if let title { review?.title = title }
        if let schedule { review?.schedule = schedule }
        if let profile { review?.profile = profile }
        if let appleApproved { review?.appleApproved = appleApproved }
        if let appleTarget { review?.appleTarget = appleTarget }
        if let dates { review?.dates = dates }
        saveError = nil
    }

    public func saveReview(workspaceVersion: UUID, recoveryRequired: Bool, persist: ([Record]) throws -> Void) {
        guard !saving, var draft = review, draft.isDirty, let lane = reviewLane else { return }
        saving = true
        defer { saving = false }
        do {
            guard !recoveryRequired else { throw ReviewError.recoveryRequired }
            try draft.save(workspaceVersion: workspaceVersion, persist: persist)
            review = draft
            // Only exit after the local cache and outbox were committed successfully.
            paths[lane] = beforeReview(path(lane))
            clearReview()
        } catch { saveError = error.localizedDescription }
    }

    public func backFromReview(records: [Record], workspaceVersion: UUID) {
        guard let lane = reviewLane else { return }
        setPath(beforeReview(path(lane)), lane: lane, records: records, workspaceVersion: workspaceVersion)
    }

    public func keepEditing() { pendingExit = nil; asksToDiscard = false }

    public func discardChanges(records: [Record], workspaceVersion: UUID) {
        guard let exit = pendingExit else { return }
        pendingExit = nil
        asksToDiscard = false
        if let lane = reviewLane { paths[lane] = beforeReview(path(lane)) }
        clearReview()
        switch exit {
        case let .path(lane, next): applyPath(next, lane: lane, records: records, workspaceVersion: workspaceVersion)
        case let .tab(value): tab = value
        case let .section(value): paths[.split] = []; section = value
        case let .recovery(phone): openRecovery(phone: phone)
        }
    }

    private enum ReviewError: LocalizedError {
        case recoveryRequired
        var errorDescription: String? { "Review workspace recovery before saving." }
    }

    private func beforeReview(_ path: [Route]) -> [Route] {
        Array(path.prefix { $0.candidate == nil })
    }

    private func clearReview() {
        review = nil
        reviewLane = nil
        saveError = nil
    }
}
