'use strict';
const assert=require('node:assert/strict');
process.env.TZ='America/Detroit';
const {analyzeRecurrence}=require('../backend/web/recurrence.js');
const now=new Date('2026-12-02T21:15:00Z');
const events=(days,title='Exercise',source='Calendar: Personal')=>days.map((d,i)=>({id:`${source}-${i}-${title}`,kind:'event',title,start:d+'T08:45:00-05:00',source}));
const a=rows=>analyzeRecurrence(rows,now);
const screen=a(events(['2026-11-26','2026-11-27','2026-11-30','2026-12-01','2026-12-02','2026-12-03'],'💪 Exercise'))[0];
assert.equal(screen.pattern,'Weekdays · Mon–Fri');assert.equal(screen.historicalDays,5);assert.equal(screen.rule,null);assert.equal(screen.approximateTime,'08:45');assert.deepEqual(screen.occurrences.map(o=>o.gapDays),[null,1,3,1,1,1]);assert.equal(screen.occurrences.at(-1).future,true);
const weekdays=events(['2026-11-16','2026-11-17','2026-11-18','2026-11-19','2026-11-20','2026-11-23','2026-11-24','2026-11-25','2026-11-26','2026-11-27','2026-11-30','2026-12-01','2026-12-02','2026-12-03'],'Workout');weekdays[1].title='💪 Work out';
const snapshot=JSON.stringify(weekdays),c=a(weekdays)[0];assert.equal(JSON.stringify(weekdays),snapshot);assert.equal(c.rule,'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR');assert.equal(c.nextDate,'2026-12-03');assert.equal(c.variations.length,2);assert.equal(c.historicalDays,13);
for(const [days,rule,next] of [
[['2026-11-09','2026-11-16','2026-11-23','2026-11-30'],'FREQ=WEEKLY;BYDAY=MO','2026-12-07'],
[['2026-09-15','2026-10-15','2026-11-15'],'FREQ=MONTHLY;BYMONTHDAY=15','2026-12-15'],
[['2026-11-02','2026-11-16','2026-11-30'],'FREQ=WEEKLY;INTERVAL=2;BYDAY=MO','2026-12-14'],
[['2026-11-26','2026-11-27','2026-11-28','2026-11-29','2026-11-30','2026-12-01','2026-12-02'],'FREQ=DAILY','2026-12-03']]){const p=a(events(days))[0];assert.equal(p.rule,rule);assert.equal(p.nextDate,next);}
assert.equal(a(events(['2026-11-26'])).length,0);
assert.equal(a(events(['2026-12-03','2026-12-04','2026-12-07']))[0].rule,null);
const e=events(['2026-11-16','2026-11-23','2026-11-30']);const linked={...e[0],id:'work-'+e[0].id,kind:'task',source:'Calendar task · '+e[0].id};
const due=['2026-11-16','2026-11-23','2026-11-30'].map((d,i)=>({id:'due'+i,kind:'task',title:'Homework',project:'CS',due:d,source:'Manual'}));
const grouped=a([...e,linked,...due,{...due[0],id:'math',project:'Math'},{...due[0],id:'deleted',deleted:true}]);assert.equal(grouped.length,2);assert(grouped.every(x=>x.occurrences.length===3));assert.equal(grouped.find(x=>x.title==='Homework').approximateTime,null);
const irregular=events(['2026-11-02','2026-11-16','2026-11-23'],'Study Java');irregular[1].start='2026-11-16T13:00:00-05:00';assert.equal(a(irregular)[0].rule,null);assert.equal(a(irregular)[0].approximateTime,null);
const separate=a([...irregular,...events(['2026-11-02','2026-11-09'],'Study Java','School'),...events(['2026-11-02','2026-11-09'],'Study Java 2')]);assert.equal(separate.length,3);
const dst=['2026-10-25T08:45:00-04:00','2026-11-01T08:45:00-05:00','2026-11-08T08:45:00-05:00'].map((start,i)=>({id:'dst'+i,title:'Exercise',kind:'event',start}));assert.deepEqual(a(dst)[0].occurrences.map(o=>o.gapDays),[null,7,7]);assert.equal(a(dst)[0].approximateTime,'08:45');
const completions=['2026-11-16','2026-11-23','2026-11-30'].map((d,i)=>({id:'done'+i,title:'Laundry',kind:'task',done:true,completedAt:d+'T15:00:00Z'}));assert.equal(a([...completions,{id:'undated',kind:'task',title:'Laundry',created:'2026-11-29T15:00:00Z'}])[0].historicalDays,3);
console.log('PASS: browser recurrence screenshot, weekday/daily/weekly/monthly/biweekly, future-only, deduplication, scope separation, date-only, DST, completion fallback, read-only');

const stable=a(events(['2026-11-16','2026-11-23','2026-11-30']))[0];assert.equal(stable.id,'recurrence-review-82a77270a41ba93a');assert.equal(a(events(['2026-11-23','2026-11-30']))[0].id,stable.id);
const differentDetails={...e[0],id:'different-details',body:'Different details'};assert.equal(a([...e,differentDetails])[0].occurrences.length,3);
const sameDay=[{...e[0],id:'same-day-1'},{...e[0],id:'same-day-2'}];assert.equal(a(sameDay).length,0);sameDay[1].start='2026-11-16T18:00:00-05:00';assert.equal(a(sameDay)[0].rule,null);
console.log('PASS: stable cross-platform review ID, distinct details, same-day detection');
