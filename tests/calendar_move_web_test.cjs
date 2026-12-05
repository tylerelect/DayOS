'use strict';
// Exercise the actual drop handler without a browser or network. DOM interaction is covered separately.
const fs = require('node:fs'), vm = require('node:vm'), assert = require('node:assert/strict');
const src = fs.readFileSync(require('node:path').join(__dirname, '../backend/web/app.js'), 'utf8');
const records = new Map(), proposals = [], messages = [], queuedIDs = new Set();
const context = vm.createContext({records, queued: id => queuedIDs.has(id), syncStatus: s => messages.push(s),
    taskDialog: (r, postpone, proposed) => proposals.push({r, postpone, proposed}), eventDialog: (r, proposed) => proposals.push({r, proposed})});
for (const [start, end] of [['function validDate(', 'function isAllDay('], ['function isAllDay(', 'function timeLabel('], ['function dropCalendarEvent(', 'function newEvent(']]) {
    const a = src.indexOf(start), b = src.indexOf(end, a + 1); assert(a >= 0 && b > a);
    // Only the two helper functions and the drop handler are required.
    const block = src.slice(a,b);
    vm.runInContext(block, context);
}
vm.runInContext(`function dayKey(d) {return [d.getFullYear(), String(d.getMonth()+1).padStart(2,'0'), String(d.getDate()).padStart(2,'0')].join('-')}
function addDays(d,n) {const result=new Date(d);result.setDate(result.getDate()+n);return result;}`, context);
const task = {id:'t',kind:'task',title:'Scheduled task',start:new Date(2026,11,3,10).toISOString(),end:new Date(2026,11,3,11).toISOString(),due:'2026-12-03',priority:'high',revision:3};
records.set(task.id,task);
const target = {classList:{remove(){},contains(){return false;}},getBoundingClientRect(){return {top:0,height:1440};}};
const drop = (record, override={}) => {
  let prevented = false;
  const e = {clientY:720,dataTransfer:{getData:()=>JSON.stringify({id:record.id,revision:record.revision,start:record.start,end:record.end,allDay:false,sourceDay:'2026-12-03',...override})},preventDefault(){prevented=true;}};
  context.event=e;context.target=target;
  vm.runInContext('dropCalendarEvent(event,new Date(2026,11,4),target)',context);
  assert(prevented);
};
drop(task);assert.equal(proposals.length,1);assert.equal(proposals[0].proposed,true);assert.equal(proposals[0].postpone,false);
assert.equal(proposals[0].r.due,task.due);assert.equal(proposals[0].r.priority,task.priority);
assert.equal(new Date(proposals[0].r.start).getDate(),4);assert.equal(new Date(proposals[0].r.start).getHours(),12);
assert.equal(Date.parse(proposals[0].r.end)-Date.parse(proposals[0].r.start),3600000);
assert.equal(records.get(task.id).start,task.start,'drop must not persist until Save');
drop(task,{revision:2});assert.equal(proposals.length,1);assert(messages.some(m=>m.includes('changed during')));
queuedIDs.add(task.id);drop(task);assert.equal(proposals.length,1);queuedIDs.clear();
records.set(task.id,{...task,deleted:true,purged:true});drop(task);assert.equal(proposals.length,1);
console.log('PASS: scheduled task drop proposal, unchanged deadline and priority, duration, stale/queued/purged rejection');
// Source-only regression (not executed in the handoff session): task editor "Remind me at" submit rule.
{
    const now = +new Date(2026,11,3,10), future = '2026-12-03T11:30', past = '2026-12-03T09:00';
    assert.equal(context.reminderField('', '', now), undefined, 'never set and empty omits the key');
    assert.equal(context.reminderField(future, future, now), undefined, 'unchanged saved reminder is not rewritten');
    assert.equal(context.reminderField(future, '', now), '', 'clearing a shown reminder sends an explicit clear');
    assert.equal(context.reminderField('', future, now), new Date(2026,11,3,11,30).toISOString());
    assert.throws(() => context.reminderField('', past, now), /future/);
    assert.throws(() => context.reminderField('', 'not a date', now), /future/);
    console.log('PASS: reminder time omit, explicit clear, future-only');
}
// Source-only regression (not executed in the handoff session): task editor start change keeps duration, else 30 min.
{
    const a = new Date(2026,11,4,13), b = new Date(2026,11,4,14,30), late = new Date(2026,11,4,23);
    assert.equal(+context.movedEnd(a, b, late), +new Date(2026,11,5,0,30), '1.5 h kept across midnight into the next date');
    assert.equal(+context.movedEnd(null, null, late), +new Date(2026,11,4,23,30), 'unscheduled start defaults to 30 min');
    assert.equal(+context.movedEnd(b, a, late), +new Date(2026,11,4,23,30), 'invalid range defaults to 30 min');
    console.log('PASS: start change keeps duration or 30 min');
}
