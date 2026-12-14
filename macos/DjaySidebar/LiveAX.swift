import AppKit
import ApplicationServices
import Foundation

public struct LiveNode: AXNode {
    let element: AXUIElement

    private func value(_ name: String) -> AnyObject? {
        var result: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, name as CFString, &result)
        return status == .success ? (result as AnyObject?) : nil
    }

    public var role: String {
        string("AXRole")
    }

    public var frame: CGRect {
        guard let raw = value("AXFrame") else { return .zero }
        var rect = CGRect.zero
        // swiftlint:disable:next force_cast
        AXValueGetValue(raw as! AXValue, .cgRect, &rect)
        return rect
    }

    public var children: [AXNode] {
        ((value("AXChildren") as? [AXUIElement]) ?? []).map(LiveNode.init)
    }

    public var isSelected: Bool {
        (value("AXSelected") as? NSNumber)?.boolValue ?? false
    }

    public var columnIndex: Int? {
        guard let raw = value("AXColumnIndexRange"), CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        // swiftlint:disable:next force_cast
        guard AXValueGetValue(raw as! AXValue, .cfRange, &range), range.length == 1 else { return nil }
        return range.location
    }

    public func node(_ attribute: String) -> AXNode? {
        guard let raw = value(attribute), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        // swiftlint:disable:next force_cast
        return LiveNode(element: raw as! AXUIElement)
    }

    public func nodes(_ attribute: String, limit: Int?) -> [AXNode]? {
        guard let limit else { return (value(attribute) as? [AXUIElement])?.map(LiveNode.init) }
        let name = attribute as CFString
        var count = 0
        guard AXUIElementGetAttributeValueCount(element, name, &count) == .success else { return nil }
        let length = min(limit, count)
        guard length > 0 else { return [] }
        var values: CFArray?
        guard AXUIElementCopyAttributeValues(element, name, 0, length, &values) == .success else { return nil }
        return (values as? [AXUIElement])?.map(LiveNode.init)
    }

    public func isSameNode(as other: AXNode) -> Bool {
        guard let other = other as? LiveNode else { return false }
        return CFEqual(element, other.element)
    }

    public func string(_ attribute: String) -> String {
        let raw = value(attribute)
        if let text = raw as? String {
            return text
        }
        if let number = raw as? NSNumber {
            return number.stringValue
        }
        return ""
    }

    public func press() -> Bool {
        AXUIElementPerformAction(element, "AXPress" as CFString) == .success
    }

    public func selectRows(_ rows: [AXNode]) -> Bool {
        let elements = rows.compactMap { ($0 as? LiveNode)?.element }
        guard elements.count == rows.count else { return false }
        let status = AXUIElementSetAttributeValue(element, "AXSelectedRows" as CFString, elements as CFArray)
        return status == .success
    }

    /// Fetch rows and selection in bulk; a turn need not read AXSelected on every row.
    func navigationRows(limit: Int) -> (nodes: [AXNode], current: Int?)? {
        guard let rows = value("AXRows") as? [AXUIElement],
              let selected = value("AXSelectedRows") as? [AXUIElement] else { return nil }
        let candidates = rows.prefix(limit)
        let current = candidates.firstIndex { row in selected.contains { CFEqual(row, $0) } }
        return (candidates.map(LiveNode.init), current)
    }
}

public struct LiveRoot: AXRoot {
    public static let bundleID = "com.algoriddim.djay-iphone-pro"

    public init() {}

    public static func isTrusted(prompt: Bool = false) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }

    public static func djayIsRunning() -> Bool {
        application() != nil
    }

    private static func application() -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first {
            $0.bundleIdentifier == bundleID || $0.localizedName == "djay Pro"
        }
    }

    static func element(_ app: AXUIElement, _ name: String) -> AXUIElement? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, name as CFString, &result) == .success, let value = result else {
            return nil
        }
        // swiftlint:disable:next force_cast
        return (value as! AXUIElement)
    }

    private func applicationElement() -> AXUIElement? {
        guard let running = LiveRoot.application() else { return nil }
        let app = AXUIElementCreateApplication(running.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 3)
        return app
    }

    public func focusedElement() -> AXNode? {
        guard let app = applicationElement() else { return nil }
        return LiveNode(element: app).node("AXFocusedUIElement")
    }

    public func window() -> AXNode? {
        guard let app = applicationElement() else { return nil }
        if let window = LiveRoot.element(app, "AXFocusedWindow") ?? LiveRoot.element(app, "AXMainWindow") {
            return LiveNode(element: window)
        }
        var list: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, "AXWindows" as CFString, &list) == .success,
              let first = (list as? [AXUIElement])?.first else { return nil }
        return LiveNode(element: first)
    }
}
