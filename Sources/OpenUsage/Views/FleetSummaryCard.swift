import SwiftUI

/// The Fleet summary card: large total spend for the selected period on the left, tokens and a
/// "N machines, N projects" line on the right. Replaces the old four-cell KPI strip (Coverage is
/// dropped). It renders the breakdown computed once by `FleetScreen`; when there is none (no snapshot
/// URL configured, or nothing fetched yet) it shows a quiet empty state rather than a confident $0.00.
struct FleetSummaryCard: View {
    let breakdown: MachineUsageBreakdown?
    let period: MachineUsagePeriod

    var body: some View {
        Group {
            if let breakdown {
                summary(breakdown)
            } else {
                FleetCardRow.emptyState("Add a snapshot URL in Settings to see fleet spend.")
            }
        }
        .frame(maxWidth: .infinity)
        .cardSurface()
    }

    private func summary(_ breakdown: MachineUsageBreakdown) -> some View {
        let machineCount = breakdown.machines.topLevelWithSources.count
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(MetricFormatter.number(breakdown.costUSD, kind: .dollars, style: .full))
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(period.spentCaption)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(MetricFormatter.number(Double(breakdown.totalTokens), kind: .count, style: .row)) tokens")
                    .font(.system(size: 13, weight: .medium))
                    .monospacedDigit()
                    .lineLimit(1)
                Text("\(pluralize(machineCount, "machine")), \(pluralize(breakdown.projects.count, "project"))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}
