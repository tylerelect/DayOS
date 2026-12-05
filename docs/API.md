# DayOS API and storage contract (restore-safe sync)

Canonical implementation: `backend/main.go`, `backend/sync.go`, `backend/db.go`, `frontend/Core/Sources/DayCore/Record.swift`, `SyncState.swift`, `frontend/Sources/Data/APIClient.swift`, and `backend/web/app.js`. All clients share the same JSON contract. There is no public MCP server or API version prefix yet.

## Transport

Use HTTPS, validate the server certificate, reject redirects and send `Authorization: Bearer <device-token>` for every `/api/` route. `/health` and web static assets are unauthenticated and contain no workspace records. `Content-Type: application/json` for JSON requests. Tokens are full-access within this single-user workspace, not distinct accounts or granular scopes. No CORS expansion or public port forwarding.

| Method and path | Body / query | Result |
|---|---|---|
| GET `/health` | none | `{"status":"ok"}` |
| GET `/api/sync/changes?after=0` | nonnegative cursor | Page: `history`, `cursor`, `changes`, `more`, optional `reset` |
| POST `/api/sync/mutations` | `id`, `base`, `record` | `history` and either `record` or `conflict` (HTTP 200 also for domain conflict) |
| POST `/api/sync/purge` | `id`, `expected` (deleted record revision), history header | Redacted tombstone and current `history`; repeated matching requests are idempotent |
| POST `/api/sync/conflicts/resolve` | `id`, `choice`, `expected` | `history` and optional `record` and `conflict` |
| POST `/api/ticktick/refresh` | none | Current status; queues a bounded, rate-limited refresh if configured |
| GET `/api/ticktick/status` | none | `enabled`, `running`, `lastSuccess`, `message`, `publishEnabled` |
| GET `/api/ticktick/publish/projects` | none | Eligible TickTick lists, if copy publishing is enabled |
| POST `/api/ticktick/publish` | `id`, `revision`, `project`; header `DayOS-History` | `status` is `published`, `denied`, or `uncertain` |
| GET `/`, `/app.js`, `/style.css` | none | Embedded web assets |

HTTP 401 = authentication failure; 400 = malformed or invalid request; 409 = reused mutation ID with a different payload, permanently removed record, or blocked/stale purge; 404 = missing conflict or route; 412 = checkpoint is outside the current database history; 428 = missing write checkpoint or legacy sync route; 500 = server/database error. A stale revision is a domain conflict returned in the successful response, not an HTTP 409. Read the response body.

## Record and mutation example

All fields below are present in the common native wire record (empty strings where unused). ID is stable; `project` is an optional project or subject record ID encoded as a string. Optional `parent` links a study session to its assignment; optional `estimatedMinutes` stores the original planned effort. Task `start` and `end` represent scheduled work, separately from the deadline. `completedAt` is a server-owned ISO 8601 timestamp for the transition to complete (the time the server first records it, not necessarily the actual finish time). Historical completed records without it are not backfilled. Reopening clears it. `due` is normally `YYYY-MM-DD`, `created` and timed event `start`/`end` are ISO 8601 strings. For event `allDay: true`, `start` and `end` are local `YYYY-MM-DD` civil dates, with end exclusive. Optional `allDay: false` explicitly indicates a timed event. Legacy events without the flag use a local midnight-to-midnight heuristic. Optional event `calendarOverride: true` tells the updated native importer not to overwrite the local edit. `profile` may be `School`, `Work`, or `Personal`; empty means unassigned. `recurrence` stores a bounded recurrence rule on a DayOS series record. `appleApproved: true` records per-item approval for Apple copies; global Settings opt-in is also required. `appleLink` stores the linked Apple item identifier. These are optional fields and use normal durable sync. Update the backend and native clients before assigning profiles or approving Apple copies: older clients omit these fields when saving and can erase metadata. `revision` is server assigned. `kind` is `task`, `subject`, `project`, `event`, `source`, `overview`, `setting` or `suggestion`.

