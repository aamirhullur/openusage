import SwiftUI

/// The Fleet screen's Live Sessions card: discovered Claude and Codex CLI sessions grouped by host.
/// Local Mac sessions carry an Open button that focuses the owning terminal; opt-in SSH-discovered
/// sessions are labeled Remote under their host, and approved remote hosts with no sessions show a
/// status row (name plus Online/Offline). Remote agent status (Nia, Gilfoyle) lives in the Machines
/// card, and the "remote discovery is off" hint lives in Settings, so neither appears here.
struct FleetSessionsCard: View {
    let store: AgentSessionStore

    @State private var showsAll = false
    @State private var focusNotice: String?

    private var liveSessions: [AgentSession] { store.liveSessions }

    var body: some View {
        FleetSection("Live Sessions") {
            headerTrailing
        } content: {
            content
        }
        .animation(Motion.spring, value: store.snapshot)
        .animation(Motion.spring, value: focusNotice)
    }

    @ViewBuilder
    private var headerTrailing: some View {
        if store.isRefreshing, store.snapshot == nil {
            ProgressView().controlSize(.mini)
        } else if store.snapshot != nil {
            let count = liveSessions.count
            Text("\(count) active")
                .font(.caption2.weight(.medium))
                .foregroundStyle(count > 0 ? Theme.positive : AnyShapeStyle(.secondary))
        }
    }

    @ViewBuilder
    private var content: some View {
        if let snapshot = store.snapshot {
            snapshotContent(snapshot)
        } else if store.isRefreshing {
            FleetCardRow.loading("Finding local sessions")
        } else {
            FleetCardRow.emptyState("No session scan yet.")
        }
    }

    private func snapshotContent(_ snapshot: AgentSessionSnapshot) -> some View {
        let visible = showsAll ? liveSessions : Array(liveSessions.prefix(12))
        let grouped = Dictionary(grouping: visible, by: \.machineID)
        return VStack(spacing: 0) {
            if liveSessions.isEmpty {
                FleetCardRow.emptyState("No running Claude or Codex CLI sessions.")
            } else {
                ForEach(snapshot.hosts.filter { grouped[$0.id] != nil }) { host in
                    machineHeader(host)
                    ForEach(grouped[host.id] ?? []) { session in
                        Divider().padding(.leading, 44)
                        sessionRow(session)
                    }
                }
                if liveSessions.count > 12 {
                    Divider()
                    Button(showsAll ? "Show Less" : "Show All \(liveSessions.count)") {
                        showsAll.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
            }

            let remoteHosts = snapshot.hosts.filter { $0.id != "mac" && grouped[$0.id] == nil }
            if !remoteHosts.isEmpty {
                Divider()
                ForEach(remoteHosts) { host in
                    hostStatusRow(host)
                }
            }
            if let focusNotice {
                Divider()
                FleetCardRow.notice(focusNotice)
            }
        }
    }

    private func machineHeader(_ host: AgentHostStatus) -> some View {
        HStack(spacing: 7) {
            Image(systemName: host.id == "mac" ? "laptopcomputer" : "server.rack")
                .foregroundStyle(.secondary)
            Text(host.name)
                .font(.caption.weight(.semibold))
            Spacer(minLength: 8)
            Text(host.availability.rawValue.capitalized)
                .font(.caption2)
                .foregroundStyle(host.availability == .online ? Theme.positive : AnyShapeStyle(.secondary))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func sessionRow(_ session: AgentSession) -> some View {
        HStack(spacing: 9) {
            Image(systemName: session.provider.symbolName)
                .frame(width: 18)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.provider.title)
                    .font(.caption.weight(.semibold))
                Text(projectLabel(session))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if session.origin == .local, session.ownerPID != nil {
                Button("Open") {
                    focusNotice = store.activate(session) ? nil : "The owning terminal could not be activated."
                }
                .buttonStyle(.plain)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityLabel("Open \(session.provider.title) session")
            } else {
                Text(session.origin == .ssh ? "Remote" : "Running")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func hostStatusRow(_ host: AgentHostStatus) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "server.rack")
                .foregroundStyle(.secondary)
            Text(host.name)
                .font(.caption.weight(.medium))
            Spacer(minLength: 8)
            Text(host.availability.rawValue.capitalized)
                .font(.caption2)
                .foregroundStyle(host.availability == .online ? Theme.positive : AnyShapeStyle(.secondary))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func projectLabel(_ session: AgentSession) -> String {
        guard let project = session.projectName else { return "Project unavailable" }
        guard let worktree = session.worktreeName, worktree != project else { return project }
        return "\(project) - \(worktree)"
    }
}
