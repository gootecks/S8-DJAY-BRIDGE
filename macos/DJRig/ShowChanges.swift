import Foundation

private struct ShowClaim: Hashable {
    let scope: RigScope
    let match: String
    let control: String

    init(_ binding: RigBinding) {
        scope = binding.scope
        match = binding.match
        control = binding.control
    }

    var label: String {
        "\(scope.rawValue) \(match): \(control)"
    }
}

private struct ShowAssignment {
    let binding: RigBinding
    let source: String

    var claim: ShowClaim {
        ShowClaim(binding)
    }

    var target: String {
        let actions = [binding.native, binding.midi].compactMap { $0 }.joined(separator: " + ")
        let flag = binding.protectedOverride ? " [protected override]" : ""
        return (actions.isEmpty ? "(none)" : actions) + flag
    }

    var line: String {
        "\(claim.label) → \(target) [\(source); \(binding.id)]"
    }

    func hasSameAction(as other: Self) -> Bool {
        binding.native == other.binding.native && binding.midi == other.binding.midi
            && binding.protectedOverride == other.binding.protectedOverride
    }
}

private struct ShowAssignmentHistory {
    private(set) var assignments: [ShowAssignment] = []
    private(set) var overrides: [String] = []
    private var indices: [String: Int] = [:]

    init(_ document: ShowDocument) {
        append(document, path: "")
    }

    private mutating func append(_ document: ShowDocument, path: String) {
        let source = path.isEmpty ? document.name : "\(path) › \(document.name)"
        for base in document.base {
            append(base, path: source)
        }
        for binding in document.bindings {
            let assignment = ShowAssignment(binding: binding, source: source)
            if let index = indices[binding.id] {
                overrides.append("Overridden: \(assignments[index].line) by \(assignment.line)")
                assignments[index] = assignment
            } else {
                indices[binding.id] = assignments.count
                assignments.append(assignment)
            }
        }
    }
}

/// A point-in-time preview. The document still needs to be current and unlocked when applied.
struct ShowPreview {
    let document: ShowDocument
    let problems: [String]
    let openSlots: [String]
    let assignments: [String]
    let changes: [String]

    var canApply: Bool {
        problems.isEmpty && openSlots.isEmpty
    }

    @MainActor
    init(document: ShowDocument, shows: RigShows, unresolvedEquipment: [String] = []) {
        self.document = document
        var seen = Set<String>()
        problems = (document.problems() + shows.conflicts(of: document)).filter { seen.insert($0).inserted }
        let namedSlots = ShowArchive.openSlots(document, known: shows.knownEquipment)
        openSlots = Set(unresolvedEquipment).union(namedSlots).sorted()
        let history = ShowAssignmentHistory(document)
        assignments = history.assignments.map(\.line)
        changes = shows.changes(from: history)
    }
}

extension RigShows {
    /// Compares effective claims to live, independent of their record or generated binding IDs.
    func changes(in document: ShowDocument) -> [String] {
        changes(from: ShowAssignmentHistory(document))
    }

    fileprivate func changes(from history: ShowAssignmentHistory) -> [String] {
        let previous = ShowAssignmentHistory(active)
        let before = Dictionary(grouping: previous.assignments, by: \.claim)
        let after = Dictionary(grouping: history.assignments, by: \.claim)
        let claims = Set(before.keys).union(after.keys).sorted { $0.label < $1.label }
        var lines: [String] = []
        for claim in claims {
            let old = before[claim] ?? []
            let new = after[claim] ?? []
            if old.count > 1 || new.count > 1 {
                lines.append("Ambiguous: \(claim.label) has multiple claims; no single assignment can be compared.")
                continue
            }
            switch (old.first, new.first) {
            case (nil, let current?):
                lines.append("Added: \(current.line)")
            case (let prior?, nil):
                lines.append("Removed: \(prior.line)")
            case let (prior?, current?) where !prior.hasSameAction(as: current):
                lines.append("Changed: \(prior.line) to \(current.line)")
            default:
                break
            }
        }
        return lines + history.overrides
    }
}
