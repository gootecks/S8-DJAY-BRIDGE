import AppKit
import Darwin
import Foundation
import S8Views

struct LiveWaveformPreview {
    let port: UInt16
    let output: URL?
    let window: Bool
    let seconds: Double?
    let zoom: Double
    let left: Int
    let right: Int
    let proof: URL?

    init?(arguments: some Sequence<String>) {
        var arguments = arguments.makeIterator()
        var options: [String: String] = [:]
        var wantsWindow = false
        let switches: Set = [
            "--port", "--output-dir", "--seconds", "--zoom-seconds", "--left-deck", "--right-deck", "--proof"
        ]
        while let option = arguments.next() {
            if option == "--window", !wantsWindow {
                wantsWindow = true
                continue
            }
            guard switches.contains(option), options[option] == nil, let value = arguments.next(),
                  !value.isEmpty, !value.hasPrefix("--") else { return nil }
            options[option] = value
        }
        guard wantsWindow || options["--output-dir"] != nil,
              let port = UInt16(options["--port"] ?? "10002"), port > 0,
              let zoom = Double(options["--zoom-seconds"] ?? "8"), WaveformSnapshot.zoomRange.contains(zoom),
              let left = Int(options["--left-deck"] ?? "3"), (1 ... 4).contains(left),
              let right = Int(options["--right-deck"] ?? "4"), (1 ... 4).contains(right) else { return nil }
        if let limit = options["--seconds"] {
            guard let value = Double(limit), value.isFinite, value > 0, (value * 1000).isFinite else { return nil }
            seconds = value
        } else {
            seconds = nil
        }
        self.port = port
        output = options["--output-dir"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        window = wantsWindow
        self.zoom = zoom
        self.left = left
        self.right = right
        proof = options["--proof"].map { URL(fileURLWithPath: $0) }
    }

    @MainActor
    func run() throws {
        if let output {
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        }
        let playback = Playback(request: self)
        playback.client.start()
        defer { playback.client.stop() }
        if window {
            try LiveWaveformWindow(playback: playback).run()
        } else {
            repeat {
                let start = LiveWaveformClock.now()
                _ = try playback.update()
                let pause = (min(playback.deadline, start + 50) - LiveWaveformClock.now()) / 1000
                if pause > 0 {
                    Thread.sleep(forTimeInterval: pause)
                }
            } while LiveWaveformClock.now() < playback.deadline
        }
    }

    fileprivate final class Playback {
        let client: LiveWaveformClient
        let deadline: Double
        private let request: LiveWaveformPreview
        private let proofs: LiveWaveformProofCache?
        private var left: Panel
        private var right: Panel

        init(request: LiveWaveformPreview) {
            self.request = request
            client = LiveWaveformClient(port: request.port)
            deadline = request.seconds.map { LiveWaveformClock.now() + $0 * 1000 } ?? .infinity
            proofs = request.proof.map { LiveWaveformProofCache(url: $0) }
            left = Panel(request.output, side: "left")
            right = Panel(request.output, side: "right")
        }

        func update() throws -> (left: Bitmap?, right: Bitmap?) {
            let latest = client.latest(left: request.left, right: request.right)
            return try (left.update(latest.left, proofs: proofs, zoom: request.zoom),
                        right.update(latest.right, proofs: proofs, zoom: request.zoom))
        }
    }

    private struct Panel {
        let target: URL?
        var previous: LiveWaveformReading?
        var proofRevision: UInt64?

        init(_ directory: URL?, side: String) {
            target = directory?.appendingPathComponent("\(side).png")
        }

        mutating func update(
            _ reading: LiveWaveformReading, proofs: LiveWaveformProofCache?, zoom: Double
        ) throws -> Bitmap? {
            let proof = proofs?.latest(for: reading)
            guard reading != previous || proof?.revision != proofRevision else { return nil }
            let bitmap = WaveformPanel.render(reading, verified: proof?.tiles ?? [], zoomSeconds: zoom)
            if let target {
                try write(bitmap, to: target)
            }
            previous = reading
            proofRevision = proof?.revision
            return bitmap
        }

        private func write(_ bitmap: Bitmap, to target: URL) throws {
            let temporary = target.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).png")
            defer { try? FileManager.default.removeItem(at: temporary) }
            guard bitmap.writePNG(to: temporary), rename(temporary.path, target.path) == 0 else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: target.path])
            }
        }
    }
}

@MainActor
private final class LiveWaveformWindow: NSObject, NSWindowDelegate {
    private let playback: LiveWaveformPreview.Playback
    private let left = NSImageView()
    private let right = NSImageView()
    private var timer: Timer?
    private var failure: Error?

    init(playback: LiveWaveformPreview.Playback) {
        self.playback = playback
    }

    func run() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let stack = NSStackView(views: [left, right])
        stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        for image in [left, right] {
            image.imageScaling = .scaleNone
            NSLayoutConstraint.activate([
                image.widthAnchor.constraint(equalToConstant: 480),
                image.heightAnchor.constraint(equalToConstant: 272)
            ])
        }
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: stack.fittingSize),
            styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.title = "S8 Live Waveform"
        window.contentView = stack
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)

        let timer = Timer(timeInterval: 0.05, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        self.timer = timer
        timer.fireDate = Date()
        RunLoop.main.add(timer, forMode: .common)
        app.run()
        timer.invalidate()
        window.orderOut(nil)
        if let failure {
            throw failure
        }
    }

    func windowWillClose(_: Notification) {
        finish()
    }

    @objc private func tick() {
        do {
            let updated = try playback.update()
            show(updated.left, in: left)
            show(updated.right, in: right)
            if LiveWaveformClock.now() >= playback.deadline {
                finish()
            }
        } catch {
            failure = error
            finish()
        }
    }

    private func show(_ bitmap: Bitmap?, in view: NSImageView) {
        guard let bitmap, let image = bitmap.cgImage else { return }
        let size = NSSize(width: bitmap.width, height: bitmap.height)
        view.image = NSImage(cgImage: image, size: size)
    }

    private func finish() {
        timer?.invalidate()
        let app = NSApplication.shared
        app.stop(nil)
        // stop() takes effect after the current AppKit event; a timer callback isn't an event.
        let event = NSEvent.otherEvent(
            with: .applicationDefined, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0
        )
        if let wake = event {
            app.postEvent(wake, atStart: false)
        }
    }
}
