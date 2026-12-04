'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');

const source = fs.readFileSync(require('node:path').join(__dirname, '..', 'backend', 'web', 'app.js'), 'utf8');
const start = source.indexOf('async function tickPublishDialog(');
const end = source.indexOf('// Walk the exported active conversation branch', start);
assert.ok(start >= 0 && end > start, 'web TickTick publish flow exists');
const flow = source.slice(start, end);
assert.match(flow, /catch \(e\) \{[\s\S]*?publish\.disabled = true;/, 'failed publish requests disable retry');
assert.match(flow, /TickTick did not confirm the result\.[\s\S]*?will not retry automatically/, 'failed publish explains no automatic retry');
assert.match(flow, /'DayOS-History': history/, 'publish carries the workspace history checkpoint');
console.log('PASS: web TickTick publish fails closed after any failed request');
