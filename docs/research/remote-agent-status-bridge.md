# Remote Agent Status Bridge

Status: implemented locally, not deployed.

## Verdict

Use a root-owned one-shot reducer on Hermes to publish `agent-status.json` beside Usage Hub's existing
tailnet-only `data.json`. OpenUsage derives that sibling URL from the already configured Machines
snapshot URL. The producer and its systemd templates are committed for review, but nothing installs or
enables them.

## Options considered

1. **Read systemd over admin SSH:** rejected. It would put an administrator identity in a menu-bar app
   and create an unnecessary path from the Mac to privileged host state.
2. **Root-owned sanitized static file:** selected. A timer reduces privileged service state to two
   allowlisted records, writes atomically, and reuses the existing tailnet-only static server.
3. **New loopback or tailnet API:** rejected for now. It adds a listener, authentication, and another
   service lifecycle when a static snapshot already satisfies the read-only requirement.

The development SSH identity remains unable to read either bot home or Docker socket. The reducer does
not read journals, prompts, Discord content, environment variables, credentials, container IDs, or raw
process output. Optional activity and project marker files contain only the exact bounded values the
wire contract permits.

## Contract

```json
{
  "schema_version": 1,
  "generated_at": "2026-08-09T22:00:00Z",
  "agents": [
    {
      "id": "nia",
      "activity": "idle",
      "health": "healthy",
      "project": "safe-project",
      "started_at": null,
      "last_seen_at": "2026-08-09T22:00:00Z"
    },
    {
      "id": "gilfoyle",
      "activity": "unavailable",
      "health": "offline",
      "started_at": null,
      "last_seen_at": "2026-08-09T22:00:00Z"
    }
  ]
}
```

OpenUsage accepts only `nia` and `gilfoyle`, caps the response at 64 KiB, rejects stale or future
snapshots, ignores duplicate or unknown IDs, and drops project values that are path-like, contain
control characters, or exceed 80 UTF-8 bytes. Missing records render as `Unavailable`.

## Deployment boundary

Deployment requires a separate explicit approval. A reviewed deployment would install the producer at
`/usr/local/lib/openusage/hermes_agent_status.py`, install the unit templates under `/etc/systemd/system`,
run one manual one-shot, inspect the exact JSON and permissions, then enable the timer. Rollback disables
the timer and removes only those three installed files plus `agent-status.json`.
