import AppKit
import ApplicationServices
import OSLog

/// djay sends a new load snapshot when its OSC sender starts. Never change the destination,
/// start a disabled sender, or use Accessibility as a source of track or transport data.
@MainActor
public enum DjayOSCSettings {
    private static let logger = Logger(subsystem: "com.gootecks.dj-rig", category: "TitleRefresh")

    public enum Failure: String, Error {
        case access = "DJ Rig needs Accessibility permission. Allow it in System Settings → Privacy & Security."
        case application = "Title refresh needs exactly one running copy of djay Pro."
        case menuBar = "Could not read djay's menu bar. Wait for djay to respond and retry."
        case settings = "Could not verify djay's Settings window. Close djay dialogs and retry."
        case advanced = "Could not verify OSC in djay's Advanced settings. Use Stop and Start there manually."
        case destination = "Could not verify djay's OSC Stop control. Check that OSC is sending to 127.0.0.1:10000."
        case notFrontmost = "Bring djay or DJ Rig to the front before refreshing titles."
        case focusChanged = "Refresh cancelled because djay or DJ Rig lost focus. Close djay dialogs and retry."
        case interrupted = "Title refresh was cancelled before changing OSC."
        case restore = "Check djay now: make sure OSC is sending to 127.0.0.1:10000."
    }

    private static func isDjay(_ app: NSRunningApplication) -> Bool {
        app.bundleIdentifier == LiveRoot.bundleID || app.bundleIdentifier == "com.algoriddim.djay-iphone-free"
    }

    public static var hasRefreshFocus: Bool {
        guard let app = NSWorkspace.shared.frontmostApplication else { return false }
        return app.processIdentifier == ProcessInfo.processInfo.processIdentifier || isDjay(app)
    }

