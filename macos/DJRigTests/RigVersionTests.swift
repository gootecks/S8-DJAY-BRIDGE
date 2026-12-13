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
}
