'use strict';
const $ = id => document.getElementById(id);
let token = '', cursor = 0, records = new Map(), conflicts = new Map(), kind = 'today', busy = false, timer = null, pending = null, writing = false;
const el = (tag, text) => { const n = document.createElement(tag); if (text !== undefined) n.textContent = text; return n; };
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
    do {
      p = await api('changes?after=' + cursor);
      history = p.history;
      for (const c of p.changes) { if (c.record) applyRecord(c.record); if (c.conflict) applyConflict(c.conflict); }
      cursor = p.cursor;
    } while (p.more);
    $('status').textContent = 'Synced · ' + new Date().toLocaleTimeString();
    render();
  } catch (e) {
    if (e instanceof HistoryChanged) pauseForRecovery();
    else $('status').textContent = e.message + ' · retrying';
  }
  finally { busy = false; }
}
function newRecord(k, t, b, d) { return { id: crypto.randomUUID(), kind: k, title: t, body: b, project: '', due: d, start: '', end: '', done: false, deleted: false, source: 'Web', model: '', created: new Date().toISOString(), revision: 0 }; }
async function sendPending() {
  if (!pending || writing || busy || recoveryRequired || !history) return false;
  writing = true;
  try {
    applyResult(await api('mutations', pending));
    pending = null; $('retry').hidden = true; render(); return true;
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
      $('retry').hidden = false;
    }
    return false;
  }
  finally { writing = false; }
}
async function mutate(r) {
  if (recoveryRequired || !history || busy) {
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
  if (r.kind === 'task') a.append(action(r.done ? 'Reopen' : 'Complete', () => mutate({ ...r, done: !r.done })));
  if (['task', 'project'].includes(r.kind) || (r.kind === 'source' && r.source === 'Web')) a.append(action('Edit', async () => {
    const title = prompt('Title', r.title); if (title === null || !title.trim()) return;
    const body = prompt('Details', r.body); if (body === null) return;
    const due = r.kind === 'task' ? prompt('Due date (YYYY-MM-DD or empty)', r.due) : r.due;
    if (due !== null) await mutate({ ...r, title: title.trim(), body, due });
  }));
  a.append(action('Delete', () => { if (confirm('Delete this record?')) mutate({ ...r, deleted: true }); }));
  return a;
}
function diff(c) {
  const fields = ['title', 'body', 'project', 'due', 'start', 'end', 'done', 'deleted', 'source', 'model'];
  return fields.filter(k => c.local[k] !== c.server[k]).map(k => k === 'body' ? 'Details differ' : `${k}: ${c.server[k] || 'None'} → ${c.local[k] || 'None'}`);
}
function activeOverview(all) {
  const over = all.filter(r => r.kind === 'overview').sort((a, b) => b.created.localeCompare(a.created));
  const selected = all.find(r => r.id === 'active-overview');
  return over.find(r => r.id === selected?.body) || over[0];
}
function render() {
  const all = [...records.values()].filter(r => !r.deleted), items = $('items'); items.replaceChildren();
  $('heading').textContent = ({ today: 'Today', task: 'Tasks', project: 'Projects', event: 'Calendar', source: 'Inbox', overview: 'Overviews', conflict: 'Conflicts', recovery: 'Recovery' })[kind];
  $('date').textContent = new Date().toLocaleDateString(undefined, { dateStyle: 'full' });
  $('new').hidden = !['task', 'project', 'source'].includes(kind); $('summary').replaceChildren();
  document.querySelectorAll('[data-kind]').forEach(b => b.setAttribute('aria-current', String(b.dataset.kind === kind)));
  const query = $('search').value.trim().toLowerCase();
  if (kind === 'recovery') { renderRecovery(items); return; }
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
    const events = all.filter(r => r.kind === 'event' && new Date(r.start).toDateString() === new Date().toDateString()).sort((a, b) => a.start.localeCompare(b.start));
    for (const [n, t] of [[tasks.length, 'open tasks'], [all.filter(r => r.kind === 'project').length, 'projects'], [events.length, 'events today']]) $('summary').append(el('span', n + ' ' + t));
    const active = activeOverview(all);
    items.append(el('h2', 'Daily briefing'));
    if (active) items.append(card(active)); else items.append(el('p', 'Generate an overview on your Apple device. It will appear here after synchronization.'));
    const suggestions = all.filter(r => r.kind === 'suggestion' && !r.done && r.source === active?.id);
    if (suggestions.length) { items.append(el('h2', 'Suggested actions')); for (const r of suggestions) { const a = card(r); a.append(action('Add task', async () => { const id = 'task-' + r.id; if (!records.has(id)) { const ok = await mutate({ ...newRecord('task', r.title, r.body, r.due), id, source: 'Approved AI suggestion' }); if (!ok) return; } await mutate({ ...r, done: true }); })); a.append(action('Dismiss', () => mutate({ ...r, done: true }))); items.append(a); } }
    items.append(el('h2', 'Next tasks')); if (!tasks.length) items.append(el('p', 'No open tasks.')); tasks.slice(0, 12).forEach(r => items.append(card(r)));
    items.append(el('h2', 'Calendar today')); if (!events.length) items.append(el('p', 'No imported events today.')); events.forEach(r => items.append(card(r))); return;
  }
  const filtered = all.filter(r => r.kind === kind && (!query || (r.title + '\n' + r.body).toLowerCase().includes(query))).sort((a, b) => kind === 'event' ? a.start.localeCompare(b.start) : b.created.localeCompare(a.created));
  if (!filtered.length) items.append(el('p', 'No matching records.'));
  for (const r of filtered) {
    const a = card(r);
    if (kind === 'overview') a.append(action('Make active', () => { const s = records.get('active-overview') || { ...newRecord('setting', 'Active overview', '', ''), id: 'active-overview' }; mutate({ ...s, deleted: false, body: r.id }); }));
    items.append(a);
  }
}
$('connect').onclick = async () => {
  if (!($('token').value.trim()) || $('connect').disabled) return;
  $('connect').disabled = true;
  token = $('token').value.trim();
  try {
    await api('changes?after=0');
    $('token').value = '';
    $('login').hidden = true;
    $('workspace').hidden = false;
    $('logout').hidden = false;
    await sync();
    clearInterval(timer);
    timer = setInterval(sync, 3000);
  } catch (e) {
    token = '';
    $('status').textContent = e.message;
  } finally { $('connect').disabled = false; }
};
const hasUnsavedVersions = () => pending || recoveryRequired || recovery.some(item => !item.choice);
$('logout').onclick = () => {
  if (!hasUnsavedVersions() || confirm('Leave and lose unsaved versions in this browser tab?')) location.reload();
};
$('retry').onclick = async () => { if (await sendPending()) await sync(); };
$('search').oninput = render;
window.addEventListener('beforeunload', e => { if (hasUnsavedVersions()) { e.preventDefault(); e.returnValue = ''; } });
document.querySelectorAll('[data-kind]').forEach(b => b.onclick = () => { kind = b.dataset.kind; $('search').value = ''; render(); });
$('new').onsubmit = async e => { e.preventDefault(); if (await mutate(newRecord(kind, $('title').value.trim(), $('body').value, $('due').value))) $('new').reset(); };
