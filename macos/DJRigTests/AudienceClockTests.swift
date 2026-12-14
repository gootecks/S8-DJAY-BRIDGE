@testable import DJRig
import XCTest

final class AudienceClockTests: XCTestCase {
    private let utcMidnight = Date(timeIntervalSince1970: 1_798_761_600)
    private let newYorkMidnight = Date(timeIntervalSince1970: 1_798_779_600)
    private let tokyoMidnight = Date(timeIntervalSince1970: 1_798_729_200)
    private let track = PublicTrack(title: "Song", artist: "Artist")

    private func schedule(_ zone: String = "America/New_York", latency: Int = 0) -> AudienceSchedule {
        AudienceSchedule(timeZoneID: zone, latencyMilliseconds: latency)
    }

    private func scene(
        _ clock: inout AudienceClock,
        _ offset: TimeInterval,
        from base: Date? = nil,
        _ plan: AudienceSchedule? = nil,
        mode: AudienceMode = .countdown
    ) -> PublicScene {
        let when = (base ?? newYorkMidnight).addingTimeInterval(offset)
        return clock.scene(at: when, schedule: plan ?? schedule(), mode: mode, track: track)
    }

    private func playing(_ clock: inout AudienceClock, _ shown: PublicTrack?) -> PublicScene {
        clock.scene(at: newYorkMidnight, schedule: schedule(), mode: .nowPlaying, track: shown)
    }

    func testTargetIsLocalMidnightInVenueZone() {
        XCTAssertEqual(schedule("America/New_York").target, newYorkMidnight)
        XCTAssertEqual(schedule("Asia/Tokyo").target, tokyoMidnight)
        XCTAssertEqual(schedule("UTC").target, utcMidnight)
    }

    func testInvalidZoneHasNoTargetAndStaysSafe() {
        var clock = AudienceClock()
        let bad = schedule("Mars/Olympus")
        XCTAssertNil(bad.target)
        XCTAssertNil(bad.cue)
        XCTAssertEqual(scene(&clock, -5, bad), .blackout)
        XCTAssertEqual(scene(&clock, 0, bad), .blackout)
        XCTAssertEqual(scene(&clock, 1, schedule("")), .blackout)
    }

    func testCountdownRoundsUpAndCelebratesExactlyAtTarget() {
        var clock = AudienceClock()
        XCTAssertEqual(scene(&clock, -10), .countdown(10))
        XCTAssertEqual(scene(&clock, -9.2), .countdown(10))
        XCTAssertEqual(scene(&clock, -1), .countdown(1))
        XCTAssertEqual(scene(&clock, -0.001), .countdown(1))
        XCTAssertEqual(scene(&clock, 0), .celebration)
    }

    func testPositiveLatencyAdvancesCueAndNegativeIsIgnored() {
        var clock = AudienceClock()
        let delayed = schedule(latency: 1500)
        XCTAssertEqual(scene(&clock, -2, delayed), .countdown(1))
        XCTAssertEqual(scene(&clock, -1.5, delayed), .celebration)
        XCTAssertEqual(schedule(latency: -5000).cue, newYorkMidnight)
        let huge = schedule(latency: Int.max)
        XCTAssertEqual(huge.cue, newYorkMidnight.addingTimeInterval(-10))
        XCTAssertEqual(schedule(latency: Int.min).cue, newYorkMidnight)
    }

    func testCelebrationEndsAfterWindowAndNeverReturns() {
        var clock = AudienceClock()
        XCTAssertEqual(scene(&clock, -1), .countdown(1))
        XCTAssertEqual(scene(&clock, 29.9), .celebration)
        XCTAssertEqual(scene(&clock, 30), .blackout)
        XCTAssertEqual(scene(&clock, 31), .blackout)
        XCTAssertEqual(scene(&clock, 3600), .blackout)
    }

    func testClockRollbackAfterCelebrationDoesNotRepeat() {
        var clock = AudienceClock()
        XCTAssertEqual(scene(&clock, -1), .countdown(1))
        XCTAssertEqual(scene(&clock, 5), .celebration)
        XCTAssertEqual(scene(&clock, -60), .blackout)
        XCTAssertEqual(scene(&clock, -1), .blackout)
        XCTAssertEqual(scene(&clock, 5), .blackout)
    }

