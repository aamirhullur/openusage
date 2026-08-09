import Foundation
import Observation

@MainActor
@Observable
final class RemoteAgentStatusStore {
    private let client: any RemoteAgentStatusClient
    private let defaults: UserDefaults
    private let now: () -> Date
    private var sessionFetchAt: Date?

    var snapshot: RemoteAgentStatusSnapshot?
    var isRefreshing = false
    var lastRefreshAt: Date?
    var errorMessage: String?

    init(
        client: any RemoteAgentStatusClient = LiveRemoteAgentStatusClient(),
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init
    ) {
        self.client = client
        self.defaults = defaults
        self.now = now
    }

    var isConfigured: Bool {
        (try? configuredURL()) != nil
    }

    var agents: [RemoteAgentStatus] {
        snapshot?.completeAgents ?? RemoteAgentID.allCases.map(RemoteAgentStatus.unavailable)
    }

    func isStale(at date: Date = Date()) -> Bool {
        guard let snapshot else { return true }
        return date.timeIntervalSince(snapshot.generatedAt) > RefreshSetting.interval * 2
    }

    func refresh(force: Bool = false) async {
        guard defaults.bool(forKey: AgentSessionSetting.showKey, default: true) else { return }
        let url: URL
        do {
            guard let configured = try configuredURL() else {
                snapshot = nil
                errorMessage = nil
                return
            }
            url = configured
        } catch {
            snapshot = nil
            errorMessage = MachineUsageEndpointError.invalid.localizedDescription
            return
        }

        let current = now()
        if !force, let sessionFetchAt,
           current.timeIntervalSince(sessionFetchAt) < RefreshSetting.interval {
            return
        }

        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let fresh = try await client.fetchSnapshot(from: url)
            guard current.timeIntervalSince(fresh.generatedAt) <= RefreshSetting.interval * 2,
                  fresh.generatedAt.timeIntervalSince(current) <= 5 * 60
            else { throw RemoteAgentStatusError.staleSnapshot }
            snapshot = fresh
            lastRefreshAt = current
            sessionFetchAt = current
            errorMessage = nil
        } catch let error as RemoteAgentStatusError {
            snapshot = nil
            errorMessage = error.localizedDescription
        } catch {
            snapshot = nil
            errorMessage = RemoteAgentStatusError.unavailable.localizedDescription
        }
    }

    private func configuredURL() throws -> URL? {
        try RemoteAgentStatusEndpoint.siblingURL(
            fromMachineUsageValue: defaults.string(forKey: MachineUsageSetting.endpointKey) ?? ""
        )
    }
}
