import AppKit
import DjaySidebar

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
}

/// Full table reads can take several panel ticks. Keep them off the display and control path.
/// Only a turn may write AXSelectedRows; a press must never repair a changed selection.
actor ProofTable {
    private let list = DjayMainList(root: LiveRoot())
    private var selectedIndex: Int?

    func synchronize(_ identity: ProofIdentity) {
        guard !Task.isCancelled, LiveRoot.isTrusted(),
              case let .snapshot(snapshot) = list.read(limit: Int.max),
              let target = identity.index(in: snapshot.rows),
              let current = snapshot.rows.firstIndex(where: \.selected),
              !Task.isCancelled, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == ProofDjay.testedBundle
        else { return }
        if target != current {
            list.moveSelection(by: target - current)
        }
    }

    func selected(_ identity: ProofIdentity) -> Bool {
        selectedIndex = nil
        guard case let .snapshot(snapshot) = list.read(limit: Int.max),
              let index = identity.index(in: snapshot.rows), snapshot.rows[index].selected else { return false }
        selectedIndex = index
        return true
    }

    func stillSelected() -> Bool {
        guard let selectedIndex else { return false }
        return list.readSelection() == selectedIndex
    }
}

private final class FocusEpoch {
    var invalid = false
}

@MainActor
final class ProofDjay {
    private typealias AXRead = ProofAX
    nonisolated static let testedBundle = "com.algoriddim.djay-iphone-free"
    let pid: pid_t
    let window: AXUIElement
    let app: AXUIElement
    let deck: Int

    var deckName: String {
        "Deck \(deck)"
    }

    private let initialFocus: AXUIElement
    private let frame: CGRect
    private let menu: AXUIElement
    private let observer: AXObserver
    private let token = FocusEpoch()

    nonisolated static func permissionRefusal(
        trusted: Bool, probe: @autoclosure () -> AXError
    ) -> RigProtectedLoad.Refusal? {
        guard trusted else { return .controlNotAllowed }
        switch probe() {
        case .success: return nil
        case .apiDisabled: return .controlNotAllowed
        default: return .focusChanged
        }
    }

    static func prepare(deck: Int) throws -> ProofDjay {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.bundleIdentifier == testedBundle, front.localizedName == "djay Pro"
        else { throw RigProtectedLoad.Refusal.focusChanged }
        let app = AXUIElementCreateApplication(front.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var role: CFTypeRef?
        if let refusal = permissionRefusal(
            trusted: AXIsProcessTrusted(),
            probe: AXUIElementCopyAttributeValue(app, kAXRoleAttribute as CFString, &role)
        ) {
            throw refusal
        }
        guard let window: AXUIElement = AXRead.get(app, "AXFocusedWindow"),
              let focused: AXUIElement = AXRead.get(app, "AXFocusedUIElement"), mainTable(window, focused)
        else { throw RigProtectedLoad.Refusal.focusChanged }
        return try ProofDjay(app: app, pid: front.processIdentifier, window: window, focus: focused, deck: deck)
    }

    private static func mainTable(_ window: AXUIElement, _ focused: AXUIElement) -> Bool {
        AXRead.string(window, "AXTitle") == "djay Pro" && AXRead.string(focused, "AXRole") == "AXTable"
    }

    private init(app: AXUIElement, pid: pid_t, window: AXUIElement, focus: AXUIElement, deck: Int) throws {
        self.app = app
        self.pid = pid
        self.window = window
        self.deck = deck
        initialFocus = focus
        frame = AXRead.frame(window)
        guard let menu: AXUIElement = AXRead.get(app, "AXMenuBar") else { throw RigProtectedLoad.Refusal.focusChanged }
        self.menu = menu
        var created: AXObserver?
        guard AXObserverCreate(pid, { _, _, _, context in
            if let context {
                Unmanaged<FocusEpoch>.fromOpaque(context).takeUnretainedValue().invalid = true
            }
        }, &created) == .success, let created else { throw RigProtectedLoad.Refusal.focusChanged }
        observer = created
        let context = Unmanaged.passUnretained(token).toOpaque()
        let events = ["AXApplicationDeactivated", "AXFocusedWindowChanged", "AXFocusedUIElementChanged",
                      "AXWindowCreated", "AXMenuOpened", "AXSelectedRowsChanged"]
        for key in events {
            guard AXObserverAddNotification(created, app, key as CFString, context) == .success else {
                throw RigProtectedLoad.Refusal.focusChanged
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
            .filter { AXRead.string($0, "AXDescription") == "\(name), \(deckName)" }
    }

    nonisolated static func canTarget(_ deck: Int, markedLayouts: [String], visibleWaveCount: Int) -> Bool {
        guard visibleWaveCount == 1 else { return false }
        switch deck {
        case 1, 2: return markedLayouts == ["Two Decks"] || markedLayouts == ["Four Decks"]
        case 3, 4: return markedLayouts == ["Four Decks"]
        default: return false
        }
    }

    func wave() -> AXUIElement? {
        let markedLayouts = items("View").compactMap { item -> String? in
            let title = AXRead.string(item, "AXTitle")
            guard ["One Deck", "Two Decks", "Four Decks"].contains(title),
                  AXRead.string(item, "AXMenuItemMarkChar") == "✓" else { return nil }
            return title
        }
        let waves = controls("Waveform").filter {
            let waveFrame = AXRead.frame($0)
            return waveFrame.height > 45 && frame.contains(waveFrame)
        }
        return Self.canTarget(deck, markedLayouts: markedLayouts, visibleWaveCount: waves.count) ? waves[0] : nil
    }

    func emptyTarget() -> Bool {
        guard focused(), wave() != nil else { return false }
        // The on-screen Play button reports disabled even for a loaded, paused deck.
        // Use the deck-specific menu and the independent live load/transport reading.
        let menu = items(deckName)
        let eject = menu.filter { AXRead.string($0, "AXTitle") == "Eject" }
        let titles = controls("Title"), durations = controls("Duration")
        return menu.first.map { AXRead.string($0, "AXTitle") } == "Play" && eject.count == 1 &&
            AXRead.get(eject[0], "AXEnabled") == false &&
            !titles.isEmpty && titles.allSatisfy { AXRead.get($0, "AXValue") == "" } &&
            !durations.isEmpty && durations.allSatisfy { AXRead.get($0, "AXValue") == "00:00" }
    }
}
