> **Isolated DayOS evaluation copy.** Any server address/repository below is a non-production placeholder. Historical deployment details do not authorize installation or updates. Follow `CLAUDE.md`.

# DayOS — private daily planning and self-hosting

A single-user, native Apple client and self-hosted Go synchronization server for your Proxmox the DayOS container. The backend stores authoritative data on SSD; the iPhone, iPad, and Mac keep durable local copies and generate AI output on-device. The same Go executable serves the optional responsive web UI.

**This is a working backend and a native-app source starter, not a fully tested production release or signed IPA/DMG.** The backend, web UI and shared Swift core passed local checks. Historical native builds do not establish that the current cumulative source compiles in Xcode; rebuild and test both native targets. Device permissions and local model behavior still require physical-device tests. Do not import your entire personal archive until the acceptance checklist passes on your devices.

## What is in this release

| Feature | State |
|---|---|
| Tasks, projects, notes, project linking, completion and due dates | Implemented in native client; web provides basic task/project editing |
| SQLite server persistence, incremental sync, version conflicts, retries | Implemented and tested |
| SwiftData local storage, offline outbox | Implemented; shared state tested, Apple persistence needs device test |
| Today view, calendar, inbox, projects, AI history, conflict comparison | Native source implemented; web equivalent served by LXC |
| Apple Intelligence | Native Foundation Models integration; compatible device and enabled model required |
| Higher-quality MLX generation | Mac uses a separate loopback-only MLX server; optional |
| Apple Calendar (Google/Outlook/iCloud) | Read-only EventKit import; optional 5-minute refresh while native app is active |
| Apple Mail | Experimental macOS Automation bridge; limited to recent recognizable Inbox/Sent folders, not an entire mailbox mirror |
| Screenshot OCR | Apple Vision on-device; select a photo or file, then Analyze locally in Inbox |
| ChatGPT | Import `conversations.json` or paste text as a manual source; no automatic account history access or MCP |
| TickTick | Optional read-only import through the official Open API, with explicit completion detection and conflict preservation. Optional user-approved task copies require write scope |
| Browser | Remembered HTTPS token optional (default on), durable edit journal where storage and Web Locks are supported; startup still needs network; no browser-based AI |

## 1. Put the backend on Proxmox

### Existing installation: routine update

For the operator’s current DayOS LXC (`192.0.2.10`), publish reviewed source to GitHub main, then run `/usr/local/sbin/dayos-daily-update` as root in the LXC. The same job runs at 05:00 America/Detroit; no cron changes needed. This rebuilds backend and embedded web, not native apps. See [DEV.md](../DEV.md) and [DEPLOYMENT.md](../DEPLOYMENT.md). The fresh-install examples below use documentation-only addresses and are not the normal update workflow.

### Install directly from the container console

Open the Debian container’s **Console** in Proxmox and sign in as root. From a trusted DayOS checkout or extracted source archive in the container, run:

```sh
DAYOS_IP=192.0.2.10 DAYOS_CREATE_LOCAL_CA=1 bash deploy/install-container.sh
```

Replace the example IPv4 address with the container’s private address. The script installs the required build and security tools inside the container, checks the backend, then enables the service after an HTTPS health check. It preserves the database, existing tokens, and TLS files. It does not require a direct SSH login.

`DAYOS_CREATE_LOCAL_CA=1` explicitly permits creating a dedicated local CA when no TLS files exist. Its private key stays in the container’s root-only `/root/dayos-pki` directory. For device pairing, copy only the public `dayos-ca.cer` certificate. To keep the CA key elsewhere, provision the signed server certificate and key as `/etc/dayos/server.crt` and `/etc/dayos/server.key`, supply its public CA with `DAYOS_CA_FILE`, and omit the local CA flag. If a certificate already exists, the installer requires its matching public CA and will not replace the certificate. Renew console-issued certificates with the same CA, or provision a renewed certificate and key before rerunning the console installer.

### Install from the Proxmox host

