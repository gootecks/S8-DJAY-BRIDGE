import CoreGraphics

/// Point-space layout, independent of display scale and visual producer frames.
struct AudienceGeometry {
    struct Placement: Identifiable {
        let id: Int
        let frame: CGRect
        let track: PublicTrack
    }

    let titleSafeFrame: CGRect

    init(size: CGSize) {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else {
            titleSafeFrame = .zero
            return
        }
        // Treat the overlay as a broadcast-safe 16:9 composition on taller or wider displays.
        let aspect: CGFloat = 16 / 9
        let width = min(size.width, size.height * aspect)
        let height = width / aspect
        let stage = CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
        titleSafeFrame = stage.insetBy(dx: width * 0.05, dy: height * 0.05)
    }

    func placements(for composition: AudienceComposition) -> [Placement] {
        guard !titleSafeFrame.isEmpty, let track = composition.track else { return [] }
        if composition.layout == .dominant {
            // The manager has already resolved ties and retained the winner across small mix changes.
            guard track.opacity > 0, hasContent(track) else { return [] }
            return [centered(track)]
        }

        let layers = track.visibleLayers
        if composition.layout == .fixed, layers.count == 1, let solo = layers.first, solo.deck == nil {
            return hasContent(solo) ? [centered(solo)] : []
        }
        return layers.enumerated().compactMap { index, layer in
            let deck = layer.deck ?? index + 1
            guard (1 ... 4).contains(deck), hasContent(layer) else { return nil }
            return Placement(id: deck, frame: frame(for: deck, layout: composition.layout, track: layer), track: layer)
        }
    }

    private func hasContent(_ track: PublicTrack) -> Bool {
        track.artwork != nil || !track.title.isEmpty || !track.artist.isEmpty
    }

    private func centered(_ track: PublicTrack) -> Placement {
        Placement(
            id: track.deck ?? 0,
            frame: titleSafeFrame.insetBy(dx: titleSafeFrame.width * 0.09, dy: titleSafeFrame.height * 0.18),
            track: track
        )
    }

    private func frame(for deck: Int, layout: AudienceLayout, track: PublicTrack) -> CGRect {
        let stage = titleSafeFrame
        let width = stage.width / 2
        let height = stage.height / 2
        let leading = !deck.isMultiple(of: 2)
        let upper = deck <= 2
        let slot = CGRect(
            x: stage.minX + (leading ? 0 : width), y: stage.minY + (upper ? 0 : height), width: width, height: height
        )
        switch layout {
        case .fixed:
            return slot.insetBy(dx: width * 0.07, dy: height * 0.21)
        case .split:
            // A/B share the main band; C/D get dedicated space below, even when A/B are absent.
            let centreY = stage.minY + stage.height * (upper ? 0.36 : 0.76)
            let cardHeight = stage.height * (upper ? 0.33 : 0.27)
            return CGRect(
                x: slot.midX - width * 0.46, y: centreY - cardHeight / 2,
                width: width * 0.92, height: cardHeight
            )
        case .follow:
            return following(slot, leading: leading, upper: upper, level: track.lineFader)
        case .dominant:
            return centered(track).frame
        }
    }

    private func following(_ slot: CGRect, leading: Bool, upper: Bool, level: Double) -> CGRect {
        let fraction = level.isFinite ? CGFloat(min(1, max(0, level))) : 0
        let width = slot.width * (0.68 + 0.24 * fraction)
        let height = slot.height * (0.48 + 0.29 * fraction)
        let travel = fraction - 0.5
        let centerX = slot.midX + (leading ? 1 : -1) * slot.width * 0.07 * travel
        let centerY = slot.midY + (upper ? 1 : -1) * slot.height * 0.18 * travel
        return CGRect(x: centerX - width / 2, y: centerY - height / 2, width: width, height: height)
    }
}
