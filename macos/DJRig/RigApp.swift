import AppKit
import SwiftUI

@main
enum RigApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = RigAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        let signals = [SIGTERM, SIGINT].map { number in
            // A caught signal resets to its default on exec, unlike an ignored one.
            signal(number) { _ in }
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            return source
        }
        withExtendedLifetime((delegate, signals)) { app.run() }
    }
}

@MainActor
private final class RigAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = RigModel()
    private var window: NSWindow?
    private var quitting = false
    private var readyToQuit = false

    func applicationDidFinishLaunching(_: Notification) {
        installMenus()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 580),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "DJ Rig"
        window.contentMinSize = NSSize(width: 720, height: 500)
        window.contentViewController = NSHostingController(rootView: DeckView(model: model, hardware: model.hardware))
        window.delegate = self
        window.center()
        self.window = window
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
        NSApp.terminate(nil)
        return false
    }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        if readyToQuit {
            return .terminateNow
        }
        guard !quitting else { return .terminateCancel }
        quitting = true
        // Return to the run loop before awaiting cleanup, including when quit came from a signal.
        Task {
            await model.shutdown()
            readyToQuit = true
            NSApp.terminate(nil)
        }
        return .terminateCancel
    }

    private func installMenus() {
        let mainMenu = NSMenu()
        let applicationItem = NSMenuItem()
        let applicationMenu = NSMenu()
        applicationMenu.addItem(
            withTitle: "Quit DJ Rig", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
        )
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
        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }
}
