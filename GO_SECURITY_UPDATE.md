# Go security update — 2026-12-02

Based on DayOS 0.2.3 UI/OCR source. No functional planner, native or web code changed.

- Go 1.27.4 (released November 10, 2026) is the minimum in `backend/go.mod`.
- `deploy/refresh-go.sh` continues to select the latest stable official archive, rejects versions below 1.27.4, checks the archive SHA256 when downloading and verifies the compiler version and target architecture before switching its symlink.
- Existing container and host installers already rebuild with the updated compiler, run tests, vet and source/binary govulncheck before replacing the executable.
- The environment has Go 1.23.2 only and cannot resolve go.dev; no compilation or vulnerability scan with Go 1.27.4 was possible. The new minimum deliberately rejects the older compiler. Shell syntax and the release comparison were checked; live deployment was untested at packaging time. The operator later supplied a successful update transcript (see below).

Official release information: https://go.dev/doc/devel/release and https://go.dev/dl/.

See DEV.md and DEPLOYMENT.md for the existing-container upgrade. No live server changes or database changes were made by the archive preparation.

## Operator verification (2026-12-02)

The existing `/usr/local/sbin/dayos-daily-update` ran successfully: Debian packages up to date, Go tests passed, two vulnerability scans reported no vulnerabilities, TLS verified, HTTPS health returned `{"status":"ok"}`. The installed binary metadata showed `go1.27.4` on Linux amd64 with cgo enabled. The exact deployed Git commit was not supplied. These results apply to that deployment, not every future version. No crontab changes needed; publish reviewed updates to GitHub `main` and use the same updater.
