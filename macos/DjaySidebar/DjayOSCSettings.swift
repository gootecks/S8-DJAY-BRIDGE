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
        case interrupted = "Refresh cancelled because the rig or deck state changed."
        case restore = "Check djay now: make sure Enable OSC is back on and sending to 127.0.0.1:10000."
    }

    public static func refresh(allowed: () -> Bool) async throws {
        guard allowed() else { throw Failure.interrupted }
        guard let djay = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier == LiveRoot.bundleID || $0.bundleIdentifier == "com.algoriddim.djay-iphone-free"
        }) else { throw Failure.access }
        let app = AXUIElementCreateApplication(djay.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let bar = element(app, "AXMenuBar") else { throw Failure.access }
        guard element(app, "AXFocusedWindow")?.string("AXSubrole") == "AXStandardWindow",
              let menu = bar.children.first(where: { $0.title == "djay Pro" })?.children.first,
              let settings = menu.children.first(where: { $0.title == "Settings…" && $0.role == "AXMenuItem" }),
              settings.press() else { throw Failure.settings }
        guard let window = await waitFor({ () -> LiveNode? in
            guard let dialog = element(app, "AXFocusedWindow"), dialog.string("AXSubrole") == "AXDialog",
                  outline(in: dialog) != nil else { return nil }
            return dialog
        }) else { throw Failure.settings }
        defer {
            if #available(macOS 14, *) {
                NSApp.activate()
            } else {
                NSApp.activate(ignoringOtherApps: true)
            }
        }
        let group = try await advancedSettings(window)
        try await restart(in: group, allowed: allowed)
        _ = window.children.first { $0.string("AXSubrole") == "AXCloseButton" }?.press()
    }

    private static func element(_ app: AXUIElement, _ attribute: String) -> LiveNode? {
        LiveRoot.element(app, attribute).map(LiveNode.init)
    }

    private static func outline(in window: AXNode) -> AXNode? {
        window.descendants(depth: 3).first { $0.role == "AXOutline" && $0.summary == "Sidebar" }
    }

    private static func advancedSettings(_ window: AXNode) async throws -> AXNode {
        guard let list = outline(in: window), let advanced = list.children.first(where: { row in
            row.role == "AXRow" && row.descendants(depth: 2).contains {
                $0.role == "AXStaticText" && $0.text == "Advanced"
            }
        }), advanced.isSelected || list.selectRows([advanced]), let osc = await waitFor({
            window.descendants(depth: 3).first { group in
                group.role == "AXGroup" && group.children.contains {
                    $0.role == "AXStaticText" && $0.text == "Enable OSC"
                }
            }
        }) else { throw Failure.settings }
        return osc
    }

    static func restart(in group: AXNode, allowed: () -> Bool) async throws {
        let controls = group.children
        let switches = controls.filter { $0.role == "AXCheckBox" }
        guard controls.contains(where: { $0.role == "AXStaticText" && $0.text == "Enable OSC" }),
              controls.filter({ $0.role == "AXTextField" }).map(\.text) == ["127.0.0.1", "10000"],
              controls.contains(where: {
                  $0.role == "AXStaticText" && $0.text.hasPrefix("Sending to 127.0.0.1:10000 ")
              }),
              switches.count == 1, let toggle = switches.first, toggle.text == "1", toggle.string("AXEnabled") == "1"
        else { throw Failure.destination }
        guard allowed() else { throw Failure.interrupted }
        // A timed-out AXPress can still take effect. Read back before pressing again. Once off,
        // restoring the sender takes precedence over cancellation, quitting or a new lock.
        _ = toggle.press()
        guard await waitFor({ toggle.text == "0" ? true : nil }) != nil else { throw Failure.restore }
        _ = toggle.press()
        guard await waitFor({ toggle.text == "1" ? true : nil }) != nil else { throw Failure.restore }
    }

    private static func waitFor<T>(_ read: () -> T?) async -> T? {
        let deadline = ProcessInfo.processInfo.systemUptime + 1.5
        repeat {
            if let value = read() {
                return value
            }
            try? await Task.sleep(nanoseconds: 50_000_000)
        } while ProcessInfo.processInfo.systemUptime < deadline
        return nil
    }
}
