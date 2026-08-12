import Foundation

/// The one-line summary the dashboard's Fleet nav row shows: how many top-level machines have
/// configured sources, and how many CLI sessions are live right now. Pure value type so the counting
/// has a testable seam independent of SwiftUI.
///
/// "Live" counts every discovered CLI session of any origin (local plus SSH). Running remote agents
/// (Nia, Gilfoyle) are status only - they surface as the dots in the machines card and never count
/// toward the live total here.
struct FleetNavSummary: Equatable {
    let machineCount: Int
    let liveCount: Int

    var hasLive: Bool { liveCount > 0 }

    static func make(machines: [MachineUsageSummary], liveSessionCount: Int) -> FleetNavSummary {
        FleetNavSummary(
            machineCount: machines.topLevelWithSources.count,
            liveCount: liveSessionCount
        )
    }
}
