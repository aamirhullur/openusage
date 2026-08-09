import Foundation
import Observation

@MainActor
@Observable
final class MachineUsageStore {
    private let client: any MachineUsageClient
    private let defaults: UserDefaults
    private let cache: MachineUsageCache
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
        now: @escaping () -> Date = Date.init
    ) {
        self.client = client
        self.defaults = defaults
        self.cache = cache ?? MachineUsageCache(defaults: defaults)
        self.now = now
        if let cached = self.cache.load() {
            snapshot = cached.snapshot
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

    func isStale(at date: Date = Date()) -> Bool {
        guard let snapshot else { return false }
        return !isConfigured
            || errorMessage != nil
            || date.timeIntervalSince(snapshot.generatedAt) > RefreshSetting.interval * 2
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
