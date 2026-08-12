import Foundation
import Observation

@MainActor
@Observable
final class AgentSessionStore {
    typealias LocalScan = @Sendable (Date) -> [AgentSession]
    typealias HostScan = @Sendable (Set<String>) -> [AgentHostStatus]
    typealias SSHScan = @Sendable (String, String, String, Date) -> [AgentSession]

    private let defaults: UserDefaults
    private let localScan: LocalScan
    private let hostScan: HostScan
    private let sshScan: SSHScan
    private let now: @Sendable () -> Date
    private var sessionFetchAt: Date?

    var snapshot: AgentSessionSnapshot?
    var isRefreshing = false
    var lastRefreshAt: Date?
    var errorMessage: String?

    init(
        defaults: UserDefaults = .standard,
        localScan: @escaping LocalScan = { LiveLocalAgentSessionScanner().scan(now: $0) },
        hostScan: @escaping HostScan = { TailscaleHostDiscovery().discover(allowlist: $0) },
        sshScan: @escaping SSHScan = { alias, machineID, machineName, now in
            SSHAgentSessionDiscovery().discover(
                alias: alias, machineID: machineID, machineName: machineName, now: now
            )
        },
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.defaults = defaults
        self.localScan = localScan
        self.hostScan = hostScan
        self.sshScan = sshScan
        self.now = now
    }

    var isEnabled: Bool {
        defaults.bool(forKey: AgentSessionSetting.showKey, default: true)
    }

    var isRemoteConfigured: Bool {
        defaults.bool(forKey: AgentSessionSetting.tailscaleEnabledKey)
            || defaults.bool(forKey: AgentSessionSetting.sshEnabledKey)
    }

    /// Every discovered CLI session, of any origin (local plus SSH). "Live" everywhere in the UI counts
    /// these; running remote agents are status only and never count here.
    var liveSessions: [AgentSession] {
        snapshot?.sessions ?? []
    }

    /// Only the sessions running on this Mac.
    var localSessions: [AgentSession] {
        liveSessions.filter { $0.origin == .local }
    }

    /// The discovered sessions running on a given host, used for the machine row's live chip.
    func sessions(onMachine machineID: String) -> [AgentSession] {
        liveSessions.filter { $0.machineID == machineID }
    }

    func refresh(force: Bool = false) async {
        // Disabling the feature must not leave a stale session list behind. Clear it here so the next
        // refresh (periodic or a toggle-driven one) empties what the dashboard and Fleet screen show.
        guard isEnabled else {
            snapshot = nil
            lastRefreshAt = nil
            sessionFetchAt = nil
            errorMessage = nil
            return
        }
        guard !isRefreshing else { return }
        let current = now()
        if !force, let sessionFetchAt, current.timeIntervalSince(sessionFetchAt) < 30 { return }

        let tailscaleEnabled = defaults.bool(forKey: AgentSessionSetting.tailscaleEnabledKey)
        let sshEnabled = defaults.bool(forKey: AgentSessionSetting.sshEnabledKey)
        let allowlist = Self.hostAllowlist(
            defaults.string(forKey: AgentSessionSetting.tailscaleHostsKey) ?? ""
        )
        let sshAlias = defaults.string(forKey: AgentSessionSetting.sshAliasKey) ?? ""
        let localScan = self.localScan
        let hostScan = self.hostScan
        let sshScan = self.sshScan

        isRefreshing = true
        defer { isRefreshing = false }
        let result = await Task.detached(priority: .utility) {
            var sessions = localScan(current)
            var hosts = [AgentHostStatus(
                id: "mac", name: "Mac", availability: .online, lastSeenAt: current
            )]

            if tailscaleEnabled {
                hosts.append(contentsOf: hostScan(allowlist))
            }
            if sshEnabled, let alias = SSHSessionProbe.sanitizedAlias(sshAlias) {
                let machineID = TailscaleHostDiscovery.hostID(alias)
                let machineName = TailscaleHostDiscovery.displayName(alias)
                let remoteSessions = sshScan(alias, machineID, machineName, current)
                sessions.append(contentsOf: remoteSessions)
                if !remoteSessions.isEmpty {
                    hosts.removeAll { $0.id == machineID }
                    hosts.append(AgentHostStatus(
                        id: machineID,
                        name: machineName,
                        availability: .online,
                        lastSeenAt: current
                    ))
                } else if !hosts.contains(where: { $0.id == machineID }) {
                    hosts.append(AgentHostStatus(
                        id: machineID,
                        name: machineName,
                        availability: .unavailable,
                        lastSeenAt: nil
                    ))
                }
            }
            return AgentSessionSnapshot(
                generatedAt: current,
                sessions: sessions.sorted(by: LiveLocalAgentSessionScanner.sort),
                hosts: hosts.sorted { $0.name < $1.name }
            )
        }.value

        snapshot = result
        lastRefreshAt = current
        sessionFetchAt = current
        errorMessage = nil
    }

    func activate(_ session: AgentSession) -> Bool {
        LiveLocalAgentSessionScanner.activate(session)
    }

    static func hostAllowlist(_ raw: String) -> Set<String> {
        Set(raw.split(separator: ",").compactMap { part in
            let value = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard SSHSessionProbe.sanitizedAlias(value) != nil else { return nil }
            return value
        })
    }
}
