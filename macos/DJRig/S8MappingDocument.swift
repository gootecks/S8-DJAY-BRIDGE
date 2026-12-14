import CoreFoundation
import Foundation

struct S8MappingDocument {
    static let endpoint = "Kontrol S8 MIDI Full"
    static let fileExtension = "djayMidiMapping"

    let inputs: [S8MappingInput]
    private let root: [String: Any]
    private let controls: [Any]
    private let format: PropertyListSerialization.PropertyListFormat

    init(data: Data) throws {
        var format = PropertyListSerialization.PropertyListFormat.xml
        guard let root = try PropertyListSerialization.propertyList(from: data, format: &format) as? [String: Any],
              let controls = root["controls"] as? [Any], format == .xml || format == .binary
        else { throw S8MappingError.invalidMapping }
        guard root["endpointName"] as? String == Self.endpoint else { throw S8MappingError.wrongEndpoint }
        self.root = root
        self.controls = controls
        self.format = format
        inputs = controls.enumerated().compactMap { index, entry in
            guard let control = entry as? [String: Any] else { return nil }
            return S8MappingInput(id: index, control: control)
        }
    }

    func replacingAction(at index: Int, with action: String, catalog: S8MappingActions) throws -> Data {
        guard let input = inputs.first(where: { $0.id == index }), input.action != action,
              catalog.alternatives(for: input).contains(action), var control = controls[index] as? [String: Any]
        else { throw S8MappingError.incompatibleAction }
        control["keyPath"] = action
        var controls = controls
        controls[index] = control
        var root = root
        root["controls"] = controls
        return try PropertyListSerialization.data(fromPropertyList: root, format: format, options: 0)
    }
}

struct S8MappingInput: Identifiable {
    /// Index into the original controls array, not its MIDI address: duplicate addresses are intentional.
    let id: Int
    let action: String?
    let address: String
    fileprivate let actionKind: S8MappingActionKind?

    fileprivate init(id: Int, control: [String: Any]) {
        self.id = id
        action = control["keyPath"] as? String
        let channel = Self.integer(control["midiChannel"]).flatMap { (0 ... 15).contains($0) ? $0 + 1 : nil }
        let type = Self.integer(control["midiMessageType"])
        let number = Self.integer(control["midiData"]).flatMap { (0 ... 127).contains($0) ? $0 : nil }
        let typeName = switch type {
        case 1: "Note"
        case 3: "CC"
        case let value?: "Type \(value)"
        case nil: "Unknown type"
        }
        let layer = Self.layerName(control["modifier"])
        let channelName = channel.map(String.init) ?? "—"
        let numberName = number.map(String.init) ?? "—"
        address = "Ch \(channelName) · \(typeName) \(numberName) · \(layer ?? "Unknown modifier")"

        let controlType = control["controlType"] as? String
        let validControlType = controlType != nil || control["controlType"] == nil
        let hasAddress = channel != nil && number != nil && layer != nil
        if let type, type == 1 || type == 3, hasAddress, action != nil, validControlType {
            actionKind = S8MappingActionKind(
                messageType: type, controlType: controlType,
                actionParameter: control["actionParameter"] as? NSObject,
                condition: control["condition"] as? NSObject
            )
        } else {
            actionKind = nil
        }
    }

    func matches(_ terms: [Substring]) -> Bool {
        let haystack = "\(address) \(action ?? "") Row \(id + 1)"
        return terms.allSatisfy { haystack.localizedCaseInsensitiveContains(String($0)) }
    }

    private static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number as? Int
    }

    private static func layerName(_ value: Any?) -> String? {
        guard let value else { return "No djay modifier" }
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue ? "djay modifier" : "No djay modifier"
    }
}

private struct S8MappingActionKind: Hashable {
    let messageType: Int
    let controlType: String?
    let actionParameter: NSObject?
    let condition: NSObject?
}

struct S8MappingActions {
    private let keys: [S8MappingActionKind: [String]]

    init(documents: [S8MappingDocument]) {
        var observed: [S8MappingActionKind: Set<String>] = [:]
        for document in documents {
            for input in document.inputs {
                guard let kind = input.actionKind, let key = input.action, let dot = key.firstIndex(of: "."),
                      dot != key.startIndex, key.index(after: dot) != key.endIndex else { continue }
                observed[kind, default: []].insert(key)
            }
        }
        keys = observed.mapValues { $0.sorted() }
    }

    /// This matches actual input kind and required action metadata, not action names or LED behavior.
    func alternatives(for input: S8MappingInput) -> [String] {
        guard let kind = input.actionKind, let keys = keys[kind] else { return [] }
        return keys.filter { $0 != input.action }
    }
}
