import AppKit
import ApplicationServices

// Software-only djay vs S8Preview comparison. Driven by djay-compare.sh; see its usage text.
// Arguments: <S8Preview> <stage dir> <command> [options]. Runs from the repository root.

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ text: String) {
        description = text
    }
}

func die(_ message: String) -> Never {
    FileHandle.standardError.write(Data("djay-compare: \(message)\n".utf8))
    exit(1)
}

var reportLines: [String] = []
func say(_ line: String) {
    print(line)
    reportLines.append(line)
}

// MARK: Arguments

let valued: Set<String> = [
    "decks", "old-preview", "layout", "restore-layout", "base", "cue-number", "menu", "title", "artist"
]
var values: [String: [String]] = [:]
let argv = CommandLine.arguments
guard argv.count >= 4 else { die("usage: djay-compare.swift PREVIEW STAGE COMMAND [options]") }
let preview = argv[1]
let stage = URL(fileURLWithPath: argv[2], isDirectory: true)
let command = argv[3]
var rest = Array(argv.dropFirst(4))
while !rest.isEmpty {
    let arg = rest.removeFirst()
    guard arg.hasPrefix("--") else { die("unexpected argument \(arg)") }
    let key = String(arg.dropFirst(2))
    if valued.contains(key), !rest.isEmpty {
        values[key, default: []].append(rest.removeFirst())
    } else {
        die("unknown or incomplete option \(arg)")
    }
}

func option(_ key: String) -> String? {
    values[key]?.last
}

func integer(_ key: String, in range: ClosedRange<Int>) -> Int? {
    guard let text = option(key) else { return nil }
    guard let number = Int(text), range.contains(number) else { die("--\(key) must be \(range)") }
    return number
}

let sidebarFixture = "docs/s8/fixtures/sidebar/info.json"
let defaultCueColors = [
    1: "#CC0000", 2: "#CC8800", 3: "#0000CC", 4: "#CCCC00", 5: "#00CC00", 6: "#CC00CC", 7: "#00CCCC", 8: "#8800CC"
]

// MARK: Processes

@discardableResult
func run(_ path: String, _ arguments: [String], timeout: TimeInterval = 40) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    // Output goes to a file: no pipe to fill and no reader thread.
    let log = FileManager.default.temporaryDirectory.appendingPathComponent("djay-compare-\(UUID().uuidString).log")
    FileManager.default.createFile(atPath: log.path, contents: nil)
    defer { try? FileManager.default.removeItem(at: log) }
    let handle = try FileHandle(forWritingTo: log)
    defer { try? handle.close() }
    process.standardOutput = handle
    process.standardError = handle
    try process.run()
    let deadline = Date().addingTimeInterval(timeout)
    while process.isRunning, Date() < deadline {
        Thread.sleep(forTimeInterval: 0.05)
    }
    if process.isRunning {
        process.terminate()
        throw Failure("\(path) timed out after \(Int(timeout)) s")
    }
    let text = String(decoding: (try? Data(contentsOf: log)) ?? Data(), as: UTF8.self)
    guard process.terminationStatus == 0 else { throw Failure("\(path) exited \(process.terminationStatus): \(text)") }
    return text
}

// MARK: Accessibility

func ax(_ element: AXUIElement, _ name: String) -> AnyObject? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

func text(_ element: AXUIElement, _ name: String) -> String {
    ax(element, name) as? String ?? ""
}

func kids(_ element: AXUIElement) -> [AXUIElement] {
    ax(element, "AXChildren") as? [AXUIElement] ?? []
}

