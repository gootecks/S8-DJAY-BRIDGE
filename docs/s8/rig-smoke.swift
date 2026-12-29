import AppKit
import Vision

func fail(_ reason: String) -> Never {
    FileHandle.standardError.write(Data("rig:smoke: \(reason)\n".utf8))
    exit(1)
}

func attribute<T>(_ item: AXUIElement, _ name: String) -> T? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(item, name as CFString, &value) == .success else { return nil }
    return value as? T
}

func application(_ identifiers: [String]) -> NSRunningApplication {
    let apps = NSWorkspace.shared.runningApplications.filter { identifiers.contains($0.bundleIdentifier ?? "") }
    guard apps.count == 1, let app = apps.first else { fail("Open exactly one of \(identifiers).") }
    return app
}

func capture(_ app: NSRunningApplication, title: String, file: URL) throws -> CGImage {
    guard let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]],
          let window = windows.first(where: {
              $0[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier &&
                  $0[kCGWindowName as String] as? String == title && $0[kCGWindowLayer as String] as? Int == 0
          }), let number = window[kCGWindowNumber as String] as? Int
    else {
        fail("Show the \(title) window. Check Screen Recording permission and the build title.")
    }
    let command = Process()
    command.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    command.arguments = ["-x", "-o", "-l", String(number), file.path]
    try command.run()
    command.waitUntilExit()
    guard command.terminationStatus == 0,
          let image = try NSBitmapImageRep(data: Data(contentsOf: file))?.cgImage
    else {
        fail("Cannot capture \(title).")
    }
    return image
}

func deckCrop(_ image: CGImage, region: CGRect) -> CGImage {
    // Crop before recognition: Vision's fast path can misread small headers with regionOfInterest.
    let pixels = VNImageRectForNormalizedRect(region, image.width, image.height)
    guard let crop = image.cropping(to: pixels) else { fail("Cannot crop screenshot for OCR.") }
    // On 1x displays the deck titles can be too small for Vision to detect at all.
    guard crop.width < 1024 else { return crop }
    let width = crop.width * 3
    let height = crop.height * 3
    guard let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else { fail("Cannot allocate deck image for OCR.") }
    context.interpolationQuality = .high
    context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
    guard let result = context.makeImage() else { fail("Cannot scale deck image for OCR.") }
    return result
}

struct OCRLine {
    let text: String
    let bounds: CGRect
}

func readText(_ image: CGImage, region: CGRect) -> [OCRLine] {
    let input = deckCrop(image, region: region)
    let request = VNRecognizeTextRequest()
    // Avoid the accurate model's e5rt initialization failure on macOS 27.
    request.recognitionLevel = .fast
    request.usesLanguageCorrection = false
    do {
        try VNImageRequestHandler(cgImage: input).perform([request])
    } catch {
        fail("Vision OCR failed: \(error). No screenshots saved.")
    }
    return (request.results ?? []).compactMap { observation in
        observation.topCandidates(1).first.map {
            OCRLine(text: $0.string, bounds: observation.boundingBox)
        }
    }
}

func transportState(_ text: String) -> String? {
    let label = text.uppercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    let suffix = " (ESTIMATED)"
    let state = label.hasSuffix(suffix) ? String(label.dropLast(suffix.count)) : label
    for (name, icons) in [
        ("PLAYING", ["▶", "►", "▷", "▸", "▻", "▹", "⏵", ">"]),
        ("PAUSED", ["⏸", "Ⅱ", "II", "I I", "11", "1 1", "LL", "L L", "||", "| |", "‖", "❚❚", "❚ ❚"])
    ] {
        // Require the whole state label. Vision may join the SF Symbol to the word.
        if state == name || icons.contains(where: { state == $0 + name || state == $0 + " " + name }) {
            return name
        }
    }
    return nil
}

