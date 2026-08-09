import Foundation

protocol MachineUsageClient: Sendable {
    func fetchSnapshot(from url: URL) async throws -> MachineUsageSnapshot
}

struct LiveMachineUsageClient: MachineUsageClient {
    private let http: any HTTPClient

    init(http: any HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    func fetchSnapshot(from url: URL) async throws -> MachineUsageSnapshot {
        let request = HTTPRequest(
            method: "GET",
            url: url,
            headers: ["Accept": "application/json"],
            timeout: 8,
            logLabel: "Usage Hub snapshot",
            logsErrorResponseBody: false
        )

        do {
            let response = try await http.send(request)
            guard (200..<300).contains(response.statusCode) else {
                AppLog.warn(.http, "Usage Hub snapshot returned HTTP \(response.statusCode)")
                throw MachineUsageClientError.httpStatus(response.statusCode)
            }
            do {
                return try MachineUsageCodec.decode(response.body)
            } catch {
                AppLog.warn(.http, "Usage Hub snapshot could not be decoded")
                throw MachineUsageClientError.invalidSnapshot
            }
        } catch let error as MachineUsageClientError {
            throw error
        } catch {
            AppLog.warn(.http, "Usage Hub snapshot request failed")
            throw MachineUsageClientError.unavailable
        }
    }
}

enum MachineUsageClientError: Error, LocalizedError, Equatable {
    case unavailable
    case httpStatus(Int)
    case invalidSnapshot

    var errorDescription: String? {
        switch self {
        case .unavailable:
            "Machine usage is temporarily unavailable."
        case let .httpStatus(status):
            "Machine usage server returned HTTP \(status)."
        case .invalidSnapshot:
            "Machine usage data is invalid."
        }
    }
}

enum MachineUsageEndpoint {
    static func url(from rawValue: String) throws -> URL? {
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        guard let components = URLComponents(string: value),
              components.scheme?.lowercased() == "https",
              let host = components.host,
              !host.isEmpty,
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil,
              let url = components.url
        else {
            throw MachineUsageEndpointError.invalid
        }
        return url
    }
}

enum MachineUsageEndpointError: Error, LocalizedError {
    case invalid

    var errorDescription: String? {
        "Enter a credential-free HTTPS snapshot URL."
    }
}
