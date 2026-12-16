import ApplicationServices
@testable import DJRig
import XCTest

final class ProofPermissionTests: XCTestCase {
    func testDjayOnlyGrantAllowsLibraryAccess() {
        XCTAssertNil(ProofDjay.permissionRefusal(trusted: true, probe: .success))
    }

    func testTrustForAnotherAppDoesNotAllowControlOfDjay() {
        XCTAssertEqual(ProofDjay.permissionRefusal(trusted: true, probe: .apiDisabled), .controlNotAllowed)
    }

    func testUntrustedProcessCannotLoad() {
        XCTAssertEqual(ProofDjay.permissionRefusal(trusted: false, probe: .success), .controlNotAllowed)
    }

    func testUnresponsiveDjayDoesNotImplyPermissionDenial() {
        XCTAssertEqual(ProofDjay.permissionRefusal(trusted: true, probe: .cannotComplete), .focusChanged)
    }
}
