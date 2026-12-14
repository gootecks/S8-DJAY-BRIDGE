import CoreGraphics
import Foundation

public protocol AXNode {
    var role: String { get }
    var frame: CGRect { get }
    var children: [AXNode] { get }
    var isSelected: Bool { get }
    var columnIndex: Int? { get }
    func string(_ attribute: String) -> String
    func node(_ attribute: String) -> AXNode?
    func nodes(_ attribute: String, limit: Int?) -> [AXNode]?
    func isSameNode(as other: AXNode) -> Bool
    func press() -> Bool
    func selectRows(_ rows: [AXNode]) -> Bool
}

public protocol AXRoot {
    func window() -> AXNode?
    func focusedElement() -> AXNode?
}

extension AXNode {
    func descendants(depth: Int = 3) -> [AXNode] {
        guard depth > 0 else { return [] }
        return children.flatMap { [$0] + $0.descendants(depth: depth - 1) }
    }

    var title: String {
        string("AXTitle")
    }

    var text: String {
        string("AXValue")
    }

    var summary: String {
        string("AXDescription")
    }
}
