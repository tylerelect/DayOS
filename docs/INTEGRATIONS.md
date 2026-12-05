# Integrations and local AI

See [self-hosting](SELF-HOSTING.md) for deployment and pairing. Commands assume the repository root is named `DayOS`.


### Google/Outlook calendars

Add the accounts to Apple Calendar and grant DayOS full Calendar access. Calendar import is on by default and reads the last 21 days and next two years. In **Settings → Apple Calendar**, choose **Load calendars to ignore**, then enable ignore toggles for calendars such as Apple Holidays or Birthdays. Exclusions are stored on that device and skipped during import and missing-item matching; existing DayOS records stay unchanged. Refresh the calendar list after adding or removing calendars. Enable **Sync edits and confirmed deletions to original calendar events** on one Apple device to write to accessible, writable calendars. DayOS syncs the title, notes, dates and all-day status of the matched occurrence. The editor defaults to **This occurrence**. For a linked repeat event, choose **This and future occurrences** to apply the edit from that occurrence forward. DayOS checks future imported occurrences for known changes or conflicts before writing. The editor warns that Apple can modify future occurrences beyond the two-year import window. Oversized original event text is left unchanged rather than reconciled against truncated data. Changes made from the website reach Apple when the authorized device receives them through DayOS sync.

To create a separate copy, enable Calendar copy writing, create exactly one writable calendar named **DayOS**, and approve the copy in the record or series editor. When only the Apple copy changed, representable event edits are imported. For task copies, title and notes can be imported when the schedule and recurrence still match; other changes stop for review so the deadline and scheduled session are not confused. All-day copies compare civil start and exclusive end dates in their EventKit timezone rather than absolute midnight instants. Existing absolute-date copy fingerprints are accepted when either side still matches them, then migrated on acknowledgement. Divergent changes on both sides are retained in their respective stores and create a synchronized Apple review entry in **Conflicts**, not a server revision conflict. The entry includes a bounded comparison preview; the full Apple values remain in Calendar. For representable changes, choose **Keep Apple version** or **Keep DayOS version**. The authorized device rechecks fingerprints of both versions before applying the choice; a later change invalidates the selection. Unsupported recurrence or task schedule changes require manual correction in Calendar and another refresh; neither choice is offered for those cases. If a copy review is pending when its DayOS record is deleted, or a changed Apple copy prevents a requested deletion, restore the record before resolving the review. The blocked deletion is retained in Conflicts. Missing or ambiguous copies are not recreated automatically. Original-item reconciliation pauses while a copy review is open. Calendar refresh runs about every five minutes while the app is active. Calendar writes update only changed fields, preserving untouched all-day bounds, recurrence rules, alarms and other Apple-managed fields. Missing or duplicate links and invalid linked schedules persist a manual review. The same link checks apply before deletion; recurring or detached copies require manual Calendar series review instead of automatically removing future occurrences. Lookups use bounded two-year predicates within the six-year search window, and recurring writes require the saved identity and matching anchor. Changes outside that window may not be detected when the saved identifier no longer resolves. After a write the bridge resets its EventKit cache and reads the committed linked event before acknowledging it. A failed readback blocks replacement and retains the review; an unexpected projection does not advance the baseline. A provider-normalized result that does not match the requested projection is flagged rather than repeatedly overwritten. Both local and Apple changes invalidate an earlier choice. The pure reconciliation policy is covered by portable Swift tests; real EventKit behavior still requires isolated simulator verification.

**Multi-device imports.** A paired device pulls the shared workspace before scanning Calendar. Cloud-backed calendars are scoped by provider type, visible account label and calendar name, and events by the provider external identifier plus the original recurring occurrence anchor. Device-local calendars retain their local identifiers. Existing DayOS IDs are retained when a unique strong identity or safe unchanged legacy match is found; unchanged imports are skipped. Calendar identity reviews are exposed in the integration settings. If identifiers are missing, multiple calendars share a scope, or a calendar was renamed while its event content also changed, the matcher prefers preserving uncertain records to merging them. External IDs and account labels are provider-dependent, so no cross-device identity guarantee is made for all providers. Existing ambiguous duplicates are not automatically removed.