/// An attribute value that is really an AXUIElement (type checked, no forced cast).
func axElement(_ element: AXUIElement, _ name: String) -> AXUIElement? {
    guard let value = ax(element, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return unsafeBitCast(value, to: AXUIElement.self)
}

func enabled(_ element: AXUIElement) -> Bool {
    (ax(element, "AXEnabled") as? NSNumber)?.boolValue ?? true
}

func press(_ element: AXUIElement) -> Bool {
    AXUIElementPerformAction(element, "AXPress" as CFString) == .success
}

func requireAccessibility() {
    guard AXIsProcessTrusted() else {
        die("Grant Accessibility permission to this terminal (System Settings > Privacy & Security).")
    }
}

let djayBundles = ["com.algoriddim.djay-iphone-pro", "com.algoriddim.djay-iphone-free"]

func djay() -> (app: NSRunningApplication, element: AXUIElement) {
    let apps = NSWorkspace.shared.runningApplications.filter { djayBundles.contains($0.bundleIdentifier ?? "") }
    guard apps.count == 1, let app = apps.first else { die("Open exactly one djay (\(djayBundles)).") }
    let element = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(element, 3)
    return (app, element)
}

func menuEntry(_ app: AXUIElement, menu: String, path: [String]) -> AXUIElement? {
    guard let bar = axElement(app, "AXMenuBar") else { return nil }
    let tops = kids(bar).filter { text($0, "AXTitle") == menu }
    guard tops.count == 1 else { return nil }
    var parent = tops[0]
    for title in path {
        let items = kids(parent).flatMap(kids).filter { text($0, "AXTitle") == title }
        guard items.count == 1 else { return nil }
        parent = items[0]
    }
    return parent
}

func menuItem(_ app: AXUIElement, menu: String, _ title: String) -> AXUIElement? {
    guard let item = menuEntry(app, menu: menu, path: [title]), enabled(item) else { return nil }
    return item
}

func checked(_ item: AXUIElement) -> Bool {
    !text(item, "AXMenuItemMarkChar").isEmpty
}

/// Only these djay layouts are ever pressed, from View, for both the switch and the restore.
let layoutTitles = ["One Deck", "Two Decks", "Four Decks"]

func layoutItem(_ app: AXUIElement, _ title: String) -> AXUIElement? {
    layoutTitles.contains(title) ? menuItem(app, menu: "View", title) : nil
}

/// Press View > title unless already checked, then wait (bounded) until djay shows it checked.
func selectLayout(_ app: AXUIElement, _ title: String) throws {
    guard let item = layoutItem(app, title) else {
        throw Failure("Unsupported: View > \(title) is not a unique enabled menu item. Run the menus command.")
    }
    if !checked(item), !press(item) { throw Failure("Pressing View > \(title) failed") }
    let deadline = Date().addingTimeInterval(4)
    while Date() < deadline {
        if let now = layoutItem(app, title), checked(now) { return }
        Thread.sleep(forTimeInterval: 0.1)
    }
    throw Failure("View > \(title) did not become checked within 4 s")
}

// MARK: Deck reads, window capture, pictures

struct DeckRead {
    let deck: Int
    let png: URL
    let json: [String: Any]
    var title: String? {
        json["title"] as? String
    }

    var artist: String? {
        json["artist"] as? String
    }

    var cues: [[String: Any]] {
        json["cues"] as? [[String: Any]] ?? []
    }

    var summary: String {
        let cueText = cues.map { "\(($0["time"] as? Double) ?? -1)s \($0["color"] as? String ?? "no colour")" }
        return "deck \(deck): \(title ?? "no track") / \(artist ?? "-"); notice: \(json["notice"] as? String ?? "none"); "
            + "playing: \(json["playing"] as? Bool ?? false); cues: \(cueText.isEmpty ? "none" : cueText.joined(separator: ", "))"
    }

    var identity: NSDictionary {
        var projected: [String: Any] = [:]
        for key in ["title", "artist", "duration", "cues", "notice"] {
            projected[key] = json[key]
        }
        return projected.compactMapValues { $0 } as NSDictionary
    }
}

/// S8Preview --deck N: read-only Accessibility poll, file-only render (no window, no device).
func readDeck(_ binary: String, _ deck: Int, into directory: URL) throws -> DeckRead {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try run(binary, [sidebarFixture, "--no-window", "--png", directory.path, "--deck", String(deck)])
    return try loadDeck(deck, directory)
}

func loadDeck(_ deck: Int, _ directory: URL) throws -> DeckRead {
    let png = directory.appendingPathComponent("deck-\(deck).png")
    let file = directory.appendingPathComponent("deck-\(deck).json")
    guard FileManager.default.fileExists(atPath: png.path), let data = try? Data(contentsOf: file),
          let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    else {
        throw Failure("S8Preview wrote no deck \(deck) picture in \(directory.path)")
    }
    // The positional sidebar fixture also dumps its own panels; keep only the deck files.
    for name in (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        where !name.hasPrefix("deck-")
    {
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
    }
    return DeckRead(deck: deck, png: png, json: json)
}

func image(_ url: URL) throws -> CGImage {
    guard let rep = try NSBitmapImageRep(data: Data(contentsOf: url)), let cg = rep.cgImage else {
        throw Failure("cannot decode \(url.path)")
    }
    return cg
}

func captureWindow(pid: pid_t, to file: URL) throws -> CGImage {
    let list = (CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]) ?? []
    func area(_ window: [String: Any]) -> CGFloat {
        guard let bounds = window[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds) else { return 0 }
        return rect.width * rect.height
    }
    let candidates = list.filter {
        $0[kCGWindowOwnerPID as String] as? pid_t == pid && $0[kCGWindowLayer as String] as? Int == 0
    }
    guard let window = candidates.max(by: { area($0) < area($1) }),
          let number = window[kCGWindowNumber as String] as? Int
    else {
        throw Failure("No djay window on this Space. This tool never activates djay or switches Spaces; "
            + "bring djay to this Space and check Screen Recording permission.")
    }
    try run("/usr/sbin/screencapture", ["-x", "-o", "-l", String(number), file.path])
    return try image(file)
}

func compose(heading: String, djay: CGImage?, cells: [(label: String, picture: CGImage)]) throws -> Data {
    let width = 1440, pad = 16, headHeight = 30, labelHeight = 22
    let columns = max(1, min(cells.count, 2))
    let cellWidth = (width - pad * (columns + 1)) / columns
    let panelWidth = min(cellWidth, (cells.first?.picture.width ?? 480) * 2)
    let panelHeight = panelWidth * (cells.first?.picture.height ?? 272) / (cells.first?.picture.width ?? 480)
    let djayHeight = djay.map { (width - pad * 2) * $0.height / $0.width } ?? 0
    let rows = (cells.count + columns - 1) / columns
    let height = pad + headHeight + (djay == nil ? 0 : djayHeight + pad) + rows * (labelHeight + panelHeight + pad)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: rep) else { throw Failure("cannot create composite") }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    NSColor(calibratedWhite: 0.13, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()
    func label(_ string: String, x: Int, top: Int, size: CGFloat) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: NSColor.white
        ]
        (string as NSString).draw(at: NSPoint(x: x, y: height - top - Int(size) - 4), withAttributes: attributes)
    }
    func place(_ picture: CGImage, x: Int, top: Int, width: Int, height pictureHeight: Int, sharp: Bool) {
        context.imageInterpolation = sharp ? .none : .high
        NSImage(cgImage: picture, size: NSSize(width: width, height: pictureHeight)).draw(
            in: NSRect(x: x, y: height - top - pictureHeight, width: width, height: pictureHeight),
            from: .zero, operation: .sourceOver, fraction: 1
        )
    }
    label(heading, x: pad, top: pad, size: 16)
    var top = pad + headHeight
    if let djay {
        place(djay, x: pad, top: top, width: width - pad * 2, height: djayHeight, sharp: false)
        top += djayHeight + pad
    }
    for (index, cell) in cells.enumerated() {
        let x = pad + (index % columns) * (cellWidth + pad)
        let y = top + (index / columns) * (labelHeight + panelHeight + pad)
        label(cell.label, x: x, top: y, size: 13)
        place(cell.picture, x: x, top: y + labelHeight, width: panelWidth, height: panelHeight, sharp: true)
    }
    NSGraphicsContext.restoreGraphicsState()
    guard let data = rep.representation(using: .png, properties: [:]) else { throw Failure("cannot encode PNG") }
    return data
}

