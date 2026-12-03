---
name: dayos-iphone-tabs
description: Implement or review DayOS iPhone root navigation, the four bottom tabs, and the Academics and Projects switcher.
---

# DayOS iPhone tab navigation

Use four bottom tabs on iPhone in this order:

1. **Home** with a house icon. Open the existing Today content under the Home name.
2. **Academics** or **Projects**. Start on Academics and provide an upper-right control with both choices. Show the current section's label and icon in the tab and the switcher, using the existing book and folder assets. Keep the tab's identity stable when switching.
3. **Calendar** with the project's calendar icon. Open the existing calendar.
4. **Settings** with the project's cog asset. Open Settings as a tab root.

Use a native SwiftUI tab bar and keep each tab's navigation history independent. Present drill-downs as pushed screens. Follow the recurring activity navigation skill for drafts, Save, and discard confirmation. Leave regular-width iPad and macOS navigation to their existing split-view conventions unless the task explicitly includes them.

Keep Tasks, Inbox, and Overviews reachable from Home. Keep Conflicts, Recovery, and Recently Deleted reachable from Settings, and preserve any existing direct route to Recovery when sync requires it. Group links by context so Home does not become another all-sections menu. Preserve the existing screens, data, and sync behavior as the navigation changes.

Verify on iPhone that all four tabs stay visible, the second tab switches both ways with the correct icon and label, the upper-right control works with VoiceOver, and users can reach the secondary destinations. Verify that returning to a tab restores its navigation state and that switching tabs cannot silently discard a dirty draft.
