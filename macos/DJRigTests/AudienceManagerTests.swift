@testable import DJRig
import XCTest

@MainActor
final class AudienceManagerTests: XCTestCase {
    private final class Recorder {
        var opens: [UInt32?] = []
        var scenes: [PublicScene] = []
        var closes = 0
        var canOpen = true
    }

    private static let midnight = Date(timeIntervalSince1970: 1_798_761_600)

    private var clockTime = AudienceManagerTests.midnight.addingTimeInterval(-60)

    private func make(_ recorder: Recorder) -> AudienceManager {
        let presenter = AudiencePresenter(
            open: { display in
                recorder.opens.append(display)
                return recorder.canOpen
            },
            present: { recorder.scenes.append($0) },
            close: { recorder.closes += 1 },
            failure: { "refused" }
        )
        let manager = AudienceManager(now: { [unowned self] in clockTime }, presenter: presenter)
        manager.timeZoneText = "UTC"
        manager.applySchedule()
        return manager
    }

    func testRehearsalAppliesDelayWithoutConsumingMidnightOrChangingVenueTime() {
        let manager = make(Recorder())
        defer { manager.shutdown() }
        clockTime = Self.midnight.addingTimeInterval(-7200)
        manager.latencyText = "1500"
        manager.applySchedule()
        manager.armPreview()
        manager.toggleRehearsal()
        XCTAssertEqual(manager.scene, .countdown(2099))
        clockTime.addTimeInterval(2098.5)
        manager.tick()
        XCTAssertEqual(manager.scene, .celebration)
        clockTime.addTimeInterval(30)
        manager.tick()
        XCTAssertNil(manager.rehearsalTarget)
        XCTAssertEqual(manager.scene, .blackout)
        manager.selectMode(.countdown)
        XCTAssertEqual(manager.scene, .countdown(5070))
        clockTime = Self.midnight.addingTimeInterval(-1.5)
        manager.tick()
        XCTAssertEqual(manager.scene, .celebration)
    }

    func testRehearsalCannotOverrideLockCutOrLoss() {
        let manager = make(Recorder())
        defer { manager.shutdown() }
        manager.armPreview()
        manager.locked = true
        manager.toggleRehearsal()
        XCTAssertNil(manager.rehearsalTarget)
        manager.locked = false
        manager.cutToBlack()
        manager.toggleRehearsal()
        XCTAssertNil(manager.rehearsalTarget)
        manager.resume()
        manager.toggleRehearsal()
        manager.outputLost()
        manager.armPreview()
        XCTAssertNil(manager.rehearsalTarget)
        XCTAssertEqual(manager.scene, .blackout)
    }

    func testDefaultsToOffWithoutOpeningAnything() {
        let recorder = Recorder()
        let manager = make(recorder)
        XCTAssertFalse(manager.armed)
        XCTAssertEqual(manager.mode, .blackout)
        XCTAssertTrue(recorder.opens.isEmpty)
        XCTAssertTrue(recorder.scenes.isEmpty)
        manager.tick()
        manager.update(track: PublicTrack(title: "A", artist: "B"))
        XCTAssertTrue(recorder.scenes.isEmpty)
    }

    func testArmIsRefusedWhileLockedAndWhenOutputFails() {
        let recorder = Recorder()
        let manager = make(recorder)
        manager.locked = true
        manager.armPreview()
        XCTAssertFalse(manager.armed)
        XCTAssertTrue(recorder.opens.isEmpty)
        manager.locked = false
        recorder.canOpen = false
        manager.armPreview()
        XCTAssertFalse(manager.armed)
        XCTAssertTrue(manager.status.contains("refused"))
    }

    func testPreviewIsLabelledAndNeverMistakenForOutput() {
        let recorder = Recorder()
        let manager = make(recorder)
        manager.armPreview()
        XCTAssertTrue(manager.armed)
        XCTAssertTrue(manager.isPreview)
        XCTAssertEqual(recorder.opens.count, 1)
        XCTAssertNil(recorder.opens[0])
        XCTAssertTrue(manager.outputLabel.contains("PREVIEW"))
    }

    func testArmDisplayNeedsAChosenDisplayInAnyMode() {
        let recorder = Recorder()
        let manager = make(recorder)
        manager.armDisplay()
        XCTAssertFalse(manager.armed)
        XCTAssertTrue(recorder.opens.isEmpty)
        manager.display = 7
        manager.mode = .visual
        manager.armDisplay()
        XCTAssertTrue(manager.armed)
        XCTAssertEqual(manager.mode, .visual)
        XCTAssertEqual(recorder.opens, [7])
        XCTAssertFalse(manager.isPreview)
    }

    func testCutToBlackWinsUntilResumedAndWorksUnderLock() {
        let recorder = Recorder()
        let manager = make(recorder)
        manager.display = 3
        manager.mode = .countdown
        manager.armDisplay()
        guard case .countdown = manager.scene else { return XCTFail("expected countdown") }
        manager.locked = true
        manager.cutToBlack()
        XCTAssertEqual(manager.scene, .blackout)
        XCTAssertEqual(recorder.scenes.last, .blackout)
        clockTime = clockTime.addingTimeInterval(10)
        manager.tick()
        XCTAssertEqual(manager.scene, .blackout)
        manager.resume()
        guard case .countdown = manager.scene else { return XCTFail("expected countdown after resume") }
    }