Start with a running Debian 13 container with a private IPv4 address and SSH access to the Proxmox host. Set `CTID` and `DAYOS_IP` in the Proxmox host shell, and set `DAYOS_HOST` in your Mac shell. Replace the examples below with your actual settings. The address `192.0.2.10` is for documentation only. The script does not change your RAM allocation, networking, cron jobs, or host firewall.

In the Proxmox host shell, set the target and create the non-login service account if it is missing:

```sh
export CTID=123 DAYOS_IP=192.0.2.10
pct exec "$CTID" -- id dayos >/dev/null 2>&1 || pct exec "$CTID" -- useradd --system --user-group --home-dir /var/lib/dayos --shell /usr/sbin/nologin dayos
pct exec "$CTID" -- install -d -m 750 -o dayos -g dayos /var/lib/dayos
```

From **Mac Terminal**, extract the archive and upload the backend source:

```sh
cd DayOS
export DAYOS_HOST=proxmox.example
# Only transfer the Linux backend and installer, not the Apple source or build caches.
tar -czf /tmp/dayos-server.tar.gz backend deploy
scp /tmp/dayos-server.tar.gz root@"$DAYOS_HOST":/root/
```

From the **Proxmox host shell** where you exported `CTID` and `DAYOS_IP`, run:

```sh
mkdir -p /root/DayOS
tar -xzf /root/dayos-server.tar.gz -C /root/DayOS
cd /root/DayOS
bash deploy/install-host.sh
```

The installer updates available Debian packages **inside the DayOS container**, installs build tools and scanners, verifies the latest stable upstream Go archive against its official checksum, runs tests/vet and live source/binary vulnerability scans, builds the executable, configures TLS and starts the non-root service. It preserves the existing database, tokens and CA. No host packages or CT resource/network/backup settings are modified. The compiler is a build tool, not a running runtime service. First install depends on internet speed and compilation; do not expect it to finish within a minute. The deployment stops if the live security scans fail; the local Linux test environment could not run those scans. See [security](SECURITY.md) and [DEV.md](../DEV.md).

Verify on Proxmox:

```sh
pct exec "$CTID" -- systemctl status dayos.service --no-pager
pct exec "$CTID" -- journalctl -u dayos.service -n 30 --no-pager
curl --cacert /root/dayos-pki/ca.crt "https://$DAYOS_IP:8000/health"
```

Expected health: `{"status":"ok"}`. If systemd reports a namespace/mount permission error, check that the DayOS container is unprivileged with nesting enabled. Do not simply disable the service hardening or turn it into a privileged LXC. Deployment on your actual Proxmox host has not been tested here.

## 2. Trust the HTTPS certificate and pair each device

**Never disable TLS certificate validation or expose port 8000 to the public internet.** The host installer creates a private CA in `/root/dayos-pki` on the Proxmox host. A fresh console-only install creates its own CA in that directory inside the container only if you opt in. Keep the CA key on the machine that generated it and out of the source archive. Protect that key and the server backups; a trusted CA can issue certificates, so install it only on your own devices and remove its trust if you no longer use it. The public CA certificate is safe to transfer over an authenticated channel.

From your Mac:

```sh
scp root@"$DAYOS_HOST":/root/dayos-pki/dayos-ca.cer ~/Downloads/dayos-ca.cer
sudo security add-trusted-cert -d -r trustRoot -p ssl \
  -k /Library/Keychains/System.keychain ~/Downloads/dayos-ca.cer
```

For iPhone/iPad, AirDrop **only** `dayos-ca.cer` to each device. Install the certificate profile under Settings, then enable full trust in Settings → General → About → Certificate Trust Settings. Apple instructions: https://support.apple.com/en-us/102390. Check Safari can open your container’s HTTPS address on port 8000 without a certificate warning. Do not accept a certificate warning as the normal workflow.

Read the first device token privately on Proxmox:

```sh
pct exec "$CTID" -- cat /etc/dayos/tokens
```

To create a separate token for each additional device:

```sh
cd /root/DayOS
bash deploy/add-device-token.sh
```

