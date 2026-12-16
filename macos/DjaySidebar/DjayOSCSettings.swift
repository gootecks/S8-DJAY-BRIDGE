import AppKit
import ApplicationServices

/// djay sends a new load snapshot when its OSC sender starts. Never change the destination,
/// start a disabled sender, or use Accessibility as a source of track or transport data.
@MainActor
public enum DjayOSCSettings {
    public enum Failure: String, Error {
        case access = "Open djay Pro and allow DJ Rig to control it in macOS Privacy & Security."
        case settings = "Close any open djay dialogs. If needed, use Settings → Advanced in djay manually."
        case destination = "Check that Enable OSC is on and sending to 127.0.0.1:10000 in djay."
        case notFrontmost = "Bring djay or DJ Rig to the front before refreshing titles."
        case interrupted = "Refresh cancelled because the rig or deck state changed."
        case restore = "Check djay now: make sure Enable OSC is back on and sending to 127.0.0.1:10000."
    }

    private static func isDjay(_ app: NSRunningApplication) -> Bool {
        app.bundleIdentifier == LiveRoot.bundleID || app.bundleIdentifier == "com.algoriddim.djay-iphone-free"
    }

    public static var hasRefreshFocus: Bool {
        guard let app = NSWorkspace.shared.frontmostApplication else { return false }
        return app.processIdentifier == ProcessInfo.processInfo.processIdentifier || isDjay(app)
    }

    public static func refresh(allowed: () -> Bool) async throws {
        guard !Task.isCancelled, allowed() else { throw Failure.interrupted }
        let workspace = NSWorkspace.shared
        let instances = workspace.runningApplications.filter { isDjay($0) }
        guard LiveRoot.isTrusted(), instances.count == 1, let djay = instances.first else { throw Failure.access }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let djayPID = djay.processIdentifier
        let originalPID = workspace.frontmostApplication?.processIdentifier
        guard originalPID == ownPID || originalPID == djayPID else { throw Failure.notFrontmost }

        let app = AXUIElementCreateApplication(djayPID)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let window = try await openSettings(app, allowed: {
            !Task.isCancelled && allowed() && workspace.frontmostApplication?.processIdentifier == originalPID
        }) else { throw Failure.settings }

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
        func canChangeSettings() -> Bool {
            !Task.isCancelled && stillOwnsSettings() && allowed() && stillOwnsSettings()
        }
        let group = try await advancedSettings(window, allowed: canChangeSettings)
        try await restart(in: group, allowed: canChangeSettings)
    }

    private static func openSettings(_ app: AXUIElement, allowed: () -> Bool) async throws -> LiveNode? {
        guard let bar = element(app, "AXMenuBar") else { throw Failure.access }
        guard element(app, "AXFocusedWindow")?.string("AXSubrole") == "AXStandardWindow",
              let windows = LiveNode(element: app).nodes("AXWindows", limit: nil),
              windows.allSatisfy({ $0.string("AXSubrole") != "AXDialog" }),
              let menu = bar.children.first(where: { $0.title == "djay Pro" })?.children.first,
              let settings = menu.children.first(where: { $0.title == "Settings…" && $0.role == "AXMenuItem" })
        else { throw Failure.settings }
        guard allowed() else { throw Failure.interrupted }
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

    private static func advancedSettings(_ window: AXNode, allowed: () -> Bool) async throws -> AXNode {
        guard allowed() else { throw Failure.interrupted }
        guard let list = outline(in: window), let advanced = list.children.first(where: { row in
            row.role == "AXRow" && row.descendants(depth: 2).contains {
                $0.role == "AXStaticText" && $0.text == "Advanced"
            }
        }) else { throw Failure.settings }
        guard allowed() else { throw Failure.interrupted }
        guard advanced.isSelected || list.selectRows([advanced]), let osc = await waitFor({
            window.descendants(depth: 3).first { group in
                group.role == "AXGroup" && group.children.contains {
                    $0.role == "AXStaticText" && $0.text == "Enable OSC"
                }
            }
        }) else { throw Failure.settings }
        return osc
    }

    private static let destinationFields = ["127.0.0.1", "10000"]

    private static func destination(in group: AXNode) -> [String] {
        group.children.filter { $0.role == "AXTextField" }.map(\.text)
    }

    static func restart(in group: AXNode, allowed: () -> Bool) async throws {
        guard !Task.isCancelled, allowed() else { throw Failure.interrupted }
        let controls = group.children
        let switches = controls.filter { $0.role == "AXCheckBox" }
        guard controls.contains(where: { $0.role == "AXStaticText" && $0.text == "Enable OSC" }),
              controls.filter({ $0.role == "AXTextField" }).map(\.text) == destinationFields,
              controls.contains(where: {
                  $0.role == "AXStaticText" && $0.text.hasPrefix("Sending to 127.0.0.1:10000 ")
              }),
              switches.count == 1, let toggle = switches.first, toggle.text == "1", toggle.string("AXEnabled") == "1"
        else { throw Failure.destination }
        guard !Task.isCancelled, allowed() else { throw Failure.interrupted }
        guard destination(in: group) == destinationFields, toggle.text == "1" else { throw Failure.destination }
        // A timed-out AXPress can still take effect. Read back before pressing again. Once off,
        // restoring this exact sender takes precedence over cancellation, quitting or a new lock.
        _ = toggle.press()
        try await Task { @MainActor in
            try await restore(toggle, in: group)
        }.value
    }

    private static func restore(_ toggle: AXNode, in group: AXNode) async throws {
        guard await waitFor({ toggle.text == "0" ? true : nil }) != nil else { throw Failure.restore }
        let fields = destination(in: group)
        guard fields.isEmpty || fields == destinationFields else { throw Failure.restore }
        if toggle.text == "0" {
            _ = toggle.press()
        }
        guard await waitFor({ toggle.text == "1" && destination(in: group) == destinationFields ? true : nil }) != nil
        else { throw Failure.restore }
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
