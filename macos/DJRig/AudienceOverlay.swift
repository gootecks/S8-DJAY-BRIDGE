import SwiftUI

/// Public clock and track layers, over a separately hosted visual or black backing.
struct AudienceOverlay: View {
    static let backingOpacity = 0.68

    @MainActor
    final class Model: ObservableObject {
        @Published var composition: AudienceComposition

        init(_ composition: AudienceComposition) {
            self.composition = composition
        }
    }

    @ObservedObject var model: Model

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { proxy in
            let composition = model.composition
            let geometry = AudienceGeometry(size: proxy.size)
            let placements = geometry.placements(for: composition)
            ZStack {
                Color.clear
                ForEach(placements) { placement in
                    let frame = displayFrame(placement.frame, artworkOnly: !placement.track.hasOverlayText)
                    if !frame.isEmpty {
                        Card(track: placement.track, size: frame.size)
                            .position(x: frame.midX, y: frame.midY)
                            .transition(.identity)
                    }
                }
                if let frame = geometry.clockFrame(for: composition, alongsideDecks: !placements.isEmpty) {
                    if composition.celebrating {
                        AudienceCelebrationOverlay()
                            .frame(width: frame.width, height: frame.height)
                            .position(x: frame.midX, y: frame.midY)
                    } else if let seconds = composition.countdown {
                        AudienceCountdownOverlay(seconds: seconds)
                            .frame(width: frame.width, height: frame.height)
                            .position(x: frame.midX, y: frame.midY)
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .transaction { transaction in
            // A fader sample is a new position, not a transition that can hold old public pixels.
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
    }

    private func displayFrame(_ frame: CGRect, artworkOnly: Bool) -> CGRect {
        let side = min(frame.width, frame.height)
        let bounds = artworkOnly ? frame.insetBy(dx: (frame.width - side) / 2, dy: (frame.height - side) / 2) : frame
        func pixel(_ point: CGFloat) -> CGFloat {
            (point * displayScale).rounded() / displayScale
        }
        let minX = pixel(bounds.minX)
        let minY = pixel(bounds.minY)
        return CGRect(x: minX, y: minY, width: pixel(bounds.maxX) - minX, height: pixel(bounds.maxY) - minY)
    }

    private struct Card: View {
        let track: PublicTrack
        let size: CGSize

        var body: some View {
            let padding = min(size.height, size.width) * 0.08
            let artSize = min(size.height - padding * 2, size.width * (track.hasOverlayText ? 0.36 : 0.84))
            let weight = track.opacity
            // Dim bright video sooner than the content fades in, without leaving an opaque plate at silence.
            let plateOpacity = AudienceOverlay.backingOpacity * (1 - pow(1 - weight, 8))
            let shape = RoundedRectangle(cornerRadius: size.height * 0.09)
            HStack(spacing: padding) {
                if let artwork = track.artwork {
                    Image(decorative: artwork, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: artSize, height: artSize)
                }
                if track.hasOverlayText {
                    let coverWidth = track.artwork == nil ? 0 : artSize + padding
                    let textWidth = size.width - padding * 2 - coverWidth
                    Copy(title: track.title, artist: track.artist, height: size.height, width: textWidth)
                        .frame(width: textWidth, alignment: .leading)
                }
            }
            .padding(padding)
            .frame(width: size.width, height: size.height)
            .compositingGroup()
            .opacity(weight)
            .background(shape.fill(Color.black.opacity(plateOpacity)))
            .overlay { shape.strokeBorder(Color.white.opacity(0.26 * weight), lineWidth: size.height * 0.009) }
            .accessibilityElement(children: .combine)
        }
    }

    private struct Copy: View {
        let title: String
        let artist: String
        let height: CGFloat
        let width: CGFloat

        var body: some View {
            // Tall cards with covers can have a narrow text column. Budget for that width before truncation.
            let typeUnit = min(height, width * 0.69)
            VStack(alignment: .leading, spacing: height * 0.035) {
                if !title.isEmpty {
                    Text(verbatim: title)
                        .font(.system(size: typeUnit * 0.21, weight: .semibold))
                        .lineLimit(artist.isEmpty ? 3 : 2)
                }
                if !artist.isEmpty {
                    Text(verbatim: artist)
                        .font(.system(size: typeUnit * (title.isEmpty ? 0.21 : 0.165), weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.88))
                        .lineLimit(title.isEmpty ? 3 : 1)
                }
            }
            .foregroundStyle(.white)
            .truncationMode(.tail)
            .minimumScaleFactor(0.88)
        }
    }
}

private extension PublicTrack {
    var hasOverlayText: Bool {
        !title.isEmpty || !artist.isEmpty
    }
}
