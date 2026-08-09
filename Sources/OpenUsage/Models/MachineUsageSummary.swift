import Foundation

enum MachineUsageMachine: String, CaseIterable, Codable, Identifiable, Sendable {
    case mac
    case hermesVM = "vm"
    case nia
    case gilfoyle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mac: "Mac"
        case .hermesVM: "Hermes VM"
        case .nia: "Nia"
        case .gilfoyle: "Gilfoyle"
        }
    }

    var systemImage: String {
        switch self {
        case .mac: "laptopcomputer"
        case .hermesVM: "server.rack"
        case .nia, .gilfoyle: "cpu"
        }
    }
}

enum MachineUsagePeriod: String, CaseIterable, Identifiable, Sendable {
    case today
    case sevenDays
    case thirtyDays

    var id: String { rawValue }

    var label: String {
        switch self {
        case .today: "Today"
        case .sevenDays: "7 Days"
        case .thirtyDays: "30 Days"
        }
    }

    var dayCount: Int {
        switch self {
        case .today: 1
        case .sevenDays: 7
        case .thirtyDays: 30
        }
    }
}

struct MachineUsageSummary: Identifiable, Equatable, Sendable {
    let machine: MachineUsageMachine
    let totalTokens: Int64
    let costUSD: Double
    let sourceCount: Int
    let pendingSourceCount: Int
    let oldestSourceSyncAt: Date?

    var id: String { machine.id }
    var hasUsage: Bool { totalTokens > 0 || costUSD > 0 }
}

enum MachineUsageDay {
    static let timeZone = TimeZone(identifier: "America/New_York")!

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    static func date(from key: String) -> Date? {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4,
              parts[1].count == 2,
              parts[2].count == 2,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2])
        else { return nil }

        let components = DateComponents(timeZone: timeZone, year: year, month: month, day: day)
        guard let date = calendar.date(from: components) else { return nil }
        let roundTrip = calendar.dateComponents([.year, .month, .day], from: date)
        guard roundTrip.year == year, roundTrip.month == month, roundTrip.day == day else { return nil }
        return date
    }
}

enum MachineUsageAggregator {
    static func summaries(
        snapshot: MachineUsageSnapshot,
        period: MachineUsagePeriod,
        now: Date = Date()
    ) -> [MachineUsageSummary] {
        let calendar = MachineUsageDay.calendar
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -(period.dayCount - 1), to: today) ?? today

        var sourcesByID: [String: (source: MachineUsageSource, machine: MachineUsageMachine)] = [:]
        for source in snapshot.sources where source.id != "reader" {
            guard let machine = MachineUsageMachine(rawValue: source.machine), sourcesByID[source.id] == nil else {
                continue
            }
            sourcesByID[source.id] = (source, machine)
        }

        var totals: [MachineUsageMachine: (tokens: Int64, cost: Double)] = [:]
        for row in snapshot.rows {
            guard let resolved = sourcesByID[row.sourceID],
                  let day = MachineUsageDay.date(from: row.date),
                  day >= start,
                  day <= today
            else { continue }

            var total = totals[resolved.machine] ?? (0, 0)
            let (tokens, overflow) = total.tokens.addingReportingOverflow(row.totalTokens)
            guard !overflow else { continue }
            let cost = total.cost + row.costUSD
            guard cost.isFinite else { continue }
            total.tokens = tokens
            total.cost = cost
            totals[resolved.machine] = total
        }

        return MachineUsageMachine.allCases.map { machine in
            let machineSources = sourcesByID.values.filter { $0.machine == machine }.map(\.source)
            let total = totals[machine] ?? (0, 0)
            return MachineUsageSummary(
                machine: machine,
                totalTokens: total.tokens,
                costUSD: total.cost,
                sourceCount: machineSources.count,
                pendingSourceCount: machineSources.filter { $0.lastSyncAt == nil }.count,
                oldestSourceSyncAt: machineSources.compactMap(\.lastSyncAt).min()
            )
        }
    }
}
