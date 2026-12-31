import Foundation

/// Pages the rig can show on one S8 display, including legacy explicit selections.
public enum RigPage: String, CaseIterable, Codable {
    case coach, deck, browser, upNext, requests, parkingLot, nextUp, audience

    /// Normal panel navigation. Next Up remains reachable by its saved page ID or queue binding.
    package static let cycle: [RigPage] = [.coach, .deck, .browser, .upNext, .requests, .parkingLot, .audience]

    public var title: String {
        switch self {
        case .coach: "COACH"
        case .deck: "DECK"
        case .browser: "BROWSE"
        case .upNext: "UP NEXT"
        case .requests: "REQUESTS"
        case .parkingLot: "PARKING"
        case .nextUp: "NEXT UP"
        case .audience: "AUDIENCE"
        }
    }
}

public struct RigListRow: Equatable {
    public let id: String
    public let title: String
    public let subtitle: String

    public init(id: String, title: String, subtitle: String) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
    }
}

/// A small visible slice of a list. `selection` is 0-based relative to `rows`.
public struct RigList: Equatable {
    public let source: String
    public let rows: [RigListRow]
    public let selection: Int?
    public let message: String?
    /// A separate next step to display prominently below the reason in `message`.
    public let recovery: String?

    public init(source: String, rows: [RigListRow], selection: Int?, message: String?, recovery: String? = nil) {
        self.source = source
        self.rows = rows
        self.selection = selection
        self.message = message
        self.recovery = recovery
    }
}

package enum RigPhraseLock: Equatable {
    case locked
    case offset(Double)
}

public struct RigPageInput: Equatable {
    public let page: RigPage
    public let deck: DeckSnapshot
    public let partner: DeckSnapshot?
    public let list: RigList?
    public let layout: RigPageLayout
    /// Coach's same-side S8 partner, separate from the explicit mix pair.
    package var physicalPartner: DeckSnapshot?
    /// Coach timing evidence for `deck` as incoming and `partner` as reference.
    package var phraseLock: RigPhraseLock?
    package var waveform: RigWaveformPresentation?
    package var practice: PracticeCard?
    package var replaySpeed: Int?
    package var audience: RigAudienceStatus?

    public init(
        page: RigPage, deck: DeckSnapshot, partner: DeckSnapshot? = nil, list: RigList? = nil,
        layout: RigPageLayout = .standard
    ) {
        self.page = page
        self.deck = deck
        self.partner = partner
        self.list = list
        self.layout = layout
    }
}
