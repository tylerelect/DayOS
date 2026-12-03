'use strict';
// Pure, read-only counterpart of DayCore.RecurrenceAnalysis. Local civil-day math
// uses UTC serials for differences so daylight-saving changes never alter day gaps.
function recurrenceDecisionID(parts) {
    let hash = 14695981039346656037n;
    const encoder = new TextEncoder();
    for (const part of parts)
        for (const byte of encoder.encode(encoder.encode(part).length + ':' + part))
            hash = BigInt.asUintN(64, (hash ^ BigInt(byte)) * 1099511628211n);
    return 'recurrence-review-' + hash.toString(16);
}
function analyzeRecurrence(input, now = new Date()) {
    const DAY = 86400000;
    const key = d => `${String(d.getFullYear()).padStart(4, '0')}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
    const serial = d => Date.parse(key(d) + 'T00:00:00Z') / DAY;
    const date = n => new Date(n * DAY);
    const dayKey = n => date(n).toISOString().slice(0, 10);
    const weekday = n => date(n).getUTCDay() + 1;
    const dom = n => date(n).getUTCDate();
    const monthIndex = n => date(n).getUTCFullYear() * 12 + date(n).getUTCMonth();
    const instant = s => typeof s === 'string' && /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$/.test(s) && Number.isFinite(Date.parse(s)) ? new Date(s) : null;
    const clock = n => `${String(Math.floor(n / 60)).padStart(2, '0')}:${String(n % 60).padStart(2, '0')}`;
    const normalize = s => (s || '').normalize('NFD').replace(/\p{M}/gu, '').toLowerCase().match(/[\p{L}\p{N}]+/gu)?.join(' ').replace(/\bwork out\b/g, 'workout').replace(/\bhome work\b/g, 'homework').replace(/\bstudying\b/g, 'study') || '';
    const today = serial(now);
    function entry(r) {
        const fromInstant = (d, basis) => ({ r, day: serial(d), instant: +d, time: d.getHours() * 60 + d.getMinutes(), basis });
        if (r.kind === 'event' && r.allDay === true && /^\d{4}-\d{2}-\d{2}$/.test(r.start)) {
            const day = Date.parse(r.start + 'T00:00:00Z') / DAY;
            if (Number.isFinite(day) && dayKey(day) === r.start)
                return { r, day, instant: +new Date(r.start + 'T00:00:00'), time: null, basis: 'Scheduled start' };
        }
        const start = instant(r.start);
        if (start) {
            const e = fromInstant(start, 'Scheduled start');
            const end = instant(r.end);
            if (r.kind === 'event' && (r.allDay === true || (r.allDay == null && end && end > start && start.getHours() === 0 && start.getMinutes() === 0 && start.getSeconds() === 0 && end.getHours() === 0 && end.getMinutes() === 0 && end.getSeconds() === 0)))
                e.time = null;
            return e;
        }
        if (r.kind !== 'task')
            return null;
        if (typeof r.due === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(r.due)) {
            const d = Date.parse(r.due + 'T00:00:00Z') / DAY;
            if (Number.isFinite(d) && dayKey(d) === r.due)
                return { r, day: d, instant: +new Date(r.due + 'T00:00:00'), time: null, basis: 'Due date' };
        }
        const done = instant(r.completedAt);
        return r.done && done ? fromInstant(done, 'Recorded completion') : null;
    }
    const active = input.filter(r => !r.deleted && ['task', 'event'].includes(r.kind));
    const isGeneratedSeries = r => !!r && r.id.startsWith('recurrence-review-') && r.id.endsWith('-series') && r.source === 'DayOS recurring series';
    const byID = new Map(active.map(r => [r.id, r])), labels = new Map(input.filter(r => !r.deleted && ['project', 'subject'].includes(r.kind)).map(r => [r.id, r.title]));
    const groups = new Map(), seen = new Set();
    const compare = (a, b) => a < b ? -1 : a > b ? 1 : 0;
    for (const r of active.slice().sort((a, b) => compare(a.id, b.id))) {
        if (isGeneratedSeries(r) || seen.has(r.id))
            continue;
        seen.add(r.id);
        const e = entry(r), name = normalize(r.title);
        if (!e || !name)
            continue;
        const original = r.kind === 'task' && r.id.startsWith('work-') ? byID.get(r.id.slice(5)) : null;
        if (original?.kind === 'event' && r.source === 'Calendar task · ' + original.id && normalize(original.title) === name && entry(original)?.instant === e.instant)
            continue;
        const source = (r.source || '').startsWith('Calendar task · ') ? 'Calendar-derived' : ['Manual', 'Web', ''].includes(r.source || '') ? 'DayOS' : r.source;
        const linked = isGeneratedSeries(byID.get(r.parent)) ? r.parent.slice(0,-'-series'.length) : null;
        const scope = r.kind === 'event' ? 'Calendar · ' + (r.source || 'Unknown source') : 'Task · ' + source + ' · project: ' + (r.project || '') + ' · parent: ' + (linked ? '' : r.parent || '');
        const parts = [name, scope, e.basis, (r.body || '').trim()], groupKey = linked || recurrenceDecisionID(parts);
        if (!groups.has(groupKey))
            groups.set(groupKey, { scope, basis: e.basis, entries: [] });
        groups.get(groupKey).entries.push(e);
    }
    const weekdays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'], codes = ['SU', 'MO', 'TU', 'WE', 'TH', 'FR', 'SA'];
    const results = [];
    for (const [id, { scope, basis, entries }] of groups) {
        const ordered = entries.sort((a, b) => a.instant - b.instant || compare(a.r.id, b.r.id));
        const allDays = new Set(ordered.map(e => e.day));
        if (new Set(ordered.map(e => e.instant)).size < 2)
            continue;
        const past = ordered.filter(e => e.instant <= +now && (e.time !== null || e.day < today));
        const days = [...new Set(past.map(e => e.day))].sort((a, b) => a - b), count = days.length;
        let pattern = 'Insufficient historical evidence', confidence = 'Low', rule = null, next = null;
        const irregularities = [], futureCount = ordered.length - past.length;
        if (futureCount)
            irregularities.push(`${futureCount} future or not-yet-elapsed record(s); excluded from confidence.`);
        if (allDays.size < ordered.length)
            irregularities.push('Multiple records on the same date; counted once per day for confidence.');
        const minutes = past.flatMap(e => e.time === null ? [] : [e.time]).sort((a, b) => a - b), consistentTime = minutes.length >= 2 && minutes.at(-1) - minutes[0] <= 60;
        const approximateTime = consistentTime ? clock(minutes[Math.floor(minutes.length / 2)]) : null;
        if (minutes.length >= 2 && !consistentTime)
            irregularities.push('Start/completion times vary by more than one hour.');
        if (count >= 2) {
            const first = days[0], last = days.at(-1), span = last - first, gaps = days.slice(1).map((d, i) => d - days[i]), wd = new Set(days.map(weekday)), monthCount = new Set(days.map(monthIndex)).size, monthsSpan = monthIndex(last) - monthIndex(first), day = dom(first);
            let expected = 0, eligible = false, match = () => false;
            if (count >= 3 && monthCount === count && days.every(d => dom(d) === day)) {
                pattern = `Monthly · day ${day}`;
                match = d => dom(d) === day;
                for (let offset = 0; offset <= monthsSpan; offset++) {
                    const m = monthIndex(first) + offset;
                    const y = Math.floor(m / 12), month = m % 12;
                    const lastDay = new Date(0);
                    lastDay.setUTCFullYear(y, month + 1, 0);
                    if (lastDay.getUTCDate() >= day)
                        expected++;
                }
                eligible = monthsSpan >= 2;
                rule = `FREQ=MONTHLY;BYMONTHDAY=${day}`;
            }
            else if (count >= 3 && gaps.every(g => g === 14)) {
                pattern = 'Every two weeks · ' + weekdays[weekday(first) - 1];
                match = d => (d - first) % 14 === 0;
                expected = Math.floor(span / 14) + 1;
                eligible = true;
                rule = 'FREQ=WEEKLY;INTERVAL=2;BYDAY=' + codes[weekday(first) - 1];
            }
            else if (wd.size === 1) {
                pattern = 'Weekly · ' + weekdays[weekday(first) - 1];
                match = d => weekday(d) === weekday(first);
                expected = Math.floor(span / 7) + 1;
                eligible = count >= 3;
                rule = 'FREQ=WEEKLY;BYDAY=' + codes[weekday(first) - 1];
            }
            else if (count >= 3 && ![...wd].every(w => w >= 2 && w <= 6) && count / (span + 1) >= .8 && gaps.every(g => g <= 2)) {
                pattern = 'Daily';
                match = () => true;
                expected = span + 1;
                eligible = count >= 7 && wd.has(1) && wd.has(7);
                rule = 'FREQ=DAILY';
            }
            else if (wd.size >= 2 && wd.size < 7 && count >= 3) {
                const weekdayOnly = wd.size >= 4 && [...wd].every(w => w >= 2 && w <= 6), selected = weekdayOnly ? [2, 3, 4, 5, 6] : [...wd].sort((a, b) => a - b);
                pattern = weekdayOnly ? 'Weekdays · Mon–Fri' : 'Weekly · ' + selected.map(w => weekdays[w - 1]).join(', ');
                match = d => selected.includes(weekday(d));
                expected = Math.floor((span + 1) / 7) * selected.length;
                for (let i = 0; i < (span + 1) % 7; i++)
                    if (match(first + i))
                        expected++;
                eligible = span >= 7 && selected.every(w => days.filter(d => weekday(d) === w).length >= 2);
                rule = 'FREQ=WEEKLY;BYDAY=' + selected.map(w => codes[w - 1]).join(',');
            }
            else
                pattern = 'Irregular or insufficiently repeated';
            if (expected > 0) {
                const missing = Math.max(0, expected - count);
                if (missing)
                    irregularities.push(`${missing} expected date(s) absent within the observed range; imports may be incomplete.`);
                if (eligible && count / expected >= .85 && (minutes.length < 2 || consistentTime) && allDays.size === ordered.length) {
                    confidence = 'High';
                    for (let n = today + 1; n <= today + 370; n++) {
                        if (match(n)) {
                            next = n;
                            break;
                        }
                    }
                    if (rule?.includes('INTERVAL=2'))
                        irregularities.push('Anchor the two-week cycle to ' + dayKey(first) + '.');
                    if (next !== null && allDays.has(next))
                        irregularities.push('Next expected date is already represented in the available records.');
                    if (futureCount && ordered.some(e => e.instant > +now && !match(e.day))) {
                        confidence = 'Low';
                        irregularities.push('Future entries disagree with the suggested pattern.');
                    }
                }
                else
                    irregularities.push('Too few repeated cycles or inconsistent dates/times for a confident rule.');
            }
            else
                irregularities.push('No consistent daily, weekly, biweekly or monthly schedule supported.');
        }
        else
            irregularities.push('At least two elapsed dates are needed to examine a pattern.');
        if (confidence !== 'High') {
            rule = null;
            next = null;
        }
        const sample = ordered.at(-1).r, context = sample.kind === 'event' ? scope : 'Task · ' + (sample.source || 'DayOS') + (sample.project ? ' · ' + (labels.get(sample.project) || sample.project) : '') + (sample.parent && sample.parent !== id+'-series' ? ' · separate parent task' : '');
        const occurrences = ordered.map((e, i) => ({ id: e.r.id, title: e.r.title, date: dayKey(e.day), time: e.time === null ? null : clock(e.time), future: e.instant > +now || (e.time === null && e.day === today), gapDays: i ? e.day - ordered[i - 1].day : null, kind: e.r.kind }));
        results.push({ id, title: isGeneratedSeries(byID.get(id+'-series')) ? byID.get(id+'-series').title : sample.title, variations: [...new Set(ordered.map(e => e.r.title))].sort(compare), context: context + ' · ' + basis, occurrences, historicalDays: count, pattern, confidence, irregularities, approximateTime, rule, nextDate: next === null ? null : dayKey(next) });
    }
    return results.sort((a, b) => b.historicalDays - a.historicalDays || compare(a.id, b.id));
}
if (typeof module !== 'undefined' && module.exports)
    module.exports = { analyzeRecurrence };
