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
          }), let number = window[kCGWindowNumber as String] as? Int else {
        fail("Show the \(title) window. Check Screen Recording permission and the build title.")
    }
    let command = Process()
    command.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    command.arguments = ["-x", "-o", "-l", String(number), file.path]
    try command.run()
    command.waitUntilExit()
    guard command.terminationStatus == 0,
          let image = NSBitmapImageRep(data: try Data(contentsOf: file))?.cgImage else {
        fail("Cannot capture \(title).")
    }
    return image
}

func readText(_ image: CGImage, region: CGRect) throws -> [String] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    request.regionOfInterest = region
    try VNImageRequestHandler(cgImage: image).perform([request])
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
      let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String else {
    fail("Launch ~/Applications/DJ Rig.app, not a worktree copy.")
}
let title = "DJ Rig \(version) (\(build))"
let axApp = AXUIElementCreateApplication(rig.processIdentifier)
guard let menu: AXUIElement = attribute(axApp, kAXMenuBarAttribute),
      let items: [AXUIElement] = attribute(menu, kAXChildrenAttribute),
      items.contains(where: { attribute($0, kAXTitleAttribute) == title }) else {
    fail("Expected \(title) in the app menu. Check Accessibility permission.")
}
let window = try capture(rig, title: title, file: output.appendingPathComponent("dj-rig.png"))
let source = try capture(djay, title: "djay Pro", file: output.appendingPathComponent("djay.png"))
let labels = try readText(window, region: CGRect(x: 0, y: 0, width: 1, height: 1))
guard labels.contains("Live"), labels.contains(where: { $0.contains("Using bundled djaykit") }),
      !labels.contains(where: { $0.contains("Choose service") || $0.contains("not configured") || $0.contains("Back to live") }) else {
    fail("Expected live deck data from bundled djaykit without setup prompts. Read: \(labels)")
}
for (side, track) in args[3...4].enumerated() {
    let x = Double(side) / 2
    let deck = try readText(window, region: CGRect(x: x, y: 0.08, width: 0.5, height: 0.56))
    // With enlarged waveforms, djay moves the track headers below the overview.
    let original = try readText(source, region: CGRect(x: x, y: 0.66, width: 0.5, height: 0.34))
    guard deck.contains(track), original.contains(track) else {
        fail("Expected \(track) on side \(side + 1) in both apps. DJ Rig: \(deck); djay: \(original)")
    }
    if args.count == 8 {
        let expected = args[6 + side]
        guard deck.contains(where: { $0 == expected || $0.hasPrefix(expected + " (") }) else {
            fail("\(args[5]): expected \(expected) on side \(side + 1). DJ Rig: \(deck)")
        }
        print("\(args[5]): \(track) \(expected)")
    }
}
print("\(title): left \(args[3]), right \(args[4]); inspect screenshots before signing off.")
