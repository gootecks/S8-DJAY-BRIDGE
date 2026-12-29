import S8Views
import SwiftUI

struct MonitorWaveform: View {
    let deck: MonitorDeck
    let verified: RigWaveformPresentation?

    var body: some View {
        if let verified, verified.verifiedOverviewSampleCount > 0 {
            overview(count: verified.verifiedOverviewSampleCount, level: verified.verifiedOverviewLevel)
        } else if let analysis = recordedAnalysis {
            overview(count: analysis.amplitude.count) { Double(analysis.amplitude[$0]) / 255 }
        } else {
            MonitorProgress(value: deck.progress, tint: deck.tint)
                .frame(maxHeight: .infinity)
        }
    }

    private var recordedAnalysis: DeckSnapshot.Analysis? {
        guard deck.readout == nil, let snapshot = deck.snapshot, let analysis = snapshot.analysis,
              snapshot.analysisSource != .staleLegacy, snapshot.analysisSource != .unsupportedV6,
              !analysis.amplitude.isEmpty, let duration = analysis.duration, duration.isFinite, duration > 0
        else { return nil }
        return analysis
    }

    private var positionDescription: String {
        deck.progress.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "Position unavailable"
    }

    private func overview(count: Int, level: @escaping (Int) -> Double) -> some View {
        Canvas { context, size in
            let width = size.width - 2
            guard width > 0, size.height > 2 else { return }
            let columns = min(count, max(1, Int(width / 3.1)))
            let step = width / CGFloat(columns)
            let barWidth = step * 0.66
            let minimum = min(barWidth, size.height)
            let maximum = max(minimum, size.height - min(12, size.height * 0.2))
            var bars = Path()
            for column in 0 ..< columns {
                let lower = column * count / columns
                let upper = (column + 1) * count / columns
                var peak = 0.0
                var sum = 0.0
                for bin in lower ..< upper {
                    let value = level(bin)
                    peak = max(peak, value)
                    sum += value
                }
                let amplitude = CGFloat(sum / Double(upper - lower) * 0.6 + peak * 0.4)
                let height = minimum + (maximum - minimum) * amplitude
                let rect = CGRect(
                    x: 1 + (CGFloat(column) + 0.5) * step - barWidth / 2,
                    y: (size.height - height) / 2,
                    width: barWidth, height: height
                )
                bars.addRoundedRect(
                    in: rect, cornerSize: CGSize(width: barWidth / 2, height: barWidth / 2), style: .circular
                )
            }

            context.fill(bars, with: .color(.primary.opacity(0.43)))
            if let progress = deck.progress {
                let position = 1 + width * progress
                if progress > 0 {
                    var played = context
                    played.clip(to: Path(CGRect(x: 0, y: 0, width: position, height: size.height)))
                    played.fill(bars, with: .color(deck.tint))
                }
                let cursor = CGRect(x: position - 0.625, y: 1, width: 1.25, height: size.height - 2)
                context.fill(Path(roundedRect: cursor, cornerRadius: 0.625), with: .color(.primary.opacity(0.9)))
            }
        }
        .accessibilityLabel("Track waveform")
        .accessibilityValue(positionDescription)
    }
}