Original Calendar scope uses optional `appleRecurringEvent` and a one-shot `appleFutureEvents` edit request. The authorized writer validates that the anchor remains a linked recurring occurrence. Reminder history can set `appleCompletionOf` to the completed original ID. When that original still has the same due date and a recorded completion, the server copies its completion timestamp to the history record.

Tasks may carry `priority`: `none`, `low`, `medium`, or `high`. Older clients can omit it; the server preserves the existing value. Updated clients send `none` explicitly to clear a priority.

`reminderSnoozedUntil` is an optional RFC 3339 timestamp that defines the task follow-up time (including after the instant has elapsed) without changing its due or scheduled time. Older clients that omit the field preserve the server value; an explicit empty string or `null` clears it.

Original Apple record metadata uses optional `appleIdentity`, `appleContainer` and `appleBaseline` fields. `appleCopyBaseline` tracks an acknowledged Apple copy. `appleCopyRemoved: true` is the explicit successful-removal acknowledgment; it must accompany a deleted record with no Apple link, copy baseline, copy approval or outstanding removal request. The server clears the old copy baseline only on this acknowledgment. `appleObserved` pins the Apple side of a reconciliation conflict and `appleIssue` describes it. A client can submit `appleResolution` as `apple` or `dayos` with the same observed digest. The native writer checks current Apple content again. A tombstone requests Apple removal only when `appleDeleteRequested` is true. `appleRecurringReminder` reports whether Apple classified an original reminder as repeating. When it repeats, `appleDeleteSeries` records separate whole-series authorization. `appleOriginalRemoved` records confirmed removal so retry can proceed to a linked copy without resubmitting the original removal. Restoring a record clears deletion authorization and acknowledgment. The Go service stores metadata and never accesses EventKit.

```json
{
  "id": "example-operation-1",
  "base": 0,
  "record": {
    "id": "example-task-1", "kind": "task", "title": "Test sync",
    "body": "", "project": "", "due": "2026-12-01", "start": "", "end": "",
    "done": false, "deleted": false, "source": "Manual", "model": "",
    "created": "2026-11-30T18:00:00Z", "revision": 0
  }
}
```

New record base 0; edit uses last acknowledged revision. ID accepts 1–128 ASCII letters, digits, underscores or hyphens. JSON request bodies are limited to 2 MiB, including escape sequences and the mutation envelope. Server field limits are measured in UTF-8 bytes: title 1000, body 200000, project 256, source 1000, model 256, date strings 100 each. A successful mutation returns the saved record with its new revision. A conflict contains `id`, `local`, `server`, `resolved`. `local` means incoming version, not necessarily the device on which the user views it. Resolve using `{"id":"example-operation-1","choice":"local","expected":12}` or choice `server`; `expected` is the conflict's displayed server revision. If the record changed again, the conflict remains unresolved and is refreshed. A resolved conflict remains in history. Stale writes whose user content matches the current record are acknowledged against the current revision without overwriting it; revision and Apple-bridge bookkeeping differences alone do not create conflicts. Sync reads mark equivalent and duplicate unresolved conflicts resolved in place, retaining both versions and their history. Genuine user-content differences still require explicit resolution. No merge endpoint.

## Paging and durable writes

Every successful sync response includes an opaque `history` checkpoint for the latest committed server sequence at the time of the response. Send it back in the `DayOS-History` header on subsequent reads and every mutation or conflict resolution. Only bootstrap a workspace with a headerless read at cursor zero. Persist the latest checkpoint atomically with any data, cursor, or acknowledged write it accompanies. Mutation IDs still identify the same immutable JSON payload, even when a retry carries a newer checkpoint in the header.

