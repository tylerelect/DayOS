import Foundation

public struct ProjectWorkItem: Codable, Equatable, Sendable {
    public var section: String
    public var title: String
    public var count: Int
    public var completed: Int
    public var minutes: Int
    public var completedMinutes: Int?
    public init(section: String, title: String, count: Int, completed: Int, minutes: Int, completedMinutes: Int? = nil) {
        self.section = section; self.title = title; self.count = count; self.completed = completed; self.minutes = minutes; self.completedMinutes = completedMinutes
    }
    public var creditedMinutes: Double {
        if completed == 0 { return 0 }; if completed == count { return Double(minutes) }
        return completedMinutes.map(Double.init) ?? Double(minutes) * Double(completed) / Double(max(1, count))
    }
    public mutating func setCompleted(_ value: Int) {
        if value != completed { completed = min(count, max(0, value)); completedMinutes = nil }
    }
}
public struct ProjectStudyEntry: Codable, Equatable, Sendable {
    public var date: String
    public var actual: Int
    public var earned: Int
    public init(date: String, actual: Int, earned: Int) { self.date = date; self.actual = actual; self.earned = earned }
}
public struct ProjectPlan: Codable, Equatable, Sendable {
    public var enabled = true
    public var extraMinutes = 30
    public var extraPerLesson = false
    public var speedPercent = 100
    /// First N days of the week, starting Monday (7 includes Sunday).
    public var studyDays = 5
    /// Monday is bit 0; Sunday is bit 6. Missing preserves the legacy first-N rule.
    public var weekdayMask: Int?
    public var dailyCapacity: Int?
    public var effectiveMask: Int { weekdayMask ?? ((1 << min(7, max(1, studyDays))) - 1) }
    public var weekdayNames: String { ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"].enumerated().filter { effectiveMask & (1 << $0.offset) != 0 }.map(\.element).joined(separator: ", ") }
    public mutating func toggleWeekday(_ day: Int) {
        guard (0..<7).contains(day) else { return }
        let next = effectiveMask ^ (1 << day)
        guard next != 0 else { return }
        weekdayMask = next; studyDays = next.nonzeroBitCount
    }
    public var history: [ProjectStudyEntry]?
    public var items: [ProjectWorkItem] = []
    public init() {}
    public var valid: Bool {
        Self.validHistory(history ?? []) && (0...1440).contains(extraMinutes) && (50...300).contains(speedPercent) && (1...7).contains(studyDays) && (weekdayMask.map { (1...127).contains($0) && $0.nonzeroBitCount == studyDays } ?? true) && (dailyCapacity.map { (0...1440).contains($0) } ?? true) && items.count <= 500 && items.allSatisfy { r in
            !r.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && r.title.utf8.count <= 500 && r.section.utf8.count <= 500 && !(r.title+r.section).contains(where: { $0 == "\t" || $0.isNewline }) && (1...10000).contains(r.count) && (0...r.count).contains(r.completed) && (0...525600).contains(r.minutes) && (r.completedMinutes.map { (0...r.minutes).contains($0) && (r.completed != 0 || $0 == 0) && (r.completed != r.count || $0 == r.minutes) } ?? true)
        } && items.reduce(0) { $0 + $1.count } <= 100000 && items.reduce(0) { $0 + $1.minutes } <= 525600
    }
    public var tsv: String {
        items.map { [$0.section, $0.title, String($0.count), String($0.completed), String($0.minutes), $0.completedMinutes.map(String.init) ?? ""].joined(separator: "\t") }.joined(separator: "\n")
    }
    /// Import is a replacement draft, not an automatic merge. Blank lines ignored.
    public static func parse(_ text: String) -> [ProjectWorkItem]? {
        guard text.utf8.count <= 600000 else { return nil }
        var result: [ProjectWorkItem] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let c = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            if c == ["Section", "Title", "Count", "Completed", "Minutes", "Completed minutes"] { continue }
            guard (5...6).contains(c.count), let count = Int(c[2]), let done = Int(c[3]), let minutes = Int(c[4]) else { return nil }
            let known = c.count == 6 && !c[5].isEmpty ? Int(c[5]) : nil
            if c.count == 6 && !c[5].isEmpty && known == nil { return nil }
            result.append(.init(section: c[0], title: c[1], count: count, completed: done, minutes: minutes, completedMinutes: known))
        }
        var plan = ProjectPlan(); plan.items = result
        return plan.valid ? result : nil
    }
    /// Recognized Udemy section summaries, not inferred lesson details. Incomplete headers
    /// are counted so the user can check cropped screenshots before saving a replacement.
    public static func sectionSummaries(_ text: String) -> (items: [ProjectWorkItem], skipped: Int)? {
        guard text.utf8.count <= 200000 else { return nil }
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let header = /(?i)^Section\s+(\d{1,4}):\s*(.+)$/
        let details = /^(\d+)\s*\/\s*(\d+)\s*\|\s*(?:(\d+)\s*hr\s*)?(?:(\d+)\s*min)?$/
        var rows: [Int: ProjectWorkItem] = [:], skipped = 0
        for (i, line) in lines.enumerated() {
            guard let h = line.wholeMatch(of: header), let number = Int(h.1), number > 0 else { continue }
            guard i+1 < lines.count, let d = lines[i+1].wholeMatch(of: details), d.3 != nil || d.4 != nil,
                  let done = Int(d.1), let count = Int(d.2), let hours = Int(d.3 ?? "0"), let mins = Int(d.4 ?? "0"), hours <= 8760, mins <= 525600 else { skipped += 1; continue }
            let title = String(h.2), group = String(format: "%02d. ", number) + title
            let item = ProjectWorkItem(section: group, title: title, count: count, completed: done, minutes: hours*60+mins)
            if let old = rows[number], old != item { return nil }
            rows[number] = item
        }
        var plan = ProjectPlan(); plan.items = rows.keys.sorted().compactMap { rows[$0] }
        return !plan.items.isEmpty && plan.valid ? (plan.items, skipped) : nil
    }
    public var reviewDescription: String {
        "\(enabled ? "Enabled" : "Disabled"), \(extraMinutes) min per \(extraPerLesson ? "item" : "section"), \(speedPercent)% speed, \(weekdayNames), \(dailyCapacity ?? 0) min daily capacity\n" + tsv + "\nStudy history:\n" + historyTSV
    }
    public func metrics(deadline: String, today: Date = Date(), calendar: Calendar = .current) -> ProjectMetrics {
        let count = items.reduce(0) { $0 + $1.count }, done = items.reduce(0) { $0 + $1.completed }
        let runtime = items.reduce(0) { $0 + $1.minutes }, credited = items.reduce(0.0) { $0 + $1.creditedMinutes }
        let groups = Dictionary(grouping: items) { $0.section.isEmpty ? $0.title : $0.section }
        let extraTotal = Double(extraMinutes) * Double(extraPerLesson ? count : groups.count)
        let extraLeft = Double(extraMinutes) * Double(extraPerLesson ? count-done : groups.values.filter { $0.contains { $0.completed < $0.count } }.count)
        let rate = Double(max(1, speedPercent)) / 100
        let total = Double(runtime)/rate + extraTotal, left = max(0, (Double(runtime)-credited)/rate + extraLeft)
        var days = 0
        if let end = PlannerDates.calendarInstant(deadline, calendar: calendar), deadline.count == 10 {
            let start = calendar.startOfDay(for: today)
            if let span = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: end)).day, span >= 0 {
                let n = span + 1
                days = n / 7 * effectiveMask.nonzeroBitCount
                for i in 0..<(n % 7) {
                    if let d = calendar.date(byAdding: .day, value: i, to: start), effectiveMask & (1 << ((calendar.component(.weekday, from: d)+5)%7)) != 0 { days += 1 }
                }
            }
        }
        let capacity = dailyCapacity ?? 0
        let needed = capacity > 0 ? Int(ceil(left / Double(capacity))) : nil
        var forecast: Date? = nil
        if let needed, needed > 0, needed <= 36500, effectiveMask > 0 {
            let weeks = (needed-1) / effectiveMask.nonzeroBitCount
            var remaining = (needed-1) % effectiveMask.nonzeroBitCount + 1
            if let base = calendar.date(byAdding: .day, value: weeks*7, to: calendar.startOfDay(for: today)) {
                for offset in 0..<7 {
                    guard let day = calendar.date(byAdding: .day, value: offset, to: base) else { continue }
                    if effectiveMask & (1 << ((calendar.component(.weekday, from: day)+5)%7)) != 0 { remaining -= 1; if remaining == 0 { forecast = day; break } }
                }
            }
        }
        return .init(count: count, completed: done, totalMinutes: total, remainingMinutes: left, days: days, fraction: total > 0 ? max(0, min(1, 1-left/total)) : (count > 0 ? Double(done)/Double(count) : 0), estimated: items.contains { $0.completed > 0 && $0.completed < $0.count && $0.completedMinutes == nil }, requiredStudyDays: needed, forecast: forecast, shortfall: capacity > 0 && !deadline.isEmpty ? max(0, left-Double(capacity)*Double(days)) : nil)
    }
}
public struct ProjectMetrics: Sendable {
    public let count: Int, completed: Int
    public let totalMinutes: Double, remainingMinutes: Double
    public let days: Int
    public let fraction: Double
    public let estimated: Bool
    public let requiredStudyDays: Int?
    public let forecast: Date?
    public let shortfall: Double?
    public var dailyMinutes: Int? { days > 0 ? Int(ceil(remainingMinutes/Double(days))) : nil }
    public var percent: Int { Int((fraction*100).rounded()) }
    public var summary: String { "\(completed)/\(count) items · \(Self.duration(remainingMinutes)) left" + (estimated ? " (estimated)" : "") }
    public static func duration(_ minutes: Double) -> String { let n = Int(ceil(max(0, minutes))); return "\(n/60)h \(n%60)m" }
}
