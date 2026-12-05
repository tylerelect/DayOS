# Native navigation update (based on DayOS(4).zip)

Implements the existing `dayos-recurrence-navigation` and `dayos-iphone-tabs` skills. The backend, web app, wire schema, integration configuration and Go minimum are unchanged.

## Recurrence review

- Today/Home shows full-width native `NavigationLink` rows with activity title, pattern or evidence status, occurrence count and native disclosure indicator.
- A value-based `NavigationStack` pushes review, evidence, occurrence list and occurrence detail. Evidence is snapshotted when the review opens; later sync/analysis results cannot replace the staged review. Original occurrence details are displayed when still available.
- `RecurrenceReviewDraft` preserves the original setting record/revision. Changes are staged until the pinned Save button is tapped. The existing `AppStore.persistEdit` transaction commits the local cache and durable outbox before returning. A failed save shows an inline error and leaves the draft open. Successful save returns to the list. Reopening reads the saved decision, including unsent local edits. A remote same-record edit uses the existing revision conflict mechanism. Saving only writes a `setting` record. Tracking an individual calendar entry as a task is a separate explicit editor action.
- Clean Back exits directly; a dirty review uses a guarded Back control (the platform back swipe is suppressed while dirty on iPhone), and path, tab, split-selection and recovery changes pass through the coordinator. Keep Editing leaves the draft and path intact. Discard Changes removes the draft without writing. A workspace recovery/version change cannot silently save an obsolete draft.

## iPhone tabs

Current working-tree tabs are Home, Tasks, Academics/Projects and Calendar. School mode selects Academics; Work and Personal select Projects. The work tab's menu can still switch sections. Mode is a local preference and does not filter records. Home places sync status on the left and Settings on the right. Settings opens separately and retains Conflicts, Recovery and Recently Deleted. Required recovery opens from Home after the discard guard. Each tab has its own path; iPad and Mac retain split navigation. Current edits need device verification.

## Icons

Existing `book-search`, `folder`, `calendar-days`, `cog`, `list-todo`, `inbox`, `layout-dashboard`, `git-merge`, `rotate-ccw` and `trash` assets are reused. New template SVGs: [house](https://lucide.dev/icons/house) and [chevron-left](https://lucide.dev/icons/chevron-left), using the repository's Lucide license and template rendering. The system owns native disclosure chevrons. `CLAUDE.md` now requires project-first icon reuse and Lucide for new icons, with semantic light/dark colors.

## Verification of this source revision

- Swift 6.2.1/Linux: 47/47 Swift Testing tests passed (six new navigation tests). Tests exercise the actual portable navigation coordinator and draft, including evidence-path changes, stale revisions, local save failure, recovery/workspace mismatch, both discard choices, tab independence and split navigation. Apple builds use Observation; Linux tests use the same state transitions without its runtime, after an Observation linking error in this environment.
- Swift source parse and portable APIClient typecheck passed; JS syntax, recurrence, token, themes, outbox and mocked OCR tests passed; shell syntax passed.
- Go unit tests passed in a disposable Go 1.23.2 compatibility checkout. The combined vet/race/HTTPS command timed out after the unit tests; no race/HTTPS pass is claimed for this revision. The distributed module still requires Go 1.27.4. The backend and web files are unchanged.
- Xcode and Apple SDKs are unavailable here. The new Apple-specific views, Observation integration, simulator/physical iPhone behavior, VoiceOver, safe-area layout and appearance require fresh verification. Prior Xcode results in repository docs apply to older revisions only.

## iPhone acceptance checklist (not yet executed)

Use an isolated test workspace with at least one recurring activity and another synced device. Regenerate the project with `cd frontend && xcodegen generate`; open the iOS scheme. Build the macOS scheme too.

- [ ] Confirm four tabs in order, including Home and the house, and keep all visible while scrolling/pushing review and evidence.
- [ ] Switch modes and Academics → Projects → Academics. Verify icon/title and menu selection with VoiceOver, in light and dark appearance. Verify switching tabs preserves each tab's pushed routes and Settings opens from Home.
- [ ] Tap both title and trailing/blank row area of recurring activity; verify a pushed screen and native back navigation. Push evidence, individual list and occurrence detail; return to review.
- [ ] Check Save is pinned above the status/tab bars and disabled when clean. Scroll using large accessibility text. Change decision; verify no setting/task/event mutation until Save.
- [ ] Save offline; reopen, confirm saved decision, restart and reconnect. Verify only the review setting is queued, no calendar/task changes. Check another device receives it.
- [ ] Inject a local cache failure in an isolated development build (no live database changes); Save should keep the draft and display an inline error. Retry after restoring storage.
- [ ] While dirty, use Back and then Keep Editing; verify decision retained. Repeat with Discard Changes; reopen and confirm original decision. Try a different tab and split selection, including from evidence; verify both choices and no write on discard.
- [ ] Trigger ordinary sync refresh while evidence is open, including another device editing the review setting; verify stable draft and conflict preservation. Trigger recovery in a test workspace; verify prompt and direct Recovery route.
- [ ] Verify Tasks, Inbox, Overviews, Conflicts, Recovery and Recently Deleted are reachable. Verify Mac and iPad still use their split-view conventions.

No live data or deployment was changed. Preserve local credentials privately. This source-only archive excludes generated Xcode projects and private pairing material.

## Full-stack source follow-up (unverified)

Both existing notification reminder and explicit work-move sheets use the same postponement form, with the appropriate initial mode. Conversion opens a review sheet from the saved-record editor or postponement sheet. Native modal dismissal, cold launch and dirty-draft interaction require device verification.
