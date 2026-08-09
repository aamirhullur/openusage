import XCTest
@testable import OpenUsage

@MainActor
final class MachineUsageTests: XCTestCase {
    func testSnapshotDecodesAllCollectorFieldsAndOptionalProject() throws {
        let data = Data(Self.fixtureJSON.utf8)

        let snapshot = try MachineUsageCodec.decode(data)

        XCTAssertEqual(snapshot.sources.count, 11)
        XCTAssertEqual(snapshot.rows.count, 5)
        XCTAssertEqual(snapshot.rows[0].project, "example-project")
        XCTAssertNil(snapshot.rows[1].project)
        XCTAssertEqual(snapshot.rows[2].project, "")
        XCTAssertEqual(snapshot.rows[0].totalTokens, 100)
        XCTAssertEqual(snapshot.rows[0].costUSD, 1.25)
    }

    func testSnapshotRejectsMalformedUsageValues() {
        let malformed = Self.fixtureJSON.replacingOccurrences(
            of: #""total_tokens":100"#,
            with: #""total_tokens":-1"#
        )

        XCTAssertThrowsError(try MachineUsageCodec.decode(Data(malformed.utf8)))
    }

    func testSnapshotPreservesNullAndMissingLastSyncAt() throws {
        let nullTimestamp = Self.fixtureJSON.replacingOccurrences(
            of: #""last_sync_at":"2026-03-08T04:28:00Z""#,
            with: #""last_sync_at":null"#
        )
        let missingTimestamp = Self.fixtureJSON.replacingOccurrences(
            of: #","last_sync_at":"2026-03-08T04:28:00Z""#,
            with: ""
        )

        let withNull = try MachineUsageCodec.decode(Data(nullTimestamp.utf8))
        let withMissing = try MachineUsageCodec.decode(Data(missingTimestamp.utf8))

        XCTAssertNil(withNull.sources.first?.lastSyncAt)
        XCTAssertNil(withMissing.sources.first?.lastSyncAt)
        XCTAssertEqual(withNull.rows.count, Self.fixtureRowCount)
        XCTAssertEqual(withMissing.rows.count, Self.fixtureRowCount)
    }

    func testSnapshotRejectsInvalidNonNullLastSyncAt() {
        let malformed = Self.fixtureJSON.replacingOccurrences(
            of: #""last_sync_at":"2026-03-08T04:28:00Z""#,
            with: #""last_sync_at":"not-a-timestamp""#
        )

        XCTAssertThrowsError(try MachineUsageCodec.decode(Data(malformed.utf8)))
    }

    func testAggregationKeepsMixedSyncedAndPendingSources() throws {
        let snapshot = MachineUsageSnapshot(
            generatedAt: Self.now,
            sources: [
                MachineUsageSource(id: "synced", machine: "mac", account: "personal", agent: "claude", lastSyncAt: Self.now),
                MachineUsageSource(id: "pending", machine: "mac", account: "work", agent: "claude", lastSyncAt: nil),
            ],
            rows: [
                Self.row(sourceID: "synced", date: "2026-03-07", tokens: 10, cost: 1),
                Self.row(sourceID: "pending", date: "2026-03-07", tokens: 20, cost: 2),
            ]
        )

        let mac = try XCTUnwrap(
            MachineUsageAggregator.summaries(snapshot: snapshot, period: .today, now: Self.now)
                .first(where: { $0.machine == .mac })
        )

        XCTAssertEqual(mac.totalTokens, 30)
        XCTAssertEqual(mac.costUSD, 3)
        XCTAssertEqual(mac.sourceCount, 2)
        XCTAssertEqual(mac.pendingSourceCount, 1)
        XCTAssertEqual(mac.oldestSourceSyncAt, Self.now)
    }

