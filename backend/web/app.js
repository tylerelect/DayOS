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
let tickPublishEnabled = false;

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

// Geometry copied from the native NavigationIcons asset catalog. Never parse imported SVG.
const nativeIcons = {"git-merge":[["circle",{"cx":"18","cy":"18","r":"3"}],["circle",{"cx":"6","cy":"6","r":"3"}],["path",{"d":"M6 21V9a9 9 0 0 0 9 9"}]],"book-search":[["path",{"d":"M11 22H5.5a1 1 0 0 1 0-5h4.501"}],["path",{"d":"m21 22-1.879-1.878"}],["path",{"d":"M3 19.5v-15A2.5 2.5 0 0 1 5.5 2H18a1 1 0 0 1 1 1v8"}],["circle",{"cx":"17","cy":"18","r":"3"}]],"sun":[["circle",{"cx":"12","cy":"12","r":"4"}],["path",{"d":"M12 2v2"}],["path",{"d":"M12 20v2"}],["path",{"d":"m4.93 4.93 1.41 1.41"}],["path",{"d":"m17.66 17.66 1.41 1.41"}],["path",{"d":"M2 12h2"}],["path",{"d":"M20 12h2"}],["path",{"d":"m6.34 17.66-1.41 1.41"}],["path",{"d":"m19.07 4.93-1.41 1.41"}]],"rotate-ccw":[["path",{"d":"M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8"}],["path",{"d":"M3 3v5h5"}]],"folder":[["path",{"d":"M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z"}]],"chevron-left":[["path",{"d":"m15 18-6-6 6-6"}]],"trash":[["path",{"d":"M3 6h18M8 6V4a1 1 0 0 1 1-1h6a1 1 0 0 1 1 1v2M19 6l-1 14a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1L5 6M10 10v7M14 10v7"}]],"list-todo":[["path",{"d":"M13 5h8"}],["path",{"d":"M13 12h8"}],["path",{"d":"M13 19h8"}],["path",{"d":"m3 17 2 2 4-4"}],["rect",{"x":"3","y":"4","width":"6","height":"6","rx":"1"}]],"unplug":[["path",{"d":"m19 5 3-3"}],["path",{"d":"m2 22 3-3"}],["path",{"d":"M6.3 20.3a2.4 2.4 0 0 0 3.4 0L12 18l-6-6-2.3 2.3a2.4 2.4 0 0 0 0 3.4Z"}],["path",{"d":"M7.5 13.5 10 11"}],["path",{"d":"M10.5 16.5 13 14"}],["path",{"d":"m12 6 6 6 2.3-2.3a2.4 2.4 0 0 0 0-3.4l-2.6-2.6a2.4 2.4 0 0 0-3.4 0Z"}]],"calendar-days":[["path",{"d":"M8 2v3"}],["path",{"d":"M16 2v3"}],["rect",{"x":"3","y":"3","width":"18","height":"18","rx":"2"}],["path",{"d":"M3 9h18"}],["path",{"d":"M8 13h.01"}],["path",{"d":"M12 13h.01"}],["path",{"d":"M16 13h.01"}],["path",{"d":"M8 17h.01"}],["path",{"d":"M12 17h.01"}],["path",{"d":"M16 17h.01"}]],"layout-dashboard":[["rect",{"width":"7","height":"9","x":"3","y":"3","rx":"1"}],["rect",{"width":"7","height":"5","x":"14","y":"3","rx":"1"}],["rect",{"width":"7","height":"9","x":"14","y":"12","rx":"1"}],["rect",{"width":"7","height":"5","x":"3","y":"16","rx":"1"}]],"inbox":[["polyline",{"points":"22 12 16 12 14 15 10 15 8 12 2 12"}],["path",{"d":"M5.45 5.11 2 12v6a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-6l-3.45-6.89A2 2 0 0 0 16.76 4H7.24a2 2 0 0 0-1.79 1.11"}]],"house":[["path",{"d":"M15 21v-8a1 1 0 0 0-1-1h-4a1 1 0 0 0-1 1v8"}],["path",{"d":"M3 10a2 2 0 0 1 .709-1.528l7-6a2 2 0 0 1 2.582 0l7 6A2 2 0 0 1 21 10v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"}]],"cog":[["path",{"d":"M11 10.27 7 3.34"}],["path",{"d":"m11 13.73-4 6.93"}],["path",{"d":"M12 22v-2"}],["path",{"d":"M12 2v2"}],["path",{"d":"M14 12h8"}],["path",{"d":"m17 20.66-1-1.73"}],["path",{"d":"m17 3.34-1 1.73"}],["path",{"d":"M2 12h2"}],["path",{"d":"m20.66 17-1.73-1"}],["path",{"d":"m20.66 7-1.73 1"}],["path",{"d":"m3.34 17 1.73-1"}],["path",{"d":"m3.34 7 1.73 1"}],["circle",{"cx":"12","cy":"12","r":"2"}],["circle",{"cx":"12","cy":"12","r":"8"}]],"clock":[["circle",{"cx":"12","cy":"12","r":"9"}],["path",{"d":"M12 7v5l3 2"}]],"alert":[["circle",{"cx":"12","cy":"12","r":"9"}],["path",{"d":"M12 7v5m0 4h.01"}]]};
function nativeIcon(name) {
    const ns = 'http://www.w3.org/2000/svg', svg = document.createElementNS(ns, 'svg');
    for (const [k,v] of Object.entries({viewBox:'0 0 24 24',fill:'none',stroke:'currentColor','stroke-width':'2','stroke-linecap':'round','stroke-linejoin':'round','aria-hidden':'true',class:'native-icon'})) svg.setAttribute(k,v);
    for (const [tag,attrs] of nativeIcons[name] || []) { const n = document.createElementNS(ns,tag); for (const [k,v] of Object.entries(attrs)) n.setAttribute(k,v); svg.append(n); }
    return svg;
}
function appearance(value) {
    const mode = value === 'light' ? 'light' : 'dark';
    document.documentElement.dataset.appearance = mode;
    const b = $('appearance-toggle'); b.replaceChildren(nativeIcon('sun'), el('span',mode === 'dark' ? 'Light mode' : 'Dark mode'));
    b.setAttribute('aria-label', mode === 'dark' ? 'Switch to light mode' : 'Switch to dark mode');
    b.setAttribute('aria-pressed', String(mode === 'dark'));
    try { localStorage.setItem('dayos.appearance',mode); } catch {}
}
let savedAppearance = 'dark'; try { savedAppearance = localStorage.getItem('dayos.appearance') || 'dark'; } catch {}
appearance(savedAppearance);
$('appearance-toggle').onclick = () => appearance(document.documentElement.dataset.appearance === 'dark' ? 'light' : 'dark');
const navIcons = {today:'house',task:'list-todo',project:'folder',academics:'book-search',event:'calendar-days',source:'inbox',overview:'layout-dashboard',conflict:'git-merge',recovery:'rotate-ccw',settings:'cog',trash:'trash'};
for (const b of document.querySelectorAll('#nav [data-kind]')) { const icon = nativeIcon(navIcons[b.dataset.kind]); if (b.dataset.kind === 'trash') icon.classList.add('trash-icon'); b.querySelector('svg')?.replaceWith(icon); }
$('refresh-sync').onclick = async () => { if (!token) return; await sync(); };

