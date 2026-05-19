import SwiftUI
import VaultCore

public struct EditorContainerView: View {
    public var noteID: String?
    @Binding private var title: String
    public var bodyText: String
    public var preferences: EditorPreferences
    public var noteTitles: [String]
    public var sourceReferenceProvider: (BlockRange) -> String?
    public var onTitleChanged: (String) -> Void
    public var onBodyChanged: (String) -> Void
    public var onSelectionChanged: (EditorState) -> Void

    @State private var bodyMirror: String
    @FocusState private var titleFocused: Bool

    public init(
        noteID: String?,
        title: Binding<String>,
        body: String,
        preferences: EditorPreferences = .init(),
        noteTitles: [String] = [],
        sourceReferenceProvider: @escaping (BlockRange) -> String? = { _ in nil },
        onTitleChanged: @escaping (String) -> Void,
        onBodyChanged: @escaping (String) -> Void,
        onSelectionChanged: @escaping (EditorState) -> Void = { _ in }
    ) {
        self.noteID = noteID
        self._title = title
        self.bodyText = body
        self.preferences = preferences
        self.noteTitles = noteTitles
        self.sourceReferenceProvider = sourceReferenceProvider
        self.onTitleChanged = onTitleChanged
        self.onBodyChanged = onBodyChanged
        self.onSelectionChanged = onSelectionChanged
        self._bodyMirror = State(initialValue: body)
    }

    public var body: some View {
        VStack(spacing: 0) {
            TextField("Title", text: $title, axis: .vertical)
                .font(.system(size: 30, weight: .semibold))
                .textFieldStyle(.plain)
                .focused($titleFocused)
                .onChange(of: title) { _, newValue in onTitleChanged(newValue) }
                .onSubmit {
                    titleFocused = false
                    EditorCommandController.shared.focusEditor()
                }
                .padding(.horizontal, 32)
                .padding(.top, 26)
                .padding(.bottom, 12)

            ZStack(alignment: .topLeading) {
                EditorRepresentable(
                    noteID: noteID,
                initialText: bodyText,
                    preferences: preferences,
                    noteTitles: noteTitles,
                    sourceReferenceProvider: sourceReferenceProvider,
                    onTextChanged: { text in
                        bodyMirror = text
                        onBodyChanged(text)
                    },
                    onSelectionChanged: onSelectionChanged
                )
                if bodyMirror.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Start writing...")
                        .font(.system(size: preferences.fontSize))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 36)
                        .padding(.top, 31)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(maxWidth: preferences.lineWidth + 64)
        .frame(maxWidth: .infinity)
        .onChange(of: noteID) { _, _ in
            bodyMirror = bodyText
        }
        .onChange(of: bodyText) { _, newValue in
            bodyMirror = newValue
        }
    }
}

public struct VaultTextView: View {
    @Binding private var text: String

    public init(text: Binding<String>, onCommit: @escaping (String) -> Void = { _ in }) {
        self._text = text
        self.onCommit = onCommit
    }

    private let onCommit: (String) -> Void

    public var body: some View {
        EditorRepresentable(
            noteID: nil,
            initialText: text,
            onTextChanged: { value in
                text = value
                onCommit(value)
            }
        )
    }
}
