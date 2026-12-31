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
            let input = Input(scene: scene, size: proxy.size, scale: scale, frames: frames)
            ZStack {
                Color.black
                if let picture = model.picture(for: scene), picture.externalFrames == nil
                    || picture.externalFrames === frames
                {
                    let image = Image(decorative: picture.image, scale: 1)
                        .resizable()
                        .interpolation(.high)
                    if picture.externalFrames != nil {
                        image.scaledToFit()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    } else {
                        image.frame(width: proxy.size.width, height: proxy.size.height)
                    }
                    ForEach(picture.withheldDecks.sorted(), id: \.self) { deck in
                        cover(deck: deck, size: proxy.size, image: picture.image)
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .onAppear { refresh(input) }
            .onChange(of: input) { refresh($0) }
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

    private struct Input: Equatable {
        let scene: PublicScene
        let size: CGSize
        let scale: CGFloat
        let frames: AudienceFrameMailbox?

        static func == (lhs: Input, rhs: Input) -> Bool {
            lhs.scene == rhs.scene && lhs.size == rhs.size && lhs.scale == rhs.scale && lhs.frames === rhs.frames
        }
    }

    private func refresh(_ input: Input) {
        model.update(scene: input.scene, points: input.size, scale: input.scale, frames: input.frames)
    }
}
