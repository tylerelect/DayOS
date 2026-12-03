'use strict';
const $ = id => document.getElementById(id);
// In-memory replica and transport state. The edit journal is the durable write queue.
let token = '';
let cursor = 0;
let records = new Map();
let conflicts = new Map();
let kind = 'today';
let busy = false;
let timer = null;
let outbox = [];
let writing = false;

// Imported text is never treated as HTML.
const el = (tag, text) => {
    const node = document.createElement(tag);
    if (text !== undefined) node.textContent = text;
    return node;
};

// SVG geometry is static and inherits the foreground color in both appearances.
const PENCIL_PATHS = ['M21.174 6.812a1 1 0 0 0-3.986-3.987L3.842 16.174a2 2 0 0 0-.5.83l-1.321 4.352a.5.5 0 0 0 .623.622l4.353-1.32a2 2 0 0 0 .83-.497z', 'm15 5 4 4'];
function pencilIcon() {
    const ns = 'http://www.w3.org/2000/svg';
    const svg = document.createElementNS(ns, 'svg');
    const attributes = { class: 'button-icon', viewBox: '0 0 24 24', fill: 'none', stroke: 'currentColor', 'stroke-width': '2', 'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true', focusable: 'false' };
    for (const [key, value] of Object.entries(attributes))
        svg.setAttribute(key, value);
    for (const d of PENCIL_PATHS) {
        const path = document.createElementNS(ns, 'path');
        path.setAttribute('d', d);
        svg.append(path);
    }
    return svg;
}
let retryAfter = 0, lastRenderDay = '', lastPlanSignature = '';
// A failed paged pull can advance the cursor before rendering its changes.
let lastRenderedCursor = -1;
let history = null, recoveryRequired = false, recovery = [];
// Appearance preferences are browser-local, independent of login and the edit journal.
const BUTTON_THEME_KEY = 'dayos.buttonTheme';
// Keep legacy preset IDs so existing browser preferences continue to work.
const BUTTON_THEMES = Object.freeze({
    red: ['Red', '#dc2626'], orange: ['Orange', '#ea580c'], yellow: ['Yellow', '#eab308'],
    green: ['Green', '#16a34a'], blue: ['Blue', '#2563eb'], indigo: ['Indigo', '#4f46e5'],
    violet: ['Violet', '#9333ea'], ocean: ['Ocean', '#177e79'], slate: ['Slate', '#2f3645'],
    midnight: ['Midnight', '#0f172a'], frost: ['Frost', '#e5eef4']
});
function validButtonTheme(value) {
    if (typeof value !== 'string') return 'ocean';
    if (Object.hasOwn(BUTTON_THEMES, value)) return value;
    return value.length === 7 && /^#[0-9a-f]{6}$/i.test(value) ? value.toLowerCase() : 'ocean';
}
function buttonThemeColor(value) {
    value = validButtonTheme(value);
    return BUTTON_THEMES[value]?.[1] || value;
}
// WCAG relative luminance: choose the higher-contrast black or white label.
// For any opaque sRGB fill this gives at least 4.5:1 contrast.
function buttonTextColor(hex) {
    const channels = [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16) / 255)
        .map(v => v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);
    const luminance = channels[0] * 0.2126 + channels[1] * 0.7152 + channels[2] * 0.0722;
    return (luminance + 0.05) / 0.05 >= 1.05 / (luminance + 0.05) ? '#000000' : '#ffffff';
}
function paintButtonTheme(element, hex) {
    // CSSOM property assignment works with style-src 'self'; never interpolate user CSS.
    element.style.setProperty('--button-bg', hex);
    const foreground = buttonTextColor(hex);
    element.style.setProperty('--button-text', foreground);
    element.style.setProperty('--button-hover-target', foreground === '#000000' ? '#ffffff' : '#000000');
}
function applyButtonTheme(value) {
    value = validButtonTheme(value);
    const root = document.documentElement;
    root.dataset.buttonTheme = value;
    paintButtonTheme(root, buttonThemeColor(value));
}
function saveButtonTheme(value) {
    value = validButtonTheme(value);
    applyButtonTheme(value);
    try {
        localStorage.setItem(BUTTON_THEME_KEY, value);
        return true;
    }
    catch {
        return false; // The theme still works for this page when storage is blocked.
    }
}
function loadButtonTheme() {
    try {
        return validButtonTheme(localStorage.getItem(BUTTON_THEME_KEY));
    }
    catch {
        return 'ocean';
    }
}
// Persist only unsent operations and recovery evidence, not the entire imported workspace.
// An origin-wide Web Lock prevents two remembered tabs from overwriting each other's journal.
let journalKey = null, releaseJournal = null, journalError = false;
function persistJournal() {
    if (!journalKey)
        return true;
    try {
        localStorage.setItem(journalKey, JSON.stringify({ version: 1, history, outbox, recoveryRequired, recovery }));
        journalError = false;
        return true;
    }
    catch {
        journalError = true;
        $('status').textContent = 'Browser storage failed · edits paused until storage is available';
        return false;
    }
}
// Acquire exclusive journal ownership before reading pending operations. The token hash scopes the key without storing the raw token in its name.
async function openJournal(value) {
    if (location.protocol !== 'https:' || !navigator.locks || !crypto.subtle)
        return false;
    const key = 'dayos.journal.' + Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(value))), b => b.toString(16).padStart(2, '0')).join('');
    const acquired = await new Promise((resolve, reject) => {
        void navigator.locks.request('dayos.workspace.journal', { ifAvailable: true }, async (lock) => {
            if (!lock) {
                resolve(false);
                return;
            }
            await new Promise(unlock => { releaseJournal = unlock; resolve(true); });
        }).catch(reject);
    });
    if (!acquired)
        throw Error('Another DayOS tab is open. Close it before using remembered login here.');
    try {
        let raw;
        try {
            raw = localStorage.getItem(key);
        }
        catch {
            releaseJournal?.();
            releaseJournal = null;
            return false;
        }
        if (raw) {
            const saved = JSON.parse(raw);
            if (saved.version !== 1 || !Array.isArray(saved.outbox) || !Array.isArray(saved.recovery) || (saved.history !== null && typeof saved.history !== 'string') || typeof saved.recoveryRequired !== 'boolean' || saved.outbox.some(m => !m || typeof m.id !== 'string' || !Number.isSafeInteger(m.base) || !m.record || typeof m.record.id !== 'string' || m.base !== m.record.revision) || (saved.outbox.length && !saved.history))
                throw Error('Saved edit journal is invalid. Do not clear browser storage; export it for recovery.');
            history = saved.history;
            outbox = saved.outbox;
            recovery = saved.recovery;
            recoveryRequired = saved.recoveryRequired;
        }
        else {
            try {
                localStorage.setItem(key, JSON.stringify({ version: 1, history: null, outbox: [], recoveryRequired: false, recovery: [] }));
            }
            catch {
                releaseJournal?.();
                releaseJournal = null;
                return false;
            }
        }
        journalKey = key;
        retryAfter = Date.now();
        return true;
    }
    catch (e) {
        releaseJournal?.();
        releaseJournal = null;
        throw e;
    }
}
function queued(id) { return outbox.some(m => m.record.id === id); }
function queueLabel() { return outbox.length ? ' · ' + outbox.length + ' pending ' + (journalKey ? '(saved on this browser)' : '(this tab only)') : ''; }
function syncStatus(message) {
    const status = $('status'), label = message + queueLabel();
    // Keep an unchanged heartbeat from replacing the live region's text node.
    if (status.textContent !== label)
        status.textContent = label;
    const retry = $('retry'), hideRetry = outbox.length === 0;
    if (retry.hidden !== hideRetry)
        retry.hidden = hideRetry;
}
function visibleRecords() { const result = new Map(records); for (const m of outbox)
    result.set(m.record.id, m.record); return [...result.values()]; }
const PROFILE_FILTER_KEY = 'dayos.profileFilter';
function profilePreferences() {
    try {
        const value = JSON.parse(localStorage.getItem(PROFILE_FILTER_KEY) || '{"all":true,"School":true,"Work":true,"Personal":true}');
        return { all: value.all !== false, School: value.School !== false, Work: value.Work !== false, Personal: value.Personal !== false };
    } catch { return { all: true, School: true, Work: true, Personal: true }; }
}
function profileVisible(record) {
    const preference = profilePreferences();
    if (preference.all) return true;
    const profile = record.profile || (record.parent ? records.get(record.parent)?.profile : '');
    return !profile || preference[profile] !== false;
}

// ── Transport and revision handling ──

