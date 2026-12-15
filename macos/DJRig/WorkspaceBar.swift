import S8Views
import SwiftUI

/// One compact row beneath a panel: deck pin, page, overlay and browser controls.
struct WorkspaceBar: View {
    @ObservedObject var workspace: RigWorkspace
    let side: PanelSide

    var body: some View {
        HStack(spacing: 8) {
            deckPin
            pageMenu
            if workspace.overlayPage(side) != nil || workspace.expanded {
                Button { workspace.close(side) } label: { Image(systemName: "xmark") }
                    .help("Close the overlay and return to the page below it")
                    .accessibilityLabel("Close overlay")
            } else {
                Button { workspace.expand(from: side) } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
                .help("Show the browser on both panels")
                .accessibilityLabel("Expand browser to both panels")
            }
            if workspace.expanded {
                Button("Restore") { workspace.restore() }
                    .accessibilityHint("Brings back both panels' pages")
            }
            if workspace.page(side).showsList {
                RigBrowserControls(browser: workspace.browser(side))
            } else if workspace.canZoomWaveform(on: side) {
                waveformZoom
            }
            Spacer(minLength: 0)
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .font(.callout)
    }

    private var deckLetter: String {
        String(UnicodeScalar(UInt8(64 + workspace.deck(side))))
    }

    private var deckPin: some View {
        let pinned = workspace.pinnedDeck(side) != nil
        let following = workspace.isFollowing(side)
        return Button {
            if pinned {
                workspace.unpinDeck(on: side)
            } else {
                workspace.select(workspace.deck(side), on: side)
            }
        } label: {
            Label(following ? "Follow \(deckLetter)" : "Deck \(deckLetter)", systemImage: pinned ? "pin.fill" : "pin")
        }
        .help(
            pinned
                ? "Pinned to deck \(deckLetter). Click to follow the selector again"
                : following
                ? "Following the selector. Click to pin deck \(deckLetter)"
                : "The selector isn't reporting, so this deck doesn't change. Click to pin deck \(deckLetter)"
        )
        .accessibilityLabel(pinned ? "Unpin deck \(deckLetter)" : "Pin deck \(deckLetter)")
    }

    private var waveformZoom: some View {
        HStack(spacing: 6) {
            Button { workspace.zoomWaveform(-1, on: side) } label: { Image(systemName: "minus.magnifyingglass") }
                .help("Zoom out on deck \(deckLetter)")
                .accessibilityLabel("Zoom out on deck \(deckLetter)")
            Button { workspace.zoomWaveform(1, on: side) } label: { Image(systemName: "plus.magnifyingglass") }
                .help("Zoom in on deck \(deckLetter)")
                .accessibilityLabel("Zoom in on deck \(deckLetter)")
        }
        .disabled(workspace.verifiedWaveformRevision(on: side) == nil)
    }

    private var pageMenu: some View {
        Menu {
            if workspace.layoutDocument.pageRules[side.workspaceName] != nil {
                Button {
                    workspace.useAutomaticPage(on: side)
                } label: {
                    if workspace.isAutomatic(side) {
                        Label("Automatic", systemImage: "checkmark")
                    } else {
                        Text("Automatic")
                    }
                }
                .disabled(workspace.pinnedPage(side) != nil)
                Divider()
            }
            ForEach(RigPage.allCases, id: \.self) { page in
                Button {
                    workspace.show(page, on: side)
                } label: {
                    if page == workspace.page(side) {
                        Label(page.title, systemImage: "checkmark")
                    } else {
                        Text(page.title)
                    }
                }
            }
            Divider()
            Toggle("Pin page", isOn: Binding(
                get: { workspace.pinnedPage(side) != nil },
                set: { workspace.setPagePinned($0, on: side) }
            ))
            Toggle("Link both panels", isOn: Binding(
                get: { workspace.linked },
                set: { workspace.setLinked($0) }
            ))
        } label: {
            Label(
                workspace.page(side).title,
                systemImage: workspace.pinnedPage(side) == nil ? "rectangle.on.rectangle" : "pin.fill"
            )
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("Page: \(workspace.page(side).title)")
    }
}
