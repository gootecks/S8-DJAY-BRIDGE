import SwiftUI

struct AudienceCountdownOverlay: View {
    let seconds: Int

    var body: some View {
        let text = AudienceArtCopy.countdownText(seconds)
        Canvas { context, size in
            context.withCGContext { ctx in
                ctx.translateBy(x: 0, y: size.height)
                ctx.scaleBy(x: 1, y: -1)
                AudienceArtScenes.countdown(ctx, CGRect(origin: .zero, size: size), seconds)
            }
        }
        .background {
            GeometryReader { proxy in
                let size = proxy.size
                let plate = backingSize(in: size, characterCount: text.utf8.count)
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.black.opacity(AudienceOverlay.backingOpacity))
                    .frame(width: plate.width, height: plate.height)
                    .position(x: size.width / 2, y: size.height / 2)
            }
        }
        .accessibilityLabel(Text(verbatim: text))
    }

    private func backingSize(in size: CGSize, characterCount: Int) -> CGSize {
        let hasRing = seconds <= 60
        // Match the Canvas's Menlo-Bold sizing and 80%-width text box.
        // Reserve space for "1:00" throughout the final minute so the plate stays steady.
        let cells = CGFloat(hasRing ? 4 : characterCount)
        let cellWidth = size.height * (420.0 / 1080.0) * 0.602
        let textWidth = min(size.width * 0.8, cells * cellWidth)
        let textHeight = size.height * 0.55
        let shortSide = min(size.width, size.height)
        let ringPlateSide = hasRing ? shortSide * 0.96 : 0
        let sidePadding = shortSide * (hasRing ? 0.10 : 0.32)
        return CGSize(
            width: min(size.width, max(ringPlateSide, textWidth + sidePadding)),
            height: max(ringPlateSide, textHeight)
        )
    }
}