class HistoryChanged extends Error {
}
async function api(path, body, proof = history) {
    const headers = { Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' };
    if (proof)
        headers['DayOS-History'] = proof;
    const response = await fetch('/api/sync/' + path, { method: body ? 'POST' : 'GET', headers, body: body ? JSON.stringify(body) : undefined, cache: 'no-store', redirect: 'error', signal: AbortSignal.timeout(10000) });
    if (response.status === 412)
        throw new HistoryChanged();
    if (!response.ok) {
        const error = Error('Request failed: ' + response.status);
        error.status = response.status;
        throw error;
    }
    const result = await response.json();
    if (!result.history)
        throw Error('Server does not support restore-safe sync.');
    if (result.reset)
        throw new HistoryChanged();
    return result;
}
function pauseForRecovery() {
    recoveryRequired = true;
    kind = 'recovery';
    persistJournal();
    $('status').textContent = 'Sync paused · review workspace recovery';
    render();
}
function applyRecord(r) { if (r?.kind && (records.get(r.id)?.revision ?? -1) <= r.revision)
    records.set(r.id, r); }
function applyConflict(c) {
    const known = conflicts.get(c.id);
    if (!known || (!known.resolved && known.server.revision <= c.server.revision))
        conflicts.set(c.id, c);
}
function applyResult(r) { history = r.history; if (r.record)
    applyRecord(r.record); if (r.conflict) {
    applyConflict(r.conflict);
    applyRecord(r.conflict.server);
} }
// Pull authoritative revisions before flushing writes. Never overlap a pull with an in-flight mutation.
async function sync() {
    if (busy || !token || writing || recoveryRequired)
        return;
    busy = true;
    try {
        let p;
        do {
            const previousHistory = history;
            p = await api('changes?after=' + cursor);
            history = p.history;
            for (const c of p.changes) {
                if (c.record)
                    applyRecord(c.record);
                if (c.conflict)
                    applyConflict(c.conflict);
            }
            cursor = p.cursor;
            // A later page can fail. Keep the checkpoint for every page already applied.
            if ((previousHistory !== history || journalError) && !persistJournal())
                return;
        } while (p.more);
        syncStatus('Synced');
        if (lastRenderedCursor !== cursor || !$('items').children.length || lastRenderDay !== dayKey(new Date()))
            render();
        else if (kind === 'today' && !document.querySelector('dialog[open]')) {
            const now = new Date(), { tasks, events } = todayRecords(visibleRecords(), now);
            if (planSignature(dailyPlan(tasks, events, now)) !== lastPlanSignature)
                render();
        }
        refreshPrompts();
    }
    catch (e) {
        if (e instanceof HistoryChanged)
            pauseForRecovery();
        else
            syncStatus(e.message + ' · retrying');
    }
    finally {
        busy = false;
        if (outbox.length && !writing && !recoveryRequired && !journalError && Date.now() >= retryAfter)
            void sendPending();
    }
}
function newRecord(k, t, b, d) { return { id: crypto.randomUUID(), kind: k, title: t, body: b, project: '', due: d, start: '', end: '', done: false, deleted: false, source: 'Web', model: '', created: new Date().toISOString(), revision: 0 }; }
// Replay the original mutation ID and payload until the server acknowledges it. A lost response is not permission to invent a new operation.
async function sendPending() {
    if (!outbox.length || writing || busy || recoveryRequired || !history || !persistJournal())
        return false;
    const operation = outbox[0];
    writing = true;
    try {
        const result = await api('mutations', operation);
        applyResult(result);
        outbox.shift();
        if (!persistJournal()) {
            outbox.unshift(operation);
            return false;
        } // replay the identical receipt if the commit could not be saved
        retryAfter = 0;
        syncStatus('Synced');
        render();
        if (result.conflict && !result.conflict.resolved) {
            syncStatus('Edit preserved as a conflict. Review both versions.');
            return false;
        }
        return true;
    }
    catch (e) {
        if (e instanceof HistoryChanged)
            pauseForRecovery();
        else if (e.status === 400 || e.status === 409) {
            const item = { record: operation.record, mutation: operation, origin: 'Rejected edit', rejection: e.status === 400 ? 'The server rejected the record. Review the fields before retrying.' : 'The server already used this operation ID for different content.' };
            recovery.push(item);
            outbox.shift();
            if (!persistJournal()) {
                outbox.unshift(operation);
                recovery.pop();
                return false;
            }
            syncStatus('Edit moved to Recovery.');
            render();
        }
        else {
            syncStatus(e.message + ' · retrying pending edits');
            retryAfter = Date.now() + 5000;
        }
        return false;
    }
    finally {
        writing = false;
    }
}
// Durable browsers acknowledge only persisted edits. Tab-only sessions wait for server confirmation.
async function mutate(r) {
    if (recoveryRequired || !history) {
        syncStatus(recoveryRequired ? 'Review workspace recovery before writing.' : 'Sync is in progress. Try again shortly.');
        return false;
    }
    if (queued(r.id)) {
        syncStatus('This record already has an outstanding edit. Wait for sync before editing it again.');
        return false;
    }
    if (!journalKey && (outbox.length || writing)) {
        syncStatus('Retry the pending write before making another change.');
        return false;
    }
    const encoder = new TextEncoder();
    if (encoder.encode(r.title).length > 1000 || encoder.encode(r.body).length > 200000) {
        syncStatus('Title or details exceed the server size limit.');
        return false;
    }
    const operation = { id: crypto.randomUUID(), base: r.revision, record: structuredClone(r) };
    outbox.push(operation);
    if (!persistJournal()) {
        outbox.pop();
        return false;
    }
    // Only acknowledge queued offline edits when storage committed successfully.
    if (journalKey) {
        syncStatus('Edit saved locally');
        render();
    }
    while (busy && !recoveryRequired)
        await new Promise(resolve => setTimeout(resolve, 50));
    if (recoveryRequired)
        return false;
    if (outbox[0] !== operation || writing)
        return !!journalKey;
    const success = await sendPending();
    if (success)
        await sync();
    return success || !!(journalKey && !journalError && !recoveryRequired && outbox.includes(operation));
}
// Server history changed (for example after backup restore). Preserve local versions for explicit recovery rather than silently replaying stale revisions.
async function loadRestoredWorkspace() {
    if (!recoveryRequired || busy || writing)
        return;
    busy = true;
    try {
        let nextCursor = 0, nextHistory = null, page;
        const nextRecords = new Map(), nextConflicts = new Map();
        do {
            page = await api('changes?after=' + nextCursor, undefined, nextHistory);
            nextCursor = page.cursor;
            nextHistory = page.history;
            for (const c of page.changes) {
                if (c.record)
                    nextRecords.set(c.record.id, c.record);
                if (c.conflict)
                    nextConflicts.set(c.conflict.id, c.conflict);
            }
        } while (page.more);
        const recoveryStart = recovery.length;
        const preserve = (record, origin, mutation) => {
            if (!record.kind)
                return;
            const server = nextRecords.get(record.id);
            if (mutation || !server || Object.keys(record).some(key => key !== 'revision' && record[key] !== server[key])) {
                recovery.push({ record, origin, mutation });
            }
        };
        for (const m of outbox)
            preserve(m.record, 'Pending edit', m);
        for (const record of records.values())
            preserve(record, 'Previously synced record');
        for (const conflict of conflicts.values()) {
            if (JSON.stringify(nextConflicts.get(conflict.id)) !== JSON.stringify(conflict)) {
                preserve(conflict.local, 'Previous conflict');
                preserve(conflict.server, 'Previous conflict');
            }
        }
        const old = { records, conflicts, history, cursor, outbox, recoveryRequired, recovery: recovery.slice(0, recoveryStart) };
        records = nextRecords;
        conflicts = nextConflicts;
        history = nextHistory;
        cursor = nextCursor;
        outbox = [];
        recoveryRequired = false;
        if (!persistJournal()) {
            ({ records, conflicts, history, cursor, outbox, recoveryRequired, recovery } = old);
            return;
        }
        $('retry').hidden = true;
        $('status').textContent = 'Workspace loaded · review recovered versions';
        render();
    }
    catch (error) {
        $('status').textContent = error instanceof HistoryChanged
            ? 'Server history changed again. Your pending versions remain preserved.'
            : error.message;
    }
    finally {
        busy = false;
    }
}

// ── Recovery and record presentation ──

function renderRecovery(items) {
    if (recoveryRequired) {
        items.append(el('p', 'The server history changed. Pending edits remain preserved for comparison.'), action('Load server workspace for comparison', loadRestoredWorkspace));
        return;
    }
    for (const m of outbox) {
        const a = el('article');
        a.append(el('h2', m.record.title), el('p', 'Pending synchronization · ' + (journalKey ? 'saved locally' : 'this tab only')), el('p', JSON.stringify(m.record, null, 2)));
        items.append(a);
    }
    const unresolved = recovery.filter(item => !item.choice);
    if (!unresolved.length)
        items.append(el('p', 'No versions to review.'));
    for (const item of unresolved) {
        const server = records.get(item.record.id);
        const card = el('article');
        const details = el('details');
        details.append(el('summary', 'Compare both versions'), el('p', 'This tab: ' + JSON.stringify(item.record, null, 2)), el('p', server ? 'Server: ' + JSON.stringify(server, null, 2) : 'Record absent on server'));
        card.append(el('h2', item.record.title), el('p', item.origin));
        if (item.rejection)
            card.append(el('p', item.rejection));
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
                        if (!title?.trim())
                            return;
                        const body = prompt('Details', record.body);
                        if (body === null)
                            return;
                        record.title = title.trim();
                        record.body = body;
                    }
                    if (!await mutate(record))
                        return;
                }
                item.choice = choice;
                if (!persistJournal()) {
                    delete item.choice;
                    return;
                }
                render();
            }));
        }
        items.append(card);
    }
    const reviewed = recovery.filter(item => item.choice);
    if (reviewed.length) {
        const details = el('details');
        details.append(el('summary', 'Recovery history'));
        for (const item of reviewed)
            details.append(el('p', item.choice + ': ' + JSON.stringify(item.record, null, 2)));
        items.append(details);
    }
}
// All dynamic actions use the same accessible native button construction.
function action(label, fn, iconName) {
    const button = el('button');
    button.type = 'button';
    if (iconName === 'pencil') button.append(pencilIcon());
    button.append(document.createTextNode(label));
    button.onclick = fn;
    return button;
}