let args = CommandLine.arguments
guard args.count == 5 || args.count == 8, !args[3].isEmpty, !args[4].isEmpty,
      args[3].caseInsensitiveCompare(args[4]) != .orderedSame else { fail("Supply two distinct visible titles.") }
let rig = application(["com.gootecks.dj-rig"])
let djay = application(["com.algoriddim.djay-iphone-free", "com.algoriddim.djay-iphone-pro"])
let output = URL(fileURLWithPath: args[2], isDirectory: true)
guard rig.bundleURL?.path == args[1], let bundle = Bundle(path: args[1]),
      let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
      let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
else {
    fail("Launch ~/Applications/DJ Rig.app, not a worktree copy.")
}

let title = "DJ Rig \(version) (\(build))"
let axApp = AXUIElementCreateApplication(rig.processIdentifier)
guard let menu: AXUIElement = attribute(axApp, kAXMenuBarAttribute),
      let items: [AXUIElement] = attribute(menu, kAXChildrenAttribute),
      items.contains(where: { attribute($0, kAXTitleAttribute) == title })
else {
    fail("Expected \(title) in the app menu. Check Accessibility permission.")
}

let window: CGImage
let source: CGImage
do {
    window = try capture(rig, title: title, file: output.appendingPathComponent("dj-rig.png"))
    source = try capture(djay, title: "djay Pro", file: output.appendingPathComponent("djay.png"))
} catch {
    fail("Screen capture failed: \(error). Check Screen Recording permission.")
}

/// Vision can merge the entire footer into one line. Require exact status labels
/// from the captured window, while still reading each track from both screenshots.
func collectLabels(_ element: AXUIElement, into labels: inout [String]) {
    for key in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] {
        if let label: String = attribute(element, key), !label.isEmpty {
            labels.append(label)
        }
    }
    let children: [AXUIElement] = attribute(element, kAXChildrenAttribute) ?? []
    for child in children {
        collectLabels(child, into: &labels)
    }
}

guard let windows: [AXUIElement] = attribute(axApp, kAXWindowsAttribute),
      let monitor = windows.first(where: { attribute($0, kAXTitleAttribute) == title })
else {
    fail("Cannot read the \(title) window through Accessibility.")
}

var labels: [String] = []
collectLabels(monitor, into: &labels)
guard !labels.contains("Expand DJ Rig") else {
    fail("Click Expand DJ Rig in the compact companion, then select Decks and rerun.")
}

guard !labels.contains("Back to live"), labels.contains("Live"), labels.contains("Using bundled djaykit") else {
    fail("Select live Decks with bundled djaykit before rerunning (not an example or replay). Read: \(labels)")
}

for (side, track) in args[3 ... 4].enumerated() {
    let left = Double(side) / 2
    let deck = readText(window, region: CGRect(x: left, y: 0.08, width: 0.5, height: 0.82))
    // With enlarged waveforms, djay moves the track headers below the overview.
    let original = readText(source, region: CGRect(x: left, y: 0, width: 0.5, height: 0.34))
    guard let trackLine = deck.first(where: { $0.text == track }), original.contains(where: { $0.text == track }) else {
        fail("Expected \(track) on side \(side + 1) in both apps. DJ Rig: \(deck.map(\.text)); djay: \(original.map(\.text))")
    }
    if args.count == 8 {
        let expected = args[6 + side]
        // Vision boxes are bottom-up. The transport badge is at the trailing edge
        // above the exact track title, not among the title, artist, or deck metrics.
        let header = deck.filter { $0.bounds.minY >= trackLine.bounds.maxY && $0.bounds.midX > 0.5 }
        let states = Set(header.compactMap { transportState($0.text) })
        guard states == [expected] else {
            fail("\(args[5]): expected \(expected) on side \(side + 1). Header OCR: \(header.map(\.text))")
        }
        print("\(args[5]): \(track) \(expected)")
    }
}

print("\(title): left \(args[3]), right \(args[4]); inspect screenshots before signing off.")
