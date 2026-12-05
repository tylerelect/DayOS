'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const root=path.join(__dirname,'..');const ctx=vm.createContext({TextEncoder});vm.runInContext(fs.readFileSync(path.join(root,'backend/web/project-planning.js'),'utf8'),ctx);
const plan=ctx.newProjectPlan();plan.enabled=true;plan.items=ctx.parseProjectTSV('A\tLesson 1\t1\t1\t20\t\nA\tLesson 2\t1\t0\t40\t\nB\tModule\t2\t1\t60\t20');
const m=ctx.projectMetrics(plan,'2026-12-07','2026-12-03');assert.equal(m.count,4);assert.equal(m.completed,2);assert.equal(m.days,3);assert.equal(m.total,180);assert.equal(m.remaining,140);assert.equal(m.daily,47);assert.equal(m.estimated,false);
assert.equal(ctx.projectMetrics(plan,'2026-12-02','2026-12-03').daily,null);assert.equal(ctx.projectDayNumber('2026-02-30'),null);assert.throws(()=>ctx.parseProjectTSV('A\tBad\t2\t3\t60'));assert.throws(()=>ctx.parseProjectTSV('A\tBad\t2\t1\t60\t61'));
const ccna=ctx.parseProjectTSV(fs.readFileSync(path.join(root,'docs/examples/ccna-course.tsv'),'utf8'));const c=ctx.projectMetrics({...plan,items:ccna},'2027-02-12','2026-12-03');assert.equal(c.count,334);assert.equal(c.completed,22);assert.equal(c.total,3774);assert.equal(c.remaining,3568);assert.equal(c.estimated,false);assert.equal(ccna.length,47);assert.equal(ctx.projectTSV(ctx.parseProjectTSV(ctx.projectTSV(ccna))),ctx.projectTSV(ccna));
console.log('Project plan calculations, validation and CCNA curriculum passed');

const custom={...plan,extraMinutes:0,studyDays:3,weekdayMask:37,dailyCapacity:60,items:ctx.parseProjectTSV('A\tCourse\t1\t0\t140')};
assert.equal(ctx.validProjectPlan(custom),true);
const forecast=ctx.projectMetrics(custom,'2026-12-07','2026-12-03');assert.equal(forecast.days,2);assert.equal(forecast.daily,70);assert.equal(forecast.shortfall,20);assert.equal(forecast.forecast,'2026-12-09');assert.equal(ctx.validProjectPlan({...custom,weekdayMask:0}),false);assert.equal(ctx.validProjectPlan({...custom,studyDays:5}),false);assert.equal(ctx.validProjectPlan({...custom,dailyCapacity:1441}),false);

const screenshot='Section 8: Subnetting\n0 / 16 | 1hr 37min\nSection 1: Welcome\n7 / 7 | 29min\nSection 9: Cropped';const imported=ctx.parseCourseSummaries(screenshot);assert.equal(imported.items.length,2);assert.equal(imported.items[0].minutes,29);assert.equal(imported.items[1].minutes,97);assert.equal(imported.skipped,1);assert.throws(()=>ctx.parseCourseSummaries(screenshot+'\nSection 8: Subnetting\n1 / 16 | 97min'));assert.throws(()=>ctx.parseCourseSummaries('Section 2: Bad\n2 / 1 | 2min'));
const logs=ctx.parseProjectHistory('2026-12-02\t60\t30\n2026-12-03\t30\t30');assert.equal(logs.length,2);assert.throws(()=>ctx.parseProjectHistory('2026-12-03\t10\t0\n2026-12-03\t20\t0'));assert.throws(()=>ctx.parseProjectHistory('2026-02-30\t10\t0'));
const historyPlan={...plan,extraMinutes:0,items:ctx.parseProjectTSV('A\tCourse\t1\t0\t120'),history:logs};const hs=ctx.projectStudyHistory(historyPlan,'','2026-12-03');assert.equal(hs.actual,90);assert.equal(hs.earned,60);assert.equal(hs.forecast,'2026-12-07');
const original=ctx.parseProjectTSV('04. IOS\tA\t1\t1\t20\n04. IOS\tB\t1\t0\t40\n05. Transport\tTransport\t2\t0\t60');const incoming=ctx.parseProjectTSV('04. IOS\tIOS\t2\t2\t60\n05. Transport\tTransport\t2\t1\t60\n06. New\tNew\t1\t0\t30');const merged=ctx.mergeProjectCourseSections(original,incoming);assert.equal(merged.items[1].completed,0);assert.equal(merged.items[2].completed,1);assert.equal(merged.added,1);assert.equal(merged.updated,1);
const scheduleProject={id:'course',due:'2026-12-04',projectPlan:{...historyPlan,dailyCapacity:90,items:ctx.parseProjectTSV('A\tCourse\t1\t0\t180')}};
const now=new Date(2026,11,3,0,0,0),at=(hour,minute=0)=>new Date(2026,11,3,hour,minute).toISOString();const busy={kind:'event',start:at(9,30),end:at(10)},allDay={kind:'event',allDay:true,start:'2026-12-04',end:'2026-12-05'};const slots=ctx.projectStudySlots(scheduleProject,[busy,allDay],now,9,12);assert.deepEqual(Array.from(slots,s=>s.minutes),[30,60]);assert.equal(slots[0].start,+new Date(at(9)));assert.equal(slots[1].start,+new Date(at(10)));
const reserved={kind:'task',project:'course',source:'DayOS project study',start:at(9),end:at(9,30)};assert.deepEqual(Array.from(ctx.projectStudySlots(scheduleProject,[busy,allDay,reserved],now,9,12),s=>s.minutes),[60]);
console.log('Study history, calendar allocation, and safe course merge passed');

