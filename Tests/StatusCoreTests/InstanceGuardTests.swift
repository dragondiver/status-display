import XCTest
@testable import StatusCore

final class EndpointOwnershipTests: XCTestCase {
    func testMayRemoveOwnPid() {
        XCTAssertTrue(EndpointOwnership.mayRemove(endpoint: Endpoint(port: 1, pid: 111), ownPid: 111))
    }

    func testMayNotRemoveForeignPid() {
        XCTAssertFalse(EndpointOwnership.mayRemove(endpoint: Endpoint(port: 1, pid: 111), ownPid: 222))
    }

    /// Alte Datei ohne `pid` (vor #27 geschrieben): gehört niemandem nachweislich.
    func testMayNotRemoveEndpointWithoutPid() {
        XCTAssertFalse(EndpointOwnership.mayRemove(endpoint: Endpoint(port: 1), ownPid: 111))
    }

    func testMayNotRemoveMissingEndpoint() {
        XCTAssertFalse(EndpointOwnership.mayRemove(endpoint: nil, ownPid: 111))
    }
}

final class SingleInstanceTests: XCTestCase {
    func testKeepsRunningWhenAlone() {
        XCTAssertFalse(SingleInstance.shouldQuit(runningPids: [111], ownPid: 111))
    }

    func testKeepsRunningWhenNoOtherInstanceListed() {
        XCTAssertFalse(SingleInstance.shouldQuit(runningPids: [], ownPid: 111))
    }

    func testQuitsWhenAnotherInstanceIsRunning() {
        XCTAssertTrue(SingleInstance.shouldQuit(runningPids: [111, 999], ownPid: 111))
    }

    /// Reihenfolge/Wiederholung egal, solange irgendeine fremde PID dabei ist.
    func testQuitsRegardlessOfOrder() {
        XCTAssertTrue(SingleInstance.shouldQuit(runningPids: [999, 111], ownPid: 111))
    }
}

final class EndpointLivenessTests: XCTestCase {
    func testKillResultMapping() {
        XCTAssertEqual(EndpointLiveness.liveness(killResult: 0, errnoValue: 0), .alive)
        XCTAssertEqual(EndpointLiveness.liveness(killResult: -1, errnoValue: ESRCH), .dead)
        XCTAssertEqual(EndpointLiveness.liveness(killResult: -1, errnoValue: EPERM), .foreign)
    }

    func testHookSendsOnlyWithLivingPid() {
        XCTAssertTrue(EndpointLiveness.hookMaySend(endpoint: Endpoint(port: 1, pid: 5), probe: { _ in .alive }))
        XCTAssertFalse(EndpointLiveness.hookMaySend(endpoint: Endpoint(port: 1, pid: 5), probe: { _ in .dead }))
        XCTAssertFalse(EndpointLiveness.hookMaySend(endpoint: Endpoint(port: 1, pid: 5), probe: { _ in .foreign }))
    }

    func testHookDoesNotSendWithoutPidOrFile() {
        XCTAssertFalse(EndpointLiveness.hookMaySend(endpoint: Endpoint(port: 1), probe: { _ in .alive }))
        XCTAssertFalse(EndpointLiveness.hookMaySend(endpoint: nil, probe: { _ in .alive }))
    }

    func testRealProbe() {
        let own = ProcessInfo.processInfo.processIdentifier
        XCTAssertEqual(EndpointLiveness.probe(own), .alive)
        XCTAssertEqual(EndpointLiveness.probe(0), .dead)
        XCTAssertEqual(EndpointLiveness.probe(-5), .dead)
        // PID 1 (launchd) gehört root: für einen normalen Benutzer EPERM.
        if getuid() != 0 { XCTAssertEqual(EndpointLiveness.probe(1), .foreign) }
    }

    func testRemovesOnlyDeadPid() {
        XCTAssertTrue(EndpointLiveness.mayRemoveStale(endpoint: Endpoint(port: 1, pid: 5), probe: { _ in .dead }))
        XCTAssertFalse(EndpointLiveness.mayRemoveStale(endpoint: Endpoint(port: 1, pid: 5), probe: { _ in .foreign }))
        XCTAssertFalse(EndpointLiveness.mayRemoveStale(endpoint: Endpoint(port: 1, pid: 5), probe: { _ in .alive }))
        XCTAssertFalse(EndpointLiveness.mayRemoveStale(endpoint: Endpoint(port: 1), probe: { _ in .dead }))
        XCTAssertFalse(EndpointLiveness.mayRemoveStale(endpoint: nil, probe: { _ in .dead }))
    }

    func testAppSupportRemovesStaleFileOnDisk() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sd83-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = AppSupport(directory: dir)
        try s.writeEndpoint(Endpoint(port: 1, pid: 5))
        s.removeEndpointIfStale(probe: { _ in .foreign })
        XCTAssertNotNil(s.readEndpoint())
        s.removeEndpointIfStale(probe: { _ in .dead })
        XCTAssertNil(s.readEndpoint())
    }
}
