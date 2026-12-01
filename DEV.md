# DayOS quick commands

## iPhone and iPad — on the Mac

```sh
cd /Users/tyler/dev/code-git/DayOS/frontend
# Install XcodeGen once if needed: brew install xcodegen
xcodegen generate
open DayOS.xcodeproj
```

In Xcode choose **DayOS-iOS**, select your connected iPhone or iPad, set your team under **Signing & Capabilities**, then press **Cmd+R**. Enable Developer Mode on the device when prompted. The device needs the trusted DayOS CA and a device token to connect. [iPhone setup](frontend/README.md)

## Backend and browser — in the Debian container console

Open the container console as root. Download a reviewed GitHub commit, then run its installer. Replace both examples:

```sh
work=$(mktemp -d)
curl -fsSL https://codeload.github.com/tylerelect/DayOS/tar.gz/REPLACE_WITH_COMMIT -o "$work/dayos.tar.gz"
tar -xzf "$work/dayos.tar.gz" --strip-components=1 -C "$work"
DAYOS_IP=192.0.2.10 bash "$work/deploy/install-container.sh"
```

Use the container’s actual private address. For a **new installation with no existing TLS certificate**, add `DAYOS_CREATE_LOCAL_CA=1` before `bash`. The installer preserves existing data, tokens, and certificates. It installs build tools in the container, runs tests and vulnerability scans, and restarts the service. The browser UI is embedded in the backend, so updating it requires this rebuild. [Backend setup](backend/README.md)

## Checks — on the Mac

```sh
cd /Users/tyler/dev/code-git/DayOS
bash tests/check.sh
bash tests/native_cache_smoke.sh
```

The full suite needs Go, Swift, Node, Python 3, OpenSSL, and SQLite headers. See [checks](docs/CHECKS.md) for physical-device and integration acceptance.
