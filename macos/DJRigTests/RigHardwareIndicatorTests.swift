@testable import DJRig
import XCTest

final class RigHardwareIndicatorTests: XCTestCase {
    func testNormalTakeoverDoesNotShowRecoveryWarning() {
        func state(_ phase: RigHardware.Phase) -> RigHardwareIndicator {
            RigHardwareIndicator(phase: phase, operation: .ready, needsRecovery: true, hasWarning: false)
        }
        XCTAssertEqual(state(.starting), .starting)
        XCTAssertEqual(state(.waitingForInput), .waitingForInput)
        XCTAssertEqual(state(.running), .running)
        XCTAssertEqual(state(.recovering), .restoring)
        XCTAssertEqual(state(.idle), .recoveryRequired)
    }

    func testFaultsRemainVisibleWhenControlsAreRunningOrNeverCameUp() {
        func state(_ phase: RigHardware.Phase, warning: Bool) -> RigHardwareIndicator {
            RigHardwareIndicator(phase: phase, operation: .ready, needsRecovery: false, hasWarning: warning)
        }
        XCTAssertEqual(state(.recovering, warning: false), .checkingRecovery)
        XCTAssertEqual(state(.running, warning: true), .attention)
        XCTAssertEqual(state(.readFailed, warning: false), .attention)
        XCTAssertEqual(state(.idle, warning: true), .attention)
        XCTAssertEqual(state(.idle, warning: false), .off)
    }
}
