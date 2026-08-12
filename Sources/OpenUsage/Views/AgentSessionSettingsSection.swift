import SwiftUI

struct AgentSessionSettingsSection: View {
    let store: AgentSessionStore
    let remoteStatus: RemoteAgentStatusStore

    @AppStorage(AgentSessionSetting.showKey) private var showSessions = true
    @AppStorage(AgentSessionSetting.tailscaleEnabledKey) private var tailscaleEnabled = false
    @AppStorage(AgentSessionSetting.tailscaleHostsKey) private var tailscaleHosts = ""
    @AppStorage(AgentSessionSetting.sshEnabledKey) private var sshEnabled = false
    @AppStorage(AgentSessionSetting.sshAliasKey) private var sshAlias = ""
    @AppStorage(DensitySetting.key) private var density = DensitySetting.regular

    var body: some View {
        VStack(alignment: .leading, spacing: density.headerToCardSpacing) {
            Text("Live Sessions")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
            VStack(spacing: 0) {
                toggleRow("Show Live Sessions", binding: $showSessions)
                Divider()
                toggleRow("Tailscale Discovery", binding: $tailscaleEnabled)
                if tailscaleEnabled {
                    Divider()
                    field(
                        title: "Approved Hosts",
                        placeholder: "hermes, another-host",
                        text: $tailscaleHosts,
                        help: "Comma-separated allowlist. Hostnames are stored only in this app."
                    )
                }
                Divider()
                toggleRow("Read-only SSH Probe", binding: $sshEnabled)
                if sshEnabled {
                    Divider()
                    field(
                        title: "SSH Alias",
                        placeholder: "approved-devbox",
                        text: $sshAlias,
                        help: sshHelp
                    )
                }
                Divider()
                Button {
                    Task {
                        async let sessions: Void = store.refresh(force: true)
                        async let agents: Void = remoteStatus.refresh(force: true)
                        _ = await (sessions, agents)
                    }
                } label: {
                    HStack(spacing: 7) {
                        if store.isRefreshing || remoteStatus.isRefreshing {
                            ProgressView().controlSize(.mini)
                        }
                        Text(store.isRefreshing || remoteStatus.isRefreshing ? "Refreshing…" : "Refresh Sessions")
                            .frame(maxWidth: .infinity)
                    }
                }
                .glassButtonStyle()
                .disabled(!showSessions || store.isRefreshing || remoteStatus.isRefreshing || !settingsAreValid)
                .padding(.horizontal, 12)
                .padding(.vertical, density.controlRowPadding)
            }
            .cardSurface()

            Text(remoteStatusMessage)
                .font(.caption2)
                .foregroundStyle(remoteStatus.errorMessage == nil ? AnyShapeStyle(.secondary) : Theme.notice)
                .padding(.horizontal, 8)
        }
        .onChange(of: showSessions) { _, enabled in
            // On enable, kick a refresh. On disable, still call refresh so the store clears its
            // snapshot immediately (the guard inside `refresh` empties it) instead of leaving stale
            // discovered sessions visible until the next periodic tick.
            if enabled { refresh() } else { Task { await store.refresh() } }
        }
        .onChange(of: tailscaleEnabled) { _, _ in refresh() }
        .onChange(of: sshEnabled) { _, _ in refresh() }
    }

    private func toggleRow(_ title: String, binding: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Text(title)
            Spacer(minLength: 8)
            Toggle("", isOn: binding).settingsSwitchStyle()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, density.controlRowPadding)
    }

    private func field(
        title: String,
        placeholder: String,
        text: Binding<String>,
        help: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .onSubmit { refresh() }
            Text(help)
                .font(.caption2)
                .foregroundStyle(settingsAreValid ? AnyShapeStyle(.secondary) : Theme.notice)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, density.controlRowPadding)
    }

    private var settingsAreValid: Bool {
        (!tailscaleEnabled || !AgentSessionStore.hostAllowlist(tailscaleHosts).isEmpty)
            && (!sshEnabled || SSHSessionProbe.sanitizedAlias(sshAlias) != nil)
    }

    private var sshHelp: String {
        if sshEnabled, SSHSessionProbe.sanitizedAlias(sshAlias) == nil {
            return "Use one non-admin SSH config alias. Options, whitespace, Runner, and admin aliases are rejected."
        }
        return "BatchMode only, strict host keys, five-second bound, and a fixed read-only process command."
    }

    private var remoteStatusMessage: String {
        if !remoteStatus.isConfigured {
            return "Nia and Gilfoyle use agent-status.json beside the Machines snapshot when published."
        }
        if let error = remoteStatus.errorMessage { return error }
        return remoteStatus.snapshot == nil
            ? "Nia and Gilfoyle status has not refreshed yet."
            : "Nia and Gilfoyle status is connected through the aggregate-only snapshot."
    }

    private func refresh() {
        guard showSessions, settingsAreValid else { return }
        Task {
            async let sessions: Void = store.refresh(force: true)
            async let agents: Void = remoteStatus.refresh(force: true)
            _ = await (sessions, agents)
        }
    }
}
