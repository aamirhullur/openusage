import Foundation

enum AgentSessionProvider: String, Codable, CaseIterable, Sendable {
    case claude
    case codex

    var title: String { rawValue.capitalized }
    var symbolName: String {
        switch self {
        case .claude: "sparkle"
        case .codex: "brain.head.profile"
        }
    }
}

enum AgentSessionState: String, Codable, Sendable {
    case running
    case idle
}

enum AgentSessionOrigin: String, Codable, Sendable {
    case local
    case ssh
}

/// Privacy-safe presentation record. Raw working directories, command lines, transcript paths,
/// account identifiers, and remote addresses never cross the scanner boundary.
struct AgentSession: Identifiable, Equatable, Sendable {
    let id: String
    let provider: AgentSessionProvider
    let state: AgentSessionState
    let origin: AgentSessionOrigin
    let machineID: String
    let machineName: String
    let projectName: String?
    let worktreeName: String?
    let startedAt: Date?
    let lastSeenAt: Date
    /// Local process owner used only for an explicit focus action. Never persisted or displayed.
    let ownerPID: Int32?
}

struct AgentHostStatus: Identifiable, Equatable, Sendable {
    enum Availability: String, Sendable {
        case online
        case offline
        case unavailable
    }

    let id: String
    let name: String
    let availability: Availability
    let lastSeenAt: Date?
}

struct AgentSessionSnapshot: Equatable, Sendable {
    let generatedAt: Date
    let sessions: [AgentSession]
    let hosts: [AgentHostStatus]
}
