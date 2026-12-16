import ApplicationServices
@testable import DJRig
import XCTest

final class ProofPermissionTests: XCTestCase {
    func testDjayGrantAndEventAccessAllowLoad() {
        XCTAssertNil(ProofDjay.permissionRefusal(screenCapture: true, trusted: true, postEvents: true,
                                                 probe: .success))
    }

    /// macOS 27.3: a grant limited to djay reads djay but cannot post the drag's mouse events.
    func testDjayOnlyGrantWithoutEventAccessRefusesBeforeDragging() {
        XCTAssertEqual(ProofDjay.permissionRefusal(screenCapture: true, trusted: true, postEvents: false,
                                                   probe: .success),
                       .eventsNotAllowed)
    }

    func testTrustForAnotherAppDoesNotAllowControlOfDjay() throws {
        let denied = try XCTUnwrap(AXError(rawValue: -25211))
        XCTAssertEqual(ProofDjay.permissionRefusal(screenCapture: true, trusted: true, postEvents: true,
                                                   probe: denied),
                       .controlNotAllowed)
    }

    func testScreenRecordingRequiredEvenWithDjayGrant() {
        XCTAssertEqual(ProofDjay.permissionRefusal(screenCapture: false, trusted: true, postEvents: true,
                                                   probe: .success),
                       .screenRecordingMissing)
    }

    func testUntrustedProcessCannotLoad() {
        XCTAssertEqual(ProofDjay.permissionRefusal(screenCapture: true, trusted: false, postEvents: true,
                                                   probe: .success),
                       .controlNotAllowed)
    }

    func testUnresponsiveDjayDoesNotImplyPermissionDenial() {
        XCTAssertEqual(ProofDjay.permissionRefusal(screenCapture: true, trusted: true, postEvents: true,
                                                   probe: .cannotComplete),
                       .protectionUnverified)
    }
}
