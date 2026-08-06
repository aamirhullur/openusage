import XCTest
@testable import OpenUsage

/// Pins the local fork's telemetry-free contract: no crash handler is installed even if the retained
/// preference says telemetry is enabled.
final class TelemetrySinkTests: XCTestCase {
    func testPackagedForkCanDisableTelemetryBeforeSDKSetup() {
        XCTAssertEqual(
            TelemetryConfig.resolvedToken(
                environmentValue: "phc_override",
                bakedValue: "phc_baked",
                disabled: true
            ),
            TelemetryConfig.placeholderToken
        )
    }

    func testEnvironmentOverrideStillWinsForNormalBuilds() {
        XCTAssertEqual(
            TelemetryConfig.resolvedToken(
                environmentValue: "  phc_override  ",
                bakedValue: "phc_baked",
                disabled: false
            ),
            "phc_override"
        )
    }

    func testErrorAutocaptureIsAlwaysDisabledInFork() {
        XCTAssertFalse(
            PostHogTelemetrySink.errorAutocaptureEnabled(telemetryEnabled: true),
            "the local fork must never arm exception autocapture"
        )
        XCTAssertFalse(
            PostHogTelemetrySink.errorAutocaptureEnabled(telemetryEnabled: false),
            "crash autocapture must be off when the user has opted out of telemetry"
        )
    }
}
