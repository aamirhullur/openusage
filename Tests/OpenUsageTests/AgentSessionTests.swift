import XCTest
@testable import OpenUsage

@MainActor
final class AgentSessionTests: XCTestCase {
    func testProviderClassificationAcceptsExactCLIBasenames() {
        XCTAssertEqual(
            LiveLocalAgentSessionScanner.provider(for: "/opt/homebrew/bin/claude"),
            .claude
        )
        XCTAssertEqual(
            LiveLocalAgentSessionScanner.provider(for: "/usr/local/bin/codex"),
            .codex
        )
        XCTAssertNil(LiveLocalAgentSessionScanner.provider(for: "/Applications/Codex.app/Contents/MacOS/Codex"))
        XCTAssertNil(LiveLocalAgentSessionScanner.provider(for: "/usr/local/bin/codex-helper"))
    }

    func testSyntheticSessionIDIsStableAndContainsNoPath() {
        let startedAt = Date(timeIntervalSince1970: 1234)
        let first = LiveLocalAgentSessionScanner.sessionID(
            machineID: "mac", provider: .claude, pid: 42, startedAt: startedAt
        )
        let second = LiveLocalAgentSessionScanner.sessionID(
            machineID: "mac", provider: .claude, pid: 42, startedAt: startedAt
        )

        XCTAssertEqual(first, second)
        XCTAssertEqual(first.count, 12)
        XCTAssertFalse(first.contains("/Users/"))
    }

    func testOwningAppClassificationDoesNotTreatShellsAsApplications() {
        XCTAssertTrue(LiveLocalAgentSessionScanner.isOwningAppExecutablePath(
            "/Applications/Example Terminal.app/Contents/MacOS/terminal"
        ))
        XCTAssertFalse(LiveLocalAgentSessionScanner.isOwningAppExecutablePath("/bin/zsh"))
        XCTAssertFalse(LiveLocalAgentSessionScanner.isOwningAppExecutablePath("/usr/local/bin/cmux"))
    }

    func testLiveScannerIsBoundedAndReturnsOnlyPrivacySafeRecords() {
        let sessions = LiveLocalAgentSessionScanner(maxProcessCount: 64).scan(now: Date())

        XCTAssertLessThanOrEqual(sessions.count, 64)
        XCTAssertTrue(sessions.allSatisfy { $0.origin == .local && $0.machineID == "mac" })
        XCTAssertTrue(sessions.allSatisfy { !$0.id.contains("/") && $0.id.count == 12 })
        XCTAssertTrue(sessions.allSatisfy { !($0.projectName ?? "").contains("/Users/") })
    }

