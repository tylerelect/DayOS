'use strict';
// Pure, local project calculations. No AI or external services.
function newProjectPlan() { return {enabled:false, extraMinutes:30, extraPerLesson:false, speedPercent:100, studyDays:5, items:[]}; }
function projectMask(p){return p.weekdayMask ?? ((1<<p.studyDays)-1);}
function projectWeekdays(p){return Array.from({length:7},(_,i)=>i).filter(i=>projectMask(p)&(1<<i));}
function validProjectPlan(p) {
    const integer = (x, lo, hi) => Number.isInteger(x) && x >= lo && x <= hi;
    const bytes = s => new TextEncoder().encode(s).length;
    return (p.history==null||validProjectHistory(p.history)) && typeof p.enabled === 'boolean' && typeof p.extraPerLesson === 'boolean' && integer(p.extraMinutes,0,1440) && integer(p.speedPercent,50,300) && integer(p.studyDays,1,7) && (p.weekdayMask==null||(integer(p.weekdayMask,1,127)&&projectWeekdays(p).length===p.studyDays)) && (p.dailyCapacity==null||integer(p.dailyCapacity,0,1440)) && Array.isArray(p.items) && p.items.length <= 500 && p.items.every(r => typeof r.title === 'string' && !!r.title.trim() && typeof r.section === 'string' && bytes(r.title)<=500 && bytes(r.section)<=500 && !/[\t\r\n]/.test(r.title+r.section) && integer(r.count,1,10000) && integer(r.completed,0,r.count) && integer(r.minutes,0,525600) && (r.completedMinutes == null || (integer(r.completedMinutes,0,r.minutes) && (r.completed!==0 || r.completedMinutes===0) && (r.completed!==r.count || r.completedMinutes===r.minutes)))) && p.items.reduce((s,r)=>s+r.count,0)<=100000 && p.items.reduce((s,r)=>s+r.minutes,0)<=525600;
}
function projectTSV(items) { return items.map(r=>[r.section,r.title,r.count,r.completed,r.minutes,r.completedMinutes??''].join('\t')).join('\n'); }
function parseProjectTSV(text) {
    if (new TextEncoder().encode(text).length > 600000) throw Error('Workload import exceeds the size limit.');
    const items = [];
    const numeric = x => /^\d+$/.test(x) ? Number(x) : NaN;
    for (const line of text.split(/\r?\n/)) {
        if (!line || line === 'Section\tTitle\tCount\tCompleted\tMinutes\tCompleted minutes') continue;
        const c=line.split('\t');
        if(c.length<5 || c.length>6) throw Error('Expected 5 or 6 tab-separated columns.');
        items.push({section:c[0], title:c[1], count:numeric(c[2]), completed:numeric(c[3]), minutes:numeric(c[4]), ...(c[5] ? {completedMinutes:numeric(c[5])} : {})});
    }
    if (!validProjectPlan({...newProjectPlan(),items})) throw Error('Invalid workload rows or limits.');
    return items;
}
// Recognized course text stays local. Convert only recognizable section summaries.
function parseCourseSummaries(text){
    if(new TextEncoder().encode(text).length>200000)throw Error('Course text is too large.');
    const lines=text.split(/\r?\n/).map(s=>s.trim()).filter(Boolean), rows=new Map();let skipped=0;
    for(let i=0;i<lines.length;i++){
        const h=lines[i].match(/^Section\s+(\d{1,4}):\s*(.+)$/i);if(!h||!Number(h[1]))continue;
        const d=(lines[i+1]||'').match(/^(\d+)\s*\/\s*(\d+)\s*\|\s*(?:(\d+)\s*hr\s*)?(?:(\d+)\s*min)?$/);
        if(!d||(!d[3]&&!d[4])||Number(d[3]||0)>8760||Number(d[4]||0)>525600){skipped++;continue;}
        const number=Number(h[1]),title=h[2],row={section:String(number).padStart(2,'0')+'. '+title,title,count:Number(d[2]),completed:Number(d[1]),minutes:Number(d[3]||0)*60+Number(d[4]||0)};
        if(rows.has(number)&&JSON.stringify(rows.get(number))!==JSON.stringify(row))throw Error('Conflicting section summaries. Review the recognized text.');rows.set(number,row);
    }
    const items=[...rows].sort((a,b)=>a[0]-b[0]).map(e=>e[1]);
    if(!items.length||!validProjectPlan({...newProjectPlan(),items}))throw Error('No valid course sections, or invalid counts/durations.');
    return {items,skipped};
}
function projectDayNumber(value) {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return null;
    const date = new Date(value+'T00:00:00Z');
    return Number.isFinite(+date) && date.toISOString().slice(0,10)===value ? +date/86400000 : null;
}
function projectMetrics(p, deadline, todayKey) {
    let count=0,completed=0,runtime=0,credited=0,estimated=false;
    const groups=new Map();
    for(const r of p.items){
        count+=r.count;completed+=r.completed;runtime+=r.minutes;
        credited+=r.completed===0?0:r.completed===r.count?r.minutes:r.completedMinutes??r.minutes*r.completed/r.count;
        estimated ||= r.completed>0 && r.completed<r.count && r.completedMinutes==null;
        const group=r.section||r.title; groups.set(group, (groups.get(group)||false) || r.completed<r.count);
    }
    const total=runtime/(p.speedPercent/100)+p.extraMinutes*(p.extraPerLesson?count:groups.size);
    const remaining=Math.max(0,(runtime-credited)/(p.speedPercent/100)+p.extraMinutes*(p.extraPerLesson?count-completed:[...groups.values()].filter(Boolean).length));
    const a=projectDayNumber(todayKey),b=projectDayNumber(deadline);let days=0;
    if(a!==null&&b!==null&&b>=a){const n=b-a+1;days=Math.floor(n/7)*projectWeekdays(p).length;for(let i=0;i<n%7;i++)if(projectMask(p)&(1<<((new Date((a+i)*86400000).getUTCDay()+6)%7)))days++;}
    const capacity=p.dailyCapacity||0, needed=capacity?Math.ceil(remaining/capacity):null;
    let forecast=null;
    if(a!==null&&needed>0&&needed<=36500&&projectWeekdays(p).length){const n=projectWeekdays(p).length,base=a+Math.floor((needed-1)/n)*7;let left=(needed-1)%n+1;for(let i=0;i<7;i++){const d=new Date((base+i)*86400000);if(projectMask(p)&(1<<((d.getUTCDay()+6)%7))&&--left===0){if(Number.isFinite(+d))forecast=d.toISOString().split('T')[0];break;}}}
    const shortfall=capacity&&deadline?Math.max(0,remaining-capacity*days):null;
    return {count,completed,total,remaining,days,estimated,needed,forecast,shortfall,fraction:total>0?Math.max(0,Math.min(1,1-remaining/total)):count?completed/count:0,daily:days?Math.ceil(remaining/days):null};
}
function projectDuration(m){const n=Math.ceil(Math.max(0,m));return `${Math.floor(n/60)}h ${n%60}m`;}
function projectProgressNode(record, rows=visibleRecords(), onClick=null) {
    const box=el('div');box.className='project-progress';
    const plan=record.projectPlan;
    let fraction,summary;
    if(plan?.enabled){
        const m=projectMetrics(plan,record.due,dayKey(new Date()));fraction=m.fraction;
        summary=`${m.completed}/${m.count} items · ${projectDuration(m.remaining)} left${m.estimated?' (estimated)':''}`;
        if(m.count&&m.remaining>0&&record.due)summary+=m.daily===null?' · No study days remain':` · ${m.daily} min / study day · ${m.days} days left`;
        if(m.forecast)summary+=` · Estimated finish ${m.forecast}`;
        if(m.remaining>0&&m.shortfall!==null)summary+=m.shortfall>0?` · Capacity shortfall ${projectDuration(m.shortfall)}`:' · Within planned capacity';
    }else{
        const tasks=rows.filter(r=>r.kind==='task'&&r.project===record.id&&!r.deleted&&!r.purged&&!r.parent);
        if(!tasks.length)return box;
        const done=tasks.filter(r=>r.done).length;fraction=done/tasks.length;summary=`${done}/${tasks.length} tasks`;
    }
    const bar=el('progress');bar.max=1;bar.value=fraction;bar.setAttribute('aria-label',`${record.title} progress: ${Math.round(fraction*100)}%`);
    box.append(el('strong',`${Math.round(fraction*100)}%`),bar,el('small',summary));
    if(onClick){const button=action('',onClick);button.className='project-progress-link';button.setAttribute('aria-label',`Open ${record.title} course progress`);button.append(box);return button;}
    return box;
}
function openProjectPlan(record) {
    const dialog=$('task-dialog');dialog.replaceChildren();
    const form=el('form');form.className='project-plan-form';
    const initial=record.projectPlan||newProjectPlan();let draft=structuredClone(initial), dirty=false;
    form.append(el('h2',record.revision?record.title:'New project'));
    const field=(label,type,value)=>{const l=el('label',label),i=el('input');i.type=type;if(type==='checkbox')i.checked=value;else i.value=value??'';l.append(i);form.append(l);return i;};
    const title=field('Title','text',record.title);title.required=true;
    const notesLabel=el('label','Details'),notes=el('textarea');notes.value=record.body||'';notesLabel.append(notes);form.append(notesLabel);
    const due=field('Target completion date','date',record.due);
    const profileLabel=el('label','Profile'),profile=el('select');for(const v of ['','School','Work','Personal']){const o=el('option',v||'Unassigned');o.value=v;profile.append(o);}profile.value=record.profile||'';profileLabel.append(profile);form.append(profileLabel);
    const milestoneArea=el('section'),milestoneTitle=el('input'),milestoneDue=el('input'),milestoneBody=el('input'),milestoneStatus=el('p'),milestoneRows=el('div');let editingMilestone=null,addMilestone=null;
    milestoneArea.append(el('h3','Milestones'),el('p','Create project-linked tasks for important checkpoints. They do not add workload estimates.'));
    const milestoneList=()=>visibleRecords().filter(r=>r.kind==='task'&&r.project===record.id&&r.source===PROJECT_MILESTONE_SOURCE&&!r.deleted&&!r.purged).sort((a,b)=>(a.due||'').localeCompare(b.due||'')||a.title.localeCompare(b.title));
    const milestoneCurrent=m=>{const current=visibleRecords().find(r=>r.id===m.id);return current&&JSON.stringify(current)===JSON.stringify(m)&&!current.deleted&&!current.purged&&!queued(m.id)&&![...conflicts.values()].some(c=>!c.resolved&&(c.local.id===m.id||c.server.id===m.id));};
    const renderMilestones=()=>{milestoneRows.replaceChildren();for(const m of milestoneList()){const row=el('div'),label=el('span',`${m.done?'✓ ':''}${m.title}${m.due?' · '+m.due:''}`),edit=action('Edit',()=>{if(recoveryRequired||!sameProject()||!milestoneCurrent(m)){milestoneStatus.textContent='Project or milestone changed. Reopen the project after reviewing sync.';return;}editingMilestone=m;milestoneTitle.value=m.title;milestoneDue.value=m.due||'';milestoneBody.value=m.body||'';addMilestone.textContent='Save milestone';}),toggle=action(m.done?'Reopen':'Complete',async()=>{if(recoveryRequired||!sameProject()||!milestoneCurrent(m)){milestoneStatus.textContent='Project or milestone changed. Reopen the project after reviewing sync.';return;}if(await mutate({...m,done:!m.done}))renderMilestones();else milestoneStatus.textContent='Milestone was not saved. Check sync.';});row.append(label,edit,toggle);milestoneRows.append(row);}};
    if(record.id){
        for(const [caption,input,type] of [['Milestone title',milestoneTitle,'text'],['Due date (optional)',milestoneDue,'date'],['Details (optional)',milestoneBody,'text']]){input.type=type;const l=el('label',caption);l.append(input);milestoneArea.append(l);}
        addMilestone=el('button','Add milestone');addMilestone.type='button';addMilestone.onclick=async()=>{const name=milestoneTitle.value.trim();if(!name||new TextEncoder().encode(name).length>1000||new TextEncoder().encode(milestoneBody.value).length>200000){milestoneStatus.textContent='Enter a title within limits and shorter details.';return;}if(recoveryRequired||!sameProject()||queued(record.id)||[...conflicts.values()].some(c=>!c.resolved&&(c.local.id===record.id||c.server.id===record.id))){milestoneStatus.textContent='Project needs sync review before changing milestones.';return;}let next;if(editingMilestone){if(!milestoneCurrent(editingMilestone)){milestoneStatus.textContent='Milestone changed. Reopen the project after reviewing sync.';return;}next={...editingMilestone,title:name,body:milestoneBody.value,due:milestoneDue.value};}else next={...newRecord('task',name,milestoneBody.value,milestoneDue.value),project:record.id,profile:record.profile||'',source:PROJECT_MILESTONE_SOURCE};if(await mutate(next)){editingMilestone=null;milestoneTitle.value='';milestoneDue.value='';milestoneBody.value='';addMilestone.textContent='Add milestone';milestoneStatus.textContent='Milestone saved.';renderMilestones();}else milestoneStatus.textContent='Milestone was not saved. Check sync.';};milestoneArea.append(addMilestone,milestoneRows,milestoneStatus);renderMilestones();form.append(milestoneArea);
    }
    const enabled=field('Track workload','checkbox',draft.enabled);
    const extra=field('Extra study minutes','number',draft.extraMinutes);extra.min=0;extra.max=1440;extra.required=true;
    const per=field('Extra time per lesson (otherwise per section)','checkbox',draft.extraPerLesson);
    const speed=field('Playback speed (%)','number',draft.speedPercent);speed.min=50;speed.max=300;speed.required=true;
    const weekdays=el('fieldset');weekdays.append(el('legend','Study weekdays'));form.append(weekdays);
    const dayInputs=['Mon','Tue','Wed','Thu','Fri','Sat','Sun'].map((name,i)=>{const l=el('label',name),input=el('input');input.type='checkbox';input.checked=!!(projectMask(draft)&(1<<i));l.append(input);weekdays.append(l);return input;});
    const capacity=field('Daily capacity (minutes, 0 disables forecast)','number',draft.dailyCapacity??0);capacity.min=0;capacity.max=1440;capacity.required=true;
    const hint=el('small','Targets are recommendations. Save settings before booking study blocks.');form.append(hint);
    const log=el('details');log.append(el('summary','Study history'),el('p','Log actual time spent and credited workload separately. One row per day: date, actual minutes, credited minutes. Save to keep changes.'));
    const historyText=el('textarea');historyText.rows=5;historyText.value=projectHistoryTSV(draft.history);historyText.setAttribute('aria-label','Study history TSV');
    const historySummary=el('p');const logDate=el('input');logDate.type='date';logDate.value=dayKey(new Date());logDate.max=logDate.value;logDate.setAttribute('aria-label','Study date');
    const actual=el('input'),earned=el('input');for(const [input,caption,min,max] of [[actual,'Actual minutes',1,1440],[earned,'Credited workload minutes',0,525600]]){input.type='number';input.min=min;input.max=max;input.value=30;input.setAttribute('aria-label',caption);}
    const logButton=el('button','Add study time to draft');logButton.type='button';logButton.onclick=()=>{try{if(!logDate.value||logDate.value>dayKey(new Date())||!actual.value||!earned.value||!actual.validity.valid||!earned.validity.valid)throw Error('Check study date and minutes.');const rows=parseProjectHistory(historyText.value);const row=rows.find(r=>r.date===logDate.value);if(row){row.actual+=Number(actual.value);row.earned+=Number(earned.value);}else rows.push({date:logDate.value,actual:Number(actual.value),earned:Number(earned.value)});if(!validProjectHistory(rows))throw Error('Study log exceeds daily or history limits.');historyText.value=projectHistoryTSV(rows);dirty=true;refresh();}catch(e){status.textContent=e.message;}};
    for(const [caption,input] of [['Date',logDate],['Actual minutes',actual],['Credited workload minutes',earned]]){const l=el('label',caption);l.append(input);log.append(l);}log.append(logButton,historySummary,historyText);form.append(log);
    const schedule=el('details');schedule.append(el('summary','Calendar study plan'),el('p','Find free blocks in the next 14 days across all synced profiles. Check unsynced or repeating commitments. Bookings create DayOS tasks only. Save project edits first.'));
    const startHour=el('input'),endHour=el('input');for(const [input,caption,min,max,value] of [[startHour,'From hour (0–23)',0,23,9],[endHour,'Until hour (1–24)',1,24,21]]){input.type='number';input.min=min;input.max=max;input.value=value;const l=el('label',caption);l.append(input);schedule.append(l);}
    const slotList=el('div'),preview=el('button','Find available study blocks');preview.type='button';schedule.append(preview,slotList);form.append(schedule);
    const sameProject=()=>{const current=visibleRecords().find(r=>r.id===record.id);return current&&!current.deleted&&!current.purged&&JSON.stringify(current)===JSON.stringify(record);};
    preview.onclick=()=>{slotList.replaceChildren();if(dirty||!sameProject()){slotList.append(el('p','Save changes and reopen the project before booking.'));return;}const hours=[Number(startHour.value),Number(endHour.value)];if(!startHour.value||!endHour.value||!startHour.validity.valid||!endHour.validity.valid||hours[0]>=hours[1]){slotList.append(el('p','Choose a valid time window.'));return;}const slots=projectStudySlots(record,visibleRecords(),new Date(),...hours);if(!slots.length)slotList.append(el('p','No additional blocks found. Check capacity, deadline and study window.'));else{slotList.append(el('p',`Proposed: ${projectDuration(slots.reduce((s,x)=>s+x.minutes,0))} in ${slots.length} blocks`));const batch=el('button','Book all shown blocks…');batch.type='button';batch.disabled=!journalKey;batch.onclick=async()=>{if(!confirm(`Queue ${slots.length} scheduled DayOS study tasks?`))return;const fresh=projectStudySlots(record,visibleRecords(),new Date(),...hours);if(dirty||!sameProject()||recoveryRequired||[...conflicts.values()].some(c=>!c.resolved)||!slots.every(slot=>fresh.some(s=>s.start<=slot.start&&s.end>=slot.end))){slotList.replaceChildren(el('p','Availability changed or needs sync review. Refresh before booking.'));return;}const changes=slots.map(slot=>({...newRecord('task',Array.from(record.title+' — Study').slice(0,240).join(''),'',dayKey(new Date(slot.start))),project:record.id,profile:record.profile||'',source:PROJECT_STUDY_SOURCE,start:new Date(slot.start).toISOString(),end:new Date(slot.end).toISOString(),estimatedMinutes:slot.minutes}));if(await queueReviewChanges(changes))preview.click();else slotList.append(el('p','Could not queue the schedule. Check sync.'));};slotList.append(batch);if(!journalKey)slotList.append(el('small','Remember this browser for batch booking; individual booking remains available.'));}for(const slot of slots){const row=el('div');row.append(el('span',`${new Date(slot.start).toLocaleString()} – ${new Date(slot.end).toLocaleTimeString()} · ${slot.minutes} min`));const book=el('button','Book');book.type='button';book.onclick=async()=>{if(!confirm('Create this scheduled DayOS study task?'))return;if(dirty||!sameProject()||recoveryRequired||[...conflicts.values()].some(c=>!c.resolved)||!projectStudySlots(record,visibleRecords(),new Date(),...hours).some(s=>s.start<=slot.start&&s.end>=slot.end)){slotList.replaceChildren(el('p','Availability changed or needs sync review. Refresh before booking.'));return;}book.disabled=true;const next={...newRecord('task',Array.from(record.title+' — Study').slice(0,240).join(''),'',dayKey(new Date(slot.start))),project:record.id,profile:record.profile||'',source:PROJECT_STUDY_SOURCE,start:new Date(slot.start).toISOString(),end:new Date(slot.end).toISOString(),estimatedMinutes:slot.minutes};if(await mutate(next))preview.click();else{book.disabled=false;slotList.append(el('p','Booking not saved. Check sync.'));}};row.append(book);slotList.append(row);}};
    const summary=el('div'), sections=el('div');sections.className='project-sections';
    const extraWork=el('details');extraWork.append(el('summary','Add study workload'));
    const extraWorkTitle=el('input'),extraWorkMinutes=el('input');extraWorkTitle.placeholder='Practical labs, exam preparation, or other work';extraWorkTitle.setAttribute('aria-label','Workload title');extraWorkMinutes.type='number';extraWorkMinutes.min=0;extraWorkMinutes.max=525600;extraWorkMinutes.setAttribute('aria-label','Workload minutes');
    const addExtraWork=el('button','Add workload');addExtraWork.type='button';
    addExtraWork.onclick=()=>{try{const name=extraWorkTitle.value.trim(),minutes=Number(extraWorkMinutes.value);if(!name||!extraWorkMinutes.value||!Number.isInteger(minutes)||!extraWorkMinutes.validity.valid)throw Error('Enter a title and workload minutes.');const items=parseProjectTSV(textarea.value);items.push({section:'Additional study',title:name,count:1,completed:0,minutes});const next={...draft,items};if(!validProjectPlan(next))throw Error('Workload exceeds project limits.');textarea.value=projectTSV(items);extraWorkTitle.value='';extraWorkMinutes.value='';dirty=true;refresh();}catch(e){status.textContent=e.message;}};
    extraWork.append(el('p','Enter your own estimate. The project’s additional time per section also applies.'),extraWorkTitle,extraWorkMinutes,addExtraWork);
    const imp=el('details');imp.append(el('summary','Import / edit workload TSV'),el('p','Columns: Section, Title, Count, Completed, Minutes, optional Completed minutes. Paste rows or edit existing data. Save replaces the current workload.'));
    const textarea=el('textarea');textarea.rows=8;textarea.value=projectTSV(draft.items);textarea.setAttribute('aria-label','Project workload TSV');imp.append(textarea);
    const file=el('input');file.type='file';file.accept='.tsv,.txt,text/tab-separated-values,text/plain';file.setAttribute('aria-label','Import workload file');imp.append(file);
    const course=el('details');course.append(el('summary','Import course screenshot / text'));
    const courseFile=el('input');courseFile.type='file';courseFile.accept='image/*';courseFile.setAttribute('aria-label','Course screenshot');
    const courseText=el('textarea');courseText.rows=5;courseText.setAttribute('aria-label','Recognized course text');
    const courseStatus=el('p');courseStatus.setAttribute('role','status');let ocrJob=null;
    const recognize=el('button','Recognize screenshot locally');recognize.type='button';
    const convert=el('button','Replace workload draft from text');convert.type='button';
    recognize.onclick=async()=>{if(ocrJob)return;const controller=new AbortController();ocrJob=controller;recognize.disabled=true;convert.disabled=true;try{const text=await DayOSOCR.recognize(courseFile.files[0],(label)=>{if(!controller.signal.aborted)courseStatus.textContent=label;},controller.signal);if(!controller.signal.aborted){courseText.value=text;courseStatus.textContent='Review recognized text, then convert it to workload rows.';dirty=true;}}catch(e){if(!controller.signal.aborted)courseStatus.textContent=e.message;}finally{if(ocrJob===controller){ocrJob=null;recognize.disabled=false;convert.disabled=false;}}};
    convert.onclick=()=>{try{const result=parseCourseSummaries(courseText.value);if(textarea.value&&!confirm('Replace existing draft workload?'))return;textarea.value=projectTSV(result.items);dirty=true;refresh();courseStatus.textContent=`Prepared ${result.items.length} sections; ${result.skipped} incomplete headers skipped. Review counts and durations before saving.`;}catch(e){courseStatus.textContent=e.message;}};
    const merge=el('button','Merge sections into workload draft');merge.type='button';merge.onclick=()=>{try{const imported=parseCourseSummaries(courseText.value),m=mergeProjectCourseSections(parseProjectTSV(textarea.value),imported.items);textarea.value=projectTSV(m.items);dirty=true;refresh();courseStatus.textContent=`Added ${m.added}, updated ${m.updated}, retained ${m.retained}, conflicting totals ${m.conflicts}, incomplete headers ${imported.skipped}. Exact lessons and conflicts preserved. Review before saving.`;}catch(e){courseStatus.textContent=e.message;}};
    course.append(el('p','Section summaries only; merge preserves exact lessons and progress. Review the draft before saving. No images are uploaded.'),courseFile,recognize,courseText,convert,merge,courseStatus);form.append(summary,sections,extraWork,imp,course);
    const status=el('p');status.setAttribute('role','status');
    const save=el('button','Save');save.type='submit';
    const discard=()=>{if(!dirty||confirm('Discard unsaved project changes?')){dialog.oncancel=null;dialog.close();}};
    const read=()=>({...draft,enabled:enabled.checked,extraMinutes:Number(extra.value),extraPerLesson:per.checked,speedPercent:Number(speed.value),studyDays:dayInputs.filter(i=>i.checked).length,weekdayMask:dayInputs.reduce((m,x,i)=>m|(x.checked?1<<i:0),0),dailyCapacity:Number(capacity.value),history:parseProjectHistory(historyText.value),items:parseProjectTSV(textarea.value)});
    const refresh=()=>{
        try{draft=read();if(!validProjectPlan(draft)||[extra,speed,capacity].some(i=>!i.validity.valid))throw Error('Check planning settings.');status.textContent='';save.disabled=false;}
        catch(e){status.textContent=e.message;save.disabled=true;return;}
        const openGroups=new Map([...sections.children].map(d=>[d.dataset.section,d.open]));
        historySummary.textContent=projectStudyHistory(draft,due.value,dayKey(new Date())).summary;
        summary.replaceChildren(projectProgressNode({...record,title:title.value,due:due.value,projectPlan:draft}));sections.replaceChildren();
        for(const element of [extra.parentElement,per.parentElement,speed.parentElement,weekdays,capacity.parentElement,hint,extraWork,imp,course,log,schedule])element.hidden=!draft.enabled;
        if(!draft.enabled)return;
        const groups=new Map();draft.items.forEach((r,i)=>{const k=r.section||r.title;if(!groups.has(k))groups.set(k,[]);groups.get(k).push([r,i]);});
        for(const [group,items] of groups){
            const detail=el('details');const n=items.reduce((s,[r])=>s+r.count,0),done=items.reduce((s,[r])=>s+r.completed,0);detail.append(el('summary',`${group} · ${done}/${n}`));detail.dataset.section=group;detail.open=openGroups.get(group)??(done<n&&done>0);
            for(const [r,i] of items){const row=el('div');row.className='project-work-row';const label=el('span',`${r.title} · ${r.minutes}m`);const input=el('input');input.type=r.count===1?'checkbox':'number';input.min=0;input.max=r.count;input.value=r.completed;input.checked=r.completed===1;input.setAttribute('aria-label',`Completed items for ${r.title}`);const count=el('span',`/ ${r.count}`);
                input.onchange=()=>{if(!input.validity.valid||input.value==='')return;const value=r.count===1?Number(input.checked):Number(input.value);if(value!==r.completed){draft.items[i].completed=value;delete draft.items[i].completedMinutes;textarea.value=projectTSV(draft.items);dirty=true;refresh();}};
                const minutes=el('input');minutes.type='number';minutes.min=0;minutes.max=525600;minutes.value=r.minutes;minutes.setAttribute('aria-label',`Workload minutes for ${r.title}`);minutes.onchange=()=>{const value=Number(minutes.value);if(!minutes.value||!minutes.validity.valid||!Number.isInteger(value)||(r.completedMinutes!=null&&r.completedMinutes>value)){status.textContent='Check workload minutes and completed minutes.';return;}draft.items[i].minutes=value;textarea.value=projectTSV(draft.items);dirty=true;refresh();};
                row.append(label,input,count,minutes);detail.append(row);
            }sections.append(detail);
        }
    };
    file.onchange=async()=>{const f=file.files[0];if(!f)return;if(f.size>600000){status.textContent='File too large.';return;}try{const text=await f.text();parseProjectTSV(text);if(textarea.value&&!confirm('Replace the existing workload in this draft?'))return;textarea.value=text;dirty=true;refresh();}catch(e){status.textContent=e.message;}};
    for(const i of [title,notes,due,profile,enabled,extra,per,speed,capacity,...dayInputs,textarea,courseText,historyText])i.addEventListener('input',()=>{dirty=true;refresh();});
    form.append(save,action('Cancel',discard),status);dialog.onclose=()=>{ocrJob?.abort();dialog.oncancel=null;dialog.onclose=null;};dialog.oncancel=e=>{e.preventDefault();discard();};
    form.onsubmit=async e=>{e.preventDefault();if(save.disabled)return;
        const current=visibleRecords().find(r=>r.id===record.id);
        if((current&&current.revision!==record.revision)||(!current&&record.revision)||queued(record.id)||[...conflicts.values()].some(c=>!c.resolved&&c.local.id===record.id)){status.textContent='Project changed. Close and reopen to review.';return;}
        try{draft=read();if(!validProjectPlan(draft))throw Error('Invalid planning settings.');save.disabled=true;const next={...record,title:title.value.trim(),body:notes.value,due:due.value,profile:profile.value};if(record.projectPlan||draft.enabled||draft.items.length)next.projectPlan=draft;
            if(await mutate(next)){dirty=false;dialog.oncancel=null;dialog.close();}else status.textContent='Project not saved. Check sync or recovery.';
        }catch(e){status.textContent=e.message;}finally{save.disabled=false;}
    };
    dialog.append(form);refresh();dialog.showModal();
}