function generationDetails(r) {
    const metadata = records.get('provenance-' + r.id);
    if (!metadata || metadata.deleted || metadata.kind !== 'setting')
        return null;
    try {
        const value = JSON.parse(metadata.body);
        if (!value || typeof value.device !== 'string' || typeof value.capturedAt !== 'string'
            || typeof value.promptFingerprint !== 'string' || !Array.isArray(value.sources))
            return null;
        const panel = el('details');
        panel.append(el('summary', 'Generation details'), el('p', value.device + ' · ' + value.capturedAt), el('p', 'Prompt fingerprint: ' + value.promptFingerprint.slice(0, 12)));
        for (const source of value.sources) {
            if (!source || typeof source.id !== 'string' || !Number.isSafeInteger(source.revision))
                continue;
            const current = records.get(source.id);
            const label = current && !current.deleted ? current.title : source.id;
            panel.append(el('p', label + ' · revision ' + source.revision + (source.focused === true ? ' · focused source' : '')));
        }
        return panel;
    }
    catch {
        return null;
    }
}
function card(r) {
    const a = el('article');
    const h = el('h2', r.title);
    if (r.done)
        h.className = 'done';
    a.append(h);
    if (queued(r.id))
        a.append(el('small', 'Pending synchronization'));
    if (r.body && r.kind !== 'overview')
        a.append(el('p', r.body));
    if (r.kind === 'overview')
        a.append(action('View overview', () => viewOverview(r)));
    const project = records.get(r.project)?.title;
    a.append(el('small', [r.due && 'Due ' + r.due, r.start && (isAllDay(r) ? 'All day · ' + dayKey(validDate(r.start)) : validDate(r.start)?.toLocaleString()), project, r.source, r.model].filter(Boolean).join(' · ')));
    if (r.kind === 'overview') {
        const details = generationDetails(r);
        if (details)
            a.append(details);
    }
    if (r.kind === 'event')
        a.append(action('Edit', () => eventDialog(r)));
    if (r.kind === 'task') {
        a.append(action(r.done ? 'Reopen' : 'Complete', () => mutate({ ...r, done: !r.done })));
        if (!r.done)
            a.append(action('Postpone / schedule', () => taskDialog(r, true)));
    }
    if (['task', 'project', 'subject'].includes(r.kind) || (r.kind === 'source' && r.source === 'Web'))
        a.append(action('Edit', async () => {
            if (r.kind === 'task') {
                taskDialog(r);
                return;
            }
            const title = prompt('Title', r.title);
            if (title === null || !title.trim())
                return;
            const body = prompt('Details', r.body);
            if (body === null)
                return;
            const due = r.kind === 'task' ? prompt('Due date (YYYY-MM-DD or empty)', r.due) : r.due;
            if (due !== null)
                await mutate({ ...r, title: title.trim(), body, due });
        }));
    a.append(action('Delete', () => { if (confirm('Delete this record?'))
        mutate({ ...r, deleted: true }); }));
    return a;
}
function diff(c) {
    const fields = ['title', 'body', 'project', 'due', 'start', 'end', 'done', 'deleted', 'source', 'model', 'parent', 'estimatedMinutes', 'allDay', 'calendarOverride', 'profile', 'recurrence', 'appleLink', 'appleApproved', 'appleTarget'];
    return fields.filter(k => c.local[k] !== c.server[k]).map(k => k === 'body' ? 'Details differ' : `${k}: ${c.server[k] || 'None'} → ${c.local[k] || 'None'}`);
}
function activeOverview(all) {
    const over = all.filter(r => r.kind === 'overview').sort((a, b) => b.created.localeCompare(a.created));
    const selected = all.find(r => r.id === 'active-overview');
    return over.find(r => r.id === selected?.body) || over[0];
}
// Render from the server snapshot plus optimistic pending edits. Network polling does not recreate the DOM unless a revision or relevant date changes.
function render() {
    lastRenderedCursor = cursor;
    lastRenderDay = dayKey(new Date());
    const visible = visibleRecords(), all = visible.filter(r => !r.deleted && profileVisible(r)), items = $('items');
    const keepSettings = kind === 'settings' && items.dataset.view === 'settings' && items.children.length > 0;
    if (!keepSettings) items.replaceChildren();
    const hasTrash = visible.some(r => r.deleted || (r.kind === 'setting' && r.id.startsWith('recurrence-review-') && r.body === 'dismissed' && !r.deleted));
    $('trash-nav').dataset.hasItems = String(hasTrash);
    items.dataset.view = kind;
    $('heading').textContent = ({ today: 'Today', task: 'Tasks', project: 'Projects', event: 'Calendar', source: 'Inbox', overview: 'Overviews', conflict: 'Conflicts', recovery: 'Recovery', academics: 'Academics', settings: 'Settings', trash: 'Recently Deleted' })[kind];
    $('date').textContent = new Date().toLocaleDateString(undefined, { dateStyle: 'full' });
    $('new').hidden = !['task', 'project', 'source'].includes(kind);
    $('summary').replaceChildren();
    document.querySelectorAll('[data-kind]').forEach(b => b.setAttribute('aria-current', String(b.dataset.kind === kind)));
    const query = $('search').value.trim().toLowerCase();
    const searchable = ['task', 'project', 'source', 'overview', 'event'].includes(kind);
    $('search').hidden = !searchable;
    document.querySelector('label[for=search]').hidden = !searchable;
    if (kind === 'recovery') {
        renderRecovery(items);
        return;
    }
    if (kind === 'event') {
        renderCalendar(all.filter(r => !query || (r.title + '\n' + r.body).toLowerCase().includes(query)), items);
        return;
    }
    if (kind === 'academics') {
        renderAcademics(all, items);
        return;
    }
    if (kind === 'settings') {
        if (!keepSettings) renderSettings(items);
        return;
    }
    if (kind === 'trash') {
        for (const r of visible)
            if (r.deleted) {
                const a = el('article');
                a.append(el('h2', r.title), action('Restore', () => mutate({ ...r, deleted: false })));
                items.append(a);
            }
        const candidates = new Map(analyzeRecurrence(all).map(c => [c.id, c]));
        for (const r of all.filter(r => r.kind === 'setting' && r.id.startsWith('recurrence-review-') && r.body === 'dismissed')) {
            const a = el('article'), c = candidates.get(r.id);
            a.append(el('h2', c?.title || (r.title === 'Recurrence review' ? 'Removed repeating suggestion' : r.title)), el('p', 'Removed repeating suggestion · original records unchanged'), action('Restore suggestion', () => mutate({ ...r, body: 'unreviewed' })));
            items.append(a);
        }
        if (!items.children.length)
            items.append(el('p', 'Recently Deleted is empty.'));
        return;
    }
    if (kind === 'task') {
        const filters = el('div');
        for (const label of ['All', 'Open', 'Completed']) {
            const b = action(label, () => { taskFilter = label; render(); });
            b.setAttribute('aria-pressed', String(taskFilter === label));
            filters.append(b);
        }
        items.append(filters);
    }
    if (kind === 'source') {
        items.append(action('Import ChatGPT export', importChats), action('Import image / Live Text', captureDialog), action('TickTick status / refresh', tickDialog));
    }
    if (kind === 'conflict') {
        const unresolved = [...conflicts.values()].filter(c => !c.resolved);
        if (!unresolved.length)
            items.append(el('p', 'No unresolved conflicts.'));
        for (const c of unresolved) {
            const a = el('article');
            a.append(el('h2', c.local.title), el('p', diff(c).join('\n') || 'No visible content differences'));
            const detail = el('details');
            detail.append(el('summary', 'Compare both versions'), el('p', 'Submitted: ' + JSON.stringify(c.local, null, 2)), el('p', 'Server: ' + JSON.stringify(c.server, null, 2)));
            a.append(detail);
            for (const choice of ['local', 'server'])
                a.append(action(choice === 'local' ? 'Keep submitted version' : 'Keep server version', async () => {
                    if (busy || writing || recoveryRequired)
                        return;
                    writing = true;
                    try {
                        applyResult(await api('conflicts/resolve', { id: c.id, choice, expected: c.server.revision }));
                        render();
                    }
                    catch (e) {
                        if (e instanceof HistoryChanged)
                            pauseForRecovery();
                        else
                            $('status').textContent = e.message;
                    }
                    finally {
                        writing = false;
                    }
                }));
            items.append(a);
        }
        return;
    }
    if (kind === 'today') {
        const now = new Date();
        const { tasks, events } = todayRecords(all, now);
        for (const [n, t] of [[tasks.length, 'open tasks'], [all.filter(r => r.kind === 'project').length, 'projects'], [events.length, 'events today']])
            $('summary').append(el('span', n + ' ' + t));
        const dashboard = el('div');
        dashboard.className = 'dashboard';
        const column = name => { const c = el('div'); c.className = 'dashboard-column ' + name; dashboard.append(c); return c; };
        const activity = column('dashboard-activity'), agenda = column('dashboard-agenda'), planning = column('dashboard-planning');
        const candidates = analyzeRecurrence(all);
        renderProgress(all, activity);
        renderCompletionChecks(all, activity);
        renderRecurrenceEntry(all, activity, candidates);
        renderDetected(all, activity, candidates);
        const active = activeOverview(all);
        renderDailyPlan(active, dailyPlan(tasks, events, now), now, planning);
        const suggestions = all.filter(r => r.kind === 'suggestion' && !r.done && r.source === active?.id && dayKey(validDate(active?.created) || new Date(0)) === dayKey(new Date()));
        if (suggestions.length) {
            planning.append(el('h2', 'Saved suggestions · review evidence'));
            for (const r of suggestions) {
                const a = card(r);
                a.append(action('Add task', async () => { const id = 'task-' + r.id; if (!records.has(id) && !queued(id)) {
                    const ok = await mutate({ ...newRecord('task', r.title, r.body, r.due), id, start: r.start, end: r.end, source: 'Approved AI suggestion' });
                    if (!ok)
                        return;
                } await mutate({ ...r, done: true }); }));
                a.append(action('Dismiss', () => mutate({ ...r, done: true })));
                planning.append(a);
            }
        }
        agenda.append(el('h2', 'Next tasks'));
        if (!tasks.length)
            agenda.append(el('p', 'No open tasks.'));
        tasks.slice(0, 12).forEach(r => agenda.append(card(r)));
        agenda.append(el('h2', 'Calendar today'));
        if (!events.length)
            agenda.append(el('p', 'No imported events today.'));
        events.forEach(r => agenda.append(card(r)));
        items.append(dashboard);
        return;
    }
    const filtered = all.filter(r => r.kind === kind && (kind !== 'task' || taskFilter === 'All' || (taskFilter === 'Completed' ? r.done : !r.done)) && (!query || (r.title + '\n' + r.body).toLowerCase().includes(query))).sort((a, b) => kind === 'event' ? a.start.localeCompare(b.start) : b.created.localeCompare(a.created));
    if (!filtered.length)
        items.append(el('p', 'No matching records.'));
    for (const r of filtered) {
        const a = card(r);
        if (kind === 'overview')
            a.append(action('Make active', () => { const s = records.get('active-overview') || { ...newRecord('setting', 'Active overview', '', ''), id: 'active-overview' }; mutate({ ...s, deleted: false, body: r.id }); }));
        items.append(a);
    }
}

