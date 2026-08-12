import XCTest
@testable import OpenUsage

final class FleetSummaryTests: XCTestCase {
    /// Only machines with no parent are top-level. Nia and Gilfoyle are usage-hub agents nested under
    /// the Hermes VM, so they must never inflate the machine count even when they carry their own
    /// sources.
    func testMachineCountCountsOnlyTopLevelMachinesWithSources() {
        let machines = [
            summary(.mac, sourceCount: 3),
            summary(.hermesVM, sourceCount: 3),
            summary(.nia, sourceCount: 2),
            summary(.gilfoyle, sourceCount: 2),
        ]

        let result = FleetNavSummary.make(machines: machines, liveSessionCount: 0)

        XCTAssertEqual(result.machineCount, 2)
    }

    func testMachineCountIgnoresTopLevelMachinesWithoutSources() {
        let machines = [
            summary(.mac, sourceCount: 1),
            summary(.hermesVM, sourceCount: 0),
        ]

        XCTAssertEqual(
            FleetNavSummary.make(machines: machines, liveSessionCount: 0).machineCount,
            1
        )
    }

    /// New semantics: "live" is every discovered CLI session (local plus SSH) and nothing else. Running
    /// remote agents do not feed this count - they show only as status dots in the machines card.
    func testLiveCountIsTheDiscoveredSessionCount() {
        let result = FleetNavSummary.make(
            machines: [summary(.mac, sourceCount: 1)],
            liveSessionCount: 3
        )

        XCTAssertEqual(result.liveCount, 3)
        XCTAssertTrue(result.hasLive)
    }

    func testHasLiveIsFalseWhenNoSessions() {
        let result = FleetNavSummary.make(
            machines: [summary(.mac, sourceCount: 1)],
            liveSessionCount: 0
        )

        XCTAssertEqual(result.liveCount, 0)
        XCTAssertFalse(result.hasLive)
    }

    /// The topology powering the counts: only Mac and the Hermes VM are top-level; the agents nest under
    /// the VM.
    func testMachineTopologyNestsAgentsUnderVM() {
        XCTAssertEqual(MachineUsageMachine.topLevel, [.mac, .hermesVM])
        XCTAssertEqual(MachineUsageMachine.nia.parent, .hermesVM)
        XCTAssertEqual(MachineUsageMachine.gilfoyle.parent, .hermesVM)
        XCTAssertNil(MachineUsageMachine.mac.parent)
        XCTAssertEqual(MachineUsageMachine.hermesVM.children, [.nia, .gilfoyle])
        XCTAssertEqual(MachineUsageMachine.nia.remoteAgentID, .nia)
    }

    private func summary(_ machine: MachineUsageMachine, sourceCount: Int) -> MachineUsageSummary {
        MachineUsageSummary(
            machine: machine,
            totalTokens: 0,
            costUSD: 0,
            sourceCount: sourceCount,
            pendingSourceCount: 0,
            oldestSourceSyncAt: nil
        )
    }
}