func write(_ data: Data, _ name: String, in directory: URL) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try data.write(to: directory.appendingPathComponent(name))
}

// MARK: capture

@discardableResult
func capturePass(label: String, decks: [Int], app: (app: NSRunningApplication, element: AXUIElement)) throws -> [DeckRead] {
    let directory = stage.appendingPathComponent(label, isDirectory: true)
    let oldBinary = option("old-preview")
    var current: [DeckRead] = []
    var older: [DeckRead] = []
    for deck in decks {
        try current.append(readDeck(preview, deck, into: directory.appendingPathComponent("current-deck\(deck)")))
        if let oldBinary {
            try older.append(readDeck(oldBinary, deck, into: directory.appendingPathComponent("old-deck\(deck)")))
        }
    }
    let window = try captureWindow(pid: app.app.processIdentifier, to: directory.appendingPathComponent("djay.png"))
    // Guard: the track and its cues must be the same after the window picture as before it.
    for read in current {
        let again = try readDeck(preview, read.deck, into: directory.appendingPathComponent("recheck-deck\(read.deck)"))
        guard again.identity.isEqual(to: read.identity) else {
            throw Failure("Deck \(read.deck) changed while capturing (\(read.summary) vs \(again.summary)); nothing kept.")
        }
        try? FileManager.default.removeItem(at: directory.appendingPathComponent("recheck-deck\(read.deck)"))
    }
    for (index, read) in current.enumerated() {
        say("[\(label)] current \(read.summary)")
        var cells = try [(label: "current S8Preview, deck \(read.deck)", picture: image(read.png))]
        if let oldBinary {
            let before = older[index]
            say("[\(label)] old     \(before.summary)")
            guard before.title == read.title, before.artist == read.artist,
                  before.json["duration"] as? Double == read.json["duration"] as? Double
            else {
                throw Failure("The old binary read a different track on deck \(read.deck); comparison would be invalid.")
            }
            try cells.append((label: "old S8Preview (\(URL(fileURLWithPath: oldBinary).lastPathComponent)), deck \(read.deck)", picture: image(before.png)))
            // Only cues at the same time are compared; any other cue is reported, never paired by position.
            var compared = 0, differing = 0
            for cue in read.cues {
                guard let time = cue["time"] as? Double,
                      let match = before.cues.first(where: { abs(($0["time"] as? Double ?? -1) - time) < 0.001 })
                else { continue }
                compared += 1
                if match["color"] as? String != cue["color"] as? String { differing += 1 }
            }
            say("[\(label)] deck \(read.deck): \(compared) time-aligned cues compared, \(differing) colours differ "
                + "(current \(read.cues.count) cues, old \(before.cues.count))")
        }
        let heading = "\(label) - deck \(read.deck) - \(read.title ?? "no track")"
        try write(compose(heading: heading, djay: window, cells: cells), "pair-\(label)-deck\(read.deck).png", in: stage)
    }
    return current
}

