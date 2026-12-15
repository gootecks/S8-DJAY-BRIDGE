#if DEBUG
    import AppKit

    struct ProofArtworkEvidence {
        struct Entry: Equatable {
            let fileURL: URL
            let sequence: Int
            let generation: Int
        }

        private enum State {
            case unarmed
            case waiting(Int)
            case decoding(Int)
            case received(Entry)
            case rejected
        }

        private var state = State.unarmed

        var hasFinished: Bool {
            switch state {
            case .received, .rejected: true
            default: false
            }
        }

        mutating func arm(at generation: Int) {
            guard case .unarmed = state else { return }
            state = .waiting(generation)
        }

        mutating func beginEntry(allowed: Bool) -> Bool {
            guard allowed, case let .waiting(baseline) = state else {
                state = .rejected
                return false
            }
            // Consume the one permitted entry before asking the source to render lazy pasteboard data.
            state = .decoding(baseline)
            return true
        }

        func canDecode(board: NSPasteboard.Name, generation: Int) -> Bool {
            guard case let .decoding(baseline) = state else { return false }
            return board == .drag && generation > baseline
        }

        mutating func completeEntry(sequence: Int, generation: Int, finalGeneration: Int, fileURL: String?) {
            guard case let .decoding(baseline) = state, generation > baseline, finalGeneration == generation,
                  let fileURL, let url = URL(string: fileURL), url.isFileURL, url.path.hasPrefix("/"),
                  (url.host ?? "").isEmpty, url.user == nil, url.password == nil, url.port == nil,
                  url.query == nil, url.fragment == nil
            else {
                state = .rejected
                return
            }
            state = .received(Entry(fileURL: url, sequence: sequence, generation: generation))
        }

        func entry(at generation: Int) -> Entry? {
            guard case let .received(entry) = state, entry.generation == generation else { return nil }
            return entry
        }

        static func singleFileURL(in items: [NSPasteboardItem]?) -> String? {
            guard let items, items.count == 1 else { return nil }
            return items[0].string(forType: .fileURL)
        }
    }

    @MainActor
    final class ProofArtworkReceiver: NSView {
        var evidence = ProofArtworkEvidence()
        var acceptingEntry = false
        var sourcePID: pid_t = 0

        override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
            let ownEntry = acceptingEntry && sender.draggingSource == nil
                && NSWorkspace.shared.frontmostApplication?.processIdentifier == sourcePID
                && bounds.contains(convert(sender.draggingLocation, from: nil))
            guard evidence.beginEntry(allowed: ownEntry) else { return [] }
            let board = sender.draggingPasteboard
            let generation = board.changeCount
            let fileURL: String? = if evidence.canDecode(board: board.name, generation: generation) {
                ProofArtworkEvidence.singleFileURL(in: board.pasteboardItems)
            } else {
                nil
            }
            evidence.completeEntry(
                sequence: sender.draggingSequenceNumber,
                generation: generation,
                finalGeneration: board.changeCount,
                fileURL: fileURL
            )
            return []
        }

        override func draggingUpdated(_: NSDraggingInfo) -> NSDragOperation {
            []
        }

        override func prepareForDragOperation(_: NSDraggingInfo) -> Bool {
            false
        }

        override func performDragOperation(_: NSDraggingInfo) -> Bool {
            false
        }
    }
#endif
