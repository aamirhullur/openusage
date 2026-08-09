import SwiftUI

struct MachineUsageCard: View {
    let store: MachineUsageStore

    @AppStorage(MachineUsageSetting.periodKey) private var periodRawValue = MachineUsagePeriod.today.rawValue
    @AppStorage(MachineUsageSetting.metricKey) private var metricRawValue = MachineUsageMetric.cost.rawValue
    @AppStorage(MachineUsageSetting.breakdownKey) private var dimensionRawValue =
        MachineUsageBreakdownDimension.machine.rawValue
    @AppStorage(DensitySetting.key) private var density = DensitySetting.regular
    @State private var scope = MachineUsageScope.all
    @State private var expandedProject: String?
    @State private var showsAllProjects = false
    @Namespace private var pickerNamespace

    private var period: MachineUsagePeriod {
        MachineUsagePeriod(rawValue: periodRawValue) ?? .today
    }

    private var metric: MachineUsageMetric {
        MachineUsageMetric(rawValue: metricRawValue) ?? .cost
    }

    private var dimension: MachineUsageBreakdownDimension {
        MachineUsageBreakdownDimension(rawValue: dimensionRawValue) ?? .machine
    }

    var body: some View {
        VStack(alignment: .leading, spacing: density.headerToCardSpacing) {
            header
            card
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .foregroundStyle(.secondary)
            Text("Machines & Agents")
                .font(.system(size: density.headerPointSize, weight: .semibold))
            Spacer(minLength: 8)
            if store.isRefreshing {
                ProgressView().controlSize(.mini)
            } else if store.snapshot != nil {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    Text(store.isStale(at: context.date) ? "Outdated" : "Live")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(
                            store.isStale(at: context.date) ? Theme.notice : AnyShapeStyle(.secondary)
                        )
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
    }

    private var card: some View {
        VStack(spacing: 0) {
            periodPicker
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            Divider()
            content
        }
        .frame(maxWidth: .infinity)
        .cardSurface()
        .animation(Motion.spring, value: periodRawValue)
        .animation(Motion.spring, value: store.snapshot)
        .animation(Motion.spring, value: store.errorMessage)
    }

    @ViewBuilder
    private var content: some View {
        if let snapshot = store.snapshot {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                snapshotRows(snapshot, now: context.date)
            }
        } else if !store.isConfigured {
            emptyState("Add a snapshot URL in Settings to see machine usage.")
        } else if store.isRefreshing {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Loading machine usage…")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
        } else {
            emptyState(store.errorMessage ?? "No machine usage data yet.")
        }
    }

    private func snapshotRows(_ snapshot: MachineUsageSnapshot, now: Date) -> some View {
        let breakdown = store.breakdown(for: period, scope: scope, now: now)
        return VStack(spacing: 0) {
            breakdownControls
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            if let breakdown {
                Divider()
                kpiStrip(breakdown)
                Divider()
                if let scopeLabel = scope.label {
                    scopeHeader(scopeLabel)
                    Divider()
                }
                breakdownRows(breakdown, now: now)
            }
            if !store.isConfigured {
                Divider()
                statusNotice("Showing cached data. Add a snapshot URL in Settings.", style: Theme.notice)
            } else if let error = store.errorMessage {
                Divider()
                statusNotice("Showing cached data. \(error)", style: Theme.notice)
            } else if store.isStale(at: now) {
                Divider()
                statusNotice("Showing an older snapshot.", style: Theme.notice)
            } else {
                Divider()
                statusNotice(
                    "Snapshot \(relativeAge(snapshot.generatedAt, now: now))",
                    style: AnyShapeStyle(.secondary)
                )
            }
        }
    }

    private var breakdownControls: some View {
        VStack(spacing: 6) {
            compactPicker(
                values: MachineUsageMetric.allCases,
                selected: metric,
                label: { $0.label },
                select: { metricRawValue = $0.rawValue }
            )
            compactPicker(
                values: MachineUsageBreakdownDimension.allCases,
                selected: dimension,
                label: { $0.label },
                select: {
                    dimensionRawValue = $0.rawValue
                    expandedProject = nil
                    showsAllProjects = false
                }
            )
        }
    }

    private func compactPicker<Value: Identifiable & Equatable>(
        values: [Value],
        selected: Value,
        label: @escaping (Value) -> String,
        select: @escaping (Value) -> Void
    ) -> some View {
        HStack(spacing: 2) {
            ForEach(values) { value in
                Button { select(value) } label: {
                    Text(label(value))
                        .font(.system(size: 10, weight: value == selected ? .semibold : .medium))
                        .foregroundStyle(value == selected ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 3)
                }
                .buttonStyle(.plain)
                .background(value == selected ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: Capsule())
            }
        }
        .padding(2)
        .background(.quinary, in: Capsule())
    }

    private func kpiStrip(_ breakdown: MachineUsageBreakdown) -> some View {
        HStack(spacing: 0) {
            kpi("Spend", MetricFormatter.number(breakdown.costUSD, kind: .dollars, style: .row))
            Divider().frame(height: 26)
            kpi("Tokens", MetricFormatter.number(Double(breakdown.totalTokens), kind: .count, style: .row))
            Divider().frame(height: 26)
            kpi("Projects", "\(breakdown.projects.count)")
            Divider().frame(height: 26)
            kpi("Coverage", "\(breakdown.attributedRowCount)/\(breakdown.rowCount)")
        }
        .padding(.vertical, 7)
    }

    private func kpi(_ label: String, _ value: String) -> some View {
        VStack(spacing: 1) {
            Text(value)
                .font(.system(size: 10, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
            Text(label)
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func scopeHeader(_ label: String) -> some View {
        HStack(spacing: 6) {
            Text("Scoped to \(label)")
                .font(.caption2.weight(.medium))
                .lineLimit(1)
            Spacer(minLength: 4)
            Button {
                scope = .all
                expandedProject = nil
                showsAllProjects = false
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Clear scope")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func breakdownRows(_ breakdown: MachineUsageBreakdown, now: Date) -> some View {
        switch dimension {
        case .machine:
            machineRows(breakdown.machines, now: now)
        case .source:
            sourceRows(breakdown.sources, now: now)
        case .project:
            projectRows(breakdown)
        }
    }

    private func machineRows(_ summaries: [MachineUsageSummary], now: Date) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(summaries.enumerated()), id: \.element.id) { index, summary in
                if index > 0 { Divider().padding(.leading, 40) }
                Button {
                    scope = .machine(summary.machine)
                    dimensionRawValue = MachineUsageBreakdownDimension.project.rawValue
                    expandedProject = nil
                    showsAllProjects = false
                } label: {
                    machineRow(summary, now: now)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func sourceRows(_ summaries: [MachineUsageSourceSummary], now: Date) -> some View {
        let sorted = summaries.sorted {
            let left = primaryValue($0)
            let right = primaryValue($1)
            return left == right ? $0.id < $1.id : left > right
        }
        return VStack(spacing: 0) {
            ForEach(Array(sorted.enumerated()), id: \.element.id) { index, summary in
                if index > 0 { Divider().padding(.leading, 40) }
                Button {
                    scope = .source(summary.id)
                    dimensionRawValue = MachineUsageBreakdownDimension.project.rawValue
                    expandedProject = nil
                    showsAllProjects = false
                } label: {
                    sourceRow(summary, now: now)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func projectRows(_ breakdown: MachineUsageBreakdown) -> some View {
        let sorted = breakdown.projects.sorted {
            let left = primaryValue($0)
            let right = primaryValue($1)
            return left == right ? $0.name < $1.name : left > right
        }
        let visible = showsAllProjects ? sorted : Array(sorted.prefix(8))
        if visible.isEmpty {
            if breakdown.rowCount == 0 {
                emptyState("No usage in this period.")
            } else if breakdown.unsupportedSourceCount == breakdown.sourceCount {
                emptyState("Project attribution is unavailable for the selected source(s).")
            } else {
                emptyState("No project labels were reported in this period.")
            }
        } else {
            VStack(spacing: 0) {
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, project in
                    if index > 0 { Divider().padding(.leading, 38) }
                    projectRow(project)
                }
                if sorted.count > visible.count {
                    Divider()
                    Button("Show \(sorted.count - visible.count) more") { showsAllProjects = true }
                        .buttonStyle(.plain)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                }
                if breakdown.unsupportedSourceCount > 0 {
                    Divider()
                    statusNotice(
                        "\(breakdown.unsupportedSourceCount) source(s) do not provide project attribution.",
                        style: AnyShapeStyle(.secondary)
                    )
                }
            }
        }
    }

    private func sourceRow(_ summary: MachineUsageSourceSummary, now: Date) -> some View {
        HStack(spacing: 9) {
            Image(systemName: MachineUsageMachine(rawValue: summary.source.machine)?.systemImage ?? "circle")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(summary.source.id)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(valueText(cost: summary.costUSD, tokens: summary.totalTokens))
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                }
                Text(sourceAttributionText(summary, now: now))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }

    private func sourceAttributionText(_ summary: MachineUsageSourceSummary, now: Date) -> String {
        let freshness = summary.source.lastSyncAt.map { relativeAge($0, now: now) } ?? "pending sync"
        switch summary.projectAttribution {
        case .unavailable:
            return "Project data unavailable · \(freshness)"
        case .available(let attributed, let total):
            return "\(attributed)/\(total) attributed rows · \(freshness)"
        }
    }

    private func projectRow(_ project: MachineUsageProjectSummary) -> some View {
        Button {
            expandedProject = expandedProject == project.id ? nil : project.id
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(project.name)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(valueText(cost: project.costUSD, tokens: project.totalTokens))
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                }
                HStack(spacing: 5) {
                    Text("\(project.rowCount) rows · \(project.sourceCount) sources")
                    if !project.worktrees.isEmpty {
                        Text("· \(project.worktrees.count) worktrees")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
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
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func valueText(cost: Double, tokens: Int64) -> String {
        switch metric {
        case .cost: MetricFormatter.number(cost, kind: .dollars, style: .row)
        case .tokens: MetricFormatter.number(Double(tokens), kind: .count, style: .row)
        }
    }

    private func primaryValue(_ summary: MachineUsageSourceSummary) -> Double {
        metric == .cost ? summary.costUSD : Double(summary.totalTokens)
    }

    private func primaryValue(_ summary: MachineUsageProjectSummary) -> Double {
        metric == .cost ? summary.costUSD : Double(summary.totalTokens)
    }

    private var periodPicker: some View {
        HStack(spacing: 2) {
            ForEach(MachineUsagePeriod.allCases) { candidate in
                let selected = candidate == period
                Button {
                    periodRawValue = candidate.rawValue
                } label: {
                    Text(candidate.label)
                        .font(.system(size: 11, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .background {
                    if selected {
                        Capsule()
                            .fill(.background)
                            .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                            .matchedGeometryEffect(id: "machineUsagePeriod", in: pickerNamespace)
                    }
                }
                .accessibilityLabel(candidate.label)
                .accessibilityValue(selected ? "Selected" : "")
            }
        }
        .padding(3)
        .background(.quinary, in: Capsule())
    }

    private func machineRow(_ summary: MachineUsageSummary, now: Date) -> some View {
        HStack(spacing: 9) {
            Image(systemName: summary.machine.systemImage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(summary.machine.title)
                        .font(.system(size: 12, weight: .semibold))
                    Spacer(minLength: 4)
                    Text(usageText(summary))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(summary.hasUsage ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                        .monospacedDigit()
                }
                Text(sourceText(summary, now: now))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func usageText(_ summary: MachineUsageSummary) -> String {
        guard summary.hasUsage else { return "No usage" }
        let cost = MetricFormatter.number(summary.costUSD, kind: .dollars, style: .row)
        let tokens = MetricFormatter.number(Double(summary.totalTokens), kind: .count, style: .row)
        return "\(cost) · \(tokens)"
    }

    private func sourceText(_ summary: MachineUsageSummary, now: Date) -> String {
        let count = summary.sourceCount
        let sources = "\(count) source\(count == 1 ? "" : "s")"
        var details = sources
        if summary.pendingSourceCount > 0 {
            details += " · \(summary.pendingSourceCount) pending sync"
        }
        if let oldest = summary.oldestSourceSyncAt {
            details += " · oldest \(relativeAge(oldest, now: now))"
        }
        return details
    }

    private func relativeAge(_ date: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 60 { return "just now" }
        if seconds < 3_600 { return "\(seconds / 60)m ago" }
        if seconds < 86_400 { return "\(seconds / 3_600)h ago" }
        return "\(seconds / 86_400)d ago"
    }

    private func emptyState(_ message: String) -> some View {
        Text(message)
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.vertical, 18)
    }

    private func statusNotice(_ message: String, style: AnyShapeStyle) -> some View {
        Text(message)
            .font(.caption2)
            .foregroundStyle(style)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
    }
}
