import Darwin
import Foundation
import S8Views

/// One record may be in flight while newer snapshots replace each panel's pending work.
final class PanelOutput: @unchecked Sendable {
    private struct Frame {
        let input: RigPageInput
        let bitmap: Bitmap
    }

    private enum Work {
        case draw(PanelSide, RigPageInput)
        case load(Data)
        case close
        case idle
    }

    private let input: FileHandle
    private let onError: @Sendable (String) -> Void
    private let queue = DispatchQueue(label: "dj-rig.panels", qos: .userInitiated)
    private let lock = NSLock()
    // The lock protects the mailbox. Only the writer queue touches the handle and frame cache.
    private var pending: [PanelSide: RigPageInput] = [:]
    private var pendingLoad: Data?
    private var preferredSide: PanelSide = .left
    private var scheduled = false
    private var closing = false
    private var previous: [PanelSide: Frame] = [:]

    init(input: FileHandle, onError: @escaping @Sendable (String) -> Void) throws {
        // A failed write must report EPIPE, not deliver SIGPIPE to the app.
        guard fcntl(input.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        self.input = input
        self.onError = onError
    }

    func present(left: RigPageInput, right: RigPageInput) {
        lock.lock()
        defer { lock.unlock() }
        guard !closing else { return }
        pending[.left] = left
        pending[.right] = right
        schedule()
    }

    /// A header-only command goes between frames, never inside a partial bitmap.
    /// Timestamp at authorization, not when the pipe becomes writable.
    func sendLoad(_ deck: Int) -> Bool {
        guard (1 ... 4).contains(deck) else { return false }
        lock.lock()
        defer { lock.unlock() }
        guard !closing, pendingLoad == nil else { return false }
        var record = Data("S8LD".utf8)
        record.append(UInt8(deck))
        let sent = UInt64(Date().timeIntervalSince1970 * 1000).littleEndian
        withUnsafeBytes(of: sent) { record.append(contentsOf: $0.prefix(7)) }
        pendingLoad = record
        schedule()
        return true
    }

    @discardableResult
    func close() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !closing else { return false }
        closing = true
        pending.removeAll()
        schedule()
        return true
    }

    private func schedule() {
        guard !scheduled else { return }
        scheduled = true
        queue.async { self.drain() }
    }

    private func next() -> Work {
        lock.lock()
        defer { lock.unlock() }
        if closing {
            return .close
        }
        if let pendingLoad {
            self.pendingLoad = nil
            return .load(pendingLoad)
        }
        let otherSide: PanelSide = preferredSide == .left ? .right : .left
        let side = pending[preferredSide] == nil ? otherSide : preferredSide
        if let input = pending.removeValue(forKey: side) {
            preferredSide = side == .left ? .right : .left
            return .draw(side, input)
        }
        scheduled = false
        return .idle
    }

    private func drain() {
        do {
            while true {
                switch next() {
                case let .load(record):
                    try input.write(contentsOf: record)
                case let .draw(side, page):
                    try send(page, side: side)
                case .close:
                    try? input.close()
                    return
                case .idle:
                    return
                }
            }
        } catch {
            // No other work can use this stream after an incomplete record.
            // Leave the drain scheduled so close() cannot enqueue a second writer.
            try? input.close()
            onError(error.localizedDescription)
        }
    }

    private func send(_ page: RigPageInput, side: PanelSide) throws {
        guard previous[side]?.input != page else { return }
        let bitmap = RigPageRenderer.render(page)
        let last = previous.updateValue(Frame(input: page, bitmap: bitmap), forKey: side)
        guard last?.bitmap != bitmap, let record = S8Record.make(panel: side, bitmap: bitmap) else { return }
        lock.lock()
        let shouldWrite = !closing
        lock.unlock()
        // Once started, finish the record before closing to leave an EOF boundary.
        if shouldWrite {
            try input.write(contentsOf: record)
        }
    }
}