Calendar event editors offer Personal, Work and School categories. These are DayOS profiles; they do not move events between Apple calendars. Saving an event in the native editor requests a sync and Calendar refresh. Original-event writing still requires the Calendar setting above, an authorized active Apple device and a writable calendar; conflicts and offline changes remain pending for review or retry.

If Apple and DayOS both changed, open **Conflicts** and choose a version. The Apple device applies the choice only while the observed Apple content still matches. If you deleted an original in Calendar, open **Review missing calendar events** and confirm the corresponding DayOS removal. Missing results can also mean an account moved or an event fell outside the import window, so DayOS never deletes from a missing identifier alone. Original recurring Calendar deletions target individual matched occurrences. Deleting a DayOS activity does not remove Calendar occurrences outside the imported window. Provider identifier changes, moved events and detached occurrences need device testing.

### Apple Mail

On your Mac, ensure all your accounts are already in Mail, open Mail, then DayOS Settings → Import Apple Mail. Grant Automation permission. The bridge is read-only and experimental: it uses Mail's scripting interface and attempts Inbox/Sent folders by common English names, last 14 days, up to 100 messages per folder, with a text-body cap and a 300-message batch cap. Localized/nested labels, some providers, incomplete downloads, Mail scripting changes and permission errors can affect results. It doesn't read attachments or the entire archive. Enable opt-in refresh if desired while DayOS is active; imports pause while the Mac sleeps, and this version has no separate LaunchAgent. All imported mail text synchronizes to your other paired devices; do not import accounts you cannot store on your personal server (e.g. restricted work accounts).

### ChatGPT and screenshots

Export your ChatGPT data and select `conversations.json` in DayOS Settings (up to 100 MB input; imports current branch text across all exported conversations, split into bounded text records; no alternate branches or attached media). Or paste selected conversation text into a new Inbox source. No automatic private ChatGPT history API is used. On native clients, use Settings → Import & Capture → Extract text from Photos or Extract text from image file. The web Inbox supports manual ChatGPT JSON import; native OCR results sync to web. Vision OCR accepts a single image up to 25 MB and 32 megapixels, and happens on the device; only recognized text is stored. Go to Inbox → Analyze locally, then Today to see the resulting overview and suggestions. Link the source to its project if desired. No share extension or ChatGPT MCP integration has been shipped in this release.

### Apple Intelligence and MLX

Recurring activity review requests a habit, task, or event suggestion from Apple Intelligence on the active device. The suggestion is advisory; choose a category and save to sync the review. If the model is unavailable, choose manually. This does not create or change tasks, events, or schedules.

Today displays a deterministic live plan from current records, separate from saved AI analysis. Open saved analyses with **View overview** in Today or Overviews. Old analyses are marked as snapshots; no automatic generation is required for the live plan. Model suggestions need a matching supplied source ID and quote; unsubstantiated dates are dropped. In Today, **Generate with Apple Intelligence** uses Apple's default on-device Foundation Models session. It never falls back to a cloud model. Compatible devices must have Apple Intelligence enabled. The AI receives a bounded, category-balanced selection of recent source text, open tasks, projects and relevant events, not the whole mailbox. Generation Details lists the source IDs and revisions, content fingerprints, capture time, and generating device for each new overview. Review the model's suggestions; it cannot silently create actual tasks or send messages. AI may make errors, miss items, or return invalid content. Existing overviews remain in history when a new generation fails or replaces the active selection.

For deeper generation on a supported Mac, optionally install MLX LM **on the Mac only** (Python is used by the MLX helper, not by the LXC server):

```sh
brew install pipx
pipx ensurepath
pipx install mlx-lm
# In a new terminal if pipx's bin directory was added to PATH:
mlx_lm.server --model mlx-community/Qwen2.5-14B-Instruct-4bit --host 127.0.0.1 --port 8080
```

