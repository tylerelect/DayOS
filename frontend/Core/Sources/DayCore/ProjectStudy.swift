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
        guard let plan = project.projectPlan, plan.enabled, (0...23).contains(startHour), (1...24).contains(endHour), startHour < endHour else { return [] }
        let m = plan.metrics(deadline: project.due, today: now, calendar: calendar)
        let cap = plan.dailyCapacity.flatMap { $0 > 0 ? $0 : nil } ?? m.dailyMinutes ?? 60
        let live = records.filter { !$0.deleted && $0.purged != true && ["task", "event"].contains($0.kind) && !$0.done }
        let reserved = live.filter { $0.project == project.id && $0.source == source }.compactMap { r -> (Date, Date)? in
            guard let a = PlannerDates.instant(r.start), let b = PlannerDates.instant(r.end), b > max(a, now), project.due.isEmpty || PlannerDates.dayKey(a, calendar: calendar) <= project.due else { return nil }; return (max(a,now), b)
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
            var budget = min(left, max(0, cap - reserved.reduce(0) { $0 + max(0, Int(min($1.1,interval.end).timeIntervalSince(max($1.0,interval.start))/60)) }))
            let busy = live.compactMap { r -> (Date,Date)? in
                guard let a = PlannerDates.calendarInstant(r.start, calendar: calendar) else { return nil }
                let b = PlannerDates.calendarInstant(r.end, calendar: calendar) ?? a.addingTimeInterval(Double(max(1,r.estimatedMinutes ?? 60))*60)
                guard a < closing && b > opening else { return nil }; return (a,b)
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
    public static func task(project: Record, slot: ProjectStudySlot) -> Record {
        var r = Record(kind: "task", title: String((project.title + " — Study").prefix(240)), project: project.id, due: PlannerDates.dayKey(slot.start), start: slot.start.ISO8601Format(), end: slot.end.ISO8601Format(), source: source)
        r.profile = project.profile; r.estimatedMinutes = slot.minutes; return r
    }
}

/// Merge a reviewed section-summary import without replacing exact lesson data or
/// reducing existing completion. Conflicting totals stay unchanged for manual review.
public struct ProjectCourseMerge: Sendable {
    public let items: [ProjectWorkItem]
    public let added: Int, updated: Int, retained: Int, conflicts: Int
}
extension ProjectPlan {
    public static func mergeCourseSections(existing: [ProjectWorkItem], incoming: [ProjectWorkItem]) -> ProjectCourseMerge? {
        func name(_ item: ProjectWorkItem) -> String { item.section.isEmpty ? item.title : item.section }
        func key(_ item: ProjectWorkItem) -> String {
            let text = name(item)
            if let dot = text.firstIndex(of: "."), let n = Int(text[..<dot]), n > 0 { return "section:\(n)" }
            return text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        var output = existing, added = 0, updated = 0, retained = 0, conflicts = 0
        for item in incoming {
            let indices = output.indices.filter { key(output[$0]) == key(item) }
            if indices.isEmpty { output.append(item); added += 1; continue }
            let count = indices.reduce(0) { $0 + output[$1].count }, minutes = indices.reduce(0) { $0 + output[$1].minutes }
            guard count == item.count, minutes == item.minutes else { conflicts += 1; continue }
            // A single aggregate can safely take a higher completion count; exact rows
            // must be preserved because the screenshot does not identify completed lessons.
            if indices.count == 1, let i = indices.first, output[i].count > 1, item.completed > output[i].completed {
                output[i].setCompleted(item.completed); updated += 1
            } else { retained += 1 }
        }
        var plan = ProjectPlan(); plan.items = output
        guard plan.valid else { return nil }
        return .init(items: output, added: added, updated: updated, retained: retained, conflicts: conflicts)
    }
}
