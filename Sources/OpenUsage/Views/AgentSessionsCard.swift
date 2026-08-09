import SwiftUI

struct AgentSessionsCard: View {
    let store: AgentSessionStore

    @AppStorage(DensitySetting.key) private var density = DensitySetting.regular
    @State private var showsAll = false
    @State private var focusNotice: String?

    var body: some View {
        VStack(alignment: .leading, spacing: density.headerToCardSpacing) {
            header
            card
        }
        .task { await store.refresh() }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "terminal")
                .foregroundStyle(.secondary)
            Text("Live Sessions")
                .font(.system(size: density.headerPointSize, weight: .semibold))
            Spacer(minLength: 8)
            if store.isRefreshing {
                ProgressView().controlSize(.mini)
            } else if let count = store.snapshot?.sessions.count {
                Text("\(count) running")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
    }

    private var card: some View {
        VStack(spacing: 0) {
            if let snapshot = store.snapshot {
                snapshotContent(snapshot)
            } else if store.isRefreshing {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Finding local sessions…")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            } else {
                emptyState("No session scan yet.")
            }
        }
        .frame(maxWidth: .infinity)
        .cardSurface()
        .animation(Motion.spring, value: store.snapshot)
    }

    private func snapshotContent(_ snapshot: AgentSessionSnapshot) -> some View {
        let sessions = showsAll ? snapshot.sessions : Array(snapshot.sessions.prefix(12))
        let grouped = Dictionary(grouping: sessions, by: \.machineID)
        return VStack(spacing: 0) {
            if snapshot.sessions.isEmpty {
                emptyState("No running Claude or Codex CLI sessions.")
            } else {
                ForEach(snapshot.hosts.filter { grouped[$0.id] != nil }) { host in
                    machineHeader(host)
                    ForEach(grouped[host.id] ?? []) { session in
                        Divider().padding(.leading, 44)
                        sessionRow(session)
                    }
                }
                if snapshot.sessions.count > 12 {
                    Divider()
                    Button(showsAll ? "Show Less" : "Show All \(snapshot.sessions.count)") {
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
            } else if !store.isRemoteConfigured {
                Divider()
                notice("Remote discovery is off. Enable approved hosts in Settings.")
            }
            if let focusNotice {
                Divider()
                notice(focusNotice)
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
        return "\(project) · \(worktree)"
    }

    private func notice(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
    }

    private func emptyState(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.vertical, 18)
    }
}
