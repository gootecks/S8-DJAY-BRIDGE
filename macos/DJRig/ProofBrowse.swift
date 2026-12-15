#if DEBUG
    import AppKit
    import ApplicationServices
    import S8Views

    @MainActor
    final class ProofBrowse {
        private let folder: URL
        private var session: ProofBrowseSession?
        private var panel: ProofBrowsePanel?
        private var opened = false
        private var closed = false

        init(folder: URL) throws {
            self.folder = try ProofBrowseCatalog.canonicalFolder(folder)
        }

        func show() async throws {
            guard !opened, !closed else { throw ProofFailure("Browse proof panel cannot be reopened.") }
            opened = true
            let session = try await ProofBrowseSession.prepare(folder: folder)
            do {
                try Task.checkCancellation()
                guard !closed else { throw ProofFailure("Browse proof panel was closed during setup.") }
                let panel = try ProofBrowsePanel.make()
                try panel.present(session.display)
                panel.orderFrontRegardless()
                panel.displayIfNeeded()
                guard panel.isVisible, panel.isOnActiveSpace else {
                    panel.orderOut(nil)
                    throw ProofFailure("The nonactivating Browse panel could not be shown in the active Space.")
                }
                self.session = session
                self.panel = panel
            } catch {
                session.close()
                throw error
            }
        }

        func handle(_ line: String) throws -> ProofSelection? {
            do {
                let (session, panel) = try visibleSession()
                let selection = try session.handle(line)
                if selection == nil {
                    try panel.present(session.display)
                    panel.displayIfNeeded()
                }
                return selection
            } catch {
                session?.block()
                throw error
            }
        }

        func current() throws -> ProofSelection {
            do {
                let (session, _) = try visibleSession()
                return try session.current()
            } catch {
                session?.block()
                throw error
            }
        }

        func status(_ message: String) {
            panel?.setStatus(message)
        }

        func close() {
            closed = true
            panel?.orderOut(nil)
            panel = nil
            session?.close()
            session = nil
        }

        private func visibleSession() throws -> (ProofBrowseSession, ProofBrowsePanel) {
            guard let session, let panel, panel.isVisible, panel.isOnActiveSpace,
                  panel.presented == session.display
            else { throw ProofFailure("The verified Deck B Browse panel is no longer visible.") }
            return (session, panel)
        }
    }

    @MainActor
    private final class ProofBrowsePanel: NSPanel {
        private static let size = CGSize(width: 400, height: 292)
        private let picture = NSImageView()
        private let identity = NSTextField(wrappingLabelWithString: "")
        private let statusLine = NSTextField(labelWithString: "Right Browse · waiting for input")
        private(set) var presented: ProofBrowseDisplay?

        override var canBecomeKey: Bool {
            false
        }

        override var canBecomeMain: Bool {
            false
        }

        static func make() throws -> ProofBrowsePanel {
            let frame = try placement()
            let panel = ProofBrowsePanel(
                contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
            )
            panel.configure(frame: frame)
            return panel
        }

        private func configure(frame: NSRect) {
            level = .floating
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            isMovable = false
            ignoresMouseEvents = true
            hidesOnDeactivate = false
            backgroundColor = .windowBackgroundColor
            title = "DJRig attended Browse proof · Deck B"

            let content = NSView(frame: NSRect(origin: .zero, size: frame.size))
            picture.frame = NSRect(x: 0, y: 65, width: frame.width, height: frame.height - 65)
            picture.imageScaling = .scaleProportionallyUpOrDown
            picture.setAccessibilityLabel("DJRig Browser page, Deck B")
            identity.frame = NSRect(x: 8, y: 24, width: frame.width - 16, height: 39)
            identity.font = .monospacedSystemFont(ofSize: 12, weight: .semibold)
            identity.lineBreakMode = .byCharWrapping
            statusLine.frame = NSRect(x: 8, y: 3, width: frame.width - 16, height: 17)
            statusLine.font = .systemFont(ofSize: 11)
            statusLine.lineBreakMode = .byTruncatingTail
            content.addSubview(picture)
            content.addSubview(identity)
            content.addSubview(statusLine)
            contentView = content
        }

        func present(_ display: ProofBrowseDisplay) throws {
            guard display != presented else { return }
            guard let image = RigPageRenderer.render(display.input).cgImage else {
                throw ProofFailure("Could not render the verified DJRig Browser page.")
            }
            let filename = display.selection.file.url.lastPathComponent
            let label = "Deck B (2) · \(filename)"
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byCharWrapping
            guard let font = identity.font,
                  (label as NSString).boundingRect(
                      with: NSSize(width: identity.bounds.width, height: .greatestFiniteMagnitude),
                      options: [.usesLineFragmentOrigin, .usesFontLeading],
                      attributes: [.font: font, .paragraphStyle: paragraph]
                  ).height <= identity.bounds.height
            else { throw ProofFailure("Selected filename does not fit in the attended Browse panel.") }
            picture.image = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
            identity.stringValue = label
            presented = display
        }

        func setStatus(_ message: String) {
            statusLine.stringValue = message
        }

        private static func placement() throws -> NSRect {
            guard let djay = NSWorkspace.shared.frontmostApplication, djay.bundleIdentifier == ProofDjay.testedBundle,
                  let primary = NSScreen.screens.first
            else { throw ProofFailure("Keep djay Pro frontmost for the Browse proof panel.") }
            let app = AXUIElementCreateApplication(djay.processIdentifier)
            AXUIElementSetMessagingTimeout(app, 0.3)
            guard let window: AXUIElement = ProofAX.get(app, "AXFocusedWindow") else {
                throw ProofFailure("Could not locate the focused djay window for Browse panel placement.")
            }
            func appKitRect(_ rect: CGRect) -> CGRect {
                CGRect(x: rect.minX, y: primary.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
            }
            let windowFrame = appKitRect(ProofAX.frame(window))
            guard !windowFrame.isEmpty, !windowFrame.isInfinite else {
                throw ProofFailure("Could not verify the bounds of the focused djay window.")
            }
            let visible = NSScreen.screens.map(\.visibleFrame)
            for screen in visible {
                // A djay window can straddle displays. Only the proposed panel must be clear.
                let right = CGRect(x: screen.maxX - size.width - 16, y: screen.minY,
                                   width: size.width + 16, height: screen.height)
                for area in [screen, screen.intersection(right)] {
                    if let frame = panelFrame(in: area), !frame.intersects(windowFrame) {
                        return frame
                    }
                }
            }
            let left = CGRect(x: windowFrame.minX, y: windowFrame.minY, width: windowFrame.width / 2,
                              height: windowFrame.height)
            for table in libraryTables(in: window, depth: 0) {
                let library = appKitRect(ProofAX.frame(table)).intersection(left)
                for screen in visible {
                    if let frame = panelFrame(in: library.intersection(screen)) {
                        return frame
                    }
                }
            }
            throw ProofFailure("No space for the Browse panel; enlarge the left djay library or use another display.")
        }

        private static func panelFrame(in area: CGRect) -> NSRect? {
            let inset = area.insetBy(dx: 8, dy: 8)
            guard !inset.isEmpty, !inset.isInfinite, inset.width >= size.width, inset.height >= size.height else {
                return nil
            }
            return NSRect(x: inset.minX, y: inset.maxY - size.height, width: size.width, height: size.height)
        }

        private static func libraryTables(in element: AXUIElement, depth: Int) -> [AXUIElement] {
            guard depth < 7 else { return [] }
            return ProofAX.children(element).flatMap { child -> [AXUIElement] in
                switch ProofAX.string(child, "AXRole") {
                case "AXGroup", "AXSplitGroup", "AXScrollArea":
                    return libraryTables(in: child, depth: depth + 1)
                case "AXTable":
                    let columns: [AXUIElement] = ProofAX.get(child, "AXColumns") ?? []
                    let identifiers = columns.map { ProofAX.string($0, "AXIdentifier") }
                    return identifiers.contains("name") && identifiers.contains("artist") ? [child] : []
                default:
                    return []
                }
            }
        }
    }
#endif
