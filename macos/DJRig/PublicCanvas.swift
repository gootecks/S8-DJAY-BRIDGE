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
                if let picture = model.image {
                    Image(decorative: picture, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .onAppear { refresh(proxy.size) }
            .onChange(of: scene) { _ in refresh(proxy.size) }
            .onChange(of: proxy.size) { size in refresh(size) }
            .onChange(of: scale) { _ in refresh(proxy.size) }
            .onDisappear { model.stop() }
        }
        .background(Color.black)
        .ignoresSafeArea()
    }

    private func refresh(_ size: CGSize) {
        model.update(scene: scene, points: size, scale: scale, frames: frames)
    }
}
