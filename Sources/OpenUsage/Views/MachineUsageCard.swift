import SwiftUI

struct MachineUsageCard: View {
    let store: MachineUsageStore

    @AppStorage(MachineUsageSetting.periodKey) private var periodRawValue = MachineUsagePeriod.today.rawValue
    @AppStorage(DensitySetting.key) private var density = DensitySetting.regular
    @Namespace private var pickerNamespace

    private var period: MachineUsagePeriod {
        MachineUsagePeriod(rawValue: periodRawValue) ?? .today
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
        let summaries = store.summaries(for: period, now: now)
        return VStack(spacing: 0) {
            ForEach(Array(summaries.enumerated()), id: \.element.id) { index, summary in
                if index > 0 { Divider().padding(.leading, 40) }
                machineRow(summary, now: now)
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
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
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
