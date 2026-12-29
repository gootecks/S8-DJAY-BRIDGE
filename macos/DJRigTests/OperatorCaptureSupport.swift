import AppKit
@testable import DjayLibrary
@testable import DJRig
import S8Views
import SwiftUI
import XCTest

enum OperatorCaptureError: Error, CustomStringConvertible {
    case noDefaults, noBitmap, noPNG
    case invalidClick

    var description: String {
        switch self {
        case .noDefaults: "Could not create an isolated UserDefaults suite."
        case .noBitmap: "The hosting view produced no bitmap."
        case .noPNG: "The bitmap could not be encoded as PNG."
        case .invalidClick: "The click was outside the hosted view or could not be created."
        }
    }
}

/// Opt-in output folder. Unset or empty `RIG_OPERATOR_CAPTURE_OUTPUT` means render and assert, but write nothing.
final class OperatorOutput {
    static let variable = "RIG_OPERATOR_CAPTURE_OUTPUT"
    let directory: URL?
    private(set) var saved: [String] = []

    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        let path = environment[Self.variable]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let expanded = (path as NSString).expandingTildeInPath
        directory = path.isEmpty ? nil : URL(fileURLWithPath: expanded, isDirectory: true)
    }

    func save(_ image: OperatorImage, named name: String) throws {
        guard let directory else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try image.data.write(to: directory.appendingPathComponent("\(name).png"), options: .atomic)
        saved.append(name)
    }

    /// Records what was written and what it is: test-host renders, never live evidence.
    func finish() throws {
        guard let directory, !saved.isEmpty else { return }
        let lines = ["Test-host SwiftUI renders from DJRigTests. No hardware, no live MIDI, no djay.",
                     "These are not live proof; see the app check in docs/s8/app.md."] + saved.map { "\($0).png" }
        let note = lines.joined(separator: "\n") + "\n"
        try note.write(to: directory.appendingPathComponent("OperatorCapture-\(saved.count).txt"),
                       atomically: true, encoding: .utf8)
    }
}

struct OperatorImage {
    let data: Data
    /// Distinct quantised colours on a sample grid: a blank or transparent render has one or two.
    let colors: Int
}

/// A transparent, nonactivating test panel. Events stay inside this process.
@MainActor
final class OperatorHost {
    let window: NSWindow
    let view: NSHostingView<AnyView>

    init(_ content: some View, size: CGSize) {
        // A test process may have no NSApplication yet; creating it does not launch or activate anything.
        _ = NSApplication.shared
        let framed = content
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .background(Color(nsColor: .windowBackgroundColor))
        view = NSHostingView(rootView: AnyView(framed))
        view.frame = CGRect(origin: .zero, size: size)
        window = NSPanel(
            contentRect: view.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.alphaValue = 0
        window.sharingType = .none
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = view
        window.orderBack(nil)
        settle(limit: 0.15)
    }

    func close() {
        window.contentView = nil
        window.close()
    }

    /// Spins the run loop in short bounded slices so SwiftUI applies pending updates. Never blocks past `limit`.
    @discardableResult
    func settle(limit: TimeInterval = 0.5, until condition: () -> Bool = { false }) -> Bool {
        let deadline = Date().addingTimeInterval(limit)
        repeat {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
            view.layoutSubtreeIfNeeded()
            CATransaction.flush()
            if condition() {
                return true
            }
        } while Date() < deadline
        return condition()
    }

    func render() throws -> OperatorImage {
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw OperatorCaptureError.noBitmap
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { throw OperatorCaptureError.noPNG }
        return OperatorImage(data: data, colors: Self.colorCount(rep))
    }

    static func colorCount(_ rep: NSBitmapImageRep) -> Int {
        var seen = Set<UInt32>()
        let stepX = max(rep.pixelsWide / 48, 1), stepY = max(rep.pixelsHigh / 48, 1)
        for row in stride(from: 0, to: rep.pixelsHigh, by: stepY) {
            for col in stride(from: 0, to: rep.pixelsWide, by: stepX) {
                guard let color = rep.colorAt(x: col, y: row)?.usingColorSpace(.deviceRGB) else { continue }
                let parts = [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent]
                seen.insert(parts.reduce(UInt32(0)) { $0 << 4 | UInt32(min(max($1, 0), 1) * 15) })
            }
        }
        return seen.count
    }

    // MARK: In-window interaction

    func targetView(_ name: String) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier(name)
        func find(in branch: NSView) -> NSView? {
            if branch.identifier == identifier {
                return branch
            }
            return branch.subviews.lazy.compactMap { find(in: $0) }.first
        }
        return find(in: view)
    }

    /// The target frame in window coordinates, including for a target clipped by a scroll view.
    func targetFrame(_ name: String) -> CGRect? {
        guard let marker = targetView(name), !marker.bounds.isEmpty else { return nil }
        return marker.convert(marker.bounds, to: nil)
    }

