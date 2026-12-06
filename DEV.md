> **Isolated DayOS evaluation copy.** Any server address/repository below is a non-production placeholder. Historical deployment details do not authorize installation or updates. Follow `CLAUDE.md`.

# DayOS development, testing and deployment

Use this guide from the root of the DayOS source checkout. Commands in separate blocks are independent unless stated otherwise.

## 1. Quick command reference

| Goal | Machine | Command (from repository root) |
| --- | --- | --- |
| Required build/type checks | Mac or Linux | `./test` |
| Broader available tests | Mac or Linux | `./all_test` |
| Go unit tests | Mac or Linux | `(cd backend && go test ./...)` |
| Swift core unit tests | Mac or Linux with Swift | `(cd frontend/Core && swift test)` |
| Linux Rust check | Ubuntu desktop | `(cd frontend/linux && cargo check)` |
| Linux Rust unit tests | Ubuntu desktop | `(cd frontend/linux && cargo test)` |
| Linux release build | Ubuntu desktop | `(cd frontend/linux && cargo build --release)` |
| Run Linux desktop | Ubuntu desktop | `(cd frontend/linux && cargo run --release)` |
| Linux desktop installation | Ubuntu desktop | `(cd frontend/linux && ./install-user.sh)` |
| Open Apple project | Mac | `(cd frontend && xcodegen generate && open DayOS.xcodeproj)` |
| Update deployed server and web UI | DayOS LXC console | `/usr/local/sbin/dayos-daily-update` |

Do not run the server updater just to build or test a desktop client. The server, Apple apps and Linux app are separate build targets.

## 2. Development requirements

- Shared checks: Go 1.27.4 or newer, Node.js, and SQLite development headers with a C compiler (Go uses cgo). The full suite also needs Python 3, OpenSSL and the Swift toolchain.
- macOS: current Xcode, Xcode command-line tools, XcodeGen (`brew install xcodegen` if missing), rsync. Apple targets require OS 26 or later.
- Ubuntu desktop: stable Rust/Cargo, GTK4 and SSL development libraries (see section 4). The intended Linux target is Ubuntu 24.04 LTS or newer.
- Optional: Playwright and a local Chromium-compatible browser, `govulncheck`, Maestro on a dedicated synthetic iOS simulator.

## 3. Build and run on Mac, iPhone and iPad

```sh
cd /path/to/DayOS/frontend
xcodegen generate
open DayOS.xcodeproj
```

Choose **DayOS-macOS → My Mac** or **DayOS-iOS → connected iPhone/iPad**, select your existing signing team, then choose the build configuration below. Enable Developer Mode when prompted. Update the existing app without deleting its workspace; preserve CA trust, device token and unsynced edits. The backend updater does not update native apps. See [native setup](frontend/README.md).

### iOS Release and Developer (Debug) builds

The shared **DayOS-iOS** scheme runs **Release** by default. Xcode builds changed source and reuses valid incremental products; it does not just relaunch an old app. Regenerate after adding or removing source files so the project includes them:

```sh
cd /path/to/DayOS/frontend
xcodegen generate
open DayOS.xcodeproj
```

For a **Release** build or install, select **DayOS-iOS → connected iPhone/iPad**, confirm the app target’s **Signing & Capabilities → Team** is your Apple development team, then press **Cmd+B** to build or **Cmd+R** to build and install. Release is optimized and matches the shared scheme default. Terminal build:

```sh
xcodebuild -project DayOS.xcodeproj -scheme DayOS-iOS -destination 'id=YOUR_DEVICE_UDID' -configuration Release DEVELOPMENT_TEAM=YOUR_TEAM_ID build
```

For a **Developer (Debug)** build or install, open **Product → Scheme → Edit Scheme → Run → Build Configuration**, choose **Debug**, confirm the same signing team, then press **Cmd+B** to build or **Cmd+R** to build and install. Debug enables development diagnostics and disables Release optimization. Terminal build:

