import AppKit
import CryptoKit
import Foundation

protocol LocalAgentSessionScanning: Sendable {
    func scan(now: Date) -> [AgentSession]
}

struct LiveLocalAgentSessionScanner: LocalAgentSessionScanning {
    let maxProcessCount: Int

    init(maxProcessCount: Int = 64) {
        self.maxProcessCount = maxProcessCount
    }

    func scan(now: Date = Date()) -> [AgentSession] {
        #if canImport(Darwin)
        let records = DarwinProcessEnumerator.all(maxCount: maxProcessCount)
        let encodedPaths = records.compactMap(\.cwd).map(Self.encodedPath)
        let catalog = LocalGitWorktreeCatalog.discover(projectLabels: encodedPaths)
        return records.compactMap { record in
            guard let provider = Self.provider(for: record.executablePath) else { return nil }
            let project = record.cwd.map { catalog.resolve(Self.encodedPath($0)) }
            return AgentSession(
                id: Self.sessionID(machineID: "mac", provider: provider, pid: record.pid, startedAt: record.startedAt),
                provider: provider,
                state: .running,
                origin: .local,
                machineID: "mac",
                machineName: "Mac",
                projectName: project?.canonicalProject,
                worktreeName: project?.worktree,
                startedAt: record.startedAt,
                lastSeenAt: now,
                ownerPID: Self.ownerApplicationPID(startingAt: record.pid)
            )
        }.sorted(by: Self.sort)
        #else
        return []
        #endif
    }

    static func provider(for executablePath: String) -> AgentSessionProvider? {
        AgentSessionProvider(rawValue: URL(fileURLWithPath: executablePath).lastPathComponent)
    }

    static func encodedPath(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path.replacingOccurrences(of: "/", with: "-")
    }

    static func sessionID(machineID: String, provider: AgentSessionProvider, pid: Int32, startedAt: Date) -> String {
        let raw = "\(machineID)|\(provider.rawValue)|\(pid)|\(startedAt.timeIntervalSince1970)"
        let digest = SHA256.hash(data: Data(raw.utf8)).prefix(6)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func sort(_ lhs: AgentSession, _ rhs: AgentSession) -> Bool {
        if lhs.machineName != rhs.machineName { return lhs.machineName < rhs.machineName }
        if lhs.provider != rhs.provider { return lhs.provider.rawValue < rhs.provider.rawValue }
        return (lhs.startedAt ?? .distantPast) > (rhs.startedAt ?? .distantPast)
    }

    static func activate(_ session: AgentSession) -> Bool {
        guard session.origin == .local, let ownerPID = session.ownerPID,
              let app = NSRunningApplication(processIdentifier: ownerPID)
        else { return false }
        return app.activate(options: [.activateAllWindows])
    }

    private static func ownerApplicationPID(startingAt pid: Int32) -> Int32? {
        guard var current = DarwinProcessEnumerator.bsdInfo(pid: pid)?.ppid else { return nil }
        var visited = Set<Int32>()
        for _ in 0..<20 where current > 1 && visited.insert(current).inserted {
            if let path = DarwinProcessEnumerator.executablePath(pid: current),
               isOwningAppExecutablePath(path)
            {
                return current
            }
            guard let parent = DarwinProcessEnumerator.bsdInfo(pid: current)?.ppid else { break }
            current = parent
        }
        return nil
    }

    /// Pure path check so the background scanner never calls AppKit. Activation itself remains a
    /// main-actor, explicit user action in `activate(_:)`.
    static func isOwningAppExecutablePath(_ path: String) -> Bool {
        path.lowercased().contains(".app/contents/macos/")
    }
}

enum TailscaleStatusParser {
    struct Peer: Equatable, Sendable {
        let hostName: String
        let online: Bool
        let lastSeenAt: Date?
    }

    private struct Status: Decodable {
        let version: String?
        let backendState: String?
        let selfPayload: SelfPayload?
        let peer: [String: PeerPayload]?

        enum CodingKeys: String, CodingKey {
            case version = "Version"
            case backendState = "BackendState"
            case selfPayload = "Self"
            case peer = "Peer"
        }
    }

    private struct SelfPayload: Decodable {}

    private struct PeerPayload: Decodable {
        let hostName: String?
        let dnsName: String?
        let online: Bool?
        let lastSeen: String?

        enum CodingKeys: String, CodingKey {
            case hostName = "HostName"
            case dnsName = "DNSName"
            case online = "Online"
            case lastSeen = "LastSeen"
        }
    }

    static func parse(_ data: Data) -> [Peer]? {
        guard let status = try? JSONDecoder().decode(Status.self, from: data),
              status.version != nil,
              status.backendState == nil || status.backendState == "Running",
              status.selfPayload != nil
        else { return nil }
        return (status.peer ?? [:]).values.compactMap { payload in
            let raw = payload.hostName?.nilIfEmpty
                ?? payload.dnsName?.split(separator: ".").first.map(String.init)
            guard let raw else { return nil }
            return Peer(
                hostName: raw,
                online: payload.online == true,
                lastSeenAt: payload.lastSeen.flatMap(OpenUsageISO8601.date)
            )
        }.sorted { $0.hostName.localizedCaseInsensitiveCompare($1.hostName) == .orderedAscending }
    }
}

struct TailscaleHostDiscovery: Sendable {
    let runner: any ProcessRunning