    func testSummaryWithoutSnapshotHasNoPendingSources() {
        let defaults = makeUserDefaults("machine-summary-empty")
        let store = MachineUsageStore(client: MachineUsageClientStub([]), defaults: defaults)

        XCTAssertTrue(store.summaries(for: .today).allSatisfy {
            $0.sourceCount == 0 && $0.pendingSourceCount == 0
        })
    }

    func testAggregationExcludesReaderAndOrphanRowsAndUsesNewYorkDay() throws {
        let snapshot = try MachineUsageCodec.decode(Data(Self.fixtureJSON.utf8))
        // 2026-03-08 UTC is still March 7 in New York. The March 8 row must not count as Today.
        let now = try XCTUnwrap(OpenUsageISO8601.date(from: "2026-03-08T04:30:00Z"))

        let today = MachineUsageAggregator.summaries(snapshot: snapshot, period: .today, now: now)
        let week = MachineUsageAggregator.summaries(snapshot: snapshot, period: .sevenDays, now: now)

        XCTAssertEqual(today.map(\.machine), MachineUsageMachine.allCases)
        XCTAssertEqual(today.first(where: { $0.machine == .mac })?.costUSD, 1.25)
        XCTAssertEqual(today.first(where: { $0.machine == .mac })?.totalTokens, 100)
        XCTAssertEqual(week.first(where: { $0.machine == .mac })?.costUSD, 3.75)
        XCTAssertEqual(week.first(where: { $0.machine == .mac })?.totalTokens, 300)
        XCTAssertEqual(today.first(where: { $0.machine == .mac })?.sourceCount, 3)
        XCTAssertEqual(today.first(where: { $0.machine == .hermesVM })?.sourceCount, 3)
        XCTAssertEqual(today.first(where: { $0.machine == .nia })?.sourceCount, 2)
        XCTAssertEqual(today.first(where: { $0.machine == .gilfoyle })?.sourceCount, 2)
        XCTAssertEqual(
            today.first(where: { $0.machine == .mac })?.oldestSourceSyncAt,
            OpenUsageISO8601.date(from: "2026-03-08T04:26:00Z")
        )
    }

    func testThirtyDayPeriodIncludesBoundaryAndExcludesOlderRows() {
        let now = OpenUsageISO8601.date(from: "2026-03-07T17:00:00Z")!
        let source = MachineUsageSource(
            id: "source-01",
            machine: "mac",
            account: "personal",
            agent: "claude",
            lastSyncAt: now
        )
        let snapshot = MachineUsageSnapshot(
            generatedAt: now,
            sources: [source],
            rows: [
                Self.row(sourceID: source.id, date: "2026-02-06", tokens: 10, cost: 1),
                Self.row(sourceID: source.id, date: "2026-02-05", tokens: 20, cost: 2),
            ]
        )

        let summaries = MachineUsageAggregator.summaries(snapshot: snapshot, period: .thirtyDays, now: now)
        XCTAssertEqual(summaries[0].totalTokens, 10)
        XCTAssertEqual(summaries[0].costUSD, 1)
    }

    func testBreakdownRanksClaudeProjectsAndReportsUnsupportedSourcesHonestly() throws {
        let snapshot = try MachineUsageCodec.decode(Data(Self.fixtureJSON.utf8))

        let breakdown = MachineUsageBreakdownAggregator.make(
            snapshot: snapshot,
            period: .today,
            now: Self.now
        )

        XCTAssertEqual(breakdown.rowCount, 1)
        XCTAssertEqual(breakdown.attributedRowCount, 1)
        XCTAssertEqual(breakdown.sourceCount, 10)
        XCTAssertEqual(breakdown.unsupportedSourceCount, 6)
        XCTAssertEqual(breakdown.projects.map(\.name), ["example-project"])
        XCTAssertEqual(breakdown.projects.first?.costUSD, 1.25)
        XCTAssertEqual(breakdown.projects.first?.totalTokens, 100)

        let codex = try XCTUnwrap(breakdown.sources.first { $0.source.id == "source-03" })
        XCTAssertEqual(codex.projectAttribution, .unavailable)
        let claude = try XCTUnwrap(breakdown.sources.first { $0.source.id == "source-01" })
        XCTAssertEqual(claude.projectAttribution, .available(attributedRows: 1, totalRows: 1))
    }

