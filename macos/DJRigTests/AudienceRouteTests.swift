@testable import DJRig
import XCTest

final class AudienceRouteTests: XCTestCase {
    func testOnlyDefaultWithExplicitAssignments() {
        var values: [String: Any] = [
            "DJCrossfadeAssignment1": 2, "DJCrossfadeAssignment2": 0,
            "DJCrossfadeAssignment3": 1, "DJCrossfadeAssignment4": 9
        ]
        XCTAssertTrue(AudienceRoute.decode(values).isEmpty)
        for other in [0, 2, 3, 4, true, "1"] as [Any] {
            values["DJMasterCrossfadeStyle"] = other
            XCTAssertTrue(AudienceRoute.decode(values).isEmpty)
        }
        values["DJMasterCrossfadeStyle"] = 1
        XCTAssertEqual(AudienceRoute.decode(values), [1: .right, 2: .through, 3: .left])
        values["DJCrossfadeAssignment1"] = false
        values["DJCrossfadeAssignment2"] = nil
        values["DJCrossfadeAssignment4"] = 1.5
        XCTAssertEqual(AudienceRoute.decode(values), [3: .left])
    }
}
