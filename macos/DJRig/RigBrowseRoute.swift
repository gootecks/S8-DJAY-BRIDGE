import S8Views

enum RigBrowseRoute: String, CaseIterable {
    case none, left, right

    func owns(_ side: PanelSide) -> Bool {
        switch self {
        case .none: false
        case .left: side == .left
        case .right: side == .right
        }
    }
}
