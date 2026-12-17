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

    func selectionRefusal(_ identity: ProofIdentity) -> RigProtectedLoad.Refusal? {
        selectedIndex = nil
        switch list.read(limit: Int.max) {
        case .notFound: return .focusChanged
        // djay's main list cannot be told apart from another focused table here.
        case .notFocused: return .focusChanged
        case let .snapshot(snapshot):
            if let index = identity.index(in: snapshot.rows) {
                if snapshot.rows[index].selected {
                    selectedIndex = index
                    return nil
                }
            } else if snapshot.rows.contains(where: identity.matches) {
                return .selectionAmbiguous(identity.title)
            }
            return .selectionMismatch(expected: identity.title, actual: snapshot.rows.first(where: \.selected)?.title)
        }
    }

    func recheckSelection(_ identity: ProofIdentity) -> RigProtectedLoad.Refusal? {
        if let selectedIndex, list.readSelection() == selectedIndex {
            return nil
        }
        return .selectionMismatch(expected: identity.title, actual: list.selectedTitle())
    }
}

private final class FocusEpoch {
    var invalid = false
}

@MainActor
final class ProofDjay {
    private typealias AXRead = ProofAX
    private typealias Refusal = RigProtectedLoad.Refusal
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
        else { throw Refusal.focusElsewhere(.otherApp) }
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
              AXRead.string(window, "AXTitle") == "djay Pro" else { throw Refusal.focusElsewhere(.otherWindow) }
        if libraryExpanded(in: window, frame: AXRead.frame(window)) {
            throw Refusal.libraryExpanded
        }
        guard let focused: AXUIElement = AXRead.get(app, "AXFocusedUIElement") else { throw Refusal.focusChanged }
        guard AXRead.string(focused, "AXRole") == "AXTable" else { throw focusRefusal(focused) }
        return try ProofDjay(app: app, pid: front.processIdentifier, window: window, focus: focused, deck: deck)
    }

    private static func focusRefusal(_ element: AXUIElement) -> Refusal {
        let role = AXRead.string(element, "AXRole")
        let label = AXRead.string(element, "AXDescription")
        let subrole = AXRead.string(element, "AXSubrole")
        if role == "AXTextField", subrole == "AXSearchField" || label.hasPrefix("Search") {
            return .focusElsewhere(.search)
        }
        return .focusElsewhere(role == "AXTable" ? .otherList : .otherControl)
    }

    /// The expanded AX window exposes this top-level button (see djay-sidebar-access.md).
    private static func libraryExpanded(in window: AXUIElement, frame: CGRect) -> Bool {
        AXRead.children(window).contains { child in
            let description = AXRead.string(child, "AXDescription")
            guard description == "Collapse Library", AXRead.string(child, "AXRole") == "AXButton" else { return false }
            let button = AXRead.frame(child)
            return !button.isEmpty && frame.contains(button)
        }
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

    func requireFocus(selectionRefusal: RigProtectedLoad.Refusal? = nil) throws {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            throw Refusal.focusElsewhere(.otherApp)
        }
        guard let current: AXUIElement = AXRead.get(app, "AXFocusedWindow"), CFEqual(current, window) else {
            throw Refusal.focusElsewhere(.otherWindow)
        }
        let currentFrame = AXRead.frame(current)
        if Self.libraryExpanded(in: current, frame: currentFrame) {
            throw Refusal.libraryExpanded
        }
        guard let focus: AXUIElement = AXRead.get(app, "AXFocusedUIElement") else { throw Refusal.focusChanged }
        guard CFEqual(focus, initialFocus) else { throw Self.focusRefusal(focus) }
        // AXSelectedRowsChanged also invalidates the epoch. Prefer the row diagnosis when
        // the same table still has focus, without allowing either failure to reach dispatch.
        if let selectionRefusal {
            throw selectionRefusal
        }
        guard !token.invalid, currentFrame == frame else { throw Refusal.focusChanged }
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

    func requireEmptyTarget() throws {
        try requireFocus()
        guard wave() != nil else { throw Refusal.targetUnverified }
        // The on-screen Play button reports disabled even for a loaded, paused deck.
        // Use the deck-specific menu and the independent live load/transport reading.
        let menu = items(deckName)
        let eject = menu.filter { AXRead.string($0, "AXTitle") == "Eject" }
        let titles = controls("Title"), durations = controls("Duration")
        guard menu.first.map({ AXRead.string($0, "AXTitle") }) == "Play", eject.count == 1,
              AXRead.get(eject[0], "AXEnabled") == false,
              !titles.isEmpty, titles.allSatisfy({ AXRead.get($0, "AXValue") == "" }),
              !durations.isEmpty, durations.allSatisfy({ AXRead.get($0, "AXValue") == "00:00" })
        else { throw Refusal.targetNotEmpty }
    }
}