Choose Deep analysis with MLX on the Mac. The app calls the loopback OpenAI-style chat-completion API, parses JSON, and syncs the finished result. The model above is an example, not benchmarked here. You may replace it with another compatible model (e.g. a 32B quantization after measuring RAM). Do not bind MLX LM to a LAN/public interface: the helper does not implement DayOS authentication. On iPhone or iPad, choose **Request analysis on Mac** in Today. Open Today on the Mac and choose **Run with local MLX** to approve the request. The Mac uses its current workspace, and the resulting overview and request status sync back. No request runs automatically. The server owns queued, processing, completed, failed, timed-out and cancelled states. A foreground Mac reports a heartbeat every 30 seconds; availability expires after 90 seconds. Queued requests expire after 24 hours; processing is capped at five minutes with a renewable 90-second lease. Use Mac Analysis in Home or Settings (or the browser) to inspect history, check availability, cancel and retry. A cancelled or expired processing attempt cannot publish a late result. Remote analysis uses MLX as in the original integration, not paid/cloud APIs. A status check or subsequent analysis command triggers expiry evaluation.

### Background sync on iPhone and iPad

Enable **Sync in the background** in DayOS Settings after pairing. iOS decides when to run a short refresh. It exchanges queued changes with your DayOS server, checks Calendar when full access is already granted, and runs enabled Apple writers and Reminders synchronization. Calendar permissions are not requested in the background. Work resumes on a later refresh if interrupted; Mail import, OCR, and model generation still run in the foreground. Force quitting or disabling Background App Refresh can prevent scheduled runs, and iOS does not guarantee a schedule.

### TickTick (optional)

**Personal API token (preferred for a single-user DayOS installation).** In the TickTick web app, open Settings → Account → API Token (also labeled API Keys), create a token, and keep it private. TickTick documents personal tokens as Bearer credentials for the Open API; no OAuth app or Go helper is needed. Inside the existing DayOS LXC, as its administrator, run:

```bash
read -rsp "TickTick API key: " KEY; echo
install -m 640 -o root -g dayos /dev/null /etc/dayos/ticktick.token
printf '%s\n' "$KEY" > /etc/dayos/ticktick.token
unset KEY
sed -i '/^DAYOS_TICKTICK_TOKEN_FILE=/d' /etc/dayos/server.env
printf '%s\n' 'DAYOS_TICKTICK_TOKEN_FILE=/etc/dayos/ticktick.token' >> /etc/dayos/server.env
systemctl restart dayos.service
```

In paired DayOS Settings → TickTick, check status, then request an import. Personal tokens may authorize writes; DayOS still imports read-only unless the separate explicit publish setting is enabled. Revoke an exposed token immediately. The following OAuth instructions are an alternative for developer applications.


DayOS uses only the official TickTick Open API. Register an application at https://developer.ticktick.com/ with redirect URI `http://127.0.0.1:8765/callback`. The included OAuth helper uses a state value, loopback callback and read-only `tasks:read` scope. It stores the access token in a file without printing it. DayOS uses the official read-only task filter to check for explicit completions among previously imported tasks. The filter is capped at 200 results and may be unavailable to some accounts. A missing task is preserved. Updates to existing TickTick tasks remain disabled because the documented update endpoint provides no conditional-write contract to stop a newer TickTick edit from being overwritten. See the [official Open API reference](https://developer.ticktick.com/docs/index.html#/openapi). A local edit and a changed provider task produce a conflict. Projects and currently returned tasks are checked on the server at startup and every five minutes. The provider OAuth flow must be tested with your account, and reauthorization is required if the access token expires/revokes.

On the Mac, install Go if needed (`brew install go`), then in a bash shell:

```sh
cd DayOS/backend
bash
read -r -p 'TickTick client ID: ' TICKTICK_CLIENT_ID
read -r -s -p 'TickTick client secret: ' TICKTICK_CLIENT_SECRET; echo
export TICKTICK_CLIENT_ID TICKTICK_CLIENT_SECRET
go run ./cmd/ticktick-auth "$HOME/dayos-ticktick.token"
unset TICKTICK_CLIENT_ID TICKTICK_CLIENT_SECRET
```

Open the printed authorization URL on that same Mac. Then securely transfer the resulting file to Proxmox using the `DAYOS_HOST` value from the self-hosting setup:

```sh
scp "$HOME/dayos-ticktick.token" root@"$DAYOS_HOST":/root/dayos-ticktick.token
```

From the Proxmox host:

