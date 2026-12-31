import SwiftUI

struct AudienceCountdownOverlay: View {
    let seconds: Int

    var body: some View {
        Canvas { context, size in
            context.withCGContext { ctx in
                ctx.translateBy(x: 0, y: size.height)
                ctx.scaleBy(x: 1, y: -1)
                AudienceArtScenes.countdown(ctx, CGRect(origin: .zero, size: size), seconds)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 14)
                .fill(Color.black.opacity(0.93))
        }
        .accessibilityLabel(Text(verbatim: AudienceArtCopy.countdownText(seconds)))
    }
}
