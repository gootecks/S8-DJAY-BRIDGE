#if DEBUG
    import Foundation
    import S8Views

    struct ProofBrowseDisplay: Equatable {
        let input: RigPageInput
        let selection: ProofSelection
    }

    @MainActor
    final class ProofBrowseSession {
        let workspace: RigWorkspace
        private(set) var display: ProofBrowseDisplay
        private let folder: ProofBrowseCatalog
        private let defaults: UserDefaults
        private let suite: String
        private var committed: ProofSelection?
        private var blocked = false

        private init(
            workspace: RigWorkspace, folder: ProofBrowseCatalog, defaults: UserDefaults, suite: String
        ) throws {
            self.workspace = workspace
            self.folder = folder
            self.defaults = defaults
            self.suite = suite
            display = try Self.resolve(workspace, folder: folder)
        }

        static func prepare(folder: URL) async throws -> ProofBrowseSession {
            let catalog = try await ProofBrowseCatalog.load(folder: folder)
            let suite = "DJRig.ProofBrowse.\(UUID().uuidString)"
            guard let defaults = UserDefaults(suiteName: suite) else {
                throw ProofFailure("Could not isolate the Browse proof workspace preferences.")
            }
            let queues = RigQueues()
            let right = RigBrowser(queues: queues, linked: nil, loader: { catalog.catalog })
            let workspace = RigWorkspace(
                defaults: defaults, left: RigBrowser(queues: queues, linked: nil, loader: { .empty }),
                right: right, waveforms: RigWaveforms(cache: nil)
            )
            // Use the existing pinned page behavior: a fresh press sets the latch but does not dismiss Browse.
            workspace.browseRoute = .right
            workspace.show(.browser, on: .right)
            workspace.setPagePinned(true, on: .right)
            await right.settle()
            right.select(catalog.source)
            do {
                return try ProofBrowseSession(workspace: workspace, folder: catalog, defaults: defaults, suite: suite)
            } catch {
                defaults.removePersistentDomain(forName: suite)
                throw error
            }
        }

        func current() throws -> ProofSelection {
            do {
                guard !blocked else { throw ProofFailure("Browse proof is no longer armed.") }
                guard workspace.isPressed(.right) == (committed != nil),
                      try Self.resolve(workspace, folder: folder) == display
                else { throw ProofFailure("The displayed Browse row, deck or press latch changed.") }
                try folder.validate()
                return display.selection
            } catch {
                blocked = true
                throw error
            }
        }

        func handle(_ line: String) throws -> ProofSelection? {
            do {
                guard committed == nil else { throw ProofFailure("Duplicate input after the one Browse press.") }
                guard !blocked, line.hasPrefix(RigWorkspaceEvent.rigPrefix), let event = RigWorkspaceEvent(line) else {
                    throw ProofFailure("Expected a right Browse S8_RIG detent or a single right press down.")
                }
                switch event {
                case let .browse(.right, delta) where delta != 0:
                    _ = try current()
                    workspace.handle(line)
                    display = try Self.resolve(workspace, folder: folder)
                    return nil
                case .press(.right, true):
                    let selection = try current()
                    workspace.handle(line)
                    // The press may add a load-refusal message; the rows, cursor and deck must stay as shown.
                    let pressed = try Self.resolve(workspace, folder: folder)
                    guard workspace.isPressed(.right), pressed.selection == display.selection,
                          pressed.input.list?.rows == display.input.list?.rows,
                          pressed.input.list?.selection == display.input.list?.selection,
                          pressed.input.deck == display.input.deck
                    else {
                        throw ProofFailure("The native right Browse press did not retain the selected Deck B row.")
                    }
                    display = pressed
                    committed = selection
                    return selection
                default:
                    throw ProofFailure("Send only right Browse detents and one right press down. Do not send up.")
                }
            } catch {
                blocked = true
                throw error
            }
        }

        func block() {
            blocked = true
        }

        func close() {
            block()
            workspace.resetBridgeControls()
            workspace.suspend()
            defaults.removePersistentDomain(forName: suite)
        }

        private static func resolve(
            _ workspace: RigWorkspace, folder: ProofBrowseCatalog
        ) throws -> ProofBrowseDisplay {
            let browser = workspace.right
            guard workspace.deck(.right) == 2, workspace.pinnedDeck(.right) == nil, workspace.browseRoute == .right,
                  workspace.page(.right) == .browser, workspace.pinnedPage(.right) == .browser,
                  workspace.overlayPage(.right) == nil, !workspace.expanded, !workspace.linked,
                  browser.focusPage == .browser, browser.source == folder.source, browser.loadState == .ready,
                  browser.catalog == folder.catalog, browser.params == BrowserParams(), !browser.isSearching
            else { throw ProofFailure("The rig no longer owns the original local Browser page for Deck B.") }
            let input = workspace.input(.right, decks: [:])
            guard let list = input.list, let index = list.selection, list.rows.indices.contains(index) else {
                throw ProofFailure("No current occurrence is selected in the visible Browse rows.")
            }
            let row = list.rows[index]
            let found = browser.results(for: browser.source)
            guard let selected = browser.position(in: found).selection, found.indices.contains(selected),
                  found[selected].id == row.id, let file = folder.files[row.id]
            else { throw ProofFailure("The visible occurrence no longer resolves to an exact local file.") }
            let track = found[selected].track
            let selection = ProofSelection(
                scope: folder.scope, revision: folder.revision, occurrence: row.id, file: file,
                title: track.title, artist: track.artist
            )
            return ProofBrowseDisplay(input: input, selection: selection)
        }
    }
#endif
