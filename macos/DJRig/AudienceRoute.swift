import Foundation

enum AudienceRoute: Int, Sendable {
    case through = 0, left, right

    private static let domain = AudienceDjayAudio.preferences.deletingPathExtension().path
    private static let curve = "DJMasterCrossfadeStyle"
    private static let assignments = (1 ... 4).map { "DJCrossfadeAssignment\($0)" }
    private static let keys = [curve] + assignments

    /// Sample once per audience frame, not per deck. The plist on disk can lag behind djay.
    static func read() async -> [Int: Self] {
        let app = domain as CFString
        guard CFPreferencesAppSynchronize(app),
              let values = CFPreferencesCopyMultiple(
                  keys as CFArray, app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost
              ) as? [String: Any] else { return [:] }
        return decode(values)
    }

    static func decode(_ values: [String: Any]) -> [Int: Self] {
        func integer(_ key: String) -> Int? {
            guard let number = values[key] as? NSNumber,
                  CFGetTypeID(number) == CFNumberGetTypeID() else { return nil }
            return Int(number.stringValue)
        }
        guard integer(curve) == 1 else { return [:] }
        var routes: [Int: Self] = [:]
        for (index, key) in assignments.enumerated() {
            routes[index + 1] = integer(key).flatMap(Self.init(rawValue:))
        }
        return routes
    }
}