```sh
xcodebuild -project DayOS.xcodeproj -scheme DayOS-iOS -destination 'id=YOUR_DEVICE_UDID' -configuration Debug DEVELOPMENT_TEAM=YOUR_TEAM_ID build
```

Terminal commands build only; use Xcode’s **Cmd+R** with the matching Run configuration to install and launch on the selected device. Keep team IDs out of shared source when they are private to one developer. Personal builds containing `Sources/LocalPairing.plist` contain its token; never distribute them. Preserve the file during project generation.

### First-time macOS Xcode build and run

The generated project defines the `DayOS-macOS` application target and scheme with a macOS 26 deployment target. On a Mac with current Xcode and XcodeGen:

```sh
cd /path/to/DayOS/frontend
xcodegen generate
open DayOS.xcodeproj
```

In Xcode, choose the **DayOS-macOS** scheme and **My Mac** as the run destination. In the app target’s **Signing & Capabilities**, select your existing Apple development team, then press **Cmd+R**. If macOS asks for Automation access for the optional Mail integration, approve it only if you intend to use that integration. On first launch, trust the DayOS CA in Keychain Access and pair in **Settings** with the private server address and device token. The generated project’s macOS scheme uses the **Release** run configuration; do not add credentials or `LocalPairing.plist` to the Mac target.

After native source or asset changes, regenerate the Xcode project for the user. Preserve the gitignored `frontend/Sources/LocalPairing.plist`; it is not restored by Git and must never be committed or printed. Personal builds containing it include the token. The current user requested to perform device testing personally; report unrun checks accurately.

## 4. Build, test and install on Ubuntu/Linux

Run these commands on the **Linux desktop** as your regular user. Use `sudo` only for system package installation. Do not install desktop dependencies on the production LXC or Proxmox host just to build this app.

### 4.1 Install dependencies (once)

```bash
sudo apt update
sudo apt install build-essential pkg-config libgtk-4-dev libssl-dev librsvg2-common python3 tesseract-ocr tesseract-ocr-eng coreutils util-linux
```

