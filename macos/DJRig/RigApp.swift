import AppKit
import CoreFoundation
import SwiftUI

@main
enum RigApp {
    @MainActor
    static func main() {
        RigRunLog.shared.start()
        defer { RigRunLog.shared.finish() }
        let app = NSApplication.shared
        let delegate = RigAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        // AppKit waits in modal mode for a deferred quit. Let it service the main executor there.
        let modalMode = CFRunLoopMode(rawValue: RunLoop.Mode.modalPanel.rawValue as CFString)
        CFRunLoopAddCommonMode(CFRunLoopGetMain(), modalMode)
        let signals = [SIGTERM, SIGINT].map { number in
            // A caught signal resets to its default on exec, unlike an ignored one.
            signal(number) { _ in }
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { delegate.requestQuit() }
            source.resume()
            return source
        }
        withExtendedLifetime((delegate, signals)) { app.run() }
    }
}

@MainActor
private final class RigAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = RigModel()
    private let chrome = RigAppChrome(bundle: .main)
    private let windowSizing = RigWindowSizing()
    private var window: NSWindow?
    private var quitting = false
    private var draft = ""
    private var quitTimeout: Timer?

    func applicationDidFinishLaunching(_: Notification) {
        let menus = chrome.makeMenus(quitTarget: self, quitAction: #selector(confirmQuit))
        NSApp.mainMenu = menus.main
        NSApp.windowsMenu = menus.window

        let controller = NSHostingController(
            rootView: DeckView(model: model, hardware: model.hardware, preflight: model.preflight)
                .environment(\.rigWindowSizing, windowSizing)
                .onPreferenceChange(RigDraftKey.self) { [weak self] value in
                    self?.draft = value
                }
        )
        // AppKit, not the hosted content's ideal size, owns the main window geometry.
        if #available(macOS 13.0, *) {
            controller.sizingOptions = []
        }
        let window = chrome.makeWindow(contentViewController: controller)
        window.delegate = self
        window.center()
        self.window = window
        windowSizing.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        model.launch()
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows, !quitting {
            window?.makeKeyAndOrderFront(nil)
        }
        return true
    }

    func windowShouldClose(_: NSWindow) -> Bool {
        confirmQuit()
        return false
    }

    func windowDidExitFullScreen(_: Notification) {
        windowSizing.applyRequestedMode()
    }

    /// Quit from the menu or window: a locked performance asks first. Signals use `requestQuit` directly.
    @objc func confirmQuit() {
        guard model.isLocked || !draft.isEmpty, !quitting else {
            requestQuit()
            return
        }
        let alert = NSAlert()
        alert.messageText = model.isLocked ? "Quit DJ Rig during a locked performance?" : "Discard changes and quit?"
        if model.isLocked {
            alert.informativeText = "Quitting stops the S8 bridge and restores Native Instruments’ agent. "
                + "Controls will stop working."
        }
        if !draft.isEmpty {
            alert.informativeText += " Quitting discards your \(draft)."
        }
        alert.addButton(withTitle: "Keep Running")
        alert.addButton(withTitle: "Quit")
        if alert.runModal() == .alertSecondButtonReturn {
            requestQuit()
        }
    }

    @objc func requestQuit() {
        // Never enter AppKit's nested termination loop from inside a main queue signal handler.
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated {
                if self?.quitting == false {
                    NSApp.terminate(nil)
                }
            }
        }
    }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        guard !quitting else { return .terminateLater }
        quitting = true
        // The public window goes first, before the slower bridge shutdown can leave it showing anything.
        model.audience.shutdown()
        // Leave room for the bridge's 15 s signal escalation and two 10 s agent recovery attempts.
        let timeout = Timer(
            timeInterval: 40, target: self, selector: #selector(finishQuit), userInfo: nil, repeats: false
        )
        quitTimeout = timeout
        RunLoop.main.add(timeout, forMode: .common)
        Task {
            await model.shutdown()
            finishQuit()
        }
        return .terminateLater
    }

    func applicationWillTerminate(_: Notification) {
        RigRunLog.shared.finish()
    }

    @objc private func finishQuit() {
        guard let quitTimeout else { return }
        quitTimeout.invalidate()
        self.quitTimeout = nil
        NSApp.reply(toApplicationShouldTerminate: true)
    }
}

@MainActor
struct RigAppChrome {
    private let title: String

    init(bundle: Bundle) {
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        if let version, let build {
            title = "DJ Rig \(version) (\(build))"
        } else {
            // SwiftPM can run the executable without an enclosing application bundle.
            title = "DJ Rig"
        }
    }

    func makeWindow(contentViewController: NSViewController) -> NSWindow {
        let initialSize = RigWindowSizing.fullDefault
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.contentViewController = contentViewController
        window.contentMinSize = RigWindowSizing.fullMinimum
        window.setContentSize(initialSize)
        return window
    }

    func makeMenus(quitTarget: AnyObject, quitAction: Selector) -> (main: NSMenu, window: NSMenu) {
        let mainMenu = NSMenu()
        let applicationItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let applicationMenu = NSMenu(title: title)
        let quitItem = applicationMenu.addItem(withTitle: "Quit DJ Rig", action: quitAction, keyEquivalent: "q")
        quitItem.target = quitTarget
        applicationItem.submenu = applicationMenu
        mainMenu.addItem(applicationItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(
            withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"
        )
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)
        return (mainMenu, windowMenu)
    }
}