    func targetPoint(_ name: String, inside viewport: NSView? = nil) -> CGPoint? {
        guard let frame = targetFrame(name) else { return nil }
        let point = CGPoint(x: frame.midX, y: frame.midY)
        let target = viewport ?? view
        return target.bounds.contains(target.convert(point, from: nil)) ? point : nil
    }

    func clickTarget(_ name: String) throws {
        settle(until: { true })
        let point = try XCTUnwrap(targetPoint(name), "\(name) is not visible")
        try click(point.x, view.bounds.height - point.y)
    }

    /// Coordinates are in points from the top-left of this fixed-size host, not screen pixels.
    func click(_ horizontal: CGFloat, _ vertical: CGFloat) throws {
        let point = NSPoint(x: horizontal, y: view.bounds.height - vertical)
        guard view.bounds.contains(point) else { throw OperatorCaptureError.invalidClick }
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
            ) else { throw OperatorCaptureError.invalidClick }
            window.sendEvent(event)
        }
        settle(limit: 0.15)
    }
}

/// Inert stand-in for CoreMIDI: fixed endpoints, no ports, no output. Input is injected by the test.
@MainActor
final class InertMIDIBackend: RigMIDIBackend {
    static let launchpad = RigMIDISource(id: 9101, name: "Launchpad X (test)", isOnline: true)
    static let daw = RigMIDISource(id: 9102, name: "DAW Bridge (test)", isOnline: true)

    var onSetupChange: (@MainActor () -> Void)?
    private(set) var started = false
    private(set) var sent: [[UInt8]] = []
    private var handlers: [Int32: @MainActor (RigMIDIMessage) -> Void] = [:]

    func start() throws {
        started = true
    }

    func stop() {
        started = false
        handlers = [:]
    }

    func sources() -> [RigMIDISource] {
        started ? [Self.launchpad, Self.daw] : []
    }

    func connect(_ source: Int32, handler: @escaping @MainActor (RigMIDIMessage) -> Void) -> Bool {
        handlers[source] = handler
        return true
    }

    func disconnect(_ source: Int32) {
        handlers[source] = nil
    }

    func send(_ bytes: [UInt8]) -> Bool {
        sent.append(bytes)
        return true
    }

    func emit(_ source: RigMIDISource, _ bytes: [UInt8]) {
        guard let message = RigMIDIMessage.parse(bytes) else { return }
        handlers[source.id]?(message)
    }
}

final class OperatorCatalogBox: @unchecked Sendable {
    let catalog: RigCatalog

    init() {
        let tracks = [
            BrowserTrack(id: "t0", title: "Cafe del Mar", artist: "Energy 52", genre: "House", bpm: 128, key: "8A"),
            BrowserTrack(id: "t1", title: "Cafe Racer", artist: "Other", genre: "House", bpm: 124, key: "8A"),
            BrowserTrack(id: "t2", title: "Mar Azul", artist: "Energy 52", genre: "House", bpm: 120, key: "8A")
        ]
        catalog = RigCatalog(tracks: RigCatalog.entries(tracks), playlists: [], history: [], historyMissing: 0)
    }
}

/// A rig model with every side effect redirected: fake MIDI, no preflight file, a temporary show folder and a
/// private UserDefaults suite. The bridge, the S8 and djaykit are never started.
@MainActor
final class OperatorRig {
    let backend = InertMIDIBackend()
    let defaults: UserDefaults
    let model: RigModel
    private let suite = "OperatorCapture.\(UUID().uuidString)"
    private let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("operator-capture-\(UUID().uuidString)", isDirectory: true)

    init() throws {
        guard let store = UserDefaults(suiteName: suite) else { throw OperatorCaptureError.noDefaults }
        defaults = store
        let preflight = RigPreflightMonitor(backend: backend, store: nil)
        let shows = RigShows(store: ShowArchiveStore(directory: folder))
        model = RigModel(defaults: store, shows: shows, preflight: preflight, controls: RigControls())
    }

    /// Launchpad has proven input; the DAW input is chosen but still listening.
    func connectDevices() {
        let preflight = model.preflight
        preflight.start()
        preflight.select(.launchpad, source: InertMIDIBackend.launchpad)
        preflight.select(.daw, source: InertMIDIBackend.daw)
        backend.emit(InertMIDIBackend.launchpad, [0x90, 64, 127])
    }

    /// One promoted show (so a revision exists) and a staged preview that adds a page-scoped knob.
    func seedShows() throws {
        let pad = RigBinding(id: "pad", control: "left.button.2", scope: .device, match: "*", native: "nextPage")
        let knob = RigBinding(
            id: "knob", control: "left.encoder.1", scope: .page, match: RigPage.browser.rawValue, midi: "midi.1.cc.20"
        )
        try model.shows.stage(bindings: [pad], macros: [], layout: nil)
        try model.shows.promote(note: "Operator capture baseline")
        try model.shows.stage(bindings: [pad, knob], macros: [], layout: nil)
    }

    func teardown() {
        model.controls.cancel()
        model.preflight.stop()
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }
}
