import Foundation

enum RemoteAgentID: String, CaseIterable, Codable, Identifiable, Sendable {
    case nia
    case gilfoyle

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum RemoteAgentActivity: String, Codable, Sendable {
    case running
    case idle
    case unavailable
}

enum RemoteAgentHealth: String, Codable, Sendable {
    case healthy
    case degraded
    case offline
    case unavailable
}

struct RemoteAgentStatus: Identifiable, Equatable, Sendable {
    let agent: RemoteAgentID
    let activity: RemoteAgentActivity
    let health: RemoteAgentHealth
    let projectName: String?
    let startedAt: Date?
    let lastSeenAt: Date?

    var id: String { agent.id }

    static func unavailable(_ agent: RemoteAgentID) -> RemoteAgentStatus {
        RemoteAgentStatus(
            agent: agent,
            activity: .unavailable,
            health: .unavailable,
            projectName: nil,
            startedAt: nil,
            lastSeenAt: nil
        )
    }
}

struct RemoteAgentStatusSnapshot: Equatable, Sendable {
    let generatedAt: Date
    let agents: [RemoteAgentStatus]

    var completeAgents: [RemoteAgentStatus] {
        let byID = Dictionary(agents.map { ($0.agent, $0) }, uniquingKeysWith: { first, _ in first })
        return RemoteAgentID.allCases.map { byID[$0] ?? .unavailable($0) }
    }
}

enum RemoteAgentStatusCodec {
    private struct WireSnapshot: Decodable {
        let schemaVersion: Int
        let generatedAt: String
        let agents: [WireAgent]

        enum CodingKeys: String, CodingKey {
            case schemaVersion = "schema_version"
            case generatedAt = "generated_at"
            case agents
        }
    }

    private struct WireAgent: Decodable {
        let id: String
        let activity: String
        let health: String
        let project: String?
        let startedAt: String?
        let lastSeenAt: String?

        enum CodingKeys: String, CodingKey {
            case id, activity, health, project
            case startedAt = "started_at"
            case lastSeenAt = "last_seen_at"
        }
    }

    static func decode(_ data: Data) throws -> RemoteAgentStatusSnapshot {
        guard data.count <= 64 * 1024 else { throw RemoteAgentStatusError.invalidSnapshot }
        let wire = try JSONDecoder().decode(WireSnapshot.self, from: data)
        guard wire.schemaVersion == 1,
              let generatedAt = OpenUsageISO8601.date(from: wire.generatedAt),
              wire.agents.count <= 8
        else { throw RemoteAgentStatusError.invalidSnapshot }

        var seen = Set<RemoteAgentID>()
        let agents = wire.agents.compactMap { item -> RemoteAgentStatus? in
            guard let agent = RemoteAgentID(rawValue: item.id), seen.insert(agent).inserted,
                  let activity = RemoteAgentActivity(rawValue: item.activity),
                  let health = RemoteAgentHealth(rawValue: item.health),
                  let startedAt = parseOptionalDate(item.startedAt),
                  let lastSeenAt = parseOptionalDate(item.lastSeenAt)
            else { return nil }
            return RemoteAgentStatus(
                agent: agent,
                activity: activity,
                health: health,
                projectName: safeProjectLabel(item.project),
                startedAt: startedAt,
                lastSeenAt: lastSeenAt
            )
        }
        return RemoteAgentStatusSnapshot(generatedAt: generatedAt, agents: agents)
    }

    private static func parseOptionalDate(_ raw: String?) -> Date?? {
        guard let raw else { return .some(nil) }
        guard let date = OpenUsageISO8601.date(from: raw) else { return nil }
        return .some(date)
    }

    static func safeProjectLabel(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty,
              value.utf8.count <= 80,
              !value.contains("/"),
              !value.contains("\\"),
              !value.hasPrefix("~"),
              value.range(of: #"^[A-Za-z0-9][A-Za-z0-9._ -]{0,79}$"#, options: .regularExpression) != nil
        else { return nil }
        return value
    }
}