Install stable Rust using the [official instructions](https://www.rust-lang.org/tools/install), then open a new terminal or load `$HOME/.cargo/env` if the installer instructs you to. Check prerequisites:

```bash
rustc --version
cargo --version
pkg-config --modversion gtk4
```

### 4.2 Build and run

From the root of your extracted DayOS source checkout on Ubuntu:

```bash
cd frontend/linux
cargo check
cargo test
cargo build --release
./target/release/dayos-linux
```

Alternatively, use `cargo run --release` to build and launch in one step. The source may not include a Cargo.lock yet; Cargo generates it when dependency resolution succeeds. Review it before distributing binaries.

### 4.3 Install and update the desktop launcher

From `frontend/linux/` after a successful release build:

```bash
./install-user.sh
```

Launch from the Ubuntu application menu or run `~/.local/bin/dayos-linux`. After source updates, repeat `cargo build --release` and `./install-user.sh`. The installer is per-user and does not update the server or alter GNOME settings.

### 4.4 Pair with the server

Trust the public DayOS CA using the Linux system trust store. Open Settings → Server connection in the Linux app and enter the HTTPS server URL (`https://192.0.2.10:8000` for the existing installation) and your device token. Tokens are entered each session in this revision. Never disable TLS verification. The desktop app has a durable local edit queue; preserve its private data directory. Apple Calendar/Reminders operations still require an authorized Apple device.

### 4.5 Linux-only checks

From `frontend/linux/`:

```bash
cargo fmt --check
cargo check
cargo test
cargo clippy --all-targets
python3 tests/check_assets.py
```

A successful Cargo test does not establish live server compatibility or correct GTK interactions. Use a disposable HTTPS workspace for manual tests: create, edit, schedule, complete, delete/restore, permanent deletion Undo, offline replay, stale conflicts, recovery, cleanup, invalid token, and untrusted certificate. Check Wayland/Xorg, themes, keyboard navigation and high DPI. See [Linux README](frontend/linux/README.md) for scope and limitations.

## 5. Automated tests

### 5.1 Root scripts

From the repository root:

```bash
./test       # Required build/type checks for the current host
./all_test   # Required checks followed by available broader tests
```

Both scripts stop on a failed required step. `all_test` cannot reach its later checks if `test` fails. `test` generates temporary sanitized Apple builds on Mac, or a temporary Rust check on Linux; neither installs a desktop app. Neither deploys to the production server.

### 5.2 Platform coverage

| Check | `test` on Mac | `all_test` on Mac | `test` on Linux | `all_test` on Linux |
| --- | --- | --- | --- | --- |
| Go build / JavaScript syntax | Yes | Yes | Yes | Yes |
| macOS / iOS SDK builds | Yes | Yes | No | No |
| Go unit, race, portable protocol checks | No | Yes | No | Yes |
| Swift core unit and portable client checks | No | Yes, with Swift | No | Yes, with Swift |
| Linux Rust compilation (`cargo check`) | No | No | Yes | Yes |
| Linux Rust unit tests | No | No | No | Yes |
| Linux asset checks | No | Yes | No | Yes |
| Apple native cache smoke tests | No | Yes | No | No |
| Playwright / vulnerability scan | No | Conditional | No | Conditional |
| Maestro | No | Opt-in | No | Requires Apple simulator; run on Mac |
| GTK interaction / real Apple provider tests | No | Manual | No | Manual |

**Important:** Go unit tests, Go vet/race, JavaScript and process-level API checks run even if Swift is unavailable. Only Swift-specific checks are skipped. The script does not automatically test the Linux client on Mac.

### 5.3 Individual suites (from repository root)

```bash
(cd backend && go test -count=1 ./...)
(cd backend && go vet ./...)
(cd backend && go test -race -count=1 ./...)
(cd frontend/Core && swift test)
```

On Ubuntu:

```bash
(cd frontend/linux && cargo test)
```

Portable combined suite (requires Go, Node, Python, OpenSSL and SQLite headers; Swift checks run when Swift is installed):

```bash
bash tests/check.sh
```

### 5.4 Browser testing

Install Playwright and its browser once on your development machine:

```bash
python3 -m venv ~/.dayos-test-env
source ~/.dayos-test-env/bin/activate
python -m pip install playwright
python -m playwright install chromium
export DAYOS_TEST_PYTHON="$VIRTUAL_ENV/bin/python"
export DAYOS_ALLOW_MAC_BROWSER_TESTS=1 # required on macOS to explicitly allow Chromium launch
go install golang.org/x/vuln/cmd/govulncheck@latest
export PATH="$PATH:$(go env GOPATH)/bin"
./all_test
```

The test runner automatically discovers Playwright-managed Chromium, then system Chrome/Chromium. `CHROMIUM` is an optional explicit executable override; an invalid override fails rather than silently skipping. On macOS all browser launches, including explicit executable overrides, require `DAYOS_ALLOW_MAC_BROWSER_TESTS=1`. The browser-driver unit test does not launch a browser. On Linux, install browser dependencies if needed with `python -m playwright install --with-deps chromium`. Browser binaries and the vulnerability scanner may require network access at installation time.

For a new terminal, reactivate the environment and set `DAYOS_TEST_PYTHON` and `PATH` again. Run individual browser tests with the same Python interpreter (e.g. `"$DAYOS_TEST_PYTHON" tests/planner_ui_smoke.py`).

### 5.5 Maestro and real-device tests

Follow [MAESTRO_TESTING.md](MAESTRO_TESTING.md). On Mac, prepare a dedicated synthetic iOS simulator, build and install the updated app and EventKit fixture, and use its actual UDID:

```bash
DAYOS_MAESTRO_SYNTHETIC=1 DAYOS_MAESTRO_DEVICE=YOUR_SIMULATOR_UDID ./all_test
```

Physical-device and real-provider acceptance remain separate. Never exercise destructive Apple synchronization against personal data during automated tests. An SDK build or portable unit test does not validate EventKit runtime behavior.

### 5.6 Interpreting results

- `Required checks passed.` means the host-specific required build checks succeeded.
- `SKIP` means a check was not run. It is not a passing test.
- The generic Xcode destination missing OS metadata warning is not itself a failure. Look for actual `error:` diagnostics or `BUILD FAILED`.
- A Mac test run alone cannot certify Ubuntu compatibility. Run the Linux checks on Ubuntu and exercise a disposable backend before releasing the Linux client.
- Keep actual verification results in [FINAL_AUDIT.md](FINAL_AUDIT.md). See [checks](docs/CHECKS.md), [status](STATUS.md) and [security](docs/SECURITY.md).

## 6. Web source maintenance

`backend/web/app.js` groups transport, recovery, planning, recurrence, calendar editors and import functions with section comments. `style.css` owns all button palette values; `data-button-theme` selects them. Appearance preferences are independent of authentication. Run `node tests/theme_web_test.cjs` and `python3 tests/planner_ui_smoke.py` for theme and icon regressions in addition to `bash tests/check.sh`. No formatter/runtime package is required.

## 7. Background test runs

Run a test from the repository root with `python3 tests/run_background.py COMMAND [ARG ...]`. The runner copies itself to a new temporary directory, starts the command in the background, and prints the worker PID, log path, and exit-status path. For example:

```bash
CHROMIUM='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' \
  python3 tests/run_background.py /path/to/venv/bin/python tests/planner_ui_smoke.py
```

Read the printed log and `exit-status` file to check the result. To interrupt that run, send `kill -TERM PID` to its printed worker PID; the worker requests a normal interruption of its test so its cleanup handlers can close the browser and test server. Browser tests close their own Playwright browser on success and failure. Other test commands must clean up subprocesses they start; the runner does not terminate unrelated Chrome windows, simulators, or system services. An uncatchable kill, operating-system crash, or browser crash can still prevent graceful cleanup and trigger a system crash notification.

## 8. Production backend and website deployment

Current installation (operator-confirmed, 2026-12-02): Debian 13 (trixie) DayOS LXC, private address `192.0.2.10`, HTTPS port `8000`, source `example-owner/DayOS` on GitHub. Proxmox host administration is separate. Run Linux commands as root **inside the DayOS LXC**, not the Proxmox host. Never paste device tokens or private keys into chats, logs or commits.

### 8.1 Update in the Debian container console

For an existing installation, the normal update path is the operator's existing updater:

```bash
/usr/local/sbin/dayos-daily-update
```

Publish reviewed backend/web changes to GitHub `main` first. The script downloads that branch into a temporary directory, upgrades Debian packages, calls the downloaded `deploy/install-container.sh`, and removes the temporary source afterward. No checkout is required under `/root`; running `bash deploy/install-container.sh` there fails if the source is absent. The Go binary embeds the browser UI, so this one command updates both backend and web. It does not build or update Apple apps. The installer installs required packages, refreshes Go, runs Go tests/vet and source/binary `govulncheck`, validates TLS, replaces the executable and restarts the service. It preserves existing database, tokens and TLS files. A failed pre-install scan blocks executable replacement; it is not a guarantee of rollback after every possible failure.

### 8.2 Existing daily schedule

The operator's `/etc/cron.d/dayos-daily-update` runs at 05:00 America/Detroit. No change or second cron job is needed. Inspect without modifying:

```bash
cat /etc/cron.d/dayos-daily-update
systemctl is-active cron
timedatectl show -p Timezone --value
journalctl -t dayos-daily-update -n 100 --no-pager
```

Cron invokes `/usr/local/sbin/dayos-daily-update`, whose nonblocking `flock` avoids overlapping scheduled runs. The separate `dayos-security.timer` reports security status; it is not the application updater. See [deployment reference](DEPLOYMENT.md) for the known script and recovery/verification details. Cron follows mutable `main`: only publish reviewed releases there.

### 8.3 Install a specific reviewed commit (alternative, not an extra step)

Do not run during an automatic update. The next 05:00 job would replace a pinned version with `main`; manage that schedule explicitly if you need to remain pinned.

```bash
(
  set -euo pipefail
  commit=REPLACE_WITH_FULL_COMMIT_SHA
  [[ $commit =~ ^[0-9a-fA-F]{40}$ ]] || { echo 'Supply a reviewed 40-character commit SHA' >&2; exit 1; }
  exec 9>/run/lock/dayos-daily-update.lock
  flock -n 9 || { echo 'Another update is running' >&2; exit 1; }
  work=$(mktemp -d)
  trap 'rm -rf -- "$work"' EXIT
  curl -fsSL --retry 3 --max-time 120 "https://example.invalid/DayOS/tar.gz/$commit" -o "$work/dayos.tar.gz"
  tar -xzf "$work/dayos.tar.gz" --strip-components=1 -C "$work"
  DAYOS_IP=192.0.2.10 bash "$work/deploy/install-container.sh"
)
```

For a fresh installation or a locally extracted source archive, follow [self-hosting](docs/SELF-HOSTING.md). Use `DAYOS_CREATE_LOCAL_CA=1` only for a new installation without a certificate, never as an update workaround. Back up data/configuration before any upgrade.

### 8.4 Verify after either update

```bash
/opt/dayos-tools/go/bin/go version
/opt/dayos-tools/go/bin/go version -m /opt/dayos/dayos-server
systemctl is-active dayos.service
systemctl status dayos.service --no-pager
curl -fsS --cacert /root/dayos-pki/ca.crt https://192.0.2.10:8000/health
```

Expected health: `{"status":"ok"}`. The operator's December 2 update reported Go 1.27.4, passing Go tests, two clean vulnerability scans, valid TLS and healthy service. Binary metadata independently supplied by the operator showed `go1.27.4`. These are observations of that run, not proof that every future build or all dependencies are secure. The current source requires Go 1.27.4 or newer.

## Project workload planning development

See [PROJECT_PLANNING_RELEASE.md](PROJECT_PLANNING_RELEASE.md) and [project planning skill](docs/skills/dayos-project-planning/SKILL.md). `bash tests/check.sh` includes portable workload checks. Run `python3 tests/project_plan_browser_smoke.py` with local Chromium and the repository Go toolchain; run `cd frontend/linux && cargo test && cargo check` on a GTK4 development system. The existing Xcode generation, build and installation steps remain unchanged. Import the CCNA TSV manually via Projects; no production data is seeded by this release.

### Follow-up acceptance

See [PROJECT_PLANNING_FOLLOWUP.md](PROJECT_PLANNING_FOLLOWUP.md). Run `maestro test tests/maestro/postpone-actions.yaml` on a synthetic simulator workspace; also test opening the sheet by tapping a real DayOS notification. Browser image recognition uses the bundled same-origin OCR assets (see UI_OCR_RELEASE.md); the paste-to-section converter also works without OCR.

### Project planning completion update

See [PROJECT_PLANNING_COMPLETION.md](PROJECT_PLANNING_COMPLETION.md). Linux screenshot OCR uses system Tesseract on the desktop only. Browser screenshot OCR is bundled from pinned same-origin assets; rerun `bash deploy/prepare-web-ocr.sh` only when intentionally refreshing those assets, then rebuild the embedded web backend. Run the portable suite plus the Apple and Linux native build checks and browser smoke on equipped hosts. Test booking approval, rejected overlapping bookings, daily history corrections, and screenshot merge on synthetic data.
