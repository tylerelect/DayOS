import Foundation

extension ProjectPlan {
    public static func validHistory(_ rows: [ProjectStudyEntry]) -> Bool {
        rows.count <= 2000 && Set(rows.map(\.date)).count == rows.count && rows.allSatisfy { row in
            row.date.count == 10 && row.date.prefix(4) != "0000" && PlannerDates.calendarInstant(row.date) != nil && (1...1440).contains(row.actual) && (0...525600).contains(row.earned)
        }
    }
    public var historyTSV: String { (history ?? []).sorted { $0.date < $1.date }.map { "\($0.date)\t\($0.actual)\t\($0.earned)" }.joined(separator: "\n") }
    public static func parseHistory(_ text: String) -> [ProjectStudyEntry]? {
        guard text.utf8.count <= 100000 else { return nil }
        var rows: [ProjectStudyEntry] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count == 3, let actual = Int(fields[1]), let earned = Int(fields[2]) else { return nil }
            rows.append(.init(date: String(fields[0]), actual: actual, earned: earned))
        }
        return validHistory(rows) ? rows.sorted { $0.date < $1.date } : nil
    }
    public func studyHistory(deadline: String, today: Date = Date(), calendar: Calendar = .current) -> ProjectStudyHistory {
        let key = PlannerDates.dayKey(today, calendar: calendar)
        let cutoff = PlannerDates.dayKey(calendar.date(byAdding: .day, value: -13, to: today) ?? today, calendar: calendar)
        let rows = (history ?? []).filter { $0.date <= key && $0.date >= cutoff }
        let actual = rows.reduce(0) { $0 + $1.actual }, earned = rows.reduce(0) { $0 + $1.earned }
        let m = metrics(deadline: deadline, today: today, calendar: calendar)
        let elapsed = rows.map(\.date).min().flatMap { PlannerDates.calendarInstant($0, calendar: calendar) }.flatMap { calendar.dateComponents([.day], from: calendar.startOfDay(for: $0), to: calendar.startOfDay(for: today)).day }.map { max(1, $0+1) } ?? 0
        let rate = elapsed > 0 ? Double(earned)/Double(elapsed) : 0
        let remainingDays = rate > 0 ? ceil(m.remainingMinutes/rate) : 0
        let forecast = remainingDays > 0 && remainingDays <= 36500 ? calendar.date(byAdding: .day, value: Int(remainingDays), to: calendar.startOfDay(for: today)) : nil
        return .init(actual: actual, earned: earned, elapsed: elapsed, forecast: forecast)
    }
}
public struct ProjectStudyHistory: Sendable {
    public let actual: Int, earned: Int, elapsed: Int
    public let forecast: Date?
    public var summary: String { "Last 14 days: \(ProjectMetrics.duration(Double(actual))) actual · \(ProjectMetrics.duration(Double(earned))) workload credited" + (forecast.map { " · Historical finish " + PlannerDates.dayKey($0) } ?? "") }
}

