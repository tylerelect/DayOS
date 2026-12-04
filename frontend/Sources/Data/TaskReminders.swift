import Foundation
import UserNotifications
import DayCore
import CryptoKit
import Observation

@MainActor @Observable final class TaskReminderDelegate: NSObject, UNUserNotificationCenterDelegate {
    struct Request: Equatable {
        let id: String
        let stamp: String
        let action: String
        let token = UUID()
    }

    weak var store: AppStore?
    var requests: [Request] = []
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier
        let id = response.notification.request.content.userInfo["task"] as? String ?? ""
        let stamp = response.notification.request.content.userInfo["stamp"] as? String ?? ""
        await MainActor.run { self.handle(action, id: id, stamp: stamp) }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }
    private func handle(_ action: String, id: String, stamp: String) {
        guard TaskReminders.enabled, !id.isEmpty, !stamp.isEmpty,
              ["dayos.yes", "dayos.delete", "dayos.postpone", UNNotificationDefaultActionIdentifier].contains(action) else { return }
        requests.append(Request(id: id, stamp: stamp, action: action))
    }
}

@MainActor enum TaskReminders {
    static let delegate = TaskReminderDelegate()
    static var enabled: Bool { UserDefaults.standard.bool(forKey: "DayOS.reminders") }
    private static var checking = false
    private static var refreshAgain = false
    private static var forceAgain = false
    private static var nextCheck = Date.distantPast
    private static var changeID = 0
    static func install(store: AppStore) {
        delegate.store = store
        let center = UNUserNotificationCenter.current()
        center.delegate = delegate
        center.setNotificationCategories([UNNotificationCategory(identifier: "dayos.task", actions: [
            UNNotificationAction(identifier: "dayos.yes", title: "Mark complete", options: [.foreground]),
            UNNotificationAction(identifier: "dayos.postpone", title: "Postpone", options: [.foreground]),
            UNNotificationAction(identifier: "dayos.delete", title: "Delete…", options: [.foreground, .destructive, .authenticationRequired])
        ], intentIdentifiers: [])])
    }
    static func stamp(_ record: Record) -> String {
        let text = [record.kind, record.title, record.body, record.start, record.end, record.due, PlannerDates.followUp(record)?.ISO8601Format() ?? ""].joined(separator: "\u{1F}")
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    @discardableResult
    static func setEnabled(_ value: Bool) async -> Bool {
        changeID += 1
        let requestID = changeID
        nextCheck = .distantPast
        if value {
            guard (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) == true else {
                guard requestID == changeID else { return false }
                UserDefaults.standard.set(false, forKey: "DayOS.reminders")
                return false
            }
            guard requestID == changeID else { return false }
            UserDefaults.standard.set(true, forKey: "DayOS.reminders")
        } else {
            UserDefaults.standard.set(false, forKey: "DayOS.reminders")
            UserDefaults.standard.removeObject(forKey: "DayOS.taskReminderStamps")
            let c = UNUserNotificationCenter.current()
            let pending = await c.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("dayos.task.") }
            guard requestID == changeID else { return true }
            c.removePendingNotificationRequests(withIdentifiers: pending)
            let delivered = await c.deliveredNotifications().map { $0.request.identifier }.filter { $0.hasPrefix("dayos.task.") }
            guard requestID == changeID else { return true }
            c.removeDeliveredNotifications(withIdentifiers: delivered)
        }
        return true
    }
    static func refresh(records: [Record], force: Bool = false) async {
        guard enabled else { return }
        if checking { refreshAgain = true; forceAgain = forceAgain || force; return }
        guard force || Date() >= nextCheck else { return }
        let requestID = changeID
        checking = true
        defer {
            checking = false
            // A newer setting change must not inherit this obsolete refresh's throttle.
            if requestID == changeID { nextCheck = Date().addingTimeInterval(5) }
            if refreshAgain {
                let rerunForce = forceAgain
                refreshAgain = false; forceAgain = false
                if let store = delegate.store {
                    Task { await store.refreshTaskNotifications(force: rerunForce) }
                } else {
                    Task { await refresh(records: records, force: rerunForce) }
                }
            }
        }
        let center = UNUserNotificationCenter.current()
        let candidates = records.compactMap { r -> (Record, Date)? in PlannerDates.followUp(r).map { (r, $0) } }.sorted { $0.1 < $1.1 }
        let active = Dictionary(uniqueKeysWithValues: candidates.map { ("dayos.task." + $0.0.id, stamp($0.0)) })
        let pending = await center.pendingNotificationRequests()
        let delivered = await center.deliveredNotifications()
        guard enabled, requestID == changeID else { return }
        let stale = pending.filter { $0.identifier.hasPrefix("dayos.task.") && active[$0.identifier] != ($0.content.userInfo["stamp"] as? String) }.map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: stale)
        center.removeDeliveredNotifications(withIdentifiers: delivered.filter { $0.request.identifier.hasPrefix("dayos.task.") && active[$0.request.identifier] != ($0.request.content.userInfo["stamp"] as? String) }.map { $0.request.identifier })
        var seen = UserDefaults.standard.dictionary(forKey: "DayOS.taskReminderStamps") as? [String: String] ?? [:]
        seen = seen.filter { active[$0.key] == $0.value }
        let existing = Set(pending.filter { !stale.contains($0.identifier) }.map(\.identifier))
        var slots = max(0, 60 - existing.count)
        for (r, date) in candidates {
            let id = "dayos.task." + r.id; let key = stamp(r)
            guard enabled, requestID == changeID else { return }
            guard slots > 0, !existing.contains(id), seen[id] != key else { continue }
            let content = UNMutableNotificationContent(); content.title = "DayOS · Completion check"; content.body = "Did you finish \(r.title)?"; content.categoryIdentifier = "dayos.task"; content.sound = .default
            content.userInfo = ["task": r.id, "stamp": key]
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
                guard enabled, requestID == changeID else {
                    // Disable may have finished its cleanup while the add was in flight.
                    center.removePendingNotificationRequests(withIdentifiers: [id])
                    center.removeDeliveredNotifications(withIdentifiers: [id])
                    return
                }
                seen[id] = key; slots -= 1
            } catch { }
        }
        guard enabled, requestID == changeID else { return }
        UserDefaults.standard.set(seen, forKey: "DayOS.taskReminderStamps")
    }
}