    public static func refresh(checkSafety: () throws -> Void) async throws {
        try Task.checkCancellation()
        try checkSafety()
        logger.notice("OSC refresh: rig safety checks passed; checking djay and Accessibility access")
        let workspace = NSWorkspace.shared
        let instances = workspace.runningApplications.filter { isDjay($0) }
        guard instances.count == 1, let djay = instances.first else { throw Failure.application }
        guard LiveRoot.isTrusted() else { throw Failure.access }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let djayPID = djay.processIdentifier
        let originalPID = workspace.frontmostApplication?.processIdentifier
        guard originalPID == ownPID || originalPID == djayPID else { throw Failure.notFrontmost }
        logger.notice("OSC refresh: focus and Accessibility verified; locating djay Settings")

        let app = AXUIElementCreateApplication(djayPID)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let window = try await openSettings(app, checkSafety: {
            try Task.checkCancellation()
            try checkSafety()
            guard workspace.frontmostApplication?.processIdentifier == originalPID else { throw Failure.focusChanged }
        }) else { throw Failure.settings }
        logger.notice("OSC refresh: djay Settings opened; locating Advanced → OSC")

        func stillOwnsSettings() -> Bool {
            let frontmost = workspace.frontmostApplication?.processIdentifier
            return (frontmost == originalPID || frontmost == djayPID)
                && element(app, "AXFocusedWindow")?.isSameNode(as: window) == true
        }

        defer {
            if stillOwnsSettings(), close(window), originalPID == ownPID {
                let frontmost = workspace.frontmostApplication?.processIdentifier
                if frontmost == djayPID {
                    if #available(macOS 14, *) {
                        NSApp.activate()
                    } else {
                        NSApp.activate(ignoringOtherApps: true)
                    }
                }
            }
        }
        func checkSettingsSafety() throws {
            try Task.checkCancellation()
            guard stillOwnsSettings() else { throw Failure.focusChanged }
            try checkSafety()
            guard stillOwnsSettings() else { throw Failure.focusChanged }
        }
        let group = try await advancedSettings(window, checkSafety: checkSettingsSafety)
        logger.notice("OSC refresh: located Advanced → OSC; verifying destination and controls")
        try await restart(in: group, checkSafety: checkSettingsSafety)
    }

    private static func openSettings(_ app: AXUIElement, checkSafety: () throws -> Void) async throws -> LiveNode? {
        guard let bar = element(app, "AXMenuBar") else { throw Failure.menuBar }
        guard element(app, "AXFocusedWindow")?.string("AXSubrole") == "AXStandardWindow",
              let windows = LiveNode(element: app).nodes("AXWindows", limit: nil),
              windows.allSatisfy({ $0.string("AXSubrole") != "AXDialog" }),
              let menu = bar.children.first(where: { $0.title == "djay Pro" })?.children.first,
              let settings = menu.children.first(where: { $0.title == "Settings…" && $0.role == "AXMenuItem" })
        else { throw Failure.settings }
        try checkSafety()
        logger.notice("OSC refresh: pressing djay's Settings menu item")
        _ = settings.press()
        // Even a timed-out press can open the window. Find it on cancellation too so we can close it.
        return await Task { @MainActor in
            await waitFor {
                guard let dialog = element(app, "AXFocusedWindow"), dialog.string("AXSubrole") == "AXDialog",
                      !windows.contains(where: { $0.isSameNode(as: dialog) }), outline(in: dialog) != nil
                else { return nil }
                return dialog
            }
        }.value
    }

    private static func close(_ window: LiveNode) -> Bool {
        window.children.first { $0.string("AXSubrole") == "AXCloseButton" }?.press() == true
    }

    private static func element(_ app: AXUIElement, _ attribute: String) -> LiveNode? {
        LiveRoot.element(app, attribute).map(LiveNode.init)
    }

    private static func outline(in window: AXNode) -> AXNode? {
        window.descendants(depth: 3).first { $0.role == "AXOutline" && $0.summary == "Sidebar" }
    }

    private static func advancedSettings(_ window: AXNode, checkSafety: () throws -> Void) async throws -> AXNode {
        try checkSafety()
        guard let list = outline(in: window), let advanced = list.children.first(where: { row in
            row.role == "AXRow" && row.descendants(depth: 2).contains {
                $0.role == "AXStaticText" && $0.text == "Advanced"
            }
        }) else { throw Failure.advanced }
        try checkSafety()
        guard advanced.isSelected || list.selectRows([advanced]), let osc = await waitFor({
            window.descendants(depth: 3).first { group in
                group.role == "AXGroup" && group.children.contains {
                    $0.role == "AXStaticText" && $0.text == "Enable OSC"
                }
            }
        }) else { throw Failure.advanced }
        return osc
    }

    private static let destinationFields = ["127.0.0.1", "10000"]

    private static func sender(in group: AXNode) -> (status: String, button: AXNode)? {
        let controls = group.children
        let switches = controls.filter { $0.role == "AXCheckBox" }
        let buttons = controls.filter { $0.role == "AXButton" }
        guard controls.contains(where: { $0.role == "AXStaticText" && $0.text == "Enable OSC" }),
              controls.filter({ $0.role == "AXTextField" }).map(\.text) == destinationFields,
              switches.count == 1, switches.first?.text == "1",
              let label = controls.firstIndex(where: { $0.role == "AXStaticText" && $0.text == "Status" }),
              controls.indices.contains(label + 2), controls[label + 1].role == "AXStaticText",
              buttons.count == 1, let button = buttons.first, button.isSameNode(as: controls[label + 2]),
              button.string("AXEnabled") == "1"
        else { return nil }
        return (controls[label + 1].text, button)
    }

    private static func stopButton(in group: AXNode) -> AXNode? {
        guard let sender = sender(in: group),
              sender.status.hasPrefix("Sending to 127.0.0.1:10000 "),
              sender.button.summary == "Stop" || sender.button.title == "Stop"
        else { return nil }
        return sender.button
    }

    private static func startButton(in group: AXNode) -> AXNode? {
        guard let sender = sender(in: group), !sender.status.isEmpty, !sender.status.hasPrefix("Sending to "),
              sender.button.summary == "Start" || sender.button.title == "Start"
        else { return nil }
        return sender.button
    }

    static func restart(in group: AXNode, checkSafety: () throws -> Void) async throws {
        try Task.checkCancellation()
        try checkSafety()
        guard stopButton(in: group) != nil else { throw Failure.destination }
        try Task.checkCancellation()
        try checkSafety()
        guard let stop = stopButton(in: group) else { throw Failure.destination }
        // Restart the sender, not its Enable OSC preference. A timed-out AXPress can still take effect,
        // so read back the change. Once stopped, restore the same sender even if the task is cancelled.
        logger.notice("OSC refresh: pressing Stop for verified local OSC sender")
        _ = stop.press()
        try await Task { @MainActor in
            try await restore(in: group)
        }.value
    }

    private static func restore(in group: AXNode) async throws {
        guard await waitFor({ startButton(in: group) }) != nil, let start = startButton(in: group)
        else { throw Failure.restore }
        logger.notice("OSC refresh: sender stopped; pressing Start for unchanged destination")
        _ = start.press()
        guard await waitFor({ stopButton(in: group) != nil ? true : nil }) != nil else { throw Failure.restore }
        logger.notice("OSC refresh: confirmed sender resumed to 127.0.0.1:10000")
    }

    private static func waitFor<T>(_ read: () -> T?) async -> T? {
        let deadline = ProcessInfo.processInfo.systemUptime + 1.5
        repeat {
            if let value = read() {
                return value
            }
            do {
                try await Task.sleep(nanoseconds: 50_000_000)
            } catch {
                return nil
            }
        } while ProcessInfo.processInfo.systemUptime < deadline
        return nil
    }
}
