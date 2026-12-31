import SwiftUI

struct AudienceCelebrationOverlay: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let phase = reduceMotion ? 2.5 : max(0, timeline.date.timeIntervalSince(start))
            Canvas { context, size in
                context.withCGContext { ctx in
                    ctx.translateBy(x: 0, y: size.height)
                    ctx.scaleBy(x: 1, y: -1)
                    AudienceArtScenes.celebration(ctx, CGRect(origin: .zero, size: size), phase)
                }
            }
        }
        .clipped()
        .background {
            // Scrim the greeting without hiding the backdrop around the fireworks.
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black.opacity(0.88), location: 0.18),
                    .init(color: .black.opacity(0.88), location: 0.82),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
        .accessibilityLabel(Text(verbatim: "\(AudienceArtCopy.celebrationGreeting) \(AudienceArtCopy.celebrationYear)"))
    }
}