```sh
pct push "$CTID" /root/dayos-ticktick.token /etc/dayos/ticktick.token --perms 0640 --user root --group dayos
pct exec "$CTID" -- bash -ec 'grep -q "^DAYOS_TICKTICK_TOKEN_FILE=" /etc/dayos/server.env || printf "\nDAYOS_TICKTICK_TOKEN_FILE=/etc/dayos/ticktick.token\n" >> /etc/dayos/server.env; systemctl restart dayos.service'
rm /root/dayos-ticktick.token
```

After checking the integration works, remove the redundant token file from your Mac. DayOS Settings → Check TickTick status reports whether the server importer has succeeded. Import TickTick now queues a server refresh (manual refreshes are limited to one per 30 seconds); the web Inbox also has TickTick status / refresh. HTTP 401 generally requires reauthorization, 403 means check scope/access, and 429 means retry later. A missing token-file configuration is reported separately. TickTick Inbox or inaccessible lists may not be returned by the Open API; use a regular list for a test. No Google/Microsoft OAuth client is needed for the Apple-mediated read imports.


See [security](SECURITY.md) for the untrusted-input and outbound-network policy, residual Mail permission risks and maintenance.

### Copy a DayOS task to TickTick (optional)

Keep the default read-only configuration unless you want to send copies. To enable this feature, use a personal token with write access or authorize an OAuth token by running the documented helper with `TICKTICK_ALLOW_CREATE=1` in its environment. This requests TickTick’s `tasks:write` scope in addition to read. Install that token privately on your DayOS server, set `DAYOS_TICKTICK_ALLOW_PUBLISH=1` in `/etc/dayos/server.env`, and restart DayOS when you are ready. Removing the flag disables publishing again.

In the native Tasks list or the web Tasks list, use **Copy to TickTick** on a synced open task without unresolved conflicts or pending edits. The web preview shows both the title and details and rechecks the acknowledged revision and workspace before sending; a workspace mismatch pauses for Recovery. The server also rejects new publish reservations for unresolved server conflicts or Apple review records, even if a client has not yet pulled the conflict. Select a list, confirm the title and details, and choose **Publish new copy**. The copy contains the title and details. Dates, completion, and project links remain in DayOS. The original remains independent; the normal importer may subsequently show the TickTick copy as a separate record. There is no automatic publishing, updating, reopening, or deletion in TickTick.

DayOS saves the attempt before contacting TickTick and allows one confirmed or uncertain copy per source task and destination list. If TickTick’s response is unclear, inspect the destination directly. DayOS will keep the attempt visible without retrying it. After restoring a backup, inspect TickTick before publishing again because the backup may predate the attempt receipt.


## Projects in the Source editor

The project picker lists workspace records of kind **project** or **subject** and saves the selected record ID. The TickTick connector creates one project record per imported TickTick project ID and stores its title and `TickTick` provenance. Manually created projects and subjects can share the same title with one another or with imports. A label such as **Reminders** does not establish a connection to Apple Reminders. Duplicate labels show the source and a short ID suffix. The web task and source editors share the same stable-ID picker, including pending records; an existing missing link remains selected until deliberately changed, and newly selected unavailable targets or stale source revisions are rejected. Projects and academic subjects disclose linked tasks, events and sources, including their source provenance. Web Home reports complete/open/overdue counts and a 12-column, seven-row 84-day completion heatmap; only valid recorded completion timestamps are plotted in local calendar days. Deleted and purged records are excluded, and clicking a date lists its recorded tasks. Older undated completions remain counted in overall progress.

## Apple Reminders (0.2.1)

Apple Reminders can deliver task alerts independently of DayOS's foreground process. This is opt-in, through native EventKit full Reminders access. It uses your OS-configured Reminders account; the DayOS server never receives Apple credentials or calls iCloud.

1. Create exactly one writable list named **DayOS** in Apple Reminders. Choose iCloud if you want it shared across your Apple devices. Enable iCloud Reminders on each device and verify the list appears there.
2. On one Apple device (preferably the Mac that normally stays awake with DayOS open), open DayOS → Settings → Apple Reminders → **Sync tasks and use Apple alerts**. Grant Reminders access. Select **Sync Apple Reminders now** if needed.
3. On your other Apple devices select **Use Apple alerts** and grant access. Only one installation should use writer mode; there is no distributed writer election. Apple itself synchronizes the list and delivers its own notifications. Leave DayOS task follow-up notifications on for local fallback if desired. Enable Reminders notifications in OS Settings.