func runCapture() throws {
    requireAccessibility()
    let decks = (option("decks") ?? "1,2").split(separator: ",").map { Int($0) ?? 0 }
    guard !decks.isEmpty, decks.allSatisfy({ (1 ... 4).contains($0) }), Set(decks).count == decks.count else {
        die("--decks takes distinct deck numbers 1-4, for example 1,2")
    }
    let app = djay()
    let layouts = values["layout"] ?? []
    guard !layouts.isEmpty else {
        try capturePass(label: "current", decks: decks, app: app)
        return
    }
    for title in layouts + [option("restore-layout")].compactMap({ $0 }) where !layoutTitles.contains(title) {
        die("Only \(layoutTitles) are accepted for --layout and --restore-layout, not \"\(title)\"")
    }
    let active = layoutTitles.first { layoutItem(app.element, $0).map(checked) == true }
    guard let restore = option("restore-layout") ?? active else {
        throw Failure("No checked layout under View and no --restore-layout; nothing was changed.")
    }
    guard layoutItem(app.element, restore) != nil else {
        throw Failure("Unsupported: View > \(restore) is not available for restoring; nothing was changed.")
    }
    try captureLayouts(layouts, decks: decks, app: app, restore: restore)
}

func captureLayouts(
    _ layouts: [String], decks: [Int], app: (app: NSRunningApplication, element: AXUIElement), restore: String,
    validate: ((String, [DeckRead]) throws -> Void)? = nil
) throws {
    var failure: Error?
    for (index, title) in layouts.enumerated() where failure == nil {
        do {
            try selectLayout(app.element, title)
            let label = String(format: "layout%02d-%@", index + 1, slug(title))
            let reads = try capturePass(label: label, decks: decks, app: app)
            try validate?(title, reads)
        } catch {
            failure = error
        }
    }
    do {
        try selectLayout(app.element, restore)
        say("Layout restored to View > \(restore) and confirmed checked.")
    } catch {
        throw Failure("RESTORE FAILED, set djay's layout back to \(restore) yourself: \(error)")
    }
    if let failure { throw failure }
}

