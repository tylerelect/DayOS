# DayOS developer and deployment commands

Current installation (operator-confirmed, 2026-12-02): Debian 13 (trixie) DayOS LXC, private address `192.168.0.115`, HTTPS port `8000`, source `tylerelect/DayOS` on GitHub. Proxmox host administration is separate. Run Linux commands as root **inside the DayOS LXC**, not the Proxmox host. Never paste device tokens or private keys into chats, logs or commits.

## Backend and browser — in the Debian container console

For an existing installation, the normal update path is the operator's existing updater:

```bash
/usr/local/sbin/dayos-daily-update
```

Publish reviewed backend/web changes to GitHub `main` first. The script downloads that branch into a temporary directory, upgrades Debian packages, calls the downloaded `deploy/install-container.sh`, and removes the temporary source afterward. No checkout is required under `/root`; running `bash deploy/install-container.sh` there fails if the source is absent. The Go binary embeds the browser UI, so this one command updates both backend and web. It does not build or update Apple apps. The installer installs required packages, refreshes Go, runs Go tests/vet and source/binary `govulncheck`, validates TLS, replaces the executable and restarts the service. It preserves existing database, tokens and TLS files. A failed pre-install scan blocks executable replacement; it is not a guarantee of rollback after every possible failure.

### Existing daily schedule

The operator's `/etc/cron.d/dayos-daily-update` runs at 05:00 America/Detroit. No change or second cron job is needed. Inspect without modifying:

```bash
cat /etc/cron.d/dayos-daily-update
systemctl is-active cron
timedatectl show -p Timezone --value
journalctl -t dayos-daily-update -n 100 --no-pager
```

Cron invokes `/usr/local/sbin/dayos-daily-update`, whose nonblocking `flock` avoids overlapping scheduled runs. The separate `dayos-security.timer` reports security status; it is not the application updater. See [deployment reference](DEPLOYMENT.md) for the known script and recovery/verification details. Cron follows mutable `main`: only publish reviewed releases there.

### Install a specific reviewed commit (alternative, not an extra step)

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
  curl -fsSL --retry 3 --max-time 120 "https://codeload.github.com/tylerelect/DayOS/tar.gz/$commit" -o "$work/dayos.tar.gz"
  tar -xzf "$work/dayos.tar.gz" --strip-components=1 -C "$work"
  DAYOS_IP=192.168.0.115 bash "$work/deploy/install-container.sh"
)
```

For a fresh installation or a locally extracted source archive, follow [self-hosting](docs/SELF-HOSTING.md). Use `DAYOS_CREATE_LOCAL_CA=1` only for a new installation without a certificate, never as an update workaround. Back up data/configuration before any upgrade.

### Verify after either update

```bash
/opt/dayos-tools/go/bin/go version
/opt/dayos-tools/go/bin/go version -m /opt/dayos/dayos-server
systemctl is-active dayos.service
systemctl status dayos.service --no-pager
curl -fsS --cacert /root/dayos-pki/ca.crt https://192.168.0.115:8000/health
```

Expected health: `{"status":"ok"}`. The operator's December 2 update reported Go 1.27.4, passing Go tests, two clean vulnerability scans, valid TLS and healthy service. Binary metadata independently supplied by the operator showed `go1.27.4`. These are observations of that run, not proof that every future build or all dependencies are secure. The current source requires Go 1.27.4 or newer.

## Mac, iPhone and iPad — on the Mac

```sh
cd /Users/tyler/dev/code_git/DayOS/frontend
# Install XcodeGen once if needed: brew install xcodegen
xcodegen generate
open DayOS.xcodeproj
```

Choose **DayOS-macOS → My Mac** or **DayOS-iOS → connected iPhone/iPad**, select your existing signing team, and press Cmd+R. Enable Developer Mode when prompted. Update the existing app without deleting its workspace; preserve CA trust, device token and unsynced edits. The backend updater does not update native apps. See [native setup](frontend/README.md).

After native source or asset changes, regenerate the Xcode project for the user. Preserve the gitignored `frontend/Sources/LocalPairing.plist`; it is not restored by Git and must never be committed or printed. Personal builds containing it include the token. The current user requested to perform device testing personally; report unrun checks accurately.

## Development checks — on the Mac or supported development machine

```sh
cd /Users/tyler/dev/code_git/DayOS
bash tests/check.sh
bash tests/native_cache_smoke.sh
(cd backend && govulncheck ./...)
```

The full suite needs supported Go, Swift, Node, Python 3, OpenSSL and SQLite headers. Native cache/device tests require Apple SDKs. See [checks](docs/CHECKS.md), [current status](STATUS.md), and [security](docs/SECURITY.md). Do not bypass a failed vulnerability gate or label untested native behavior as verified.

## Web source maintenance

`backend/web/app.js` groups transport, recovery, planning, recurrence, calendar editors and import functions with section comments. `style.css` owns all button palette values; `data-button-theme` selects them. Appearance preferences are independent of authentication. Run `node tests/theme_web_test.cjs` and `python3 tests/planner_ui_smoke.py` for theme and icon regressions in addition to `bash tests/check.sh`. No formatter/runtime package is required.
