#if DEBUG
    import AppKit

    @MainActor
    final class ProofDrop {
        private enum Phase {
            case unused, baseline, positioned, pressed, dragging, approaching
            case hover, sample, released, returning, finished
        }

        private let djay: ProofDjay
        private let selection: ProofSelection
        private let reference: URL
        private let validate: @MainActor () -> Bool
        private let willRelease: @MainActor (ProofFile) -> Bool
        private let eventTag = Int64.random(in: 1 ... Int64.max)
        private var phase = Phase.unused
        private var target: ProofDropTarget?
        private var pixels: ProofDropPixels?
        private var panel: NSPanel?
        private var sourcePoint = CGPoint.zero
        private var originalPointer: CGPoint?
        private var movedPointer = false
        private var ownsButton = false
        private var session: NSDraggingSession?
        private var pasteVersion: Int?
        private var failure: ProofFailure?
        private var completion: CheckedContinuation<Void, Error>?
        private var deadline: UInt64 = 0
        private var recoverAfter: UInt64 = 0
        private var sentEscape = false
        private let cancellation = ProofDropCancellation()

        init(
            djay: ProofDjay,
            selection: ProofSelection,
            reference: URL,
            validate: @escaping @MainActor () -> Bool,
            willRelease: @escaping @MainActor (ProofFile) -> Bool
        ) {
            self.djay = djay
            self.selection = selection
            self.reference = reference
            self.validate = validate
            self.willRelease = willRelease
        }

        func perform() async throws {
            guard phase == .unused else { throw ProofFailure("The source can be used only once") }
            let cancellation = cancellation
            try await withTaskCancellationHandler {
                try Task.checkCancellation()
                try await withCheckedThrowingContinuation { continuation in
                    completion = continuation
                    do {
                        try start()
                        scheduleTick()
                    } catch {
                        finish(.failure(error))
                    }
                }
            } onCancel: {
                cancellation.request()
            }
        }

        private func start() throws {
            guard CGPreflightPostEventAccess(), NSEvent.pressedMouseButtons == 0, validate(),
                  let pointer = CGEvent(source: nil)?.location, let target = ProofDropTarget(djay: djay)
            else { throw ProofFailure("Drop preflight could not prove focus, pointer, or the visible Deck B waveform") }
            originalPointer = pointer
            self.target = target
            let capture = try ProofDropPixels(reference: reference, windowID: djay.windowID,
                                              window: target.windowFrame, wave: target.waveFrame, scale: target.scale)
            pixels = capture
            try capture.start()
            phase = .baseline
            deadline = after(milliseconds: 2000)
        }

        /// The common-mode timers continue while AppKit owns the mouse tracking/drag run loop.
        /// Never await or dispatch back to the main executor between initiating and ending the drag.
        private func scheduleTick() {
            ProofPointer.later(0.04) { [weak self] in
                guard let self, phase != .finished else { return }
                tick()
                if phase != .finished {
                    scheduleTick()
                }
            }
        }

        private func tick() {
            if phase == .returning {
                recover()
                return
            }
            if now >= deadline {
                if phase == .released {
                    returnToSource("Deck B release issued; drag completion not observed")
                } else {
                    cancel("Timed out before a verified Deck B release")
                }
                return
            }
            if phase != .released, cancellation.requested || !djay.focused() {
                cancel("Cancelled or lost djay focus before Deck B release")
                return
            }
            checkCapture()
        }

        private func checkCapture() {
            guard phase == .baseline || phase == .sample else { return }
            do {
                guard let matches = try pixels?.matchWhenReady() else { return }
                if phase == .baseline {
                    guard !matches else {
                        cancel("Deck B already shows the hover reference before dragging")
                        return
                    }
                    try positionSource()
                } else if matches {
                    release()
                } else {
                    cancel("Visible Deck B waveform does not match the exact hover reference")
                }
            } catch {
                cancel(String(describing: error))
            }
        }

        private func positionSource() throws {
            guard let target, validDestination(), NSEvent.pressedMouseButtons == 0 else {
                throw ProofFailure("Deck B changed before showing the proof source")
            }
            let size = CGSize(width: min(410, target.windowFrame.width / 2), height: 54)
            sourcePoint = CGPoint(x: target.point.x, y: target.windowFrame.maxY - target.windowFrame.height / 5)
            let origin = ProofPointer.flip(sourcePoint)
            let frame = CGRect(x: origin.x - size.width / 2, y: origin.y - size.height / 2,
                               width: size.width, height: size.height)
            let wave = ProofDropTarget.appKitFrame(from: target.waveFrame)
            let window = ProofDropTarget.appKitFrame(from: target.windowFrame)
            guard window.contains(frame), !frame.intersects(wave),
                  sourcePoint.y - size.height > target.waveFrame.maxY
            else {
                throw ProofFailure("No visible source position safely separated from the waveform")
            }
            let panel = NSPanel(
                contentRect: frame, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false
            )
            let view = ProofDropSource(frame: CGRect(origin: .zero, size: size))
            view.owner = self
            view.label = selection.file.url.lastPathComponent
            panel.contentView = view
            panel.level = .floating
            panel.hidesOnDeactivate = false
            self.panel = panel
            phase = .positioned
            deadline = after(milliseconds: 1000)
            panel.orderFrontRegardless()
            ProofPointer.later(0.22) { [weak self] in self?.moveToSource() }
        }

        private func moveToSource() {
            guard phase == .positioned else { return }
            guard sourceVisible(), validDestination(), NSEvent.pressedMouseButtons == 0 else {
                cancel("Proof source or destination was not visible before moving the pointer")
                return
            }
            movedPointer = true
            ProofPointer.move(.mouseMoved, sourcePoint)
            ProofPointer.later(0.08) { [weak self] in self?.pressSource() }
        }

        private func pressSource() {
            guard phase == .positioned else { return }
            guard sourceVisible(), pointer(at: sourcePoint), NSEvent.pressedMouseButtons == 0, validDestination(),
                  let down = mouseEvent(.leftMouseDown, at: sourcePoint)
            else {
                cancel("Could not prove the pointer was on the owned source")
                return
            }
            phase = .pressed
            deadline = after(milliseconds: 3000)
            ownsButton = true
            down.post(tap: .cghidEventTap)
        }
    }

    extension ProofDrop {
        func sourceItem(for event: NSEvent) -> NSDraggingItem? {
            guard phase == .pressed, ownsButton,
                  event.cgEvent?.getIntegerValueField(.eventSourceUserData) == eventTag
            else { return nil }
            guard sourceVisible(), pointer(at: sourcePoint), validDestination() else {
                cancel("Source mouse-down no longer has a valid destination")
                return nil
            }
            return NSDraggingItem(pasteboardWriter: selection.file.url as NSURL)
        }

        func began(_ session: NSDraggingSession) {
            guard phase == .pressed else { return }
            phase = .dragging
            self.session = session
            pasteVersion = session.draggingPasteboard.changeCount
            session.animatesToStartingPositionsOnCancelOrFail = false
            ProofPointer.later(0.06) { [weak self] in self?.leaveSource() }
        }

        private func leaveSource() {
            guard phase == .dragging else { return }
            guard let target, payload() != nil, pointer(at: sourcePoint), validDestination() else {
                cancel("Source payload or destination changed before dragging")
                return
            }
            let lead = CGPoint(x: sourcePoint.x, y: (sourcePoint.y + target.waveFrame.maxY) / 2)
            ProofPointer.move(.leftMouseDragged, lead)
            ProofPointer.later(0.05) { [weak self] in self?.enterTarget() }
        }

        private func enterTarget() {
            guard phase == .dragging else { return }
            guard let target, NSEvent.pressedMouseButtons == 1, validDestination() else {
                cancel("Deck B could not be verified before entering the receiver")
                return
            }
            phase = .approaching
            ProofPointer.move(.leftMouseDragged, target.point)
        }

        func moved() {
            guard phase == .approaching, let target, pointer(at: target.point) else { return }
            phase = .hover
            ProofPointer.later(0.32) { [weak self] in self?.captureHover() }
        }

        private func captureHover() {
            guard phase == .hover else { return }
            guard let target, let pixels, pointer(at: target.point), validDestination() else {
                cancel("Hover moved or lost the verified Deck B receiver")
                return
            }
            do {
                try pixels.start()
                phase = .sample
            } catch {
                cancel(String(describing: error))
            }
        }

        private func release() {
            guard phase == .sample, let target, ownsButton, NSEvent.pressedMouseButtons == 1,
                  let payload = payload(), validDestination(), pointer(at: target.point), now < deadline,
                  let mouseUp = mouseEvent(.leftMouseUp, at: target.point), willRelease(payload)
            else {
                cancel("Final ownership, receiver or observer guard rejected the Deck B release")
                return
            }
            phase = .released
            ownsButton = false
            deadline = after(milliseconds: 1000)
            mouseUp.post(tap: .cghidEventTap)
        }

        func ended(at point: CGPoint, operation: NSDragOperation) {
            session = nil
            if phase == .released {
                guard let target, close(ProofPointer.flip(point), target.point), operation == .copy else {
                    let reason = "Deck B release issued; source did not confirm a copy at the receiver"
                    finish(.failure(ProofFailure(reason)))
                    return
                }
                finish(.success(()))
            } else if phase != .finished {
                if operation != [] {
                    failure = ProofFailure("Source drag ended with an unverified operation; outcome uncertain")
                }
                cancel("Source drag ended before verified release")
            }
        }

        private func payload() -> ProofFile? {
            guard let board = session?.draggingPasteboard, board.changeCount == pasteVersion,
                  let items = board.pasteboardItems, items.count == 1, let value = items[0].string(forType: .fileURL),
                  let url = URL(string: value), url == selection.file.url,
                  let file = try? ProofFile.read(url), file == selection.file, board.changeCount == pasteVersion
            else { return nil }
            return file
        }

        private func validDestination() -> Bool {
            !cancellation.requested && djay.focused() && validate() && target?.isCurrent(in: djay) == true
        }

        private func sourceVisible() -> Bool {
            guard let panel, panel.isVisible else { return false }
            let number = NSWindow.windowNumber(at: ProofPointer.flip(sourcePoint), belowWindowWithWindowNumber: 0)
            return number == panel.windowNumber
        }
    }

    private extension ProofDrop {
        func cancel(_ reason: String) {
            guard phase != .finished, phase != .returning, phase != .released else { return }
            returnToSource(reason)
        }

        func returnToSource(_ reason: String) {
            if failure == nil {
                failure = ProofFailure(reason)
            }
            phase = .returning
            if !ownsButton, session == nil {
                finishCancellation()
                return
            }
            deadline = after(milliseconds: 650)
            recoverAfter = 0
            panel?.orderFrontRegardless()
            recover()
        }

        func recover() {
            if ownsButton, NSEvent.pressedMouseButtons & 1 == 0, session == nil {
                ownsButton = false
            }
            if ownsButton, sourceVisible() {
                if !pointer(at: sourcePoint) || recoverAfter == 0 {
                    ProofPointer.move(.leftMouseDragged, sourcePoint)
                    recoverAfter = after(milliseconds: 90)
                } else if now >= recoverAfter, let mouseUp = mouseEvent(.leftMouseUp, at: sourcePoint) {
                    ownsButton = false
                    mouseUp.post(tap: .cghidEventTap)
                }
            }
            if !ownsButton, session == nil {
                finishCancellation()
            } else if now >= deadline {
                let reason = failure?.description ?? "Source drag cancelled"
                finish(.failure(ProofFailure("\(reason); source recovery timed out")))
            } else if !sentEscape, session != nil, !sourceVisible() || !ownsButton {
                // Escape can only affect the active drag owned by this source.
                sentEscape = true
                ProofPointer.escape()
            }
        }

        func finishCancellation() {
            finish(.failure(failure ?? ProofFailure("Source drag cancelled")))
        }

        func finish(_ result: Result<Void, Error>) {
            phase = .finished
            pixels?.close()
            panel?.orderOut(nil)
            if movedPointer, let originalPointer {
                ProofPointer.move(.mouseMoved, originalPointer)
            }
            completion?.resume(with: result)
            completion = nil
        }

        func mouseEvent(_ type: CGEventType, at point: CGPoint) -> CGEvent? {
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
            event?.flags = []
            event?.setIntegerValueField(.eventSourceUserData, value: eventTag)
            return event
        }

        func pointer(at point: CGPoint) -> Bool {
            guard let position = CGEvent(source: nil)?.location else { return false }
            return close(point, position)
        }

        func close(_ first: CGPoint, _ second: CGPoint) -> Bool {
            hypot(first.x - second.x, first.y - second.y) < 2
        }

        var now: UInt64 {
            DispatchTime.now().uptimeNanoseconds
        }

        func after(milliseconds: UInt64) -> UInt64 {
            now + milliseconds * 1_000_000
        }
    }

#endif
