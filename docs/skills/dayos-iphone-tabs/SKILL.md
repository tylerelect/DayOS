---
name: dayos-iphone-tabs
description: Implement or review DayOS iPhone root navigation, the four bottom tabs, and the Academics and Projects switcher.
---

> **Current session override:** Read root `CLAUDE.md` first. Source edits and static text review only on a non-Mac host. Do not execute any tests, compilation, parsers, builds, installers, application code, provider calls or deployment commands. Historical command examples below are owner-run reference only. Linux is frozen.

# DayOS iPhone tab navigation

Use four bottom tabs on iPhone in this order:

1. **Home** with a house icon. Open the existing Today content under the Home name.
2. **Tasks** with the existing task list.
3. **Academics** or **Projects**, with an upper-right control for both choices. School mode selects Academics; Work and Personal select Projects. Preserve the tab identity and existing assets.
4. **Calendar** with the project's calendar icon.

Home places sync status at top left and Settings at top right. Settings opens separately. Modes are local preferences and do not filter records.

Use a native SwiftUI tab bar and keep each tab's navigation history independent. Present drill-downs as pushed screens. Follow the recurring activity navigation skill for drafts, Save, and discard confirmation. Leave regular-width iPad and macOS navigation to their existing split-view conventions unless the task explicitly includes them.

Keep Tasks, Inbox, and Overviews reachable from Home. Keep Conflicts, Recovery, and Recently Deleted reachable from Settings, and preserve any existing direct route to Recovery when sync requires it. Group links by context so Home does not become another all-sections menu. Preserve the existing screens, data, and sync behavior as the navigation changes.

Verify on iPhone that all four tabs stay visible, the work tab switches both ways with the correct icon and label, the upper-right control works with VoiceOver, and users can reach secondary destinations. Verify that returning to a tab restores its navigation state and that switching tabs cannot silently discard a dirty draft.
