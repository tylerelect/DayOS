import Foundation

/// Read-only analysis of dated records. A calendar-to-task link is evidence of identity;
/// equal-looking titles in unrelated calendars/projects are not.
public enum RecurrenceAnalysis {
    public struct Occurrence: Identifiable, Hashable, Sendable {
        public let id: String
        public let title: String
        public let date: String
        public let time: String?
        public let future: Bool
        public let gapDays: Int?
        public let kind: String
    }
    public struct Candidate: Identifiable, Hashable, Sendable {
        public let id: String
        public let title: String
        public let variations: [String]
        public let context: String
        public let occurrences: [Occurrence]
        public let historicalDays: Int
        public let pattern: String
        public let confidence: String
        public let irregularities: [String]
        public let approximateTime: String?
        public let rule: String?
        public let nextDate: String?
    }
    public struct ActivityGroup: Identifiable, Hashable, Sendable {
        public let id: String
        public let title: String
        public let candidates: [Candidate]
        public let occurrenceCount: Int
    }
    private struct Key: Hashable {
        let title: String, scope: String, basis: String, details: String
    }
    // Stable across import windows and clients; independent of the earliest occurrence ID.
    private static func decisionID(_ key: Key) -> String {
        var hash: UInt64 = 14695981039346656037
        for part in [key.title, key.scope, key.basis, key.details] {
            for byte in (String(part.utf8.count) + ":" + part).utf8 {
                hash = (hash ^ UInt64(byte)) &* 1099511628211
            }
        }
        return "recurrence-review-" + String(hash, radix: 16)
    }
    public static func decision(for candidate: Candidate, records: [Record]) -> String? {
        records.first { $0.id == candidate.id && $0.kind == "setting" && !$0.deleted }?.body
    }
    /// Only a review preference is written, never a task, event or recurrence schedule.
    public static func reviewRecord(for candidate: Candidate, decision: String, records: [Record]) -> Record {
        var r = records.first { $0.id == candidate.id && $0.kind == "setting" } ?? Record(id: candidate.id, kind: "setting", title: "Recurrence review", source: "DayOS recurrence review")
        r.body = decision; r.deleted = false
        return r
    }
    private struct Entry {
        let record: Record, day: Date, instant: Date, time: Int?, basis: String
    }
    private static func normalized(_ title: String) -> String {
        let words = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
        // Only narrow spelling/inflection variants. Never discard subject, numbers or qualifiers.
        let value = words.joined(separator: " ").lowercased()
        return value.replacingOccurrences(of: #"\bwork out\b"#, with: "workout", options: .regularExpression)
            .replacingOccurrences(of: #"\bhome work\b"#, with: "homework", options: .regularExpression)
            .replacingOccurrences(of: #"\bstudying\b"#, with: "study", options: .regularExpression)
    }
    /// Groups display rows by activity title without merging their review identities.
    public static func activityGroups(_ candidates: [Candidate]) -> [ActivityGroup] {
        Dictionary(grouping: candidates, by: { normalized($0.title) })
            .map { key, values in
                let ordered = values.sorted { $0.id < $1.id }
                return ActivityGroup(id: key, title: ordered[0].title, candidates: ordered,
                                     occurrenceCount: Set(ordered.flatMap { $0.occurrences.map(\.id) }).count)
            }
            .sorted {
                func date(_ group: ActivityGroup) -> String? {
                    let occurrences = group.candidates.flatMap(\.occurrences)
                    return occurrences.filter(\.future).map(\.date).min() ?? occurrences.map(\.date).min()
                }
                let left = date($0)
                let right = date($1)
                if left != right { return (left ?? "9999-99-99") < (right ?? "9999-99-99") }
                return $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
    }
    public static func analyze(_ records: [Record], now: Date = Date(), timeZone: TimeZone = .current) -> [Candidate] {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = timeZone
        let today = cal.startOfDay(for: now)
        func parseDay(_ value: String) -> Date? {
            guard value.count == 10, let date = try? Date(value, strategy: Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day().dateSeparator(.dash)), PlannerDates.dayKey(date, calendar: cal) == value else { return nil }
            return cal.startOfDay(for: date)
        }
        func entry(_ r: Record) -> Entry? {
            if let d = PlannerDates.calendarInstant(r.start, calendar: cal) {
                let c = cal.dateComponents([.hour, .minute], from: d)
                return Entry(record: r, day: cal.startOfDay(for: d), instant: d, time: PlannerDates.isAllDay(r, calendar: cal) ? nil : (c.hour ?? 0) * 60 + (c.minute ?? 0), basis: "Scheduled start")
            }
            guard r.kind == "task" else { return nil }
            if let d = parseDay(r.due) { return Entry(record: r, day: d, instant: d, time: nil, basis: "Due date") }
            if let d = r.completedAt.flatMap(PlannerDates.instant), r.done {
                let c = cal.dateComponents([.hour, .minute], from: d)
                return Entry(record: r, day: cal.startOfDay(for: d), instant: d, time: (c.hour ?? 0) * 60 + (c.minute ?? 0), basis: "Recorded completion")
            }
            return nil // Creation/import dates are not occurrence dates.
        }
        let active = records.filter { !$0.deleted && ["event", "task"].contains($0.kind) }
        func isGeneratedSeries(_ record: Record) -> Bool {
            record.id.hasPrefix("recurrence-review-") && record.id.hasSuffix("-series") && record.source == "DayOS recurring series"
        }
        var byID: [String: Record] = [:]
        for r in active { byID[r.id] = r }
        let labels = Dictionary(records.filter { !$0.deleted && ["project", "subject"].contains($0.kind) }.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        var groups: [String: (key: Key, entries: [Entry])] = [:]
        var seen = Set<String>()
        for r in active.sorted(by: { $0.id < $1.id }) {
            guard !isGeneratedSeries(r), seen.insert(r.id).inserted, let e = entry(r) else { continue }
            let name = normalized(r.title); guard !name.isEmpty else { continue }
            if r.kind == "task", r.id.hasPrefix("work-"), let original = byID[String(r.id.dropFirst(5))], original.kind == "event", r.source == "Calendar task · " + original.id,
               normalized(original.title) == name, let event = entry(original), event.instant == e.instant {
                continue // same linked occurrence; rescheduled or renamed tasks remain separate
            }
            let linked = r.parent.flatMap { byID[$0] }.flatMap { isGeneratedSeries($0) ? String($0.id.dropLast("-series".count)) : nil }
            let scope: String
            if r.kind == "event" { scope = "Calendar · " + (r.source.isEmpty ? "Unknown source" : r.source) }
            else {
                let source = r.source.hasPrefix("Calendar task · ") ? "Calendar-derived" : (["Manual", "Web", ""].contains(r.source) ? "DayOS" : r.source)
                scope = "Task · " + source + " · project: " + r.project + " · parent: " + (linked == nil ? (r.parent ?? "") : "")
            }
            let key = Key(title: name, scope: scope, basis: e.basis, details: r.body.trimmingCharacters(in: .whitespacesAndNewlines))
            let id = linked ?? decisionID(key)
            groups[id, default: (key, [])].entries.append(e)
        }
        func gap(_ a: Date, _ b: Date) -> Int { cal.dateComponents([.day], from: a, to: b).day ?? 0 }
        func weekday(_ d: Date) -> Int { cal.component(.weekday, from: d) }
        func dayOfMonth(_ d: Date) -> Int { cal.component(.day, from: d) }
        func add(_ d: Date, _ n: Int) -> Date? { cal.date(byAdding: .day, value: n, to: d) }
        let weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"], codes = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"]
        func clock(_ minutes: Int) -> String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }
        var results: [Candidate] = []
        for (id, group) in groups {
            let key = group.key
            let ordered = group.entries.sorted { $0.instant == $1.instant ? $0.record.id < $1.record.id : $0.instant < $1.instant }
            let allDays = Set(ordered.map(\.day)); guard Set(ordered.map(\.instant)).count >= 2 else { continue }
            let past = ordered.filter { $0.instant <= now && ($0.time != nil || $0.day < today) }
            let days = Array(Set(past.map(\.day))).sorted()
            let count = days.count
            var pattern = "Insufficient historical evidence", confidence = "Low", rule: String? = nil, next: Date? = nil
            var notes: [String] = []
            let futureCount = ordered.count - past.count
            if futureCount > 0 { notes.append("\(futureCount) future or not-yet-elapsed record(s); excluded from confidence.") }
            if allDays.count < ordered.count { notes.append("Multiple records on the same date; counted once per day for confidence.") }
            let minutes = past.compactMap(\.time).sorted()
            let consistentTime = minutes.count >= 2 && minutes.last! - minutes.first! <= 60
            let time = consistentTime ? clock(minutes[minutes.count / 2]) : nil
            if minutes.count >= 2 && !consistentTime { notes.append("Start/completion times vary by more than one hour.") }
            if let first = days.first, let last = days.last, count >= 2 {
                let span = gap(first, last), gaps = zip(days, days.dropFirst()).map { gap($0, $1) }
                let wd = Set(days.map(weekday)), dom = dayOfMonth(first)
                let monthCount = Set(days.map { cal.dateComponents([.year, .month], from: $0) }).count
                let monthsSpan = (cal.component(.year, from: last) - cal.component(.year, from: first)) * 12 + cal.component(.month, from: last) - cal.component(.month, from: first)
                var expected = 0, eligible = false
                var match: (Date) -> Bool = { _ in false }
                if count >= 3 && monthCount == count && days.allSatisfy({ dayOfMonth($0) == dom }) {
                    pattern = "Monthly · day \(dom)"; match = { dayOfMonth($0) == dom }; expected = 0
                    if let monthStart = cal.dateInterval(of: .month, for: first)?.start {
                        for offset in 0...max(0, monthsSpan) {
                            if let month = cal.date(byAdding: .month, value: offset, to: monthStart), let range = cal.range(of: .day, in: .month, for: month), range.contains(dom) { expected += 1 }
                        }
                    }
                    eligible = monthsSpan >= 2; rule = "FREQ=MONTHLY;BYMONTHDAY=\(dom)"
                } else if count >= 3 && gaps.allSatisfy({ $0 == 14 }) {
                    pattern = "Every two weeks · \(weekdays[weekday(first)-1])"; match = { gap(first, $0) % 14 == 0 }; expected = span / 14 + 1; eligible = true; rule = "FREQ=WEEKLY;INTERVAL=2;BYDAY=\(codes[weekday(first)-1])"
                } else if wd.count == 1 && count >= 2 {
                    pattern = "Weekly · \(weekdays[weekday(first)-1])"; match = { weekday($0) == weekday(first) }; expected = span / 7 + 1; eligible = count >= 3; rule = "FREQ=WEEKLY;BYDAY=\(codes[weekday(first)-1])"
                } else if count >= 3 && !wd.isSubset(of: Set(2...6)) && Double(count) / Double(span + 1) >= 0.8 && (gaps.max() ?? 0) <= 2 {
                    pattern = "Daily"; match = { _ in true }; expected = span + 1; eligible = count >= 7 && wd.contains(1) && wd.contains(7); rule = "FREQ=DAILY"
                } else if wd.count >= 2 && wd.count < 7 && count >= 3 {
                    let weekdayOnly = wd.isSubset(of: Set(2...6)) && wd.count >= 4
                    let selected = weekdayOnly ? Set(2...6) : wd
                    pattern = weekdayOnly ? "Weekdays · Mon–Fri" : "Weekly · " + selected.sorted().map { weekdays[$0-1] }.joined(separator: ", ")
                    match = { selected.contains(weekday($0)) }; expected = ((span + 1) / 7) * selected.count + (0..<((span + 1) % 7)).compactMap { add(first, $0) }.filter(match).count
                    eligible = span >= 7 && selected.allSatisfy { w in days.filter { weekday($0) == w }.count >= 2 }
                    rule = "FREQ=WEEKLY;BYDAY=" + selected.sorted().map { codes[$0-1] }.joined(separator: ",")
                } else { pattern = "Irregular or insufficiently repeated" }
                if expected > 0 {
                    let missing = max(0, expected - count)
                    if missing > 0 { notes.append("\(missing) expected date(s) absent within the observed range; imports may be incomplete.") }
                    if eligible && Double(count) / Double(expected) >= 0.85 && (minutes.count < 2 || consistentTime) && allDays.count == ordered.count {
                        confidence = "High"
                        next = (1...370).compactMap { add(today, $0) }.first(where: match)
                        if rule?.contains("INTERVAL=2") == true { notes.append("Anchor the two-week cycle to " + PlannerDates.dayKey(first, calendar: cal) + ".") }
                        if let next, allDays.contains(next) { notes.append("Next expected date is already represented in the available records.") }
                        if futureCount > 0 && ordered.filter({ $0.instant > now }).contains(where: { !match($0.day) }) {
                            confidence = "Low"; notes.append("Future entries disagree with the suggested pattern.")
                        }
                    } else { notes.append("Too few repeated cycles or inconsistent dates/times for a confident rule.") }
                } else { notes.append("No consistent daily, weekly, biweekly or monthly schedule supported.") }
            } else { notes.append("At least two elapsed dates are needed to examine a pattern.") }
            if confidence != "High" { rule = nil; next = nil }
            var previous: Date? = nil
            let occurrences = ordered.map { e in
                let item = Occurrence(id: e.record.id, title: e.record.title, date: PlannerDates.dayKey(e.day, calendar: cal), time: e.time.map(clock), future: e.instant > now || (e.time == nil && e.day == today), gapDays: previous.map { gap($0, e.day) }, kind: e.record.kind)
                previous = e.day; return item
            }
            let title = byID[id + "-series"].flatMap { isGeneratedSeries($0) ? $0.title : nil } ?? ordered.last!.record.title
            let sample = ordered.last!.record
            let context = sample.kind == "event" ? key.scope : "Task · \(sample.source.isEmpty ? "DayOS" : sample.source)" + (sample.project.isEmpty ? "" : " · " + (labels[sample.project] ?? sample.project)) + ((sample.parent ?? "").isEmpty || sample.parent == id + "-series" ? "" : " · separate parent task")
            results.append(Candidate(id: id, title: title, variations: Array(Set(ordered.map { $0.record.title })).sorted(), context: context + " · " + key.basis, occurrences: occurrences, historicalDays: count, pattern: pattern, confidence: confidence, irregularities: notes, approximateTime: time, rule: rule, nextDate: next.map { PlannerDates.dayKey($0, calendar: cal) }))
        }
        return results.sorted { $0.historicalDays == $1.historicalDays ? $0.id < $1.id : $0.historicalDays > $1.historicalDays }
    }
}
