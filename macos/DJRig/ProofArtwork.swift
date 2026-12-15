#if DEBUG
    import AppKit
    import ApplicationServices

    @MainActor
    final class ProofArtwork {
        private let djay: ProofDjay
        private var reading = false

        init(djay: ProofDjay) {
            self.djay = djay
        }

        func read(before deadline: UInt64) async throws -> ArtworkReceipt {
            guard !reading else { throw ProofFailure("Artwork probe already running") }
            reading = true
            defer { reading = false }

            let board = NSPasteboard(name: .drag)
            let generation = board.changeCount // Never read payload from the global drag board.
            guard active(until: deadline), CGPreflightPostEventAccess(), NSEvent.pressedMouseButtons == 0,
                  let original = CGEvent(source: nil)?.location, let anchor = anchor(),
                  let landing = anchor.landing()
            else { throw ProofFailure("Deck 2 Info artwork is not safely reachable") }

            let panel = ProofArtworkPanel(landing: landing, sourcePID: djay.pid)
            panel.window.orderFrontRegardless()
            defer { panel.window.orderOut(nil) }
            try await waitForReceiver(anchor: anchor, panel: panel, deadline: deadline)

            ProofPointer.move(.mouseMoved, anchor.point)
            defer {
                if NSEvent.pressedMouseButtons == 0 {
                    ProofPointer.move(.mouseMoved, original)
                }
            }
            // Let djay process hover, then prove the same anchor still owns the press point.
            await nextTurn(after: 0.08)
            guard canPress(anchor: anchor, panel: panel, deadline: deadline),
                  board.changeCount == generation, !panel.receiver.evidence.hasFinished
            else { throw ProofFailure("Artwork source or drag evidence changed before the press") }
            panel.receiver.evidence.arm(at: generation)
            ProofPointer.move(.leftMouseDown, anchor.point)

            let reachedReceiver = await traverse(from: anchor.point, to: landing, panel: panel, deadline: deadline)
            panel.receiver.acceptingEntry = false
            // Always release the owned press, including on cancellation. Send Escape first and
            // never release at the artwork source.
            let releasedSafely = await release(at: landing, panel: panel)

            guard reachedReceiver, releasedSafely, active(until: deadline),
                  let entry = panel.receiver.evidence.entry(at: board.changeCount),
                  anchor.matches(self.anchor()), active(until: deadline)
            else { throw ProofFailure("No fresh, unambiguous Deck 2 artwork drag entry") }
            let file = try ProofFile.read(entry.fileURL)
            guard active(until: deadline), anchor.matches(self.anchor()), active(until: deadline),
                  panel.receiver.evidence.entry(at: board.changeCount) == entry
            else { throw ProofFailure("Artwork evidence changed before it could be verified") }
            return ArtworkReceipt(file: file, sequence: entry.sequence, before: generation, after: entry.generation)
        }

        private func waitForReceiver(
            anchor: ProofArtworkAnchor, panel: ProofArtworkPanel, deadline: UInt64
        ) async throws {
            while active(until: deadline), !panel.isLandingTopmost {
                await nextTurn(after: 0.02)
            }
            guard canPress(anchor: anchor, panel: panel, deadline: deadline) else {
                throw ProofFailure("Artwork receiver did not become safe to use")
            }
        }

        private func canPress(anchor: ProofArtworkAnchor, panel: ProofArtworkPanel, deadline: UInt64) -> Bool {
            active(until: deadline) && anchor.matches(self.anchor()) && active(until: deadline)
                && NSEvent.pressedMouseButtons == 0 && panel.isLandingTopmost
        }

        private func traverse(
            from start: CGPoint, to end: CGPoint, panel: ProofArtworkPanel, deadline: UInt64
        ) async -> Bool {
            await nextTurn(after: 0.06)
            let fractions: [CGFloat] = [0.08, 0.23, 0.47, 0.74, 1]
            for fraction in fractions {
                guard canDrag(panel: panel, deadline: deadline) else { return false }
                let point = CGPoint(x: start.x + fraction * (end.x - start.x), y: start.y)
                panel.receiver.acceptingEntry = panel.window.frame.contains(ProofPointer.flip(point))
                ProofPointer.move(.leftMouseDragged, point)
                await nextTurn(after: 0.055)
            }
            let entryDeadline = min(deadline, Self.now + 450_000_000)
            while canDrag(panel: panel, deadline: entryDeadline), !panel.receiver.evidence.hasFinished {
                await nextTurn(after: 0.02)
            }
            return canDrag(panel: panel, deadline: entryDeadline) && panel.receiver.evidence.hasFinished
        }

        private func canDrag(panel: ProofArtworkPanel, deadline: UInt64) -> Bool {
            // The source app can be in AppKit's nested drag loop. Don't issue synchronous AX
            // requests to it until after Escape and mouse-up; the focus latch is checked then.
            active(until: deadline) && panel.isLandingTopmost && NSEvent.pressedMouseButtons == 1
        }

        private func release(at landing: CGPoint, panel: ProofArtworkPanel) async -> Bool {
            let canCancel = isFrontmost
            if canCancel {
                ProofPointer.escape()
                await nextTurn(after: 0.18)
            }
            let wasProtected = panel.isLandingTopmost
            ProofPointer.move(.leftMouseUp, landing)
            // Keep the rejecting receiver in place through the up and any late destination callbacks.
            await nextTurn(after: 0.25)
            let released = NSEvent.pressedMouseButtons == 0
            return canCancel && wasProtected && released
        }

        private var isFrontmost: Bool {
            NSWorkspace.shared.frontmostApplication?.processIdentifier == djay.pid
        }

        private static var now: UInt64 {
            DispatchTime.now().uptimeNanoseconds
        }

        private func active(until deadline: UInt64) -> Bool {
            !Task.isCancelled && Self.now < deadline && isFrontmost
        }

        private func nextTurn(after seconds: Double) async {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                ProofPointer.later(seconds) { continuation.resume() }
            }
        }

        private func anchor() -> ProofArtworkAnchor? {
            guard djay.focused(), djay.pausedB(), let title = deckTitle() else { return nil }
            let info = ProofAX.children(djay.window).flatMap(ProofAX.children).filter {
                ProofAX.string($0, "AXRole") == "AXScrollArea" && ProofAX.string($0, "AXTitle") == "Info"
            }
            guard info.count == 1 else { return nil }
            let children = ProofAX.children(info[0])
            let popups = children.filter { ProofAX.string($0, "AXRole") == "AXPopUpButton" }
            let artwork = children.filter {
                ProofAX.string($0, "AXRole") == "AXImage"
                    && ProofAX.string($0, "AXDescription") == "default artwork song"
            }
            guard popups.count == 1, ProofAX.string(popups[0], "AXTitle") == "Deck 2",
                  children.contains(where: { ProofAX.string($0, "AXRole") == "AXMenuButton" }),
                  children.contains(where: { ProofAX.string($0, "AXRole") == "AXStaticText"
                          && ProofAX.string($0, "AXValue") == title
                  }), artwork.count == 1
            else { return nil }

            let frame = ProofAX.frame(artwork[0])
            let point = CGPoint(x: frame.midX, y: frame.midY)
            guard !frame.insetBy(dx: 6, dy: 6).isEmpty,
                  ProofAX.frame(djay.window).contains(frame), ProofAX.frame(info[0]).contains(frame),
                  let hit = ProofAX.hit(point), CFEqual(hit, info[0])
            else { return nil }
            return ProofArtworkAnchor(info: info[0], artwork: frame, title: title)
        }

        private func deckTitle() -> String? {
            let decks = ProofAX.children(djay.window).filter { ProofAX.string($0, "AXDescription") == "Decks" }
            guard decks.count == 1 else { return nil }
            let titles = ProofAX.children(decks[0]).compactMap { element -> String? in
                guard ProofAX.string(element, "AXDescription") == "Title, Deck 2" else { return nil }
                return ProofAX.string(element, "AXValue")
            }
            guard let title = titles.first, !title.isEmpty, titles.allSatisfy({ $0 == title }) else { return nil }
            return title
        }
    }

    @MainActor
    private struct ProofArtworkAnchor {
        let info: AXUIElement
        let artwork: CGRect
        let title: String
        var point: CGPoint {
            CGPoint(x: artwork.midX, y: artwork.midY)
        }

        func matches(_ other: Self?) -> Bool {
            guard let other else { return false }
            return CFEqual(info, other.info) && artwork == other.artwork && title == other.title
        }

        func landing() -> CGPoint? {
            let onScreen = ProofPointer.flip(point)
            guard let screen = NSScreen.screens.first(where: { $0.visibleFrame.contains(onScreen) }) else { return nil }
            let offset = max(145, artwork.width / 2 + ProofArtworkPanel.size.width / 2 + 12)
            for direction in [CGFloat(1), -1] {
                let candidate = CGPoint(x: point.x + direction * offset, y: point.y)
                if screen.visibleFrame.contains(ProofArtworkPanel.frame(at: candidate)) {
                    return candidate
                }
            }
            return nil
        }
    }

    @MainActor
    private struct ProofArtworkPanel {
        static let size = CGSize(width: 90, height: 70)
        let window: NSPanel
        let receiver: ProofArtworkReceiver
        private let landing: CGPoint

        init(landing: CGPoint, sourcePID: pid_t) {
            self.landing = ProofPointer.flip(landing)
            receiver = ProofArtworkReceiver(frame: NSRect(origin: .zero, size: Self.size))
            window = ProofArtworkWindow(
                contentRect: Self.frame(at: landing),
                styleMask: [.nonactivatingPanel, .borderless],
                backing: .buffered,
                defer: false
            )
            receiver.sourcePID = sourcePID
            receiver.registerForDraggedTypes([
                .fileURL, .URL, .string, .init("NSFilenamesPboardType"), .init("public.data")
            ])
            window.contentView = receiver
            window.level = .floating
            window.hidesOnDeactivate = false
            window.backgroundColor = .darkGray
        }

        var isLandingTopmost: Bool {
            NSWindow.windowNumber(at: landing, belowWindowWithWindowNumber: 0) == window.windowNumber
        }

        static func frame(at point: CGPoint) -> CGRect {
            let center = ProofPointer.flip(point)
            return CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                          width: size.width, height: size.height)
        }
    }

    @MainActor
    private final class ProofArtworkWindow: NSPanel {
        override var canBecomeKey: Bool {
            false
        }

        override var canBecomeMain: Bool {
            false
        }
    }
#endif
