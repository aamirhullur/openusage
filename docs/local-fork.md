# Local Fork Build

`script/build_local_fork.sh` stages an independently identified local build at
`dist/OpenUsage Stable.app`. It is designed to coexist with the upstream beta:

- bundle id: `local.openusage.fork`
- executable: `OpenUsageFork`
- local API: `127.0.0.1:6737`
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