    func testTailscaleParserPreservesOnlyHostAvailability() throws {
        let data = Data(#"""
        {
          "Version":"1.92.1",
          "BackendState":"Running",
          "Self":{"HostName":"local-mac","UserID":123},
          "Peer":{
            "node-a":{"HostName":"hermes","Online":true,"TailscaleIPs":["100.64.0.1"]},
            "node-b":{"DNSName":"nia.example.ts.net.","Online":false,"LastSeen":"2026-08-09T20:00:00Z"}
          }
        }
        """#.utf8)

        let peers = try XCTUnwrap(TailscaleStatusParser.parse(data))

        XCTAssertEqual(peers.map(\.hostName), ["hermes", "nia"])
        XCTAssertEqual(peers.map(\.online), [true, false])
        XCTAssertNotNil(peers[1].lastSeenAt)
    }

    func testTailscaleParserDistinguishesMalformedFromEmpty() {
        XCTAssertNil(TailscaleStatusParser.parse(Data("not-json".utf8)))
        XCTAssertNil(TailscaleStatusParser.parse(Data(#"{"Version":"1","BackendState":"NeedsLogin"}"#.utf8)))
        XCTAssertNil(TailscaleStatusParser.parse(Data(#"{"Version":"1"}"#.utf8)))
        XCTAssertEqual(
            TailscaleStatusParser.parse(Data(
                #"{"Version":"1","BackendState":"Running","Self":{},"Peer":null}"#.utf8
            )),
            []
        )
    }

    func testTailscaleHostsAreAllowlistedAndCanonicalized() {
        let peers = [
            TailscaleStatusParser.Peer(hostName: "hermes", online: true, lastSeenAt: nil),
            TailscaleStatusParser.Peer(hostName: "runner", online: true, lastSeenAt: nil),
            TailscaleStatusParser.Peer(hostName: "nia", online: false, lastSeenAt: nil),
        ]

        let hosts = TailscaleHostDiscovery.approvedHosts(peers: peers, allowlist: ["hermes", "nia"])

        XCTAssertEqual(hosts.map(\.id), ["hermes-vm", "nia"])
        XCTAssertEqual(hosts.map(\.name), ["Hermes VM", "Nia"])
        XCTAssertEqual(hosts.map(\.availability), [.online, .offline])
    }

    func testSSHAliasRejectsOptionsWhitespaceAdminAndRunner() {
        XCTAssertEqual(SSHSessionProbe.sanitizedAlias("approved-devbox"), "approved-devbox")
        XCTAssertEqual(SSHSessionProbe.sanitizedAlias("vm.example"), "vm.example")
        XCTAssertNil(SSHSessionProbe.sanitizedAlias("-oProxyCommand=unsafe"))
        XCTAssertNil(SSHSessionProbe.sanitizedAlias("host with-space"))
        XCTAssertNil(SSHSessionProbe.sanitizedAlias("hermes-admin"))
        XCTAssertNil(SSHSessionProbe.sanitizedAlias("runner"))
    }

    func testSSHArgumentsAreBatchOnlyStrictAndFixed() throws {
        let arguments = try XCTUnwrap(SSHSessionProbe.arguments(alias: "approved-devbox"))

        XCTAssertEqual(arguments, [
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=3",
            "-o", "ConnectionAttempts=1",
            "-o", "StrictHostKeyChecking=yes",
            "approved-devbox",
            SSHSessionProbe.fixedCommand,
        ])
    }

    func testRemoteParserIgnoresMalformedAndNonAgentRows() {
        let output = """
          42 1 Sun Aug 9 12:00:00 2026 claude
          malformed
          44 1 Sun Aug 9 12:01:00 2026 python3
          45 1 Sun Aug 9 12:02:00 2026 /usr/local/bin/codex
        """

        let sessions = SSHSessionProbe.parse(
            output, machineID: "remote-test", machineName: "Hermes", now: Date(timeIntervalSince1970: 10)
        )

        XCTAssertEqual(sessions.map(\.provider), [.claude, .codex])
        XCTAssertTrue(sessions.allSatisfy { $0.origin == .ssh && $0.ownerPID == nil })
        XCTAssertTrue(sessions.allSatisfy { $0.projectName == nil })
    }

    func testSSHDiscoveryReturnsEmptyOnTimeout() {
        let discovery = SSHAgentSessionDiscovery(runner: TimeoutRunner())

        XCTAssertTrue(discovery.discover(
            alias: "approved-devbox", machineID: "remote-test", machineName: "Devbox", now: Date()
        ).isEmpty)
    }

    func testHostAllowlistDropsUnsafeValues() {
        XCTAssertEqual(
            AgentSessionStore.hostAllowlist("hermes, runner, hermes-admin, host with-space, nia"),
            ["hermes", "nia"]
        )
    }

    func testStoreKeepsRemoteScannersOffByDefault() async {
        let defaults = makeDefaults()
        let remoteScans = LockedCounter()
        let local = AgentSession(
            id: "local", provider: .codex, state: .running, origin: .local,
            machineID: "mac", machineName: "Mac", projectName: "openusage-fork",
            worktreeName: nil, startedAt: nil, lastSeenAt: .distantPast, ownerPID: nil
        )
        let store = AgentSessionStore(
            defaults: defaults,
            localScan: { now in
                [AgentSession(
                    id: local.id, provider: local.provider, state: local.state, origin: local.origin,
                    machineID: local.machineID, machineName: local.machineName,
                    projectName: local.projectName, worktreeName: local.worktreeName,
                    startedAt: local.startedAt, lastSeenAt: now, ownerPID: local.ownerPID
                )]
            },
            hostScan: { _ in remoteScans.increment(); return [] },
            sshScan: { _, _, _, _ in remoteScans.increment(); return [] }
        )

        await store.refresh(force: true)

        XCTAssertEqual(store.snapshot?.sessions.map(\.id), ["local"])
        XCTAssertEqual(store.snapshot?.hosts.map(\.id), ["mac"])
        XCTAssertEqual(remoteScans.value, 0)
    }

    func testSuccessfulSSHScanMarksItsHostOnline() async throws {
        let defaults = makeDefaults()
        defaults.set(true, forKey: AgentSessionSetting.tailscaleEnabledKey)
        defaults.set("hermes", forKey: AgentSessionSetting.tailscaleHostsKey)
        defaults.set(true, forKey: AgentSessionSetting.sshEnabledKey)
        defaults.set("hermes", forKey: AgentSessionSetting.sshAliasKey)
        let store = AgentSessionStore(
            defaults: defaults,
            localScan: { _ in [] },
            hostScan: { _ in
                [AgentHostStatus(
                    id: "hermes-vm", name: "Hermes VM", availability: .offline, lastSeenAt: nil
                )]
            },
            sshScan: { _, machineID, machineName, now in
                [AgentSession(
                    id: "remote", provider: .claude, state: .running, origin: .ssh,
                    machineID: machineID, machineName: machineName, projectName: nil,
                    worktreeName: nil, startedAt: nil, lastSeenAt: now, ownerPID: nil
                )]
            },
            now: { Date(timeIntervalSince1970: 1234) }
        )

        await store.refresh(force: true)

        let host = try XCTUnwrap(store.snapshot?.hosts.first { $0.id == "hermes-vm" })
        XCTAssertEqual(host.availability, .online)
        XCTAssertEqual(host.lastSeenAt, Date(timeIntervalSince1970: 1234))
        XCTAssertEqual(store.snapshot?.sessions.map(\.id), ["remote"])
    }

    func testDisablingSessionsClearsDiscoveredSnapshot() async {
        let defaults = makeDefaults()
        defaults.set(true, forKey: AgentSessionSetting.showKey)
        let store = AgentSessionStore(
            defaults: defaults,
            localScan: { now in
                [AgentSession(
                    id: "local", provider: .claude, state: .running, origin: .local,
                    machineID: "mac", machineName: "Mac", projectName: "openusage-fork",
                    worktreeName: nil, startedAt: nil, lastSeenAt: now, ownerPID: 42
                )]
            },
            hostScan: { _ in [] },
            sshScan: { _, _, _, _ in [] }
        )

        await store.refresh(force: true)
        XCTAssertEqual(store.liveSessions.map(\.id), ["local"])
        XCTAssertEqual(store.localSessions.map(\.id), ["local"])
        XCTAssertEqual(store.sessions(onMachine: "mac").map(\.id), ["local"])

        // Turning the feature off must empty the visible list on the next refresh, not leave the last
        // discovered sessions stranded on screen.
        defaults.set(false, forKey: AgentSessionSetting.showKey)
        await store.refresh(force: true)

        XCTAssertNil(store.snapshot)
        XCTAssertTrue(store.liveSessions.isEmpty)
        XCTAssertNil(store.lastRefreshAt)
    }

    private func makeDefaults() -> UserDefaults {
        let name = "OpenUsageTests.AgentSessions.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }
}

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func increment() {
        lock.lock()
        count += 1
        lock.unlock()
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

private struct TimeoutRunner: ProcessRunning {
    func run(
        executable: String,
        arguments: [String],
        environment: [String: String],
        timeout: TimeInterval
    ) throws -> ProcessResult {
        throw ProcessRunnerError.timedOut(executable: executable, timeout: timeout)
    }
}
