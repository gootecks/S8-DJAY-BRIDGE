#if DEBUG
    import AppKit

    final class ProofDropCancellation: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false

        var requested: Bool {
            lock.withLock { cancelled }
        }

        func request() {
            lock.withLock { cancelled = true }
        }
    }

    @MainActor
    final class ProofDropSource: NSView, NSDraggingSource {
        weak var owner: ProofDrop?
        var label = ""

        override func draw(_ dirtyRect: NSRect) {
            NSColor.black.setFill()
            dirtyRect.fill()
            let text = "Proof source: " + label
            (text as NSString).draw(in: bounds.insetBy(dx: 10, dy: 17), withAttributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: NSColor.white
            ])
        }

        override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
            true
        }

        override func mouseDown(with event: NSEvent) {
            guard let owner, let item = owner.sourceItem(for: event) else { return }
            let origin = convert(event.locationInWindow, from: nil)
            let image = NSImage(systemSymbolName: "doc", accessibilityDescription: nil)
            item.setDraggingFrame(CGRect(x: origin.x, y: origin.y, width: 20, height: 20), contents: image)
            _ = beginDraggingSession(with: [item], event: event, source: self)
        }

        func draggingSession(
            _: NSDraggingSession,
            sourceOperationMaskFor context: NSDraggingContext
        ) -> NSDragOperation {
            context == .outsideApplication ? .copy : []
        }

        func ignoreModifierKeys(for _: NSDraggingSession) -> Bool {
            true
        }

        func draggingSession(_ session: NSDraggingSession, willBeginAt _: NSPoint) {
            owner?.began(session)
        }

        func draggingSession(_: NSDraggingSession, movedTo _: NSPoint) {
            owner?.moved()
        }

        func draggingSession(_: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            owner?.ended(at: screenPoint, operation: operation)
        }
    }
#endif
