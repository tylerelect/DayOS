# Backend and web frontend

Go standard library HTTP server and a small cgo wrapper around system SQLite. No Python, Docker, Redis, Node runtime or external database required in the LXC. The Go module currently has no external Go package dependencies. Use current stable supported Go with cgo, a C compiler and SQLite headers. The `go.mod` minimum is Go 1.27.4; use the newest stable security release. The installer downloads and verifies official release metadata, runs source and binary vulnerability checks, and rebuilds the executable. Updating the compiler alone does not patch an existing binary.

```sh
# In backend/
go test ./...
go vet ./...
govulncheck ./...
go test -race ./...
go build -o dayos-server .
```

For deployment from the Debian container console, follow the [backend command](../DEV.md#backend-and-browser--in-the-debian-container-console). The full [self-hosting guide](../docs/SELF-HOSTING.md) covers first-time TLS and pairing. The `web/` directory is embedded in the Go executable; rebuild the backend to deploy browser changes.

`main.go` owns authentication, transactions, records, mutation receipts, conflict resolution and incremental paging. `db.go` owns the SQLite C boundary and schema. `ticktick.go` imports remote tasks through the official read-only API; `cmd/ticktick-auth/` is an optional local OAuth helper. The application listens on HTTPS outside loopback. The backend stores/syncs AI results; it does not generate them.

For safe local process testing without touching the DayOS container, run `python3 ../tests/api_smoke.py` from this directory. It creates temporary credentials, database, TLS material and an ephemeral loopback listener. Python is a development-only dependency.

Security reports, patch policy and regression coverage: [SECURITY.md](../docs/SECURITY.md). The root-maintenance timer is separate from the API.

For the existing installation, use `/usr/local/sbin/dayos-daily-update` inside the LXC after reviewed changes are published to GitHub main. It updates backend and web together at 05:00 America/Detroit or on manual invocation; do not recreate cron. See [deployment reference](../DEPLOYMENT.md).
