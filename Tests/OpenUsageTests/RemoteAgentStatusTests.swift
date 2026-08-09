import XCTest
@testable import OpenUsage

@MainActor
final class RemoteAgentStatusTests: XCTestCase {
    private let now = OpenUsageISO8601.date(from: "2026-08-09T22:00:00Z")!

    func testCodecAcceptsOnlyAllowlistedAgentsAndFillsMissingAgent() throws {
        let snapshot = try RemoteAgentStatusCodec.decode(Data(#"""
        {
          "schema_version": 1,
          "generated_at": "2026-08-09T21:59:00Z",
          "agents": [
            {"id":"nia","activity":"running","health":"healthy","project":"safe-project","started_at":"2026-08-09T21:00:00Z","last_seen_at":"2026-08-09T21:59:00Z"},
            {"id":"runner","activity":"running","health":"healthy","project":"ignored","started_at":null,"last_seen_at":null}
          ]
        }
        """#.utf8))

        XCTAssertEqual(snapshot.completeAgents.map(\.agent), [.nia, .gilfoyle])
        XCTAssertEqual(snapshot.completeAgents[0].activity, .running)
        XCTAssertEqual(snapshot.completeAgents[0].projectName, "safe-project")
        XCTAssertEqual(snapshot.completeAgents[1], .unavailable(.gilfoyle))
    }

    func testCodecDropsPathLikeProjectLabelsAndDuplicateAgents() throws {
        let snapshot = try RemoteAgentStatusCodec.decode(Data(#"""
        {
          "schema_version": 1,
          "generated_at": "2026-08-09T21:59:00Z",
          "agents": [
            {"id":"nia","activity":"idle","health":"healthy","project":"/home/private/repo","started_at":null,"last_seen_at":null},
            {"id":"nia","activity":"running","health":"degraded","project":"duplicate","started_at":null,"last_seen_at":null},
            {"id":"gilfoyle","activity":"idle","health":"degraded","project":"team-worktree","started_at":null,"last_seen_at":null}
          ]
        }
        """#.utf8))

        XCTAssertEqual(snapshot.agents.count, 2)
        XCTAssertNil(snapshot.completeAgents[0].projectName)
        XCTAssertEqual(snapshot.completeAgents[1].projectName, "team-worktree")
        XCTAssertNil(RemoteAgentStatusCodec.safeProjectLabel("person@example.invalid"))
        XCTAssertNil(RemoteAgentStatusCodec.safeProjectLabel("label:secret"))
    }

    func testCodecAcceptsExplicitOfflineUnavailableProducerState() throws {
        let snapshot = try RemoteAgentStatusCodec.decode(Data(#"""
        {
          "schema_version": 1,
          "generated_at": "2026-08-09T21:59:00Z",
          "agents": [
            {"id":"nia","activity":"unavailable","health":"offline","started_at":null,"last_seen_at":"2026-08-09T21:59:00Z"},
            {"id":"gilfoyle","activity":"unavailable","health":"offline","started_at":null,"last_seen_at":"2026-08-09T21:59:00Z"}
          ]
        }
        """#.utf8))

        XCTAssertEqual(snapshot.completeAgents.map(\.activity), [.unavailable, .unavailable])
        XCTAssertEqual(snapshot.completeAgents.map(\.health), [.offline, .offline])
    }

    func testCodecRejectsWrongSchemaOversizeAndMalformedDates() {
        XCTAssertThrowsError(try RemoteAgentStatusCodec.decode(Data(#"""
        {"schema_version":2,"generated_at":"2026-08-09T21:59:00Z","agents":[]}
        """#.utf8)))
        XCTAssertThrowsError(try RemoteAgentStatusCodec.decode(Data(repeating: 0, count: 65 * 1024)))
        XCTAssertThrowsError(try RemoteAgentStatusCodec.decode(Data(#"""
        {"schema_version":1,"generated_at":"not-a-date","agents":[]}
        """#.utf8)))
    }

    func testEndpointDerivesCredentialFreeSiblingURL() throws {
        XCTAssertEqual(
            try RemoteAgentStatusEndpoint.siblingURL(
                fromMachineUsageValue: "https://example.invalid/private/data.json"
            )?.absoluteString,
            "https://example.invalid/private/agent-status.json"
        )
        XCTAssertNil(try RemoteAgentStatusEndpoint.siblingURL(fromMachineUsageValue: ""))
        XCTAssertThrowsError(try RemoteAgentStatusEndpoint.siblingURL(
            fromMachineUsageValue: "https://user:secret@example.invalid/data.json"
        ))
    }

    func testClientUsesBoundedPrivacySafeRequest() async throws {
        struct TransportFailure: Error {}
        let http = RoutingHTTPClient { _ in throw TransportFailure() }
        let client = LiveRemoteAgentStatusClient(http: http)

        do {
            _ = try await client.fetchSnapshot(from: URL(string: "https://example.invalid/private/agent-status.json")!)
            XCTFail("Expected request to fail")
        } catch {
            XCTAssertFalse(error.localizedDescription.contains("example.invalid"))
        }

        let request = try XCTUnwrap(http.requests.first)
        XCTAssertLessThanOrEqual(request.timeout, 5)
        XCTAssertEqual(request.logTarget, "Remote agent status snapshot")
        XCTAssertFalse(request.logsErrorResponseBody)
    }

    func testStoreShowsFreshAgentsAndRejectsStaleSnapshot() async {
        let defaults = makeDefaults()
        defaults.set("https://example.invalid/data.json", forKey: MachineUsageSetting.endpointKey)
        let fresh = RemoteAgentStatusSnapshot(
            generatedAt: now.addingTimeInterval(-60),
            agents: [RemoteAgentStatus(
                agent: .nia,
                activity: .running,
                health: .healthy,
                projectName: "safe-project",
                startedAt: nil,
                lastSeenAt: now.addingTimeInterval(-30)
            )]
        )
        let stale = RemoteAgentStatusSnapshot(
            generatedAt: now.addingTimeInterval(-(RefreshSetting.interval * 2 + 1)),
            agents: []
        )
        let client = RemoteAgentStatusClientStub([.success(fresh), .success(stale)])
        let store = RemoteAgentStatusStore(client: client, defaults: defaults, now: { self.now })

        await store.refresh(force: true)
        XCTAssertEqual(store.agents.map(\.activity), [.running, .unavailable])
        XCTAssertNil(store.errorMessage)

        await store.refresh(force: true)
        XCTAssertNil(store.snapshot)
        XCTAssertEqual(store.agents.map(\.activity), [.unavailable, .unavailable])
        XCTAssertEqual(store.errorMessage, RemoteAgentStatusError.staleSnapshot.localizedDescription)
    }

    func testUnconfiguredStoreDoesNotFetch() async {
        let defaults = makeDefaults()
        let client = RemoteAgentStatusClientStub([])
        let store = RemoteAgentStatusStore(client: client, defaults: defaults, now: { self.now })

        await store.refresh(force: true)

        XCTAssertFalse(store.isConfigured)
        let callCount = await client.currentCallCount()
        XCTAssertEqual(callCount, 0)
        XCTAssertEqual(store.agents.map(\.agent), [.nia, .gilfoyle])
    }

    func testHiddenLiveSessionsDoNotFetchRemoteStatus() async {
        let defaults = makeDefaults()
        defaults.set(false, forKey: AgentSessionSetting.showKey)
        defaults.set("https://example.invalid/data.json", forKey: MachineUsageSetting.endpointKey)
        let client = RemoteAgentStatusClientStub([])
        let store = RemoteAgentStatusStore(client: client, defaults: defaults, now: { self.now })

        await store.refresh(force: true)

        let callCount = await client.currentCallCount()
        XCTAssertEqual(callCount, 0)
    }

    private func makeDefaults() -> UserDefaults {
        let name = "OpenUsageTests.RemoteAgentStatus.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }
}

private actor RemoteAgentStatusClientStub: RemoteAgentStatusClient {
    enum StubError: Error { case unavailable }

    private var results: [Result<RemoteAgentStatusSnapshot, StubError>]
    private(set) var callCount = 0

    init(_ results: [Result<RemoteAgentStatusSnapshot, StubError>]) {
        self.results = results
    }

    func fetchSnapshot(from _: URL) async throws -> RemoteAgentStatusSnapshot {
        callCount += 1
        guard !results.isEmpty else { throw StubError.unavailable }
        return try results.removeFirst().get()
    }

    func currentCallCount() -> Int { callCount }
}
