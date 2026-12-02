# Security review and maintenance

Review date: 2026-11-30. Scope: DayOS application source, inbound API, local Apple Mail bridge, outbound TickTick OAuth/API, local MLX, file imports, embedded browser UI, data stores and deployment. This is a targeted source review and regression suite, not a formal penetration test or a claim that no vulnerabilities exist. Proxmox, Apple Mail itself, Apple frameworks and the installed provider clients were not available for live testing. No personal data or credentials were used.

## Findings and controls

| Risk | Implemented control / finding | Residual limitation |
|---|---|---|
| Old Go standard library / vulnerable TLS and HTTP parsers | Previous source build used Go 1.23.2; this is outside upstream's two-supported-release policy. Install current stable Go using official metadata and verified SHA256; scan source and binary with govulncheck before deployment. | Live Go advisory scan unavailable in the offline build sandbox; deployment is gated on real scans. New patches require rebuilding the executable. |
| OS/C SQLite CVEs | Update container packages during deploy, use dynamic system SQLite, Debian unattended security updates and daily debsecan report. | Scanner covers known advisories, including unfixed issues, not all zero-days; review held packages. Restart server after library updates to load patched libraries. Host and Apple OS patching are separate. |
| Mail HTML, tracking pixels, malicious attachments | Bridge uses fixed read-only JXA, no interpolation of message text into commands; stores bounded plain text only, not HTML rendering or attachment downloads. Browser renders textContent; restrictive CSP prevents cross-origin resources. | Apple Mail itself can fetch remote content; configure Mail privacy/remote content settings. Apple Mail parser, JXA and permission flow need live testing. Mac app is hardened but not App Sandboxed for automation; permission applies to all configured accounts. Do not import restricted accounts. |
| Indirect prompt injection via email, tasks, calendar, screenshots or chat imports | Treat imported content as untrusted; model instructions explicitly distinguish evidence from commands; no model tools, URL browsing, shell, mail sending or provider mutations; suggestions require user approval. | Prompt injection can still produce misleading summaries or suggestions. Human review is required; never treat a generated deadline or URL as authoritative. |
| SSRF, credential leakage via redirects/proxies | Server outbound API fixed to official TickTick endpoints, strict project-ID validation, no follow-redirect or environment proxy, bounded responses and timeout. OAuth helper uses fixed HTTPS token destination and loopback state-protected callback. MLX endpoint fixed to loopback, redirects refused and proxy disabled. | DNS and platform trust stores remain trusted; no network egress firewall is installed automatically. MLX has no authentication; only start trusted helper on loopback. Do not expose it publicly or install unreviewed model code. |
| SQL/command injection | SQLite parameter binding; no user-supplied shell commands or dynamic Mail script. Host install commands use fixed validated paths. | cgo and SQLite are native code; keep them patched. Root install scripts must only be run from trusted reviewed source. |
| XSS, clickjacking, CSRF | DOM textContent, no third-party JS/assets, CSP default deny, frame denial, cross-origin API rejection, bearer header auth, no cookies, device token stored in browser-local storage on HTTPS until disconnect. JSON escaping and restrictive content types. | Browser DOM interaction test blocked in local environment. Same-origin scripts and extensions with site access can read the saved token. Use a trusted browser profile. |
| Broken access control, leaked credentials | Every API route requires a token; random per-device tokens, Keychain, protected server files, no TLS bypass. HTTPS required outside loopback. | All tokens are full access to this single-user workspace; no per-source access policy. Device/server compromise exposes records. Do not publish port 8000; constrain Tailscale/LAN access. A private root CA key must remain protected. |
| Denial of service / memory exhaustion | Inbound JSON body/header/time limits and API concurrency cap; paged responses with byte budget; provider header/body/project/record/time bounds; capped Mail output and batches; screenshot compressed input and decoded pixel caps; MLX response cap; ChatGPT import cap and cycle detection. | Mail scripting may block on Apple events, and clients still load workspace text into memory. Large import/decoder stress tests and disk quotas/retention are still needed. Authenticated user can fill storage; monitor disk. Network-level floods need firewall limits. |
| Replay, corruption and stale overwrite | Transactional receipts, durable SQLite WAL/FULL commits, stable mutation IDs, revision and history checks, conflict preservation. Legacy sync requests fail closed. | Keep tested backups. The history can detect a rollback but cannot recover versions absent from every surviving copy. No automatic receipt, tombstone, or checkpoint pruning. |
| Supply-chain compromise | Minimal Go dependencies (standard library + system SQLite), official Go archive checksum, Go module checksum database for scanner, signed Debian repositories; no automatic arbitrary code or model updates. | Official upstreams and host trust remain in the trusted computing base. SHA256 from official HTTPS metadata is not an independent signature. Review agent skills, MLX packages and model source before installing. |

## External connections