public struct ProjectStudySlot: Sendable, Equatable, Identifiable {
    public let start: Date, end: Date
    public var id: Date { start }
    public var minutes: Int { Int(end.timeIntervalSince(start)/60) }
}
/// Preview only. Books nothing until a user explicitly selects a slot. All profiles are considered.
public enum ProjectStudyScheduler {
    public static let source = "DayOS project study"
    public static func slots(project: Record, records: [Record], now: Date = Date(), calendar: Calendar = .current, startHour: Int = 9, endHour: Int = 21, horizon: Int = 14) -> [ProjectStudySlot] {
        guard !project.done, !project.deleted, project.purged != true, let plan = project.projectPlan, plan.enabled, (0...23).contains(startHour), (1...24).contains(endHour), startHour < endHour else { return [] }
        let m = plan.metrics(deadline: project.due, today: now, calendar: calendar)
        let cap = plan.dailyCapacity.flatMap { $0 > 0 ? $0 : nil } ?? m.dailyMinutes ?? 60
        let live = records.filter { !$0.deleted && $0.purged != true && ["task", "event"].contains($0.kind) && !$0.done }
        let dailyReservations = live.filter { $0.project == project.id && $0.source == source }.compactMap { r -> (Date, Date)? in
            guard let a = PlannerDates.instant(r.start), let b = PlannerDates.instant(r.end), b > a else { return nil }; return (a, b)
        }
        let reserved = dailyReservations.compactMap { a, b -> (Date, Date)? in
            guard b > max(a, now), project.due.isEmpty || PlannerDates.dayKey(a, calendar: calendar) <= project.due else { return nil }
            return (max(a, now), b)
        }
        var left = max(0, Int(ceil(m.remainingMinutes)) - reserved.reduce(0) { $0 + Int($1.1.timeIntervalSince($1.0)/60) })
        var slots: [ProjectStudySlot] = []
        for offset in 0..<max(0,min(31,horizon)) {
            guard left > 0, let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)), let interval = calendar.dateInterval(of: .day, for: day) else { continue }
            let key = PlannerDates.dayKey(day, calendar: calendar)
            if !project.due.isEmpty && key > project.due { break }
            guard plan.effectiveMask & (1 << ((calendar.component(.weekday, from: day)+5)%7)) != 0 else { continue }
            guard let opening = calendar.date(bySettingHour: startHour, minute: 0, second: 0, of: day), let closing = endHour == 24 ? interval.end : calendar.date(bySettingHour: endHour, minute: 0, second: 0, of: day) else { continue }
            var cursor = max(opening, Date(timeIntervalSince1970: ceil(now.timeIntervalSince1970/60)*60))
            var budget = min(left, max(0, cap - dailyReservations.reduce(0) { $0 + max(0, Int(min($1.1,interval.end).timeIntervalSince(max($1.0,interval.start))/60)) }))
            let busy = live.compactMap { r -> (Date,Date)? in
                guard let interval = PlannerDates.scheduledInterval(r, calendar: calendar), interval.start < closing, interval.end > opening else { return nil }
                return (interval.start, interval.end)
            }.sorted { $0.0 < $1.0 }
            for block in busy + [(closing,closing)] {
                guard cursor < closing && budget > 0 else { break }
                let gap = max(0,Int(min(block.0,closing).timeIntervalSince(cursor)/60))
                let n = min(gap,budget)
                if n > 0 { let end = cursor.addingTimeInterval(Double(n)*60); slots.append(.init(start:cursor,end:end)); budget -= n; left -= n }
                cursor = max(cursor,block.1)
            }
        }
        return slots
    }
    public static func task(project: Record, slot: ProjectStudySlot, calendar: Calendar = .current) -> Record {
        var r = Record(kind: "task", title: String((project.title + " — Study").prefix(240)), project: project.id, due: PlannerDates.dayKey(slot.start, calendar: calendar), start: slot.start.ISO8601Format(), end: slot.end.ISO8601Format(), source: source)
        r.profile = project.profile; r.estimatedMinutes = slot.minutes; r.studyTimeZone = calendar.timeZone.identifier; return r
    }
}

