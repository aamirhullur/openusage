import SwiftUI

struct MachineUsageSettingsSection: View {
    let store: MachineUsageStore

    @AppStorage(MachineUsageSetting.showKey) private var showMachines = true
    @AppStorage(MachineUsageSetting.endpointKey) private var endpoint = ""
    @AppStorage(DensitySetting.key) private var density = DensitySetting.regular

    var body: some View {
        VStack(alignment: .leading, spacing: density.headerToCardSpacing) {
            Text("Machines & Agents")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text("Show Machine Usage")
                    Spacer(minLength: 8)
                    Toggle("", isOn: $showMachines)
                        .settingsSwitchStyle()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, density.controlRowPadding)

                Divider()

                VStack(alignment: .leading, spacing: 7) {
                    Text("Snapshot URL")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    SecureField("https://example.invalid/data.json", text: $endpoint)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { refresh() }
                    Text(validationMessage)
                        .font(.caption2)
                        .foregroundStyle(validationColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, density.controlRowPadding)

                Divider()

                Button {
                    refresh()
                } label: {
                    HStack(spacing: 7) {
                        if store.isRefreshing {
                            ProgressView().controlSize(.mini)
                        }
                        Text(store.isRefreshing ? "Refreshing…" : "Refresh Machines")
                            .frame(maxWidth: .infinity)
                    }
                }
                .glassButtonStyle()
                .controlSize(.regular)
                .disabled(!showMachines || store.isRefreshing || validatedURL == nil)
                .padding(.horizontal, 12)
                .padding(.vertical, density.controlRowPadding)
            }
            .cardSurface()
        }
        .onChange(of: showMachines) { _, enabled in
            if enabled { refresh() }
        }
    }

    private var validatedURL: URL? {
        (try? MachineUsageEndpoint.url(from: endpoint)) ?? nil
    }

    private var validationMessage: String {
        if endpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Stored only in this app. Use a credential-free HTTPS snapshot URL."
        }
        if validatedURL == nil {
            return MachineUsageEndpointError.invalid.localizedDescription
        }
        if let error = store.errorMessage {
            return error
        }
        if store.snapshot != nil {
            return "Connected. Machine history stays separate from account quotas."
        }
        return "Press Return or Refresh Machines to connect."
    }

    private var validationColor: AnyShapeStyle {
        if !endpoint.isEmpty, validatedURL == nil { return Theme.notice }
        if store.errorMessage != nil { return Theme.notice }
        return AnyShapeStyle(.secondary)
    }

    private func refresh() {
        guard showMachines, validatedURL != nil else { return }
        Task { await store.refresh(force: true) }
    }
}