    func testCountdownRunsFromWallClockWithoutTrackOrSessionInput() {
        let recorder = Recorder()
        let manager = make(recorder)
        manager.display = 3
        manager.mode = .countdown
        manager.armDisplay()
        clockTime = Self.midnight.addingTimeInterval(1)
        manager.tick()
        XCTAssertEqual(manager.scene, .celebration)
        XCTAssertEqual(recorder.scenes.filter { $0 == .celebration }.count, 1)
        manager.tick()
        manager.tick()
        XCTAssertEqual(recorder.scenes.filter { $0 == .celebration }.count, 1)
    }

    func testLossClosesStateAndNeverReconnects() {
        let recorder = Recorder()
        let manager = make(recorder)
        manager.display = 3
        manager.mode = .countdown
        manager.armDisplay()
        let presented = recorder.scenes.count
        manager.outputLost()
        XCTAssertFalse(manager.armed)
        XCTAssertEqual(manager.scene, .blackout)
        clockTime = clockTime.addingTimeInterval(5)
        manager.tick()
        manager.update(track: PublicTrack(title: "A", artist: "B"))
        XCTAssertEqual(recorder.scenes.count, presented)
        XCTAssertEqual(recorder.opens.count, 1)
        manager.arm()
        XCTAssertEqual(recorder.opens.count, 2)
    }

    func testDisarmAndShutdownCloseOutputAndStayOff() {
        let recorder = Recorder()
        let manager = make(recorder)
        manager.armPreview()
        manager.disarm()
        XCTAssertFalse(manager.armed)
        XCTAssertEqual(recorder.closes, 1)
        manager.armPreview()
        manager.shutdown()
        XCTAssertFalse(manager.armed)
        XCTAssertEqual(recorder.closes, 2)
    }

    func testNowPlayingShowsOnlyInjectedTrackAndClearsIt() {
        let recorder = Recorder()
        let manager = make(recorder)
        manager.armPreview()
        manager.selectMode(.nowPlaying)
        XCTAssertEqual(manager.scene, .nowPlaying(nil))
        let track = PublicTrack(title: "Song", artist: "Artist")
        manager.update(track: track)
        XCTAssertEqual(manager.scene, .nowPlaying(nil), "opt-in is off by default")
        manager.setShareTrack(true)
        XCTAssertEqual(manager.scene, .nowPlaying(track))
        manager.update(track: nil)
        XCTAssertEqual(manager.scene, .nowPlaying(nil))
        manager.update(track: track)
        manager.setShareTrack(false)
        XCTAssertEqual(manager.scene, .nowPlaying(nil))
    }

    func testSharingIsRevokedOnDisarmAndLoss() {
        let manager = make(Recorder())
        let track = PublicTrack(title: "Song", artist: "Artist")
        manager.armPreview()
        manager.setShareTrack(true)
        manager.disarm()
        XCTAssertFalse(manager.shareTrack)
        manager.armPreview()
        manager.selectMode(.nowPlaying)
        manager.update(track: track)
        XCTAssertEqual(manager.scene, .nowPlaying(nil))
        manager.setShareTrack(true)
        manager.outputLost()
        XCTAssertFalse(manager.shareTrack)
    }

    func testReconnectKeepsOneCelebration() {
        let recorder = Recorder()
        let manager = make(recorder)
        manager.display = 3
        manager.mode = .countdown
        manager.armDisplay()
        clockTime = Self.midnight.addingTimeInterval(1)
        manager.tick()
        manager.outputLost()
        XCTAssertNil(manager.display)
        clockTime = Self.midnight.addingTimeInterval(60)
        manager.display = 3
        manager.armDisplay()
        XCTAssertTrue(manager.armed)
        XCTAssertEqual(manager.scene, .blackout)
        clockTime = Self.midnight.addingTimeInterval(1)
        manager.applySchedule()
        manager.disarm()
        manager.armDisplay()
        XCTAssertEqual(recorder.opens, [3, 3, 3])
        XCTAssertEqual(manager.scene, .blackout)
        XCTAssertEqual(recorder.scenes.filter { $0 == .celebration }.count, 1)
    }
}

extension AudienceManagerTests {
    func testScheduleEditsAreRefusedUnderLock() {
        let manager = make(Recorder())
        let good = manager.schedule
        manager.locked = true
        XCTAssertFalse(manager.scheduleEditable)
        manager.latencyText = "500"
        manager.applySchedule()
        XCTAssertEqual(manager.schedule, good)
        XCTAssertNotNil(manager.scheduleError)
        manager.locked = false
        manager.applySchedule()
        XCTAssertEqual(manager.schedule.latencyMilliseconds, 500)
    }

    func testScheduleEntryRejectsBadInputAndKeepsLastGoodSchedule() {
        let manager = make(Recorder())
        let good = manager.schedule
        manager.timeZoneText = "Not/AZone"
        manager.applySchedule()
        XCTAssertNotNil(manager.scheduleError)
        XCTAssertEqual(manager.schedule, good)
        manager.timeZoneText = "UTC"
        manager.latencyText = "abc"
        manager.applySchedule()
        XCTAssertNotNil(manager.scheduleError)
        manager.latencyText = "-5"
        manager.applySchedule()
        XCTAssertNotNil(manager.scheduleError)
        manager.latencyText = "250"
        manager.applySchedule()
        XCTAssertNil(manager.scheduleError)
        XCTAssertEqual(manager.schedule.latencyMilliseconds, 250)
        XCTAssertEqual(manager.remainingSeconds, 60)
    }
}