func slug(_ value: String) -> String {
    String(value.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" })
}

// MARK: Test-library steps

func pausedDeckTwo(_ app: AXUIElement) -> Bool {
    layoutItem(app, "Two Decks").map(checked) == true && menuItem(app, menu: "Deck 2", "Play") != nil
}

// In djay 6's cue grid, occupied buttons share their row with a label. Empty
// pads span the full row. Ignore zero-size copies, and require the entire grid
// to agree with the saved count before pressing any pad.
func emptyPad(_ app: AXUIElement, saved: Int) throws -> (Int, AXUIElement) {
    let windows = (ax(app, "AXWindows") as? [AXUIElement] ?? []).filter { text($0, "AXTitle") == "djay Pro" }
    guard windows.count == 1, let window = windows.first else { throw Failure("No unique djay Pro window.") }
    var pads: [Int: (AXUIElement, CGFloat)] = [:]
    for button in kids(window).flatMap(kids) where text(button, "AXRole") == "AXButton" {
        let label = text(button, "AXDescription")
        guard label.hasPrefix("Cue "), let number = Int(label.dropFirst(4).prefix(1)), (1 ... 8).contains(number),
              label == "Cue \(number), Deck 2", let raw = ax(button, "AXSize"),
              CFGetTypeID(raw) == AXValueGetTypeID() else { continue }
        var size = CGSize.zero
        guard AXValueGetValue(unsafeBitCast(raw, to: AXValue.self), .cgSize, &size),
              size.width > 0, size.height > 0 else { continue }
        guard pads[number] == nil else { throw Failure("Ambiguous cue grid.") }
        pads[number] = (button, size.height)
    }
    guard pads.count == 8, saved < 8, let tallest = pads.values.map(\.1).max() else {
        throw Failure("Show the eight cue pads on deck 2 and choose a track with an empty slot.")
    }
    let empty = pads.filter { $0.value.1 >= tallest * 0.95 }
    guard empty.count + saved == 8, pads.values.allSatisfy({ $0.1 >= tallest * 0.95 || $0.1 <= tallest * 0.55 }),
          let first = empty.keys.min(), let pad = empty[first] else {
        throw Failure("Visible cue grid disagrees with saved cues. No cue pressed.")
    }
    return (first, pad.0)
}

func expectTrack(_ read: DeckRead, title: String, artist: String, addingTo prior: DeckRead?) -> Bool {
    guard read.title == title, read.artist == artist, read.json["playing"] as? Bool == false,
          (read.json["duration"] as? Double ?? 0) > 0, read.json["cues"] is [[String: Any]] else { return false }
    guard let prior else { return true }
    let saved = read.cues as NSArray
    return saved.count == prior.cues.count + 1 && prior.cues.allSatisfy { saved.contains($0 as NSDictionary) }
}

// Poll the saved library state, never replay the command on a timeout.
func waitForTrack(title: String, artist: String, addingTo prior: DeckRead? = nil) throws {
    let deadline = Date().addingTimeInterval(20)
    let poll = stage.appendingPathComponent("poll")
    repeat {
        let read = try readDeck(preview, 2, into: poll)
        try FileManager.default.removeItem(at: poll)
        if expectTrack(read, title: title, artist: artist, addingTo: prior) { return }
    } while Date() < deadline
    throw Failure("Expected paused deck 2: \(title) / \(artist). Inspect the track and cues before retrying.")
}

func runSteps() throws {
    guard Set(values.keys) == ["title", "artist"], values["title"]?.count == 1, values["artist"]?.count == 1,
          let title = option("title"), !title.isEmpty, let artist = option("artist"), !artist.isEmpty else {
        throw Failure("steps requires --title TITLE --artist ARTIST for a test track with an empty pad.")
    }
    requireAccessibility()
    let app = djay()
    guard CGPreflightScreenCaptureAccess(), layoutItem(app.element, "Two Decks").map(checked) == true,
          layoutItem(app.element, "One Deck") != nil else {
        throw Failure("Grant Screen Recording and start in Two Decks with One Deck available.")
    }
    let initial = try capturePass(label: "before", decks: [1, 2], app: app)
    guard let before = initial.last, before.title != nil, before.title != title,
          before.json["playing"] as? Bool == false else {
        throw Failure("Start with a different paused track on deck 2.")
    }
    guard pausedDeckTwo(app.element), let next = menuItem(app.element, menu: "Deck 2", "Load Next Track"),
          press(next) else { throw Failure("Cannot load next track on paused deck 2.") }
    try waitForTrack(title: title, artist: artist)
    let loaded = try capturePass(label: "loaded", decks: [2], app: app)
    guard let second = loaded.first, expectTrack(second, title: title, artist: artist, addingTo: nil) else {
        throw Failure("Cannot confirm the expected recording. No cue command sent.")
    }
    let (number, pad) = try emptyPad(app.element, saved: second.cues.count)
    guard pausedDeckTwo(app.element), press(pad) else { throw Failure("Cannot press cue \(number) on deck 2.") }
    say("Pressed empty pad \(number) on deck 2, previously \(second.cues.count) cues.")
    try waitForTrack(title: title, artist: artist, addingTo: second)
    try captureLayouts(["Two Decks", "One Deck", "Two Decks"], decks: [1, 2], app: app, restore: "Two Decks") { layout, reads in
        guard layout == "Two Decks" else { return }
        guard let read = reads.last, expectTrack(read, title: title, artist: artist, addingTo: second) else {
            throw Failure("Expected track or cue missing in Two Decks. Inspect deck 2.")
        }
    }
    say("Deck 2 and saved cue \(number) left in place. Inspect the window and panel pairs.")
}

// MARK: fixture

func runFixture() throws {
    let cue = integer("cue-number", in: 1 ... 8) ?? 7
    let base = option("base") ?? "docs/s8/fixtures/panel-views/decks/10-deck.json"
    guard var snapshot = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: base))) as? [String: Any] else {
        throw Failure("\(base) is not a deck snapshot")
    }
    let time = ((snapshot["duration"] as? Double) ?? 180) * 0.4
    let variants: [(name: String, label: String, cue: [String: Any])] = [
        ("uncoloured", "number-only cue as the old parser yields it (no colour)", ["time": time]),
        ("resolved", "same cue as the current parser yields it (default colour)",
         ["time": time, "color": defaultCueColors[cue] ?? ""])
    ]
    var binaries = [("current", preview)]
    if let old = option("old-preview") {
        binaries.append(("old", old))
    }
    var cells: [(label: String, picture: CGImage)] = []
    var rendered: [String: Data] = [:]
    for variant in variants {
        snapshot["cues"] = [variant.cue]
        let file = stage.appendingPathComponent("data/cue\(cue)-\(variant.name).json")
        try write(JSONSerialization.data(withJSONObject: snapshot, options: [.prettyPrinted, .sortedKeys]), file.lastPathComponent, in: file.deletingLastPathComponent())
        for (name, binary) in binaries {
            let directory = stage.appendingPathComponent("render/\(name)-\(variant.name)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try run(binary, [sidebarFixture, "--no-window", "--png", directory.path, "--deck-snapshot", file.path])
            let read = try loadDeck(snapshot["deck"] as? Int ?? 1, directory)
            rendered["\(name)-\(variant.name)"] = try Data(contentsOf: read.png)
            try cells.append((label: "\(name) binary: \(variant.label)", picture: image(read.png)))
        }
    }
    try write(compose(heading: "cue \(cue) fixture: \(base)", djay: nil, cells: cells), "pair-fixture-cue\(cue).png", in: stage)
    for variant in variants where binaries.count == 2 {
        let same = rendered["current-\(variant.name)"] == rendered["old-\(variant.name)"]
        say("\(variant.name): old and current panel pixels \(same ? "identical" : "DIFFER")")
    }
    say("Note: #103 changed DjayLibrary cue parsing only. A raw snapshot already carries its colour, so the")
    say("same input renders identically in an old and a current S8Preview. The fixture pair shows the data each")
    say("parser produces. Use `capture --old-preview OLD` on a live deck whose cue \(cue) has no stored colour to")
    say("exercise the parsers themselves.")
}

// MARK: menus (read-only)

func runMenus() throws {
    requireAccessibility()
    let app = djay()
    let name = option("menu") ?? "View"
    guard let bar = axElement(app.element, "AXMenuBar"),
          let top = kids(bar).first(where: { text($0, "AXTitle") == name })
    else {
        throw Failure("No menu named \(name)")
    }
    func list(_ item: AXUIElement, _ indent: String) {
        for entry in kids(item).flatMap(kids) {
            let title = text(entry, "AXTitle")
            guard !title.isEmpty else { continue }
            print("\(indent)\(checked(entry) ? "[x]" : "[ ]") \(title)\(enabled(entry) ? "" : " (disabled)")")
            list(entry, indent + "    ")
        }
    }
    print(name)
    list(top, "    ")
}

// MARK: main

do {
    switch command {
    case "capture": try runCapture()
    case "steps": try runSteps()
    case "fixture": try runFixture()
    case "menus": try runMenus()
    default: die("unknown command \(command)")
    }
    if ["capture", "fixture", "steps"].contains(command) {
        try write(Data((reportLines.joined(separator: "\n") + "\n").utf8), "report.txt", in: stage)
    }
} catch {
    die("\(error)")
}