let retryAfter = 0, lastRenderDay = '', lastPlanSignature = '';
// A failed paged pull can advance the cursor before rendering its changes.
let lastRenderedCursor = -1;
let history = null, recoveryRequired = false, recovery = [], offlineStartup = false;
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
// Persist the workspace snapshot with the journal so a remembered browser can open offline.
// An origin-wide Web Lock prevents two remembered tabs from overwriting each other's journal.
let journalKey = null, releaseJournal = null, journalError = false;
function persistJournal() {
    if (!journalKey)
        return true;
    try {
        localStorage.setItem(journalKey, JSON.stringify({ version: 1, history, cursor, records: [...records.values()], conflicts: [...conflicts.values()], outbox, recoveryRequired, recovery }));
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
            const savedRecords = saved.records ?? [], savedConflicts = saved.conflicts ?? [];
            if (saved.version !== 1 || !Array.isArray(savedRecords) || !Array.isArray(savedConflicts) || !Array.isArray(saved.outbox) || !Array.isArray(saved.recovery) || (saved.history !== null && typeof saved.history !== 'string') || (saved.cursor !== undefined && !Number.isSafeInteger(saved.cursor)) || typeof saved.recoveryRequired !== 'boolean' || savedRecords.some(r => !r || typeof r.id !== 'string') || savedConflicts.some(c => !c || typeof c.id !== 'string' || !c.local || !c.server) || saved.outbox.some(m => !m || typeof m.id !== 'string' || !Number.isSafeInteger(m.base) || !m.record || typeof m.record.id !== 'string' || m.base !== m.record.revision) || (saved.outbox.length && !saved.history))
                throw Error('Saved edit journal is invalid. Do not clear browser storage; export it for recovery.');
            history = saved.history;
            cursor = saved.cursor ?? 0;
            records = new Map(savedRecords.map(r => [r.id, r]));
            conflicts = new Map(savedConflicts.map(c => [c.id, c]));
            outbox = saved.outbox;
            recovery = saved.recovery;
            recoveryRequired = saved.recoveryRequired;
        }
        else {
            try {
                localStorage.setItem(key, JSON.stringify({ version: 1, history: null, cursor: 0, records: [], conflicts: [], outbox: [], recoveryRequired: false, recovery: [] }));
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
function queueLabel() { return outbox.length ? ' · ' + outbox.length + ' queued edits ' + (journalKey ? '(saved on this browser)' : '(this tab only)') : ''; }
function originalAlarmReview(r) {
    const p = (r.appleAlarmReview || '').split('|');
    const valid = v => v === 'v1:none' || (v.startsWith('v1:') && Number.isFinite(Date.parse(v.slice(3))));
    const same = (a,b) => a === b || (a !== 'v1:none' && b !== 'v1:none' && Math.floor(Date.parse(a.slice(3))/60000) === Math.floor(Date.parse(b.slice(3))/60000));
    const local = r.reminderSnoozedUntil ? 'v1:'+r.reminderSnoozedUntil : 'v1:none';
    return p.length===6 && p[0]==='v1' && p[1]===(r.appleAlarmBaseline||'') && valid(p[2]) && valid(p[3]) && same(p[2],local) && p[4]===r.appleContainer && ['', 'apple','dayos'].includes(p[5]) ? p : null;
}
function conflictAttention(visible = visibleRecords()) {
    const appleIssues = visible.filter(r => !r.purged && (r.appleIssue || (!r.deleted && !r.done && r.appleAlarmIssue)));
    const unresolved = [...conflicts.values()].filter(c => !c.resolved);
    return { appleIssues, unresolved, count: appleIssues.length + unresolved.length };
}
function syncStatus(message) {
    const count = token && message === 'Synced' ? conflictAttention().count : 0;
    const status = $('status'), label = message + queueLabel() + (count ? ` · ${count} conflict${count === 1 ? '' : 's'} for review` : '');
    // Keep an unchanged heartbeat from replacing the live region's text node.
    if (status.textContent !== label)
        status.textContent = label;
    status.dataset.state = message === 'Synced' ? (count ? 'review' : 'synced') : message === 'Syncing' ? 'syncing' : 'other';
    const retry = $('retry'), hideRetry = outbox.length === 0;
    if (retry.hidden !== hideRetry)
        retry.hidden = hideRetry;
}
function stopPolling() {
    clearInterval(timer);
    timer = null;
}
function startPolling() {
    stopPolling();
    if (!offlineStartup)
        timer = setInterval(sync, 1000);
}
function visibleRecords() { const result = new Map(records); for (const m of outbox)
    if (!result.get(m.record.id)?.purged) result.set(m.record.id, m.record); return [...result.values()]; }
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
        let reason = '';
        try {
            const payload = await response.json();
            if (typeof payload?.error === 'string')
                reason = payload.error.slice(0, 300);
        }
        catch { }
        const error = Error(reason ? `${reason} (${response.status})` : 'Request failed: ' + response.status);
        error.status = response.status;
        if (reason)
            error.reason = reason;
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
function applyRecord(r) { const current = records.get(r?.id); if (current?.purged || !r || current && current.revision > r.revision)
    return; if (r.purged === true) {
    records.set(r.id, r);
    return;
} if (r.kind && (current?.revision ?? -1) <= r.revision)
    records.set(r.id, r); }
function applyConflict(c) {
    const known = conflicts.get(c.id);
    const redacted = c.local.purged === true || c.server.purged === true;
    const knownRedacted = known?.local.purged === true || known?.server.purged === true;
    if (knownRedacted && !redacted) return;
    if (!known || (redacted && c.resolved && known.server.revision <= c.server.revision) || (!known.resolved && known.server.revision <= c.server.revision) || (known.resolved && c.resolved && c.server.revision > known.server.revision))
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
    syncStatus('Syncing');
    try {
        let p;
        do {
            const previousCursor = cursor, previousHistory = history;
            p = await api('changes?after=' + cursor);
            history = p.history;
            for (const c of p.changes) {
                if (c.record)
                    applyRecord(c.record);
                if (c.conflict)
                    applyConflict(c.conflict);
            }
            cursor = p.cursor;
            // A later page can fail. Keep every applied page in the offline snapshot.
            if (journalKey && (p.changes.length || cursor !== previousCursor || history !== previousHistory) && !persistJournal())
                return;
        } while (p.more);
        offlineStartup = false;
        syncStatus('Synced');
        startPolling();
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
        else if (isOfflineTransportError(e)) {
            offlineStartup = true;
            stopPolling();
            persistJournal();
            syncStatus('Offline · edits wait for reconnection');
        } else
            syncStatus(e.message + ' · retrying');
    }
    finally {
        busy = false;
        if (outbox.length && !offlineStartup && !writing && !recoveryRequired && !journalError && Date.now() >= retryAfter)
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
        else if (isOfflineTransportError(e)) {
            offlineStartup = true;
            stopPolling();
            persistJournal();
            syncStatus('Offline · pending edits saved locally');
        }
        else if (e.status === 400 || e.status === 409) {
            const item = { record: operation.record, mutation: operation, origin: 'Rejected edit', rejection: e.reason || (e.status === 400 ? 'The server rejected the record. Review the fields before retrying.' : 'The server rejected a duplicate operation or a permanently removed record.') };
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
    if (records.get(r.id)?.purged || r.purged || pendingPurges.has(r.id)) { syncStatus('This item was removed or is pending removal.'); return false; }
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
    if (offlineStartup) {
        if (journalKey && !journalError)
            return true;
        outbox.pop();
        syncStatus('Offline edits require remembered HTTPS storage; reconnect before retrying.');
        return false;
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
// Multi-record review edits are saved together locally; server revisions are checked per record.
async function queueReviewChanges(changes) {
    if(recoveryRequired || !history || !journalKey || journalError || busy || writing || changes.some(r=>queued(r.id) || (records.get(r.id)?.revision ?? 0)!==r.revision || [...conflicts.values()].some(c=>!c.resolved&&(c.local.id===r.id||c.server.id===r.id)))) { syncStatus('Review needs a remembered browser, current sync, and no conflicting edits.');return false; }
    const encoder=new TextEncoder();if(changes.some(r=>encoder.encode(r.title).length>1000||encoder.encode(r.body).length>200000||encoder.encode(r.recurrence||'').length>256))return false;
    const count=outbox.length;outbox.push(...changes.map(r=>({id:crypto.randomUUID(),base:r.revision,record:structuredClone(r)})));if(!persistJournal()){outbox.splice(count);return false;}syncStatus('Review saved locally');render();void sendPending();return true;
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
        for (const choice of (server?.purged ? ['server'] : ['local', 'server'])) {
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
    if (iconName === 'pencil') button.append(pencilIcon()); else if (iconName && nativeIcons[iconName]) button.append(nativeIcon(iconName));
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
    const linkedProject = r.project ? visibleRecords().find(p => p.id === r.project && !p.deleted && !p.purged && ['project', 'subject'].includes(p.kind)) : null;
    const project = r.project ? (linkedProject?.title || 'Project unavailable') : '';
    a.append(el('small', [r.due && 'Due ' + r.due, r.start && (isAllDay(r) ? 'All day · ' + dayKey(validDate(r.start)) : validDate(r.start)?.toLocaleString()), r.appleAlarmIssue, r.reminderSnoozedUntil && 'Reminder time ' + validDate(r.reminderSnoozedUntil)?.toLocaleString(), r.priority && r.priority !== 'none' && 'Priority ' + r.priority, project, r.source, r.model].filter(Boolean).join(' · ')));
    if (r.kind === 'overview') {
        const details = generationDetails(r);
        if (details)
            a.append(details);
    }
    if (r.kind === 'project') a.append(projectProgressNode(r), action('Open project', () => openProjectPlan(r)));
    if (['project', 'subject'].includes(r.kind)) a.append(linkedRecordsDisclosure(r));
    if (r.kind === 'event')
        a.append(action('Edit', () => eventDialog(r)));
    if (r.kind === 'task') {
        a.append(action(r.done ? 'Reopen' : 'Complete', () => completeReminder(r)));
        if (!r.done)
            a.append(action('Reschedule work', () => taskDialog(r, true)));
        if (!r.done)
            a.append(action('Postpone reminder', () => reminderSnoozeDialog(r)));
        if (tickPublishEligible(r))
            a.append(action('Copy to TickTick', () => tickPublishDialog(r)));
    }
    if (r.kind === 'source')
        a.append(action('Link project', () => linkSourceDialog(r)));
    if (['task', 'subject'].includes(r.kind) || (r.kind === 'source' && r.source === 'Web'))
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
    a.append(deleteControl(r));
    return a;
}
// Project and subject links always use stable IDs, including offline edits.
function projectPickerRows(rows, selected = '') {
    const projects = rows.filter(r => !r.deleted && !r.purged && ['project', 'subject'].includes(r.kind))
        .sort((a, b) => a.title.localeCompare(b.title) || a.id.localeCompare(b.id));
    const counts = new Map();
    for (const p of projects) counts.set(p.title, (counts.get(p.title) || 0) + 1);
    const options = [{ id: '', label: 'None' }, ...projects.map(p => ({ id: p.id,
        label: counts.get(p.title) > 1 ? `${p.title} · ${p.source || p.kind} · ${p.id.slice(-6)}` : p.title }))];
    // Preserve the old ID even if a project is deleted, absent or not yet synchronized.
    if (selected && !projects.some(p => p.id === selected)) options.push({ id: selected, label: 'Existing project (unavailable)' });
    return options;
}
function linkedProjectRecords(rows, id) {
    return rows.filter(r => r.id !== id && r.project === id && !r.deleted && !r.purged && ['task', 'event', 'source'].includes(r.kind))
        .sort((a, b) => a.title.localeCompare(b.title) || a.id.localeCompare(b.id));
}
function populateProjectPicker(select, selected) {
    for (const row of projectPickerRows(visibleRecords(), selected)) {
        const option = el('option', row.label); option.value = row.id; select.append(option);
    }
    select.value = selected || '';
}
function projectLinkError(rows, previous, selected) {
    if (!selected || selected === previous) return '';
    return rows.some(r => r.id === selected && !r.deleted && !r.purged && ['project', 'subject'].includes(r.kind))
        ? '' : 'The selected project is no longer available. Choose another project.';
}
function linkedRecordsDisclosure(record, rows = visibleRecords()) {
    const linked = linkedProjectRecords(rows, record.id), details = el('details');
    details.append(el('summary', `${linked.length} linked records`));
    for (const item of linked) {
        const row = el('div'); row.className = 'linked-record';
        row.append(el('small', `${item.kind}${item.source ? ' · ' + item.source : ''}`));
        if (item.kind === 'task') row.append(action(item.title, () => taskDialog(item)));
        else if (item.kind === 'event') row.append(action(item.title, () => eventDialog(item)));
        else {
            const content = el('details'); content.append(el('summary', item.title), el('p', item.body || 'No details.'));
            row.append(content, action('Link project', () => linkSourceDialog(item)));
        }
        details.append(row);
    }
    return details;
}
function linkSourceDialog(record) {
    const dialog = $('task-dialog');
    dialog.replaceChildren();
    const select = el('select');
    select.id = 'source-project-select';
    const label = el('label', 'Project / subject'); label.htmlFor = select.id;
    populateProjectPicker(select, record.project);
    const status = el('p'); status.setAttribute('role', 'status');
    const save = action('Save', async () => {
        const rows = visibleRecords(), current = rows.find(r => r.id === record.id);
        if (!current || current.revision !== record.revision || current.deleted || current.purged || queued(record.id) ||
            [...conflicts.values()].some(c => !c.resolved && (c.local.id === record.id || c.server.id === record.id))) {
            status.textContent = 'Source changed. Close and reopen to review the current version.'; return;
        }
        const error = projectLinkError(rows, record.project, select.value);
        if (error) { status.textContent = error; return; }
        if (select.value === (record.project || '')) { dialog.close(); return; }
        save.disabled = true;
        try {
            if (await mutate({ ...record, project: select.value })) dialog.close();
            else status.textContent = 'Link not saved. Check sync or recovery.';
        } finally { save.disabled = false; }
    });
    dialog.append(el('h2', 'Link source to project'), el('p', record.title), label, select, save, action('Cancel', () => dialog.close()), status);
    dialog.showModal();
}
function deleteControl(record, close) {
    const controls = el('span');
    const remove = action('Delete', () => {
        const linked = !!(record.appleBaseline || record.appleLink || record.appleApproved);
        const confirmation = action(record.appleRecurringReminder ? 'Delete entire Apple Reminders series' : linked ? 'Delete from DayOS and Apple' : 'Delete from DayOS', async () => {
            if (recoveryRequired || queued(record.id) || JSON.stringify(visibleRecords().find(r=>r.id===record.id)) !== JSON.stringify(record) || [...conflicts.values()].some(c => !c.resolved && (c.local.id === record.id || c.server.id === record.id))) {
                syncStatus('Record changed. Review the current version before deleting.');
                return;
            }
            if (await mutate({ ...record, deleted: true, appleFutureEvents: false, appleDeleteRequested: linked, appleDeleteSeries: record.appleRecurringReminder === true })) close?.();
        });
        controls.replaceChildren(el('span', 'Delete “' + record.title + '”? '), confirmation, action('Cancel', () => controls.replaceChildren(remove)));
        confirmation.focus();
    });
    controls.append(remove);
    return controls;
}
const pendingPurges = new Map();
function undoPurge(id) { pendingPurges.delete(id); render(); }
function schedulePurges(selected, before, completed = false) {
    const proof = history, secret = token, ticket = {};
    for (const r of selected) if (!pendingPurges.has(r.id)) pendingPurges.set(r.id, ticket);
    setTimeout(async () => {
        for (const r of selected) {
            if (pendingPurges.get(r.id) !== ticket) continue;
            pendingPurges.delete(r.id); render();
            if (token !== secret || recoveryRequired) continue;
            // The original checkpoint remains valid through normal sync, but fails closed after a restore.
            await purgeNow(r, before, completed, proof);
        }
        if (token === secret) void sync();
    }, 5000);
    render();
}
function purgeControl(record) {
    if (pendingPurges.has(record.id)) return action('Undo (5 seconds)', () => undoPurge(record.id));
    return action('Purge permanently', () => {
        if (!confirm(`Permanently remove “${record.title}” after a five-second Undo window? Backups may remain.`)) return;
        schedulePurges([record]);
    });
}
async function purgeNow(record, before, completed = false, proof = history) {
        const blocked = busy || writing || outbox.length || recoveryRequired || recovery.some(item => !item.choice) || [...conflicts.values()].some(c => !c.resolved) || [...records.values()].some(r => !r.purged && r.appleIssue);
        if (blocked) {
            syncStatus('Sync pending edits and review recovery or conflicts before purging.');
            return;
        }
        const current = records.get(record.id);
        if (!current || (!current.deleted && !(completed && current.kind === "task" && current.done)) || current.purged || current.revision !== record.revision || queued(record.id)) {
            syncStatus('Record changed. Sync and review Recently Deleted before purging.');
            return;
        }
        writing = true;
        let stale = false;
        try {
            const result = await api('purge', {id: record.id, expected: record.revision, before, completed}, proof);
            history = result.history;
            if (result.record?.purged !== true)
                throw Error('The server did not confirm the purge. Refresh Recently Deleted before retrying.');
            applyRecord(result.record);
            const journalSaved = persistJournal();
            render();
            syncStatus(journalSaved ? 'Removed from active workspace history. Backups and other copies may remain; this is not secure erasure.' : 'Purge completed, but browser storage could not save sync history. Reconnect before making edits.');
        } catch (e) {
            if (e instanceof HistoryChanged) pauseForRecovery();
            else if (e.status === 409) {
                stale = true;
                syncStatus('Record changed. Sync and review Recently Deleted before purging.');
            } else syncStatus(e.message);
        } finally {
            writing = false;
        }
        if (stale) void sync();
}
function diff(c) {
    const changes = [];
    for (const [key, label] of Object.entries({kind:'Type',title:'Title',body:'Details',project:'Project',due:'Due',start:'Start',end:'End',done:'Completed',completedAt:'Completion history',deleted:'Deleted',purged:'Permanently removed',source:'Source',model:'Model',created:'Created',parent:'Parent',projectPlan:'Project plan',estimatedMinutes:'Planned minutes',priority:'Priority',allDay:'All day',calendarOverride:'Calendar override',profile:'Profile',recurrence:'Repeat',appleCopyBaseline:'Apple copy baseline',appleCopyRemoved:'Apple copy removed',appleIdentity:'Apple item identity',appleContainer:'Apple calendar or list',appleObserved:'Observed Apple version',appleIssue:'Apple review issue',appleResolution:'Apple resolution',appleBaseline:'Apple sync baseline',appleAlarmBaseline:'Original Apple alarm baseline',appleAlarmIssue:'Original Apple alarm review',appleAlarmReview:'Original Apple alarm decision',reminderSnoozedUntil:'Reminder time',appleRecurringEvent:'Apple event repeats',appleFutureEvents:'Future occurrences',appleCompletionOf:'Apple completion source',appleRecurringReminder:'Apple reminder repeats',appleDeleteSeries:'Delete Apple series',appleOriginalRemoved:'Apple original removed',appleLink:'Apple copy link',appleApproved:'Apple copy approved',appleTarget:'Apple destination',appleDeleteRequested:'Apple deletion requested'})) {
        const values = [c.server, c.local].map(r => {
            if (key === 'allDay') return r.allDay == null ? (r.kind === 'event' ? 'Legacy (inferred ' + (isAllDay(r) ? 'all day' : 'timed') + ')' : '') : r.allDay;
            if (['calendarOverride','appleApproved','appleDeleteRequested','appleCopyRemoved','appleFutureEvents','appleDeleteSeries','appleOriginalRemoved'].includes(key)) return r[key] === true;
            if (['appleRecurringEvent','appleRecurringReminder'].includes(key)) return r[key] === undefined || r[key] === null ? 'Unspecified' : r[key] === true;
            if (key === 'projectPlan') return r.projectPlan ? JSON.stringify(r.projectPlan) : '';
            return r[key] ?? '';
        });
        if (values[0] === values[1]) continue;
        const format = value => {
            if (['start','end','due'].includes(key) && validDate(value)) {
                if (value.length === 10) return validDate(value).toLocaleDateString();
                return validDate(value).toLocaleString(undefined, {year:'numeric',month:'short',day:'numeric',hour:'numeric',minute:'2-digit',second:'2-digit',fractionalSecondDigits:3,timeZoneName:'short'});
            }
            if (key === 'project' || key === 'parent') return records.get(value)?.title || value || 'None';
            if (key === 'recurrence' && value) return recurrenceScheduleLabel(value);
            if (key === 'body' && String(value).length > 240) return String(value).slice(0, 240) + '…';
            if (typeof value === 'boolean') return value ? 'Yes' : 'No';
            return String(value || 'None');
        };
        if (['start','end'].includes(key) && values.every(v => v.length > 10 && validDate(v)) && +validDate(values[0]) === +validDate(values[1])) continue;
        changes.push(label + ' — server: ' + format(values[0]) + ' · submitted: ' + format(values[1]));
    }
    return changes;
}
function conflictComparison(c) {
    const disclosure = el('details'), summary = el('summary', 'Compare full versions');
    disclosure.append(summary);
    let loaded = false;
    disclosure.addEventListener('toggle', () => {
        if (!disclosure.open || loaded) return;
        loaded = true;
        const fields = [['Type','kind'],['Title','title'],['Details','body'],['Project','project'],['Due','due'],['Start','start'],['End','end'],['Reminder snoozed until','reminderSnoozedUntil'],['Completed','done'],['Completion history','completedAt'],['Deleted','deleted'],['Permanently removed','purged'],['Source','source'],['Model','model'],['Created','created'],['Parent','parent'],['Planned minutes','estimatedMinutes'],['Priority','priority'],['All day','allDay'],['Calendar override','calendarOverride'],['Profile','profile'],['Repeat','recurrence'],['Apple copy baseline','appleCopyBaseline'],['Apple copy removed','appleCopyRemoved'],['Apple item identity','appleIdentity'],['Apple calendar or list','appleContainer'],['Observed Apple version','appleObserved'],['Apple review issue','appleIssue'],['Apple resolution','appleResolution'],['Apple sync baseline','appleBaseline'],['Original Apple alarm baseline','appleAlarmBaseline'],['Original Apple alarm review','appleAlarmIssue'],['Original Apple alarm decision','appleAlarmReview'],['Apple event repeats','appleRecurringEvent'],['Future occurrences','appleFutureEvents'],['Apple completion source','appleCompletionOf'],['Apple reminder repeats','appleRecurringReminder'],['Delete Apple series','appleDeleteSeries'],['Apple original removed','appleOriginalRemoved'],['Apple copy link','appleLink'],['Apple copy approved','appleApproved'],['Apple destination','appleTarget'],['Apple deletion requested','appleDeleteRequested'],['Revision','revision']];
        for (const [heading, record] of [['Server version',c.server],['Submitted version',c.local]]) {
            const section = el('section'), title = el('h3', heading);
            section.append(title);
            for (const [label,key] of fields) {
                const value = key === 'allDay' && record.allDay == null && record.kind === 'event' ? 'Legacy (inferred ' + (isAllDay(record) ? 'all day' : 'timed') + ')' : record[key];
                const line = el('p', label + ': ' + (value === undefined || value === null || value === '' ? 'None' : typeof value === 'boolean' ? (value ? 'Yes' : 'No') : String(value)));
                if (key === 'body' || key === 'appleIssue') line.className = 'conflict-full-text';
                section.append(line);
            }
            disclosure.append(section);
        }
    });
    return disclosure;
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
    const visible = visibleRecords(), all = visible.filter(r => !r.deleted && !r.purged && profileVisible(r)), items = $('items');
    const { appleIssues, count: conflictCount } = conflictAttention(visible);
    const badgeCount = conflictCount + (recoveryRequired ? 1 : 0) + recovery.filter(r => !r.choice).length;
    const settingsButton = document.querySelector('#nav [data-kind=settings]');
    settingsButton.querySelector('.nav-badge')?.remove();
    if (badgeCount) { const badge = el('span', String(badgeCount)); badge.className = 'nav-badge'; settingsButton.append(badge); }
    $('home-plan').hidden = kind !== 'today';
    $('refresh-sync').hidden = !token;
    const keepSettings = kind === 'settings' && items.dataset.view === 'settings' && items.children.length > 0;
    if (!keepSettings) items.replaceChildren();
    const hasTrash = visible.some(r => !r.purged && (pendingPurges.has(r.id) || r.deleted || (r.kind === 'setting' && r.id.startsWith('recurrence-review-') && r.body === 'dismissed' && !r.deleted)));
    $('trash-nav').dataset.hasItems = String(hasTrash);
    items.dataset.view = kind;
    $('heading').textContent = ({ today: 'Home', task: 'Tasks', project: 'Projects', event: 'Calendar', source: 'Inbox', overview: 'Overviews', conflict: 'Conflicts', recovery: 'Recovery', academics: 'Academics', settings: 'Settings', trash: 'Recently Deleted' })[kind];
    $('date').textContent = new Date().toLocaleDateString(undefined, { dateStyle: 'full' });
    $('new').hidden = kind !== 'source';
    $('create-menu').hidden = !['today','task','project','event','academics'].includes(kind);
    $('create-context').hidden = !['task','project','event'].includes(kind);
    $('create-context').textContent = kind==='task'?'New reminder':kind==='project'?'New project':'New event';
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
        for(const [id,n] of [['settings-conflicts',conflictCount],['settings-recovery',(recoveryRequired?1:0)+recovery.filter(r=>!r.choice).length]]){const b=$(id);if(b){b.querySelector('.nav-badge')?.remove();if(n){const badge=el('span',String(n));badge.className='nav-badge';b.append(badge);}}}
        return;
    }
    if (kind === 'trash') {
        for (const r of visible)
            if ((r.deleted || pendingPurges.has(r.id)) && !r.purged) {
                const a = el('article');
                a.append(el('h2', r.title)); if (!pendingPurges.has(r.id) && r.deleted) a.append(action('Restore', () => mutate({ ...r, deleted: false, appleDeleteRequested: false }))); a.append(purgeControl(r));
                items.append(a);
            }
        const candidates = new Map(analyzeRecurrence(all).map(c => [c.id, c]));
        for (const r of all.filter(r => r.kind === 'setting' && r.id.startsWith('recurrence-review-') && r.body === 'dismissed')) {
            const a = el('article'), c = candidates.get(r.id);
            a.append(el('h2', c?.title || (r.title === 'Recurrence review' ? 'Removed repeating suggestion' : r.title)), el('p', 'Ignored repeating suggestion · original records unchanged'), action('Restore suggestion', () => mutate({ ...r, body: 'unreviewed' })));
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
        if (!unresolved.length && !appleIssues.length)
            items.append(el('p', 'No unresolved conflicts.'));
        for (const r of appleIssues) {
            const a = el('article');
            a.append(el('h2', (r.deleted ? 'Deleted record: ' : '') + r.title));
            if (r.appleAlarmIssue && !r.deleted && !r.done) {
                a.append(el('p', r.appleAlarmIssue));
                const pin = originalAlarmReview(r);
                if (pin && !r.appleIssue) {
                    const label = v => v === 'v1:none' ? 'No saved alarm' : new Date(v.slice(3)).toLocaleString();
                    a.append(el('p', 'DayOS: '+label(pin[2])+' · Apple: '+label(pin[3])));
                    if (pin[5] || queued(r.id)) {
                        a.append(el('p','Waiting for an authorized Apple reminder writer.'));
                        if(pin[5]&&!queued(r.id))a.append(action('Cancel alarm decision',async()=>{
                            if(busy||writing||!currentReminder(r))return;
                            const selected=[...pin];selected[5]='';if(await mutate({...r,appleAlarmReview:selected.join('|')}))render();
                        }));
                    } else for (const choice of ['apple','dayos']) a.append(action(choice==='apple'?'Keep Apple alarm':'Keep DayOS reminder time', async()=>{
                        if (busy || writing || !currentReminder(r) || r.appleIssue || !originalAlarmReview(r)) return;
                        const selected = [...pin]; selected[5] = choice;
                        if (await mutate({...r,appleAlarmReview:selected.join('|')})) render();
                    }));
                } else a.append(el('p','Refresh on the authorized Apple device to review supported saved alarms.'));
            }
            if (!r.appleIssue) { items.append(a); continue; }
            const preview = el('p', r.appleIssue); preview.className = 'apple-conflict-preview'; a.append(preview);
            const copyIssue = r.appleIssue.startsWith('Calendar copy changed in Apple: ') || r.appleIssue.startsWith('Apple Calendar copy change cannot be represented safely: ');
            const manualCopyReview = copyIssue && (r.deleted || r.appleIssue.startsWith('Apple Calendar copy change cannot be represented safely: '));
            if (manualCopyReview)
                a.append(el('p', r.deleted ? 'Restore the DayOS item before reviewing its Calendar copy.' : 'Resolve the unsupported change in Calendar, then refresh.'));
            else if (r.appleResolution || queued(r.id))
                a.append(el('p', 'Waiting for an authorized Apple device.'));
            else for (const resolution of ['apple', 'dayos'])
                a.append(action(resolution === 'apple' ? 'Keep Apple version' : 'Keep DayOS version', async () => {
                    if (busy || writing || recoveryRequired) return;
                    if (resolution === 'dayos' && r.deleted && !confirm(r.appleRecurringReminder ? 'Delete the entire Apple Reminders series?' : 'Delete this changed item from Apple?')) return;
                    const current = records.get(r.id);
                    if (!current || queued(r.id) || current.revision !== r.revision || current.appleObserved !== r.appleObserved || current.appleIssue !== r.appleIssue || current.appleResolution) {
                        syncStatus('Record changed. Review the current Apple issue before choosing.');
                        return;
                    }
                    if (await mutate({ ...current, appleResolution: resolution, ...(resolution === 'dayos' && current.deleted && current.appleRecurringReminder ? {appleDeleteSeries: true} : {}) })) render();
                }));
            items.append(a);
        }
        for (const c of unresolved) {
            const a = el('article');
            a.append(el('h2', (c.local.deleted || c.server.deleted ? 'Deleted record: ' : '') + c.local.title));
            a.append(el('p', `Server revision ${c.server.revision} · Submitted revision ${c.local.revision}`));
            const differences = diff(c);
            for (const difference of differences) a.append(el('p', difference));
            if (!differences.length) a.append(el('p', 'No planner-field differences; refresh to reconcile sync metadata.'));
            a.append(conflictComparison(c));
            if(c.local.conversionIntent||c.local.kind!==c.server.kind)a.append(el('p','Type changed. Keep the server version and reopen it to review a new conversion.'));
            for (const choice of (c.local.conversionIntent||c.local.kind!==c.server.kind?['server']:['local','server']))
                a.append(action(choice === 'local' ? 'Keep submitted version' : 'Keep server version', async () => {
                    if (busy || writing || recoveryRequired)
                        return;
                    writing = true;
                    let refresh = false;
                    try {
                        const result = await api('conflicts/resolve', { id: c.id, choice, expected: c.server.revision });
                        applyResult(result);
                        if (journalKey)
                            persistJournal();
                        render();
                        if (result.conflict && !result.conflict.resolved)
                            $('status').textContent = 'The server version changed. Review the updated differences.';
                    }
                    catch (e) {
                        if (e instanceof HistoryChanged)
                            pauseForRecovery();
                        else {
                            refresh = e.status === 400 || e.status === 409;
                            $('status').textContent = refresh ? 'Resolution not saved: ' + (e.reason || e.message) + '. Refreshing the current versions.' : e.message;
                        }
                    }
                    finally {
                        writing = false;
                    }
                    if (refresh)
                        void sync();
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
        renderProgress(all, $('items'));
        const projects=all.filter(r=>r.kind==='project'&&!r.done);
        if(projects.length){const panel=el('article');panel.append(el('h2','Active projects'));for(const r of projects){panel.append(action(r.title,()=>openProjectPlan(r)),projectProgressNode(r,visible,()=>{kind='project';$('search').value='';render();openProjectPlan(r);}));}planning.append(panel);}
        renderHomePlan(dailyPlan(tasks, events, now));
        renderCompletionChecks(all, activity);
        renderRecurrenceEntry(all, activity, candidates);
        renderDetected(all, activity, candidates);
        const active = activeOverview(all);
        renderDailyPlan(active, dailyPlan(tasks, events, now), now, planning);
        const suggestions = all.filter(r => r.kind === 'suggestion' && !r.done && r.source === active?.id && dayKey(validDate(active?.created) || new Date(0)) === dayKey(new Date()));
        if (suggestions.length) {
            planning.append(el('h2', 'Suggested actions'));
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
    const filtered = all.filter(r => r.kind === kind && (kind !== 'task' || taskFilter === 'All' || (taskFilter === 'Completed' ? r.done : !r.done)) && (!query || (r.title + '\n' + r.body).toLowerCase().includes(query))).sort((a, b) => kind === 'event' ? a.start.localeCompare(b.start) : kind === 'task' ? Number(a.done) - Number(b.done) || (a.due || '9999').localeCompare(b.due || '9999') || priorityRank(a) - priorityRank(b) || a.title.localeCompare(b.title) || a.id.localeCompare(b.id) : b.created.localeCompare(a.created));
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
// Task editor: a new start keeps the current positive duration (e.g. 1.5 h), else 30 min. Elapsed ms, so midnight and DST carry.
function movedEnd(oldStart, oldEnd, newStart) { return new Date(+newStart + (oldStart && oldEnd && +oldEnd > +oldStart ? +oldEnd - +oldStart : 30 * 60000)); }
// Task editor reminder rule: undefined keeps the saved field, '' clears a shown future reminder, otherwise a future ISO time.
function reminderField(initial, value, now) {
    if (value === initial) return undefined;
    if (!value) return initial ? '' : undefined;
    const d = validDate(value);
    if (!d || +d <= now) throw Error('Choose a future reminder time, or clear it.');
    return d.toISOString();
}
function isAllDay(r) { if (r.kind !== 'event')
    return false; if (typeof r.allDay === 'boolean')
    return r.allDay; const a = validDate(r.start), b = validDate(r.end); return !!(a && b && b > a && a.getHours() === 0 && a.getMinutes() === 0 && a.getSeconds() === 0 && b.getHours() === 0 && b.getMinutes() === 0 && b.getSeconds() === 0); }
function timeLabel(r) { if (isAllDay(r))
    return 'All day'; const a = validDate(r.start), b = validDate(r.end), fmt = d => d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }); return a ? fmt(a) + (b && b > a ? ' – ' + fmt(b) : '') : (r.due ? 'Due ' + r.due : 'Unscheduled'); }
function isImportedEvent(r) { return r.kind === 'event' && r.source.startsWith('Calendar:'); }
function planSignature(p) { return JSON.stringify(Object.values(p).map(rows => rows.map(r => r.id + ':' + r.revision).sort())); }
function priorityRank(r) { return ({high: 0, medium: 1, low: 2})[r.priority] ?? 3; }
function todayRecords(records, now) {
    const tasks = records.filter(r => r.kind === 'task' && !r.deleted && !r.done)
        .sort((a, b) => (a.due || '9999').localeCompare(b.due || '9999') || priorityRank(a) - priorityRank(b) ||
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
let homePlanExpanded = false;
function renderHomePlan(p) {
    lastPlanSignature = planSignature(p);
    const host = $('home-plan'); host.replaceChildren();
    const groups = [['Overdue',p.overdue,'alert'],['Due today',p.due,'list-todo'],['Scheduled work',p.scheduled,'clock'],['Remaining calendar',p.upcoming,'calendar-days']].filter(([label,rows]) => label !== 'Overdue' || rows.length);
    const strip = action('', () => { homePlanExpanded = !homePlanExpanded; renderHomePlan(p); });
    strip.className = 'plan-strip'; strip.setAttribute('aria-label','Your plan today: '+groups.map(([label,rows])=>label+' '+rows.length).join(', ')); strip.setAttribute('aria-expanded',String(homePlanExpanded));
    for (const [label,rows,icon] of groups) { const item = el('span'); item.className = label === 'Overdue' ? 'plan-count overdue' : 'plan-count'; item.append(nativeIcon(icon),el('span',String(rows.length))); if(label === 'Overdue') item.append(el('span','Overdue')); strip.append(item); }
    strip.append(el('span',homePlanExpanded ? '▴' : '▾')); host.append(strip);
    if (homePlanExpanded) { const menu = el('div'); menu.className='plan-shortcuts'; for (const [label,rows,icon] of groups) menu.append(action(label+' · '+rows.length,()=>{ homePlanExpanded=false; renderHomePlan(p); showPlanGroup(label,rows); },icon)); host.append(menu); }
}
function showPlanGroup(label,rows) {
    const dialog=$('task-dialog'); dialog.replaceChildren(el('h2',label));
    if(!rows.length) dialog.append(el('p','Nothing here today.'));
    for(const r of rows) dialog.append(action(r.title+' · '+(r.start ? timeLabel(r) : r.due || 'Unscheduled'),()=>{dialog.close(); r.kind==='event'?eventDialog(r):taskDialog(r);}));
    dialog.append(action('Close',()=>dialog.close())); dialog.showModal();
}
function renderDailyPlan(active, p, now, planning) {
    lastPlanSignature = planSignature(p);
    planning.append(el('h2', 'Saved AI analysis'));
    const requests = macRequests();
    const current = requests.find(r => macJobActive(macJob(r)));
    planning.append(action(current ? 'Mac analysis · ' + (queued(current.id) ? 'Waiting to sync' : macJobLabel(macJob(current))) : 'Mac analysis requests', macDialog));
    if (active) {
        const a = el('article');
        a.append(el('h3', active.title), el('small', new Date(active.created).toLocaleString() + ' · ' + active.model), el('p', dayKey(validDate(active.created) || new Date(0)) === dayKey(now) ? 'Generated today. May not include later changes.' : 'Older snapshot — not today’s live plan.'), action('View overview', () => viewOverview(active)));
        planning.append(a);
    }
    else
        planning.append(el('p', 'Generate an overview on your Apple device to see it here.'));
}

// Remote analysis uses the same server-owned lifecycle as the native apps.
function macRequests() {
    return visibleRecords().filter(r => !r.deleted && r.kind === 'setting' && r.model === 'MLX' && r.id.startsWith('mlx-request-'))
        .sort((a, b) => b.created.localeCompare(a.created));
}
function macJob(r) {
    try { const j = JSON.parse(r.body); if (j && ['queued', 'processing', 'completed', 'failed', 'timedOut', 'cancelled'].includes(j.status)) return j; } catch {}
    return { status: r.done ? (r.body ? 'completed' : 'cancelled') : 'queued', updated: r.created, result: r.done ? r.body : null };
}
function macJobActive(j) { return ['queued', 'processing'].includes(j.status); }
function macJobLabel(j) { return ({ queued: 'Queued', processing: 'Processing', completed: 'Completed', failed: 'Failed', timedOut: 'Timed out', cancelled: 'Cancelled' })[j.status]; }
async function macCommand(command) {
    if (!token || !history || recoveryRequired) throw Error('Pair and sync the workspace first.');
    const proof = history;
    const response = await fetch('/api/mac-analysis', { method: 'POST', headers: { Authorization: 'Bearer ' + token, 'Content-Type': 'application/json', 'DayOS-History': proof }, body: JSON.stringify(command), cache: 'no-store', redirect: 'error', signal: AbortSignal.timeout(10000) });
    if (response.status === 412) { pauseForRecovery(); throw Error('Review workspace recovery first.'); }
    if (!response.ok) throw Error(response.status === 409 ? 'Request changed. Refresh and try again.' : 'Mac analysis unavailable (' + response.status + '). Check server version and connection.');
    return response.json();
}
async function macDialog() {
    const dialog = $('task-dialog');
    dialog.replaceChildren(el('h2', 'Mac Analysis'), el('p', 'Checking connection…'));
    if (!dialog.open) dialog.showModal();
    const message = el('p'), content = el('div');
    let working = false;
    const refresh = async (command = { action: 'status' }) => {
        if (working) return;
        working = true;
        let workers = [], available = false, problem = '';
        try {
            const result = await macCommand(command);
            workers = result.workers || []; available = true;
            // Only the normal sync path advances the workspace checkpoint.
            await sync();
        } catch (e) { problem = e.message; }
        working = false;
        if (!dialog.open || !dialog.contains(content)) return;
        message.textContent = problem || (workers.some(w => w.capability === 'ready' && !w.busy) ? 'Mac available. Approve the request in DayOS on your Mac.' : workers.some(w => w.capability === 'ready') ? 'Mac connected but busy.' : workers.some(w => w.capability === 'unavailable') ? 'Start local MLX on your Mac.' : workers.some(w => w.capability === 'disabled') ? 'Remote analysis is disabled on your Mac.' : 'No recent Mac connection. Open DayOS and start MLX.');
        content.replaceChildren();
        const requests = macRequests();
        if (!requests.some(r => macJobActive(macJob(r)))) {
            content.append(action('Request analysis on Mac', async () => {
                if (working) return;
                working = true;
                const active = activeOverview(visibleRecords());
                try { await mutate({ ...newRecord('setting', 'Mac analysis request', '', ''), id: 'mlx-request-' + crypto.randomUUID(), source: active?.id || '', model: 'MLX' }); }
                finally { working = false; }
                await refresh();
            }));
        }
        for (const r of requests) {
            const j = macJob(r), pending = queued(r.id), a = el('article');
            a.append(el('h3', pending ? 'Waiting to sync' : j.status === 'queued' && available && !workers.some(w => w.capability === 'ready' && !w.busy) ? 'Waiting for Mac' : macJobLabel(j)),
                el('p', 'Requested: ' + new Date(r.created).toLocaleString()),
                el('p', 'Updated: ' + new Date(j.updated || r.created).toLocaleString()));
            if (j.error) a.append(el('p', j.error));
            if (j.deadline && j.status === 'processing') a.append(el('p', 'Deadline: ' + new Date(j.deadline).toLocaleString()));
            if (macJobActive(j) && !pending && available) a.append(action('Cancel request', () => { if (confirm('Cancel this request? Late results will not be saved.')) refresh({ action: 'cancel', id: r.id }); }));
            else if (!macJobActive(j) && j.status !== 'completed' && available) {
                const attempt = 'mlx-request-' + crypto.randomUUID();
                a.append(action('Retry request', () => refresh({ action: 'retry', id: r.id, attempt })));
            }
            if (j.status === 'completed') {
                const result = records.get(j.result);
                if (result && !result.deleted) a.append(action('View result', () => { dialog.close(); viewOverview(result); }));
                else a.append(el('p', 'Result not available. Refresh sync.'));
            }
            content.append(a);
        }
    };
    dialog.replaceChildren(el('h2', 'Mac Analysis'), message, action('Check connection', () => refresh()), content, action('Close', () => dialog.close()));
    await refresh();
    const interval = setInterval(() => { if (!dialog.open || !dialog.contains(content)) clearInterval(interval); else void refresh(); }, 10000);
}

// ── Task prompts and recurrence review ──

function followUp(r) {
    if (r.kind !== 'task' || r.done || r.deleted || r.purged)
        return null;
    if (validDate(r.reminderSnoozedUntil))
        return validDate(r.reminderSnoozedUntil);
    const end = validDate(r.end), start = validDate(r.start), created = validDate(r.created);
    return end || (start && new Date(+start + (r.estimatedMinutes || 60) * 60000)) || validDate(r.due && r.due + 'T18:00:00') || (created && new Date(+created + 86400000));
}
function dueTasks(all) { const blocked = new Set([...conflicts.values()].filter(c => !c.resolved).flatMap(c => [c.local.id, c.server.id])); return recoveryRequired ? [] : all.filter(r => { const d = followUp(r); return !queued(r.id) && !blocked.has(r.id) && !r.appleIssue && !pendingPurges.has(r.id) && d && +d <= Date.now(); }); }
function currentReminder(r) {
    const current=visibleRecords().find(x=>x.id===r.id);
    return !recoveryRequired&&current&&!current.deleted&&!current.purged&&!pendingPurges.has(r.id)&&!queued(r.id)&&!current.appleIssue&&JSON.stringify(current)===JSON.stringify(r)&&![...conflicts.values()].some(c=>!c.resolved&&(c.local.id===r.id||c.server.id===r.id));
}
async function completeReminder(r) {
    if(!currentReminder(r)){syncStatus('Task changed or needs review.');return false;}
    return mutate({...r,done:!r.done,reminderSnoozedUntil:!r.done||(+validDate(r.reminderSnoozedUntil)<=Date.now())?'':r.reminderSnoozedUntil});
}
function convertibleInPlace(r) {
    return ['task','event'].includes(r.kind)&&['Manual','Web'].includes(r.source)&&!r.model&&!r.done&&!r.deleted&&!r.purged&&!r.completedAt&&!r.parent&&!r.recurrence&&!r.appleApproved&&!r.calendarOverride&&!r.conversionIntent&&['appleLink','appleIdentity','appleContainer','appleBaseline','appleCopyBaseline','appleObserved','appleIssue','appleResolution','appleCompletionOf','appleFutureEvents','appleDeleteRequested','appleDeleteSeries','appleOriginalRemoved','appleCopyRemoved'].every(k=>!r[k])&&['appleAlarmBaseline','appleAlarmIssue','appleAlarmReview','appleRecurringEvent','appleRecurringReminder'].every(k=>r[k]==null)&&r.revision>0&&!visibleRecords().some(x=>x.parent===r.id);
}
function conversionDialog(r) {
    if(!currentReminder(r)){syncStatus('Item changed or needs review.');return;}
    const workspace=history,dialog=$('task-dialog'), wasOpen=dialog.open;dialog.replaceChildren();const form=el('form'),target=r.kind==='task'?'event':'task',eligible=convertibleInPlace(r),range=scheduledRange(r),a=range?new Date(range[0]):new Date(Date.now()+3600000),b=range?new Date(range[1]):new Date(+a+(r.estimatedMinutes>0?r.estimatedMinutes:60)*60000);
    const local=d=>dayKey(d)+'T'+String(d.getHours()).padStart(2,'0')+':'+String(d.getMinutes()).padStart(2,'0')+':'+String(d.getSeconds()).padStart(2,'0');
    const field=(name,type,value)=>{const l=el('label',name),input=el('input');input.type=type;if(type==='checkbox')input.checked=value;else input.value=value;l.append(input);form.append(l);return input;};
    form.append(el('h2',`Convert ${r.kind} → ${target}`),el('p',r.title),el('p',r.body||''),el('p',`Profile: ${r.profile||'Unassigned'} · Project association is retained.`));
    const separate=field('Create separate unlinked record instead','checkbox',!eligible);separate.disabled=!eligible;if(!eligible)form.append(el('p','Protected or unsynced items cannot change type in place. The original is preserved.'));
    const scheduled=field('Schedule work','checkbox',target==='event'||(!!range&&!isAllDay(r)));scheduled.parentElement.hidden=target==='event';
    const all=field('All day','checkbox',false);all.parentElement.hidden=target!=='event';
    const start=field('Start','datetime-local',local(a)),end=field('End (exclusive for all-day)','datetime-local',local(b));start.step=end.step=1;
    const due=field('Optional date-only deadline','date','');due.parentElement.hidden=target==='event';
    form.append(el('p',target==='event'?'Task deadline, priority, estimate and reminder alarm will not transfer.':'No deadline or alarm is inferred from the old event. A scheduled duration supplies an estimate. All-day events are unscheduled by default.'),el('p','No Apple approval, recurrence, provider identity or completion history is carried to the new type.'));
    const summary=el('div'),status=el('p'),review=field('I reviewed the type, field changes and overlaps','checkbox',false),save=el('button','Save conversion');save.type='submit';
    const values=()=>{const has=target==='event'||scheduled.checked;let av=validDate(start.value),bv=validDate(end.value);if(!has)return {start:'',end:'',a:null,b:null};if(!av||!bv||bv<=av)return null;return {start:all.checked?start.value:av.toISOString(),end:all.checked?end.value:bv.toISOString(),a:+av,b:+bv};};
    const show=()=>{start.parentElement.hidden=end.parentElement.hidden=target==='task'&&!scheduled.checked;summary.replaceChildren();const v=values();if(!v){summary.append(el('p','Choose an end after the start.'));save.disabled=true;return;}const overlaps=v.a!==null?proposedOverlaps(visibleRecords(),separate.checked?'':r.id,v.a,v.b):[];summary.append(el('p',overlaps.length?`Overlaps · ${overlaps.length}`:'No overlaps'));for(const x of overlaps)summary.append(el('p',overlapLine(x,v.b)));save.disabled=!review.checked;};
    all.onchange=()=>{const av=validDate(start.value),bv=validDate(end.value);start.type=end.type=all.checked?'date':'datetime-local';if(av)start.value=all.checked?dayKey(av):local(av);if(bv)end.value=all.checked?dayKey(bv):local(bv);};
    for(const node of [separate,scheduled,all,start,end,due])node.addEventListener('change',()=>{review.checked=false;show();});review.onchange=show;
    form.append(summary,save,action('Cancel',()=>dialog.close()),status);form.onsubmit=async e=>{e.preventDefault();if(!review.checked||workspace!==history||!currentReminder(r)||(!separate.checked&&!convertibleInPlace(r))){status.textContent='Record or workspace changed. Reopen to review.';return;}const v=values();if(!v)return;const overlaps=v.a!==null?proposedOverlaps(visibleRecords(),separate.checked?'':r.id,v.a,v.b):[];if(overlaps.length&&!confirm('Current overlaps:\n'+overlaps.map(x=>overlapLine(x,v.b)).join('\n')+'\nSave anyway?'))return;const next={...newRecord(target,r.title,r.body,target==='task'?due.value:''),project:r.project,profile:r.profile||'',start:v.start,end:v.end};if(!separate.checked)Object.assign(next,{id:r.id,revision:r.revision,created:r.created,source:r.source,model:r.model,conversionIntent:`v1:${r.kind}:${r.revision}`});if(target==='event')Object.assign(next,{allDay:all.checked,reminderSnoozedUntil:''});else if(v.a!==null)next.estimatedMinutes=Math.ceil((v.b-v.a)/60000);save.disabled=true;try{if(await mutate(next))dialog.close();else status.textContent='Conversion not saved; review sync.';}finally{save.disabled=false;}};
    dialog.append(form);show();if(!wasOpen)dialog.showModal();
}
function reminderSnoozeDialog(r, initialMode='reminder') {
    if(!currentReminder(r)||r.done){syncStatus('Task changed or needs review.');return;}
    const workspace=history,dialog=$('task-dialog');dialog.replaceChildren();
    const form=el('form'), status=el('p'), save=el('button','Save'), mode=el('select'), fields=el('div'), summary=el('div');
    const range=scheduledRange(r), originalEnd=validDate(r.end), now=Date.now();
    const duration=range?range[1]-range[0]:(r.estimatedMinutes>0?r.estimatedMinutes:60)*60000;
    const active=()=>range&&originalEnd&&range[0]<=Date.now()&&Date.now()<range[1];
    const local=d=>dayKey(d)+'T'+String(d.getHours()).padStart(2,'0')+':'+String(d.getMinutes()).padStart(2,'0')+':'+String(d.getSeconds()).padStart(2,'0');
    const select=(node,options)=>{for(const [v,t] of options){const o=el('option',t);o.value=v;node.append(o);}};
    select(mode,[['reminder','Remind me later'],['move','Reschedule work'],...(active()&&r.source!==PROJECT_STUDY_SOURCE?[['extend','Extend current session']]:[])]);mode.value=initialMode;
    const draft=(anchor,absolute)=>({anchor,absolute:local(new Date(absolute??anchor+3600000)),relative:!absolute,amount:'1',unit:'Hours',clear:false});
    const saved=validDate(r.reminderSnoozedUntil), drafts={reminder:draft(now,saved&&+saved>now?+saved:undefined),move:draft(now,range&&range[0]>now?range[0]:undefined),extend:draft(range?.[1]??now)};
    const selected=d=>{if(!d.relative){const date=validDate(d.absolute);return date?+date:null;}if(!/^\d+$/.test(d.amount))return null;const n=Number(d.amount),limit={Minutes:525600,Hours:8760,Days:365}[d.unit];if(!Number.isSafeInteger(n)||n<1||n>limit)return null;if(d.unit==='Days'){const date=new Date(d.anchor);date.setDate(date.getDate()+n);return +date;}return d.anchor+n*(d.unit==='Hours'?3600000:60000);};
    const proposed=()=>{const d=drafts[mode.value],time=selected(d);if(time===null)return null;return mode.value==='extend'&&range?[range[0],time]:mode.value==='move'?[time,time+duration]:null;};
    const show=()=>{const d=drafts[mode.value],time=selected(d);summary.replaceChildren();if(d.relative)summary.append(el('p','From: '+new Date(d.anchor).toLocaleString()));const reminder=mode.value==='reminder';if(reminder){summary.append(el('p',d.clear?'Clear the saved postponement; normal reminder timing resumes.':time===null?'Choose a valid amount or date.':'Next reminder: '+new Date(time).toLocaleString()),el('p','Deadline and scheduled work remain unchanged.'));if(range)summary.append(el('p',`Work: ${new Date(range[0]).toLocaleString()} – ${new Date(range[1]).toLocaleString()}`));save.disabled=!d.clear&&!(time>Date.now());}
        else{const p=proposed();save.disabled=!p||p[1]<=p[0]||(mode.value==='extend'?(!active()||p[1]<=range[1]):p[0]<=Date.now());if(p&&p[1]>p[0]){summary.append(el('p',`Proposed: ${new Date(p[0]).toLocaleString()} – ${new Date(p[1]).toLocaleString()} · ${(p[1]-p[0])/60000} minutes${range?'':' (new estimated block)'}`));const overlaps=proposedOverlaps(visibleRecords(),r.id,...p);if(overlaps.length){const details=el('details');details.append(el('summary',`Overlaps · ${overlaps.length}`));for(const c of overlaps){details.append(el('p',`${c.record.title} · ${c.record.kind} · ${c.record.profile||'Unassigned'} · ${c.record.source} · ${c.record.id.slice(0,8)}\n${new Date(c.start).toLocaleString()} – ${new Date(c.end).toLocaleString()}\nIntersection: ${new Date(c.intersection).toLocaleString()} – ${new Date(Math.min(c.end,p[1])).toLocaleString()}${mode.value==='extend'?(c.start<range[1]&&c.end>range[0]?' · Existing overlap':' · Introduced by extension'):''}`));}summary.append(details);}else summary.append(el('p','No overlaps'));}if(mode.value==='extend'&&!active())summary.append(el('p','Session ended; select another mode.'));}
        if(r.due)summary.append(el('p','Deadline unchanged: '+r.due));};
    const build=()=>{fields.replaceChildren();const d=drafts[mode.value],ext=mode.value==='extend',rel=el('select');select(rel,[['in',ext?'Add':'In'],['at',ext?'New end':'At']]);rel.value=d.relative?'in':'at';const label=el('label','Time selection');label.append(rel);fields.append(label);rel.onchange=()=>{d.relative=rel.value==='in';build();};
        if(d.relative){const n=el('input'),u=el('select'),nl=el('label','Amount'),ul=el('label','Unit');n.type='number';n.min=1;n.step=1;n.value=d.amount;select(u,['Minutes','Hours','Days'].map(x=>[x,x]));u.value=d.unit;nl.append(n);ul.append(u);fields.append(nl,ul);const update=()=>{d.amount=n.value;d.unit=u.value;if(!ext)d.anchor=Date.now();d.clear=false;show();};n.oninput=update;u.onchange=update;fields.append(el('p','Relative amounts use the captured anchor; days use local calendar dates.'));for(const [label,amount,unit] of [['15m',15,'Minutes'],['30m',30,'Minutes'],['1h',1,'Hours'],['2h',2,'Hours'],['4h',4,'Hours'],['3 days',3,'Days']])fields.append(action(label,()=>{if(!ext)d.anchor=Date.now();d.amount=String(amount);d.unit=unit;d.clear=false;build();}));fields.append(action(ext?'Add 1 day':'Tomorrow · 9 AM',()=>{if(ext){d.amount='1';d.unit='Days';}else{const next=addDays(new Date(),1);next.setHours(9,0,0,0);d.absolute=local(next);d.relative=false;}d.clear=false;build();}));}
        else{const input=el('input'),l=el('label',ext?'New end':'Date and time');input.type='datetime-local';input.step=1;input.value=d.absolute;l.append(input);fields.append(l);input.oninput=()=>{d.absolute=input.value;d.clear=false;show();};}
        if(mode.value==='reminder'){const c=el('input'),l=el('label','Clear snooze');c.type='checkbox';c.checked=d.clear;l.prepend(c);c.onchange=()=>{d.clear=c.checked;show();};fields.append(l);}show();};
    mode.onchange=build;const ml=el('label','Action');ml.append(mode);status.setAttribute('role','status');save.type='submit';form.append(el('h2','Postpone · '+r.title),ml,fields,summary,action('Convert to Calendar event…',()=>conversionDialog(r)),save,action('Cancel',()=>dialog.close()),status);
    form.onsubmit=async e=>{e.preventDefault();if(workspace!==history||!currentReminder(r)){status.textContent='Task or workspace changed. Review the current record.';return;}show();if(save.disabled)return;const d=drafts[mode.value],p=proposed();let next;if(mode.value==='reminder'){next={...r,reminderSnoozedUntil:d.clear?'':new Date(selected(d)).toISOString()};}else{if(!p)return;const conflicts=proposedOverlaps(visibleRecords(),r.id,...p);if(r.source===PROJECT_STUDY_SOURCE&&(conflicts.length||mode.value==='extend'||dayKey(new Date(p[0]))!==r.due)){status.textContent='Approved study bookings must remain conflict-free and on their approved day. Regenerate the schedule.';return;}if(conflicts.length&&!confirm('Overlaps:\n'+conflicts.map(c=>overlapLine(c,p[1])).join('\n')+'\nSave anyway?'))return;next={...r,start:new Date(p[0]).toISOString(),end:new Date(p[1]).toISOString()};}save.disabled=true;try{if(await mutate(next))dialog.close();else status.textContent='Edit not saved. Check sync or recovery.';}finally{save.disabled=false;}};
    dialog.append(form);build();dialog.showModal();
}
function taskActions(container, r) {
    container.append(action('Mark complete', () => completeReminder(r)), action('Postpone', () => reminderSnoozeDialog(r)), deleteControl(r));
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
    const text = el('span', 'Ignored repeating suggestion: ' + c.title);
    text.setAttribute('role', 'status');
    const undo = action('Undo ignore', () => { const pending = pendingRemovals.get(c.id); if (!pending)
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
    const visible = candidates.filter(c => !['dismissed', 'deleted'].includes(reviewDecision(c)) && !pendingRemovals.has(c.id));
    if (!visible.length)
        a.append(el('p', 'No repeating tasks detected.'));
    for (const c of visible) {
        const row = el('div');
        row.className = 'recurrence-row';
        const b = action('', () => openRecurrenceReview(c));
        b.className = 'recurrence-card';
        b.append(el('small', reviewDecision(c) === 'reviewed' ? 'Reviewed activity' : 'Needs review'), el('strong', c.title), el('span', `${c.occurrences.length} occurrences · ${c.pattern}${reviewDecision(c) === 'reviewed' ? ' · Reviewed' : ''}`));
        const remove = action('Ignore', () => removeRecurringSuggestion(c));
        remove.className = 'recurrence-remove';
        remove.setAttribute('aria-label', 'Ignore repeating suggestion: ' + c.title);
        remove.disabled = queued(c.id);
        row.append(b, remove);
        a.append(row);
    }
    const ignored = candidates.filter(c=>reviewDecision(c)==='dismissed'); if(ignored.length){const d=el('details');d.append(el('summary','Ignored suggestions ('+ignored.length+')'));for(const c of ignored)d.append(action(c.title,()=>openRecurrenceReview(c)));a.append(d);}
    items.append(a);
}
function calendarTaskDraft(r) { if (isAllDay(r))
    return { ...newRecord('task', r.title, r.body, dayKey(validDate(r.start))), id: 'work-' + r.id, source: 'Calendar task · ' + r.id }; return { ...newRecord('task', r.title, r.body, ''), id: 'work-' + r.id, start: r.start, end: r.end, source: 'Calendar task · ' + r.id, estimatedMinutes: Math.max(5, Math.min(10080, Math.round((validDate(r.end) - validDate(r.start)) / 60000))) }; }
// Keep the wire rule private to the editor; all visible options are readable labels.
const recurrenceDayCodes = ['MO','TU','WE','TH','FR','SA','SU'];
const recurrenceDayNames = ['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
function recurrenceScheduleLabel(rule) {
    if (!rule) return 'No repeat schedule';
    const fields = new Map();
    for (const part of rule.split(';')) {
        const pair = part.split('=');
        if (pair.length !== 2 || fields.has(pair[0]) || !['FREQ','INTERVAL','BYDAY','BYMONTHDAY'].includes(pair[0])) return 'Custom saved schedule';
        fields.set(...pair);
    }
    const interval = Number(fields.get('INTERVAL') || 1), days = fields.get('BYDAY')?.split(',') || [];
    if (!Number.isInteger(interval) || interval < 1 || interval > 99 || days.some(d => !recurrenceDayCodes.includes(d))) return 'Custom saved schedule';
    if (fields.get('FREQ') === 'DAILY' && !days.length && !fields.has('BYMONTHDAY')) return interval === 1 ? 'Every day' : `Every ${interval} days`;
    if (fields.get('FREQ') === 'WEEKLY' && !fields.has('BYMONTHDAY')) {
        const ordered = recurrenceDayCodes.filter(d => days.includes(d));
        if (interval === 1 && ordered.join(',') === 'MO,TU,WE,TH,FR') return 'Weekdays (Mon–Fri)';
        if (interval === 1 && ordered.join(',') === 'SA,SU') return 'Weekends (Sat–Sun)';
        const base = interval === 1 ? 'Weekly' : `Every ${interval} weeks`;
        return base + (ordered.length ? ' · ' + ordered.map(d => recurrenceDayNames[recurrenceDayCodes.indexOf(d)]).join(', ') : '');
    }
    if (fields.get('FREQ') === 'MONTHLY' && !days.length) {
        const base = interval === 1 ? 'Monthly' : `Every ${interval} months`;
        if (!fields.has('BYMONTHDAY')) return base;
        const day = Number(fields.get('BYMONTHDAY'));
        return Number.isInteger(day) && day >= 1 && day <= 31 ? `${base} · day ${day}` : 'Custom saved schedule';
    }
    return 'Custom saved schedule';
}
function recurrenceScheduleOptions(c, current) {
    const rules = ['', 'FREQ=DAILY', 'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR', 'FREQ=WEEKLY;BYDAY=SA,SU'];
    const observed = new Set(c.occurrences.filter(o => !o.future && validDate(o.date)).map(o => recurrenceDayCodes[(validDate(o.date).getDay()+6)%7]));
    const ordered = recurrenceDayCodes.filter(d => observed.has(d));
    if (ordered.length && ordered.length < 7) rules.push('FREQ=WEEKLY;BYDAY=' + ordered.join(','));
    rules.push('FREQ=WEEKLY', 'FREQ=WEEKLY;INTERVAL=2', ...recurrenceDayCodes.map(d=>'FREQ=WEEKLY;BYDAY='+d), ...recurrenceDayCodes.map(d=>'FREQ=WEEKLY;INTERVAL=2;BYDAY='+d), 'FREQ=MONTHLY');
    const last = validDate(c.occurrences.at(-1)?.date);
    if (last) rules.push('FREQ=MONTHLY;BYMONTHDAY='+last.getDate());
    if (c.rule) rules.push(c.rule);
    rules.push(current);
    return [...new Set(rules)].map(rule=>[rule, recurrenceScheduleLabel(rule)]);
}
function openRecurrenceReview(c) {
    const dialog = $('recurrence-dialog'), out = $('recurrence-results');
    $('recurrence-title').textContent = 'Repeating activity';
    out.replaceChildren();
    const card = el('article'); card.className = 'recurrence-editor';
    const decision = reviewDecision(c), previous = reviewRecord(c), seriesID = c.id+'-series', oldSeries = records.get(seriesID), snapshot = new Map(records);
    const anchor = oldSeries || c.occurrences.map(o=>snapshot.get(o.id)).find(r=>r&&!r.deleted);
    const group = heading => { const section=el('section');section.className='review-group';section.append(el('h3',heading));card.append(section);return section; };
    const field = (section, label, value, values, type='text') => { const row=el('label'), caption=el('span',label), input=el(values?'select':'input'); if(values){for(const [v,t] of values){const o=el('option',t);o.value=v;input.append(o);}}else input.type=type; input.value=value; row.append(caption,input);section.append(row);return input; };
    const checkbox = (section, label, checked) => { const row=el('label'), input=el('input');row.className='review-toggle';input.type='checkbox';input.checked=checked;row.append(input,el('span',label));section.append(row);return input; };
    const activity=group('Activity');
    const title=field(activity,'Title',oldSeries?.title || c.title), category=field(activity,'Category',previous.model || oldSeries?.model || (c.occurrences.some(o=>o.kind==='task')?'task':'event'),[['task','Task'],['habit','Habit'],['event','Calendar event']]);
    if(!category.value) category.value=c.occurrences.some(o=>o.kind==='task')?'task':'event';
    const profile=field(activity,'Profile',oldSeries?.profile || 'Personal',[['Personal','Personal'],['School','School'],['Work','Work']]);
    const timing=group('Schedule'), initialRule=oldSeries ? (oldSeries.recurrence || '') : (c.rule || '');
    const schedule=field(timing,'Repeat',initialRule,recurrenceScheduleOptions(c,initialRule));
    const scheduleHelp=el('p');scheduleHelp.className='review-help';timing.append(scheduleHelp);
    const scheduled=checkbox(timing,'Schedule time',!!(anchor?.start || anchor?.end)), allDay=checkbox(timing,'All day',!!anchor && isAllDay(anchor));
    const dateValue=(date, dayOnly)=>date ? (dayOnly?dayKey(date):dayKey(date)+'T'+[date.getHours(),date.getMinutes(),date.getSeconds()].map(n=>String(n).padStart(2,'0')).join(':')) : '';
    const start=field(timing,'Start','','','datetime-local'), end=field(timing,'End','','','datetime-local');
    start.step=end.step='1';
    const due=field(timing,'Due',anchor?.due || '',null,'date');
    const setRange=(a,b)=>{const dayOnly=category.value==='event' && allDay.checked; start.type=end.type=dayOnly?'date':'datetime-local'; start.value=dateValue(a,dayOnly);end.value=dateValue(b,dayOnly);end.parentElement.firstChild.textContent=dayOnly?'End (exclusive)':'End';};
    setRange(validDate(anchor?.start),validDate(anchor?.end));
    const updateDates=()=>{const event=category.value==='event';allDay.parentElement.hidden=!event || !scheduled.checked;start.parentElement.hidden=end.parentElement.hidden=!scheduled.checked;due.parentElement.hidden=event;};
    const apple=group('Apple integration');
    const target=field(apple,'Destination',oldSeries?.appleTarget || ((oldSeries?.appleLink ? oldSeries.kind : category.value)==='event'?'calendar':'reminders'),[['calendar','Apple Calendar'],['reminders','Apple Reminders']]);
    const approve=checkbox(apple,'Publish via Apple device',oldSeries?.appleApproved===true);
    let targetEdited=!!oldSeries?.appleTarget || !!oldSeries?.appleLink;target.disabled=!!oldSeries?.appleLink;
    const appleHelp=el('p');appleHelp.className='review-help';apple.append(appleHelp);
    const updateHelp=()=>{scheduleHelp.textContent=!schedule.value?'No repeat schedule is inferred from low-confidence evidence. Choose a schedule if this should repeat.':recurrenceScheduleLabel(schedule.value)==='Custom saved schedule'?'The existing custom rule is preserved unless you choose a different schedule.':'';scheduleHelp.hidden=!scheduleHelp.textContent;appleHelp.textContent=(target.value==='calendar'?'Uses start and end, or an unscheduled task’s due date.':'Uses the event start or task follow-up date.')+' Enable writing on a paired Apple device.'+(oldSeries?.appleLink?' The existing destination is locked to avoid duplicate copies.':'');};
    let dirty=false, saving=false, datesEdited=false;
    card.addEventListener('input',()=>{dirty=true;});card.addEventListener('change',()=>{dirty=true;});
    for(const input of [start,end,due])input.addEventListener('change',()=>{datesEdited=true;});
    schedule.onchange=updateHelp;target.onchange=()=>{targetEdited=true;updateHelp();};
    category.onchange=()=>{const a=validDate(start.value),b=validDate(end.value);if(!targetEdited)target.value=category.value==='event'?'calendar':'reminders';setRange(a,b);updateDates();updateHelp();};
    scheduled.onchange=()=>{datesEdited=true;if(scheduled.checked && !validDate(start.value)){const a=validDate(due.value)||new Date();setRange(a,new Date(+a+3600000));}updateDates();};
    allDay.onchange=()=>{datesEdited=true;const a=validDate(start.value)||new Date();let b=validDate(end.value)||new Date(+a+3600000);if(allDay.checked&&dayKey(a)===dayKey(b))b=addDays(a,1);setRange(a,b);};
    updateDates();updateHelp();
    const evidence=group('Detected evidence');
    const facts=el('dl');facts.className='review-facts';for(const [label,value] of [['Pattern',c.pattern],['Confidence',c.confidence],['Occurrences',String(c.occurrences.length)],['Approximate time',c.approximateTime],['Next detected date',validDate(c.nextDate)?.toLocaleDateString()]])if(value)facts.append(el('dt',label),el('dd',value));evidence.append(facts);
    const reviewSection=group('Review');
    const reviewStatus=el('p', decision==='reviewed'?'Reviewed':decision==='dismissed'?'Ignored · restore to review again':'Needs review · confirm to save activity settings.');reviewStatus.className='review-help';reviewSection.append(reviewStatus);
    const feedback=el('p');feedback.setAttribute('role','status');reviewSection.append(feedback);
    const closeReview=()=>{dirty=false;dialog.close();};
    const save=async mode=>{if(saving)return;if(!title.value.trim() && mode==='reviewed'){feedback.textContent='Enter a title.';return;} if(mode==='deleted'&&!confirm('Stop this activity and remove its unfinished tasks and upcoming events? Historical completions and past events remain. This requests removal of linked items on an authorized Apple device. Original repeating Apple reminders require separate series confirmation.'))return;
        const review={...previous,body:mode,model:category.value,deleted:false}; const changes=[];
        if(mode==='reviewed'){
            if(oldSeries?.appleLink && target.value !== (oldSeries.appleTarget || (oldSeries.kind==='event'?'calendar':'reminders'))){feedback.textContent='Keep the existing linked Apple destination to avoid duplicates.';return;}
            const series={...(oldSeries || newRecord('task',title.value.trim(),'','')),id:seriesID,kind:category.value==='event'?'event':'task',title:title.value.trim(),source:oldSeries?.source || 'DayOS recurring series',model:category.value,recurrence:schedule.value,profile:profile.value,appleApproved:approve.checked,appleTarget:target.value,deleted:false};
            const dayOnly=series.kind==='event' && allDay.checked && scheduled.checked;
            const a=validDate(start.value), b=validDate(end.value);
            if(datesEdited && scheduled.checked && (!a||!b||b<=a)){feedback.textContent='End must be after start.';return;}
            // Preserve original dates when untouched, including precise seconds; never recopy the earliest occurrence on subsequent edits.
            series.start=scheduled.checked?(datesEdited?(a?(dayOnly?dayKey(a):a.toISOString()):''):(anchor?.start||'')):'';
            series.end=scheduled.checked?(datesEdited?(b?(dayOnly?dayKey(b):b.toISOString()):''):(anchor?.end||'')):'';
            series.due=due.value;
            if(series.kind==='event'){series.allDay=dayOnly;}else{delete series.allDay;delete series.calendarOverride;}
            for(const key of ['start','end']){const date=validDate(series[key]);if(date)series[key]=dayOnly?dayKey(date):date.toISOString();}
            if(dayOnly && (!validDate(series.start)||!validDate(series.end)||series.end<=series.start)){feedback.textContent='Choose an end date after the start date.';return;}
            changes.push(series);for(const o of c.occurrences){const r=snapshot.get(o.id);if(r&&!r.deleted&&r.id!==seriesID)changes.push({...r,parent:seriesID,profile:profile.value});}
        }else if(mode==='deleted'){if(oldSeries&&!oldSeries.deleted)changes.push({...oldSeries,deleted:true,appleFutureEvents:false,appleDeleteRequested:true});const ids=new Set(c.occurrences.map(o=>o.id));for(const r of snapshot.values())if(!r.deleted&&!r.done&&['task','event'].includes(r.kind)&&!(r.kind==='event'&&validDate(r.end||r.start)&&validDate(r.end||r.start)<=new Date())&&r.id!==seriesID&&(ids.has(r.id)||r.parent===seriesID))changes.push({...r,deleted:true,appleFutureEvents:false,appleDeleteRequested:true});}
        changes.push(review);
        saving=true;try {if(await queueReviewChanges(changes)){closeReview();}else feedback.textContent='Could not save the review. Check sync, conflicts or recovery before retrying.';}finally{saving=false;}
    };
    const actions=el('div');actions.className='review-actions';
    const primary=action(decision==='reviewed'?'Save changes':'Confirm & save',()=>save('reviewed'));actions.append(primary);
    if(decision==='dismissed')actions.append(action('Restore suggestion',async()=>{if(await setReviewDecision(c,'unreviewed'))closeReview();}));
    else actions.append(action('Ignore suggestion',()=>{closeReview();removeRecurringSuggestion(c);}));
    const del=action('Delete activity…',()=>save('deleted'));del.classList.add('review-delete');actions.append(del);reviewSection.append(actions);
    reviewSection.append(el('p','Ignoring is reversible. Deleting removes detected DayOS records and requests removal of their linked Apple originals and copies.'));
    const details = el('details');
    details.append(el('summary', `All ${c.occurrences.length} dated records and gaps`), el('p', c.context), el('p', 'Titles: ' + c.variations.join(' • ')));
    const list = el('ol');
    for (const o of c.occurrences) {
        list.append(el('li', (validDate(o.date)?.toLocaleDateString() || o.date) + (o.time ? ' · ' + o.time : '') + (o.future ? ' · Upcoming' : '') + ' · ' + o.title + ' · ' + o.kind + (o.gapDays === null ? ' · First date' : ` · ${o.gapDays} calendar-day gap`)));
    }
    details.append(list);
    for (const note of c.irregularities)
        details.append(el('p', note));
    details.append(el('small', 'Future entries are excluded from confidence. Scheduled dates do not prove completion. Time zone: ' + Intl.DateTimeFormat().resolvedOptions().timeZone + '.'));
    evidence.append(details);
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
    const requestClose=()=>{if(!saving && (!dirty || confirm('Discard unsaved activity changes?')))closeReview();};
    $('recurrence-close').onclick = requestClose;
    dialog.oncancel = event => { event.preventDefault();requestClose(); };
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

// Only real, recorded ISO timestamps contribute to the heatmap, matching DayCore.
function completionInstant(value) {
    if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$/.test(value)) return null;
    const civil = new Date(value.slice(0, 10) + 'T00:00:00Z'), date = new Date(value);
    if (!Number.isFinite(+civil) || civil.toISOString().slice(0, 10) !== value.slice(0, 10) || !Number.isFinite(+date)) return null;
    return date;
}
function completionActivity(rows, reference = new Date()) {
    const tasks = rows.filter(r => r.kind === 'task' && !r.deleted && !r.purged), done = tasks.filter(r => r.done);
    const localDay = new Date(reference); localDay.setHours(0, 0, 0, 0);
    const days = Array.from({ length: 84 }, (_, i) => dayKey(addDays(localDay, i - 83)));
    const byDay = new Map(days.map(key => [key, []]));
    let undated = 0;
    for (const task of done) {
        const date = completionInstant(task.completedAt);
        if (!date) { undated++; continue; }
        byDay.get(dayKey(date))?.push(task);
    }
    for (const matches of byDay.values()) matches.sort((a, b) => +completionInstant(a.completedAt) - +completionInstant(b.completedAt) || a.id.localeCompare(b.id));
    const today = dayKey(localDay), overdue = tasks.filter(r => !r.done && r.due && r.due < today).length;
    return { total: tasks.length, complete: done.length, overdue, undated, days, byDay };
}
function renderProgress(all, items) {
    const activity = completionActivity(all), a = el('article');
    a.append(el('h2', 'Progress'), el('p', `${activity.complete} of ${activity.total} tasks complete · ${activity.total - activity.complete} open · ${activity.overdue} overdue`));
    const bar = el('progress'); bar.max = Math.max(1, activity.total); bar.value = activity.complete;
    bar.setAttribute('aria-label', 'Task completion');
    a.append(bar, el('h3', 'Completion activity · last 84 days'));
    const grid = el('div'); grid.className = 'heatmap'; grid.setAttribute('role', 'group');
    grid.setAttribute('aria-label', 'Daily completions, oldest to newest');
    for (const date of activity.days) {
        const matches = activity.byDay.get(date), n = matches.length;
        const b = action('', () => {
            const dialog = $('task-dialog');
            dialog.replaceChildren(el('h2', 'Completed ' + date), el('p', `${n} recorded completion${n === 1 ? '' : 's'}`));
            if (matches.length) {
                const list = el('ul');
                for (const task of matches) list.append(el('li', task.title));
                dialog.append(list);
            } else dialog.append(el('p', 'No recorded completions.'));
            dialog.append(action('Close', () => dialog.close())); dialog.showModal();
        });
        b.className = 'heat-' + Math.min(n, 4); b.title = `${date}: ${n} completed`;
        b.dataset.date = date; b.setAttribute('aria-label', b.title); grid.append(b);
    }
    const legend = el('div'); legend.className = 'heatmap-legend';
    legend.setAttribute('aria-label', 'Color scale: zero to four or more completions');
    legend.append(el('small', 'Fewer'));
    for (let n = 0; n <= 4; n++) { const swatch = el('span'); swatch.className = 'heat-' + n; swatch.setAttribute('aria-hidden', 'true'); legend.append(swatch); }
    legend.append(el('small', 'More'));
    a.append(grid, legend);
    if (activity.undated) a.append(el('small', `${activity.undated} historical completion${activity.undated === 1 ? '' : 's'} without a valid recorded date not plotted.`));
    items.append(a);
}
// One palette drives the actual buttons, swatches, and live custom color preview.
function appleSourceInfo(name) { const d=$('task-dialog'); d.replaceChildren(el('h2',name),el('p','Open DayOS Settings on a paired Apple device to grant permissions and enable this integration. The browser displays the synchronized records but cannot access EventKit directly.'),action('Close',()=>d.close())); d.showModal(); }
function renderSettings(items) {
    const storage = el('article'), cutoff = el('input'), include = el('input'); cutoff.type='date'; cutoff.value = new Date(Date.now()-365*86400000).toISOString().slice(0,10); include.type='checkbox';
    const opt=el('label','Include completed task history'); opt.prepend(include);
    storage.append(el('h2','Storage cleanup'),el('p','Remove already-deleted records created before the selected date. Completed history is optional; linked records and conflicts are protected.'),cutoff,opt,action('Review cleanup',async()=>{
        const before=cutoff.value, completed=include.checked;
        if(!before || before>new Date().toISOString().slice(0,10)) return;
        const selected=[...records.values()].filter(r=>!r.purged&&r.kind!=='setting'&&((r.deleted&&r.created?.slice(0,10)<before)||(completed&&r.kind==='task'&&r.done&&r.source!=='DayOS milestone'&&!r.recurrence&&r.completedAt?.slice(0,10)<before)));
        if(!selected.length || !confirm(`Permanently remove up to ${selected.length} old records? Backups may remain.`)) return;
        schedulePurges(selected,before,completed);
    }),action('Compact server database',async()=>{if(!confirm('Compact the server database? Sync markers are preserved.'))return; if(busy||writing||outbox.length||recoveryRequired)return;writing=true;try{const result=await api('compact',{confirm:true});history=result.history;persistJournal();syncStatus('Server database compacted.');}catch(e){if(e instanceof HistoryChanged)pauseForRecovery();else syncStatus(e.message);}finally{writing=false;}})); if(pendingPurges.size)storage.append(action('Undo pending removal',()=>{pendingPurges.clear();render();})); items.append(storage);
    const workspace = el('article'); workspace.append(el('h2','Workspace'), action('Conflicts',()=>{kind='conflict';render();},'git-merge'),action('Recovery',()=>{kind='recovery';render();},'rotate-ccw'),action('Recently Deleted',()=>{kind='trash';render();},'trash')); workspace.children[1].id='settings-conflicts'; workspace.children[2].id='settings-recovery'; items.append(workspace);
    const imports = el('article'); imports.append(el('h2','Import & pairing'),action('TickTick',tickDialog,'list-todo'),action('ChatGPT',importChats,'inbox'),action('Image / Live Text',captureDialog,'inbox'),action('Apple Calendar',()=>appleSourceInfo('Apple Calendar'),'calendar-days'),action('Apple Reminders',()=>appleSourceInfo('Apple Reminders'),'list-todo')); items.append(imports);
    const mac = el('article');
    mac.append(el('h2', 'Mac Analysis'), el('p', 'Check Mac availability, view requests, cancel or retry.'), action('Mac analysis requests', macDialog));
    items.append(mac);
    const profiles = el('article');
    profiles.append(el('h2', 'Profiles'), el('p', 'Filters affect this browser only. Unassigned records stay visible.'));
    const preference = profilePreferences();
    for (const [key, label] of [['all', 'Show all profiles'], ['School', 'Show School'], ['Work', 'Show Work'], ['Personal', 'Show Personal']]) {
        const row = el('label', label), input = el('input');
        input.type = 'checkbox'; input.checked = preference[key];
        input.disabled = key !== 'all' && preference.all;
        input.onchange = () => {
            const next = profilePreferences(); next[key] = input.checked;
            if (key === 'all') {
                for (const control of profiles.querySelectorAll('input')) {
                    if (control !== input) control.disabled = next.all;
                }
            }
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
    const themePage = el('details'); themePage.className='settings-detail'; themePage.append(el('summary','Theme color'),panel); items.append(themePage);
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
        section.append(linkedRecordsDisclosure(subject));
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
    return true; const range=scheduledRange(r), day = new Date(d.getFullYear(), d.getMonth(), d.getDate()), next = addDays(day, 1); return !!(range&&range[0]<+next&&range[1]>+day); }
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
            b.append(action(r.done ? 'Reopen' : 'Complete', () => completeReminder(r)), action('Edit', () => taskDialog(r)));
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
    const entries = all.filter(r => ['task', 'event'].includes(r.kind) && !r.deleted && !isAllDay(r)).map(r => { const range=scheduledRange(r);return {r,a:range?new Date(range[0]):null,b:range?new Date(range[1]):null}; }).filter(x => x.a && x.b >= x.a && x.a < next && (x.b > day || +x.a === +day)).map(x => ({ r: x.r, a: minute(x.a), b: Math.min(1440, Math.max(minute(x.a) + 5, minute(x.b))) })).sort((a, b) => a.a - b.a || a.b - b.b || a.r.id.localeCompare(b.r.id));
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
    const instructions = el('p', 'Drag event or scheduled task blocks to propose a move, then review the dates before saving. Task deadlines stay unchanged. Month and List views do not support dragging; use Edit and the date fields with a keyboard or assistive technology.');
    instructions.className = 'calendar-drag-help';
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
        allDay.addEventListener('dragover', e => allowEventDrop(e, allDay));
        allDay.addEventListener('dragleave', e => { if (!allDay.contains(e.relatedTarget)) allDay.classList.remove('calendar-drop-target'); });
        allDay.addEventListener('drop', e => dropCalendarEvent(e, date, allDay));
        for (const r of all.filter(r => isAllDay(r) && onDay(r, date))) {
            const chip = action(r.title, () => eventDialog(r));
            chip.className = 'all-day-chip';
            chip.title = r.title;
            chip.setAttribute('aria-label', `${r.title}, all day. Open the editor to change dates, or drag to propose a move.`);
            makeEventDraggable(chip, r, date);
            allDay.append(chip);
        }
        day.append(allDay);
        const lane = el('div');
        lane.className = 'timeline-lane';
        lane.addEventListener('dragover', e => allowEventDrop(e, lane));
        lane.addEventListener('dragleave', e => { if (!lane.contains(e.relatedTarget)) lane.classList.remove('calendar-drop-target'); });
        lane.addEventListener('drop', e => dropCalendarEvent(e, date, lane));
        for (const b of timelineBlocks(all, date)) {
            const label = b.r.title + ' · ' + timeLabel(b.r);
            const box = action(b.r.title, () => b.r.kind === 'task' ? taskDialog(b.r) : eventDialog(b.r));
            box.className = 'timeline-block ' + (b.r.kind === 'task' ? 'timeline-task' : 'timeline-event') + (b.r.done ? ' done' : '');
            box.title = label;
            box.setAttribute('aria-label', `${label}. Open the editor to change date or time, or drag to propose a move.`);
            makeEventDraggable(box, b.r, date);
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
    scroll.append(instructions, grid);
    return scroll;
}
function makeEventDraggable(button, record, sourceDay) {
    if (record.deleted || record.purged || record.done || !['event', 'task'].includes(record.kind) || (record.kind === 'task' && isAllDay(record)) || !validDate(record.start) || !validDate(record.end) || validDate(record.end) <= validDate(record.start)) return;
    button.draggable = true;
    button.addEventListener('dragstart', e => {
        e.dataTransfer.setData('application/x-dayos-event', JSON.stringify({id: record.id, revision: record.revision, start: record.start, end: record.end, allDay: isAllDay(record), sourceDay: dayKey(sourceDay)}));
        e.dataTransfer.effectAllowed = 'move';
        button.classList.add('calendar-dragging');
    });
    button.addEventListener('dragend', () => button.classList.remove('calendar-dragging'));
}
function allowEventDrop(e, target) {
    if ([...(e.dataTransfer?.types || [])].includes('application/x-dayos-event')) {
        e.preventDefault();
        e.dataTransfer.dropEffect = 'move';
        target.classList.add('calendar-drop-target');
    }
}
function dropCalendarEvent(e, targetDay, target) {
    target.classList.remove('calendar-drop-target');
    const raw = e.dataTransfer?.getData('application/x-dayos-event');
    if (!raw) return;
    e.preventDefault();
    let drag;
    try { drag = JSON.parse(raw); } catch { return; }
    const record = records.get(drag.id), start = validDate(record?.start), end = validDate(record?.end);
    if (!record || record.deleted || record.purged || record.done || queued(record.id) || record.revision !== drag.revision || record.start !== drag.start || record.end !== drag.end || !['event', 'task'].includes(record.kind) || (record.kind === 'task' && drag.allDay) || !start || !end || end <= start || drag.allDay !== isAllDay(record) || drag.allDay !== (target.classList.contains('all-day-row'))) {
        if (record && (record.revision !== drag.revision || record.start !== drag.start || record.end !== drag.end || queued(record.id))) syncStatus('Item changed during the drag. Sync and review it before moving.');
        return;
    }
    let movedStart, movedEnd;
    if (drag.allDay) {
        const sourceDay = validDate(drag.sourceDay);
        if (!sourceDay) return;
        const delta = Math.round((Date.UTC(targetDay.getFullYear(), targetDay.getMonth(), targetDay.getDate()) - Date.UTC(sourceDay.getFullYear(), sourceDay.getMonth(), sourceDay.getDate())) / 86400000);
        movedStart = dayKey(addDays(start, delta));
        movedEnd = dayKey(addDays(end, delta));
    } else {
        const bounds = target.getBoundingClientRect(), fraction = Math.min(1, Math.max(0, (e.clientY - bounds.top) / bounds.height));
        const minutes = Math.min(1425, Math.round(fraction * 1440 / 15) * 15);
        movedStart = new Date(targetDay.getFullYear(), targetDay.getMonth(), targetDay.getDate());
        movedStart.setMinutes(minutes);
        movedEnd = new Date(+movedStart + (+end - +start));
        movedStart = movedStart.toISOString();
        movedEnd = movedEnd.toISOString();
    }
    const proposed = {...record, start: movedStart, end: movedEnd};
    if (record.kind === 'task') taskDialog(proposed, false, true);
    else eventDialog(proposed, true);
}
function newEvent(d) { const a = new Date(d); a.setHours(9, 0, 0, 0); return { ...newRecord('event', '', '', ''), start: a.toISOString(), end: new Date(+a + 3600000).toISOString(), allDay: false }; }
// Imported events can be overridden in DayOS without writing back to external calendars.
function appleCopyFields(form,r) {
    if(r.appleBaseline&&!r.appleLink)return ()=>({});
    const label=el('label','Publish via Apple device'), approved=el('input'); approved.type='checkbox';approved.checked=r.appleApproved===true;label.prepend(approved);form.append(label);
    const destinationLabel=el('label','Apple destination'),target=el('select');for(const [value,text] of [['calendar','Apple Calendar'],['reminders','Apple Reminders']]){const option=el('option',text);option.value=value;target.append(option);}target.value=r.appleTarget || (r.kind==='event'?'calendar':'reminders');target.disabled=!!r.appleLink;target.onchange=()=>{approved.checked=false;};destinationLabel.append(target);form.append(destinationLabel,el('small','Requires the corresponding integration on a paired Apple device. Existing linked copies keep their destination.'));
    return ()=>({appleApproved:approved.checked,appleTarget:target.value});
}
function eventDialog(r, proposedMove = false) {
    const base=visibleRecords().find(x=>x.id===r.id), workspace=history;
    const dialog = $('task-dialog');
    dialog.replaceChildren();
    const form = el('form');
    form.append(el('h2', r.revision ? 'Edit event' : 'New event'));
    if (proposedMove) form.append(el('p', 'Proposed move. Review the dates and times, then Save to apply through the usual sync and conflict checks. Cancel leaves the event unchanged.'));
    const field = (label, type, value) => { const l = el('label', label), input = el('input'); input.type = type; input.value = value ?? ''; l.append(input); form.append(l); return input; };
    const title = field('Title', 'text', r.title);
    title.required = true;
    const details = el('textarea');
    details.value = r.body;
    const dl = el('label', 'Details');
    dl.append(details);
    if(proposedMove)form.append(dl);else{const more=el('details');more.append(el('summary','More'),dl);form.append(more);}
    const categoryLabel = el('label', 'Category'), category = el('select');
    category.id = 'event-category';
    categoryLabel.htmlFor = category.id;
    for (const [value, label] of [['', 'Unassigned'], ['Personal', 'Personal'], ['Work', 'Work'], ['School', 'School']]) {
        const option = el('option', label);
        option.value = value;
        category.append(option);
    }
    category.value = r.profile || '';
    categoryLabel.append(category);
    form.append(categoryLabel);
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
    const initial = {start: start.value, end: end.value, allDay: toggle.checked};
    const savedDate = (input, key, fallback) => {
        const exact = r[key];
        if (toggle.checked === initial.allDay && input.value === initial[key] && exact &&
            (!toggle.checked || /^\d{4}-\d{2}-\d{2}$/.test(exact))) return exact;
        return toggle.checked ? input.value : fallback?.toISOString() || '';
    };
    toggle.onchange = () => { const x = validDate(start.value) || a, y = validDate(end.value) || b; start.type = end.type = toggle.checked ? 'date' : 'datetime-local'; start.value = toggle.checked ? dayKey(x) : local(x); end.value = toggle.checked ? dayKey(y > x && dayKey(y) !== dayKey(x) ? y : addDays(x, 1)) : local(y > x ? y : new Date(+x + 3600000)); };
    if (r.appleBaseline) form.append(el('p', 'An authorized Apple device reconciles edits with the original item.'));
    else if (isImportedEvent(r))
        form.append(el('p', 'Edits apply to DayOS only. The original external calendar is unchanged. Future imports will preserve your local override.'));
    let appleFutureEvents;
    if (r.appleRecurringEvent === true) {
        const scope = el('label', 'This and future Apple occurrences'), includeFuture = el('input');
        includeFuture.type = 'checkbox';
        includeFuture.checked = false;
        scope.prepend(includeFuture);
        form.append(scope, el('small', 'Apple Calendar applies the edit from this occurrence forward, including dates beyond the two-year import window.'));
        appleFutureEvents = () => includeFuture.checked;
    }
    const appleFields = appleCopyFields(form,r);
    const error = el('p');
    error.setAttribute('role', 'status');
    form.append(error);
    const save = el('button', 'Save');
    save.type = 'submit';
    form.append(save, action('Cancel', () => dialog.close()));
    if (r.revision && r.kind === 'event') form.append(action('Convert to reminder…',()=>{if(confirm('Convert the saved event? Unsaved editor changes will not be included.'))conversionDialog(base||r);}),deleteControl(r, () => dialog.close()));
    form.onsubmit = async (e) => {
        e.preventDefault();
        if(recoveryRequired||workspace!==history||(base&&(JSON.stringify(visibleRecords().find(x=>x.id===base.id))!==JSON.stringify(base)||queued(base.id)||[...conflicts.values()].some(c=>!c.resolved&&(c.local.id===base.id||c.server.id===base.id))||base.revision!==r.revision))||(!base&&r.revision)){error.textContent='Event or workspace changed. Review the current version.';return;}
        const startValue = savedDate(start, 'start', validDate(start.value));
        const endValue = savedDate(end, 'end', validDate(end.value));
        const x = validDate(startValue), y = validDate(endValue);
        if (!title.value.trim() || !x || !y || y <= x) {
        error.textContent = 'Enter a title and an end after the start.';
        return;
    } const overlaps=proposedOverlaps(visibleRecords(),r.id,+x,+y);
    if(overlaps.length&&!confirm('Overlapping commitments:\n'+overlaps.map(c=>overlapLine(c,+y)).join('\n')+'\nSave anyway?'))return;
    save.disabled = true; try {
        if (await mutate({ ...r, ...appleFields(), ...(appleFutureEvents ? { appleFutureEvents: appleFutureEvents() } : {}), title: title.value.trim(), body: details.value, start: startValue, end: endValue, allDay: toggle.checked, profile: category.value, ...(isImportedEvent(r) ? { calendarOverride: true } : {}) }))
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
function taskDialog(r, postpone = false, proposedMove = false) {
    if(postpone&&!proposedMove){reminderSnoozeDialog(r,'move');return;}
    const base=visibleRecords().find(x=>x.id===r.id), workspace=history;let extending=false, extensionMinutes=0;
    const originalStart=validDate(r.start), originalEnd=validDate(r.end);
    const workDuration=originalStart&&originalEnd&&originalEnd>originalStart?+originalEnd-+originalStart:Math.max(1,r.estimatedMinutes||60)*60000;
    const dialog = $('task-dialog');
    dialog.replaceChildren();
    const form = el('form');
    form.append(el('h2', postpone ? 'Reschedule work · ' + r.title : (r.revision ? 'Edit task' : 'New task')));
    const field = (label, type, value) => { const l = el('label', label), input = el('input'); input.type = type; input.value = value ?? ''; l.append(input); form.append(l); return input; };
    const title = field('Title', 'text', r.title);
    title.required = true;
    if (proposedMove) form.append(el('p', 'Proposed move. Review the scheduled times and Save. Your deadline will stay unchanged.'));
    const body = field('Details', 'text', r.body);
    const due = field('Deadline', 'date', r.due);
    const estimate = field('Estimated minutes', 'number', r.estimatedMinutes || 60);
    estimate.min = 5;
    estimate.max = 10080;
    const priority = el('select'), priorityLabel = el('label', 'Priority');
    for (const [value, label] of [['none', 'None'], ['low', 'Low'], ['medium', 'Medium'], ['high', 'High']]) {
        const option = el('option', label);
        option.value = value;
        priority.append(option);
    }
    priority.id = 'task-priority';
    priorityLabel.htmlFor = priority.id;
    priority.value = r.priority || 'none';
    priorityLabel.append(priority);
    form.append(priorityLabel);
    const project = el('select'), pl = el('label', 'Subject / project');
    project.id = 'task-project-select'; pl.htmlFor = project.id;
    populateProjectPicker(project, r.project);
    pl.append(project);
    form.append(pl);
    const local = d => d ? dayKey(d) + 'T' + String(d.getHours()).padStart(2, '0') + ':' + String(d.getMinutes()).padStart(2, '0') : '';
    const start = field('Start', 'datetime-local', local(validDate(r.start))), end = field('End', 'datetime-local', local(validDate(r.end)));
    // A newly picked start keeps the current duration, else 30 min. Postpone mode replaces this handler below.
    let lastStart = validDate(start.value);
    start.onchange = () => { const a = validDate(start.value); if (a) { end.value = local(movedEnd(lastStart, validDate(end.value), a)); lastStart = a; } };
    const profile=el('select'),profileLabel=el('label','Profile');for(const v of ['','School','Work','Personal']){const o=el('option',v||'Unassigned');o.value=v;profile.append(o);}profile.value=r.profile||'';profileLabel.append(profile);form.append(profileLabel);profile.disabled=postpone||proposedMove;
    let remind=null,remindInitial='';
    if(!postpone&&!proposedMove){const saved=validDate(r.reminderSnoozedUntil);remindInitial=r.kind==='task'&&saved&&+saved>Date.now()?local(saved):'';const more=el('details');more.append(el('summary','More'),body.parentElement,estimate.parentElement,priorityLabel,start.parentElement,end.parentElement);if(r.kind==='task'){remind=field('Remind me at','datetime-local',remindInitial);more.append(remind.parentElement,el('small','DayOS asks at this time. Deadline and scheduled work stay unchanged.'));}form.append(more);}
    const appleFields = (postpone || proposedMove) ? ()=>({}) : appleCopyFields(form,r);
    if (proposedMove) { title.readOnly = body.readOnly = due.readOnly = estimate.readOnly = true; priority.disabled = project.disabled = true; }
    if (postpone) {
        title.readOnly = true;
        body.readOnly = true;
        due.readOnly = true;
        estimate.readOnly = true;
        priority.disabled = true;
        project.disabled = true;
        if (validDate(r.start)&&validDate(r.end)&&+validDate(r.start)<=Date.now()&&+validDate(r.end)>Date.now()) form.append(action('Extend +15 min', () => extend(15)), action('Extend +30 min', () => extend(30)), action('Extend +1 hour', () => extend(60)));
        end.readOnly=true;
        const move = next => { extending=false;start.value=local(next);end.value=local(new Date(+next+workDuration)); };
        start.onchange=()=>{const next=validDate(start.value);if(next)move(next);};
        const later = delay => move(new Date(Date.now()+delay));
        // Unscheduled work gets a proposed move, never an empty interval.
        if(!originalStart||!originalEnd||originalEnd<=originalStart)later(0);
        form.append(action('In one hour', () => later(3600000)), action('Tomorrow', () => {
            const next = addDays(new Date(), 1);
            later(+next - Date.now());
        }));
        form.append(action('Reschedule', () => { later(0); }));
    }
    function extend(n) { const a=validDate(r.start),b=validDate(r.end);if(!a||!b||+a>Date.now()||+b<=Date.now())return;extending=true;extensionMinutes=n;start.value=local(a);end.value=local(new Date(+b+n*60000)); }
    const error = el('p');
    error.setAttribute('role', 'status');
    form.append(error);
    const save = el('button', 'Save');
    save.type = 'submit';
    form.append(save, action('Cancel', () => dialog.close()));
    if(base&&!proposedMove)form.append(action('Convert to Calendar event…',()=>{if(confirm('Convert the saved task? Unsaved editor changes will not be included.'))conversionDialog(base);}));
    form.onsubmit = async (e) => {
        e.preventDefault();
        if(recoveryRequired||workspace!==history||(base&&(postpone?!currentReminder(base):JSON.stringify(visibleRecords().find(x=>x.id===base.id))!==JSON.stringify(base)||queued(base.id)||[...conflicts.values()].some(c=>!c.resolved&&(c.local.id===base.id||c.server.id===base.id)))||(!base&&r.revision)){error.textContent='Task or workspace changed. Review the current version.';return;}
        if(extending&&(!originalStart||!originalEnd||+originalStart>Date.now()||+originalEnd<=Date.now())){error.textContent='The active session has ended. Choose Reschedule.';return;}
        const linkError = projectLinkError(visibleRecords(), r.project, project.value);
        if (linkError) { error.textContent = linkError; return; }
        const a = extending ? originalStart : validDate(start.value);
        const b = extending ? new Date(+originalEnd+extensionMinutes*60000) : postpone&&a ? new Date(+a+workDuration) : validDate(end.value);
        if ((postpone && !a) || (!!a !== !!b) || (a && b <= a)) {
            error.textContent = 'Choose a valid start and end.';
            return;
        }
        let reminder;
        try { reminder = remind ? reminderField(remindInitial, remind.value, Date.now()) : undefined; } catch (problem) { error.textContent = problem.message; return; }
        const overlaps = a ? proposedOverlaps(visibleRecords(),r.id,+a,+b) : [];
        if (overlaps.length && !confirm('Overlaps: ' + overlaps.map(x => overlapLine(x,+b)).join('\n') + '\nSave anyway?'))
            return;
        save.disabled = true;
        try {
            if (await mutate({ ...r, ...appleFields(), ...((postpone||proposedMove) ? {} : {title: title.value.trim(), body: body.value, due: due.value, project: project.value, estimatedMinutes: Number(estimate.value), priority: priority.value, profile: profile.value}), ...(reminder === undefined ? {} : {reminderSnoozedUntil: reminder}), start: a ? a.toISOString() : '', end: b ? b.toISOString() : '' }))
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
        tickPublishEnabled = data.publishEnabled === true;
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

async function refreshTickPublishAvailability() {
    tickPublishEnabled = false;
    if (!token) return;
    const sessionToken = token;
    try {
        const response = await fetch('/api/ticktick/status', { headers: { Authorization: 'Bearer ' + token }, cache: 'no-store', redirect: 'error', signal: AbortSignal.timeout(10000) });
        if (!response.ok) return;
        const data = await response.json();
        if (token !== sessionToken) return;
        tickPublishEnabled = data.publishEnabled === true;
        if (kind === 'task') render();
    } catch {}
}

// Explicit publish must refer to the same acknowledged revision and workspace shown in the preview.
function tickPublishEligible(record) {
    const current = records.get(record.id);
    return !!(token && history && tickPublishEnabled && !recoveryRequired && current && current.kind === 'task' && !current.deleted && !current.purged && !current.done && current.source !== 'TickTick' && !current.appleIssue && current.title.trim() && current.revision > 0 && current.revision === record.revision && current.title === record.title && current.body === record.body && !queued(record.id) && ![...conflicts.values()].some(c => !c.resolved && (c.local.id === record.id || c.server.id === record.id)));
}
async function tickPublishDialog(record) {
    if (!tickPublishEligible(record)) { syncStatus('Sync the task and review any conflicts before opening a TickTick preview.'); return; }
    const approvedHistory = history, approvedToken = token;
    const dialog = $('task-dialog');
    dialog.replaceChildren();
    const status = el('p', 'Loading eligible TickTick lists…');
    status.setAttribute('role', 'status');
    const select = el('select'); select.id = 'tick-publish-project';
    const label = el('label', 'TickTick list'); label.htmlFor = select.id;
    select.append(el('option', 'Choose a list'));
    select.options[0].value = '';
    select.disabled = true;
    let sending = false, finished = false;
    const publish = action('Publish new copy', async () => {
        if (!select.value || publish.disabled || sending || finished) return;
        if (approvedHistory !== history || approvedToken !== token || !tickPublishEligible(record)) {
            status.textContent = 'The task or workspace changed. Close this preview and review the current version.';
            finished = true; publish.disabled = true; select.disabled = true;
            return;
        }
        if (busy || writing) { status.textContent = 'Sync is in progress. Try again shortly.'; return; }
        sending = true;
        publish.disabled = true; select.disabled = true;
        status.textContent = 'Publishing…';
        try {
            const response = await fetch('/api/ticktick/publish', { method: 'POST', headers: { Authorization: 'Bearer ' + approvedToken, 'Content-Type': 'application/json', 'DayOS-History': history }, body: JSON.stringify({ id: record.id, revision: record.revision, project: select.value }), cache: 'no-store', redirect: 'error', signal: AbortSignal.timeout(20000) });
            if (response.status === 412) {
                pauseForRecovery(); finished = true;
                status.textContent = 'The workspace changed. Review Recovery before publishing.';
                return;
            }
            const data = await response.json().catch(() => ({}));
            if (!response.ok || !['published', 'denied', 'uncertain'].includes(data.status)) throw Error('TickTick publish was not confirmed');
            status.textContent = data.status === 'published' ? 'This copy was published to TickTick.' : data.status === 'uncertain' ? 'TickTick did not confirm the result. Check the destination list; DayOS will not send this copy again.' : 'TickTick denied the copy. Check token permissions and the destination list.';
            finished = data.status !== 'denied';
        } catch (e) {
            // Any failed request may follow a provider-side create; never retry it automatically.
            finished = true;
            publish.disabled = true;
            status.textContent = 'TickTick did not confirm the result. Check the destination list before trying again; DayOS will not retry automatically.';
        } finally {
            sending = false;
            select.disabled = finished;
            publish.disabled = finished || !select.value;
        }
    });
    publish.disabled = true;
    select.onchange = () => { publish.disabled = sending || finished || !select.value; };
    dialog.append(el('h2', 'Copy to TickTick'), el('p', record.title));
    if (record.body) { const preview = el('p', record.body); preview.className = 'publish-preview'; dialog.append(preview); }
    dialog.append(el('small', 'Your title and details are sent as a new task. Dates and other fields stay in DayOS.'), label, select, publish, action('Close', () => dialog.close()), status);
    dialog.showModal();
    try {
        const response = await fetch('/api/ticktick/publish/projects', { headers: { Authorization: 'Bearer ' + approvedToken }, cache: 'no-store', redirect: 'error', signal: AbortSignal.timeout(10000) });
        const projects = await response.json().catch(() => []);
        if (!response.ok || !Array.isArray(projects)) throw Error('Could not load TickTick lists (HTTP ' + response.status + ')');
        for (const project of projects) {
            if (typeof project?.id !== 'string' || !project.id || typeof project?.name !== 'string') continue;
            const option = el('option', project.name); option.value = project.id; select.append(option);
        }
        select.disabled = select.options.length <= 1;
        status.textContent = select.disabled ? 'No eligible TickTick lists are available.' : 'Choose a destination list.';
    } catch (e) {
        status.textContent = e.message;
    }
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
function isOfflineTransportError(error) {
    return error?.name === 'TimeoutError' || error?.name === 'AbortError' || error instanceof TypeError || [408, 429, 500, 502, 503, 504].includes(error?.status);
}
async function connect(value, restoring = false) {
    if (!value || token || $('connect').disabled)
        return;
    $('connect').disabled = true;
    token = value;
    try {
        const remembered = restoring || $('remember-token').checked;
        if (remembered && location.protocol === 'https:') {
            if (!await openJournal(value))
                $('remember-note').textContent = 'Durable edit storage is not available in this browser; edits stay in this tab.';
        }
        // Authenticate before trusting saved state when online. A remembered snapshot may open offline,
        // but writes still require the saved checkpoint and a successful server response.
        try {
            await api('changes?after=0', undefined, null);
        } catch (e) {
            if (!(restoring && isOfflineTransportError(e) && journalKey && history))
                throw e;
            offlineStartup = true;
            $('status').textContent = 'Offline · showing the last saved workspace; edits wait for reconnection';
        }
        if (!restoring)
            rememberToken(remembered ? value : null);
        $('token').value = '';
        $('login').hidden = true;
        $('workspace').hidden = false;
        $('logout').hidden = false;
        if (recoveryRequired)
            pauseForRecovery();
        else if (!offlineStartup)
            await sync();
        else
            render();
        if (!offlineStartup)
            await refreshTickPublishAvailability();
        startPolling();
    }
    catch (e) {
        if (restoring && e.status === 401 && savedToken() === value)
            rememberToken(null);
        releaseJournal?.();
        releaseJournal = null;
        journalKey = null;
        offlineStartup = false;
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
$('create-event').onclick=()=>eventDialog(newEvent(new Date()));
$('create-reminder').onclick=()=>taskDialog(newRecord('task','','',''));
$('create-project').onclick=()=>openProjectPlan(newRecord('project','','',''));
$('create-context').onclick=()=>kind==='event'?eventDialog(newEvent(new Date())):kind==='task'?taskDialog(newRecord('task','','','')):openProjectPlan(newRecord('project','','',''));
$('new').onsubmit = async (e) => { e.preventDefault(); if (await mutate(newRecord(kind, $('title').value.trim(), $('body').value, $('due').value)))
    $('new').reset(); };
window.addEventListener('online', () => token ? sync() : connect(savedToken(), true));
document.addEventListener('visibilitychange', () => { if (!document.hidden)
    void sync(); });
window.addEventListener('focus', () => { if (token)
    void sync(); });
