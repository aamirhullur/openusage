import SwiftUI

/// The Fleet screen's Projects card: Claude-attributed projects ranked by spend, each with a thin
/// proportion bar relative to the top project. Capped at eight rows with a "Show N more" expansion, and
/// each row expands to reveal its worktree labels. It renders the breakdown computed once by
/// `FleetScreen` (no recompute here, including the header count). Cost is the sole ranking metric.
struct FleetProjectsCard: View {
    let breakdown: MachineUsageBreakdown?
    let period: MachineUsagePeriod

    @State private var expandedProject: String?
    @State private var showsAllProjects = false

    var body: some View {
        FleetSection("Projects") {
            Text("\(breakdown?.projects.count ?? 0) \(period.noun)")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
        } content: {
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        if let breakdown {
            projectRows(breakdown)
        } else {
            FleetCardRow.emptyState("Add a snapshot URL in Settings to see projects.")
        }
    }

    @ViewBuilder
    private func projectRows(_ breakdown: MachineUsageBreakdown) -> some View {
        let sorted = breakdown.projects.sorted {
            $0.costUSD == $1.costUSD ? $0.name < $1.name : $0.costUSD > $1.costUSD
        }
        let visible = showsAllProjects ? sorted : Array(sorted.prefix(8))
        let topValue = sorted.first?.costUSD ?? 0
        if visible.isEmpty {
            FleetCardRow.emptyState(emptyMessage(breakdown))
        } else {
            ForEach(Array(visible.enumerated()), id: \.element.id) { index, project in
                if index > 0 { Divider() }
                projectRow(project, topValue: topValue)
            }
            if sorted.count > visible.count {
                Divider()
                Button("Show \(sorted.count - visible.count) More") { showsAllProjects = true }
                    .buttonStyle(.plain)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
            }
            if breakdown.unsupportedSourceCount > 0 {
                Divider()
                FleetCardRow.notice("\(breakdown.unsupportedSourceCount) source(s) do not provide project attribution.")
            }
        }
    }

    private func projectRow(_ project: MachineUsageProjectSummary, topValue: Double) -> some View {
        Button {
            expandedProject = expandedProject == project.id ? nil : project.id
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                    Text(project.name)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(MetricFormatter.number(project.costUSD, kind: .dollars, style: .row))
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                }
                proportionBar(fraction: topValue > 0 ? project.costUSD / topValue : 0)
                if expandedProject == project.id {
                    Text(project.worktrees.isEmpty
                         ? "No local worktree match for this label."
                         : project.worktrees.joined(separator: ", "))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func proportionBar(fraction: Double) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.quinary)
                Capsule()
                    .fill(Theme.meterFill(.normal))
                    .frame(width: max(2, proxy.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: 4)
    }

    private func emptyMessage(_ breakdown: MachineUsageBreakdown) -> String {
        if breakdown.rowCount == 0 {
            return "No usage in this period."
        } else if breakdown.unsupportedSourceCount == breakdown.sourceCount {
            return "Project attribution is unavailable for the selected source(s)."
        } else {
            return "No project labels were reported in this period."
        }
    }
}
