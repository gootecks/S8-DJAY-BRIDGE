import AppKit
@testable import DJRig
import XCTest

@MainActor
final class RigVersionTests: XCTestCase {
    func testBundleVersionAndBuildAppearInApplicationMenuAndWindowTitles() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let bundleURL = directory.appendingPathComponent("DJ Rig.app", isDirectory: true)
        let contents = bundleURL.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let info = [
            "CFBundleIdentifier": "com.gootecks.dj-rig.version-tests",
            "CFBundleName": "DJ Rig",
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "3.7.9",
            "CFBundleVersion": "123"
        ]
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try plist.write(to: contents.appendingPathComponent("Info.plist"))

        let app = NSApplication.shared
        let chrome = try RigAppChrome(bundle: XCTUnwrap(Bundle(url: bundleURL)))
        let menus = chrome.makeMenus(quitTarget: app, quitAction: #selector(NSApplication.terminate(_:)))
        let controller = NSViewController()
        controller.view = NSView(frame: .zero)
        let window = chrome.makeWindow(contentViewController: controller)
        let expected = "DJ Rig 3.7.9 (123)"

        XCTAssertEqual(menus.main.item(at: 0)?.title, expected)
        XCTAssertEqual(menus.main.item(at: 0)?.submenu?.title, expected)
        XCTAssertEqual(window.title, expected)
    }

    func testCompactRoundTripRestoresUserSizeAndPosition() throws {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.main)
        let visible = screen.visibleFrame
        let controller = NSViewController()
        controller.view = NSView()
        let window = RigAppChrome(bundle: .main).makeWindow(contentViewController: controller)
        let sizing = RigWindowSizing()
        sizing.window = window

        XCTAssertEqual(window.contentRect(forFrameRect: window.frame).size, NSSize(width: 980, height: 560))
        let fullMinimum = NSSize(width: 940, height: 540)
        XCTAssertEqual(window.contentMinSize, fullMinimum)
        let customContent = NSRect(
            x: visible.minX, y: visible.minY, width: 960, height: 548
        )
        let customFrame = window.frameRect(forContentRect: customContent)
        try XCTSkipUnless(visible.contains(customFrame), "Requires a screen large enough for the full window")
        window.setFrame(customFrame, display: false)
        let savedFrame = window.frame

        sizing.setCompact(true)
        let compactSize = NSSize(width: 448, height: 320)
        XCTAssertEqual(window.contentRect(forFrameRect: window.frame).size, compactSize)
        XCTAssertEqual(window.contentMinSize, compactSize)
        XCTAssertEqual(window.frame.maxY, savedFrame.maxY)
        window.setFrameOrigin(NSPoint(x: savedFrame.minX + 12, y: savedFrame.minY + 12))

        sizing.setCompact(true)
        sizing.setCompact(false)
        XCTAssertEqual(window.contentMinSize, fullMinimum)
        XCTAssertEqual(window.frame, savedFrame)
    }
}
