import Foundation
import Observation

@MainActor
@Observable
final class MachineUsageStore {
    private let client: any MachineUsageClient
    private let defaults: UserDefaults
    private let cache: MachineUsageCache
    private var projectCatalog: MachineUsageProjectCatalog
    private let usesInjectedProjectCatalog: Bool
    private let now: () -> Date
    private var sessionFetchAt: Date?

    var snapshot: MachineUsageSnapshot?
    var isRefreshing = false
    var lastRefreshAt: Date?
    var errorMessage: String?
    private(set) var isShowingPersistedCache = false

    init(
        client: any MachineUsageClient = LiveMachineUsageClient(),
        defaults: UserDefaults = .standard,
        cache: MachineUsageCache? = nil,
        projectCatalog: MachineUsageProjectCatalog? = nil,
        now: @escaping () -> Date = Date.init
    ) {
        self.client = client
        self.defaults = defaults
        self.cache = cache ?? MachineUsageCache(defaults: defaults)
        let cachedSnapshot = self.cache.load()?.snapshot
        self.usesInjectedProjectCatalog = projectCatalog != nil
        self.projectCatalog = projectCatalog ?? LocalGitWorktreeCatalog.discover(
            projectLabels: cachedSnapshot?.rows.compactMap(\.project) ?? []
        )
        self.now = now
        if let cachedSnapshot {
            snapshot = cachedSnapshot
            isShowingPersistedCache = true
        }
    }

    var isEnabled: Bool {
        defaults.bool(forKey: MachineUsageSetting.showKey, default: true)
    }

    var isConfigured: Bool {
        (try? configuredURL()) != nil
    }

    func summaries(for period: MachineUsagePeriod, now: Date = Date()) -> [MachineUsageSummary] {
        guard let snapshot else {
            return MachineUsageMachine.allCases.map {
                MachineUsageSummary(
                    machine: $0,
                    totalTokens: 0,
                    costUSD: 0,
                    sourceCount: 0,
                    pendingSourceCount: 0,
                    oldestSourceSyncAt: nil
                )
            }
        }
        return MachineUsageAggregator.summaries(snapshot: snapshot, period: period, now: now)
    }

    func breakdown(
        for period: MachineUsagePeriod,
        now: Date = Date()
    ) -> MachineUsageBreakdown? {
        guard let snapshot else { return nil }
        return MachineUsageBreakdownAggregator.make(
            snapshot: snapshot,
            period: period,
            projectCatalog: projectCatalog,
            now: now
        )
    }

    /// How old the hub snapshot may grow before it reads as outdated. The hub publishes on its own
    /// cadence, independent of this app's refresh timer, so the bar is sized for a slow producer:
    /// refetching cannot make the published file younger, and judging it against the app's five-minute
    /// interval kept the badge orange even when every fetch succeeded.
    static let snapshotStaleAfter: TimeInterval = 45 * 60

    func isStale(at date: Date = Date()) -> Bool {
        guard let snapshot else { return false }
        return !isConfigured
            || errorMessage != nil
            || date.timeIntervalSince(snapshot.generatedAt) > Self.snapshotStaleAfter
    }

    /// The single freshness verdict the Fleet machines header renders, so the view holds no branching
    /// tuple. Ordered by precedence: a first refresh with no data yet, an unset endpoint, a refresh
    /// error, a stale snapshot, then the live snapshot's age.
    func freshness(at now: Date = Date()) -> MachineUsageFreshness {
        if isRefreshing, snapshot == nil { return .refreshing }
        if !isConfigured { return .unconfigured }
        if let error = errorMessage { return .error(error) }
        guard let snapshot else { return .none }
        if isStale(at: now) { return .stale(snapshot.generatedAt) }
        return .fresh(snapshot.generatedAt)
    }

    func refresh(force: Bool = false) async {
        guard isEnabled, !isRefreshing else { return }

        let url: URL
        do {
            guard let configured = try configuredURL() else {
                errorMessage = nil
                return
            }
            url = configured
        } catch {
            errorMessage = MachineUsageEndpointError.invalid.localizedDescription
            return
        }

        let current = now()
        if !force,
           let sessionFetchAt,
           current.timeIntervalSince(sessionFetchAt) < RefreshSetting.interval {
            return
        }

        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let fresh = try await client.fetchSnapshot(from: url)
            snapshot = fresh
            if !usesInjectedProjectCatalog {
                projectCatalog = LocalGitWorktreeCatalog.discover(
                    projectLabels: fresh.rows.compactMap(\.project)
                )
            }
            lastRefreshAt = current
            sessionFetchAt = current
            errorMessage = nil
            isShowingPersistedCache = false
            cache.store(fresh, savedAt: current)
        } catch let error as MachineUsageClientError {
            errorMessage = error.localizedDescription
            isShowingPersistedCache = snapshot != nil
        } catch {
            errorMessage = MachineUsageClientError.unavailable.localizedDescription
            isShowingPersistedCache = snapshot != nil
        }
    }

    private func configuredURL() throws -> URL? {
        try MachineUsageEndpoint.url(from: defaults.string(forKey: MachineUsageSetting.endpointKey) ?? "")
    }
}