The writer creates linked reminders only for tasks or recurring series explicitly approved in DayOS. Its due time and alarm correspond to DayOS's follow-up time. The title is shared with the selected Reminders account; body, source material and credentials are not copied. The link contains the task ID and last agreed completion, schedule, and snooze state, not a server URL or token. Copy operations use valid DayOS links in the designated list. Turn on **Sync original reminders across lists on this writer** to import and edit original reminders in accessible lists, including lists other than DayOS. Original reminder edits synchronize title, notes, due day and completion for supported items. They preserve the existing due time and zone when moving the due day. A confirmed deletion requests removal from the original list. A repeating original requires separate confirmation that it removes the entire Apple Reminders series. A bulk DayOS deletion can leave this as a conflict for a separate decision. DayOS can complete the currently visible recurring reminder when it still matches Apple and its due day is unchanged. When Apple advances the same link to a later open occurrence, DayOS retains the acknowledged completion as a separate task. EventKit may expose only the current occurrence, so DayOS does not infer past Apple completions from date changes. Use **Review missing Apple reminders** to confirm a DayOS removal after deleting in Reminders. Unapproving a copy leaves it intact. A completed historical task that has never been mirrored is not backfilled.

Marking a linked reminder complete or incomplete in Reminders changes the DayOS task on the writer's next successful sync, then the regular DayOS revision feed updates all clients, including web. Changing the actual due date/time in Reminders moves the scheduled work session while retaining its duration and academic deadline; removing the date or divergent simultaneous schedule edits requires manual review. For a linked DayOS copy only, changing its single absolute alarm to a different time syncs that time as the task's separate snooze value; the task's schedule and deadline remain unchanged. DayOS also writes its snooze time to that alarm. Multiple alarms, relative alarms, location alarms, or a missing expected alarm stop copy sync for manual review; unrelated alarm configurations are never rewritten. Original Apple reminders use a separate persisted-alarm reconciliation policy described below. A native notification's temporary Snooze action may not modify the saved alarm, so that OS action cannot be guaranteed to sync. Match the dates in both apps to resolve an external schedule conflict. Existing DayOS server conflicts are skipped, not overwritten. The heatmap uses the server's recorded completion time, which can be later than the Apple checkoff while offline.

If a linked original disappears from the accessible lists, the Reminders status reports how many are missing and exposes them under **Review missing Apple reminders**. DayOS never treats absence alone as deletion; confirm each item only after checking that it was actually removed in Reminders.

The writer checks approximately every five seconds while active, and during permitted iOS/iPadOS background refresh. It waits for successful DayOS sync before writing paired records and does not export pending/unacknowledged changes. Alerts-only installations verify linked reminders for local notification suppression; they do not import edits or create copies. If the writer is closed/asleep, DayOS convergence waits for it to run again. iCloud propagation and notification delivery are OS/account controlled. Browser and Linux cannot directly use EventKit. Existing web in-app prompts remain available, and browser records synchronize through the server. Native DayOS notifications remain a fallback for tasks not verified in the Reminders list; Apple Reminders alerts use Apple's actions, not DayOS's custom Yes/Postpone/Delete buttons. Disabling the bridge leaves already-created Apple reminders intact; remove them manually if desired. Apple permission, real iCloud synchronization and notification behavior require physical-device acceptance testing.

## Optional browser image recognition

See [UI_OCR_RELEASE.md](../UI_OCR_RELEASE.md). Native Vision/VisionKit capture stays local until the user approves the transcript. Browser OCR requires a separately prepared, pinned same-origin Tesseract.js asset bundle; paste Live Text works without it.

**Removal and Trash:** Explicitly confirming a missing original acknowledges the user-reported Apple removal. The confirmation also discloses removal of any separately linked DayOS copy. Successful copy removal clears its link and fingerprint through the explicit `appleCopyRemoved` acknowledgment. Permanent removal remains blocked while linked Apple removal is unacknowledged; absence alone never authorizes deletion. Real EventKit/provider verification is still required.


## Retention and Linux editing revision

