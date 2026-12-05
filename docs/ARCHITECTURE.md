# Architecture and behavior

## Scope

DayOS is a personal planning workspace, not a multi-tenant SaaS. The reference deployment is an unprivileged Debian 13 LXC on Proxmox. Use trusted LAN or private overlay access and keep host resource and backup settings under operator control. Clients include supported Macs, iPads and iPhones.

```text
 Apple Mail + EventKit + OCR + ChatGPT export
                 | (Apple clients)
      SwiftUI / SwiftData / DayCore
          | local Foundation Models or Mac MLX
          | durable pending writes, HTTPS sync
          v
      the DayOS container: Go / SQLite / embedded web UI
          ^                     ^
          | read-only TickTick  | browser (online only)
```

## Layers and functions

| Component | Responsibility / code entry point |
|---|---|
| `frontend/Sources/DayOSApp.swift` | Application launch, shared AppStore |
| `Features/RootView.swift` | NavigationSplitView, foreground roughly one-second sync and 300-second source refresh, online/offline indicator |
| `Features/RecurrenceReview.swift` | Editable recurring series, category, recurrence rule, profile, and Apple-copy approval; model category suggestion prefills a draft that requires review and Save |
| `Features/TodayView.swift` | Active overview, generation, suggestions, daily tasks/events |
| `Features/RecordList.swift`, `RecordEditor.swift` | Searchable records, editing, project links, completion and soft deletion |
| `Features/ConflictView.swift` | Compare local and server versions; choose one |
| `Features/SettingsView.swift` | Pairing, imports, source toggles, status |
| `Data/AppStore.swift` | `edit`, `importRecords`, `sync`, `pull`, `resolve`, `selectOverview`, `configure`, `refreshSources` |
| `Data/LocalCache.swift` | SwiftData rows and metadata; explicit atomic `save` and `load` |
| `Data/APIClient.swift` | HTTPS URL validation, no redirects, authenticated API |
| `Data/Keychain.swift` | Device token storage |
| `Core/Sources/DayCore/Record.swift` | Wire record, field difference display |
| `Core/Sources/DayCore/SyncState.swift` | Outbox, cursors, `edit`, `markAttempted`, `accept`, `apply`, `applyResolution` |
| `Intelligence/PlanningEngine.swift` | Bounded context and fingerprint, Apple model, Mac MLX loopback |
| `Intelligence/AppStore+Planning.swift` | `generate` creates overview/suggestions, `acceptSuggestion` creates a task after approval |
| `Integrations/` | `CalendarImport.read`, `MailImport.read`, `Capture.recognize`, `Capture.chatGPT` |
| `backend/main.go` | HTTP routes, TLS and process lifecycle |
| `backend/sync.go` | Wire types, validation, revisions, mutation receipts, conflict resolution and paging |
| `backend/db.go` | `openDB`, `query`, schema and SQLite boundary |
| `backend/ticktick.go` | Official API `pull`, `importTick`, shadow comparisons, status and periodic refresh |
| `backend/web/` | Responsive vanilla HTML/CSS/JS; in-memory workspace, plus a durable edit journal for remembered HTTPS sessions |

## Synchronization invariants

Recurring activity review decisions and categories remain in the review setting record. A separately synced series record stores its task/event kind, recurrence rule, profile, and per-item Apple approval; detected occurrences link to it through `parent`. Profile filters affect views only. Creating Apple copies requires global opt-in and per-record approval. An authorized Apple device reconciles linked originals against their saved content digests. Both the browser and native app use ordinary record mutations to request edits and confirmed deletions. Conflicts preserve the Apple item and DayOS record until the writer verifies the selected version. EventKit lookups with missing items require explicit review.

The server is authoritative; the client remains useful offline. Before a send, persist the operation and attempted ID. A mutation has a stable operation UUID and the original server revision; once attempted, its payload must never change. The server records the mutation receipt and data change in one transaction. Retried identical operations receive the same response; reused IDs with different content are rejected. Pull before and after sends, retain unsent local changes and apply only monotonic record revisions. Use the server cursor, never device time, for conflict detection. Distinct record IDs coexist. A stale write with unchanged user content is acknowledged at the current revision; Apple bridge metadata and revisions do not alone create conflicts. Distinct user-content changes remain conflicts, including non-overlapping fields. No field-level automatic merge. Duplicate and semantically empty stored conflicts are marked resolved during sync while retaining their submitted/server snapshots. Native drafts based on different server revisions retain separate pending mutations. An old mutation receipt cannot reopen a conflict the client already knows was resolved. Deletes are tombstones. Conflict choices are revalidated against the server revision. Preserve both versions in history.

Overview generations are immutable-by-convention distinct records, linked to generated suggestions by source ID. The record with ID `active-overview` and kind `setting` points to the chosen overview. Two devices generating offline create separate versions; a disagreement over the selection can be resolved through the same conflict mechanism. Suggestions do not become real tasks until accepted. New generations include a synced companion record with the source IDs, observed revisions and content fingerprints, capture time, device type, and fingerprint of the prompt. Native Generation Details identifies sources whose content changed, including edits still pending with an unchanged server revision. Existing overviews keep their original metadata. Failed generations preserve the previous overview.

The native and web Today plans prioritize overdue and due-today tasks before scheduled work. A task appears in at most one plan group, and an all-day event stops appearing on its exclusive end date. The browser uses the same plan calculation for the dashboard and polling checks.

