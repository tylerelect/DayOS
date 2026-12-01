#!/usr/bin/env bash
set -euo pipefail
CTID=${CTID:?Set CTID to the DayOS container ID}
# Appending a new unique token leaves existing devices paired. Do not share the output publicly.
pct exec "$CTID" -- bash -ec 'umask 077; openssl rand -hex 32 >> /etc/dayos/tokens; tail -n 1 /etc/dayos/tokens; systemctl restart dayos.service'
