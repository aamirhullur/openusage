import XCTest
@testable import OpenUsage

final class LocalUsageServerTests: XCTestCase {
    func testConfiguredPortAcceptsInfoPlistInteger() {
        XCTAssertEqual(LocalUsageServer.resolvedPort(infoValue: 6737), 6737)
    }

    func testConfiguredPortAcceptsNumericString() {
        XCTAssertEqual(LocalUsageServer.resolvedPort(infoValue: "6738"), 6738)
    }

    func testConfiguredPortFallsBackForInvalidValues() {
        XCTAssertEqual(LocalUsageServer.resolvedPort(infoValue: 0), LocalUsageServer.defaultPort)
        XCTAssertEqual(LocalUsageServer.resolvedPort(infoValue: 65_536), LocalUsageServer.defaultPort)
        XCTAssertEqual(LocalUsageServer.resolvedPort(infoValue: "invalid"), LocalUsageServer.defaultPort)
    }
}
