@testable import DJRig
import XCTest

final class AudienceDisplayPolicyTests: XCTestCase {
    private func display(
        _ id: UInt32, main: Bool = false, mirrored: Bool = false, asleep: Bool = false
    ) -> AudienceDisplay {
        AudienceDisplay(id: id, name: "Display \(id)", isMain: main, isMirrored: mirrored, isAsleep: asleep)
    }

    func testHealthyTopologyOffersExtendedSecondariesInIDOrder() {
        let policy = AudienceDisplayPolicy([display(5), display(1, main: true), display(2)])
        let setup = policy.setup()
        XCTAssertEqual(setup.destinations.map(\.id), [2, 5])
        XCTAssertNil(setup.issue)
    }

    func testMixedTopologyOffersSafeSecondariesAndReportsMirroringBeforeSleep() {
        let policy = AudienceDisplayPolicy([
            display(1, main: true), display(2), display(3, mirrored: true), display(4, asleep: true)
        ])
        let setup = policy.setup()
        XCTAssertEqual(setup.destinations.map(\.id), [2])
        XCTAssertEqual(setup.issue, .mirrored)
        XCTAssertEqual(policy.validate(2), .safe(AudienceDestination(id: 2, name: "Display 2")))
        XCTAssertEqual(policy.validate(3), .rejected(.mirrored))
        XCTAssertEqual(policy.validate(4), .rejected(.asleep))
    }

    func testPrimaryOnlyMirrorSetStillReportsMirroring() {
        let policy = AudienceDisplayPolicy([display(1, main: true, mirrored: true)])
        let setup = policy.setup()
        XCTAssertTrue(setup.destinations.isEmpty)
        XCTAssertEqual(setup.issue, .mirrored)
        XCTAssertEqual(policy.validate(1), .rejected(.primary))
    }

    func testSleepingSecondaryIsReportedWithoutHidingAnAwakeSecondary() {
        let primary = display(1, main: true)
        let sleeping = display(3, asleep: true)
        let onlySleeping = AudienceDisplayPolicy([primary, sleeping]).setup()
        XCTAssertTrue(onlySleeping.destinations.isEmpty)
        XCTAssertEqual(onlySleeping.issue, .asleep)

        let mixed = AudienceDisplayPolicy([primary, display(2), sleeping]).setup()
        XCTAssertEqual(mixed.destinations.map(\.id), [2])
        XCTAssertEqual(mixed.issue, .asleep)
    }

    func testNoSecondaryIsReportedAsMissingEvenWhenPrimaryIsAsleep() {
        let policy = AudienceDisplayPolicy([display(1, main: true, asleep: true)])
        let setup = policy.setup()
        XCTAssertTrue(setup.destinations.isEmpty)
        XCTAssertEqual(setup.issue, .missing)
        XCTAssertEqual(policy.validate(9), .rejected(.missing))
    }

    func testAmbiguousTopologyOffersNothingAndTakesPriorityOverOtherIssues() {
        let layouts = [
            [],
            [display(2), display(3)],
            [display(1, main: true), display(2, main: true)],
            [display(1, main: true, mirrored: true), display(2), display(2, asleep: true)]
        ]
        for layout in layouts {
            let policy = AudienceDisplayPolicy(layout)
            let setup = policy.setup()
            XCTAssertTrue(setup.destinations.isEmpty, "\(layout)")
            XCTAssertEqual(setup.issue, .ambiguous, "\(layout)")
            XCTAssertEqual(policy.validate(2), .rejected(.ambiguous), "\(layout)")
        }
    }

    func testLossAfterUnplugBecomesUnsafe() {
        let primary = display(1, main: true)
        let before = AudienceDisplayPolicy([primary, display(2)])
        XCTAssertEqual(before.validate(2), .safe(AudienceDestination(id: 2, name: "Display 2")))
        XCTAssertEqual(AudienceDisplayPolicy([primary]).validate(2), .rejected(.missing))
        let nowMirrored = AudienceDisplayPolicy([primary, display(2, mirrored: true)])
        XCTAssertEqual(nowMirrored.validate(2), .rejected(.mirrored))
    }
}
