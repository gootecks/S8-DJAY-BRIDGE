import AppKit
import SwiftUI

@MainActor
struct ServiceView: View {
    @ObservedObject var service: RigService
    let configure: (URL?) -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("djaykit service").font(.subheadline.weight(.semibold))
                Text(service.status).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Choose service…", action: chooseService)
            Button("Forget service") { configure(nil) }
                .disabled(!service.configured)
        }
        .padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }

    private func chooseService() {
        guard let window = NSApp.keyWindow else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose djaykit Service Executable"
        panel.message = "Choose only an executable you know and trust. "
            + "It can run when DJ Rig launches and record deck activity locally."
        panel.prompt = "Use Service"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.beginSheetModal(for: window) { response in
            if response == .OK, let url = panel.url {
                configure(url)
            }
        }
    }
}