A page carries at most 50 latest changed records/conflicts, each containing `record` or `conflict`. Continue until `more` is false. The cursor marks where paging stopped. The history checkpoint can be newer and protects observations made through a write response or a partially consumed feed. Older checkpoints in the current history remain valid across normal writes and restarts. A restore followed by revision reuse does not recreate the abandoned history's tokens.

On HTTP 412 or `reset:true`, stop syncing. Preserve the cache, conflicts and pending edits. Fetch a fresh workspace from zero into a separate snapshot and validate each subsequent page against the new checkpoint. On explicit review, a chosen local version becomes a new mutation against the displayed server revision. An update that races with the choice becomes an ordinary conflict. Legacy clients must upgrade before syncing. Both old and new clients fail closed when paired with the wrong sync protocol.

Native and browser clients place mutations that receive HTTP 400 or 409 in Recovery and continue syncing unrelated records. They preserve the original request and submit corrections with fresh operation IDs after review. Timeouts, authentication failures, and temporary server errors leave pending writes intact.

The API serves the latest records and conflicts, with no historical record feed. Mutation receipts and history checkpoints are retained; permanent removal redacts affected receipt payloads and resolved conflicts without erasing their sequence history. There is no batch upload endpoint.

## Storage

`/var/lib/dayos/dayos.db` contains tables `records`, `conflicts`, `receipts`, `sequence`, `sync_history`, and `tick_shadow`, `tick_publish`, and `purged_ids`. Schema creation happens in `openDB`. Server sequence numbers power `changes`. SQLite operations use parameter binding; WAL and FULL synchronous commits protect acknowledged writes. Preserve this protocol when introducing migrations; don't drop or reinitialize existing user data. Device cache is private SwiftData with no CloudKit; the browser holds its replica in memory and can persist queued edits and recovery evidence for a remembered HTTPS session. See [architecture](ARCHITECTURE.md) for client functions and [operations](OPERATIONS.md) for safe restore.


## Mac analysis request lifecycle

`POST /api/mac-analysis` requires the normal Bearer device token and `DayOS-History` checkpoint. Commands: `status`, `heartbeat` (`worker`, `capability`: ready/unavailable/disabled, `busy`), `claim` (`id`, `worker`), `cancel` (`id`), `retry` (`id`, `attempt`: caller-generated new mlx-request ID), `fail`/`complete` (`id`, `worker`, `attempt`, `error` or `records`). Responses contain `workers` and optional `record`. The worker availability map is in memory and cleared on server restart. Request history is durable in existing setting records. New queued requests use the regular mutation/outbox API with empty body, model MLX, `mlx-request-` ID; the backend owns subsequent transitions. Completion atomically publishes overview, provenance and supported suggestions; active overview selection is only updated if its revision still matches the claim. No automated task or external-service writes. Older clients may read these records but cannot update lifecycle state through generic mutations; update server and native clients together. A lease lapse marks the job failed; retry is explicit. The worker executes only after approval on Mac. Cancellation prevents publication, but does not forcibly stop the underlying MLX HTTP computation.

## Permanent removal

`POST /api/sync/purge` requires a current history checkpoint and the revision of an already-deleted record. The server keeps a redacted tombstone and ID ledger, removes affected resolved-conflict and receipt content, and rejects later mutations that would restore the ID. It refuses unresolved linked conflicts, active records, the active-overview pointer, unacknowledged Apple removal, and records referenced by recurring-reminder completion history. The browser and native clients do not offer restoration of a purged ID; rejected offline drafts can remain in Recovery. This is active-workspace redaction, not secure erasure of database pages, backups or disconnected devices.


## Retention and Linux editing revision

