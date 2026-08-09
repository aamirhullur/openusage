# CodexBar Session Inspiration

Fork.4 uses CodexBar's public Agent Sessions design as product and privacy inspiration while keeping
an independent OpenUsage implementation. CodexBar is MIT-licensed:

- <https://github.com/steipete/CodexBar/blob/main/docs/agent-sessions-design.md>
- <https://github.com/steipete/CodexBar/blob/main/Sources/CodexBarCore/LocalAgentSessionScanner.swift>
- <https://github.com/steipete/CodexBar/blob/main/Tests/CodexBarTests/TailscaleSessionTests.swift>

The adopted principles are process-backed liveness, bounded macOS process inspection, opt-in remote
discovery, no process-environment reads, safe project labels by default, and explicit user action
before focusing an existing local app. OpenUsage does not install, link, invoke, or depend on CodexBar.

OpenUsage deliberately narrows the first slice: Claude and Codex CLI processes only; no transcript
content or descriptive chat titles; no filesystem-wide crawl; no persistent remote daemon; no agent
commands; no admin SSH aliases. Tailscale and SSH remain separately disabled until the user configures
and enables them.