- LXC application: HTTPS to `api.ticktick.com` only when TickTick is configured. The completion check uses the official read-only task filter and sends only the already imported project IDs and completion status filter. Optional copy publishing sends the reviewed task title and body only to the selected TickTick list on an explicit user action. It requires server opt-in and a token with write scope. No generic URL-fetch route. No email or calendar provider credentials on LXC for Apple-mediated imports. Browser uses same-origin HTTPS only.
- Mac OAuth helper: browser opens official TickTick authorization; token exchange goes to `ticktick.com` HTTPS; callback bound to `127.0.0.1:8765`. Token kept in a private file until securely moved.
- Apple clients: configured trusted DayOS HTTPS origin, local Foundation Models, Apple Calendar/Mail through OS permissions. Mac optional MLX at `127.0.0.1:8080`. Imported email links are never fetched by DayOS.
- Maintenance: configured signed Debian repositories and security tracker, Go release metadata/download host, Go module proxy/checksum and vulnerability databases. No workspace content or OAuth tokens are part of the checks. Scanner services can receive version/module/query metadata and normal connection metadata.

## Update and scan

Installer `deploy/install-host.sh` upgrades available Debian packages without automatic removal, reports remaining/held packages, installs latest stable Go and scanner, then runs `go test`, `go vet`, source `govulncheck` and binary `govulncheck` before replacing the server. It refuses to continue on failed tests or scan errors/findings. Systemd `dayos-security.timer` runs daily around 06:30 local time with jitter. The root oneshot is separate from the non-root HTTP service, not exposed via an API. It checks APT updates/holds, Debian advisories, runtime versions, installed binary Go version, latest Go/scanner versions and binary vulnerabilities. OS security updates use unattended-upgrades. The scanner reports; it does not silently deploy new code. Read its output even on a successful exit: debsecan can report findings without a nonzero status.

```sh
# From Proxmox host
pct exec "$CTID" -- systemctl list-timers dayos-security.timer
pct exec "$CTID" -- systemctl start dayos-security.service
pct exec "$CTID" -- journalctl -u dayos-security.service -n 150 --no-pager
```

If Go or scanner is outdated or vulnerable, review advisory and rerun `bash deploy/install-host.sh` from updated source on host. OS package upgrades are applied on each installation; review remaining/held packages rather than forcing removal. Do not skip a vulnerability gate merely to deploy faster. If an unpatched exploitable issue is present, disable the affected integration/service until patched. Check Apple OS/Xcode updates separately and, for optional MLX, review `pipx upgrade mlx-lm`, dependency audit and the selected model source on Mac. No claim is made that Xcode or MLX dependencies were scanned here. The full deploy must have internet access. Back up database and credentials privately before upgrades; verify recovery separately.

## Regression tests and sources

`backend/security_test.go` covers cross-origin mutation rejection, oversized/malformed request denial, hostile email-like payload stored verbatim without SQL execution or raw HTML in JSON, provider redirect refusal, invalid project path rejection, provider response size and paging budget. Existing tests cover auth, concurrent writes, idempotency and persistence. Apple framework tests need a Mac; use the acceptance checklist in [CHECKS.md](CHECKS.md). Add focused unit tests for every security regression; do not use a real mailbox or attack a live service for testing.

References consulted:
- Go release policy and security releases: https://go.dev/doc/devel/release and https://go.dev/doc/security/
- Go scanner: https://go.dev/doc/security/vuln/ and https://go.dev/blog/emudhra-incident (October 2026 example of TLS trust patch requiring rebuild)
- OWASP SSRF: https://cheatsheetseries.owasp.org/cheatsheets/Server_Side_Request_Forgery_Prevention_Cheat_Sheet.html
- OWASP XSS: https://cheatsheetseries.owasp.org/cheatsheets/Cross_Site_Scripting_Prevention_Cheat_Sheet.html
- OWASP secure application development (untrusted imported inputs): https://cheatsheetseries.owasp.org/cheatsheets/Secure_Application_Development_Cheat_Sheet.html
- Debian security tracker: https://security-tracker.debian.org/tracker/
- Apple Automation permission: https://developer.apple.com/documentation/bundleresources/information-property-list/nsappleeventsusagedescription

### Apple Reminders integration (0.2.1)

Explicit native full Reminders permission is required. Writes are limited to valid DayOS-linked items in the single writable list named DayOS selected by the user through creation of that list. Task titles, task IDs, completion flags and follow-up dates are copied to the OS-configured Reminders account (potentially iCloud); no task bodies, credentials or source records are sent. User-supplied reminder text and unlinked items are not imported. No Linux/iCloud API or new server endpoint. An external link may be edited by users with access to the list; use a private, unshared list. Do not enable writer mode on more than one installation. EventKit and iCloud security/availability are outside the portable test scope.

## Browser journal and optional OCR (0.2.3)

Remembered sessions retain pending payloads and recovery evidence in browser-local storage; Web Locks guard concurrent journal writers. Use a private trusted profile. The optional OCR adapter downloads only embedded same-origin assets, and never posts image bytes. The build-time asset preparation script is explicit, version-pinned and uses npm pack without lifecycle scripts. It adds third-party OCR code to the trusted computing base; audit it before deployment. No real asset installation or vulnerability scan of the OCR bundle was possible in this environment. Only the OCR worker response allows WASM compilation; the main application script policy is unchanged.