- Recurrence removal preserves completed occurrences and elapsed calendar events by default. Only the series and unfinished/upcoming records are selected for removal.
- Recently Deleted offers five-second Undo before a purge request. Closing the client before the delay expires cancels the local intent. Bulk cleanup has the same delay; stale revisions, unsynced edits and linked-item restrictions can block removal. The server retains minimal tombstones and history checkpoints. Backups and unsynchronized devices may still contain copies.
- Settings → Storage cleanup: choose a cutoff (creation date for deleted records). Completed-task history is optional and off by default; it uses completion date, skips active repeating templates and linked Apple items. Explicit server compaction runs SQLite VACUUM/checkpoint, potentially requiring extra free space and temporarily blocking sync. Synced phone caches replace content with tombstones; physical SwiftData file shrinkage is not guaranteed.
- Linux adds native GTK record editing, task completion, scheduling, project/priority controls, Apple destination fields, soft deletion/restoration, delayed purge, conflict choices, private durable journal, recovery archive and storage settings. Existing Luna appearance is retained. Full Linux feature parity and Cargo/GTK runtime verification remain outstanding. Apple actions still require an authorized Apple device.

`POST /api/sync/purge` additionally accepts `before` (`YYYY-MM-DD`) and `completed` (boolean). With a cutoff, the server revalidates age, revision, and eligibility; active completed tasks are eligible only when explicitly opted in and not recurring or Apple-linked. `POST /api/sync/compact` with `{"confirm":true}` and `DayOS-History` compacts the active server database and returns `history`; no sync markers are pruned.

### Redundant conflicts

An unchanged mutation against the current revision returns that record without revision churn. A stale equivalent submission returns the authoritative record rather than replacing its Apple bookkeeping. Conflict cleanup retains snapshots and marks redundant entries resolved; submitted/server direction, completion history and actionable Apple review pins or decisions remain significant. An already-applied proposal can be retired. Cleanup considers changed record/conflict sequences and skips unchanged polls. No endpoint clears the conflict database. Clients still send one mutation per request; native batching concerns local durable commits.

## Optional project workload