## Reliability and performance

SQLite WAL + FULL synchronous, indexed sequence lookups, one serialized transaction boundary, paged sync, per-row local saves, no external services to run. Browser and native foreground poll rather than maintain WebSockets. iPhone and iPad can also opt in to opportunistic background sync; one second is a target foreground polling delay, not guaranteed update latency. No server AI is necessary. Initial sync currently copies all imported text; no selective retention, FTS index, vector search or server-side AI yet. Benchmark before optimizing; avoid adding services for speculative scale. Restores can reuse numeric revisions, so the server also checks the client’s opaque history checkpoint on reads and writes. On a mismatch, the native app retains the old cache and outbox and loads a separate comparison snapshot on request. Recovered versions and review choices remain on that device. See [operations](OPERATIONS.md).

### Permanent removal

`backend/purge.go` handles revision-checked redaction after soft deletion. The `purged_ids` ledger prevents offline resurrection; resolved conflict payloads and receipts are scrubbed. Swift and web replicas keep purged tombstones authoritative even if stale payloads arrive. Linux now has a revisioned mutation outbox and hides purged records. Unacknowledged Apple operations and linked recurring completion history block purge.


## Retention and Linux editing revision

- Recurrence removal preserves completed occurrences and elapsed calendar events by default. Only the series and unfinished/upcoming records are selected for removal.
- Recently Deleted offers five-second Undo before a purge request. Closing the client before the delay expires cancels the local intent. Bulk cleanup has the same delay; stale revisions, unsynced edits and linked-item restrictions can block removal. The server retains minimal tombstones and history checkpoints. Backups and unsynchronized devices may still contain copies.
- Settings → Storage cleanup: choose a cutoff (creation date for deleted records). Completed-task history is optional and off by default; it uses completion date, skips active repeating templates and linked Apple items. Explicit server compaction runs SQLite VACUUM/checkpoint, potentially requiring extra free space and temporarily blocking sync. Synced phone caches replace content with tombstones; physical SwiftData file shrinkage is not guaranteed.
- Linux adds native GTK record editing, task completion, scheduling, project/priority controls, Apple destination fields, soft deletion/restoration, delayed purge, conflict choices, private durable journal, recovery archive and storage settings. Existing Luna appearance is retained. Full Linux feature parity and Cargo/GTK runtime verification remain outstanding. Apple actions still require an authorized Apple device.

### Bounded synchronization and Calendar matching

The native client freezes up to 24 distinct-record FIFO mutations in one durable transaction, sends them in order and persists the received acknowledgments together. A repeated record ends the batch, so unsent successor revisions are rebased only after the predecessor receipt. Unanswered attempted payloads remain immutable. A generation-checked worker prepares cache diffs, JSON and workspace projections; SwiftData commits stay on the owning actor. A cached projection supplies the pending overlay and conflict attention counts. Calendar matching runs on immutable snapshots away from the UI actor, with bounded import commits and a server-first preflight. EventKit enumeration and SwiftData transactions still require platform profiling.

## Project workload planning

An optional project plan lives inside the existing record JSON and uses the durable revision/outbox protocol. Swift, JavaScript and Rust clients calculate workload and daily targets locally; the server validates the wire structure. See [release contract](../PROJECT_PLANNING_RELEASE.md). Course rows are not tasks and are not pruned by completed-task retention.

### Full-stack source follow-up

The Swift `PlannerDates.scheduledInterval` and browser `scheduledRange` normalize busy time for overlap checks, timeline rendering and study planning. Date-only all-day events are local civil spans with exclusive end; timed tasks without an explicit end use a positive estimate or 60 minutes. Reversed or unparseable explicit intervals are excluded. Completed tasks are not busy; historical timeline rendering may still show them. Half-open intersections are sorted by intersection start then ID. Identity is not inferred from a title. No provider deduplication rewrite was made. Conversion uses the existing outbox and a one-shot revision pin; study timezone is optional record metadata, not a new storage engine.

### Claude source session — 2026-12-04 (not executed)

Source edits only; not compiled or run.

- Drag-to-move: `CalendarTimeline` reports (original, moved) to `RootView` `editingBase`, which opens `RecordEditor.init(store:draft:original:onSave:)` so the stale check compares against the saved record. Overlap confirmation goes through `RecordEditor.save(approved:)`. Previously a dragged move could never save.
- Event Move button (PlannerCalendar day list and Today calendar rows) sets `store.postponeID`. `RootView.drainNotificationRequest` then opens `PostponeView` titled "Move": timed events keep their duration, all-day events keep their civil span, and no snooze is set.
- Task editor start change: choosing a new start keeps the current positive duration (for example 1.5 h), otherwise uses 30 minutes. Elapsed time is used, so midnight and DST carry the date. Helpers are `PlannerDates.endAfterMovingStart` (Swift) and `movedEnd` (`app.js`). Turning on Schedule work for an unscheduled task starts with a 30-minute range.
- Per-block booking results (`bookingResults` in `ProjectDetailView`, `renderBooking` in `project-planning.js`) read the outbox, Recovery and records, and report Pending, Booked, Rejected (with reason) or Not found/not confirmed.
- `RecoveryItem.serverReason` is optional, so old caches decode it as nil. Quarantine stores it on the rejected head item only.
- Conflict resolve: a 400 or 409 shows the server reason, then refreshes (`AppStore.resolve`, web conflicts action). The web says when the server version moved.
