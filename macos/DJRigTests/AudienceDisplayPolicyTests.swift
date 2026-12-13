@testable import DJRig
import XCTest

final class AudienceDisplayPolicyTests: XCTestCase {
    private func display(
        _ id: UInt32, main: Bool = false, mirrored: Bool = false, asleep: Bool = false
    ) -> AudienceDisplay {
        AudienceDisplay(id: id, name: "Display \(id)", isMain: main, isMirrored: mirrored, isAsleep: asleep)
    }

    func testOnlyExtendedAwakeSecondariesAreOffered() {
        let all = [display(1, main: true), display(2), display(3, mirrored: true), display(4, asleep: true)]
        XCTAssertEqual(AudienceDisplayPolicy.destinations(all).map(\.id), [2])
    }

    func testPrimaryAndMirroredAreRejected() {
        let all = [display(1, main: true), display(2, mirrored: true)]
        XCTAssertEqual(AudienceDisplayPolicy.validate(1, in: all), .rejected(.primary))
        XCTAssertEqual(AudienceDisplayPolicy.validate(2, in: all), .rejected(.mirrored))
    }

    func testMissingDisplayIsRejected() {
        XCTAssertEqual(
            AudienceDisplayPolicy.validate(9, in: [display(1, main: true)]), .rejected(.missing)
        )
    }

    func testAmbiguousTopologyOffersNothing() {
        let duplicated = [display(1, main: true), display(2), display(2)]
        XCTAssertTrue(AudienceDisplayPolicy.destinations(duplicated).isEmpty)
        XCTAssertEqual(AudienceDisplayPolicy.validate(2, in: duplicated), .rejected(.ambiguous))
        let noPrimary = [display(2), display(3)]
        XCTAssertEqual(AudienceDisplayPolicy.validate(2, in: noPrimary), .rejected(.ambiguous))
    }

    func testLossAfterUnplugBecomesUnsafe() {
        let before = [display(1, main: true), display(2)]
        let secondary = AudienceDestination(id: 2, name: "Display 2")
        XCTAssertEqual(AudienceDisplayPolicy.validate(2, in: before), .safe(secondary))
        XCTAssertEqual(AudienceDisplayPolicy.validate(2, in: [display(1, main: true)]), .rejected(.missing))
        let nowMirrored = [display(1, main: true), display(2, mirrored: true)]
        XCTAssertEqual(AudienceDisplayPolicy.validate(2, in: nowMirrored), .rejected(.mirrored))
    }
}
