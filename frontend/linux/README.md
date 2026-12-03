# DayOS for Ubuntu / Linux — native Luna reference-style preview

This is an **additive frontend-only source drop** for the existing DayOS repository. Extract the ZIP into the DayOS root; it adds `frontend/linux/`. This revision replaces the earlier Linux preview if already installed. It does not replace the Apple frontend, edit the Go server, alter the database, or change deployment. No Electron, Tauri, WebView, HTML, JavaScript, browser engine, or Node runtime is used. GTK CSS is native toolkit styling, not a web page.

## Build and run on Ubuntu

Ubuntu 24.04 LTS or newer is the intended target. Install a current stable Rust toolchain (via the official Rust installation instructions, https://www.rust-lang.org/tools/install) and the system GTK/SSL development dependencies:

```bash
sudo apt update
sudo apt install build-essential pkg-config libgtk-4-dev libssl-dev librsvg2-common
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
- Today, Tasks, Academics, Projects, Calendar, Inbox, Overviews, Conflicts, Recovery, Recently Deleted and Settings mirror the Apple app's section names. Includes a calendar date picker, search, profile filter, progress cards, back/forward navigation, record detail dialogs and editable sample records.

## Demo mode versus real server

Starts with **synthetic example data**. Local sample create/edit/complete/delete/restore actions work in memory and are not persisted or sent to any server. The Settings → Reset sample data control resets the demo. Loading a real workspace replaces the sample workspace, including any temporary demo changes.

Settings → Server connection loads a read-only snapshot using the existing `GET /api/sync/changes?after=0` endpoint and its `DayOS-History` pagination contract. Supply the server's HTTPS origin and device token. Install the *public* DayOS CA into Ubuntu's trusted certificate store first, using the repository's self-hosting guidance. Never disable certificate validation. Only explicit connect/refresh sends requests, and tokens stay in process memory. HTTPS certificate validation uses native TLS; redirects and proxy environment variables are disabled. Invalid pages, HTTP failures and mid-pagination history resets do not replace the currently displayed snapshot. Snapshot sizes and page counts are bounded. No live account was accessed during development.

**This is not yet a feature-complete Linux port.** Live data cannot be modified, deleted, restored, or resolved in this client. There is no offline cache/outbox, mutation sender, conflict resolution, recurrence expansion, notification scheduling, OCR, Apple integration, or AI generation. The calendar and daily-plan filters are simplified display logic (date-prefix matching rather than full time-zone-aware recurrence handling). Conflicts display incoming and server versions for review only. Use the existing DayOS clients for production editing, synchronization and recovery. No private pairing configuration is included.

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

Manual acceptance: launch under GNOME Wayland and Xorg; verify window decorations and cursor follow Ubuntu; switch Luna palettes and Light/Dark/System; change Ubuntu's desktop color scheme; restart and verify appearance persistence; navigate every section; try search/profile/date filtering; create/complete/edit/delete/restore a sample task; load a disposable DayOS HTTPS workspace; confirm an invalid token and untrusted CA fail; confirm a real workspace is read-only; confirm failed refresh preserves its snapshot. Check high-DPI and keyboard navigation. Use only synthetic data for server tests.

Delivery environment: asset XML/render checks and generic CSS syntax checks performed, shell syntax checked, and ZIP integrity verified. Cargo/rustc and GTK4 development libraries were unavailable and external dependency downloads were blocked, so Rust compilation, unit tests, Clippy, vulnerability scanning, GTK rendering, and process-level API integration were **not run**. Treat this as an uncompiled source preview, not a verified release binary. No backend or Apple checks were run because those files are untouched.