    func testSourceScopeDoesNotPresentMissingCodexProjectsAsZeroUsage() throws {
        let snapshot = try MachineUsageCodec.decode(Data(Self.fixtureJSON.utf8))
        let now = try XCTUnwrap(OpenUsageISO8601.date(from: "2026-03-08T17:00:00Z"))

        let breakdown = MachineUsageBreakdownAggregator.make(
            snapshot: snapshot,
            period: .today,
            scope: .source("source-03"),
            now: now
        )

        XCTAssertEqual(breakdown.rowCount, 1)
        XCTAssertEqual(breakdown.totalTokens, 300)
        XCTAssertEqual(breakdown.costUSD, 3.75)
        XCTAssertTrue(breakdown.projects.isEmpty)
        XCTAssertEqual(breakdown.unsupportedSourceCount, 1)
        XCTAssertEqual(breakdown.sources.first?.projectAttribution, .unavailable)
        XCTAssertEqual(breakdown.machines.count, 1)
        XCTAssertEqual(breakdown.machines.first?.machine, .mac)
        XCTAssertEqual(breakdown.machines.first?.totalTokens, 300)
        XCTAssertEqual(breakdown.machines.first?.sourceCount, 1)
    }

    func testUnsupportedSourceProjectLabelIsNotAttributed() {
        let snapshot = MachineUsageSnapshot(
            generatedAt: Self.now,
            sources: [
                MachineUsageSource(
                    id: "codex-source",
                    machine: "mac",
                    account: "personal",
                    agent: "codex",
                    lastSyncAt: Self.now
                ),
            ],
            rows: [
                Self.row(sourceID: "codex-source", date: "2026-03-07", project: "unexpected", tokens: 10, cost: 1),
            ]
        )

        let breakdown = MachineUsageBreakdownAggregator.make(
            snapshot: snapshot,
            period: .today,
            now: Self.now
        )

        XCTAssertTrue(breakdown.projects.isEmpty)
        XCTAssertEqual(breakdown.attributedRowCount, 0)
        XCTAssertEqual(breakdown.unsupportedSourceCount, 1)
    }

    func testProjectCatalogCollapsesWorktreeLabelsIntoCanonicalProject() {
        let snapshot = MachineUsageSnapshot(
            generatedAt: Self.now,
            sources: [
                MachineUsageSource(
                    id: "claude-source",
                    machine: "mac",
                    account: "work",
                    agent: "claude",
                    lastSyncAt: Self.now
                ),
            ],
            rows: [
                Self.row(sourceID: "claude-source", date: "2026-03-07", project: "main-copy", tokens: 10, cost: 1),
                Self.row(sourceID: "claude-source", date: "2026-03-07", project: "feature-copy", tokens: 20, cost: 2),
            ]
        )
        let catalog = MachineUsageProjectCatalog(resolutions: [
            "main-copy": .init(canonicalProject: "canonical-project", worktree: "main-copy"),
            "feature-copy": .init(canonicalProject: "canonical-project", worktree: "feature-copy"),
        ])

        let breakdown = MachineUsageBreakdownAggregator.make(
            snapshot: snapshot,
            period: .today,
            projectCatalog: catalog,
            now: Self.now
        )

        XCTAssertEqual(breakdown.projects.count, 1)
        XCTAssertEqual(breakdown.projects[0].name, "canonical-project")
        XCTAssertEqual(breakdown.projects[0].totalTokens, 30)
        XCTAssertEqual(breakdown.projects[0].costUSD, 3)
        XCTAssertEqual(breakdown.projects[0].rowCount, 2)
        XCTAssertEqual(breakdown.projects[0].worktrees, ["feature-copy", "main-copy"])
    }

