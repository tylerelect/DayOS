# Current implementation status

See [FINAL_AUDIT.md](FINAL_AUDIT.md) for the requirement-by-requirement source and test audit, [CURRENT_HANDOFF.md](CURRENT_HANDOFF.md) for outstanding decisions, and [MAESTRO_TESTING.md](MAESTRO_TESTING.md) for native acceptance. Historical UI and Apple-sync handoff notes have been superseded by the current source.


## Retention and Linux editing revision

- Recurrence removal preserves completed occurrences and elapsed calendar events by default. Only the series and unfinished/upcoming records are selected for removal.
- Recently Deleted offers five-second Undo before a purge request. Closing the client before the delay expires cancels the local intent. Bulk cleanup has the same delay; stale revisions, unsynced edits and linked-item restrictions can block removal. The server retains minimal tombstones and history checkpoints. Backups and unsynchronized devices may still contain copies.
- Settings → Storage cleanup: choose a cutoff (creation date for deleted records). Completed-task history is optional and off by default; it uses completion date, skips active repeating templates and linked Apple items. Explicit server compaction runs SQLite VACUUM/checkpoint, potentially requiring extra free space and temporarily blocking sync. Synced phone caches replace content with tombstones; physical SwiftData file shrinkage is not guaranteed.
- Linux adds native GTK record editing, task completion, scheduling, project/priority controls, Apple destination fields, soft deletion/restoration, delayed purge, conflict choices, private durable journal, recovery archive and storage settings. Existing Luna appearance is retained. Full Linux feature parity and Cargo/GTK runtime verification remain outstanding. Apple actions still require an authorized Apple device.

Verification for this revision: 66 portable Swift tests passed, Go tests and vet passed in a temporary Go 1.23 compatibility copy (delivery still requires Go 1.27.4), Node syntax/regressions and Linux asset checks passed. Xcode, Maestro, Rust/Cargo compilation, Playwright and real provider acceptance were not run. Do not treat source-level Linux implementation as verified full parity.
