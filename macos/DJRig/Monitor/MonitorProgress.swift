import SwiftUI

struct MonitorProgress: View {
    let value: Double?
    let tint: Color

    var body: some View {
        Capsule()
            .fill(Color.primary.opacity(0.12))
            .overlay(alignment: .leading) {
                if let value {
                    GeometryReader { geometry in
                        Capsule()
                            .fill(tint)
                            .frame(width: max(3, geometry.size.width * value))
                    }
                }
            }
            .frame(height: 7)
            .accessibilityLabel("Playback progress")
            .accessibilityValue(value.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "Unavailable")
    }
}
