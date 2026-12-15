import Foundation

/// Search, sort and filter chosen for one source. Each source keeps its own.
struct BrowserParams: Equatable {
    var query = ""
    var sort: BrowserSort = .source
    var descending = false
    var filter = BrowserFilter()

    var isNarrowed: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || filter.isActive
    }
}

enum BrowserBPMLimit: Hashable {
    case minimum, maximum

    var option: WritableKeyPath<BrowserParams, Double?> {
        switch self {
        case .minimum: \.filter.bpmMin
        case .maximum: \.filter.bpmMax
        }
    }

    func text(in params: BrowserParams) -> String {
        guard let value = params[keyPath: option] else { return "" }
        return Int(exactly: value).map(String.init) ?? String(value)
    }

    static func number(from text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces)).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }
}
