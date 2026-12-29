import SwiftUI

struct ShowRevisionRow: View {
    let revision: ShowRevision
    let review: ShowRevisionReview?
    let locked: Bool
    let preview: () -> Void
    let restore: (ShowRevisionReview) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading) {
                    Text(revision.name).font(.callout.weight(.medium))
                    Text("\(revision.date.formatted(date: .abbreviated, time: .shortened))"
                        + (revision.note.isEmpty ? "" : " · \(revision.note)"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Preview", action: preview)
                    .accessibilityLabel("Preview revision \(revision.name)")
            }
            if let review {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        RigStatus("Revision preview")
                        Spacer()
                        Button("Restore…") { restore(review) }
                            .disabled(locked || !review.preview.canApply)
                    }
                    ShowPreviewDetails(preview: review.preview, expanded: true, showsName: false)
                }
                .padding(.leading, 12)
            }
        }
    }
}
