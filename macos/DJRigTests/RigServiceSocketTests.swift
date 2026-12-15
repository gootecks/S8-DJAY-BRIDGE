@testable import DJRig
import XCTest

final class RigServiceSocketTests: XCTestCase {
    func testSocketListingIncludesWildcardIPv6AndNonLoopbackOccupants() {
        let tcp = "f8\ntIPv4\nPTCP\nn192.0.2.5:10002\nTST=LISTEN\n"
        let udp4 = "f4\ntIPv4\nPUDP\nn*:10000\n"
        let udp6 = "f5\ntIPv6\nPUDP\nn[fe80::1%en0]:10000\n"
        let process = "p512\n"
        XCTAssertEqual(RigServiceSocketCheck.inspect(process + tcp), .telemetryOccupied)
        XCTAssertEqual(RigServiceSocketCheck.inspect(process + udp4), .oscOccupied)
        XCTAssertEqual(RigServiceSocketCheck.inspect(process + udp6), .oscOccupied)
        XCTAssertEqual(RigServiceSocketCheck.inspect(process + udp4 + "p513\n" + tcp), .telemetryOccupied)
    }

    func testRefreshRequiresBothPortsOnTheSameExclusiveReceiver() {
        let osc = "f4\ntIPv4\nPUDP\nn127.0.0.1:10000\n"
        let telemetry = "f5\ntIPv4\nPTCP\nn127.0.0.1:10002\nTST=LISTEN\n"
        XCTAssertEqual(RigServiceSocketCheck.receiverPID("p512\n" + osc + telemetry), 512)
        XCTAssertNil(RigServiceSocketCheck.receiverPID("p512\n" + osc + "p513\n" + telemetry))
        XCTAssertNil(RigServiceSocketCheck.receiverPID("p512\n" + osc + telemetry + "p513\n" + osc))
        XCTAssertNil(RigServiceSocketCheck.receiverPID("p512\n" + osc))
        XCTAssertNil(RigServiceSocketCheck.receiverPID("p512\n" + osc + telemetry + "f9\n"))
        let established = "f9\ntIPv4\nPTCP\nn127.0.0.1:10002->127.0.0.1:50123\nTST=ESTABLISHED\n"
        XCTAssertNil(RigServiceSocketCheck.receiverPID("p512\n" + osc + telemetry + "p513\n" + established))
    }

    func testSocketListingAcceptsUnboundDatagramsWithoutHidingASharedPort() {
        let unbound = "p512\nf4\ntIPv4\nPUDP\nn*:*\nf5\ntIPv6\nPUDP\nn*:*\n"
        let occupied = "f6\ntIPv4\nPUDP\nn*:10000\n"
        XCTAssertEqual(RigServiceSocketCheck.inspect(unbound), .available)
        XCTAssertEqual(RigServiceSocketCheck.inspect(unbound + occupied), .oscOccupied)
    }

    func testSocketListingExaminesLocalPortAndDoesNotMistakeConnectionsForListeners() {
        let established = "p512\nf8\ntIPv4\nPTCP\nn127.0.0.1:54321->192.0.2.5:10002\nTST=ESTABLISHED\n"
        let connected = "f9\ntIPv6\nPUDP\nn[::1]:54321->[::1]:10000\n"
        let connectedOSC = "f10\ntIPv6\nPUDP\nn[::1]:10000->[::1]:54321\n"
        XCTAssertEqual(RigServiceSocketCheck.inspect(established + connected), .available)
        XCTAssertEqual(RigServiceSocketCheck.inspect(established + connectedOSC), .oscOccupied)
    }

    func testSocketListingFailsClosedOnMissingOrUnrelatedData() {
        let pfkeyOnly = "Active PF_KEY sockets\nProto Recv-Q Send-Q Local Address Foreign Address (state)\n"
        let usable = "p512\nf4\ntIPv4\nPUDP\nn*:5353\n"
        let incomplete = [
            "", pfkeyOnly, "p512\n", "f4\ntIPv4\nPUDP\nn*:10000\n", "p512\nf4\ntIPv4\nn*:10000\n",
            "p512\nf4\ntIPv4\nPTCP\nn*:10002\n", "p512\nf4\ntunix\nPUDP\nn*:10000\n",
            "p512\nf4\ntIPv6\nPUDP\nn*:djay\n", usable + "f5\ntIPv6\nPUDP\n", String(usable.dropLast()),
            "p512\nf4\ntIPv4\nPTCP\nn*:*\nTST=CLOSED\n", "p512\nf4\ntIPv4\nPUDP\nn*:*->192.0.2.5:10000\n"
        ]
        for table in incomplete {
            XCTAssertEqual(RigServiceSocketCheck.inspect(table), .unverified, table)
        }
    }
}
