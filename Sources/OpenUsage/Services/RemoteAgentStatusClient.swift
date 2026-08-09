import Foundation

protocol RemoteAgentStatusClient: Sendable {
    func fetchSnapshot(from url: URL) async throws -> RemoteAgentStatusSnapshot
}

struct LiveRemoteAgentStatusClient: RemoteAgentStatusClient {
    private let http: any HTTPClient

    init(http: any HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    func fetchSnapshot(from url: URL) async throws -> RemoteAgentStatusSnapshot {
        let request = HTTPRequest(
            method: "GET",
            url: url,
            headers: ["Accept": "application/json"],
            timeout: 5,
            logLabel: "Remote agent status snapshot",
            logsErrorResponseBody: false
        )
        do {
            let response = try await http.send(request)
            guard (200..<300).contains(response.statusCode) else {
                AppLog.warn(.http, "Remote agent status returned HTTP \(response.statusCode)")
                throw RemoteAgentStatusError.httpStatus(response.statusCode)
            }
            do {
                return try RemoteAgentStatusCodec.decode(response.body)
            } catch {
                AppLog.warn(.http, "Remote agent status could not be decoded")
                throw RemoteAgentStatusError.invalidSnapshot
            }
        } catch let error as RemoteAgentStatusError {
            throw error
        } catch {
            AppLog.warn(.http, "Remote agent status request failed")
            throw RemoteAgentStatusError.unavailable
        }
    }
}

enum RemoteAgentStatusError: Error, LocalizedError, Equatable {
    case unavailable
    case httpStatus(Int)
    case invalidSnapshot
    case staleSnapshot

    var errorDescription: String? {
        switch self {
        case .unavailable:
            "Remote agent status is unavailable."
        case let .httpStatus(status):
            "Remote agent status returned HTTP \(status)."
        case .invalidSnapshot:
            "Remote agent status data is invalid."
        case .staleSnapshot:
            "Remote agent status is stale."
        }
    }
}

enum RemoteAgentStatusEndpoint {
    static func siblingURL(fromMachineUsageValue rawValue: String) throws -> URL? {
        guard let usageURL = try MachineUsageEndpoint.url(from: rawValue) else { return nil }
        return usageURL.deletingLastPathComponent().appendingPathComponent("agent-status.json")
    }
}