    func testSmallRollbackInsideWindowKeepsSingleCelebration() {
        var clock = AudienceClock()
        XCTAssertEqual(scene(&clock, -1), .countdown(1))
        XCTAssertEqual(scene(&clock, 10), .celebration)
        XCTAssertEqual(scene(&clock, 4), .celebration)
        XCTAssertEqual(scene(&clock, 30), .blackout)
        XCTAssertEqual(scene(&clock, 5), .blackout)
    }

    func testRollbackBeforeFirstCrossingStillCountsDownOnce() {
        var clock = AudienceClock()
        XCTAssertEqual(scene(&clock, -5), .countdown(5))
        XCTAssertEqual(scene(&clock, -600), .countdown(600))
        XCTAssertEqual(scene(&clock, 0), .celebration)
    }

    func testLateEntryAfterGraceNeverCelebrates() {
        var fresh = AudienceClock()
        XCTAssertEqual(scene(&fresh, 5), .blackout)
        XCTAssertEqual(scene(&fresh, 6), .blackout)
        var edge = AudienceClock()
        XCTAssertEqual(scene(&edge, 1), .celebration)
        var restarted = AudienceClock()
        XCTAssertEqual(scene(&restarted, 2), .blackout)
        XCTAssertEqual(scene(&restarted, 3600), .blackout)
    }

    func testStalledTickerAcrossCueStillCelebratesWhenWithinWindow() {
        var clock = AudienceClock()
        XCTAssertEqual(scene(&clock, -1), .countdown(1))
        XCTAssertEqual(scene(&clock, 12), .celebration)
        var late = AudienceClock()
        XCTAssertEqual(scene(&late, -1), .countdown(1))
        XCTAssertEqual(scene(&late, 40), .blackout)
    }

    func testReconnectKeepsLatchAndRepeatsNothing() {
        var clock = AudienceClock()
        XCTAssertEqual(scene(&clock, -1), .countdown(1))
        XCTAssertEqual(scene(&clock, 0), .celebration)
        XCTAssertEqual(scene(&clock, 8), .celebration)
        XCTAssertEqual(scene(&clock, 31), .blackout)
        XCTAssertEqual(scene(&clock, 32), .blackout)
    }

    func testManualModesNeverFightTheClock() {
        var clock = AudienceClock()
        for offset in [-30.0, -1, 0, 10, 31] {
            XCTAssertEqual(scene(&clock, offset, mode: .blackout), .blackout)
            XCTAssertEqual(scene(&clock, offset, mode: .visual), .visual)
            XCTAssertEqual(scene(&clock, offset, mode: .nowPlaying), .nowPlaying(track))
        }
    }

    func testManualOverrideDuringCelebrationThenRearmDoesNotRepeat() {
        var clock = AudienceClock()
        XCTAssertEqual(scene(&clock, -1), .countdown(1))
        XCTAssertEqual(scene(&clock, 1), .celebration)
        XCTAssertEqual(scene(&clock, 2, mode: .blackout), .blackout)
        XCTAssertEqual(scene(&clock, 40, mode: .visual), .visual)
        XCTAssertEqual(scene(&clock, 41), .blackout)
        XCTAssertEqual(scene(&clock, -100), .blackout)
        XCTAssertEqual(scene(&clock, 5), .blackout)
    }

    func testManualModeAcrossCueBeforeRearmDoesNotMissOrDoubleFire() {
        var clock = AudienceClock()
        XCTAssertEqual(scene(&clock, -5, mode: .blackout), .blackout)
        XCTAssertEqual(scene(&clock, 10, mode: .blackout), .blackout)
        XCTAssertEqual(scene(&clock, 11), .celebration)
        XCTAssertEqual(scene(&clock, 31), .blackout)
        XCTAssertEqual(scene(&clock, 12), .blackout)
    }

