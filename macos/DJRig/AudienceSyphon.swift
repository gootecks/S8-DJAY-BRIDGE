import Combine
import Metal
import SwiftUI
import Syphon

/// Directory details stay on the operator side. Never connect by name or
/// substitute another producer after the chosen instance disappears.
private struct AudienceServer: Identifiable {
    let id: String
    let label: String

    init?(_ description: [String: Any]) {
        guard let uuid = description[SyphonServerDescriptionUUIDKey] as? String, !uuid.isEmpty else { return nil }
        let parts = [SyphonServerDescriptionAppNameKey, SyphonServerDescriptionNameKey]
            .compactMap { description[$0] as? String }.filter { !$0.isEmpty }
        guard !parts.isEmpty else { return nil }
        id = uuid
        label = parts.joined(separator: " / ")
    }
}

struct AudienceVisualPicker: View {
    @Binding var source: AudienceVisualSource
    @State private var servers: [AudienceServer] = []
    @State private var searching = false

    var body: some View {
        HStack {
            Picker("Visual", selection: $source) {
                Text("Built-in").tag(AudienceVisualSource.local)
                Text("Metal · Aurora").tag(AudienceVisualSource.metal)
                ForEach(servers) { server in
                    Text("Syphon · \(server.label)").tag(AudienceVisualSource.syphon(server.id))
                }
                if case let .syphon(id) = source, !servers.contains(where: { $0.id == id }) {
                    Text("Syphon unavailable").tag(source)
                }
            }
            .accessibilityIdentifier("audience.visualSource")
            Button(searching && servers.isEmpty ? "No servers" : "Find Syphon") {
                searching = true
                refresh()
            }
            .accessibilityIdentifier("audience.findSyphon")
        }
        .onAppear {
            if case .syphon = source {
                searching = true
                refresh()
            }
        }
        .onReceive(changes) { _ in refresh() }
    }

    private var changes: some Publisher<Notification, Never> {
        let center = NotificationCenter.default
        return center.publisher(for: .SyphonServerAnnounce)
            .merge(with: center.publisher(for: .SyphonServerUpdate), center.publisher(for: .SyphonServerRetire))
            .receive(on: RunLoop.main)
    }

    private func refresh() {
        guard searching else { return }
        let available = SyphonServerDirectory.shared().servers.compactMap { AudienceServer($0) }
        // Two indistinguishable names are not a safe audience choice.
        let groups = Dictionary(grouping: available, by: \.label)
        servers = available.filter { groups[$0.label]?.count == 1 }
    }
}

final class AudienceSyphon: AudienceVisualProducer {
    private let client: SyphonMetalClient
    private let queue: MTLCommandQueue

    init?(id: String, queue: MTLCommandQueue) {
        guard let server = SyphonServerDirectory.shared().servers.first(where: {
            $0[SyphonServerDescriptionUUIDKey] as? String == id
        }) else { return nil }
        let candidate: SyphonMetalClient? = SyphonMetalClient(
            serverDescription: server, device: queue.device, options: nil, newFrameHandler: nil
        )
        guard let candidate, candidate.isValid else { return nil }
        client = candidate
        self.queue = queue
    }

    func sample(at _: TimeInterval) -> AudienceVisualSample {
        guard client.isValid else { return .lost }
        guard client.hasNewFrame else { return .waiting }
        guard let texture = client.newFrameImage() else { return .lost }
        let failure = AudienceVisualSample.readbackFailed(width: texture.width, height: texture.height)
        guard let command = queue.makeCommandBuffer() else { return failure }
        let sample = AudienceMetalSnapshot.copy(texture, command: command)
        return client.isValid ? sample : failure
    }
}
