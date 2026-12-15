#if DEBUG
    import AppKit

    @MainActor
    enum ProofAX {
        static func get<T>(_ element: AXUIElement, _ key: String) -> T? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
            return value as? T
        }

        static func children(_ element: AXUIElement) -> [AXUIElement] {
            get(element, "AXChildren") ?? []
        }

        static func string(_ element: AXUIElement, _ key: String) -> String {
            get(element, key) ?? ""
        }

        static func frame(_ element: AXUIElement) -> CGRect {
            var point = CGPoint.zero, size = CGSize.zero
            guard let position: AXValue = get(element, "AXPosition"), let extent: AXValue = get(element, "AXSize"),
                  AXValueGetValue(position, .cgPoint, &point), AXValueGetValue(extent, .cgSize, &size)
            else { return .null }
            return CGRect(origin: point, size: size)
        }

        static func hit(_ point: CGPoint) -> AXUIElement? {
            var element: AXUIElement?
            guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y),
                                                   &element) == .success else { return nil }
            return element
        }

        static func confirmSettings(_ app: AXUIElement) throws {
            guard let window: AXUIElement = get(app, "AXFocusedWindow"), string(window, "AXTitle") != "djay Pro",
                  let close: AXUIElement = get(window, "AXCloseButton")
            else {
                throw ProofFailure("Start with djay Settings → Decks open")
            }
            var nodes = [AXUIElement]()
            func collect(_ element: AXUIElement) {
                nodes.append(element)
                children(element).forEach(collect)
            }
            collect(window)
            let labels = nodes.filter { string($0, "AXValue") == "Protect active deck" }
            let playback = nodes.filter {
                string($0, "AXRole") == "AXPopUpButton" &&
                    ["Start", "Pause", "Keep Current State"].contains(string($0, "AXValue"))
            }
            guard nodes.filter({ string($0, "AXValue") == "Song Loading" }).count == 1,
                  playback.count == 1, string(playback[0], "AXValue") == "Pause", labels.count == 1
            else {
                throw ProofFailure("Require Song Loading: Pause")
            }
            let checks = nodes.filter {
                string($0, "AXRole") == "AXCheckBox" && abs(frame($0).midY - frame(labels[0]).midY) <= 10
            }
            guard checks.count == 1, get(checks[0], "AXValue") == 1,
                  AXUIElementPerformAction(close, kAXPressAction as CFString) == .success
            else {
                throw ProofFailure("Require Protect active deck and a closable settings window")
            }
        }
    }

    private final class FocusEpoch {
        var invalid = false
    }

    @MainActor
    final class ProofDjay {
        private typealias AXRead = ProofAX
        static let testedBundle = "com.algoriddim.djay-iphone-free"
        let pid: pid_t
        let window: AXUIElement
        let app: AXUIElement
        let windowID: CGWindowID
        let epoch = UUID().uuidString
        private let initialFocus: AXUIElement
        private let frame: CGRect
        private let menu: AXUIElement
        private let observer: AXObserver
        private let token = FocusEpoch()
        private let peers: ProofPeers

        static func prepare(peers: ProofPeers) async throws -> ProofDjay {
            guard AXIsProcessTrusted(), CGPreflightPostEventAccess(), CGPreflightScreenCaptureAccess(),
                  let front = NSWorkspace.shared.frontmostApplication,
                  front.bundleIdentifier == testedBundle, front.localizedName == "djay Pro"
            else {
                throw ProofFailure("Require foreground djay Pro, Accessibility and Screen Recording")
            }
            let app = AXUIElementCreateApplication(front.processIdentifier)
            AXUIElementSetMessagingTimeout(app, 0.25)
            try AXRead.confirmSettings(app)
            let limit = DispatchTime.now().uptimeNanoseconds + 3_000_000_000
            repeat {
                let window: AXUIElement? = AXRead.get(app, "AXFocusedWindow")
                let focused: AXUIElement? = AXRead.get(app, "AXFocusedUIElement")
                if let window, let focused, mainTable(window, focused) {
                    return try ProofDjay(
                        app: app, pid: front.processIdentifier, window: window, focus: focused, peers: peers
                    )
                }
                try await Task.sleep(nanoseconds: 30_000_000)
            } while DispatchTime.now().uptimeNanoseconds < limit
            throw ProofFailure("Main djay table did not regain focus")
        }

        private static func mainTable(_ window: AXUIElement, _ focused: AXUIElement) -> Bool {
            AXRead.string(window, "AXTitle") == "djay Pro" && AXRead.string(focused, "AXRole") == "AXTable"
        }

        private init(app: AXUIElement, pid: pid_t, window: AXUIElement, focus: AXUIElement, peers: ProofPeers) throws {
            self.app = app
            self.pid = pid
            self.window = window
            self.peers = peers
            initialFocus = focus
            frame = AXRead.frame(window)
            let visible = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
            let windows = visible?.filter {
                $0[kCGWindowOwnerPID as String] as? Int32 == pid && $0[kCGWindowLayer as String] as? Int == 0
            }
            guard windows?.count == 1, let identifier = windows?.first?[kCGWindowNumber as String] as? CGWindowID,
                  let menu: AXUIElement = AXRead.get(app, "AXMenuBar")
            else { throw ProofFailure("Ambiguous djay window") }
            windowID = identifier
            self.menu = menu
            var created: AXObserver?
            guard AXObserverCreate(pid, { _, _, _, context in
                if let context {
                    Unmanaged<FocusEpoch>.fromOpaque(context).takeUnretainedValue().invalid = true
                }
            }, &created) == .success, let created else { throw ProofFailure("No AX observer") }
            observer = created
            let context = Unmanaged.passUnretained(token).toOpaque()
            let events = ["AXApplicationDeactivated", "AXFocusedWindowChanged", "AXFocusedUIElementChanged",
                          "AXWindowCreated", "AXMenuOpened", "AXSelectedRowsChanged"]
            for key in events {
                guard AXObserverAddNotification(created, app, key as CFString, context) == .success else {
                    throw ProofFailure("Cannot observe \(key)")
                }
            }
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        }

        deinit {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }

        func focused() -> Bool {
            guard !token.invalid, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                  let current: AXUIElement = AXRead.get(app, "AXFocusedWindow"), CFEqual(current, window),
                  let focus: AXUIElement = AXRead.get(app, "AXFocusedUIElement"), CFEqual(focus, initialFocus),
                  AXRead.frame(window) == frame else { return false }
            return true
        }

        private func items(_ name: String) -> [AXUIElement] {
            AXRead.children(menu).filter { AXRead.string($0, "AXTitle") == name }
                .flatMap(AXRead.children).flatMap(AXRead.children)
        }

        private func controls(_ name: String) -> [AXUIElement] {
            AXRead.children(window).filter { AXRead.string($0, "AXDescription") == "Decks" }.flatMap(AXRead.children)
                .filter { AXRead.string($0, "AXDescription") == "\(name), Deck 2" }
        }

        func wave() -> AXUIElement? {
            let waves = controls("Waveform")
            guard waves.count == 1, frame.contains(AXRead.frame(waves[0])),
                  AXRead.frame(waves[0]).height > 45 else { return nil }
            return waves[0]
        }

        private func target(occupied: Bool) -> Bool {
            guard focused(), wave() != nil,
                  items("View").contains(where: {
                      AXRead.string($0, "AXTitle") == "Two Decks" && AXRead.string($0, "AXMenuItemMarkChar") == "✓"
                  }) else { return false }
            // The on-screen Play button reports disabled even for a loaded, paused deck.
            // Use the deck-specific menu and the independent live load/transport reading.
            let menu = items("Deck 2")
            let eject = menu.filter { AXRead.string($0, "AXTitle") == "Eject" }
            return menu.first.map { AXRead.string($0, "AXTitle") } == "Play" && eject.count == 1 &&
                AXRead.get(eject[0], "AXEnabled") == occupied
        }

        func emptyB() -> Bool {
            let titles = controls("Title"), durations = controls("Duration")
            let infos = AXRead.children(window).flatMap(AXRead.children).filter {
                AXRead.string($0, "AXTitle") == "Info" && AXRead.string($0, "AXRole") == "AXScrollArea"
            }
            guard infos.count == 1 else { return false }
            let content = AXRead.children(infos[0])
            let sources = content.filter { AXRead.string($0, "AXRole") == "AXPopUpButton" }
            return sources.count == 1 && AXRead.string(sources[0], "AXTitle") == "Deck 2" &&
                !content.contains { AXRead.string($0, "AXRole") == "AXMenuButton" } &&
                !titles.isEmpty && titles.allSatisfy { AXRead.get($0, "AXValue") == "" } &&
                !durations.isEmpty && durations.allSatisfy { AXRead.get($0, "AXValue") == "00:00" } &&
                target(occupied: false) && peers.safeToLoad()
        }

        func pausedB() -> Bool {
            target(occupied: true) && peers.loadedAndPaused() && controls("Title").contains {
                !AXRead.string($0, "AXValue").isEmpty
            }
        }
    }
#endif