// ── Calendar and daily-plan helpers ──

let taskFilter = 'All', calendarMode = 'Month', calendarDate = new Date();
let lastPromptSignature = '', notified = new Set(), shownNotifications = new Map();
function dayKey(d) { return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`; }
function addDays(d, n) { const x = new Date(d); x.setDate(x.getDate() + n); return x; }
// Date-only records are local civil dates; parsing them as UTC would shift dates west of Greenwich.
function validDate(v) { const d = new Date(typeof v === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(v) ? v + 'T00:00:00' : v || NaN); return Number.isFinite(+d) ? d : null; }
function isAllDay(r) { if (r.kind !== 'event')
    return false; if (typeof r.allDay === 'boolean')
    return r.allDay; const a = validDate(r.start), b = validDate(r.end); return !!(a && b && b > a && a.getHours() === 0 && a.getMinutes() === 0 && a.getSeconds() === 0 && b.getHours() === 0 && b.getMinutes() === 0 && b.getSeconds() === 0); }
function timeLabel(r) { if (isAllDay(r))
    return 'All day'; const a = validDate(r.start), b = validDate(r.end), fmt = d => d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }); return a ? fmt(a) + (b && b > a ? ' – ' + fmt(b) : '') : (r.due ? 'Due ' + r.due : 'Unscheduled'); }
function isImportedEvent(r) { return r.kind === 'event' && r.source.startsWith('Calendar:'); }
function planSignature(p) { return JSON.stringify(Object.values(p).map(rows => rows.map(r => r.id + ':' + r.revision).sort())); }
function todayRecords(records, now) {
    const tasks = records.filter(r => r.kind === 'task' && !r.deleted && !r.done)
        .sort((a, b) => (a.due || '9999').localeCompare(b.due || '9999') ||
            a.title.localeCompare(b.title) || a.id.localeCompare(b.id));
    const events = records.filter(r => r.kind === 'event' && !r.deleted && onDay(r, now))
        .sort((a, b) => a.start.localeCompare(b.start) || a.title.localeCompare(b.title));
    return { tasks, events };
}

// Match the native DailyPlan priority: scheduled tasks with a current or overdue
// deadline already appear in a deadline group.
function dailyPlan(tasks, events, now) {
    const today = dayKey(now);
    return {
        overdue: tasks.filter(r => r.due && r.due < today),
        due: tasks.filter(r => r.due === today),
        scheduled: tasks.filter(r => (!r.due || r.due > today) && validDate(r.start) && onDay(r, now)),
        upcoming: events.filter(r => isAllDay(r) || (validDate(r.end) || validDate(r.start)) >= now)
    };
}
// Saved model output is untrusted plain text. Suggestions remain advisory until individually approved.
function viewOverview(r) { const dialog = $('task-dialog'); dialog.replaceChildren(); dialog.append(el('h2', r.title), el('small', new Date(r.created).toLocaleString() + ' · ' + r.model), el('p', 'Saved analysis, not a live schedule. Verify recommendations before acting.')); const body = el('div'); body.className = 'overview-text'; body.textContent = r.body; dialog.append(body); const details = generationDetails(r); if (details)
    dialog.append(details); const suggestions = visibleRecords().filter(s => !s.deleted && !s.done && s.kind === 'suggestion' && s.source === r.id); if (suggestions.length) {
    dialog.append(el('h3', 'Suggestions from this analysis'));
    for (const suggestion of suggestions) {
        const a = el('article');
        a.append(el('h3', suggestion.title), el('p', suggestion.body), action('Add task', async () => { const id = 'task-' + suggestion.id; if (!records.has(id) && !queued(id)) {
            if (!await mutate({ ...newRecord('task', suggestion.title, suggestion.body, suggestion.due), id, start: suggestion.start, end: suggestion.end, source: 'Approved AI suggestion' }))
                return;
        } if (await mutate({ ...suggestion, done: true })) {
            dialog.close();
            viewOverview(r);
        } }), action('Dismiss', async () => { if (await mutate({ ...suggestion, done: true })) {
            dialog.close();
            viewOverview(r);
        } }));
        dialog.append(a);
    }
} dialog.append(action('Close', () => dialog.close())); dialog.showModal(); }
function renderDailyPlan(active, p, now, planning) {
    const panel = el('article');
    lastPlanSignature = planSignature(p);
    panel.className = 'daily-plan';
    panel.append(el('h2', 'Your plan today'), el('small', now.toLocaleDateString(undefined, { dateStyle: 'full' })));
    const groups = [['Overdue', p.overdue], ['Due today', p.due], ['Scheduled work', p.scheduled], ['Remaining calendar', p.upcoming]];
    for (const [label, rows] of groups) {
        const section = el('section');
        section.append(el('h3', label + ' · ' + rows.length));
        if (!rows.length)
            section.append(el('p', 'None'));
        for (const r of rows.slice(0, 6)) {
            const b = action(r.title, () => r.kind === 'event' ? eventDialog(r) : taskDialog(r));
            b.className = 'plan-row';
            b.append(el('small', r.kind === 'event' || r.start ? timeLabel(r) : r.due || 'No deadline'));
            section.append(b);
        }
        if (rows.length > 6)
            section.append(action('See all ' + (label === 'Remaining calendar' ? 'calendar items' : 'tasks'), () => { kind = label === 'Remaining calendar' ? 'event' : 'task'; render(); }));
        panel.append(section);
    }
    planning.append(panel);
    planning.append(el('h2', 'Saved AI analysis'));
    if (active) {
        const a = el('article');
        a.append(el('h3', active.title), el('small', new Date(active.created).toLocaleString() + ' · ' + active.model), el('p', dayKey(validDate(active.created) || new Date(0)) === dayKey(now) ? 'Generated today. May not include later changes.' : 'Older snapshot — not today’s live plan.'), action('View overview', () => viewOverview(active)));
        planning.append(a);
    }
    else
        planning.append(el('p', 'Generate an overview on your Apple device to see it here.'));
}

// ── Task prompts and recurrence review ──

function followUp(r) {
    if (r.kind !== 'task' || r.done || r.deleted)
        return null;
    const end = validDate(r.end), start = validDate(r.start), created = validDate(r.created);
    return end || (start && new Date(+start + (r.estimatedMinutes || 60) * 60000)) || validDate(r.due && r.due + 'T18:00:00') || (created && new Date(+created + 86400000));
}
function dueTasks(all) { const blocked = new Set([...conflicts.values()].filter(c => !c.resolved).flatMap(c => [c.local.id, c.server.id])); return recoveryRequired ? [] : all.filter(r => { const d = followUp(r); return !queued(r.id) && !blocked.has(r.id) && d && +d <= Date.now(); }); }
function taskActions(container, r) {
    container.append(action('Yes', () => mutate({ ...r, done: true })), action('Postpone', () => taskDialog(r, true)), action('Delete', () => mutate({ ...r, deleted: true })));
}
function detectedCalendarTasks(all) {
    const activeTasks = all.filter(r => r.kind === 'task');
    return all.filter(r => r.kind === 'event' && r.id.length <= 119 && validDate(r.end) && validDate(r.end) > addDays(new Date(), -7) && /\b(workout|exercise|gym|homework|study|studying|assignment|revision|practice)\b/i.test(r.title) && !(/\b(meeting|appointment|mass|church|lecture|service|class)\b/i.test(r.title)) && !records.has('work-' + r.id) && !activeTasks.some(t => t.title.toLowerCase() === r.title.toLowerCase() && t.start === r.start));
}
function reviewDecision(c) { const r = visibleRecords().find(r => r.id === c.id); return r?.kind === 'setting' && !r.deleted ? r.body : null; }
function reviewRecord(c) { const old = records.get(c.id); return old?.kind === 'setting' ? old : { ...newRecord('setting', 'Recurrence review: ' + Array.from(c.title).slice(0, 200).join(''), '', ''), id: c.id, source: 'DayOS recurrence review' }; }
async function setReviewDecision(c, value) { return mutate({ ...reviewRecord(c), body: value, deleted: false }); }
// Keep the three-second undo window local. Only commit the original revision after it expires.
// This avoids having to undo a mutation that may already have been sent while offline.
const pendingRemovals = new Map();
// Delay the synced dismissal for three seconds so Undo can cancel without issuing a compensating mutation. Calendar records remain untouched.
function removeRecurringSuggestion(c) {
    if (pendingRemovals.has(c.id) || queued(c.id) || reviewDecision(c) === 'dismissed')
        return;
    const original = reviewRecord(c), notice = el('div');
    notice.className = 'remove-notice';
    const text = el('span', 'Removed repeating suggestion: ' + c.title);
    text.setAttribute('role', 'status');
    const undo = action('Undo remove', () => { const pending = pendingRemovals.get(c.id); if (!pending)
        return; clearTimeout(pending.timer); pendingRemovals.delete(c.id); notice.remove(); render(); });
    notice.append(text, undo);
    $('remove-notices').append(notice);
    const timer = setTimeout(async () => {
        notice.remove();
        try {
            const ok = await mutate({ ...original, body: 'dismissed', deleted: false });
            if (!ok && !queued(c.id))
                syncStatus('Removal not saved. Review sync status or conflicts and retry.');
        }
        finally {
            pendingRemovals.delete(c.id);
            render();
        }
    }, 3000);
    pendingRemovals.set(c.id, { timer });
    render();
}
function renderRecurrenceEntry(all, items, candidates) {
    const a = el('section');
    a.className = 'recurrence-panel';
    a.append(el('h2', 'Recurring activities'));
    const visible = candidates.filter(c => reviewDecision(c) !== 'dismissed' && !pendingRemovals.has(c.id));
    if (!visible.length)
        a.append(el('p', 'No repeating tasks detected.'));
    for (const c of visible) {
        const row = el('div');
        row.className = 'recurrence-row';
        const b = action('', () => openRecurrenceReview(c));
        b.className = 'recurrence-card';
        b.append(el('small', 'Repeating task detected'), el('strong', c.title), el('span', `${c.occurrences.length} occurrences · ${c.pattern}${reviewDecision(c) === 'reviewed' ? ' · Reviewed' : ''}`));
        const remove = action('Remove', () => removeRecurringSuggestion(c));
        remove.className = 'recurrence-remove';
        remove.setAttribute('aria-label', 'Remove repeating suggestion: ' + c.title);
        remove.disabled = queued(c.id);
        row.append(b, remove);
        a.append(row);
    }
    items.append(a);
}
function calendarTaskDraft(r) { if (isAllDay(r))
    return { ...newRecord('task', r.title, r.body, dayKey(validDate(r.start))), id: 'work-' + r.id, source: 'Calendar task · ' + r.id }; return { ...newRecord('task', r.title, r.body, ''), id: 'work-' + r.id, start: r.start, end: r.end, source: 'Calendar task · ' + r.id, estimatedMinutes: Math.max(5, Math.min(10080, Math.round((validDate(r.end) - validDate(r.start)) / 60000))) }; }
function openRecurrenceReview(c) {
    const dialog = $('recurrence-dialog'), out = $('recurrence-results');
    out.replaceChildren();
    const card = el('article');
    card.append(el('h3', c.title), el('p', `Pattern: ${c.pattern}\nConfidence: ${c.confidence}\n${c.occurrences.length} occurrences · ${c.historicalDays} historical dates` + (c.approximateTime ? '\nApprox. local time: ' + c.approximateTime : '')));
    const decision = reviewDecision(c), saveDecision = async (value) => { if (await setReviewDecision(c, value))
        dialog.close(); };
    if (c.rule && c.nextDate) {
        card.append(el('p', 'Suggested rule: ' + c.rule + '\nNext expected date: ' + c.nextDate), action(decision === 'reviewed' ? 'Undo confirmation' : 'Confirm suggestion for review only', () => saveDecision(decision === 'reviewed' ? 'unreviewed' : 'reviewed')));
    }
    else
        card.append(el('p', 'More historical evidence is needed for a confident schedule.'));
    const remove = () => { dialog.close(); removeRecurringSuggestion(c); };
    card.append(action('Not a repeating task', remove), action('Remove repeating suggestion', remove), el('small', 'Both removal options hide this entire suggestion, not its calendar events or tasks. Undo within 3 seconds or restore from Recently Deleted. Review decisions sync across devices.'));
    const details = el('details');
    details.append(el('summary', `All ${c.occurrences.length} dated records and gaps`), el('p', c.context), el('p', 'Titles: ' + c.variations.join(' • ')));
    const list = el('ol');
    for (const o of c.occurrences) {
        list.append(el('li', o.date + (o.time ? ' · ' + o.time : '') + (o.future ? ' · Upcoming' : '') + ' · ' + o.title + ' · ' + o.kind + (o.gapDays === null ? ' · First date' : ` · ${o.gapDays} calendar-day gap`)));
    }
    details.append(list);
    for (const note of c.irregularities)
        details.append(el('p', note));
    details.append(el('small', 'Future entries are excluded from confidence. Scheduled dates do not prove completion. Time zone: ' + Intl.DateTimeFormat().resolvedOptions().timeZone + '.'));
    card.append(details);
    out.append(card);
    const ids = new Set(c.occurrences.map(o => o.id)), individual = detectedCalendarTasks([...records.values()].filter(r => !r.deleted)).filter(r => ids.has(r.id));
    if (individual.length) {
        const d = el('details');
        d.append(el('summary', `Review ${individual.length} individual calendar items`));
        for (const r of individual) {
            const a = el('article');
            a.append(el('h3', r.title), el('p', isAllDay(r) ? 'All day · ' + dayKey(validDate(r.start)) : validDate(r.start)?.toLocaleString() || 'Unscheduled'), action('Track as task', () => { dialog.close(); taskDialog(calendarTaskDraft(r)); }));
            d.append(a);
        }
        out.append(d);
    }
    $('recurrence-close').onclick = () => dialog.close();
    dialog.showModal();
}
// Exclude every grouped occurrence, including dismissed groups, from the individual work suggestions.
function renderDetected(all, items, candidates) { const grouped = new Set(candidates.flatMap(c => c.occurrences.map(o => o.id))); const suggestions = detectedCalendarTasks(all).filter(r => !grouped.has(r.id)); if (!suggestions.length)
    return; const a = el('section'); a.append(el('h2', 'Detected work on your calendar'), el('p', 'Track actionable work as a task. Original calendar events are unchanged.')); const details = el('details'); details.append(el('summary', `Review ${suggestions.length} individual calendar items`)); for (const r of suggestions) {
    const c = el('article');
    c.append(el('h2', r.title), el('p', isAllDay(r) ? 'All day · ' + dayKey(validDate(r.start)) : validDate(r.start)?.toLocaleString() || 'Unscheduled'), action('Track as task', () => taskDialog(calendarTaskDraft(r))));
    details.append(c);
} a.append(details); items.append(a); }
function renderCompletionChecks(all, items) {
    const due = dueTasks(all), panel = el('section');
    panel.id = 'completion-checks';
    panel.append(el('h2', 'Completion checks'));
    if ('Notification' in window)
        panel.append(action(Notification.permission === 'granted' ? 'Browser notifications enabled' : 'Enable browser notifications', async () => { if (Notification.permission === 'default')
            await Notification.requestPermission(); render(); refreshPrompts(); }));
    if (!due.length)
        panel.append(el('p', 'No tasks awaiting confirmation.'));
    for (const r of due) {
        const a = el('article');
        a.append(el('h2', 'Did you finish ' + r.title + '?'));
        taskActions(a, r);
        panel.append(a);
    }
    items.append(panel);
}
// Close obsolete browser notifications after sync. The in-memory notification set is intentionally session-scoped.
function refreshPrompts() {
    if (recoveryRequired || !token)
        return;
    const due = dueTasks([...records.values()]);
    const signature = due.map(r => r.id + ':' + r.revision).sort().join('|');
    if (signature !== lastPromptSignature) {
        lastPromptSignature = signature;
        if (kind === 'today' && !document.querySelector('dialog[open]'))
            render();
    }
    const keys = new Set(due.map(r => r.id + ':' + followUp(r).toISOString() + ':' + r.title));
    for (const [key, n] of shownNotifications)
        if (!keys.has(key)) {
            n.close();
            shownNotifications.delete(key);
        }
    if (!('Notification' in window) || Notification.permission !== 'granted')
        return;
    for (const r of due) {
        const key = r.id + ':' + followUp(r).toISOString() + ':' + r.title;
        if (notified.has(key))
            continue;
        try {
            const n = new Notification('DayOS · Completion check', { body: 'Did you finish ' + r.title + '?', tag: r.id });
            n.onclick = () => { window.focus(); kind = 'today'; render(); n.close(); };
            notified.add(key);
            shownNotifications.set(key, n);
        }
        catch { /* Some mobile browsers require a service worker. In-app controls remain available. */ }
    }
}

// ── Progress, appearance and academics ──

function renderProgress(all, items) {
    const tasks = all.filter(r => r.kind === 'task'), done = tasks.filter(r => r.done), a = el('article');
    a.append(el('h2', 'Progress'), el('p', `${done.length} of ${tasks.length} tasks complete · ${tasks.length - done.length} open`));
    const bar = el('progress');
    bar.max = Math.max(1, tasks.length);
    bar.value = done.length;
    bar.setAttribute('aria-label', 'Task completion');
    a.append(bar, el('h3', 'Completion activity · last 84 days'));
    const counts = new Map();
    for (const r of done) {
        const d = validDate(r.completedAt);
        if (d)
            counts.set(dayKey(d), (counts.get(dayKey(d)) || 0) + 1);
    }
    const grid = el('div');
    grid.className = 'heatmap';
    for (let i = 83; i >= 0; i--) {
        const date = dayKey(addDays(new Date(), -i)), n = counts.get(date) || 0, b = el('span');
        b.className = 'heat-' + Math.min(n, 4);
        b.title = `${date}: ${n} completed`;
        b.setAttribute('aria-label', b.title);
        grid.append(b);
    }
    a.append(grid, el('small', 'Historical completions without a recorded date are not plotted.'));
    items.append(a);
}
// One palette drives the actual buttons, swatches, and live custom color preview.
function renderSettings(items) {
    const profiles = el('article');
    profiles.append(el('h2', 'Profiles'), el('p', 'Filters affect this browser only. Unassigned records stay visible.'));
    const preference = profilePreferences();
    for (const [key, label] of [['all', 'Show all profiles'], ['School', 'Show School'], ['Work', 'Show Work'], ['Personal', 'Show Personal']]) {
        const row = el('label', label), input = el('input');
        input.type = 'checkbox'; input.checked = preference[key];
        input.disabled = key !== 'all' && preference.all;
        input.onchange = () => {
            const next = profilePreferences(); next[key] = input.checked;
            try { localStorage.setItem(PROFILE_FILTER_KEY, JSON.stringify(next)); } catch { $('status').textContent = 'Profile filter applies only until this page closes.'; }
            render();
        };
        row.prepend(input); profiles.append(row);
    }
    items.append(profiles);
    const panel = el('article');
    panel.append(el('h2', 'Theme color'), el('p', 'Choose a preset or any custom button color. Changes apply immediately and stay on this browser.'));
    const group = el('div');
    group.className = 'theme-grid';
    group.setAttribute('role', 'group');
    group.setAttribute('aria-label', 'Button theme');
    const status = el('p');
    status.setAttribute('role', 'status');
    const picker = el('input');
    picker.type = 'color';
    picker.id = 'custom-theme-color';
    const hex = el('input');
    hex.type = 'text';
    hex.id = 'custom-theme-hex';
    hex.maxLength = 7;
    hex.autocomplete = 'off';
    hex.spellcheck = false;
    const preview = el('span', 'Button preview');
    preview.className = 'theme-swatch';
    const current = () => validButtonTheme(document.documentElement.dataset.buttonTheme);
    function refresh(value, saved) {
        const color = buttonThemeColor(value);
        picker.value = color;
        hex.value = color.toUpperCase();
        hex.removeAttribute('aria-invalid');
        for (const choice of group.querySelectorAll('button')) {
            choice.setAttribute('aria-pressed', String(choice.dataset.themeChoice === value));
        }
        if (saved !== undefined) status.textContent = saved ? 'Theme saved.' : 'Theme applied for this page. Browser storage is unavailable.';
    }
    function choose(value) {
        const saved = saveButtonTheme(value);
        refresh(current(), saved);
    }
    for (const [id, [name, color]] of Object.entries(BUTTON_THEMES)) {
        const card = el('button');
        card.type = 'button';
        card.className = 'theme-card';
        card.dataset.themeChoice = id;
        const sample = el('span', 'Button sample');
        sample.className = 'theme-swatch';
        paintButtonTheme(sample, color);
        card.append(el('strong', name), sample);
        card.onclick = () => choose(id);
        group.append(card);
    }
    const custom = el('div');
    custom.className = 'theme-custom';
    const pickerLabel = el('label', 'Custom color');
    pickerLabel.htmlFor = picker.id;
    const hexLabel = el('label', 'Hex color (#RRGGBB)');
    hexLabel.htmlFor = hex.id;
    const applyHex = () => {
        const value = hex.value.trim();
        if (!/^#[0-9a-f]{6}$/i.test(value)) {
            hex.setAttribute('aria-invalid', 'true');
            status.textContent = 'Enter a six-digit hex color, for example #A855F7.';
            return;
        }
        choose(value.toLowerCase());
    };
    picker.oninput = () => choose(picker.value);
    hex.onkeydown = e => { if (e.key === 'Enter') { e.preventDefault(); applyHex(); } };
    custom.append(pickerLabel, picker, hexLabel, hex, action('Apply color', applyHex), action('Reset to Ocean', () => choose('ocean')));
    panel.append(group, el('h3', 'Custom color'), custom, preview, status,
        el('small', 'Labels automatically switch between black and white for readability. Calendar categories and destructive warnings retain their meaning.'));
    refresh(current());
    items.append(panel);
}
// Parent assignments and study sessions are independent tasks linked by stable record IDs.
function renderAcademics(all, items) {
    items.append(action('New subject', async () => { const name = prompt('Subject name'); if (name?.trim())
        await mutate(newRecord('subject', name.trim(), '', '')); }, 'pencil'));
    for (const subject of all.filter(r => r.kind === 'subject').sort((a, b) => a.title.localeCompare(b.title))) {
        const section = el('section');
        const tasks = all.filter(r => r.kind === 'task' && r.project === subject.id && !r.parent);
        section.append(el('h2', `${subject.title} · ${tasks.filter(r => r.done).length}/${tasks.length} complete`), action('Edit subject', async () => { const title = prompt('Subject name', subject.title); if (title?.trim())
            await mutate({ ...subject, title: title.trim() }); }), action('New assignment / exam', () => taskDialog({ ...newRecord('task', '', '', ''), project: subject.id })));
        for (const task of tasks) {
            const a = card(task);
            a.append(action('Plan study session', () => { const now = new Date(); taskDialog({ ...newRecord('task', 'Study: ' + task.title, '', ''), project: subject.id, parent: task.id, start: now.toISOString(), end: new Date(+now + 3600000).toISOString(), estimatedMinutes: 60 }); }));
            section.append(a);
            for (const session of all.filter(r => r.kind === 'task' && r.parent === task.id)) {
                const c = card(session);
                c.classList.add('study-session');
                section.append(c);
            }
        }
        items.append(section);
    }
}

// ── Calendar layout and editors ──

function onDay(r, d) { if (r.kind !== 'task' && r.kind !== 'event')
    return false; if (r.kind === 'task' && r.due === dayKey(d))
    return true; const a = validDate(r.start), b = validDate(r.end) || a, day = new Date(d.getFullYear(), d.getMonth(), d.getDate()), next = addDays(day, 1); return a && (b > a ? a < next && b > day : a >= day && a < next); }
function renderCalendar(all, items) {
    const nav = el('div');
    nav.className = 'calendar-toolbar';
    for (const mode of ['Month', 'Day', '3 days', 'Week', 'List']) {
        const b = action(mode, () => { calendarMode = mode; render(); });
        b.setAttribute('aria-pressed', String(calendarMode === mode));
        nav.append(b);
    }
    function move(n) { if (calendarMode === 'Month') {
        calendarDate = new Date(calendarDate.getFullYear(), calendarDate.getMonth() + n, 1);
    }
    else
        calendarDate = addDays(calendarDate, n * ({ 'Day': 1, '3 days': 3, 'Week': 7, 'List': 30 }[calendarMode])); render(); }
    nav.append(action('New event', () => eventDialog(newEvent(calendarDate))), action('Previous', () => move(-1)), action('Today', () => { calendarDate = new Date(); render(); }), action('Next', () => move(1)));
    items.append(nav, el('h2', calendarDate.toLocaleDateString(undefined, { month: 'long', year: 'numeric', day: calendarMode === 'Month' ? undefined : 'numeric' })));
    const entries = d => all.filter(r => onDay(r, d)).sort((a, b) => a.start.localeCompare(b.start));
    const daySection = d => { const a = el('section'); a.className = 'calendar-day'; a.append(el('h3', d.toLocaleDateString(undefined, { weekday: 'long', month: 'short', day: 'numeric' }))); for (const r of entries(d)) {
        const b = el('div');
        b.className = 'calendar-entry ' + (r.kind === 'task' ? 'calendar-task' : 'calendar-event');
        b.append(el('small', timeLabel(r)), el('p', r.title));
        if (r.kind === 'task')
            b.append(action(r.done ? 'Reopen' : 'Complete', () => mutate({ ...r, done: !r.done })), action('Edit', () => taskDialog(r)));
        else
            b.append(action('Edit', () => eventDialog(r)));
        a.append(b);
    } a.append(action('Add task', () => taskDialog(newRecord('task', '', '', dayKey(d)))), action('Add event', () => eventDialog(newEvent(d)))); return a; };
    if (calendarMode === 'Month') {
        const grid = el('div');
        grid.className = 'month-grid';
        for (const day of ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'])
            grid.append(el('small', day));
        const first = new Date(calendarDate.getFullYear(), calendarDate.getMonth(), 1), last = new Date(calendarDate.getFullYear(), calendarDate.getMonth() + 1, 0), start = addDays(first, -first.getDay()), count = Math.ceil((first.getDay() + last.getDate()) / 7) * 7;
        for (let i = 0; i < count; i++) {
            const d = addDays(start, i), n = entries(d).length, b = action(`${d.getDate()}${n ? ' · ' + n : ''}`, () => { calendarDate = d; render(); });
            b.setAttribute('aria-label', `${d.toDateString()}, ${n} items`);
            if (dayKey(d) === dayKey(calendarDate))
                b.setAttribute('aria-pressed', 'true');
            if (d.getMonth() !== first.getMonth())
                b.classList.add('other-month');
            grid.append(b);
        }
        items.append(grid, daySection(calendarDate));
    }
    else {
        const grid = el('div');
        grid.className = calendarMode === 'List' ? 'calendar-list' : 'calendar-columns';
        const count = { 'Day': 1, '3 days': 3, 'Week': 7, 'List': 30 }[calendarMode];
        const firstDate = calendarMode === 'Week' ? addDays(calendarDate, -calendarDate.getDay()) : calendarDate;
        const dates = Array.from({ length: count }, (_, i) => addDays(firstDate, i));
        if (calendarMode !== 'List') {
            items.append(makeTimeline(all, dates), el('h2', 'Agenda & deadlines'));
        }
        for (let i = 0; i < count; i++) {
            const d = dates[i];
            if (calendarMode !== 'List' || i === 0 || entries(d).length)
                grid.append(daySection(d));
        }
        items.append(grid);
    }
}
// Allocate overlapping timed events to separate lanes; all-day records are rendered in a separate strip.
function timelineBlocks(all, d) {
    const day = new Date(d.getFullYear(), d.getMonth(), d.getDate()), next = addDays(day, 1), minute = x => x <= day ? 0 : x >= next ? 1440 : x.getHours() * 60 + x.getMinutes() + x.getSeconds() / 60;
    const entries = all.filter(r => ['task', 'event'].includes(r.kind) && !r.deleted && !isAllDay(r)).map(r => { const a = validDate(r.start), b = validDate(r.end) || (a && new Date(+a + 1800000)); return { r, a, b }; }).filter(x => x.a && x.b >= x.a && x.a < next && (x.b > day || +x.a === +day)).map(x => ({ r: x.r, a: minute(x.a), b: Math.min(1440, Math.max(minute(x.a) + 5, minute(x.b))) })).sort((a, b) => a.a - b.a || a.b - b.b || a.r.id.localeCompare(b.r.id));
    let result = [], group = [], ends = [], groupEnd = -1;
    function flush() { for (const b of group)
        result.push({ ...b, lanes: ends.length }); group = []; ends = []; groupEnd = -1; }
    for (const x of entries) {
        if (x.a >= groupEnd)
            flush();
        let lane = ends.findIndex(e => e <= x.a);
        if (lane < 0)
            lane = ends.length;
        ends[lane] = x.b;
        group.push({ ...x, lane });
        groupEnd = Math.max(groupEnd, x.b);
    }
    flush();
    return result;
}
function makeTimeline(all, dates) {
    const scroll = el('div');
    scroll.className = 'timeline-scroll';
    const grid = el('div');
    grid.className = 'timeline-grid';
    const labels = el('div');
    labels.className = 'timeline-gutter';
    labels.append(el('h3', 'Time'));
    const rowCount = Math.max(1, ...dates.map(d => all.filter(r => isAllDay(r) && onDay(r, d)).length));
    const labelRow = el('div', 'All day');
    labelRow.className = 'all-day-row';
    labelRow.style.minHeight = (rowCount * 30 + 8) + 'px';
    labels.append(labelRow);
    for (let h = 0; h < 24; h++)
        labels.append(el('div', String(h).padStart(2, '0') + ':00'));
    grid.append(labels);
    for (const date of dates) {
        const day = el('div');
        day.className = 'timeline-day';
        day.append(el('h3', date.toLocaleDateString(undefined, { weekday: 'short', day: 'numeric' })));
        const allDay = el('div');
        allDay.className = 'all-day-row';
        allDay.style.minHeight = (rowCount * 30 + 8) + 'px';
        for (const r of all.filter(r => isAllDay(r) && onDay(r, date))) {
            const chip = action(r.title, () => eventDialog(r));
            chip.className = 'all-day-chip';
            chip.title = r.title;
            allDay.append(chip);
        }
        day.append(allDay);
        const lane = el('div');
        lane.className = 'timeline-lane';
        for (const b of timelineBlocks(all, date)) {
            const label = b.r.title + ' · ' + timeLabel(b.r);
            const box = action(b.r.title, () => b.r.kind === 'task' ? taskDialog(b.r) : eventDialog(b.r));
            box.className = 'timeline-block ' + (b.r.kind === 'task' ? 'timeline-task' : 'timeline-event') + (b.r.done ? ' done' : '');
            box.title = label;
            box.setAttribute('aria-label', label);
            box.append(el('small', timeLabel(b.r)));
            box.style.top = (b.a / 14.4) + '%';
            box.style.height = ((b.b - b.a) / 14.4) + '%';
            box.style.left = (b.lane / b.lanes * 100) + '%';
            box.style.width = (100 / b.lanes) + '%';
            lane.append(box);
        }
        day.append(lane);
        grid.append(day);
    }
    scroll.append(grid);
    return scroll;
}
function newEvent(d) { const a = new Date(d); a.setHours(9, 0, 0, 0); return { ...newRecord('event', '', '', ''), start: a.toISOString(), end: new Date(+a + 3600000).toISOString(), allDay: false }; }
// Imported events can be overridden in DayOS without writing back to external calendars.
function eventDialog(r) {
    const dialog = $('task-dialog');
    dialog.replaceChildren();
    const form = el('form');
    form.append(el('h2', r.revision ? 'Edit event' : 'New event'));
    const field = (label, type, value) => { const l = el('label', label), input = el('input'); input.type = type; input.value = value ?? ''; l.append(input); form.append(l); return input; };
    const title = field('Title', 'text', r.title);
    title.required = true;
    const details = el('textarea');
    details.value = r.body;
    const dl = el('label', 'Details');
    dl.append(details);
    form.append(dl);
    const label = el('label', 'All day'), toggle = el('input');
    toggle.type = 'checkbox';
    toggle.checked = isAllDay(r);
    label.prepend(toggle);
    label.className = 'remember-label';
    form.append(label);
    const a = validDate(r.start) || new Date(), b = validDate(r.end) || new Date(+a + 3600000);
    const local = d => dayKey(d) + 'T' + String(d.getHours()).padStart(2, '0') + ':' + String(d.getMinutes()).padStart(2, '0');
    const start = field('Start', toggle.checked ? 'date' : 'datetime-local', toggle.checked ? dayKey(a) : local(a)), end = field('End (exclusive for all-day)', '' + start.type, toggle.checked ? dayKey(b) : local(b));
    start.required = end.required = true;
    toggle.onchange = () => { const x = validDate(start.value) || a, y = validDate(end.value) || b; start.type = end.type = toggle.checked ? 'date' : 'datetime-local'; start.value = toggle.checked ? dayKey(x) : local(x); end.value = toggle.checked ? dayKey(y > x && dayKey(y) !== dayKey(x) ? y : addDays(x, 1)) : local(y > x ? y : new Date(+x + 3600000)); };
    if (isImportedEvent(r))
        form.append(el('p', 'Edits apply to DayOS only. The original external calendar is unchanged. Future imports will preserve your local override.'));
    const error = el('p');
    error.setAttribute('role', 'status');
    form.append(error);
    const save = el('button', 'Save');
    save.type = 'submit';
    form.append(save, action('Cancel', () => dialog.close()));
    form.onsubmit = async (e) => { e.preventDefault(); const x = validDate(start.value), y = validDate(end.value); if (!title.value.trim() || !x || !y || y <= x) {
        error.textContent = 'Enter a title and an end after the start.';
        return;
    } save.disabled = true; try {
        if (await mutate({ ...r, title: title.value.trim(), body: details.value, start: toggle.checked ? start.value : x.toISOString(), end: toggle.checked ? end.value : y.toISOString(), allDay: toggle.checked, ...(isImportedEvent(r) ? { calendarOverride: true } : {}) }))
            dialog.close();
        else
            error.textContent = 'Edit not saved. Check sync or recovery.';
    }
    finally {
        save.disabled = false;
    } };
    dialog.append(form);
    dialog.showModal();
}
// Postponement changes scheduled work times, not the assignment deadline.
function taskDialog(r, postpone = false) {
    const dialog = $('task-dialog');
    dialog.replaceChildren();
    const form = el('form');
    form.append(el('h2', postpone ? 'Postpone · ' + r.title : (r.revision ? 'Edit task' : 'New task')));
    const field = (label, type, value) => { const l = el('label', label), input = el('input'); input.type = type; input.value = value ?? ''; l.append(input); form.append(l); return input; };
    const title = field('Title', 'text', r.title);
    title.required = true;
    const body = field('Details', 'text', r.body);
    const due = field('Deadline', 'date', r.due);
    const estimate = field('Estimated minutes', 'number', r.estimatedMinutes || 60);
    estimate.min = 5;
    estimate.max = 10080;
    const project = el('select'), pl = el('label', 'Subject / project');
    for (const p of [{ id: '', title: 'None' }, ...[...records.values()].filter(p => !p.deleted && ['subject', 'project'].includes(p.kind))]) {
        const o = el('option', p.title);
        o.value = p.id;
        project.append(o);
    }
    project.value = r.project;
    pl.append(project);
    form.append(pl);
    const local = d => d ? dayKey(d) + 'T' + String(d.getHours()).padStart(2, '0') + ':' + String(d.getMinutes()).padStart(2, '0') : '';
    const start = field('Start', 'datetime-local', local(validDate(r.start))), end = field('End', 'datetime-local', local(validDate(r.end)));
    if (postpone) {
        title.readOnly = true;
        body.readOnly = true;
        due.readOnly = true;
        estimate.readOnly = true;
        project.disabled = true;
        form.append(action('Extend +15 min', () => extend(15)), action('Extend +30 min', () => extend(30)), action('Extend +1 hour', () => extend(60)), action('Reschedule', () => { start.value = local(new Date()); end.value = local(new Date(Date.now() + Number(estimate.value || 60) * 60000)); }));
    }
    function extend(n) { if (!start.value)
        start.value = local(new Date()); end.value = local(new Date(Math.max(Date.now(), +(validDate(end.value) || new Date())) + n * 60000)); }
    const error = el('p');
    error.setAttribute('role', 'status');
    form.append(error);
    const save = el('button', 'Save');
    save.type = 'submit';
    form.append(save, action('Cancel', () => dialog.close()));
    form.onsubmit = async (e) => {
        e.preventDefault();
        const a = validDate(start.value), b = validDate(end.value);
        if ((!!a !== !!b) || (a && b <= a)) {
            error.textContent = 'Choose a valid start and end.';
            return;
        }
        const overlaps = a ? [...records.values()].filter(t => t.id !== r.id && !t.deleted && !t.done && ['event', 'task'].includes(t.kind) && validDate(t.start) < b && validDate(t.end) > a) : [];
        if (overlaps.length && !confirm('Overlaps: ' + overlaps.map(x => x.title).join(', ') + '. Save anyway?'))
            return;
        save.disabled = true;
        try {
            if (await mutate({ ...r, title: title.value.trim(), body: body.value, due: due.value, project: project.value, estimatedMinutes: Number(estimate.value), start: a ? a.toISOString() : '', end: b ? b.toISOString() : '' }))
                dialog.close();
            else
                error.textContent = 'Edit not confirmed. Check sync or recovery.';
        }
        finally {
            save.disabled = false;
        }
    };
    dialog.append(form);
    dialog.showModal();
}

// ── External imports and reviewed capture ──

async function tickDialog() {
    const dialog = $('task-dialog');
    dialog.replaceChildren();
    const status = el('p', 'Checking TickTick…');
    dialog.append(el('h2', 'TickTick'), status, action('Close', () => dialog.close()));
    dialog.showModal();
    async function get(refresh = false) { try {
        const res = await fetch('/api/ticktick/' + (refresh ? 'refresh' : 'status'), { method: refresh ? 'POST' : 'GET', headers: { Authorization: 'Bearer ' + token }, cache: 'no-store', redirect: 'error', signal: AbortSignal.timeout(10000) });
        if (!res.ok)
            throw Error('HTTP ' + res.status);
        const data = await res.json();
        status.textContent = data.enabled ? data.message + (data.lastSuccess ? ' · Last success ' + data.lastSuccess : '') : 'Not configured on server. See docs/INTEGRATIONS.md in the source.';
        if (data.running || data.message === 'Refresh queued') {
            await new Promise(r => setTimeout(r, 1500));
            if (dialog.open)
                void get();
        }
    }
    catch (e) {
        status.textContent = e.message;
    } }
    dialog.append(action('Import now', () => get(true)), action('Check status', () => get()));
    await get();
}
// Walk the exported active conversation branch with cycle detection; stable IDs make repeated imports idempotent.
async function importChats() {
    const input = el('input');
    input.type = 'file';
    input.accept = '.json,application/json';
    input.onchange = async () => {
        const f = input.files[0];
        if (!f || f.size > 100000000) {
            alert('Choose conversations.json under 100 MB.');
            return;
        }
        try {
            const chats = JSON.parse(await f.text());
            if (!Array.isArray(chats))
                throw Error('Expected conversations.json');
            let imported = 0;
            const hash = async (text) => Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))), x => x.toString(16).padStart(2, '0')).join('');
            for (const c of chats) {
                const id = c.id || c.conversation_id;
                if (typeof id !== 'string' || !c.mapping || !c.current_node)
                    continue;
                let node = c.current_node, seen = new Set(), lines = [];
                while (node && !seen.has(node) && Object.hasOwn(c.mapping, node)) {
                    seen.add(node);
                    const n = c.mapping[node], m = n.message;
                    if (['user', 'assistant'].includes(m?.author?.role) && Array.isArray(m.content?.parts)) {
                        const text = m.content.parts.filter(p => typeof p === 'string').join('\n');
                        if (text)
                            lines.push(m.author.role + ': ' + text);
                    }
                    node = n.parent;
                }
                const text = lines.reverse().join('\n\n'), chars = Array.from(text);
                for (let i = 0; i < chars.length; i += 40000) {
                    const part = i / 40000, recordID = 'chat-' + await hash(part === 0 ? id : id + ':' + part);
                    const existing = records.get(recordID);
                    if (existing?.deleted)
                        continue;
                    const r = { ...newRecord('source', String(c.title || 'ChatGPT conversation').slice(0, 240) + (part ? ' · Part ' + (part + 1) : ''), chars.slice(i, i + 40000).join(''), ''), id: recordID, source: 'ChatGPT export', created: typeof c.update_time === 'number' && validDate(c.update_time * 1000) ? new Date(c.update_time * 1000).toISOString() : new Date().toISOString() };
                    if (existing) {
                        r.revision = existing.revision;
                        r.created = existing.created;
                        r.project = existing.project;
                        if (existing.body === r.body && existing.title === r.title)
                            continue;
                    }
                    if (!await mutate(r))
                        throw Error('Import paused; resolve the pending write before retrying.');
                    imported++;
                }
            }
            alert(imported + ' conversation parts imported.');
        }
        catch (e) {
            alert(e.message);
        }
    };
    input.click();
}
// OCR runs locally. Only reviewed, explicitly approved text enters the shared workspace.
function captureDialog() {
    const dialog = $('capture-dialog'), file = $('capture-file'), text = $('capture-text'), status = $('capture-status'), save = $('capture-save'), recognize = $('capture-recognize'), stop = $('capture-stop');
    let job = null, saving = false;
    file.value = '';
    text.value = '';
    status.textContent = '';
    const update = () => { recognize.disabled = !!job || saving; stop.hidden = !job; save.disabled = !!job || saving || !text.value.trim() || new TextEncoder().encode(text.value.trim()).length > 200000; };
    text.oninput = update;
    update();
    recognize.onclick = async () => {
        if (job || saving)
            return;
        const controller = new AbortController();
        job = controller;
        update();
        status.textContent = 'Preparing local OCR…';
        try {
            const value = await DayOSOCR.recognize(file.files[0], (label, p) => { if (job === controller && !controller.signal.aborted)
                status.textContent = label + (p > 0 ? ' · ' + Math.round(p * 100) + '%' : ''); }, controller.signal);
            if (!controller.signal.aborted && job === controller) {
                text.value = value;
                status.textContent = 'Review the text before saving.';
            }
        }
        catch (e) {
            if (job === controller)
                status.textContent = controller.signal.aborted ? 'Recognition cancelled.' : e.message;
        }
        finally {
            if (job === controller) {
                job = null;
                update();
            }
        }
    };
    stop.onclick = () => job?.abort();
    save.onclick = async () => {
        const approved = text.value.trim();
        if (job || saving || !approved)
            return;
        if (new TextEncoder().encode(approved).length > 200000) {
            status.textContent = 'Text exceeds the 200,000-byte limit.';
            return;
        }
        saving = true;
        update();
        try {
            const hash = Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(approved))), b => b.toString(16).padStart(2, '0')).join('');
            const id = 'ocr-' + hash;
            if (records.has(id) || queued(id)) {
                status.textContent = 'This text was already captured (including deleted captures).';
                return;
            }
            const record = { ...newRecord('source', 'Image capture', approved, ''), id, source: 'Reviewed image text' };
            if (await mutate(record)) {
                dialog.close();
            }
            else
                status.textContent = 'Could not save the text. Review sync status; your draft remains here.';
        }
        catch (e) {
            status.textContent = e.message;
        }
        finally {
            saving = false;
            update();
        }
    };
    const close = () => { if (saving)
        return; if (text.value.trim() && !confirm('Discard this unsaved capture?'))
        return; job?.abort(); job = null; dialog.close(); };
    $('capture-close').onclick = close;
    dialog.oncancel = e => { e.preventDefault(); close(); };
    dialog.showModal();
}

// ── Startup and browser authentication ──

applyButtonTheme(loadButtonTheme());
// Persist only on HTTPS. Storage restrictions still allow a tab-only connection.
const tokenKey = 'dayos.deviceToken';
function savedToken() {
    try {
        return location.protocol === 'https:' ? localStorage.getItem(tokenKey) : null;
    }
    catch {
        return null;
    }
}
function rememberToken(value) {
    if (location.protocol !== 'https:')
        return true;
    try {
        if (value)
            localStorage.setItem(tokenKey, value);
        else
            localStorage.removeItem(tokenKey);
        return true;
    }
    catch {
        $('remember-note').textContent = 'Browser storage is unavailable; remembered login could not be changed.';
        return false;
    }
}
async function connect(value, restoring = false) {
    if (!value || token || $('connect').disabled)
        return;
    $('connect').disabled = true;
    token = value;
    try {
        const remembered = restoring || $('remember-token').checked;
        // Authenticate before trusting saved state. A restored journal still uses its old checkpoint on all writes.
        await api('changes?after=0', undefined, null);
        if (remembered && location.protocol === 'https:') {
            if (!await openJournal(value))
                $('remember-note').textContent = 'Durable edit storage is not available in this browser; edits stay in this tab.';
        }
        if (!restoring)
            rememberToken(remembered ? value : null);
        $('token').value = '';
        $('login').hidden = true;
        $('workspace').hidden = false;
        $('logout').hidden = false;
        if (recoveryRequired)
            pauseForRecovery();
        else
            await sync();
        clearInterval(timer);
        timer = setInterval(sync, 1000);
    }
    catch (e) {
        if (restoring && e.status === 401 && savedToken() === value)
            rememberToken(null);
        releaseJournal?.();
        releaseJournal = null;
        journalKey = null;
        token = '';
        $('status').textContent = e.message;
    }
    finally {
        $('connect').disabled = false;
    }
}
if (location.protocol !== 'https:') {
    $('remember-token').checked = false;
    $('remember-token').disabled = true;
    $('remember-note').textContent = 'Remembered login requires HTTPS. This login lasts only in this tab.';
}
$('connect').onclick = () => connect($('token').value.trim());
$('token').addEventListener('keydown', e => { if (e.key === 'Enter')
    $('connect').click(); });
const hasUnsavedVersions = () => outbox.length || recoveryRequired || recovery.some(item => !item.choice);
// Leaving during the undo window cancels the not-yet-submitted removal.
$('logout').onclick = () => {
    if (hasUnsavedVersions() && !confirm('Logout and permanently discard unsynced edits and recovery versions from this browser?'))
        return;
    if (!rememberToken(null)) {
        $('status').textContent = 'Could not clear remembered login. Clear this site’s browser storage manually or retry.';
        return;
    }
    if (journalKey) {
        try {
            localStorage.removeItem(journalKey);
        }
        catch {
            $('status').textContent = 'Could not clear local edits; logout paused.';
            return;
        }
    }
    location.reload();
};
void connect(savedToken(), true);
$('retry').onclick = async () => { if (await sendPending())
    await sync(); };
$('search').oninput = render;
window.addEventListener('beforeunload', e => { if (hasUnsavedVersions() && (!journalKey || journalError || recoveryRequired)) {
    e.preventDefault();
    e.returnValue = '';
} });
document.querySelectorAll('[data-kind]').forEach(b => b.onclick = () => { kind = b.dataset.kind; $('search').value = ''; render(); });
$('new').onsubmit = async (e) => { e.preventDefault(); if (await mutate(newRecord(kind, $('title').value.trim(), $('body').value, $('due').value)))
    $('new').reset(); };
window.addEventListener('online', () => token ? sync() : connect(savedToken(), true));
document.addEventListener('visibilitychange', () => { if (!document.hidden)
    void sync(); });
window.addEventListener('focus', () => { if (token)
    void sync(); });
