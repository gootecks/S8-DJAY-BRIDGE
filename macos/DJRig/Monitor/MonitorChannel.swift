import SwiftUI

@MainActor
struct MonitorChannel: View {
    @ObservedObject var model: RigModel
    @ObservedObject var workspace: RigWorkspace
    let side: RigSelection.Side

    var body: some View {
        let deck = MonitorDeck(model: model, workspace: workspace, side: side)
        GeometryReader { geometry in
            let compact = geometry.size.height < 380 || geometry.size.width < 410
            VStack(alignment: .leading, spacing: 0) {
                header(deck)
                Spacer(minLength: 8)
                identity(deck, coverSize: compact ? 86 : 108)
                Spacer(minLength: 8)
                timing(deck)
                let verified = deck.readout == nil ? nil : deck.snapshot.flatMap { workspace.waveform(for: $0) }
                MonitorWaveform(deck: deck, verified: verified)
                    .frame(height: compact ? 62 : 84)
                    .padding(.vertical, compact ? 6 : 11)
                metrics(deck)
            }
            .padding(.horizontal, compact ? 20 : 30)
            .padding(.top, 18)
            .padding(.bottom, compact ? 18 : 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background {
            RadialGradient(
                colors: [(side == .left ? Color.indigo : Color.orange).opacity(0.18), .clear],
                center: UnitPoint(x: 0.18, y: 0.39), startRadius: 0, endRadius: 290
            )
            .accessibilityHidden(true)
        }
    }

    private func header(_ deck: MonitorDeck) -> some View {
        HStack(spacing: 12) {
            if model.showingExample {
                Text("Deck \(deck.letter)").font(.headline)
            } else {
                let position = side == .left ? "Left deck" : "Right deck"
                Picker(position, selection: Binding(
                    get: { workspace.deck(side.panel) },
                    set: { model.select($0, on: side) }
                )) {
                    ForEach(side.decks, id: \.self) { number in
                        Text(deckLetter(number)).tag(number)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 92)
                .accessibilityLabel(position)
                pin(deck)
            }
            Spacer(minLength: 6)
            Label(deck.status, systemImage: deck.statusIcon)
                .font(.headline)
                .foregroundStyle(deck.playing == true ? Color.mint : Color.secondary)
                .lineLimit(1)
        }
    }

    private func pin(_ deck: MonitorDeck) -> some View {
        let pinned = workspace.pinnedDeck(side.panel) != nil
        let name = pinned ? "Unpin deck \(deck.letter)" : "Pin deck \(deck.letter)"
        return Button(action: togglePin) {
            Label(name, systemImage: pinned ? "pin.fill" : "pin")
                .labelStyle(.iconOnly)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(pinned ? deck.tint : Color.secondary)
        .help(pinHelp(deck, pinned: pinned))
    }

    private func togglePin() {
        if workspace.pinnedDeck(side.panel) != nil {
            workspace.unpinDeck(on: side.panel)
            model.render()
        } else {
            model.select(workspace.deck(side.panel), on: side)
        }
    }

    private func pinHelp(_ deck: MonitorDeck, pinned: Bool) -> String {
        if pinned {
            return "Deck \(deck.letter) is pinned. Click to follow the S8 selector again."
        }
        if workspace.isFollowing(side.panel) {
            return "Following the S8 selector. Click to pin deck \(deck.letter)."
        }
        return "The S8 selector is not reporting. Click to pin deck \(deck.letter)."
    }

    private func identity(_ deck: MonitorDeck, coverSize: CGFloat) -> some View {
        HStack(spacing: 20) {
            Group {
                if deck.loaded {
                    MonitorCover(left: side == .left)
                        .equatable()
                        .help("Decorative sleeve, not track artwork")
                } else {
                    Color.secondary.opacity(0.11)
                        .overlay { Image(systemName: "music.note").font(.title).foregroundStyle(.secondary) }
                        .accessibilityHidden(true)
                }
            }
            .frame(width: coverSize, height: coverSize)
            .clipShape(RoundedRectangle(cornerRadius: coverSize * 0.087))
            .overlay { RoundedRectangle(cornerRadius: coverSize * 0.087).strokeBorder(.white.opacity(0.15)) }
            .shadow(color: .black.opacity(0.14), radius: 8, y: 4)

            VStack(alignment: .leading, spacing: 6) {
                Text(deck.title)
                    .font(coverSize == 108 ? .largeTitle.bold() : .title.bold())
                    .lineLimit(2)
                    .help(deck.title)
                if let artist = deck.artist {
                    Text(artist)
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help(artist)
                }
                if let warning = deck.warning {
                    Text(warning)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .help(deck.warningHelp)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func timing(_ deck: MonitorDeck) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(deck.elapsed)
                .font(.title2)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Elapsed time: \(deck.elapsed)")
            Spacer()
            Text(deck.remaining)
                .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                .accessibilityLabel("Remaining time: \(deck.remaining)")
        }
        .monospacedDigit()
    }

    private func metrics(_ deck: MonitorDeck) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(deck.bpm ?? "—").font(.title2.bold()).monospacedDigit()
            Text("BPM").foregroundStyle(.secondary)
            Divider().frame(height: 14).padding(.horizontal, 6)
            Text("Key").foregroundStyle(.secondary)
            Text(deck.key ?? "—").font(.title2.bold())
            Spacer(minLength: 6)
            Text(deck.source).font(.callout).foregroundStyle(.secondary).monospacedDigit()
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}
