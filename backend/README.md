# Backend and web frontend

Go standard library HTTP server and a small cgo wrapper around system SQLite. No Python, Docker, Redis, Node runtime or external database required in the LXC. The Go module currently has no external Go package dependencies. Use current stable supported Go with cgo, a C compiler and SQLite headers. The `go.mod` minimum is a language compatibility floor, not a recommendation to deploy an obsolete toolchain.

```sh
# In backend/
go test ./...
go vet ./...
govulncheck ./...
go test -race ./...
go build -o dayos-server .
```

Deploy from the repository root using `bash deploy/install-host.sh` on Proxmox, not from inside the container. See [self-hosting](../docs/SELF-HOSTING.md) for environment, certificate and token setup, and [API](../docs/API.md) for routes and wire types. The source `web/` is embedded by `//go:embed web/*`; changes are deployed by rebuilding the binary, with no separate JS package manager or web service.

`main.go` owns authentication, transactions, records, mutation receipts, conflict resolution and incremental paging. `db.go` owns the SQLite C boundary and schema. `ticktick.go` imports remote tasks through the official read-only API; `cmd/ticktick-auth/` is an optional local OAuth helper. The application listens on HTTPS outside loopback. The backend stores/syncs AI results; it does not generate them.

For safe local process testing without touching the DayOS container, run `python3 ../tests/api_smoke.py` from this directory. It creates temporary credentials, database, TLS material and an ephemeral loopback listener. Python is a development-only dependency.

Security reports, patch policy and regression coverage: [SECURITY.md](../docs/SECURITY.md). The root-maintenance timer is separate from the API.
