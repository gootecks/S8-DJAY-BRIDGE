import S8Views
import SwiftUI

/// The panel preview scale: one panel pixel is `scale` points.
enum LayoutStudioMetrics {
    static let scale: CGFloat = 1.5
    static let handle: CGFloat = 14
}

private enum Corner: CaseIterable {
    case topLeft, topRight, bottomLeft, bottomRight

    func apply(_ delta: CGSize, to frame: CGRect) -> CGRect {
        var minX = frame.minX, minY = frame.minY, maxX = frame.maxX, maxY = frame.maxY
        switch self {
        case .topLeft: minX += delta.width; minY += delta.height
        case .topRight: maxX += delta.width; minY += delta.height
        case .bottomLeft: minX += delta.width; maxY += delta.height
        case .bottomRight: maxX += delta.width; maxY += delta.height
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    func point(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft: CGPoint(x: rect.minX, y: rect.minY)
        case .topRight: CGPoint(x: rect.maxX, y: rect.minY)
        case .bottomLeft: CGPoint(x: rect.minX, y: rect.maxY)
        case .bottomRight: CGPoint(x: rect.maxX, y: rect.maxY)
        }
    }

    var label: String {
        switch self {
        case .topLeft: "top left"
        case .topRight: "top right"
        case .bottomLeft: "bottom left"
        case .bottomRight: "bottom right"
        }
    }
}

/// Draggable, resizable outline of one region, drawn over the real renderer preview.
struct LayoutRegionOverlay: View {
    let region: RigPageLayout.Region
    let frame: CGRect
    let tint: Color
    /// Receives the proposed frame in panel pixels. The owner decides whether it is accepted.
    let propose: (CGRect) -> Void
    @State private var origin: CGRect?

    var body: some View {
        let scale = LayoutStudioMetrics.scale
        let box = CGRect(
            x: frame.minX * scale, y: frame.minY * scale, width: frame.width * scale, height: frame.height * scale
        )
        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(tint.opacity(0.12))
                .overlay(Rectangle().stroke(tint, lineWidth: 2))
                .frame(width: box.width, height: box.height)
                .contentShape(Rectangle())
                .gesture(drag { start, delta in
                    CGRect(origin: CGPoint(x: start.minX + delta.width, y: start.minY + delta.height), size: start.size)
                })
                .accessibilityLabel("\(region.title) region")
                .accessibilityValue(Self.describe(frame))
                .accessibilityHint("Drag to move")
            Text("\(region.title) \(Self.describe(frame))")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 4)
                .background(Color.black.opacity(0.75))
                .foregroundColor(tint)
                .allowsHitTesting(false)
                .offset(x: 18, y: 4)
            ForEach(Corner.allCases, id: \.label) { corner in
                let spot = corner.point(in: CGRect(origin: .zero, size: box.size))
                Rectangle()
                    .fill(tint)
                    .frame(width: LayoutStudioMetrics.handle, height: LayoutStudioMetrics.handle)
                    .contentShape(Rectangle().inset(by: -4))
                    .offset(x: spot.x - LayoutStudioMetrics.handle / 2, y: spot.y - LayoutStudioMetrics.handle / 2)
                    .gesture(drag { start, delta in corner.apply(delta, to: start) })
                    .accessibilityLabel("Resize \(region.title) from \(corner.label)")
            }
        }
        .offset(x: box.minX, y: box.minY)
    }

    static func describe(_ frame: CGRect) -> String {
        "\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))×\(Int(frame.height))"
    }

    private func drag(_ change: @escaping (CGRect, CGSize) -> CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let start = origin ?? frame
                origin = start
                let scale = LayoutStudioMetrics.scale
                let delta = CGSize(width: value.translation.width / scale, height: value.translation.height / scale)
                propose(change(start, delta))
            }
            .onEnded { _ in origin = nil }
    }
}
