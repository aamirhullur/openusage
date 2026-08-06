import Foundation

/// Build-time configuration for the PostHog project. The project token is a client-side, write-only
/// key (it ships in every distributed binary, like any analytics SDK key), so it is safe to commit;
/// an `OPENUSAGE_POSTHOG_TOKEN` environment override is supported for local testing without editing
/// source. The host is region-bound — a US token will not ingest against the EU host.
enum TelemetryConfig {
    /// Sentinel meaning "no real token configured" — the sink stays inert (no setup, no network) while
    /// the resolved token equals this. Do NOT change this value.
    static let placeholderToken = "phc_REPLACE_ME"

    /// The project token baked into the build. Replace `phc_REPLACE_ME` with the real US-region
    /// `phc_…` key (safe to commit — it's a client write-only key), or leave it and set
    /// `OPENUSAGE_POSTHOG_TOKEN` at runtime for local testing.
    private static let bakedToken = "phc_vGEqXEpQNwViyKnMNWvmKWpv8XxMT3yaeYi6gfidr4nf"

    static let disabledInfoKey = "OpenUsageDisableTelemetry"

    static var token: String {
        resolvedToken(
            environmentValue: ProcessInfo.processInfo.environment["OPENUSAGE_POSTHOG_TOKEN"],
            bakedValue: bakedToken,
            disabled: Bundle.main.object(forInfoDictionaryKey: disabledInfoKey) as? Bool == true
        )
    }

    /// A packaged local fork can disable the upstream PostHog project before SDK setup. This is
    /// stronger than a persisted opt-out because no remote configuration request or crash handler is
    /// initialized on the fork's first launch.
    nonisolated static func resolvedToken(
        environmentValue: String?,
        bakedValue: String,
        disabled: Bool
    ) -> String {
        guard !disabled else { return placeholderToken }
        let environmentValue = environmentValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let environmentValue, !environmentValue.isEmpty { return environmentValue }
        return bakedValue
    }

    /// US cloud. Switch to "https://eu.i.posthog.com" only with an EU-region project token.
    static let host = "https://us.i.posthog.com"
}

/// The transport seam telemetry is emitted through. Abstracted from PostHog so the recorder's
/// daily-rollup/dedup logic can be unit-tested against a fake sink.
@MainActor
protocol TelemetrySink: AnyObject {
    func capture(_ event: String, _ properties: [String: Any])
    /// Mirror the user's opt-out choice onto the underlying SDK at runtime.
    func setEnabled(_ enabled: Bool)
    func flush()
}

/// Telemetry-free sink for the local fork. The type name is retained to minimize the fork's diff from
/// upstream, but it intentionally links no analytics SDK, initializes no crash handler, and performs
/// no network activity. The existing preference and recorder remain harmless no-ops.
@MainActor
final class PostHogTelemetrySink: TelemetrySink {
    nonisolated static func errorAutocaptureEnabled(telemetryEnabled _: Bool) -> Bool { false }

    init(enabled _: Bool, token _: String = TelemetryConfig.token, host _: String = TelemetryConfig.host) {
        AppLog.info(.config, "telemetry inert: disabled in local fork build")
    }

    func capture(_: String, _: [String: Any]) {}

    func setEnabled(_: Bool) {}

    func flush() {}
}
