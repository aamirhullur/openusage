import SwiftUI

/// The Fleet screen: the second popover screen, reached from the dashboard's Fleet nav row. It gathers
/// what used to be the Machines & Agents and Live Sessions dashboard cards into one focused screen with
/// a single period picker at the top. Content, top to bottom: a back-and-picker header, a spend/token
/// summary, the machines hierarchy, the projects breakdown, and the live sessions. The header lives
/// inside the scroll content (not pinned chrome), so the back button and picker scroll with the rest of
/// the screen.
///
/// One `TimelineView` here drives the whole screen's one-minute cadence and computes the machine-usage
/// breakdown once per tick; the summary, machines, and projects cards render the passed-in breakdown
/// rather than each recomputing it. The two feature settings gate rendering directly (machine usage
/// hides the summary/machines/projects cards; live sessions hides its card), read from the stores'
/// `isEnabled` so one predicate drives both the nav row and this screen.
struct FleetScreen: View {
    @Environment(AppContainer.self) private var container
    @Environment(LayoutStore.self) private var layout
    @AppStorage(MachineUsageSetting.periodKey) private var periodRawValue = MachineUsagePeriod.today.rawValue
    @AppStorage(DensitySetting.key) private var density = DensitySetting.regular
    @Namespace private var pickerNamespace

    private var period: MachineUsagePeriod {
        MachineUsagePeriod(rawValue: periodRawValue) ?? .today
    }

    var body: some View {
        PopoverScrollView {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                content(now: context.date)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
    }

    private func content(now: Date) -> some View {
        let machineEnabled = container.machineUsage.isEnabled
        let sessionsEnabled = container.agentSessions.isEnabled
        let breakdown = machineEnabled ? container.machineUsage.breakdown(for: period, now: now) : nil
        return VStack(alignment: .leading, spacing: density.sectionSpacing) {
            header
            VStack(alignment: .leading, spacing: density.sectionSpacing) {
                if machineEnabled {
                    FleetSummaryCard(breakdown: breakdown, period: period)
                    FleetMachinesCard(
                        store: container.machineUsage,
                        sessions: container.agentSessions,
                        remoteStatus: container.remoteAgentStatus,
                        breakdown: breakdown,
                        now: now
                    )
                    FleetProjectsCard(breakdown: breakdown, period: period)
                }
                if sessionsEnabled {
                    FleetSessionsCard(store: container.agentSessions)
                }
            }
            .animation(Motion.spring, value: period)
            .animation(Motion.spring, value: breakdown)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(Motion.modeSwitch) { layout.screen = .dashboard }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Fleet")
                        .font(.system(size: density.headerPointSize, weight: .semibold))
                }
                .foregroundStyle(.primary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to Dashboard")
            Spacer(minLength: 8)
            refreshButton
            periodPicker
                .fixedSize()
        }
        .padding(.horizontal, 4)
    }

    /// Force-refreshes every fleet store at once: the Usage Hub snapshot, local session discovery, and
    /// remote agent status. Note the snapshot's "Outdated" badge reflects the hub file's own age, so a
    /// refetch clears it only once the hub has published a fresh snapshot.
    private var refreshButton: some View {
        let isRefreshing = container.machineUsage.isRefreshing
            || container.agentSessions.isRefreshing
            || container.remoteAgentStatus.isRefreshing
        return Button {
            guard !isRefreshing else { return }
            Task {
                async let machines: Void = container.machineUsage.refresh(force: true)
                async let sessions: Void = container.agentSessions.refresh(force: true)
                async let remoteAgents: Void = container.remoteAgentStatus.refresh(force: true)
                _ = await (machines, sessions, remoteAgents)
            }
        } label: {
            Group {
                if isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 20, height: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isRefreshing)
        .accessibilityLabel("Refresh Fleet Data")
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
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .background {
                    if selected {
                        Capsule()
                            .fill(.background)
                            .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                            .matchedGeometryEffect(id: "fleetPeriod", in: pickerNamespace)
                    }
                }
                .accessibilityLabel(candidate.label)
                .accessibilityValue(selected ? "Selected" : "")
            }
        }
        .padding(3)
        .background(.quinary, in: Capsule())
        .animation(Motion.spring, value: periodRawValue)
    }
}