// Study logs store daily actual and credited minutes independently of lesson completion.
function validProjectHistory(rows) {
    return Array.isArray(rows)&&rows.length<=2000&&new Set(rows.map(r=>r.date)).size===rows.length&&rows.every(r=>typeof r.date==='string'&&!r.date.startsWith('0000')&&projectDayNumber(r.date)!==null&&Number.isInteger(r.actual)&&r.actual>=1&&r.actual<=1440&&Number.isInteger(r.earned)&&r.earned>=0&&r.earned<=525600);
}
function projectHistoryTSV(rows){return [...(rows||[])].sort((a,b)=>a.date.localeCompare(b.date)).map(r=>[r.date,r.actual,r.earned].join('\t')).join('\n');}
function parseProjectHistory(text){
    if(new TextEncoder().encode(text).length>100000)throw Error('Study history is too large.');
    const rows=text.split(/\r?\n/).filter(Boolean).map(line=>{const c=line.split('\t');if(c.length!==3||!/^\d+$/.test(c[1])||!/^\d+$/.test(c[2]))throw Error('Expected date, actual minutes, credited minutes.');return {date:c[0],actual:Number(c[1]),earned:Number(c[2])};});
    if(!validProjectHistory(rows))throw Error('Invalid study history or duplicate dates.');return rows.sort((a,b)=>a.date.localeCompare(b.date));
}
function projectStudyHistory(plan,due,today){
    const day=projectDayNumber(today);const rows=(plan.history||[]).filter(r=>{const d=projectDayNumber(r.date);return d!==null&&d>=day-13&&d<=day;});
    const actual=rows.reduce((s,r)=>s+r.actual,0),earned=rows.reduce((s,r)=>s+r.earned,0),elapsed=rows.length?day-Math.min(...rows.map(r=>projectDayNumber(r.date)))+1:0;
    const left=projectMetrics(plan,due,today).remaining,days=earned>0?Math.ceil(left*elapsed/earned):0;
    const forecast=days>0&&days<=36500?new Date((day+days)*86400000).toISOString().slice(0,10):null;
    return {actual,earned,elapsed,forecast,summary:`Last 14 days: ${projectDuration(actual)} actual · ${projectDuration(earned)} workload credited${forecast?' · Historical finish '+forecast:''}`};
}
const PROJECT_STUDY_SOURCE='DayOS project study';
const PROJECT_MILESTONE_SOURCE='DayOS milestone';
function projectStudySlots(project,records,now=new Date(),startHour=9,endHour=21,horizon=14){
    const p=project.projectPlan;if(!p?.enabled||!Number.isInteger(startHour)||!Number.isInteger(endHour)||startHour<0||endHour>24||startHour>=endHour)return [];
    const key=d=>`${d.getFullYear()}-${String(d.getMonth()+1).padStart(2,'0')}-${String(d.getDate()).padStart(2,'0')}`;
    const date=v=>{if(!v)return null;const d=new Date(/^\d{4}-\d{2}-\d{2}$/.test(v)?v+'T00:00:00':v);return Number.isFinite(+d)?+d:null;};
    const m=projectMetrics(p,project.due,key(now)),cap=p.dailyCapacity||m.daily||60;
    const live=records.filter(r=>!r.deleted&&!r.purged&&!r.done&&['task','event'].includes(r.kind));
    const intervals=live.flatMap(r=>{const a=date(r.start);if(a===null)return [];const b=date(r.end)??a+Math.max(1,r.estimatedMinutes||60)*60000;return b>a?[[a,b,r]]:[];});
    const reserved=intervals.filter(([a,b,r])=>r.project===project.id&&r.source===PROJECT_STUDY_SOURCE&&b>Math.max(a,+now)&&(!project.due||key(new Date(a))<=project.due)).map(([a,b])=>[Math.max(a,+now),b]);
    let left=Math.max(0,Math.ceil(m.remaining)-reserved.reduce((s,[a,b])=>s+Math.floor((b-a)/60000),0));const result=[];
    for(let i=0;i<Math.min(31,Math.max(0,horizon))&&left>0;i++){
        const day=new Date(now);day.setHours(0,0,0,0);day.setDate(day.getDate()+i);if(project.due&&key(day)>project.due)break;
        if(!(projectMask(p)&(1<<((day.getDay()+6)%7))))continue;
        const opening=new Date(day),closing=new Date(day),next=new Date(day);opening.setHours(startHour);closing.setHours(endHour);next.setDate(next.getDate()+1);
        let cursor=Math.max(+opening,Math.ceil(+now/60000)*60000),budget=Math.min(left,Math.max(0,cap-reserved.reduce((s,[a,b])=>s+Math.max(0,Math.floor((Math.min(b,+next)-Math.max(a,+day))/60000)),0)));
        const busy=intervals.filter(([a,b])=>a<+closing&&b>+opening).sort((a,b)=>a[0]-b[0]);
        for(const [a,b] of [...busy,[+closing,+closing]]){if(cursor>=+closing||budget<=0)break;const n=Math.min(budget,Math.max(0,Math.floor((Math.min(a,+closing)-cursor)/60000)));if(n>0){result.push({start:cursor,end:cursor+n*60000,minutes:n});budget-=n;left-=n;}cursor=Math.max(cursor,b);}
    }return result;
}

function mergeProjectCourseSections(existing,incoming){
    const key=r=>{const name=r.section||r.title;const match=name.match(/^(\d+)\./);return match&&Number(match[1])>0?'section:'+Number(match[1]):name.trim().toLowerCase();};
    const items=existing.map(r=>({...r}));let added=0,updated=0,retained=0,conflicts=0;
    for(const r of incoming){const indices=items.flatMap((x,i)=>key(x)===key(r)?[i]:[]);if(!indices.length){items.push({...r});added++;continue;}const count=indices.reduce((n,i)=>n+items[i].count,0),minutes=indices.reduce((n,i)=>n+items[i].minutes,0);if(count!==r.count||minutes!==r.minutes){conflicts++;continue;}const old=items[indices[0]];if(indices.length===1&&old.count>1&&r.completed>old.completed){old.completed=r.completed;delete old.completedMinutes;updated++;}else retained++;}
    if(!validProjectPlan({...newProjectPlan(),items}))throw Error('Merged workload exceeds limits.');return {items,added,updated,retained,conflicts};
}
