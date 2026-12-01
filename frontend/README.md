# Native frontend

One SwiftUI codebase for macOS, iPhone and iPad. Use the current stable Xcode with Swift 6.2+ and OS 26 SDKs. See [self-hosting](../docs/SELF-HOSTING.md#3-put-the-native-frontend-on-your-mac) for signing, trust and pairing.

```sh
# In frontend/
xcodegen generate
open DayOS.xcodeproj
cd Core && swift test
```

`project.yml` is the canonical XcodeGen configuration. Do not commit generated Xcode project files. `DayOS-iOS` targets iPhone and iPad; `DayOS-macOS` targets Mac. SwiftData caches records, cursor, pending mutations and conflicts. `DayCore` contains portable Swift value types and sync-state tests. Apple-only code must be built in Xcode; Linux parsing does not prove it compiles against Apple SDKs.

- `Sources/Data`: `AppStore`, `LocalCache`, `APIClient`, `Keychain`.
- `Sources/Features`: adaptive navigation, Today, lists, editors, conflict resolution, settings.
- `Sources/Intelligence`: local Apple Foundation Models and Mac-only loopback MLX.
- `Sources/Integrations`: EventKit calendar, macOS Mail Automation, Vision OCR, ChatGPT JSON import.

Read [API](../docs/API.md), [architecture](../docs/ARCHITECTURE.md), [Swift skill guidance](../docs/skills/SWIFT.md) and [checks](../docs/CHECKS.md) before changing synchronization or adding a capability.
