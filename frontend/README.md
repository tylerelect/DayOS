> **Isolated DayOS evaluation copy.** Any server address/repository below is a non-production placeholder. Historical deployment details do not authorize installation or updates. Follow `CLAUDE.md`.

# Native frontend

The SwiftUI app runs on iPhone, iPad, and Mac. Xcode runs on the Mac and installs the iOS app on a connected device. The DayOS server must be running separately; see [backend setup](../backend/README.md).

## Install on iPhone or iPad

On the Mac, with current Xcode and XcodeGen installed:

```sh
cd /path/to/DayOS/frontend
xcodegen generate
open DayOS.xcodeproj
```

1. In Xcode, add your Apple Account under **Xcode → Settings → Accounts**.
2. Connect and unlock the device. Accept **Trust This Computer** if prompted.
3. Select the **DayOS-iOS** scheme and the connected device.
4. Select the app target → **Signing & Capabilities** → choose your team. Keep automatic signing enabled.
5. Press **Cmd+R**. Follow the device’s Developer Mode prompts, including its restart.

If XcodeGen is missing, install it once with `brew install xcodegen`. iOS and iPadOS 26 or later are required. The physical-device installation still needs acceptance testing.

## Trust the server and pair

Install the **public** `dayos-ca.cer` on each device and enable its trust under **Settings → General → About → Certificate Trust Settings**. Apple requires temporarily turning off Lockdown Mode to install a configuration profile; turn it back on afterward. Open DayOS → **Settings**, enter the server’s HTTPS address and a device token, and pair. Keep the CA private key and token private. [Certificate and pairing details](../docs/SELF-HOSTING.md#2-trust-the-https-certificate-and-pair-each-device)

## Run on Mac

Open the same Xcode project, select **DayOS-macOS → My Mac**, choose your signing team, and press **Cmd+R**. Trust the DayOS CA in Keychain Access and pair using the server address and token.

## Shared tests

```sh
cd /path/to/DayOS/frontend/Core
swift test
```

`project.yml` is the source for the generated Xcode project. SwiftData stores the local cache and pending edits; DayCore contains portable sync logic.

## Apple Reminders alerts

See [Apple Reminders setup](../docs/INTEGRATIONS.md#apple-reminders-021). Use one active writer (prefer Mac), and alerts-only mode on other Apple devices sharing your iCloud DayOS list. Reminders access is optional; existing local notifications remain the fallback.

## Local iPhone pairing

Personal iOS builds can bundle `Sources/LocalPairing.plist` with string keys `endpoint` and `token`. This file is gitignored and excluded from the Mac target. Regenerate the Xcode project after creating or removing it. On foreground activation, the app validates the HTTPS pairing and saves the token in Keychain, then runs its existing sync loop. Updates can replace the bundled token for the same server. Pairing to a different server still requires a separate workspace.

The token is extractable from personal app builds containing this file. Remove the file and regenerate before distributing a build. Trusted server certificates are still required.

The file is not in Git: preserve it when updating or replacing a checkout, and restore it privately from backup if missing. A device token was shared in conversation; treat it as exposed and rotate it only with explicit authorization for the live server. Do not print it in logs or commit it.

The existing server is `https://192.0.2.10:8000`. The LXC updater does not rebuild native apps. Rebuild with XcodeGen/Xcode after native changes; preserve the existing app, CA trust and pairing. See [DEV.md](../DEV.md) and [STATUS.md](../STATUS.md) for current build and device test requirements.
