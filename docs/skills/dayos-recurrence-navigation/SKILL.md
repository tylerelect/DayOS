---
name: dayos-recurrence-navigation
description: Implement or review DayOS native navigation and save behavior for recurring activity lists, details, and occurrence review.
---

> **Current session override:** Read root `CLAUDE.md` first. Source edits and static text review only on a non-Mac host. Do not execute any tests, compilation, parsers, builds, installers, application code, provider calls or deployment commands. Historical command examples below are owner-run reference only. Linux is frozen.

# DayOS recurring activity navigation

- Make every recurring activity a full-width, accessible navigation row. Show the title, pattern or evidence status, occurrence count, and a trailing disclosure chevron. The entire row opens the detail screen.
- Push a full detail screen using the app's existing navigation stack. Follow the Tasks and Calendar back-navigation pattern. Evidence and individual occurrences also open as pushed screens. Avoid sheets, popovers, and nested modal stacks for this flow.
- Keep the selected activity and unsaved draft stable when sync refreshes the list. Keep review changes in a draft until the user taps a persistent bottom **Save** button. Disable Save when clean or saving. Save through the existing local persistence and sync queue. Show a local save failure without closing the screen or clearing the draft.
- Back from a clean detail goes straight to the list. Any action that would leave a dirty detail asks **Discard changes?** with **Keep Editing** and **Discard Changes**. Keep Editing preserves the draft. Discard returns to the list without writing it. Pushing an evidence screen stays within the review and preserves the draft.
- Recurrence review silently prefills a locally suggested habit/task/event category; the warning remains until explicit human review. Confirm Reviewed and Save creates/updates the DayOS series and links its occurrences. Ignore saves only a reversible decision; Delete requires separate confirmation and tombstones detected DayOS records. Approved linked DayOS Apple copies may be removed on the next device sync; unrelated external originals are not deleted. Calendar defaults to Calendar, tasks/habits to Reminders. Apple copying requires explicit approval and enabled integration.

Verify full-row taps, push and back navigation, bottom Save while scrolling, save and reopen, failed save, both discard choices, and draft retention across a sync refresh.