    func testLocalWorktreeCatalogRejectsAmbiguousLabels() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenUsageTests.Worktrees.\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        for repository in ["repo-one", "repo-two"] {
            let metadata = root
                .appendingPathComponent(repository)
                .appendingPathComponent(".git/worktrees/shared")
            try FileManager.default.createDirectory(at: metadata, withIntermediateDirectories: true)
            let worktree = root.appendingPathComponent("worktrees/\(repository)/shared")
            try "\(worktree.appendingPathComponent(".git").path)\n"
                .write(to: metadata.appendingPathComponent("gitdir"), atomically: true, encoding: .utf8)
        }

        let catalog = LocalGitWorktreeCatalog.discover(projectsRoot: root)

        XCTAssertEqual(catalog.resolve("repo-one").canonicalProject, "repo-one")
        XCTAssertNil(catalog.resolutions["shared"], "an ambiguous basename must never choose a repo")
    }

    func testEncodedHomePathResolvesWithoutDisplayingThePath() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenUsageTests.EncodedProjects.\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = root.appendingPathComponent("workspace/example-repository")
        try FileManager.default.createDirectory(
            at: repository.appendingPathComponent(".git"),
            withIntermediateDirectories: true
        )
        let label = repository.path.replacingOccurrences(of: "/", with: "-")

        let catalog = LocalGitWorktreeCatalog.discover(
            projectsRoot: root.appendingPathComponent("Projects"),
            projectLabels: [label],
            homeDirectory: root
        )

        XCTAssertEqual(catalog.resolve(label).canonicalProject, "example-repository")
        XCTAssertEqual(catalog.resolve("-projects-example-repository").canonicalProject, "example-repository")
    }

    func testUnmatchedPathDerivedProjectUsesStablePrivateLabel() {
        let raw = "-home-person-private-client-repository"

        let first = MachineUsageProjectCatalog.empty.resolve(raw)
        let second = MachineUsageProjectCatalog.empty.resolve(raw)

        XCTAssertEqual(first, second)
        XCTAssertTrue(first.canonicalProject.hasPrefix("Private project "))
        XCTAssertFalse(first.canonicalProject.contains("person"))
        XCTAssertFalse(first.canonicalProject.contains("client"))
        XCTAssertFalse(first.canonicalProject.contains("repository"))
    }

    func testProtectedHomeFolderIsNeverResolved() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenUsageTests.ProtectedProjects.\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = root.appendingPathComponent("Documents/private-repository")
        try FileManager.default.createDirectory(
            at: repository.appendingPathComponent(".git"),
            withIntermediateDirectories: true
        )
        let label = repository.path.replacingOccurrences(of: "/", with: "-")

        let catalog = LocalGitWorktreeCatalog.discover(
            projectsRoot: root.appendingPathComponent("Projects"),
            projectLabels: [label],
            homeDirectory: root
        )

        XCTAssertTrue(catalog.resolve(label).canonicalProject.hasPrefix("Private project "))
    }

    func testEndpointRequiresCredentialFreeHTTPSURL() throws {
        XCTAssertNil(try MachineUsageEndpoint.url(from: "  "))
        XCTAssertNotNil(try MachineUsageEndpoint.url(from: "https://example.invalid/data.json"))
        XCTAssertThrowsError(try MachineUsageEndpoint.url(from: "http://example.invalid/data.json"))
        XCTAssertThrowsError(try MachineUsageEndpoint.url(from: "https://user:secret@example.invalid/data.json"))
        XCTAssertThrowsError(try MachineUsageEndpoint.url(from: "https://example.invalid/data.json?token=value"))
        XCTAssertThrowsError(try MachineUsageEndpoint.url(from: "not a url"))
    }

    func testClientUsesBoundedTimeoutAndPrivacySafeLogTargetAndError() async throws {
        struct TransportFailure: Error {}
        let http = RoutingHTTPClient { _ in throw TransportFailure() }
        let client = LiveMachineUsageClient(http: http)
        let url = URL(string: "https://example.invalid/private/data.json")!

        do {
            _ = try await client.fetchSnapshot(from: url)
            XCTFail("Expected request to fail")
        } catch {
            let message = error.localizedDescription
            XCTAssertFalse(message.contains("example.invalid"), message)
            XCTAssertFalse(message.contains("/private/data.json"), message)
        }

        let request = try XCTUnwrap(http.requests.first)
        XCTAssertLessThanOrEqual(request.timeout, 8)
        XCTAssertEqual(request.logTarget, "Usage Hub snapshot")
        XCTAssertFalse(request.logsErrorResponseBody)
        XCTAssertFalse(request.logTarget.contains("example.invalid"))
    }

    func testCacheRestoresLastGoodSnapshot() throws {
        let defaults = makeUserDefaults("machine-cache-restore")
        let snapshot = try MachineUsageCodec.decode(Data(Self.fixtureJSON.utf8))
        let savedAt = OpenUsageISO8601.date(from: "2026-03-08T04:31:00Z")!
        MachineUsageCache(defaults: defaults).store(snapshot, savedAt: savedAt)

        let store = MachineUsageStore(client: MachineUsageClientStub([]), defaults: defaults, now: { savedAt })

        XCTAssertEqual(store.snapshot, snapshot)
        XCTAssertTrue(store.isShowingPersistedCache)
        XCTAssertNil(store.lastRefreshAt)
    }

    func testRefreshFailurePreservesLastGoodDataAndUsesGenericError() async throws {
        let defaults = makeUserDefaults("machine-refresh-failure")
        defaults.set(true, forKey: MachineUsageSetting.showKey)
        defaults.set("https://example.invalid/data.json", forKey: MachineUsageSetting.endpointKey)
        let snapshot = try MachineUsageCodec.decode(Data(Self.fixtureJSON.utf8))
        let stub = MachineUsageClientStub([.success(snapshot), .failure(.unavailable)])
        let now = OpenUsageISO8601.date(from: "2026-03-08T04:31:00Z")!
        let store = MachineUsageStore(client: stub, defaults: defaults, now: { now })

        await store.refresh(force: true)
        await store.refresh(force: true)

        XCTAssertEqual(store.snapshot, snapshot)
        XCTAssertEqual(store.errorMessage, "Machine usage is temporarily unavailable.")
        XCTAssertTrue(store.isShowingPersistedCache)
        XCTAssertFalse(store.errorMessage?.contains("example.invalid") ?? true)
    }

    func testForceRefreshBypassesSessionFreshness() async throws {
        let defaults = makeUserDefaults("machine-force-refresh")
        defaults.set(true, forKey: MachineUsageSetting.showKey)
        defaults.set("https://example.invalid/data.json", forKey: MachineUsageSetting.endpointKey)
        let first = try MachineUsageCodec.decode(Data(Self.fixtureJSON.utf8))
        var second = first
        second.generatedAt = second.generatedAt.addingTimeInterval(60)
        let stub = MachineUsageClientStub([.success(first), .success(second)])
        let now = OpenUsageISO8601.date(from: "2026-03-08T04:31:00Z")!
        let store = MachineUsageStore(client: stub, defaults: defaults, now: { now })

        await store.refresh(force: true)
        await store.refresh()
        await store.refresh(force: true)

        let callCount = await stub.currentCallCount()
        XCTAssertEqual(callCount, 2)
        XCTAssertEqual(store.snapshot?.generatedAt, second.generatedAt)
    }

    private func makeUserDefaults(_ name: String) -> UserDefaults {
        let suiteName = "OpenUsageTests.MachineUsage.\(name).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    private static func row(
        sourceID: String,
        date: String,
        project: String? = nil,
        tokens: Int64,
        cost: Double
    ) -> MachineUsageRow {
        MachineUsageRow(
            sourceID: sourceID,
            date: date,
            model: "model",
            project: project,
            inputTokens: tokens,
            outputTokens: 0,
            cacheCreationTokens: 0,
            cacheReadTokens: 0,
            totalTokens: tokens,
            costUSD: cost
        )
    }

    private static let fixtureRowCount = 5
    private static let now = OpenUsageISO8601.date(from: "2026-03-08T04:31:00Z")!

    private static let fixtureJSON = #"""
    {
      "generated_at": "2026-03-08T04:29:00Z",
      "sources": [
        {"id":"source-01","machine":"mac","account":"personal","agent":"claude","last_sync_at":"2026-03-08T04:28:00Z"},
        {"id":"source-02","machine":"mac","account":"work","agent":"claude","last_sync_at":"2026-03-08T04:27:00Z"},
        {"id":"source-03","machine":"mac","account":"personal","agent":"codex","last_sync_at":"2026-03-08T04:26:00Z"},
        {"id":"source-04","machine":"vm","account":"personal","agent":"claude","last_sync_at":"2026-03-08T04:25:00Z"},
        {"id":"source-05","machine":"vm","account":"work","agent":"claude","last_sync_at":"2026-03-08T04:24:00Z"},
        {"id":"source-06","machine":"vm","account":"personal","agent":"codex","last_sync_at":"2026-03-08T04:23:00Z"},
        {"id":"source-07","machine":"nia","account":"personal","agent":"codex","last_sync_at":"2026-03-08T04:22:00Z"},
        {"id":"source-08","machine":"nia","account":"personal","agent":"hermes","last_sync_at":"2026-03-08T04:21:00Z"},
        {"id":"source-09","machine":"gilfoyle","account":"personal","agent":"codex","last_sync_at":"2026-03-08T04:20:00Z"},
        {"id":"source-10","machine":"gilfoyle","account":"personal","agent":"hermes","last_sync_at":"2026-03-08T04:19:00Z"},
        {"id":"reader","machine":"mac","account":"reader","agent":"reader","last_sync_at":"2026-03-08T04:29:00Z"}
      ],
      "rows": [
        {"source_id":"source-01","date":"2026-03-07","model":"model","project":"example-project","input_tokens":60,"output_tokens":40,"cache_creation_tokens":0,"cache_read_tokens":0,"total_tokens":100,"cost_usd":1.25},
        {"source_id":"source-02","date":"2026-03-01","model":"model","project":null,"input_tokens":100,"output_tokens":100,"cache_creation_tokens":0,"cache_read_tokens":0,"total_tokens":200,"cost_usd":2.50},
        {"source_id":"source-03","date":"2026-03-08","model":"model","project":"","input_tokens":150,"output_tokens":150,"cache_creation_tokens":0,"cache_read_tokens":0,"total_tokens":300,"cost_usd":3.75},
        {"source_id":"reader","date":"2026-03-07","model":"model","project":null,"input_tokens":500,"output_tokens":500,"cache_creation_tokens":0,"cache_read_tokens":0,"total_tokens":1000,"cost_usd":10.00},
        {"source_id":"missing-source","date":"2026-03-07","model":"model","project":null,"input_tokens":500,"output_tokens":500,"cache_creation_tokens":0,"cache_read_tokens":0,"total_tokens":1000,"cost_usd":10.00}
      ]
    }
    """#
}

private actor MachineUsageClientStub: MachineUsageClient {
    enum StubError: Error {
        case unavailable
    }

    private var results: [Result<MachineUsageSnapshot, StubError>]
    private(set) var callCount = 0

    init(_ results: [Result<MachineUsageSnapshot, StubError>]) {
        self.results = results
    }

    func fetchSnapshot(from _: URL) async throws -> MachineUsageSnapshot {
        callCount += 1
        guard !results.isEmpty else { throw StubError.unavailable }
        return try results.removeFirst().get()
    }

    func currentCallCount() -> Int {
        callCount
    }
}
