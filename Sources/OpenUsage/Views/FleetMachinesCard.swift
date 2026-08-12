import SwiftUI

/// The Fleet screen's Machines card. It replaces the old Machine/Source/Project picker with a fixed
/// hierarchy: each top-level machine (those with no parent) as a bold row showing both cost and tokens,
/// with its sources nested beneath and its usage-hub agents (Nia, Gilfoyle) as indented status rows.
/// The nesting is generic - it renders `machine.children` for any machine - so a machine that hosts
/// agents (the Hermes VM) shows them even when it has no usage sources of its own, and the agent rows
/// stay visible as unavailable even before any snapshot loads.
struct FleetMachinesCard: View {
    let store: MachineUsageStore
    let sessions: AgentSessionStore
    let remoteStatus: RemoteAgentStatusStore
    let breakdown: MachineUsageBreakdown?
    let now: Date

    var body: some View {
        FleetSection("Machines") {
            freshnessLabel
        } content: {
            groups
        }
    }

    // MARK: - Header freshness

    @ViewBuilder
    private var freshnessLabel: some View {
        switch store.freshness(at: now) {
        case .refreshing:
            ProgressView().controlSize(.mini)
        case .none:
            EmptyView()
        case let other:
            Text(freshnessText(other))
                .font(.caption2.weight(.medium))
                .foregroundStyle(other.isNotice ? Theme.notice : AnyShapeStyle(.secondary))
                .lineLimit(1)
        }
    }

    private func freshnessText(_ freshness: MachineUsageFreshness) -> String {
        switch freshness {
        case .refreshing, .none: ""
        case .unconfigured: "Add a snapshot URL in Settings"
        case .error(let message): message
        case .stale(let date): "Outdated snapshot, \(RelativeAge.string(date, now: now))"
        case .fresh(let date): "Snapshot \(RelativeAge.string(date, now: now))"
        }
    }

    // MARK: - Machine groups

    @ViewBuilder
    private var groups: some View {
        let rendered = MachineUsageMachine.topLevel.filter { shouldRender($0) }
        if rendered.isEmpty {
            FleetCardRow.emptyState("No machine usage in this period.")
        } else {
            ForEach(Array(rendered.enumerated()), id: \.element) { index, machine in
                if index > 0 { Divider() }
                machineGroup(machine)
            }
        }
    }

    /// A top-level machine renders when it has usage sources, or when it hosts agents (so the Hermes VM
    /// row and its Nia/Gilfoyle rows appear even with no VM sources or no snapshot at all).
    private func shouldRender(_ machine: MachineUsageMachine) -> Bool {
        let summary = summary(for: machine)
        return (summary?.sourceCount ?? 0) > 0 || !machine.children.isEmpty
    }

    @ViewBuilder
    private func machineGroup(_ machine: MachineUsageMachine) -> some View {
        machineRow(machine)
        ForEach(sources(for: machine)) { source in
            Divider().padding(.leading, 40)
            sourceRow(source)
        }
        ForEach(machine.children, id: \.self) { child in
            Divider().padding(.leading, 40)
            agentRow(child)
        }
        if !machine.children.isEmpty, let hint = bridgeHint(for: machine) {
            Divider().padding(.leading, 40)
            Text(hint)
                .font(.caption2)
                .foregroundStyle(Theme.notice)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 40)
                .padding(.trailing, 12)
                .padding(.vertical, 6)
        }
    }

    private func machineRow(_ machine: MachineUsageMachine) -> some View {
        let summary = summary(for: machine)
        let liveCount = machine == .mac ? sessions.sessions(onMachine: "mac").count : 0
        return HStack(spacing: 9) {
            Image(systemName: machine.systemImage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            Text(machine.title)
                .font(.system(size: 12, weight: .semibold))
            if liveCount > 0 {
                liveChip(liveCount)
            }
            Spacer(minLength: 8)
            Text(usageText(summary))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle((summary?.hasUsage ?? false) ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .monospacedDigit()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func sourceRow(_ summary: MachineUsageSourceSummary) -> some View {
        HStack(spacing: 8) {
            Text(summary.source.id)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(valueText(cost: summary.costUSD, tokens: summary.totalTokens))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.leading, 40)
        .padding(.trailing, 12)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private func agentRow(_ machine: MachineUsageMachine) -> some View {
        let status = machine.remoteAgentID.flatMap { id in
            remoteStatus.agents.first { $0.agent == id }
        }
        return HStack(spacing: 8) {
            Circle()
                .fill(agentDotColor(status))
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            Text(machine.title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(usageText(summary(for: machine)))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.leading, 40)
        .padding(.trailing, 12)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(agentActivityLabel(status))
    }

    private func liveChip(_ count: Int) -> some View {
        Text("\(count) live")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(Theme.positive)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Theme.positive.opacity(0.14), in: Capsule())
            .accessibilityElement(children: .combine)
            .accessibilityLabel(pluralize(count, "live session"))
    }

    // MARK: - Data helpers

    private func summary(for machine: MachineUsageMachine) -> MachineUsageSummary? {
        breakdown?.machines.first { $0.machine == machine }
    }

    /// This machine's source summaries, ranked by cost then id so the order is deterministic.
    private func sources(for machine: MachineUsageMachine) -> [MachineUsageSourceSummary] {
        (breakdown?.sources ?? [])
            .filter { $0.source.machine == machine.rawValue }
            .sorted { $0.costUSD == $1.costUSD ? $0.id < $1.id : $0.costUSD > $1.costUSD }
    }

    private func usageText(_ summary: MachineUsageSummary?) -> String {
        guard let summary, summary.hasUsage else { return "No usage" }
        return valueText(cost: summary.costUSD, tokens: summary.totalTokens)
    }

    private func valueText(cost: Double, tokens: Int64) -> String {
        let cost = MetricFormatter.number(cost, kind: .dollars, style: .row)
        let tokens = MetricFormatter.number(Double(tokens), kind: .count, style: .row)
        return "\(cost), \(tokens)"
    }

    private func agentDotColor(_ status: RemoteAgentStatus?) -> AnyShapeStyle {
        switch status?.activity {
        case .running: Theme.positive
        case .unavailable: Theme.notice
        case .idle, nil: AnyShapeStyle(.tertiary)
        }
    }

    private func agentActivityLabel(_ status: RemoteAgentStatus?) -> String {
        (status?.activity ?? .unavailable).rawValue.capitalized
    }

    /// The amber hint under an agent-hosting machine. Shown while status is unknown (no snapshot yet),
    /// unconfigured, or errored. When the store carries a friendly error, surface that text; otherwise
    /// name the machine's agents and point at the bridge.
    private func bridgeHint(for machine: MachineUsageMachine) -> String? {
        let unknown = remoteStatus.snapshot == nil
        guard unknown || !remoteStatus.isConfigured || remoteStatus.errorMessage != nil else { return nil }
        if let error = remoteStatus.errorMessage { return error }
        return "\(joinAnd(machine.children.map(\.title))) status needs the Hermes bridge"
    }

    private func joinAnd(_ items: [String]) -> String {
        switch items.count {
        case 0: return ""
        case 1: return items[0]
        case 2: return "\(items[0]) and \(items[1])"
        default: return items.dropLast().joined(separator: ", ") + ", and " + (items.last ?? "")
        }
    }
}
