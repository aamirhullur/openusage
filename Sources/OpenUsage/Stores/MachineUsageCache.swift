import Foundation

struct MachineUsageCache {
    private static let schemaVersion = 1
    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = MachineUsageSetting.cacheKey) {
        self.defaults = defaults
        self.key = key
    }

    func load() -> (snapshot: MachineUsageSnapshot, savedAt: Date)? {
        guard let data = defaults.data(forKey: key) else { return nil }
        do {
            let record = try JSONDecoder().decode(Record.self, from: data)
            guard record.schemaVersion == Self.schemaVersion else {
                AppLog.warn(.cache, "Machine usage snapshot cache has an unsupported schema")
                return nil
            }
            return (record.snapshot, Date(timeIntervalSince1970: record.savedAt))
        } catch {
            AppLog.warn(.cache, "Machine usage snapshot cache could not be decoded")
            return nil
        }
    }

    func store(_ snapshot: MachineUsageSnapshot, savedAt: Date) {
        let record = Record(
            schemaVersion: Self.schemaVersion,
            savedAt: savedAt.timeIntervalSince1970,
            snapshot: snapshot
        )
        do {
            defaults.set(try JSONEncoder().encode(record), forKey: key)
        } catch {
            AppLog.warn(.cache, "Machine usage snapshot cache could not be encoded")
        }
    }

    private struct Record: Codable {
        let schemaVersion: Int
        let savedAt: TimeInterval
        let snapshot: MachineUsageSnapshot
    }
}
