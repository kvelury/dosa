import SwiftUI

/// The right-hand pane of an Interview-mode note's My Notes view: the user's
/// questions/rubric doc, read-only.
struct InterviewSidePanel: View {
    let interview: InterviewSetup
    let noteId: UUID
    var bottomContentInset: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(
                title: interview.sourceFileName ?? "Rubric",
                systemImage: "checklist",
                copyText: { interview.sourceDoc }
            )
            Divider()
            DosaMarkdownEditor(
                text: .constant(interview.sourceDoc),
                isEditable: false,
                bottomContentInset: bottomContentInset,
                documentId: "\(noteId)-rubric"
            )
            .accessibilityLabel("Interview rubric, read-only")
        }
        .background(Theme.current.editorBackgroundColor)
    }
}
