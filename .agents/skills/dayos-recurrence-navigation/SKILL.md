---
name: dayos-recurrence-navigation
description: Implement or review DayOS native navigation and save behavior for recurring activity lists, details, and occurrence review.
---

# DayOS recurring activity navigation

- Make every recurring activity a full-width, accessible navigation row. Show the title, pattern or evidence status, occurrence count, and a trailing disclosure chevron. The entire row opens the detail screen.
- Push a full detail screen using the app's existing navigation stack. Follow the Tasks and Calendar back-navigation pattern. Evidence and individual occurrences also open as pushed screens. Avoid sheets, popovers, and nested modal stacks for this flow.
- Keep the selected activity and unsaved draft stable when sync refreshes the list. Keep review changes in a draft until the user taps a persistent bottom **Save** button. Disable Save when clean or saving. Save through the existing local persistence and sync queue. Show a local save failure without closing the screen or clearing the draft.
- Back from a clean detail goes straight to the list. Any action that would leave a dirty detail asks **Discard changes?** with **Keep Editing** and **Discard Changes**. Keep Editing preserves the draft. Discard returns to the list without writing it. Pushing an evidence screen stays within the review and preserves the draft.
- Recurrence review saves the review decision and optional habit/task/event category. Apple Intelligence suggests a category locally; users select and save it explicitly. Creating or editing tasks, calendar events, or schedules requires its own explicit action.

Verify full-row taps, push and back navigation, bottom Save while scrolling, save and reopen, failed save, both discard choices, and draft retention across a sync refresh.
