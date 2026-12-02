'use strict';
const $ = id => document.getElementById(id);
let token = '', cursor = 0, records = new Map(), conflicts = new Map(), kind = 'today', busy = false, timer = null, pending = null, writing = false;
const el = (tag, text) => { const n = document.createElement(tag); if (text !== undefined) n.textContent = text; return n; };
let retryAfter = 0;
let history = null, recoveryRequired = false, recovery = [];
class HistoryChanged extends Error {}
async function api(path, body, proof = history) {
  const headers = { Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' };
  if (proof) headers['DayOS-History'] = proof;
  const response = await fetch('/api/sync/' + path, { method: body ? 'POST' : 'GET', headers, body: body ? JSON.stringify(body) : undefined, cache: 'no-store', redirect: 'error', signal: AbortSignal.timeout(10000) });
  if (response.status === 412) throw new HistoryChanged();
  if (!response.ok) {
    const error = Error('Request failed: ' + response.status);
    error.status = response.status;
    throw error;
  }
  const result = await response.json();
  if (!result.history) throw Error('Server does not support restore-safe sync.');
  if (result.reset) throw new HistoryChanged();
  return result;
}
function pauseForRecovery() {
  recoveryRequired = true;
  kind = 'recovery';
  $('status').textContent = 'Sync paused · review workspace recovery';
  render();
}
function applyRecord(r) { if (r?.kind && (records.get(r.id)?.revision ?? -1) <= r.revision) records.set(r.id, r); }
function applyConflict(c) {
  const known = conflicts.get(c.id);
  if (!known || (!known.resolved && known.server.revision <= c.server.revision)) conflicts.set(c.id, c);
}
function applyResult(r) { history = r.history; if (r.record) applyRecord(r.record); if (r.conflict) { applyConflict(r.conflict); applyRecord(r.conflict.server); } }
async function sync() {
  if (busy || !token || writing || recoveryRequired) return;
  busy = true;
  try {
    let p;
    const previous = cursor;
    do {
      p = await api('changes?after=' + cursor);
      history = p.history;
      for (const c of p.changes) { if (c.record) applyRecord(c.record); if (c.conflict) applyConflict(c.conflict); }
      cursor = p.cursor;
    } while (p.more);
    $('status').textContent = 'Synced · ' + new Date().toLocaleTimeString();
    if (previous !== cursor || !$('items').children.length) render();
    refreshPrompts();
  } catch (e) {
    if (e instanceof HistoryChanged) pauseForRecovery();
    else $('status').textContent = e.message + ' · retrying';
  }
  finally { busy = false; if (pending && !writing && !recoveryRequired && retryAfter > 0 && Date.now() >= retryAfter) void sendPending(); }
}
function newRecord(k, t, b, d) { return { id: crypto.randomUUID(), kind: k, title: t, body: b, project: '', due: d, start: '', end: '', done: false, deleted: false, source: 'Web', model: '', created: new Date().toISOString(), revision: 0 }; }
async function sendPending() {
  if (!pending || writing || busy || recoveryRequired || !history) return false;
  writing = true;
  try {
    const result = await api('mutations', pending); applyResult(result);
    pending = null; retryAfter = 0; $('retry').hidden = true; render();
    if (result.conflict && !result.conflict.resolved) { $('status').textContent = 'Edit preserved as a conflict. Review both versions.'; return false; }
    return true;
  } catch (e) {
    if (e instanceof HistoryChanged) pauseForRecovery();
    else if (e.status === 400 || e.status === 409) {
      recovery.push({ record: pending.record, mutation: pending, origin: 'Rejected edit',
        rejection: e.status === 400 ? 'The server rejected the record. Review the fields before retrying.'
                                    : 'The server already used this operation ID for different content.' });
      pending = null;
      $('retry').hidden = true;
      $('status').textContent = 'Edit moved to Recovery. You can continue editing other records.';
      render();
    } else {
      $('status').textContent = e.message + ' · pending write retained in this tab';
      $('retry').hidden = false; retryAfter = Date.now() + 5000;
    }
    return false;
  }
  finally { writing = false; }
}
async function mutate(r) {
  if (recoveryRequired || !history) {
    $('status').textContent = recoveryRequired ? 'Review workspace recovery before writing.' : 'Sync is in progress. Try again shortly.';
    return false;
  }
  if (pending || writing) { $('status').textContent = 'Retry the pending write before making another change.'; return false; }
  const encoder = new TextEncoder();
  if (encoder.encode(r.title).length > 1000 || encoder.encode(r.body).length > 200000) {
    $('status').textContent = 'Title or details exceed the server size limit. Shorten the text and try again.';
    return false;
  }
  pending = { id: crypto.randomUUID(), base: r.revision, record: r };
  while (busy && !recoveryRequired) await new Promise(resolve => setTimeout(resolve, 50));
  if (!pending) return false;
  const success = await sendPending(); if (success) await sync(); return success;
}
async function loadRestoredWorkspace() {
  if (!recoveryRequired || busy || writing) return;
  busy = true;
  try {
    let nextCursor = 0, nextHistory = null, page;
    const nextRecords = new Map(), nextConflicts = new Map();
    do {
      page = await api('changes?after=' + nextCursor, undefined, nextHistory);
      nextCursor = page.cursor;
      nextHistory = page.history;
      for (const c of page.changes) {
        if (c.record) nextRecords.set(c.record.id, c.record);
        if (c.conflict) nextConflicts.set(c.conflict.id, c.conflict);
      }
    } while (page.more);

    const preserve = (record, origin, mutation) => {
      if (!record.kind) return;
      const server = nextRecords.get(record.id);
      if (mutation || !server || Object.keys(record).some(key => key !== 'revision' && record[key] !== server[key])) {
        recovery.push({ record, origin, mutation });
      }
    };
    if (pending) preserve(pending.record, 'Pending edit', pending);
    for (const record of records.values()) preserve(record, 'Previously synced record');
    for (const conflict of conflicts.values()) {
      if (JSON.stringify(nextConflicts.get(conflict.id)) !== JSON.stringify(conflict)) {
        preserve(conflict.local, 'Previous conflict');
        preserve(conflict.server, 'Previous conflict');
      }
    }
    records = nextRecords;
    conflicts = nextConflicts;
    history = nextHistory;
    cursor = nextCursor;
    pending = null;
    recoveryRequired = false;
    $('retry').hidden = true;
    $('status').textContent = 'Workspace loaded · review recovered versions';
    render();
  } catch (error) {
    $('status').textContent = error instanceof HistoryChanged
      ? 'Server history changed again. Your versions are still in this tab.'
      : error.message;
  } finally {
    busy = false;
  }
}

function renderRecovery(items) {
  if (recoveryRequired) {
    items.append(el('p', 'The server history changed. This tab still holds its records and any pending edit.'),
                 action('Load server workspace for comparison', loadRestoredWorkspace));
    return;
  }
  const unresolved = recovery.filter(item => !item.choice);
  if (!unresolved.length) items.append(el('p', 'No versions to review.'));
  for (const item of unresolved) {
    const server = records.get(item.record.id);
    const card = el('article');
    const details = el('details');
    details.append(el('summary', 'Compare both versions'),
                   el('p', 'This tab: ' + JSON.stringify(item.record, null, 2)),
                   el('p', server ? 'Server: ' + JSON.stringify(server, null, 2) : 'Record absent on server'));
    card.append(el('h2', item.record.title), el('p', item.origin));
    if (item.rejection) card.append(el('p', item.rejection));
    card.append(details);
    for (const choice of ['local', 'server']) {
      card.append(action(choice === 'local' ? (item.rejection ? 'Edit and resubmit' : 'Submit this tab’s version') : 'Keep current server version', async () => {
        if (recoveryRequired || records.get(item.record.id) !== server || item.choice) {
          $('status').textContent = 'The server version changed. Review the current comparison.';
          render();
          return;
        }
        if (choice === 'local') {
          const record = { ...item.record, revision: server?.revision ?? 0 };
          if (item.rejection) {
            const title = prompt('Title', record.title);
            if (!title?.trim()) return;
            const body = prompt('Details', record.body);
            if (body === null) return;
            record.title = title.trim();
            record.body = body;
          }
          if (!await mutate(record)) return;
        }
        item.choice = choice;
        render();
      }));
    }
    items.append(card);
  }
  const reviewed = recovery.filter(item => item.choice);
  if (reviewed.length) {
    const details = el('details');
    details.append(el('summary', 'Recovery history'));
    for (const item of reviewed) details.append(el('p', item.choice + ': ' + JSON.stringify(item.record, null, 2)));
    items.append(details);
  }
}
function action(label, fn) { const b = el('button', label); b.type = 'button'; b.onclick = fn; return b; }
function generationDetails(r) {
  const metadata = records.get('provenance-' + r.id);
  if (!metadata || metadata.deleted || metadata.kind !== 'setting') return null;
  try {
    const value = JSON.parse(metadata.body);
    if (!value || typeof value.device !== 'string' || typeof value.capturedAt !== 'string'
        || typeof value.promptFingerprint !== 'string' || !Array.isArray(value.sources)) return null;
    const panel = el('details');
    panel.append(el('summary', 'Generation details'), el('p', value.device + ' · ' + value.capturedAt),
                 el('p', 'Prompt fingerprint: ' + value.promptFingerprint.slice(0, 12)));
    for (const source of value.sources) {
      if (!source || typeof source.id !== 'string' || !Number.isSafeInteger(source.revision)) continue;
      const current = records.get(source.id);
      const label = current && !current.deleted ? current.title : source.id;
      panel.append(el('p', label + ' · revision ' + source.revision + (source.focused === true ? ' · focused source' : '')));
    }
    return panel;
  } catch {
    return null;
  }
}
function card(r) {
  const a = el('article'); const h = el('h2', r.title); if (r.done) h.className = 'done'; a.append(h);
  if (r.body) a.append(el('p', r.body));
  const project = records.get(r.project)?.title;
  a.append(el('small', [r.due && 'Due ' + r.due, r.start && new Date(r.start).toLocaleString(), project, r.source, r.model].filter(Boolean).join(' · ')));
  if (r.kind === 'overview') { const details = generationDetails(r); if (details) a.append(details); }
  if (r.kind === 'task') { a.append(action(r.done ? 'Reopen' : 'Complete', () => mutate({ ...r, done: !r.done }))); if (!r.done) a.append(action('Postpone / schedule', () => taskDialog(r, true))); }
  if (['task', 'project', 'subject'].includes(r.kind) || (r.kind === 'source' && r.source === 'Web')) a.append(action('Edit', async () => {
    if (r.kind === 'task') { taskDialog(r); return; }
    const title = prompt('Title', r.title); if (title === null || !title.trim()) return;
    const body = prompt('Details', r.body); if (body === null) return;
    const due = r.kind === 'task' ? prompt('Due date (YYYY-MM-DD or empty)', r.due) : r.due;
    if (due !== null) await mutate({ ...r, title: title.trim(), body, due });
  }));
  a.append(action('Delete', () => { if (confirm('Delete this record?')) mutate({ ...r, deleted: true }); }));
  return a;
}
function diff(c) {
  const fields = ['title', 'body', 'project', 'due', 'start', 'end', 'done', 'deleted', 'source', 'model', 'parent', 'estimatedMinutes'];
  return fields.filter(k => c.local[k] !== c.server[k]).map(k => k === 'body' ? 'Details differ' : `${k}: ${c.server[k] || 'None'} → ${c.local[k] || 'None'}`);
}
function activeOverview(all) {
  const over = all.filter(r => r.kind === 'overview').sort((a, b) => b.created.localeCompare(a.created));
  const selected = all.find(r => r.id === 'active-overview');
  return over.find(r => r.id === selected?.body) || over[0];
}
function render() {
  const all = [...records.values()].filter(r => !r.deleted), items = $('items'); items.replaceChildren();
  $('heading').textContent = ({ today: 'Today', task: 'Tasks', project: 'Projects', event: 'Calendar', source: 'Inbox', overview: 'Overviews', conflict: 'Conflicts', recovery: 'Recovery', academics: 'Academics', trash: 'Recently Deleted' })[kind];
  $('date').textContent = new Date().toLocaleDateString(undefined, { dateStyle: 'full' });
  $('new').hidden = !['task', 'project', 'source'].includes(kind); $('summary').replaceChildren();
  document.querySelectorAll('[data-kind]').forEach(b => b.setAttribute('aria-current', String(b.dataset.kind === kind)));
  const query = $('search').value.trim().toLowerCase();
  if (kind === 'recovery') { renderRecovery(items); return; }
  if (kind === 'event') { renderCalendar(all, items); return; }
  if (kind === 'academics') { renderAcademics(all, items); return; }
  if (kind === 'trash') { for (const r of records.values()) if (r.deleted) { const a = el('article'); a.append(el('h2', r.title), action('Restore', () => mutate({...r, deleted:false}))); items.append(a); } return; }
  if (kind === 'task') { const filters = el('div'); for (const label of ['All','Open','Completed']) { const b=action(label,()=>{taskFilter=label; render();}); b.setAttribute('aria-pressed', String(taskFilter===label)); filters.append(b); } items.append(filters); }
  if (kind === 'source') { items.append(action('Import ChatGPT export', importChats), action('TickTick status / refresh', tickDialog)); }
  if (kind === 'conflict') {
    const unresolved = [...conflicts.values()].filter(c => !c.resolved);
    if (!unresolved.length) items.append(el('p', 'No unresolved conflicts.'));
    for (const c of unresolved) {
      const a = el('article'); a.append(el('h2', c.local.title), el('p', diff(c).join('\n') || 'No visible content differences'));
      const detail = el('details'); detail.append(el('summary', 'Compare both versions'), el('p', 'Submitted: ' + JSON.stringify(c.local, null, 2)), el('p', 'Server: ' + JSON.stringify(c.server, null, 2))); a.append(detail);
      for (const choice of ['local', 'server']) a.append(action(choice === 'local' ? 'Keep submitted version' : 'Keep server version', async () => {
        if (busy || writing || recoveryRequired) return;
        writing = true;
        try { applyResult(await api('conflicts/resolve', { id: c.id, choice, expected: c.server.revision })); render(); }
        catch (e) {
          if (e instanceof HistoryChanged) pauseForRecovery();
          else $('status').textContent = e.message;
        } finally { writing = false; }
      })); items.append(a);
    }
    return;
  }
  if (kind === 'today') {
    const tasks = all.filter(r => r.kind === 'task' && !r.done).sort((a, b) => (a.due || '9999').localeCompare(b.due || '9999'));
    const events = all.filter(r => onDay(r, new Date())).sort((a, b) => a.start.localeCompare(b.start));
    for (const [n, t] of [[tasks.length, 'open tasks'], [all.filter(r => r.kind === 'project').length, 'projects'], [events.length, 'events today']]) $('summary').append(el('span', n + ' ' + t));
    renderProgress(all, items); renderCompletionChecks(all, items); renderDetected(all,items);
    const active = activeOverview(all);
    items.append(el('h2', 'Daily briefing'));
    if (active) items.append(card(active)); else items.append(el('p', 'Generate an overview on your Apple device. It will appear here after synchronization.'));
    const suggestions = all.filter(r => r.kind === 'suggestion' && !r.done && r.source === active?.id);
    if (suggestions.length) { items.append(el('h2', 'Suggested actions')); for (const r of suggestions) { const a = card(r); a.append(action('Add task', async () => { const id = 'task-' + r.id; if (!records.has(id)) { const ok = await mutate({ ...newRecord('task', r.title, r.body, r.due), id, start: r.start, end: r.end, source: 'Approved AI suggestion' }); if (!ok) return; } await mutate({ ...r, done: true }); })); a.append(action('Dismiss', () => mutate({ ...r, done: true }))); items.append(a); } }
    items.append(el('h2', 'Next tasks')); if (!tasks.length) items.append(el('p', 'No open tasks.')); tasks.slice(0, 12).forEach(r => items.append(card(r)));
    items.append(el('h2', 'Calendar today')); if (!events.length) items.append(el('p', 'No imported events today.')); events.forEach(r => items.append(card(r))); return;
  }
  const filtered = all.filter(r => r.kind === kind && (kind !== 'task' || taskFilter === 'All' || (taskFilter === 'Completed' ? r.done : !r.done)) && (!query || (r.title + '\n' + r.body).toLowerCase().includes(query))).sort((a, b) => kind === 'event' ? a.start.localeCompare(b.start) : b.created.localeCompare(a.created));
  if (!filtered.length) items.append(el('p', 'No matching records.'));
  for (const r of filtered) {
    const a = card(r);
    if (kind === 'overview') a.append(action('Make active', () => { const s = records.get('active-overview') || { ...newRecord('setting', 'Active overview', '', ''), id: 'active-overview' }; mutate({ ...s, deleted: false, body: r.id }); }));
    items.append(a);
  }
}

let taskFilter = 'All', calendarMode = 'Month', calendarDate = new Date();
let lastPromptSignature = '', notified = new Set(), shownNotifications = new Map();
function dayKey(d) { return `${d.getFullYear()}-${String(d.getMonth()+1).padStart(2,'0')}-${String(d.getDate()).padStart(2,'0')}`; }
function addDays(d,n) { const x=new Date(d); x.setDate(x.getDate()+n); return x; }
function validDate(v) { const d=new Date(v || NaN); return Number.isFinite(+d) ? d : null; }
function followUp(r) {
  if(r.kind!=='task'||r.done||r.deleted) return null;
  const end=validDate(r.end), start=validDate(r.start), created=validDate(r.created);
  return end || (start && new Date(+start+(r.estimatedMinutes||60)*60000)) || validDate(r.due && r.due+'T18:00:00') || (created && new Date(+created+86400000));
}
function dueTasks(all) { const blocked=new Set([...conflicts.values()].filter(c=>!c.resolved).flatMap(c=>[c.local.id,c.server.id]));return recoveryRequired?[]:all.filter(r=>{const d=followUp(r);return !blocked.has(r.id)&&d&&+d<=Date.now();}); }
function taskActions(container,r) {
  container.append(action('Yes',()=>mutate({...r,done:true})),action('Postpone',()=>taskDialog(r,true)),action('Delete',()=>mutate({...r,deleted:true})));
}
function detectedCalendarTasks(all){
  const activeTasks=all.filter(r=>r.kind==='task');
  return all.filter(r=>r.kind==='event'&&r.id.length<=119&&validDate(r.end)&&validDate(r.end)>addDays(new Date(),-7)&&/\b(workout|exercise|gym|homework|study|studying|assignment|revision|practice)\b/i.test(r.title)&&!(/\b(meeting|appointment|mass|church|lecture|service|class)\b/i.test(r.title))&&!records.has('work-'+r.id)&&!activeTasks.some(t=>t.title.toLowerCase()===r.title.toLowerCase()&&t.start===r.start));
}
function renderDetected(all,items){const suggestions=detectedCalendarTasks(all);if(!suggestions.length)return;const a=el('section');a.append(el('h2','Detected work on your calendar'),el('p','Track actionable work as a task. Original calendar events are unchanged.'));for(const r of suggestions){const c=el('article');c.append(el('h2',r.title),el('p',new Date(r.start).toLocaleString()),action('Track as task',()=>taskDialog({...newRecord('task',r.title,r.body,''),id:'work-'+r.id,start:r.start,end:r.end,source:'Calendar task · '+r.id,estimatedMinutes:Math.max(5,Math.round((validDate(r.end)-validDate(r.start))/60000))})));a.append(c);}items.append(a);}
function renderCompletionChecks(all,items) {
  const due=dueTasks(all), panel=el('section'); panel.id='completion-checks'; panel.append(el('h2','Completion checks'));
  if('Notification' in window) panel.append(action(Notification.permission==='granted'?'Browser notifications enabled':'Enable browser notifications', async()=>{ if(Notification.permission==='default') await Notification.requestPermission(); render(); refreshPrompts(); }));
  if(!due.length) panel.append(el('p','No tasks awaiting confirmation.'));
  for(const r of due) { const a=el('article'); a.append(el('h2','Did you finish '+r.title+'?')); taskActions(a,r); panel.append(a); }
  items.append(panel);
}
function refreshPrompts() {
  if(recoveryRequired || !token) return;
  const due=dueTasks([...records.values()]); const signature=due.map(r=>r.id+':'+r.revision).sort().join('|');
  if(signature!==lastPromptSignature){lastPromptSignature=signature;if(kind==='today' && !$('task-dialog').open)render();}
  const keys=new Set(due.map(r=>r.id+':'+followUp(r).toISOString()+':'+r.title));
  for(const [key,n] of shownNotifications)if(!keys.has(key)){n.close();shownNotifications.delete(key);}
  if(!('Notification' in window)||Notification.permission!=='granted')return;
  for(const r of due){const key=r.id+':'+followUp(r).toISOString()+':'+r.title;if(notified.has(key))continue;
    try {const n=new Notification('DayOS · Completion check',{body:'Did you finish '+r.title+'?',tag:r.id});n.onclick=()=>{window.focus();kind='today';render();n.close();};notified.add(key);shownNotifications.set(key,n);}catch{/* Some mobile browsers require a service worker. In-app controls remain available. */}
  }
}
function renderProgress(all,items){
  const tasks=all.filter(r=>r.kind==='task'), done=tasks.filter(r=>r.done), a=el('article');a.append(el('h2','Progress'),el('p',`${done.length} of ${tasks.length} tasks complete · ${tasks.length-done.length} open`));
  const bar=el('progress');bar.max=Math.max(1,tasks.length);bar.value=done.length;bar.setAttribute('aria-label','Task completion');a.append(bar,el('h3','Completion activity · last 84 days'));
  const counts=new Map();for(const r of done){const d=validDate(r.completedAt);if(d)counts.set(dayKey(d),(counts.get(dayKey(d))||0)+1);}
  const grid=el('div');grid.className='heatmap';for(let i=83;i>=0;i--){const date=dayKey(addDays(new Date(),-i)), n=counts.get(date)||0,b=el('span');b.className='heat-'+Math.min(n,4);b.title=`${date}: ${n} completed`;b.setAttribute('aria-label',b.title);grid.append(b);}a.append(grid,el('small','Historical completions without a recorded date are not plotted.'));items.append(a);
}
function renderAcademics(all,items){
  items.append(action('New subject',async()=>{const name=prompt('Subject name');if(name?.trim())await mutate(newRecord('subject',name.trim(),'',''));}));
  for(const subject of all.filter(r=>r.kind==='subject').sort((a,b)=>a.title.localeCompare(b.title))){const section=el('section');const tasks=all.filter(r=>r.kind==='task'&&r.project===subject.id&&!r.parent);section.append(el('h2',`${subject.title} · ${tasks.filter(r=>r.done).length}/${tasks.length} complete`),action('Edit subject',async()=>{const title=prompt('Subject name',subject.title);if(title?.trim())await mutate({...subject,title:title.trim()});}),action('New assignment / exam',()=>taskDialog({...newRecord('task','','',''),project:subject.id})));
    for(const task of tasks){const a=card(task);a.append(action('Plan study session',()=>{const now=new Date();taskDialog({...newRecord('task','Study: '+task.title,'',''),project:subject.id,parent:task.id,start:now.toISOString(),end:new Date(+now+3600000).toISOString(),estimatedMinutes:60});}));section.append(a);for(const session of all.filter(r=>r.kind==='task'&&r.parent===task.id)){const c=card(session);c.classList.add('study-session');section.append(c);}}
    items.append(section);
  }
}
function onDay(r,d){if(r.kind!=='task'&&r.kind!=='event')return false;if(r.kind==='task'&&r.due===dayKey(d))return true;const a=validDate(r.start),b=validDate(r.end)||a, day=new Date(d.getFullYear(),d.getMonth(),d.getDate()),next=addDays(day,1);return a&&(b>a?a<next&&b>day:a>=day&&a<next);}
function renderCalendar(all,items){
  const nav=el('div');nav.className='calendar-toolbar';for(const mode of ['Month','Day','3 days','Week','List']){const b=action(mode,()=>{calendarMode=mode;render();});b.setAttribute('aria-pressed',String(calendarMode===mode));nav.append(b);}
  function move(n){if(calendarMode==='Month'){calendarDate=new Date(calendarDate.getFullYear(),calendarDate.getMonth()+n,1);}else calendarDate=addDays(calendarDate,n*({'Day':1,'3 days':3,'Week':7,'List':30}[calendarMode]));render();}
  nav.append(action('Previous',()=>move(-1)),action('Today',()=>{calendarDate=new Date();render();}),action('Next',()=>move(1)));items.append(nav,el('h2',calendarDate.toLocaleDateString(undefined,{month:'long',year:'numeric',day:calendarMode==='Month'?undefined:'numeric'})));
  const entries=d=>all.filter(r=>onDay(r,d)).sort((a,b)=>a.start.localeCompare(b.start));
  const daySection=d=>{const a=el('section');a.className='calendar-day';a.append(el('h3',d.toLocaleDateString(undefined,{weekday:'long',month:'short',day:'numeric'})));for(const r of entries(d)){const b=el('div');b.className='calendar-entry '+(r.kind==='task'?'calendar-task':'calendar-event');const start=validDate(r.start),end=validDate(r.end);b.append(el('small',start?start.toLocaleTimeString([],{hour:'numeric',minute:'2-digit'})+(end?' – '+end.toLocaleTimeString([],{hour:'numeric',minute:'2-digit'}):''):'Due'),el('p',r.title));if(r.kind==='task')b.append(action(r.done?'Reopen':'Complete',()=>mutate({...r,done:!r.done})),action('Edit',()=>taskDialog(r)));a.append(b);}a.append(action('Add task',()=>taskDialog(newRecord('task','','',dayKey(d)))));return a;};
  if(calendarMode==='Month'){const grid=el('div');grid.className='month-grid';for(const day of ['Sun','Mon','Tue','Wed','Thu','Fri','Sat'])grid.append(el('small',day));const first=new Date(calendarDate.getFullYear(),calendarDate.getMonth(),1), last=new Date(calendarDate.getFullYear(),calendarDate.getMonth()+1,0), start=addDays(first,-first.getDay()), count=Math.ceil((first.getDay()+last.getDate())/7)*7;for(let i=0;i<count;i++){const d=addDays(start,i),n=entries(d).length,b=action(`${d.getDate()}${n?' · '+n:''}`,()=>{calendarDate=d;render();});b.setAttribute('aria-label',`${d.toDateString()}, ${n} items`);if(dayKey(d)===dayKey(calendarDate))b.setAttribute('aria-pressed','true');if(d.getMonth()!==first.getMonth())b.classList.add('other-month');grid.append(b);}items.append(grid,daySection(calendarDate));}
  else {const grid=el('div');grid.className=calendarMode==='List'?'calendar-list':'calendar-columns';const count={'Day':1,'3 days':3,'Week':7,'List':30}[calendarMode];const dates=Array.from({length:count},(_,i)=>addDays(calendarDate,i));
    if(calendarMode!=='List') { items.append(makeTimeline(all,dates),el('h2','Agenda & deadlines')); }
    for(let i=0;i<count;i++){const d=dates[i];if(calendarMode!=='List'||i===0||entries(d).length)grid.append(daySection(d));}items.append(grid);}

}
function timelineBlocks(all,d){
  const day=new Date(d.getFullYear(),d.getMonth(),d.getDate()),next=addDays(day,1),scale=1440/(next-day);
  const entries=all.filter(r=>['task','event'].includes(r.kind)&&!r.deleted).map(r=>{const a=validDate(r.start), b=validDate(r.end)||(a&&new Date(+a+1800000));return {r,a,b};}).filter(x=>x.a&&x.b>x.a&&x.a<next&&x.b>day).map(x=>({r:x.r,a:Math.max(0,(x.a-day)*scale),b:Math.min(1440,(x.b-day)*scale)})).sort((a,b)=>a.a-b.a||a.b-b.b||a.r.id.localeCompare(b.r.id));
  let result=[],group=[],ends=[],groupEnd=-1;
  function flush(){for(const b of group)result.push({...b,lanes:ends.length});group=[];ends=[];groupEnd=-1;}
  for(const x of entries){if(x.a>=groupEnd)flush();let lane=ends.findIndex(e=>e<=x.a);if(lane<0)lane=ends.length;ends[lane]=x.b;group.push({...x,lane});groupEnd=Math.max(groupEnd,x.b);}flush();return result;
}
function makeTimeline(all,dates){
  const scroll=el('div');scroll.className='timeline-scroll';const grid=el('div');grid.className='timeline-grid';const labels=el('div');labels.className='timeline-gutter';labels.append(el('h3','Time'));for(let h=0;h<24;h++)labels.append(el('div',String(h).padStart(2,'0')+':00'));grid.append(labels);
  for(const date of dates){const day=el('div');day.className='timeline-day';day.append(el('h3',date.toLocaleDateString(undefined,{weekday:'short',day:'numeric'})));const lane=el('div');lane.className='timeline-lane';
    for(const b of timelineBlocks(all,date)){const start=validDate(b.r.start),end=validDate(b.r.end),label=b.r.title+' · '+start.toLocaleTimeString([],{hour:'numeric',minute:'2-digit'})+(end?'–'+end.toLocaleTimeString([],{hour:'numeric',minute:'2-digit'}):'');const box=b.r.kind==='task'?action(b.r.title,()=>taskDialog(b.r)):el('div',b.r.title);box.className='timeline-block '+(b.r.kind==='task'?'timeline-task':'timeline-event')+(b.r.done?' done':'');box.title=label;box.setAttribute('aria-label',label);box.style.top=(b.a/14.4)+'%';box.style.height=((b.b-b.a)/14.4)+'%';box.style.left=(b.lane/b.lanes*100)+'%';box.style.width=(100/b.lanes)+'%';lane.append(box);}
    day.append(lane);grid.append(day);
  }scroll.append(grid);return scroll;
}
function taskDialog(r,postpone=false){
  const dialog=$('task-dialog');dialog.replaceChildren();const form=el('form');form.append(el('h2',postpone?'Postpone · '+r.title:(r.revision?'Edit task':'New task')));
  const field=(label,type,value)=>{const l=el('label',label),input=el('input');input.type=type;input.value=value??'';l.append(input);form.append(l);return input;};
  const title=field('Title','text',r.title);title.required=true;const body=field('Details','text',r.body);const due=field('Deadline','date',r.due);const estimate=field('Estimated minutes','number',r.estimatedMinutes||60);estimate.min=5;estimate.max=10080;
  const project=el('select'), pl=el('label','Subject / project');for(const p of [{id:'',title:'None'},...[...records.values()].filter(p=>!p.deleted&&['subject','project'].includes(p.kind))]){const o=el('option',p.title);o.value=p.id;project.append(o);}project.value=r.project;pl.append(project);form.append(pl);
  const local=d=>d?dayKey(d)+'T'+String(d.getHours()).padStart(2,'0')+':'+String(d.getMinutes()).padStart(2,'0'):'';
  const start=field('Start','datetime-local',local(validDate(r.start))),end=field('End','datetime-local',local(validDate(r.end)));
  if(postpone){ title.readOnly=true;body.readOnly=true;due.readOnly=true;estimate.readOnly=true;project.disabled=true;form.append(action('Extend +15 min',()=>extend(15)),action('Extend +30 min',()=>extend(30)),action('Extend +1 hour',()=>extend(60)),action('Reschedule',()=>{start.value=local(new Date());end.value=local(new Date(Date.now()+Number(estimate.value||60)*60000));}));}
  function extend(n){if(!start.value)start.value=local(new Date());end.value=local(new Date(Math.max(Date.now(),+(validDate(end.value)||new Date()))+n*60000));}
  const error=el('p');error.setAttribute('role','status');form.append(error);const save=el('button','Save');save.type='submit';form.append(save,action('Cancel',()=>dialog.close()));
  form.onsubmit=async e=>{e.preventDefault();const a=validDate(start.value),b=validDate(end.value);if((!!a!==!!b)||(a&&b<=a)){error.textContent='Choose a valid start and end.';return;}
    const overlaps=a?[...records.values()].filter(t=>t.id!==r.id&&!t.deleted&&!t.done&&['event','task'].includes(t.kind)&&validDate(t.start)<b&&validDate(t.end)>a):[];
    if(overlaps.length&&!confirm('Overlaps: '+overlaps.map(x=>x.title).join(', ')+'. Save anyway?'))return;
    save.disabled=true;try{if(await mutate({...r,title:title.value.trim(),body:body.value,due:due.value,project:project.value,estimatedMinutes:Number(estimate.value),start:a?a.toISOString():'',end:b?b.toISOString():''}))dialog.close();else error.textContent='Edit not confirmed. Check sync or recovery.';}finally{save.disabled=false;}};
  dialog.append(form);dialog.showModal();
}
async function tickDialog(){const dialog=$('task-dialog');dialog.replaceChildren();const status=el('p','Checking TickTick…');dialog.append(el('h2','TickTick'),status,action('Close',()=>dialog.close()));dialog.showModal();
 async function get(refresh=false){try{const res=await fetch('/api/ticktick/'+(refresh?'refresh':'status'),{method:refresh?'POST':'GET',headers:{Authorization:'Bearer '+token},cache:'no-store',redirect:'error',signal:AbortSignal.timeout(10000)});if(!res.ok)throw Error('HTTP '+res.status);const data=await res.json();status.textContent=data.enabled?data.message+(data.lastSuccess?' · Last success '+data.lastSuccess:''):'Not configured on server. See docs/INTEGRATIONS.md in the source.';if(data.running||data.message==='Refresh queued'){await new Promise(r=>setTimeout(r,1500));if(dialog.open)void get();}}catch(e){status.textContent=e.message;}}
 dialog.append(action('Import now',()=>get(true)),action('Check status',()=>get()));await get();}
async function importChats(){
  const input=el('input');input.type='file';input.accept='.json,application/json';input.onchange=async()=>{const f=input.files[0];if(!f||f.size>100000000){alert('Choose conversations.json under 100 MB.');return;}try{const chats=JSON.parse(await f.text());if(!Array.isArray(chats))throw Error('Expected conversations.json');let imported=0;
    const hash=async text=>Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(text))),x=>x.toString(16).padStart(2,'0')).join('');
    for(const c of chats){const id=c.id||c.conversation_id;if(typeof id!=='string'||!c.mapping||!c.current_node)continue;let node=c.current_node,seen=new Set(),lines=[];while(node&&!seen.has(node)&&Object.hasOwn(c.mapping,node)){seen.add(node);const n=c.mapping[node],m=n.message; if(['user','assistant'].includes(m?.author?.role)&&Array.isArray(m.content?.parts)){const text=m.content.parts.filter(p=>typeof p==='string').join('\n');if(text)lines.push(m.author.role+': '+text);}node=n.parent;}
      const text=lines.reverse().join('\n\n'), chars=Array.from(text);for(let i=0;i<chars.length;i+=40000){const part=i/40000,recordID='chat-'+await hash(part===0?id:id+':'+part);const existing=records.get(recordID);if(existing?.deleted)continue;const r={...newRecord('source',String(c.title||'ChatGPT conversation').slice(0,240)+(part?' · Part '+(part+1):''),chars.slice(i,i+40000).join(''),''),id:recordID,source:'ChatGPT export',created:typeof c.update_time==='number'&&validDate(c.update_time*1000)?new Date(c.update_time*1000).toISOString():new Date().toISOString()};if(existing){r.revision=existing.revision;r.created=existing.created;r.project=existing.project;if(existing.body===r.body&&existing.title===r.title)continue;}if(!await mutate(r))throw Error('Import paused; resolve the pending write before retrying.');imported++;}
    }alert(imported+' conversation parts imported.');}catch(e){alert(e.message);}};input.click();
}
// Persist only on HTTPS. Storage restrictions still allow a tab-only connection.
const tokenKey = 'dayos.deviceToken';
function savedToken() {
  try { return location.protocol === 'https:' ? localStorage.getItem(tokenKey) : null; }
  catch { return null; }
}
function rememberToken(value) {
  if (location.protocol !== 'https:') return;
  try {
    if (value) localStorage.setItem(tokenKey, value);
    else localStorage.removeItem(tokenKey);
  } catch { /* Browser storage is unavailable. */ }
}
async function connect(value, restoring = false) {
  if (!value || token || $('connect').disabled) return;
  $('connect').disabled = true;
  token = value;
  try {
    await api('changes?after=0');
    if (!restoring) rememberToken(value);
    $('token').value = '';
    $('login').hidden = true;
    $('workspace').hidden = false;
    $('logout').hidden = false;
    await sync();
    clearInterval(timer);
    timer = setInterval(sync, 1000);
  } catch (e) {
    if (restoring && e.status === 401 && savedToken() === value) rememberToken(null);
    token = '';
    $('status').textContent = e.message;
  } finally { $('connect').disabled = false; }
}
$('connect').onclick = () => connect($('token').value.trim());
const hasUnsavedVersions = () => pending || recoveryRequired || recovery.some(item => !item.choice);
$('logout').onclick = () => {
  if (hasUnsavedVersions() && !confirm('Leave and lose unsaved versions in this browser tab?')) return;
  rememberToken(null);
  location.reload();
};
void connect(savedToken(), true);
$('retry').onclick = async () => { if (await sendPending()) await sync(); };
$('search').oninput = render;
window.addEventListener('beforeunload', e => { if (hasUnsavedVersions()) { e.preventDefault(); e.returnValue = ''; } });
document.querySelectorAll('[data-kind]').forEach(b => b.onclick = () => { kind = b.dataset.kind; $('search').value = ''; render(); });
$('new').onsubmit = async e => { e.preventDefault(); if (await mutate(newRecord(kind, $('title').value.trim(), $('body').value, $('due').value))) $('new').reset(); };
window.addEventListener('online', () => token ? sync() : connect(savedToken(), true));
document.addEventListener('visibilitychange', () => { if (!document.hidden) void sync(); });