`projectPlan` is an optional object on project records; see the fields, limits, legacy-client preservation and import format in [Project planning release](../PROJECT_PLANNING_RELEASE.md#calculations-and-data-contract). No new endpoints or storage migrations. Use ordinary revisioned mutations and conflict resolution.

Project plan follow-up optional fields: `weekdayMask` (integer 1–127, Monday bit 0, Sunday bit 6; population count must equal `studyDays`) and `dailyCapacity` (integer 0–1440 minutes; zero disables forecasting). Missing mask uses the first `studyDays` weekdays beginning Monday; missing capacity is zero. Older plan-aware writes omitting either setting preserve the current server value; use an explicit mask and capacity zero for intentional reset. No new API endpoints.

### Study history and calendar bookings

Optional `projectPlan.history` contains `{date, actual, earned}` daily entries. Omission preserves existing history; `[]` explicitly clears it. Dates are unique Gregorian `YYYY-MM-DD`, actual is 1–1440, earned is 0–525600, up to 2000 entries. Booked study tasks use source `DayOS project study`, the stable project ID, a local due date, ISO 8601 timed start/end and matching estimated minutes. The serialized mutation transaction rejects creation if the project is unavailable/disabled, dates or duration are invalid, or the block overlaps an existing timed or explicit civil-date all-day commitment. Rejected creations return HTTP 400 and the ordinary client review flow applies. No new endpoint or database migration. See [completion update](../PROJECT_PLANNING_COMPLETION.md).


### Optional alarm and workload extensions (December 4 source)

`appleAlarmBaseline` is optional original-reminder metadata: `v1:none`, `v1:unsupported`, `v1:inactive` or `v1:` followed by an RFC 3339 absolute alarm rounded to the minute. `appleAlarmIssue` is optional bounded review text. These are task-only, separate from the original-content baseline; omission preserves the acknowledged server value, an empty string explicitly clears it. `reminderSnoozedUntil` is independent of due and work interval. New clear receipts preserve the explicit empty field; earlier receipt encoding remains accepted for replay compatibility. Conflict resolution applies the same compatibility rules. Tombstones do not retain alarm metadata.

`projectPlan.rowSchema` may be omitted or `1`; items may carry `workKind` (`course`/`independent`, omitted = legacy course) and `studyAllowance` (omitted or -1 = inherit, 0 = none, 1–1440 = row minutes). Legacy mutations preserve metadata using unique section/title/count identities; ambiguous replacement is rejected. Extended TSV columns: section, title, count, completed, listed minutes, optional completed minutes, optional kind, optional allowance. Legacy five/six column TSV is accepted. A row override replaces inherited allowance; independent work does not inherit course overhead or playback speed. Go validates fields and booking constraints; forecast calculations remain in the existing clients.

### Original saved-alarm review extension

`appleAlarmReview` is an optional task-only string (maximum 512 bytes). Empty explicitly clears; omission preserves the server value. Nonempty format is `v1|baseline|local|observed|container|choice`, with the existing alarm baseline tokens, supported absolute alarm values or `v1:none`, a stable list identity, and choice empty, `apple`, or `dayos`. The record identity is implicit in its enclosing record. Choices are only acted on by the authorized original-reminder writer after rechecking the exact pair and container; a changed pair requires renewed review. Completion and deletion clear the decision. The conflict and purge paths retain omission semantics and redact purged records. Legacy workload edits also preserve known completed minutes when the row identity and credited count remain compatible, and reject ambiguous partial-credit loss.

### Follow-up full-stack source revision: conversion and study dates

`conversionIntent` is an optional one-shot string on the submitted record, `v1:<previous-kind>:<previous-revision>`. Only ordinary synced manual/Web task ↔ event changes with unchanged identity, title, body, project, profile, source and creation time are eligible. Provider-bound, recurring, generated, completed and parent/child-linked records are excluded. No change to canonical kind may be inferred from a legacy edit. A task-to-event request explicitly sends `reminderSnoozedUntil: ""` and omits task-only metadata. The request fingerprint includes the intent; the canonical receipt record does not. A stale cross-kind edit is retained as conflict evidence, but its local version cannot be applied: keep server then reopen and explicitly convert. This is a deliberate conservative recovery policy. Missing/null/empty intent is no authorization; no database schema migration. New conversions with active queued edits are not supported in the clients. Separate unlinked copies are new records, not conversion requests.

`studyTimeZone` is an optional IANA identifier on approved project study tasks. New Apple/browser bookings specify the selected local zone. Go validates the due civil day and exclusive end in that zone, checks whole elapsed minutes, and clips same-project reservations to the candidate day for capacity. Omitted/empty legacy values preserve the current stored zone; legacy bookings without a zone retain the existing due-label contract. The server rejects unknown zones and changes to a previously pinned zone. Existing study task source/project/kind cannot be replaced to bypass validation. Creation, live schedule changes, reopening/restoring and local conflict resolution revalidate the booking. Explicit capacity is enforced; automatic target-derived capacity remains client-side. Individual queued receipts are still not an atomic server-side batch.

### Claude source session — 2026-12-04 (not executed)

All items below are source edits only; nothing was compiled or run.

Error responses carry the body `{"error": string}`. Native (`DayOSHTTPError.reason(from:)` in `APIClient`) and web (`api()` in `app.js`) read it. Native reads at most 4096 bytes and keeps the first line, cut to 300 characters. Web keeps the first 300 characters. Both treat it as untrusted text, show it to the user and keep it in Recovery (`RecoveryItem.serverReason`; the web recovery item stores the rejection reason).

`reminderSnoozedUntil` is also the reminder time set when a task is created or edited ("Remind me at"). No new wire field was added. Clients send it only when the user changed it; `""` is sent only when the user clears a value that was shown; a past saved value is left untouched.

`validateStudyBooking` now accepts a booking of up to 25 hours (the civil day after DST ends). Zoned bookings are still bounded by the civil day of the pinned `studyTimeZone`.

A booking batch is not atomic. Each block is its own mutation with its own receipt, and clients show a per-block result.