This restarts the server to load the new token. All tokens grant access to the same single-user workspace. To revoke a token, securely remove only its line from `/etc/dayos/tokens` inside the container and restart `dayos.service`. Never paste a device token or a provider access token into a chat. The Apple app stores the token in Keychain; the web app optionally remembers it in HTTPS origin-local storage (default on); logout clears local token storage, not server-side authorization.

If remote access fails, verify the existing Tailscale installation on the Proxmox host advertises an approved route to the container’s subnet, the client accepts subnet routes, and firewall rules permit trusted devices to reach TCP 8000. The LXC is not automatically exposed through Tailscale merely because the host is connected. Restrict access to your own LAN/tailnet devices; use Proxmox firewall rules or an existing network firewall. Do not port-forward on your router.

Certificate renewal (host):

```sh
cd /root/DayOS
bash deploy/renew-cert.sh
```

This renews only when needed (under 30 days remaining). Leaf certificates last 365 days. The CA persists; you do not need to reinstall it when a leaf is renewed. You can schedule this command monthly using root cron after confirming the script works. Back up the CA key securely outside the LXC, separately from container backups.

## 3. Put the native frontend on your Mac

Minimum Apple OS versions: iOS/iPadOS 26 and macOS 26; Xcode with Swift 6.2 or newer (latest stable is recommended). Apple Intelligence additionally requires supported hardware, model download and enabled settings. An unsupported iPhone can still browse the synchronized data if it can install the app.

From Mac Terminal:

```sh
cd DayOS/frontend
brew install xcodegen
xcodegen generate
open DayOS.xcodeproj
```

There are two targets/schemes, `DayOS-macOS` and `DayOS-iOS`. Both use the same SwiftUI source and shared `DayCore` Swift package. The iOS target runs on iPhone and iPad. In Xcode:

1. Choose `DayOS-macOS` → My Mac. Choose your signing team under Signing & Capabilities (change bundle identifier if it is already taken).
2. Build and run with ⌘R. Verify the signed app launches and opens its local workspace before importing real data.
3. Select `DayOS-iOS` and an iPhone simulator to check layout and manual tasks. Use a connected physical iPhone/iPad and your Apple development team for installation and Apple Intelligence tests. You may need Developer Mode and to trust your development certificate. Free Personal Team signing may need renewal, typically weekly; paid developer signing has different provisioning rules. No App Store publishing is configured.
4. Open Settings in DayOS, enter your container’s HTTPS address on port 8000 and that device’s token, then Pair / update token.
5. Create a task, observe it on another device, disconnect one device, edit there, then reconnect. Resolve any conflict from the Conflicts tab.

The Mac target is hardened-runtime enabled but deliberately not App Sandbox-enabled so it can run the Apple Mail Automation bridge; macOS must still grant Automation access. If you don't want that trade-off, disable Mail capture or remove its integration and enable sandbox networking/calendar permissions before distributing. This starter is for your own devices, not the Mac App Store.

## 4. Web frontend

The Go executable serves the web UI from the same HTTPS origin as the API. Replace the example address with your container’s actual address:

```text
https://192.0.2.10:8000/
```

Enter a separate device token in Safari/another browser. It can show AI overviews produced on your Apple devices, display calendar, projects, sources and tasks, and resolve conflicts. It does not run Apple Intelligence. On HTTPS, a remembered session can reopen its last saved workspace offline and queue edits locally; the browser authenticates with the server before using that snapshot whenever the server is reachable. The native app remains the main frontend.

## 5. Connect sources and generate overviews

See [Integrations and local AI](INTEGRATIONS.md) for Google/Outlook via EventKit, Mail, screenshots, ChatGPT, MLX, Apple Intelligence and TickTick.

## 6. Maintenance

See [Operations](OPERATIONS.md) for backups, restore, database health and updates.

## 7. Development

See the [repository README](../README.md), [architecture](ARCHITECTURE.md), [API](API.md), and [checks](CHECKS.md) for file layout and acceptance tests.
