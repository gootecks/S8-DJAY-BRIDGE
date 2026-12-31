import SwiftUI

/// Audience window content. Takes only public scene data and an optional frame mailbox; it has no
/// access to the private model, diagnostics or controls. Black until a picture for this scene exists,
/// and black again if rendering fails or the scene is blackout.
struct PublicCanvas: View {
    let scene: PublicScene
    let frames: AudienceFrameMailbox?

    @StateObject private var model = AudienceArtModel()
    @Environment(\.displayScale) private var scale

    init(scene: PublicScene, frames: AudienceFrameMailbox? = nil) {
        self.scene = scene
        self.frames = frames
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black
                if let picture = model.picture(for: scene) {
                    Image(decorative: picture.image, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                    ForEach(picture.withheldDecks.sorted(), id: \.self) { deck in
                        cover(deck: deck, size: proxy.size, image: picture.image)
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .onAppear { refresh(scene, proxy.size, scale) }
            // The one-argument onChange closure captures the previous view's values.
            .onChange(of: scene) { next in refresh(next, proxy.size, scale) }
            .onChange(of: proxy.size) { size in refresh(scene, size, scale) }
            .onChange(of: scale) { next in refresh(scene, proxy.size, next) }
            .onDisappear { model.stop() }
        }
        .background(Color.black)
        .ignoresSafeArea()
    }

    private func cover(deck: Int, size: CGSize, image: CGImage) -> some View {
        let width = size.width / 2
        let height = size.height / 2
        // Cover edge interpolation when the painted frame is stretched to the view.
        let bleed = max(size.width / CGFloat(image.width), size.height / CGFloat(image.height))
        return Color.black
            .frame(width: width + bleed, height: height + bleed)
            .position(x: width * (deck.isMultiple(of: 2) ? 1.5 : 0.5), y: height * (deck <= 2 ? 0.5 : 1.5))
            .accessibilityHidden(true)
    }

    private func refresh(_ scene: PublicScene, _ size: CGSize, _ scale: CGFloat) {
        model.update(scene: scene, points: size, scale: scale, frames: frames)
    }
}