- Recurrence removal preserves completed occurrences and elapsed calendar events by default. Only the series and unfinished/upcoming records are selected for removal.
- Recently Deleted offers five-second Undo before a purge request. Closing the client before the delay expires cancels the local intent. Bulk cleanup has the same delay; stale revisions, unsynced edits and linked-item restrictions can block removal. The server retains minimal tombstones and history checkpoints. Backups and unsynchronized devices may still contain copies.
- Settings → Storage cleanup: choose a cutoff (creation date for deleted records). Completed-task history is optional and off by default; it uses completion date, skips active repeating templates and linked Apple items. Explicit server compaction runs SQLite VACUUM/checkpoint, potentially requiring extra free space and temporarily blocking sync. Synced phone caches replace content with tombstones; physical SwiftData file shrinkage is not guaranteed.
- Linux adds native GTK record editing, task completion, scheduling, project/priority controls, Apple destination fields, soft deletion/restoration, delayed purge, conflict choices, private durable journal, recovery archive and storage settings. Existing Luna appearance is retained. Full Linux feature parity and Cargo/GTK runtime verification remain outstanding. Apple actions still require an authorized Apple device.


### Original saved reminder alarms — December 4 source

With the existing original-reminder writer enabled and full access to a writable list, a nonrecurring original with zero or one supported absolute alarm can reconcile persisted alert changes independently of due components and work time. An initial observation does not overwrite a preexisting alarm. A separate versioned baseline supports one-sided changes and equal edits; divergent supported changes expose a pinned Keep Apple alarm / Keep DayOS reminder time choice in Conflicts. Relative, multiple, location, recurring and ambiguous alarms are preserved. Acknowledgement follows successful provider save/readback where applicable. Managed-copy alarm removal that cannot be distinguished from removal of its scheduled alert requires review. Local alerts remain available for originals and uncertain managed coverage; duplication and earlier Apple alerts while offline are possible. Temporary system notification Snooze is not guaranteed to alter the saved EventKit alarm. No EventKit runtime acceptance was performed in this assignment.

An alarm choice is separate from original title/date/completion choices. The writer rechecks the list identity, acknowledged baseline, DayOS time and observed Apple alarm before acting; changed values require another review. A cancelled choice cannot authorize a provider write. A reopened completed original does not restore its old elapsed native alarm as a DayOS snooze. Unsupported alarm sets and managed copies with ambiguous alarm removal still require manual review. EventKit device behavior remains unverified.

### Full-stack source follow-up

Type conversion never changes an Apple original or managed copy in place. A protected record can be copied as a new manual unapproved task/event; its existing external record remains intact. No automatic provider deletion, relinking or publication is performed. Event-specific alarms remain editable in Apple Calendar and are not synchronized as task snoozes. The ambiguous removal of a managed reminder alarm remains a manual review case, not an explicit no-alert setting. Temporary Apple notification Snooze is not a verified saved EventKit edit. Existing pinned original-alarm controls are retained.

### Claude source session — 2026-12-04 (not executed)

All items below are source edits only; no EventKit or provider call was made.

- `AppleReminderBridge.reconcileOriginalAlarm` calls `item.refresh()` before the write and again before verifying. It acknowledges only the exact value Apple returns and keeps the review open if the write fails.
- A managed copy with no alarm that DayOS still has scheduled now shows a message saying DayOS cannot tell whether the removal was intentional. Nothing is rewritten and DayOS keeps its local alert. Adding one alarm at the shown time resumes normal sync. No versioned no-alert policy exists (see the shortcut comment in `AppleReminderBridge`).
- Calendar event alarms stay in Apple and are neither read nor written.
- All-day events that Apple reports as ending at 23:59:59 on their last day now map to the exclusive next day through `CalendarImportPlanner.allDayKeys`, used by `CalendarImport.snapshot` and by the `AppleCalendarExport` fingerprint civil path, `importedCopy` and `previewCopy`. The legacy `civilAllDay:false` fingerprint is unchanged.
- Alias finding: DayOS's own copies are filtered on import (the `dayos` URL scheme in `CalendarImport`, the `ReminderLink` URL in `AppleReminderBridge`). The same provider event seen in two calendars is deliberately kept separate (scope key in `CalendarImportPlanner.makeRecord`). Nothing collapses on title or time, and nothing is deleted.