    func testChangingDelayAfterCelebrationNeverRepeats() {
        var clock = AudienceClock()
        XCTAssertEqual(scene(&clock, -1), .countdown(1))
        XCTAssertEqual(scene(&clock, 31), .blackout)
        XCTAssertEqual(scene(&clock, -1, schedule(latency: 0)), .blackout)
        XCTAssertEqual(scene(&clock, -2, schedule(latency: 5000)), .blackout)
        XCTAssertEqual(scene(&clock, 2, schedule(latency: 0)), .blackout)
        XCTAssertEqual(scene(&clock, 33, schedule(latency: 5000)), .blackout)
    }

    func testChangingDelayBeforeCrossingMovesCueWithoutExtraCelebration() {
        var clock = AudienceClock()
        XCTAssertEqual(scene(&clock, -20), .countdown(20))
        let early = schedule(latency: 4000)
        XCTAssertEqual(scene(&clock, -5, early), .countdown(1))
        XCTAssertEqual(scene(&clock, -4, early), .celebration)
        XCTAssertEqual(scene(&clock, 40, early), .blackout)
        XCTAssertEqual(scene(&clock, 0, schedule(latency: 0)), .blackout)
    }

    func testEachZoneKeepsItsOwnLatch() {
        var clock = AudienceClock()
        XCTAssertEqual(scene(&clock, -1, from: tokyoMidnight, schedule("Asia/Tokyo")), .countdown(1))
        XCTAssertEqual(scene(&clock, 1, from: tokyoMidnight, schedule("Asia/Tokyo")), .celebration)
        XCTAssertEqual(scene(&clock, 31, from: tokyoMidnight, schedule("Asia/Tokyo")), .blackout)
        let york = schedule("America/New_York")
        XCTAssertEqual(scene(&clock, -1, from: newYorkMidnight, york), .countdown(1))
        XCTAssertEqual(scene(&clock, 0, from: newYorkMidnight, york), .celebration)
        XCTAssertEqual(scene(&clock, 1, from: tokyoMidnight, schedule("Asia/Tokyo")), .blackout)
    }

    func testImplausiblyFarCountdownIsBlackoutAndNeverGrowsUnbounded() {
        var clock = AudienceClock()
        let week = AudienceClock.maximumCountdownSeconds
        XCTAssertEqual(scene(&clock, -week - 1), .blackout)
        XCTAssertEqual(scene(&clock, -week), .countdown(Int(week)))
    }

    func testLatchSetStaysBounded() {
        var clock = AudienceClock()
        let zones = Array(TimeZone.knownTimeZoneIdentifiers.prefix(40))
        for zone in zones {
            _ = scene(&clock, -100, from: utcMidnight, schedule(zone))
        }
        XCTAssertEqual(scene(&clock, -100, from: utcMidnight, schedule("UTC")), .countdown(100))
    }

    func testNowPlayingSanitizesTrackAndHandlesMissing() {
        var clock = AudienceClock()
        XCTAssertEqual(playing(&clock, nil), .nowPlaying(nil))
        let blank = PublicTrack(title: "  \n", artist: "Someone")
        XCTAssertEqual(playing(&clock, blank), .nowPlaying(nil))
        let padded = PublicTrack(title: "  Title ", artist: " Band\n")
        XCTAssertEqual(playing(&clock, padded), .nowPlaying(PublicTrack(title: "Title", artist: "Band")))
        let huge = String(repeating: "a", count: 5000)
        let long = PublicTrack(title: huge, artist: huge)
        guard case let .nowPlaying(clipped?) = playing(&clock, long) else {
            return XCTFail("expected clipped track")
        }
        XCTAssertEqual(clipped.title.count, AudienceClock.maximumTextLength)
        XCTAssertEqual(clipped.artist.count, AudienceClock.maximumTextLength)
    }

    func testScheduleRoundTripsThroughCodableAndModesAreStable() throws {
        let plan = schedule("Europe/London", latency: 250)
        let data = try JSONEncoder().encode(plan)
        XCTAssertEqual(try JSONDecoder().decode(AudienceSchedule.self, from: data), plan)
        XCTAssertEqual(AudienceMode.allCases.map(\.rawValue), ["blackout", "nowPlaying", "countdown", "visual"])
    }
}
