# DayOS for Ubuntu / Linux — native Luna desktop client

This is a native Linux frontend for the existing DayOS repository. Extract the ZIP into the DayOS root; it adds `frontend/linux/`. This revision replaces the earlier Linux preview if already installed. It does not replace the Apple frontend, edit the Go server, alter the database, or change deployment. No Electron, Tauri, WebView, HTML, JavaScript, browser engine, or Node runtime is used. GTK CSS is native toolkit styling, not a web page.

## Build and run on Ubuntu

Ubuntu 24.04 LTS or newer is the intended target. Install a current stable Rust toolchain (via the official Rust installation instructions, https://www.rust-lang.org/tools/install) and the system GTK/SSL development dependencies:

```bash
sudo apt update
sudo apt install build-essential pkg-config libgtk-4-dev libssl-dev librsvg2-common tesseract-ocr tesseract-ocr-eng coreutils util-linux
cd frontend/linux
cargo build --release
cargo run --release
```

A current Rust toolchain is recommended because Cargo resolves modern transitive dependencies. The source drop intentionally has no fabricated `Cargo.lock`; Cargo will create it on the first successful resolution. Review and commit that generated lockfile in the project before distributing binaries. GTK4 4.0 API baseline is targeted. No sudo is needed to launch the application.

Optional per-user desktop launcher (after a successful release build):

```bash
./install-user.sh
```

This installs the binary and icon to `~/.local` (or appropriate XDG data directory), and registers a launcher. It does not install packages, change GNOME settings, alter cursor themes, or touch the DayOS server. The original colorful SVG art is bundled into the executable at build time, so the working directory is irrelevant.

## Theme and behavior

- The window uses GTK/compositor-provided titlebar, minimize/maximize/close controls, resizing and cursors. Under Wayland, GTK may render system-themed decorations if the compositor does not provide them. The app does not draw a Windows titlebar or set a cursor theme.
- The content area uses the supplied XP form reference as its visual target: #ECE9D8 cream surfaces, compact 16px toolbar icons, inset square group panels, glossy beveled buttons with navy borders, amber hover outlines, dotted keyboard focus, sunken text fields, compact menus, and a status bar. Dark mode is a custom charcoal interpretation of the same controls, not an original XP dark theme. The record dialog uses the same style and a floppy-disk Save icon. The icons are newly drawn SVGs, not Microsoft icon files.
- Light, Dark and System modes; Luna blue, Olive green, Silver and desktop-color options; compact density (enabled by default for new installations; existing preferences are retained). The toolbar toggles light/dark. System follows GNOME's `color-scheme` preference with a GTK fallback. Desktop-color selection follows system appearance. Preferences are local JSON in `$XDG_CONFIG_HOME/dayos-linux/appearance.json` (usually `~/.config/dayos-linux/appearance.json`). System font family and scaling remain inherited; Luna uses a slightly compact relative font size. Cursor and decorations are not replaced. Desktop-color mode retains app layout but uses the system widget colors.
- Today, Tasks, Academics, Projects, Calendar, Inbox, Overviews, Conflicts, Recovery, Recently Deleted and Settings mirror the Apple app's section names. Calendar keeps the original Agenda view and adds selectable Day, Week and Month views, date navigation, and date-prefilled task, reminder and event creation. Calendar reminders are DayOS tasks routed to the Apple Reminders destination; Apple copy approval stays explicit in the editor.

## Demo mode versus real server

Settings → Server connection connects to the DayOS HTTPS server. The default origin is `https://192.168.0.115:8000`. Install the public DayOS CA in the Linux trust store; never disable certificate checks. Select **Remember token privately on this device** to save credentials in `$XDG_CONFIG_HOME/dayos-linux/connection.json` (usually `~/.config/dayos-linux/connection.json`, mode 0600) and connect automatically at launch. This file stays outside the source repository. Real workspace creation, editing, completion, project assignment, scheduling, priority, soft deletion, restore, conflict choice and permanent removal have native controls and revision-checked API writes. Apple copy approval/destination is stored for an authorized Apple device to process. The private XDG data directory contains `dayos-linux/workspace.json` (mode 0600) with the snapshot and durable mutation outbox. Queued changes survive restart, retry with the same mutation ID, and are not replayed onto a different server or restored history. One outstanding edit per record is allowed until sync confirms it. Recovery can archive the prior journal before reconnecting; archived edits must be reviewed/reapplied manually. Sync is manual or triggered by edits; no automatic background polling. Purged records cannot be resurrected. Settings offers age-based retention and server compaction.

On first connection, Linux fetches the complete revisioned change set from the server; it applies no date window and does not query Apple Reminders directly. Labels such as `Reminders: Local/Reminders` come from the authorized Apple client’s source account and list. `Local` means that Apple account was local to the Apple device; the record itself is stored in the shared DayOS server workspace.

**Verification boundary:** `cargo build --release` passes on 2026-12-05. Interactive calendar testing was not performed. Recurring records now appear once per title in an expandable Today panel; advanced recurrence editing/occurrence actions, local AI, and full time-zone-aware calendar layouts are not ported. Apple provider actions still require an authorized Apple device.

## Checks

On Ubuntu with a Rust toolchain:

```bash
cargo fmt --check  # formatting may be applied with cargo fmt
cargo check
cargo test
cargo clippy --all-targets
python3 tests/check_assets.py
cargo run --release
```

Manual acceptance: launch under GNOME Wayland and Xorg; verify window decorations and cursor follow Ubuntu; switch Luna palettes and Light/Dark/System; change Ubuntu's desktop color scheme; restart and verify appearance persistence; navigate every section; try search/profile/date filtering; create/complete/edit/delete/restore a sample task; load a disposable DayOS HTTPS workspace; confirm an invalid token and untrusted CA fail; confirm live edits, offline queue replay, stale conflicts, recovery, deletion Undo and cleanup against a disposable workspace; confirm failed refresh preserves its snapshot. Check high-DPI and keyboard navigation. Use only synthetic data for server tests.

Delivery environment: asset XML/render checks and generic CSS syntax checks performed, shell syntax checked, and ZIP integrity verified. Cargo/rustc and GTK4 development libraries were unavailable and external dependency downloads were blocked, so Rust compilation, unit tests, Clippy, vulnerability scanning, GTK rendering, and process-level API integration were **not run**. Treat this as an uncompiled source preview, not a verified release binary. No backend or Apple checks were run because those files are untouched.

### Shared protocol compatibility

The client recognizes `purged: true` and hides permanently removed tombstones. Editing is enabled; Apple operations are mediated by an authorized Apple device.

## Project workload planning

Projects and Today include progress bars for enabled workload plans. Open a project to edit the deadline, study settings, and import TSV rows. Use Preview workload / update progress to update section counts; Save queues the project edit. See [project planning release](../../PROJECT_PLANNING_RELEASE.md) for input data, limitations and test instructions. Linux project planning source is not yet Cargo/GTK build-tested in the release environment.

### Study planning and direct screenshot OCR

Open a workload-tracked project. Log study minutes and review credited workload, edit the daily history TSV, or find calendar study blocks using the saved settings. Select one or approve all reviewed blocks. For screenshot import, choose a local PNG/JPEG/WebP in the native project editor, recognize it with Tesseract and review the text before choosing Merge or Replace. See [completion update](../../PROJECT_PLANNING_COMPLETION.md) for scope and verification.
