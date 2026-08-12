# Local Fork Build

`script/build_local_fork.sh` stages an independently identified local build at
`dist/OpenUsage Stable.app`. It is designed to coexist with the upstream beta:

- bundle id: `local.openusage.fork`
- executable: `OpenUsageFork`
- local API: `127.0.0.1:6737`
- local development version: `0.7.7-beta.1-fork.5-dev` (no upstream tag)
- logs: `~/Library/Logs/OpenUsageFork/OpenUsage.log`
- Sparkle: disabled because the bundle has no `SUFeedURL`
- PostHog telemetry: SDK and dependency removed; the retained sink is a no-op
- iCloud: unavailable unless the fork later gains its own signed container/profile
- KeyboardShortcuts: pinned to `1.10.0`, whose APIs cover this app without requiring Xcode's
  SwiftUI macro plugins
- toolchain: builds with the installed Xcode 16 toolchain; macOS 26-only visual APIs compile to
  their existing macOS 15 fallbacks

Build without launching:

```sh
script/build_local_fork.sh build
```

The build script never terminates the upstream `OpenUsage` process. The fork has a separate
UserDefaults domain, single-instance lock, login item identity, cache namespace, and API port.

## Claude source profiles

The fork treats each valid custom Claude config directory as its own credential/source profile.
This intentionally differs from upstream's account-only deduplication: two homes remain separate
cards even if their cached Claude account and organization metadata currently match. Card titles
are derived from the config-directory basename, so `.claude-work` renders as `Claude Work` without
persisting an email or organization name in the title.

## Session discovery

Fork.4 adds process-backed local session discovery and opt-in Tailscale/SSH discovery. The
implementation is original OpenUsage code inspired by CodexBar's public design, not a CodexBar
installation or runtime dependency. Remote configuration stays in the fork's isolated preferences and
is not compiled into or committed with the app.

Fork.5 reads only a credential-free `agent-status.json` sibling of the configured Usage Hub snapshot.
The included Hermes producer artifacts are never installed by the Mac build script.

The machine usage, project breakdown, live sessions, and remote agent status all render on the **Fleet**
screen, reached from a single Fleet nav row on the dashboard. Earlier fork builds showed these as
separate Machines & Agents and Live Sessions cards stacked on the dashboard; they are now folded into
the one Fleet screen (see [Dashboard](dashboard.md)).
