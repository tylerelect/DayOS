'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const source = fs.readFileSync(path.join(__dirname, '..', 'backend', 'web', 'app.js'), 'utf8');
const start = source.indexOf('function projectPickerRows('), end = source.indexOf('function deleteControl(', start);
assert.ok(start >= 0 && end > start);
const ctx = vm.createContext({}); vm.runInContext(source.slice(start, end), ctx);
const rows = [
    { id: 'project-123456', kind: 'project', title: 'Java', source: 'Web' },
    { id: 'subject-654321', kind: 'subject', title: 'Java', source: 'Web' },
    { id: 'deleted', kind: 'project', title: 'Deleted', deleted: true },
    { id: 'purged', kind: 'project', title: 'Purged', purged: true },
    { id: 'task', kind: 'task', title: 'Study', project: 'project-123456' },
    { id: 'event', kind: 'event', title: 'Class', project: 'project-123456' },
    { id: 'source', kind: 'source', title: 'Notes', project: 'project-123456' },
    { id: 'other', kind: 'source', title: 'Other', project: 'subject-654321' },
    { id: 'deleted-task', kind: 'task', title: 'Deleted', project: 'project-123456', deleted: true },
    { id: 'setting', kind: 'setting', title: 'Hidden', project: 'project-123456' }
];
const options = ctx.projectPickerRows(rows, 'missing');
assert.equal(options.length, 4);
assert.equal(options[0].id, '');
assert.ok(options.some(p => p.id === 'project-123456' && p.label.includes('123456')));
assert.ok(options.some(p => p.id === 'subject-654321' && p.label.includes('654321')));
assert.ok(options.some(p => p.id === 'missing' && p.label === 'Existing project (unavailable)'));
assert.equal(Array.from(ctx.linkedProjectRecords(rows, 'project-123456'), r => r.id).join(','), 'event,source,task');
assert.equal(Array.from(ctx.linkedProjectRecords(rows, 'subject-654321'), r => r.id).join(','), 'other');
assert.match(source, /linkedRecordsDisclosure\(subject\)/);
assert.match(source, /populateProjectPicker\(project, r\.project\)/);
console.log('PASS: stable project/subject IDs, duplicate titles, missing links, linked record filters and shared pickers');
