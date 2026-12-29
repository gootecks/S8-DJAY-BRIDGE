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

func readText(_ image: CGImage, region: CGRect? = nil) -> [String] {
    // Crop before recognition: Vision's fast path can misread small headers with regionOfInterest.
    // Regions are fractions of the screenshot measured from the top left.
    let input: CGImage
    if let region {
        let pixels = VNImageRectForNormalizedRect(region, image.width, image.height)
        guard let crop = image.cropping(to: pixels) else { fail("Cannot crop screenshot for OCR.") }
        input = crop
    } else {
        input = image
    }
    let request = VNRecognizeTextRequest()
    // Avoid the accurate model's e5rt initialization failure on macOS 27.
    request.recognitionLevel = .fast
    request.usesLanguageCorrection = false
    do {
        try VNImageRequestHandler(cgImage: input).perform([request])
    } catch {
        fail("Vision OCR failed: \(error). No screenshots saved.")
    }
    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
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

let labels = readText(window)
let needsSetup = labels.contains {
    $0.contains("Choose service") || $0.contains("not configured") || $0.contains("Back to live")
}

guard labels.contains("Live"), labels.contains(where: { $0.contains("Using bundled djaykit") }), !needsSetup else {
    fail("Expected live deck data from bundled djaykit without setup prompts. Read: \(labels)")
}

for (side, track) in args[3 ... 4].enumerated() {
    let left = Double(side) / 2
    // The monitor places transport above the track, immediately below the toolbar.
    let deck = readText(window, region: CGRect(x: left, y: 0.08, width: 0.5, height: 0.82))
    // With enlarged waveforms, djay moves the track headers below the overview.
    let original = readText(source, region: CGRect(x: left, y: 0, width: 0.5, height: 0.34))
    guard deck.contains(track), original.contains(track) else {
        fail("Expected \(track) on side \(side + 1) in both apps. DJ Rig: \(deck); djay: \(original)")
    }
    if args.count == 8 {
        let expected = args[6 + side]
        guard deck.contains(where: {
            let state = $0.uppercased()
            return state == expected || state.hasPrefix(expected + " (")
        }) else {
            fail("\(args[5]): expected \(expected) on side \(side + 1). DJ Rig: \(deck)")
        }
        print("\(args[5]): \(track) \(expected)")
    }
}

print("\(title): left \(args[3]), right \(args[4]); inspect screenshots before signing off.")
