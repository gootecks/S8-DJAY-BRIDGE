import S8Views

struct RigSelection: Equatable {
    enum Side {
        case left, right

        var panel: PanelSide {
            self == .left ? .left : .right
        }

        private static let leftDecks = [1, 3]
        private static let rightDecks = [2, 4]

        var decks: [Int] {
            self == .left ? Self.leftDecks : Self.rightDecks
        }

        var key: String {
            self == .left ? "DJRig.leftDeck" : "DJRig.rightDeck"
        }
    }

    private(set) var left: Int
    private(set) var right: Int

    init(left: Int = 1, right: Int = 2) {
        self.left = Side.left.decks.contains(left) ? left : 1
        self.right = Side.right.decks.contains(right) ? right : 2
    }

    subscript(side: Side) -> Int {
        side == .left ? left : right
    }

    mutating func select(_ deck: Int, on side: Side) -> Bool {
        guard deck != self[side], side.decks.contains(deck) else { return false }
        switch side {
        case .left: left = deck
        case .right: right = deck
        }
        return true
    }
}
