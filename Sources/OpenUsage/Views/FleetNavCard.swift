import SwiftUI

/// The dashboard's single-row Fleet nav card. It replaces the old Machines & Agents and Live Sessions
/// cards on the dashboard: one grouped-card navigation row (built on `ScreenCrossLinkRow`) showing a
/// laptop icon, the "Fleet" title, a short summary ("2 machines, 1 live"), a green dot when anything is
/// live, and a chevron that opens the Fleet screen.
///
/// It owns the single session refresh for the dashboard (its `.task`), and honors the two feature
/// settings via the stores' `isEnabled`: with machine usage off it counts no machines, and with live
/// sessions off it counts no sessions, so the summary never claims data a disabled feature would hide.
struct FleetNavCard: View {
    let machineUsage: MachineUsageStore
    let sessions: AgentSessionStore

    @AppStorage(MachineUsageSetting.periodKey) private var periodRawValue = MachineUsagePeriod.today.rawValue

    private var period: MachineUsagePeriod {
        MachineUsagePeriod(rawValue: periodRawValue) ?? .today
    }

    var body: some View {
        // The live count changes with elapsed time (a session dropping out of scan), so re-derive it on
        // the same one-minute cadence the rest of the popover uses.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            row(now: context.date)
        }
        // Single refresh owner for the dashboard: refreshing sessions when the dashboard mounts keeps
        // the live count honest on open, ahead of the next periodic tick.
        .task { await sessions.refresh() }
    }

    private func row(now: Date) -> some View {
        let machineEnabled = machineUsage.isEnabled
        let sessionsEnabled = sessions.isEnabled
        let machines = machineEnabled ? (machineUsage.breakdown(for: period, now: now)?.machines ?? []) : []
        let liveCount = sessionsEnabled ? sessions.liveSessions.count : 0
        let summary = FleetNavSummary.make(machines: machines, liveSessionCount: liveCount)
        let hasMachineData = machineEnabled && machineUsage.isConfigured
        let notConfigured = !hasMachineData && liveCount == 0

        return ScreenCrossLinkRow(
            systemImage: "laptopcomputer",
            title: "Fleet",
            subtitle: subtitleText(summary, notConfigured: notConfigured),
            destination: .fleet
        ) {
            if summary.hasLive {
                Circle()
                    .fill(Theme.positive)
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
            }
        }
    }

    private func subtitleText(_ summary: FleetNavSummary, notConfigured: Bool) -> String {
        guard !notConfigured else { return "Set up in Settings" }
        var parts: [String] = []
        if summary.machineCount > 0 {
            parts.append(pluralize(summary.machineCount, "machine"))
        }
        if summary.liveCount > 0 {
            parts.append("\(summary.liveCount) live")
        }
        return parts.isEmpty ? "No usage yet" : parts.joined(separator: ", ")
    }
}