// Source-only regression: proposed interval, not original work time; title is not identity.
{
    const records=[{id:'exercise-a',kind:'event',title:'Exercise',start:'2026-12-04T13:45:00Z',end:'2026-12-04T14:15:00Z'},{id:'exercise-b',kind:'event',title:'Exercise',start:'2026-12-04T15:00:00Z',end:'2026-12-04T16:00:00Z'},{id:'fallback',kind:'task',start:'2026-12-04T16:00:00Z',estimatedMinutes:30},{id:'invalid',kind:'task',start:'2026-12-04T13:00:00Z',end:'bad'}];
    const at=s=>Date.parse('2026-12-04T'+s+':00Z');
    const ids=(a,b)=>Array.from(ctx.proposedOverlaps(records,'other',at(a),at(b)),x=>x.record.id);
    assert.deepEqual(ids('13:30','14:00'),['exercise-a']);
    assert.deepEqual(ids('15:00','15:30'),['exercise-b']);
    assert.deepEqual(ids('14:15','14:45'),[]);
    assert.deepEqual(ids('16:15','16:20'),['fallback']);
}

// Source-only regression: reviewed merge rows and overlap review wording.
{
    const original=ctx.parseProjectTSV('04. IOS\tA\t1\t1\t20\n04. IOS\tB\t1\t0\t40\n05. Transport\tTransport\t2\t0\t60');
    const incoming=ctx.parseProjectTSV('04. IOS\tIOS\t2\t2\t60\n05. Transport\tTransport\t2\t1\t60\n06. New\tNew\t1\t0\t30');
    const m=ctx.mergeProjectCourseSections(original,incoming);
    assert.deepEqual(Array.from(m.rows,r=>[r.key,r.outcome]),[['section:4','conflict'],['section:5','updated'],['section:6','added']]);
    assert.deepEqual(JSON.parse(JSON.stringify(m.items.slice(0,2))),JSON.parse(JSON.stringify(original.slice(0,2))));
    assert.equal(m.rows[0].existing.length,2);assert.equal(m.rows[0].incoming.length,1);
    const again=ctx.mergeProjectCourseSections(m.items,m.items);
    assert.ok(again.rows.every(r=>r.outcome==='retained'));assert.equal(ctx.projectTSV(again.items),ctx.projectTSV(m.items));
    const b=Date.parse('2026-12-04T14:00:00Z');
    const line=ctx.overlapLine({record:{id:'abcdefghijkl',title:'Exercise',kind:'event',source:'Manual'},start:Date.parse('2026-12-04T13:45:00Z'),end:Date.parse('2026-12-04T14:15:00Z'),intersection:Date.parse('2026-12-04T13:45:00Z')},b);
    for(const part of ['Exercise','event','Unassigned','Manual','abcdefgh',new Date(b).toLocaleString()])assert.ok(line.includes(part),part);
    assert.ok(!line.includes('abcdefghi'));
}
console.log('Reviewed merge rows and overlap review lines passed');
