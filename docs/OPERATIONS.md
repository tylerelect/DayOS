# Operations, security and data safety


- Authoritative DB: `/var/lib/dayos/dayos.db` (SQLite WAL, full synchronous commits). The DB and its WAL must be backed up together. Prefer Proxmox snapshot backup or SQLite's `.backup` command over copying the DB file while live. Do not put the DB on a remote/network filesystem.
- Root-owned binary: `/opt/dayos/dayos-server`. Configuration and tokens: `/etc/dayos`. Root CA is on host only. Data and backups contain personal information; ensure access controls, encryption at rest where appropriate, and backup protection.
- Verify your existing backup schedule, storage, retention, and backup logs in Proxmox. Test restoration to a separate CT before relying on the backups.
- Increments are currently polled roughly every second while app/web is active (no WebSockets). This reduces dependencies. Offline Apple edits and remembered-session browser edits are saved locally before transmission; browser startup still needs a server connection; idempotency keys survive retries. All stale revisions are sent to a conflict queue, even nonoverlapping edits, rather than silently merging. Distinct IDs merge naturally. Overview generations are separate records with a synchronized active selection.
- The server stores an opaque checkpoint with each committed sequence. Clients can detect a restored database even if the server subsequently reuses revision numbers. A divergent checkpoint pauses synchronization. Native devices retain their cache and outbox until the operator loads the restored workspace for comparison. The recovery screen preserves differing records, pending edits, and prior conflicts for review. The browser holds recovery data for the life of the tab.
- There is no automatic database compaction or receipt, tombstone, or checkpoint pruning yet. The single-user record model and indexed SQLite changes are lightweight, but the first sync downloads all imported text to each Apple device, and each client keeps it in memory for search. Start with limited imports; retention and selective sync are future improvements.
- Debian unattended security updates remain enabled. The installer upgrades available packages and rebuilds with current stable Go; daily `dayos-security.timer` reports outdated packages and known vulnerabilities. Rerun the installer to apply Go patches, and restart the service after dynamic library updates. See [security and maintenance](SECURITY.md). Code and models are not silently auto-updated.
- For manual integrity check: `pct exec "$CTID" -- sqlite3 /var/lib/dayos/dayos.db 'PRAGMA quick_check;'`.


For certificate renewal, device tokens and network access, see [self-hosting](SELF-HOSTING.md#2-trust-the-https-certificate-and-pair-each-device). For recovery validation see [checks](CHECKS.md).

## Upgrade and restore

Update the server and all native clients together. The additive database migration seeds the first checkpoint without modifying existing records or receipts. Old clients cannot sync against the new server, and new clients cannot sync against an old server. On the first connection, devices with old cached sync state may enter **Recovery** once. Leave their local app data in place. Load the server workspace and review any pending edits. A device with only new, never-attempted local drafts can pair normally.

For a backup restore, stop DayOS and disconnect clients. Preserve a separate copy of the current database before replacing it. Restore to a test CT first and ensure its server and clients support the new protocol. Use SQLite backup or a consistent Proxmox snapshot, including any necessary WAL data. Verify health and database integrity before reconnecting clients. Do not erase the devices' local workspaces. Open **Recovery → Load server workspace for comparison**, then choose which differing versions to keep. Submitting a device version makes a new sync operation. Keep the browser tab open until its review is complete.

To roll back the application binary, stop client traffic first. The additive table can remain in place. An old server and old client pair does not enforce history checks. Treat it as the pre-upgrade protocol and keep it offline during a restore drill. Recovery can preserve versions still present on a device or its own backup. It cannot reconstruct data absent from every surviving copy.

## Routine release updates

Use the existing LXC updater described in [DEV.md](../DEV.md) and [DEPLOYMENT.md](../DEPLOYMENT.md). Review GitHub main before publishing; the 05:00 America/Detroit cron follows it. Do not change the cron for a normal update. Verify binary Go version, service and HTTPS after each release.