    init(runner: any ProcessRunning = SystemProcessRunner()) {
        self.runner = runner
    }

    func discover(allowlist: Set<String>) -> [AgentHostStatus] {
        guard !allowlist.isEmpty else { return [] }
        for binary in binaryCandidates where FileManager.default.isExecutableFile(atPath: binary) {
            guard let result = try? runner.run(
                executable: binary,
                arguments: ["status", "--json"],
                environment: ["SHLVL": "1"],
                timeout: 3
            ), result.succeeded,
            result.stdout.utf8.count <= 1_000_000,
            let peers = TailscaleStatusParser.parse(Data(result.stdout.utf8))
            else { continue }
            return Self.approvedHosts(peers: peers, allowlist: allowlist)
        }
        return allowlist.sorted().map {
            AgentHostStatus(
                id: Self.hostID($0),
                name: Self.displayName($0),
                availability: .unavailable,
                lastSeenAt: nil
            )
        }
    }

    static func approvedHosts(
        peers: [TailscaleStatusParser.Peer],
        allowlist: Set<String>
    ) -> [AgentHostStatus] {
        peers.compactMap { peer in
                guard let approved = allowlist.first(where: {
                    $0.caseInsensitiveCompare(peer.hostName) == .orderedSame
                }) else { return nil }
                return AgentHostStatus(
                    id: Self.hostID(approved),
                    name: Self.displayName(approved),
                    availability: peer.online ? .online : .offline,
                    lastSeenAt: peer.lastSeenAt
                )
        }
    }

    private var binaryCandidates: [String] {
        ["/usr/local/bin/tailscale", "/opt/homebrew/bin/tailscale", "/Applications/Tailscale.app/Contents/MacOS/Tailscale"]
    }

    static func hostID(_ host: String) -> String {
        let lowercased = host.lowercased()
        if lowercased.contains("hermes") { return "hermes-vm" }
        if lowercased.contains("nia") { return "nia" }
        if lowercased.contains("gilfoyle") { return "gilfoyle" }
        let digest = SHA256.hash(data: Data(host.lowercased().utf8)).prefix(4)
        return "remote-" + digest.map { String(format: "%02x", $0) }.joined()
    }

    static func displayName(_ host: String) -> String {
        let lowercased = host.lowercased()
        if lowercased.contains("hermes") { return "Hermes VM" }
        if lowercased.contains("nia") { return "Nia" }
        if lowercased.contains("gilfoyle") { return "Gilfoyle" }
        let short = host.split(separator: ".").first.map(String.init) ?? "Remote Mac"
        return short.replacingOccurrences(of: "-", with: " ")
            .split(separator: " ").map { $0.capitalized }.joined(separator: " ")
    }
}

enum SSHSessionProbe {
    /// The pipeline is fixed source, never interpolated user input. `head` bounds remote output
    /// before it crosses SSH rather than only rejecting an oversized response after allocation.
    static let fixedCommand = "ps -axo pid=,ppid=,lstart=,comm= | head -n 128"

    static func sanitizedAlias(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil,
              !trimmed.lowercased().contains("admin"),
              trimmed.lowercased() != "runner"
        else { return nil }
        return trimmed
    }

    static func arguments(alias: String) -> [String]? {
        guard let alias = sanitizedAlias(alias) else { return nil }
        return [
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=3",
            "-o", "ConnectionAttempts=1",
            "-o", "StrictHostKeyChecking=yes",
            alias,
            fixedCommand,
        ]
    }

    static func parse(_ output: String, machineID: String, machineName: String, now: Date) -> [AgentSession] {
        output.split(whereSeparator: \.isNewline).prefix(128).compactMap { line in
            let fields = line.split(maxSplits: 7, omittingEmptySubsequences: true, whereSeparator: \.isWhitespace)
            guard fields.count == 8,
                  let pid = Int32(fields[0]),
                  let command = fields.last,
                  let provider = AgentSessionProvider(rawValue: URL(fileURLWithPath: String(command)).lastPathComponent)
            else { return nil }
            let dateText = fields[2...6].joined(separator: " ")
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "EEE MMM d HH:mm:ss yyyy"
            let startedAt = formatter.date(from: dateText)
            return AgentSession(
                id: LiveLocalAgentSessionScanner.sessionID(
                    machineID: machineID, provider: provider, pid: pid, startedAt: startedAt ?? .distantPast
                ),
                provider: provider,
                state: .running,
                origin: .ssh,
                machineID: machineID,
                machineName: machineName,
                projectName: nil,
                worktreeName: nil,
                startedAt: startedAt,
                lastSeenAt: now,
                ownerPID: nil
            )
        }
    }
}

struct SSHAgentSessionDiscovery: Sendable {
    let runner: any ProcessRunning

    init(runner: any ProcessRunning = SystemProcessRunner()) {
        self.runner = runner
    }

    func discover(alias: String, machineID: String, machineName: String, now: Date) -> [AgentSession] {
        guard let arguments = SSHSessionProbe.arguments(alias: alias),
              let result = try? runner.run(
                executable: "/usr/bin/ssh", arguments: arguments, environment: [:], timeout: 5
              ), result.succeeded,
              result.stdout.utf8.count <= 256_000
        else { return [] }
        return SSHSessionProbe.parse(result.stdout, machineID: machineID, machineName: machineName, now: now)
    }
}
