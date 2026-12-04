'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
process.env.TZ = 'America/Detroit';
const source = fs.readFileSync(require('node:path').join(__dirname, '..', 'backend', 'web', 'app.js'), 'utf8');
const dateStart = source.indexOf('function dayKey('), dateEnd = source.indexOf('// Date-only records', dateStart);
const start = source.indexOf('function completionInstant('), end = source.indexOf('// One palette drives', start);
assert.ok(dateStart >= 0 && dateEnd > dateStart && start >= 0 && end > start);
const context = vm.createContext({});
vm.runInContext(source.slice(dateStart, dateEnd) + source.slice(start, end), context);
const task = (id, extra = {}) => ({ id, kind: 'task', ...extra });
const result = context.completionActivity([
    task('older', { done: true, completedAt: '2026-03-08T06:30:00Z' }),
    task('later', { done: true, completedAt: '2026-03-08T23:15:00-04:00' }),
    task('earlier', { done: true, completedAt: '2026-03-08T03:30:00-04:00' }),
    task('undated', { done: true }), task('invalid', { done: true, completedAt: '2026-02-30T10:00:00Z' }),
    task('date-only', { done: true, completedAt: '2026-03-08' }),
    task('overdue', { due: '2026-03-08' }), task('today', { due: '2026-03-09' }),
    task('future', { done: true, completedAt: '2026-03-10T15:00:00Z' }),
    task('deleted', { done: true, deleted: true, completedAt: '2026-03-08T12:00:00Z' }),
    task('purged', { done: true, purged: true, completedAt: '2026-03-08T12:00:00Z' }),
    { id: 'event', kind: 'event', done: true, completedAt: '2026-03-08T12:00:00Z' }
], new Date('2026-03-09T12:00:00-04:00'));
assert.equal(result.total, 9);
assert.equal(result.complete, 7);
assert.equal(result.overdue, 1);
assert.equal(result.undated, 3);
assert.equal(result.days.length, 84);
assert.equal(new Set(result.days).size, 84);
assert.equal(result.days.at(-1), '2026-03-09');
assert.equal(result.days.at(-2), '2026-03-08');
assert.equal(Array.from(result.byDay.get('2026-03-08'), t => t.id).join(','), 'older,earlier,later');
assert.equal(result.byDay.has('2026-03-10'), false);
assert.equal(context.completionInstant('not a date'), null);
assert.match(source.slice(start, end), /activity\.byDay\.get\(date\)/);
assert.match(source.slice(start, end), /el\('h2', 'Completed ' \+ date\)/);
console.log('PASS: completion counts, DST-safe 84-day window, recorded timestamps, ordered details, exclusions and overdue counts');
