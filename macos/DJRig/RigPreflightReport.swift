import Foundation

/// MIDI input roles. The S8 is a show role fed by native input from Rust, never a MIDI input here.
enum RigEndpointRole: String, Codable, CaseIterable, Identifiable {
    case launchpad, daw

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .launchpad: "Launchpad (optional)"
        case .daw: "DAW / MIDI input"
        }
    }

    var prompt: String {
        switch self {
        case .launchpad: "Press any pad"
        case .daw: "Send a note or move a control"
        }
    }
}

/// An endpoint the user picked. The unique ID is tried first; the name covers an ID change after
/// re-plugging, but only when it identifies exactly one candidate (see `RigPreflightMonitor`).
struct RigEndpointSelection: Codable, Equatable {
    var id: Int32
    var name: String
}

enum RigEndpointState: Equatable {
    case unselected
    /// Selected, but absent, offline or reserved for the primary controller path.
    case disconnected
    /// Connected; nothing heard yet and the probe window is still open.
    case listening
    /// Connected, but nothing arrived within the probe window.
    case silent
    case live
}

enum RigServiceState: Equatable {
    case unknown, live, down, stale
}

enum RigPreflightStatus: Equatable {
    case ready, pending, warning, skipped
}

struct RigPreflightItem: Identifiable, Equatable {
    let id: String
    let title: String
    let status: RigPreflightStatus
    let detail: String
    let guidance: String?
}

enum RigPreflightLevel: Equatable {
    case ready, checking, partial, down

    var summary: String {
        switch self {
        case .ready: "Ready"
        case .checking: "Checking inputs"
        case .partial: "Partly working"
        case .down: "Nothing responding"
        }
    }
}

struct RigPreflightSettings: Codable, Equatable {
    var selections: [String: RigEndpointSelection] = [:]
    var lastWorking: [String: RigEndpointSelection] = [:]
}

/// Local JSON in Application Support. Contains endpoint names only.
struct RigPreflightStore {
    let url: URL

    static var standard: RigPreflightStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return RigPreflightStore(url: base.appendingPathComponent("DJ Rig/preflight.json"))
    }

    func load() -> RigPreflightSettings {
        guard let data = try? Data(contentsOf: url),
              let settings = try? JSONDecoder().decode(RigPreflightSettings.self, from: data)
        else { return RigPreflightSettings() }
        return settings
    }

    func save(_ settings: RigPreflightSettings) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(settings).write(to: url, options: .atomic)
    }
}

enum RigPreflightReport {
    static func endpointItem(
        role: RigEndpointRole, selection: RigEndpointSelection?, state: RigEndpointState,
        returned: Bool, lastWorking: RigEndpointSelection?
    ) -> RigPreflightItem {
        let name = selection?.name ?? ""
        let known = lastWorking.map { " Last working: \($0.name)." } ?? ""
        let make = { (status: RigPreflightStatus, detail: String, guidance: String?) in
            RigPreflightItem(
                id: role.rawValue, title: role.title, status: status, detail: detail, guidance: guidance
            )
        }
        switch state {
        case .unselected:
            return make(.skipped, "Not selected.", nil)
        case .disconnected:
            return make(
                .warning, "\(name) is not available.",
                "Reconnect it or choose another input. Existing assignments are kept.\(known)"
            )
        case .listening:
            let prefix = returned ? "\(name) is back. " : "\(name) is connected. "
            return make(.pending, prefix + "\(role.prompt) to confirm it.", nil)
        case .silent:
            return make(
                .warning, "\(name) is present but sent nothing.",
                "Check the cable or hub, its mode, and that no other app holds it. "
                    + "Then \(role.prompt.lowercased())."
            )
        case .live:
            return make(.ready, "\(name) is sending input.", nil)
        }
    }

    static func serviceItem(_ state: RigServiceState) -> RigPreflightItem {
        func make(_ status: RigPreflightStatus, _ detail: String, _ guidance: String? = nil) -> RigPreflightItem {
            RigPreflightItem(
                id: "service", title: "djaykit service", status: status, detail: detail, guidance: guidance
            )
        }
        switch state {
        case .unknown:
            return make(.pending, "Waiting for deck data.")
        case .live:
            return make(.ready, "Fresh deck data.")
        case .down:
            return make(
                .warning, "No fresh deck data.",
                "Set djay's OSC to 127.0.0.1:10000, then stop and start OSC. Controls keep working."
            )
        case .stale:
            return make(
                .warning, "Deck data stopped updating.",
                "Check that djay is running and OSC is on. Controls keep working."
            )
        }
    }

    static func level(of items: [RigPreflightItem]) -> RigPreflightLevel {
        let checked = items.filter { $0.status != .skipped }
        let warnings = checked.filter { $0.status == .warning }.count
        if warnings > 0 {
            return warnings == checked.count ? .down : .partial
        }
        return checked.contains { $0.status == .pending } ? .checking : .ready
    }
}