/// Merge a reviewed section-summary import without replacing exact lesson data or
/// reducing existing completion. Conflicting totals stay unchanged for manual review.
public struct ProjectCourseMerge: Sendable {
    public let items: [ProjectWorkItem]
    public let added: Int, updated: Int, retained: Int, conflicts: Int
    /// One reviewable decision per section group or independent row, in import order.
    public let rows: [ProjectCourseMergeRow]
}
/// `outcome` is "added", "updated", "retained" or "conflict". Conflicts keep `existing` unchanged.
public struct ProjectCourseMergeRow: Sendable, Equatable {
    public let key: String, outcome: String
    public let existing: [ProjectWorkItem], incoming: [ProjectWorkItem]
}
extension ProjectPlan {
    public static func mergeCourseSections(existing: [ProjectWorkItem], incoming: [ProjectWorkItem]) -> ProjectCourseMerge? {
        func name(_ item: ProjectWorkItem) -> String { item.section.isEmpty ? item.title : item.section }
        func key(_ item: ProjectWorkItem) -> String {
            let text = name(item)
            if let dot = text.firstIndex(of: "."), let n = Int(text[..<dot]), n > 0 { return "section:\(n)" }
            return text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        var existingPlan = ProjectPlan(); existingPlan.items = existing
        var incomingPlan = ProjectPlan(); incomingPlan.items = incoming
        guard existingPlan.valid, incomingPlan.valid else { return nil }
        // Reject duplicate imported identities rather than invent which occurrence is intended.
        let unique = Set(incoming.map { "\($0.section.utf8.count):\($0.section)\($0.title.utf8.count):\($0.title)|\($0.count)|\($0.isCourse)" })
        guard unique.count == incoming.count else { return nil }
        var output = existing, added = 0, updated = 0, retained = 0, conflicts = 0
        var review: [ProjectCourseMergeRow] = []
        func record(_ key: String, _ outcome: String, _ old: [ProjectWorkItem], _ new: [ProjectWorkItem]) { review.append(.init(key: key, outcome: outcome, existing: old, incoming: new)) }
        func sameIdentity(_ a: ProjectWorkItem, _ b: ProjectWorkItem) -> Bool {
            a.section == b.section && a.title == b.title && a.count == b.count && a.isCourse == b.isCourse
        }
        func mergeProgress(_ old: ProjectWorkItem, _ incoming: ProjectWorkItem) -> ProjectWorkItem? {
            guard sameIdentity(old, incoming), old.minutes == incoming.minutes else { return nil }
            // A reviewed import can add evidence, but not erase a user's allowance or classification.
            if let allowance = incoming.studyAllowance, allowance != (old.studyAllowance ?? -1) { return nil }
            if incoming.completed < old.completed { return old }
            var next = old
            if incoming.completed == old.completed {
                if let exact = incoming.completedMinutes {
                    if let known = old.completedMinutes, known != exact { return nil }
                    next.completedMinutes = exact
                }
                return next
            }
            if let known = old.completedMinutes, incoming.completed < incoming.count {
                guard let exact = incoming.completedMinutes, exact >= known else { return nil }
            }
            next.completed = incoming.completed
            next.completedMinutes = incoming.completedMinutes ?? (incoming.completed == incoming.count && old.completedMinutes != nil ? incoming.minutes : nil)
            return next
        }
        let incomingGroups = Dictionary(grouping: incoming.filter(\.isCourse), by: key)
        for groupKey in incoming.map(key).filter({ incomingGroups[$0] != nil }).reduce(into: [String](), { if !$0.contains($1) { $0.append($1) } }) {
            guard let rows = incomingGroups[groupKey] else { continue }
            let indices = output.indices.filter { output[$0].isCourse && key(output[$0]) == groupKey }
            if indices.isEmpty { output.append(contentsOf: rows); added += rows.count; record(groupKey, "added", [], rows); continue }
            let old = indices.map { output[$0] }
            if old == rows { retained += rows.count; record(groupKey, "retained", old, rows); continue }
            let count = old.reduce(0) { $0 + $1.count }, minutes = old.reduce(0) { $0 + $1.minutes }
            guard count == rows.reduce(0, { $0 + $1.count }), minutes == rows.reduce(0, { $0 + $1.minutes }) else { conflicts += 1; record(groupKey, "conflict", old, rows); continue }
            let before = (updated, conflicts)
            defer { record(groupKey, conflicts > before.1 ? "conflict" : updated > before.0 ? "updated" : "retained", old, rows) }
            if old.count == 1, let i = indices.first, old[0].count > 1, rows.count > 1 {
                if (old[0].studyAllowance == nil || old[0].studyAllowance == -1),
                   old[0].completed == rows.reduce(0, { $0 + $1.completed }),
                   abs(old[0].creditedMinutes - rows.reduce(0, { $0 + $1.creditedMinutes })) < 0.0001 {
                    let replacement = rows.map { row -> ProjectWorkItem in
                        var next = row
                        if next.workKind == nil { next.workKind = old[0].workKind }
                        return next
                    }
                    output.replaceSubrange(i...i, with: replacement); updated += 1
                } else { conflicts += 1 }
            } else if old.count == rows.count {
                var replacements: [(Int, ProjectWorkItem)] = []
                for i in indices {
                    let matches = rows.filter { sameIdentity(output[i], $0) }
                    guard matches.count == 1, old.filter({ sameIdentity(output[i], $0) }).count == 1,
                          let next = mergeProgress(output[i], matches[0]) else { continue }
                    replacements.append((i, next))
                }
                guard replacements.count == indices.count else { conflicts += 1; continue }
                for (i, next) in replacements {
                    if next == output[i] { retained += 1 } else { output[i] = next; updated += 1 }
                }
            } else { conflicts += 1 }
        }
        for row in incoming where !row.isCourse {
            let matches = output.indices.filter { !output[$0].isCourse && output[$0].section == row.section && output[$0].title == row.title }
            let rowKey = "independent:" + key(row), old = matches.map { output[$0] }
            if matches.isEmpty { output.append(row); added += 1; record(rowKey, "added", [], [row]) }
            else if matches.count == 1, let i = matches.first, let next = mergeProgress(output[i], row) {
                if next == output[i] { retained += 1; record(rowKey, "retained", old, [row]) } else { output[i] = next; updated += 1; record(rowKey, "updated", old, [row]) }
            } else { conflicts += 1; record(rowKey, "conflict", old, [row]) }
        }
        var plan = ProjectPlan(); plan.items = output
        guard plan.valid else { return nil }
        return .init(items: output, added: added, updated: updated, retained: retained, conflicts: conflicts, rows: review)
    }
}
