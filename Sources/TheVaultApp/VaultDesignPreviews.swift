import SwiftUI
import VaultCore

struct VaultDesignSystemPreviews: PreviewProvider {
    static var previews: some View {
        Group {
            previewSurface
                .preferredColorScheme(.light)
                .previewDisplayName("Design System Light")
            previewSurface
                .preferredColorScheme(.dark)
                .previewDisplayName("Design System Dark")
            narrowPreview
                .previewLayout(.fixed(width: 360, height: 640))
                .previewDisplayName("Narrow Components")
        }
    }

    private static var previewSurface: some View {
        VStack(alignment: .leading, spacing: VaultDesign.Space.lg) {
            VaultEmptyStateView(
                title: "Start with a note",
                message: "Capture a thought, draft an idea, or paste a source.",
                systemImage: "square.and.pencil",
                actionTitle: "New Note",
                action: {}
            )
            Divider()
            NoteRow(
                note: Note(title: "Local-first architecture", body: "Decision: The Vault works offline by default.\nRelated notes arrive quietly."),
                objectCount: 2
            )
            VaultCommandResultRow(
                title: "Decision: Keep The Vault local-first",
                subtitle: "Source quote available",
                systemImage: "text.badge.checkmark",
                isSelected: true
            )
            HStack {
                ForEach(VaultObjectType.allCases, id: \.self) { type in
                    VaultObjectTypeBadge(type: type)
                }
            }
        }
        .padding(VaultDesign.Space.xl)
        .frame(width: 760)
    }

    private static var narrowPreview: some View {
        VStack(alignment: .leading, spacing: VaultDesign.Space.md) {
            VaultSectionHeader(title: "Extracted Objects", detail: "3 objects")
            VaultCommandResultRow(
                title: "The editor never waits for AI",
                subtitle: "Related by meaning",
                systemImage: "doc.text.magnifyingglass",
                isSelected: false
            )
            VaultEmptyStateView(
                title: "No objects found",
                message: "This note may not contain decisions, questions, or concepts yet.",
                systemImage: "text.badge.checkmark",
                actionTitle: nil,
                action: nil
            )
        }
        .padding(VaultDesign.Space.md)
    }
}
