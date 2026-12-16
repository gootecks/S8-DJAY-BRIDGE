import Combine
import Foundation
import S8Views

/// Count only fresh bars on the same load. A paused, absent or frozen clock cannot pin the card.
final class PracticePresentation {
    let card: PracticeCard
    let side: PanelSide
    let deck: Int
    private let session: String?
    private let generation: UInt64?
    private let firstBar: Int?
    private var lastBar: Int?
    private var lastAdvance: TimeInterval

    init(card: PracticeCard, side: PanelSide, deck: Int, readout: RigReadout?, now: TimeInterval) {
        self.card = card
        self.side = side
        self.deck = deck
        session = readout?.source?.sessionId
        generation = readout?.freshLoadedReading(for: deck)?.loadGeneration
        firstBar = generation == nil ? nil : readout?.decks[deck]?.coach?.bar
        lastBar = firstBar
        lastAdvance = now
    }

    func expired(in readout: RigReadout?, now: TimeInterval) -> Bool {
        guard card.kind == .postMix else { return false }
        guard now - lastAdvance < 8 else { return true }
        guard let firstBar, let lastBar, let reading = readout?.freshLoadedReading(for: deck) else { return false }
        guard readout?.source?.sessionId == session, generation == reading.loadGeneration else { return true }
        guard let bar = readout?.decks[deck]?.coach?.bar else { return false }
        guard bar >= lastBar, bar - firstBar < 8 else { return true }
        if bar > lastBar {
            self.lastBar = bar
            lastAdvance = now
        }
        return false
    }
}

extension RigControls {
    func pauseForReplay() -> Bool {
        !learning && !runner.hasPendingActions && pauseInputIfIdle()
    }
}

extension RigWorkspace {
    func showPractice(_ card: PracticeCard, on side: PanelSide, at now: TimeInterval) {
        guard preflight?.locked != true, page(side) == .deck, protectedLoads[side]?.refusedLoad == nil else { return }
        practice = PracticePresentation(card: card, side: side, deck: deck(side), readout: observedReadout, now: now)
    }

    func dismissPractice(on side: PanelSide) {
        if practice?.side == side {
            practice = nil
        }
    }

    func updatePractice(at now: TimeInterval) {
        guard let practice else { return }
        let moved = practice.deck != deck(practice.side) || page(practice.side) != .deck
        if moved || practice.expired(in: observedReadout, now: now) {
            self.practice = nil
        }
    }
}

/// A preview cursor, deliberately without any feed, device, OSC, control or audience capability.
@MainActor
final class PracticeReplay: ObservableObject {
    enum Speed: Int, CaseIterable { case normal = 1, fast = 4 }

    private let frames: [PracticeDocument.Frame]
    private let clock: () -> TimeInterval
    private var anchor: TimeInterval
    private var offset: TimeInterval = 0
    @Published private(set) var speed = Speed.normal
    @Published private(set) var index = 0
    let transitions: [Int]

    init?(
        _ document: PracticeDocument,
        clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        guard !document.frames.isEmpty else { return nil }
        frames = document.frames
        transitions = document.frames.indices.filter { document.frames[$0].transition != nil }
        self.clock = clock
        anchor = clock()
    }

    var frame: PracticeDocument.Frame {
        frames[index]
    }

    var ended: Bool {
        index == frames.count - 1
    }

    func preview(on side: PanelSide) -> RigPageInput {
        frame.preview(left: side == .left, speed: speed.rawValue)
    }

    func transitionLabel(at index: Int) -> String {
        frames[index].transition ?? "Start"
    }

    func seek(to index: Int) {
        guard index == 0 || transitions.contains(index) else { return }
        anchor = clock()
        offset = frames[index].offset
        self.index = index
    }

    func changeSpeed(_ speed: Speed) {
        let now = clock()
        offset = position(at: now)
        anchor = now
        self.speed = speed
        advance(to: offset)
    }

    func tick() {
        advance(to: position(at: clock()))
    }

    private func position(at now: TimeInterval) -> TimeInterval {
        offset + (now - anchor) * Double(speed.rawValue)
    }

    private func advance(to time: TimeInterval) {
        var target = index
        while target + 1 < frames.count, frames[target + 1].offset <= time {
            target += 1
        }
        if target != index {
            index = target
        }
    }
}
