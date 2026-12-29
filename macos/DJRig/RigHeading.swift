import SwiftUI

struct RigHeading: View {
    let title: String
    let systemImage: String

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: systemImage).foregroundStyle(Color.accentColor)
        }
        .font(.title2.bold())
        .accessibilityAddTraits(.isHeader)
    }
}
