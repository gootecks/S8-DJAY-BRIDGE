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
        let displays = [
            AudienceDisplay(id: 1, name: "Mac", isMain: true, isMirrored: false, isAsleep: false),
            AudienceDisplay(id: 3, name: "Extended", isMain: false, isMirrored: false, isAsleep: false),
            AudienceDisplay(id: 7, name: "TV", isMain: false, isMirrored: false, isAsleep: false)
        ]
        let output = AudienceOutput(displaySnapshot: { displays })
        let manager = AudienceManager(now: { [unowned self] in clockTime }, presenter: presenter, output: output)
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
        manager.setLayer(.countdown, enabled: true)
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
        XCTAssertTrue(manager.layers.isEmpty)
        XCTAssertTrue(recorder.opens.isEmpty)
        XCTAssertTrue(recorder.scenes.isEmpty)
        manager.tick()
        manager.update(.text(PublicTrack(title: "A", artist: "B")))
        XCTAssertTrue(recorder.scenes.isEmpty)
    }

    func testPreviewIsRefusedWhileLockedAndFailureKeepsSelection() {
        let recorder = Recorder()
        let manager = make(recorder)
        manager.display = 7
        manager.locked = true
        manager.armPreview()
        XCTAssertFalse(manager.armed)
        XCTAssertTrue(recorder.opens.isEmpty)
        XCTAssertEqual(manager.display, 7)
        manager.locked = false
        recorder.canOpen = false
        manager.armPreview()
        XCTAssertFalse(manager.armed)
        XCTAssertEqual(recorder.opens, [nil])
        XCTAssertEqual(manager.display, 7)
        XCTAssertTrue(manager.status.contains("refused"))
    }

    func testFailedExternalOpenKeepsAnEligibleSelectionForExplicitRetry() {
        let recorder = Recorder()
        let manager = make(recorder)
        defer { manager.shutdown() }
        manager.display = 7
        manager.setLayer(.nowPlaying, enabled: true)
        manager.setShareTrack(true)
        recorder.canOpen = false

        manager.armDisplay()
        XCTAssertFalse(manager.armed)
        XCTAssertEqual(manager.display, 7)
        XCTAssertNil(manager.armBlocker, "an eligible display may be retried")
        XCTAssertTrue(manager.status.contains("refused"))
        XCTAssertEqual(recorder.opens, [7])
        XCTAssertTrue(recorder.scenes.isEmpty)

        recorder.canOpen = true
        manager.refreshDisplays()
        XCTAssertEqual(recorder.opens, [7], "refresh must not retry opening")
        manager.armDisplay()
        XCTAssertTrue(manager.armed)
        XCTAssertEqual(recorder.opens, [7, 7])
        XCTAssertEqual(recorder.scenes, [.blackout])
        XCTAssertFalse(manager.shareTrack)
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

    func testArmDisplayNeedsAChosenDisplayAndOpensInBlack() {
        let recorder = Recorder()
        let manager = make(recorder)
        manager.armDisplay()
        XCTAssertFalse(manager.armed)
        XCTAssertTrue(recorder.opens.isEmpty)
        manager.display = 7
        manager.setLayer(.visual, enabled: true)
        XCTAssertTrue(manager.layers.isEmpty, "An unarmed layer change must be ignored")
        manager.armDisplay()
        XCTAssertTrue(manager.armed)
        XCTAssertTrue(manager.layers.isEmpty)
        XCTAssertEqual(recorder.scenes, [.blackout])
        XCTAssertEqual(recorder.opens, [7])
        XCTAssertFalse(manager.isPreview)
    }

    func testCutToBlackWinsUntilResumedAndWorksUnderLock() {
        let recorder = Recorder()
        let manager = make(recorder)
        manager.display = 3
        manager.armDisplay()
        manager.setLayer(.countdown, enabled: true)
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

    func testBlackoutDoesNotPauseTheCountdownDeadline() {
        let manager = make(Recorder())
        defer { manager.shutdown() }
        manager.armPreview()
        manager.setLayer(.countdown, enabled: true)
        manager.cutToBlack()

        clockTime = Self.midnight.addingTimeInterval(30)
        manager.tick()
        clockTime = Self.midnight.addingTimeInterval(3)
        manager.resume()
        XCTAssertEqual(manager.scene, .blackout, "a clock rollback must not revive an expired celebration")
    }

    func testCountdownRunsOfflineAndSkipsMissingTicksWithoutDrift() {
        let recorder = Recorder()
        let manager = make(recorder)
        manager.display = 3
        manager.armDisplay()
        manager.setLayer(.countdown, enabled: true)
        clockTime = Self.midnight.addingTimeInterval(-2.2)
        manager.tick()
        XCTAssertEqual(manager.scene, .countdown(3))
        clockTime = Self.midnight.addingTimeInterval(12)
        manager.tick()
        XCTAssertEqual(manager.scene, .celebration)
        manager.tick()
        clockTime = Self.midnight.addingTimeInterval(30)
        manager.tick()
        XCTAssertEqual(manager.scene, .blackout)
        XCTAssertEqual(recorder.scenes.filter { $0 == .celebration }.count, 1)
    }

    func testCutDuringRehearsalEndsTheVisibleCelebration() {
        let recorder = Recorder()
        let manager = make(recorder)
        defer { manager.shutdown() }
        manager.armPreview()
        manager.toggleRehearsal()
        guard let target = manager.rehearsalTarget else { return XCTFail("expected a rehearsal target") }
        clockTime = target.addingTimeInterval(-2)
        manager.cutToBlack()
        XCTAssertEqual(recorder.scenes.last, .blackout)
        manager.resume()
        XCTAssertEqual(recorder.scenes.last, .countdown(2))

        clockTime = target
        manager.tick()
        XCTAssertEqual(recorder.scenes.last, .celebration)
        manager.cutToBlack()
        XCTAssertEqual(recorder.scenes.last, .blackout)
        clockTime = target.addingTimeInterval(1)
        manager.resume()
        XCTAssertEqual(recorder.scenes.last, .blackout)
        XCTAssertEqual(recorder.scenes.filter { $0 == .celebration }.count, 1)
    }

    func testRearmAfterMissingTheCueDoesNotStartLate() {
        let recorder = Recorder()
        let manager = make(recorder)
        defer { manager.shutdown() }
        manager.display = 3
        manager.armDisplay()
        manager.setLayer(.countdown, enabled: true)
        manager.outputLost()
        clockTime = Self.midnight.addingTimeInterval(5)

        manager.armDisplay()
        XCTAssertEqual(recorder.opens, [3], "select the display again after a loss")
        manager.display = 3
        manager.armDisplay()
        manager.setLayer(.countdown, enabled: true)
        XCTAssertEqual(manager.scene, .blackout)
        XCTAssertFalse(recorder.scenes.contains(.celebration))
    }

    func testLossClosesStateAndNeverReconnects() {
        let recorder = Recorder()
        let manager = make(recorder)
        manager.display = 3
        manager.armDisplay()
        manager.setLayer(.countdown, enabled: true)
        let presented = recorder.scenes.count
        manager.outputLost()
        XCTAssertFalse(manager.armed)
        XCTAssertEqual(manager.scene, .blackout)
        clockTime = clockTime.addingTimeInterval(5)
        manager.tick()
        manager.update(.text(PublicTrack(title: "A", artist: "B")))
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
}

extension AudienceManagerTests {
    func testNowPlayingShowsOnlyInjectedTrackAndClearsIt() {
        let recorder = Recorder()
        let manager = make(recorder)
        manager.armPreview()
        manager.setLayer(.nowPlaying, enabled: true)
        XCTAssertEqual(manager.scene, .nowPlaying(nil))
        let track = PublicTrack(title: "Song", artist: "Artist")
        manager.update(.text(track))
        XCTAssertEqual(manager.scene, .nowPlaying(nil), "opt-in is off by default")
        manager.setShareTrack(true)
        XCTAssertEqual(manager.scene, .nowPlaying(track))
        manager.update(nil)
        XCTAssertEqual(manager.scene, .nowPlaying(nil))
        XCTAssertEqual(Array(recorder.scenes.suffix(2)), [.blackout, .nowPlaying(nil)])
        manager.update(.text(track))
        manager.setShareTrack(false)
        XCTAssertEqual(manager.scene, .nowPlaying(nil))
        XCTAssertEqual(Array(recorder.scenes.suffix(2)), [.blackout, .nowPlaying(nil)])
    }

    func testUnsafeInjectedTitleFallsBackEvenWithSharingOn() {
        let manager = make(Recorder())
        defer { manager.shutdown() }
        manager.armPreview()
        manager.setLayer(.nowPlaying, enabled: true)
        manager.setShareTrack(true)
        manager.update(.text(PublicTrack(title: "Loading (/tmp/private-mix)", artist: "Artist")))
        XCTAssertEqual(manager.scene, .nowPlaying(nil))
        manager.update(.text(PublicTrack(title: "Song", artist: "Path: C:\\Music\\Artist")))
        XCTAssertEqual(manager.scene, .nowPlaying(PublicTrack(title: "Song", artist: "")))
    }

    func testSharingIsRevokedOnDisarmAndLoss() {
        let manager = make(Recorder())
        let track = PublicTrack(title: "Song", artist: "Artist")
        manager.armPreview()
        manager.setShareTrack(true)
        manager.disarm()
        XCTAssertFalse(manager.shareTrack)
        manager.armPreview()
        manager.setLayer(.nowPlaying, enabled: true)
        manager.update(.text(track))
        XCTAssertEqual(manager.scene, .nowPlaying(nil))
        manager.setShareTrack(true)
        manager.outputLost()
        XCTAssertFalse(manager.shareTrack)
        manager.armPreview()
        manager.setLayer(.nowPlaying, enabled: true)
        manager.setShareTrack(true)
        XCTAssertEqual(manager.scene, .nowPlaying(nil), "rearming must not reveal the cached title")
        manager.update(.text(track))
        XCTAssertEqual(manager.scene, .nowPlaying(track))
    }
}

extension AudienceManagerTests {
    func testReconnectKeepsOneCelebration() {
        let recorder = Recorder()
        let manager = make(recorder)
        manager.display = 3
        manager.armDisplay()
        manager.setLayer(.countdown, enabled: true)
        clockTime = Self.midnight.addingTimeInterval(1)
        manager.tick()
        manager.outputLost()
        XCTAssertNil(manager.display)
        clockTime = Self.midnight.addingTimeInterval(5)
        manager.display = 3
        manager.armDisplay()
        XCTAssertTrue(manager.armed)
        manager.setLayer(.countdown, enabled: true)
        XCTAssertEqual(manager.scene, .blackout, "reconnect within the celebration cannot replay it")
        clockTime = Self.midnight.addingTimeInterval(1)
        manager.applySchedule()
        manager.disarm()
        manager.armDisplay()
        manager.setLayer(.countdown, enabled: true)
        XCTAssertEqual(recorder.opens, [3, 3, 3])
        XCTAssertEqual(manager.scene, .blackout)
        XCTAssertEqual(recorder.scenes.filter { $0 == .celebration }.count, 1)
    }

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

    func testSystemAudioWarnsOnUIDChangeEvenWhenNamesMatch() {
        let manager = make(Recorder())
        manager.recordSystemAudio(nil)
        manager.recordSystemAudio(.init(uid: "local", name: "Speakers", isAirPlay: false))
        manager.recordSystemAudio(.init(uid: "local", name: "Renamed", isAirPlay: false))
        XCTAssertEqual(manager.systemAudioDevice?.name, "Renamed")
        XCTAssertFalse(manager.systemAudioChanged)

        manager.recordSystemAudio(.init(uid: "receiver", name: "Renamed", isAirPlay: true))
        XCTAssertEqual(manager.systemAudioDevice?.isAirPlay, true)
        XCTAssertTrue(manager.systemAudioChanged)
    }

    func testSystemAudioLossWarningSurvivesRecoveryAndDisarm() {
        let recorder = Recorder()
        let manager = make(recorder)
        defer { manager.shutdown() }
        manager.armPreview()
        let device = AudienceAudioDevice(uid: "local", name: "Speakers", isAirPlay: false)
        manager.recordSystemAudio(device)
        manager.recordSystemAudio(nil)
        XCTAssertNil(manager.systemAudioDevice)
        XCTAssertTrue(manager.systemAudioChanged)
        XCTAssertTrue(manager.isPreview)
        XCTAssertEqual(recorder.closes, 0)

        manager.recordSystemAudio(device)
        manager.disarm()
        XCTAssertEqual(manager.systemAudioDevice, device)
        XCTAssertTrue(manager.systemAudioChanged)
    }
}
