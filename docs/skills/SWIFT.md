# Swift agent skill guide

The original implementation consulted the following community-maintained instructions in the [Swift Agent Skills directory](https://github.com/twostraws/Swift-Agent-Skills). These are links to upstream source skills, not copied upstream files or app dependencies. Review licenses and instructions before installing. For implementation work, fetch the applicable SKILL.md and relevant references, and reconcile against the actual Xcode and target OS versions.

| Skill | Repository path and application |
|---|---|
| [SwiftUI Pro](https://github.com/twostraws/SwiftUI-Agent-Skill) | `swiftui-pro/SKILL.md`; data, navigation, accessibility, layout; prefer NavigationSplitView, @Observable, stable IDs, private @State |
| [SwiftData Pro](https://github.com/twostraws/SwiftData-Agent-Skill) | `swiftdata-pro/SKILL.md`; core rules; explicit save, stable unique keys, no crossing actor boundaries with ModelContext or @Model, no CloudKit |
| [Swift Concurrency Pro](https://github.com/twostraws/Swift-Concurrency-Agent-Skill) | `swift-concurrency-pro/SKILL.md`; actors, cancellation, structured tasks; Swift 6 strict checking, Sendable values, don't assume state after await |
| [Swift Testing Pro](https://github.com/twostraws/Swift-Testing-Agent-Skill) | `swift-testing-pro/SKILL.md`; core rules and async tests; @Test, #expect, #require, independent tests |
| [App Intents](https://github.com/n0an/App-Intents-Agent-Skill) | `app-intents/SKILL.md`; future Siri, Shortcuts and capture actions; not implemented in 0.1 |
| [Background Execution](https://github.com/n0an/Background-Execution-Agent-Skill) | Opt-in iOS/iPadOS app refresh, scheduling, cancellation and device checks |
| [Swift Security Expert](https://github.com/ivan-magda/swift-security-skill) | Review before changes to credentials, networking or permissions |

Keep iOS/iPadOS/macOS 26 targets unless the user requests otherwise. A skill may describe APIs newer than the project's minimum SDK; check availability and compiler version. Prefer Apple frameworks over third-party dependencies unless justified. Don't use `@unchecked Sendable` or weaken TLS to silence errors. Use Swift Testing for portable unit tests; Apple UI tests require Xcode/XCTest. Do not equate Linux parsing with an Apple SDK build.
