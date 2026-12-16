import ApplicationServices
@testable import DJRig
import XCTest

final class ProofPermissionTests: XCTestCase {
    func testDjayGrantAllowsLoadWithoutGlobalEventAccess() {
        XCTAssertNil(ProofDjay.permissionRefusal(screenCapture: true, trusted: true, probe: .success))
    }

    func testTrustForAnotherAppDoesNotAllowControlOfDjay() throws {
        let denied = try XCTUnwrap(AXError(rawValue: -25211))
        XCTAssertEqual(ProofDjay.permissionRefusal(screenCapture: true, trusted: true, probe: denied),
                       .controlNotAllowed)
    }

    func testScreenRecordingRequiredEvenWithDjayGrant() {
        XCTAssertEqual(ProofDjay.permissionRefusal(screenCapture: false, trusted: true, probe: .success),
                       .screenRecordingMissing)
    }

    func testUntrustedProcessCannotLoad() {
        XCTAssertEqual(ProofDjay.permissionRefusal(screenCapture: true, trusted: false, probe: .success),
                       .controlNotAllowed)
    }

    func testUnresponsiveDjayDoesNotImplyPermissionDenial() {
        XCTAssertEqual(ProofDjay.permissionRefusal(screenCapture: true, trusted: true, probe: .cannotComplete),
                       .protectionUnverified)
    }
}
