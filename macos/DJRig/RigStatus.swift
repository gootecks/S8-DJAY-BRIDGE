import SwiftUI

struct RigStatus: View {
    let title: String
    let color: Color

    init(_ title: String, color: Color = .secondary) {
        self.title = title
        self.color = color
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true)
            Text(title).font(.callout)
        }
    }
}
