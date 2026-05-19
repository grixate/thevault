import SwiftUI
import UniformTypeIdentifiers
import VaultAI
import VaultCore
import VaultEditor

@main
struct TheVaultApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            VaultRootView()
                .environmentObject(model)
                .task {
                    await model.bootstrap()
                }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Note") {
                    Task { await model.createNote() }
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("New Space") {
                    Task { await model.createSpace() }
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }

            CommandGroup(after: .textFormatting) {
                Button("Bold") {
                    MarkdownTextCommandCenter.shared.wrapSelection(prefix: "**")
                }
                .keyboardShortcut("b", modifiers: .command)

                Button("Italic") {
                    MarkdownTextCommandCenter.shared.wrapSelection(prefix: "_")
                }
                .keyboardShortcut("i", modifiers: .command)

                Button("Underline") {
                    MarkdownTextCommandCenter.shared.wrapSelection(prefix: "<u>", suffix: "</u>")
                }
                .keyboardShortcut("u", modifiers: .command)

                Button("Toggle Checkbox") {
                    EditorCommandController.shared.toggleCheckboxForCurrentLine()
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Button("Heading 1") {
                    EditorCommandController.shared.setHeading(level: 1)
                }
                .keyboardShortcut("1", modifiers: [.command, .option])

                Button("Heading 2") {
                    EditorCommandController.shared.setHeading(level: 2)
                }
                .keyboardShortcut("2", modifiers: [.command, .option])

                Button("Heading 3") {
                    EditorCommandController.shared.setHeading(level: 3)
                }
                .keyboardShortcut("3", modifiers: [.command, .option])

                Button("Normal Paragraph") {
                    EditorCommandController.shared.setNormalParagraph()
                }
                .keyboardShortcut("0", modifiers: [.command, .option])

                Button("Bullet List") {
                    EditorCommandController.shared.toggleBulletForCurrentLine()
                }

                Button("Quote") {
                    EditorCommandController.shared.toggleQuoteForCurrentLine()
                }

                Button("Code Block") {
                    EditorCommandController.shared.insertCodeBlock()
                }
            }

            CommandMenu("Vault") {
                Button("Export Selected Note") {
                    Task { await model.exportSelectedNote() }
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])

                Button("Export All Notes") {
                    Task { await model.exportAllNotes() }
                }

                Button("Import Markdown Files or Folder") {
                    Task { await model.importMarkdownFiles() }
                }
                .keyboardShortcut("i", modifiers: [.command, .shift])

                Button("Search All Notes") {
                    model.showCommandPalette = true
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])

                Button("Find in Note") {
                    EditorCommandController.shared.findInNote()
                }
                .keyboardShortcut("f", modifiers: .command)

                Button("Find Next") {
                    EditorCommandController.shared.findNext()
                }
                .keyboardShortcut("g", modifiers: .command)

                Button("Find Previous") {
                    EditorCommandController.shared.findPrevious()
                }
                .keyboardShortcut("g", modifiers: [.command, .shift])

                Button("Copy Source Reference") {
                    EditorCommandController.shared.copySourceReference()
                }

                Button("Command Palette") {
                    model.showCommandPalette = true
                }
                .keyboardShortcut("k", modifiers: .command)

                Button("Quick Open Note") {
                    model.showCommandPalette = true
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Button("Toggle Intelligence Tray") {
                    model.showIntelligenceTray.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])

                Button("Close Vault Surface") {
                    model.showCommandPalette = false
                    model.showIntelligenceTray = false
                }
                .keyboardShortcut(.escape, modifiers: [])
            }
        }

        Settings {
            SettingsView()
                .environmentObject(model)
                .task {
                    await model.loadSettings()
                }
                .frame(width: 720, height: 560)
        }
    }
}

@MainActor
enum SidebarFilter: Hashable {
    case inbox
    case pinned
    case recent
    case trash
    case space(String)
    case tag(String)
}

struct RewriteProposal: Identifiable {
    let id = UUID()
    var range: BlockRange
    var original: String
    var proposed: String
}

@MainActor
final class AppModel: ObservableObject {
    @Published var notes: [Note] = []
    @Published var spaces: [Space] = []
    @Published var allTags: [Tag] = []
    @Published var noteTags: [Tag] = []
    @Published var objectCounts: [String: Int] = [:]
    @Published var selectedNoteID: String?
    @Published var selectedFilter: SidebarFilter = .inbox
    @Published var draftTitle = ""
    @Published var draftBody = ""
    @Published var tagDraft = ""
    @Published var searchText = ""
    @Published var searchResults: [SearchResult] = []
    @Published var objects: [VaultObject] = []
    @Published var editingObject: VaultObject?
    @Published var attachments: [Attachment] = []
    @Published var showIntelligenceTray = false
    @Published var showCommandPalette = false
    @Published var localSettings = LocalIntelligenceSettings()
    @Published var helperStatus = "Not installed"
    @Published var helperRuntime = "Not checked"
    @Published var helperModels: [HelperModel] = []
    @Published var modelDownloadsInProgress: Set<String> = []
    @Published var providerTestStatus: [String: String] = [:]
    @Published var remoteAnswer = ""
    @Published var errorMessage: String?
    @Published var showLocalIntelligenceSetup = false
    @Published var editorPreferences = EditorPreferences()
    @Published var editorState = EditorState()
    @Published var showVersionHistory = false
    @Published var noteVersions: [NoteVersion] = []
    @Published var rewriteProposal: RewriteProposal?

    private var database: VaultDatabase?
    private var notesRepository: NoteRepository?
    private var spaceRepository: SpaceRepository?
    private var tagRepository: TagRepository?
    private var searchService: SearchService?
    private var objectStore: ObjectStore?
    private var settingsStore: SettingsStore?
    private var vectorStore: SQLiteVectorStore?
    private var attachmentStore: AttachmentStore?
    private var providerRunStore: ProviderRunStore?
    private var editorDraftStore: EditorDraftStore?
    private var noteVersionStore: NoteVersionStore?
    private var objectSourceSpanStore: ObjectSourceSpanStore?
    private let embedder = DeterministicEmbeddingService()
    private let keychain = KeychainStore()
    private let jobQueue = BackgroundJobQueue()
    private let helperController = HelperProcessController()
    private var saveTask: Task<Void, Never>?
    private var draftSnapshotTask: Task<Void, Never>?
    private var selectedBlocks: [Block] = []

    var selectedNote: Note? {
        notes.first { $0.id == selectedNoteID }
    }

    func bootstrap() async {
        guard database == nil else { return }
        do {
            let database = try VaultDatabase.live()
            let vectorStore = SQLiteVectorStore(database: database)
            self.database = database
            self.vectorStore = vectorStore
            self.notesRepository = NoteRepository(database: database)
            self.spaceRepository = SpaceRepository(database: database)
            self.tagRepository = TagRepository(database: database)
            self.searchService = SearchService(database: database, vectorStore: vectorStore)
            self.objectStore = ObjectStore(database: database)
            self.settingsStore = SettingsStore(database: database)
            self.attachmentStore = try AttachmentStore.live(database: database)
            self.providerRunStore = ProviderRunStore(database: database)
            self.editorDraftStore = EditorDraftStore(database: database)
            self.noteVersionStore = NoteVersionStore(database: database)
            self.objectSourceSpanStore = ObjectSourceSpanStore(database: database)
            await loadSettings()
            showLocalIntelligenceSetup = !localSettings.setupCompleted
            await reloadSpaces()
            await reloadTags()
            await reloadNotes(selectFirstIfNeeded: true)
            let status = await helperController.status()
            helperStatus = status.running ? status.message : (localSettings.semanticSearchEnabled ? "Fallback semantic index ready" : "Optional helper stopped")
        } catch {
            errorMessage = error.localizedDescription
            VaultLog.launch.error("Bootstrap failed: \(error.localizedDescription)")
        }
    }

    func loadSettings() async {
        guard let settingsStore else { return }
        do {
            localSettings = try await settingsStore.value(
                LocalIntelligenceSettings.self,
                forKey: "local_intelligence",
                default: LocalIntelligenceSettings()
            )
            editorPreferences = try await settingsStore.value(
                EditorPreferences.self,
                forKey: "editor_preferences",
                default: EditorPreferences()
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func saveSettings() async {
        guard let settingsStore else { return }
        do {
            try await settingsStore.set(localSettings, forKey: "local_intelligence")
            try await settingsStore.set(editorPreferences, forKey: "editor_preferences")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func completeLocalIntelligenceSetup() async {
        localSettings.setupCompleted = true
        showLocalIntelligenceSetup = false
        await saveSettings()
    }

    func reloadSpaces() async {
        guard let spaceRepository else { return }
        do {
            spaces = try await spaceRepository.spaces()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func reloadNotes(selectFirstIfNeeded: Bool = false) async {
        guard let notesRepository else { return }
        do {
            switch selectedFilter {
            case .inbox:
                notes = try await notesRepository.allNotes()
            case .pinned:
                notes = try await notesRepository.allNotes(pinnedOnly: true)
            case .recent:
                notes = try await notesRepository.allNotes()
            case .trash:
                notes = try await notesRepository.allNotes(onlyDeleted: true)
            case .space(let id):
                notes = try await notesRepository.allNotes(spaceID: id)
            case .tag(let id):
                notes = try await notesRepository.allNotes(tagID: id)
            }
            objectCounts = try await notesRepository.objectCounts(noteIDs: notes.map(\.id))
            if selectFirstIfNeeded, selectedNoteID == nil {
                selectedNoteID = notes.first?.id
                loadSelectedDraft()
                await recoverDraftIfNeeded()
                await loadSelectedBlocks()
                await loadObjects()
                await loadAttachments()
                await loadNoteTags()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func selectFilter(_ filter: SidebarFilter) {
        flushDraftNow()
        selectedFilter = filter
        selectedNoteID = nil
        draftTitle = ""
        draftBody = ""
        objects = []
        attachments = []
        selectedBlocks = []
        noteTags = []
        tagDraft = ""
        Task { await reloadNotes(selectFirstIfNeeded: true) }
    }

    func createSpace() async {
        guard let spaceRepository else { return }
        do {
            let space = try await spaceRepository.createSpace(name: "Space \(spaces.count + 1)")
            await reloadSpaces()
            selectFilter(.space(space.id))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func select(noteID: String?) {
        flushDraftNow()
        selectedNoteID = noteID
        loadSelectedDraft()
        Task {
            await recoverDraftIfNeeded()
            await loadSelectedBlocks()
            await loadObjects()
            await loadAttachments()
            await loadNoteTags()
        }
    }

    func reloadTags() async {
        guard let tagRepository else { return }
        do {
            allTags = try await tagRepository.tags()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadNoteTags() async {
        guard let selectedNoteID, let tagRepository else {
            noteTags = []
            tagDraft = ""
            return
        }
        do {
            noteTags = try await tagRepository.tags(noteID: selectedNoteID)
            tagDraft = noteTags.map(\.name).joined(separator: ", ")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func saveSelectedNoteTags() async {
        guard let selectedNoteID, let tagRepository else { return }
        do {
            let names = tagDraft
                .split { $0 == "," || $0 == " " || $0 == "\n" || $0 == "\t" }
                .map(String.init)
            try await tagRepository.setTags(noteID: selectedNoteID, names: names)
            await reloadTags()
            await loadNoteTags()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func createNote() async {
        guard let notesRepository else { return }
        do {
            var note = try await notesRepository.createNote(title: "", body: "")
            if case .space(let spaceID) = selectedFilter {
                note.spaceID = spaceID
                try await notesRepository.upsert(note)
            }
            await reloadNotes()
            select(noteID: note.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func softDeleteSelectedNote() async {
        guard let selectedNoteID, let notesRepository else { return }
        do {
            if let selectedNote {
                try await noteVersionStore?.createSnapshot(note: selectedNote, reason: "before_delete")
            }
            try await notesRepository.softDelete(noteID: selectedNoteID)
            self.selectedNoteID = nil
            draftTitle = ""
            draftBody = ""
            selectedBlocks = []
            await reloadNotes(selectFirstIfNeeded: true)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func restoreSelectedNote() async {
        guard let selectedNoteID, let notesRepository else { return }
        do {
            try await notesRepository.restore(noteID: selectedNoteID)
            self.selectedNoteID = nil
            draftTitle = ""
            draftBody = ""
            await reloadNotes(selectFirstIfNeeded: true)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setPinnedSelectedNote(_ pinned: Bool) async {
        guard let selectedNoteID, let notesRepository else { return }
        do {
            try await notesRepository.setPinned(noteID: selectedNoteID, pinned: pinned)
            await reloadNotes()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func moveSelectedNote(toSpaceID spaceID: String?) async {
        guard let selectedNoteID, let notesRepository else { return }
        do {
            try await notesRepository.move(noteID: selectedNoteID, toSpaceID: spaceID)
            await reloadNotes(selectFirstIfNeeded: true)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateDraft(title: String? = nil, body: String? = nil) {
        if let title { draftTitle = title }
        if let body { draftBody = body }
        scheduleSave()
        scheduleDraftSnapshot()
    }

    func updateEditorSelection(_ state: EditorState) {
        editorState = state
    }

    func runSearch() async {
        guard let searchService else { return }
        do {
            searchResults = try await searchService.search(searchText, includeSemantic: localSettings.semanticSearchEnabled)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadObjects() async {
        guard let selectedNoteID, let objectStore else {
            objects = []
            return
        }
        do {
            objects = try await objectStore.objects(noteID: selectedNoteID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadAttachments() async {
        guard let selectedNoteID, let attachmentStore else {
            attachments = []
            return
        }
        do {
            attachments = try await attachmentStore.attachments(noteID: selectedNoteID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadSelectedBlocks() async {
        guard let selectedNoteID, let notesRepository else {
            selectedBlocks = []
            return
        }
        do {
            selectedBlocks = try await notesRepository.blocks(noteID: selectedNoteID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func sourceReference(for range: BlockRange) -> String? {
        guard let selectedNoteID else { return nil }
        let block = selectedBlocks.first { block in
            range.startUTF16 >= block.startUTF16 && range.startUTF16 <= block.startUTF16 + max(block.lengthUTF16, 1)
        }
        guard let block else { return nil }
        return "vault://note/\(selectedNoteID)?block=\(block.id)&range=\(range.startUTF16),\(range.lengthUTF16)"
    }

    func recoverDraftIfNeeded() async {
        guard let selectedNoteID,
              let draft = try? await editorDraftStore?.draft(noteID: selectedNoteID),
              let note = selectedNote,
              draft.bodyHash != note.bodyHash,
              draft.updatedAt > note.updatedAt,
              draft.recoveredAt == nil else { return }
        draftTitle = draft.title
        draftBody = draft.body
        try? await editorDraftStore?.markRecovered(noteID: selectedNoteID)
        errorMessage = "Recovered unsaved draft for \(note.displayTitle)."
    }

    func highlightSource(for object: VaultObject) async {
        try? await Task.sleep(nanoseconds: 220_000_000)
        if selectedBlocks.isEmpty {
            await loadSelectedBlocks()
        }
        if let span = try? await objectSourceSpanStore?.span(objectID: object.id) {
            EditorCommandController.shared.highlight(SourceHighlight(range: span.range))
            return
        }
        guard let block = selectedBlocks.first(where: { $0.id == object.sourceBlockID }) else { return }
        if let span = objectSourceSpanStore?.validatedSpan(object: object, block: block) {
            try? await objectSourceSpanStore?.upsert(span)
            EditorCommandController.shared.highlight(SourceHighlight(range: span.range))
        } else if let local = TextRange.utf16Range(of: object.sourceQuote, in: draftBody) {
            EditorCommandController.shared.highlight(SourceHighlight(range: local))
        }
    }

    func loadNoteVersions() async {
        guard let selectedNoteID else {
            noteVersions = []
            return
        }
        do {
            noteVersions = try await noteVersionStore?.versions(noteID: selectedNoteID, limit: 30) ?? []
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func createManualSnapshot() async {
        flushDraftNow()
        guard var note = selectedNote else { return }
        note.title = draftTitle
        note.body = draftBody
        note.bodyHash = Hashing.sha256(draftBody)
        do {
            try await noteVersionStore?.createSnapshot(note: note, reason: "manual_snapshot")
            await loadNoteVersions()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func restoreVersion(_ version: NoteVersion) async {
        guard let selectedNoteID, let notesRepository else { return }
        flushDraftNow()
        do {
            if var current = selectedNote {
                current.title = draftTitle
                current.body = draftBody
                try await noteVersionStore?.createSnapshot(note: current, reason: "before_restore")
            }
            var note = try await notesRepository.note(id: selectedNoteID) ?? Note(id: selectedNoteID, title: version.title, body: version.body)
            note.title = version.title
            note.body = version.body
            note.updatedAt = Date()
            try await notesRepository.upsert(note)
            await reloadNotes()
            loadSelectedDraft()
            await loadSelectedBlocks()
            await loadNoteVersions()
            showVersionHistory = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func prepareRewriteSelectedText() {
        guard let range = EditorCommandController.shared.selectedRange,
              range.lengthUTF16 > 0 else {
            errorMessage = "Select text before preparing a rewrite."
            return
        }
        let selected = EditorCommandController.shared.selectedText
        guard !selected.isEmpty else {
            errorMessage = "Select text before preparing a rewrite."
            return
        }
        rewriteProposal = RewriteProposal(range: range, original: selected, proposed: selected)
    }

    func acceptRewriteProposal() async {
        guard let proposal = rewriteProposal else { return }
        if var current = selectedNote {
            current.title = draftTitle
            current.body = EditorCommandController.shared.currentText ?? draftBody
            try? await noteVersionStore?.createSnapshot(note: current, reason: "before_ai_apply")
        }
        EditorCommandController.shared.replace(range: proposal.range, with: proposal.proposed)
        draftBody = EditorCommandController.shared.currentText ?? draftBody
        updateDraft(body: draftBody)
        rewriteProposal = nil
    }

    func analyzeSelectedNote() async {
        flushDraftNow()
        guard let selectedNoteID,
              let note = selectedNote,
              let notesRepository,
              let objectStore else { return }
        do {
            let blocks = try await notesRepository.blocks(noteID: selectedNoteID)
            let existing = try await objectStore.objects(noteID: selectedNoteID)
            let validator = ObjectValidator(existingObjects: existing)
            let candidates = blocks.filter { $0.type == .paragraph || $0.type == .listItem || $0.type == .checkbox || $0.type == .heading }
            for block in candidates {
                let proposals = try await proposalsForBlock(block)
                for proposal in proposals {
                    switch validator.validate(
                        proposal: proposal,
                        sourceBlock: block,
                        sourceNoteID: note.id,
                        provider: localSettings.objectExtractionEnabled ? "local_helper" : "local_rules",
                        model: localSettings.objectExtractionEnabled ? "gemma-object-compatible" : "rule-extractor-v1"
                    ) {
                    case .accept(let object):
                        try await objectStore.create(object, sourceInputJSON: block.text)
                        if let span = objectSourceSpanStore?.validatedSpan(object: object, block: block) {
                            try await objectSourceSpanStore?.upsert(span)
                        }
                        await jobQueue.enqueue(.init(kind: .extractObjects, ownerID: block.id))
                    case .reject:
                        continue
                    }
                }
            }
            objectCounts = try await notesRepository.objectCounts(noteIDs: notes.map(\.id))
            await loadObjects()
            showIntelligenceTray = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func acceptObject(_ object: VaultObject) async {
        do {
            try await objectStore?.updateStatus(objectID: object.id, status: .accepted, eventType: .objectAccepted)
            await loadObjects()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func dismissObject(_ object: VaultObject) async {
        do {
            try await objectStore?.updateStatus(objectID: object.id, status: .dismissed, eventType: .objectDismissed)
            await loadObjects()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func saveEditedObject(_ object: VaultObject) async {
        do {
            try await objectStore?.edit(object)
            editingObject = nil
            await loadObjects()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func openSource(for object: VaultObject) {
        select(noteID: object.sourceNoteID)
        showIntelligenceTray = false
        Task { await highlightSource(for: object) }
    }

    func startHelper() async {
        let status = await helperController.start()
        helperStatus = status.message
        do {
            let health = try await helperController.makeClient().health()
            helperRuntime = health.runtime ?? "Runtime unavailable"
        } catch {
            helperRuntime = "Runtime check failed"
        }
        await loadHelperModels()
    }

    func stopHelper() async {
        await helperController.stop()
        helperStatus = "Stopped"
        helperRuntime = "Stopped"
    }

    func loadHelperModels() async {
        do {
            helperModels = try await helperController.makeClient().models()
        } catch {
            helperModels = []
            if helperStatus.localizedCaseInsensitiveContains("ok") {
                helperStatus = "Helper model registry unavailable"
            }
        }
    }

    func queueModelDownload(_ model: HelperModel) async {
        let status = await helperController.start()
        helperStatus = status.message
        modelDownloadsInProgress.insert(model.id)
        defer { modelDownloadsInProgress.remove(model.id) }
        do {
            helperStatus = try await helperController.makeClient().downloadModel(id: model.id)
            await loadHelperModels()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func queueModelUninstall(_ model: HelperModel) async {
        do {
            helperStatus = try await helperController.makeClient().uninstallModel(id: model.id)
            await loadHelperModels()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func testProvider(_ descriptor: ProviderDescriptor) async {
        if descriptor.capabilities.supportsOffline {
            providerTestStatus[descriptor.id] = descriptor.id == "local_helper" ? helperStatus : "Local placeholder ready"
            return
        }
        do {
            let router = await makeProviderRouter()
            _ = try await router.generate(
                providerID: descriptor.id,
                request: GenerationRequest(
                    model: descriptor.defaultModel,
                    prompt: "Reply with OK.",
                    contextPreview: "Provider connection test without note context."
                )
            )
            providerTestStatus[descriptor.id] = "Connection succeeded"
        } catch {
            providerTestStatus[descriptor.id] = error.localizedDescription
        }
    }

    func askCurrentNote(provider descriptor: ProviderDescriptor) async {
        flushDraftNow()
        guard let selectedNote else { return }
        var currentNote = selectedNote
        currentNote.title = draftTitle
        currentNote.body = draftBody
        do {
            let prompt = """
            Answer briefly using only this note as context.

            Title: \(currentNote.displayTitle)

            \(currentNote.body)
            """
            let router = await makeProviderRouter()
            let response = try await router.generate(
                providerID: descriptor.id,
                request: GenerationRequest(
                    model: descriptor.defaultModel,
                    prompt: prompt,
                    contextPreview: String(prompt.prefix(1_500))
                )
            )
            remoteAnswer = response.text
            showIntelligenceTray = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func rebuildSemanticIndex() async {
        guard let notesRepository, vectorStore != nil else { return }
        do {
            let all = try await notesRepository.allNotes()
            for note in all {
                try await indexEmbeddings(for: note)
            }
            helperStatus = "Fallback semantic index ready"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func exportSelectedNote() async {
        flushDraftNow()
        guard var selectedNote else { return }
        selectedNote.title = draftTitle
        selectedNote.body = draftBody
        let markdown = MarkdownExporter().markdown(for: selectedNote)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "\(selectedNote.displayTitle).md"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try markdown.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func exportAllNotes() async {
        guard let notesRepository else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Export"
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        do {
            let all = try await notesRepository.allNotes()
            let exporter = MarkdownExporter()
            for note in all {
                let filename = safeFilename(note.displayTitle).appending(".md")
                try exporter.markdown(for: note).write(
                    to: directory.appendingPathComponent(filename),
                    atomically: true,
                    encoding: .utf8
                )
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func importMarkdownFiles() async {
        guard let notesRepository else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK else { return }
        let importer = MarkdownImporter()
        do {
            for url in markdownURLs(from: panel.urls) {
                let contents = try String(contentsOf: url, encoding: .utf8)
                let note = importer.note(filename: url.lastPathComponent, contents: contents)
                try await notesRepository.upsert(note)
                try await indexEmbeddings(for: note)
            }
            await reloadNotes(selectFirstIfNeeded: true)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func attachImageToSelectedNote() async {
        guard let selectedNoteID, let attachmentStore else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .gif, .webP]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let mimeType = mimeTypeForURL(url)
            let attachment = try await attachmentStore.save(data: data, filename: url.lastPathComponent, mimeType: mimeType, noteID: selectedNoteID)
            draftBody += "\n\n![[attachment:\(attachment.id)]]"
            updateDraft(body: draftBody)
            await loadAttachments()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func attachPastedImage(data: Data, filename: String, mimeType: String) async {
        guard let selectedNoteID, let attachmentStore else { return }
        do {
            let attachment = try await attachmentStore.save(data: data, filename: filename, mimeType: mimeType, noteID: selectedNoteID)
            draftBody += "\n\n![[attachment:\(attachment.id)]]"
            updateDraft(body: draftBody)
            await loadAttachments()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func attachDroppedFile(_ url: URL) async {
        guard let selectedNoteID, let attachmentStore else { return }
        do {
            if url.pathExtension.lowercased() == "md" || url.pathExtension.lowercased() == "txt" {
                let text = try String(contentsOf: url, encoding: .utf8)
                draftBody += draftBody.isEmpty ? text : "\n\n\(text)"
                updateDraft(body: draftBody)
                return
            }
            let data = try Data(contentsOf: url)
            let attachment = try await attachmentStore.save(data: data, filename: url.lastPathComponent, mimeType: mimeTypeForURL(url), noteID: selectedNoteID)
            draftBody += "\n\n![[attachment:\(attachment.id)]]"
            updateDraft(body: draftBody)
            await loadAttachments()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func openAttachment(_ attachment: Attachment) {
        guard let attachmentStore else { return }
        NSWorkspace.shared.open(attachmentStore.url(for: attachment))
    }

    func providerKey(providerID: String) -> String {
        (try? keychain.get(account: providerID)) ?? ""
    }

    func setProviderKey(_ key: String, providerID: String) {
        do {
            if key.isEmpty {
                try keychain.delete(account: providerID)
            } else {
                try keychain.set(key, account: providerID)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func makeProviderRouter() async -> ProviderRouter {
        let gate = RemotePrivacyGate(mode: localSettings.privacyMode, confirmer: AppKitRemoteConfirmer())
        let providers: [any ModelProvider] = [
            LocalHelperProvider(client: await helperController.makeClient()),
            StubProvider(descriptor: ProviderRegistry.descriptors.first { $0.id == "apple_foundation_models" }!),
            OpenAICompatibleProvider(configuration: OpenAICompatibleConfiguration(
                providerID: "openai",
                displayName: "OpenAI",
                baseURL: URL(string: "https://api.openai.com/v1")!,
                apiKey: providerKey(providerID: "openai")
            )),
            AnthropicProvider(apiKey: providerKey(providerID: "anthropic")),
            OpenAICompatibleProvider(configuration: OpenAICompatibleConfiguration(
                providerID: "openrouter",
                displayName: "OpenRouter",
                baseURL: URL(string: "https://openrouter.ai/api/v1")!,
                apiKey: providerKey(providerID: "openrouter"),
                defaultHeaders: [
                    "HTTP-Referer": "https://the-vault.local",
                    "X-Title": "The Vault"
                ]
            )),
            OpenAICompatibleProvider(configuration: OpenAICompatibleConfiguration(
                providerID: "deepseek",
                displayName: "DeepSeek",
                baseURL: URL(string: "https://api.deepseek.com")!,
                apiKey: providerKey(providerID: "deepseek")
            )),
            OpenAICompatibleProvider(configuration: OpenAICompatibleConfiguration(
                providerID: "moonshot_kimi",
                displayName: "Moonshot / Kimi",
                baseURL: URL(string: "https://api.moonshot.ai/v1")!,
                apiKey: providerKey(providerID: "moonshot_kimi")
            )),
            OpenAICompatibleProvider(configuration: OpenAICompatibleConfiguration(
                providerID: "alibaba_qwen",
                displayName: "Alibaba Cloud / Qwen",
                baseURL: URL(string: "https://dashscope.aliyuncs.com/compatible-mode/v1")!,
                apiKey: providerKey(providerID: "alibaba_qwen")
            )),
            OpenAICompatibleProvider(configuration: OpenAICompatibleConfiguration(
                providerID: "custom_openai_compatible",
                displayName: "Custom OpenAI-compatible",
                baseURL: URL(string: "https://api.openai.com/v1")!,
                apiKey: providerKey(providerID: "custom_openai_compatible")
            )),
            OpenAICompatibleProvider(configuration: OpenAICompatibleConfiguration(
                providerID: "local_openai_compatible",
                displayName: "Local OpenAI-compatible",
                baseURL: URL(string: "http://127.0.0.1:11434/v1")!,
                apiKey: "local"
            )),
            CLIProvider(configuration: CLIProviderConfiguration(id: "cli", name: "CLI Adapter", command: "/usr/bin/env", args: ["cat"]))
        ]
        return ProviderRouter(providers: providers, privacyGate: gate, runStore: providerRunStore)
    }

    private func loadSelectedDraft() {
        guard let note = selectedNote else {
            draftTitle = ""
            draftBody = ""
            objects = []
            attachments = []
            noteTags = []
            tagDraft = ""
            selectedBlocks = []
            return
        }
        draftTitle = note.title
        draftBody = note.body
    }

    private func scheduleSave() {
        VaultLog.editor.debug("autosave_scheduled")
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: NoteConstants.autosaveDebounceNanoseconds)
            await self?.saveDraft()
        }
    }

    private func scheduleDraftSnapshot() {
        draftSnapshotTask?.cancel()
        draftSnapshotTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            await self?.saveEditorDraftSnapshot()
        }
    }

    private func flushDraftNow() {
        if let currentText = EditorCommandController.shared.currentText {
            draftBody = currentText
        }
        saveTask?.cancel()
        Task { await saveDraft() }
    }

    private func saveEditorDraftSnapshot() async {
        guard let selectedNoteID, let selectedNote else { return }
        do {
            let revision = selectedNote.bodyRevision
            try await editorDraftStore?.save(EditorDraft(noteID: selectedNoteID, title: draftTitle, body: draftBody, bodyRevision: revision))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveDraft() async {
        guard let selectedNoteID,
              let index = notes.firstIndex(where: { $0.id == selectedNoteID }),
              let notesRepository else { return }
        var note = notes[index]
        note.title = draftTitle
        note.body = draftBody
        note.updatedAt = Date()
        notes[index] = note
        do {
            VaultLog.editor.debug("autosave_committed")
            try await notesRepository.upsert(note)
            if let stored = try await notesRepository.note(id: note.id),
               let storedIndex = notes.firstIndex(where: { $0.id == stored.id }) {
                notes[storedIndex] = stored
            }
            try await editorDraftStore?.save(EditorDraft(noteID: selectedNoteID, title: draftTitle, body: draftBody, bodyRevision: notes[index].bodyRevision))
            await loadSelectedBlocks()
            await jobQueue.enqueue(.init(kind: .indexBlocks, ownerID: note.id))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func indexEmbeddings(for note: Note) async throws {
        guard let notesRepository, let vectorStore else { return }
        let blocks = try await notesRepository.blocks(noteID: note.id)
        for block in blocks {
            let vector = embedder.embed(block.text)
            try await vectorStore.upsert(EmbeddingRecord(
                ownerType: "block",
                ownerID: block.id,
                modelID: DeterministicEmbeddingService.modelID,
                vector: vector,
                contentHash: block.contentHash
            ))
        }
        await jobQueue.enqueue(.init(kind: .embedBlocks, ownerID: note.id))
    }

    private func mimeTypeForURL(_ url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        default: return "application/octet-stream"
        }
    }

    private func markdownURLs(from urls: [URL]) -> [URL] {
        var results: [URL] = []
        for url in urls {
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                let children = FileManager.default.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles]
                )
                while let child = children?.nextObject() as? URL {
                    if child.pathExtension.lowercased() == "md" || child.pathExtension.lowercased() == "markdown" {
                        results.append(child)
                    }
                }
            } else if url.pathExtension.lowercased() == "md" || url.pathExtension.lowercased() == "markdown" || url.pathExtension.lowercased() == "txt" {
                results.append(url)
            }
        }
        return results
    }

    private func safeFilename(_ value: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\?%*|\"<>:")
        let cleaned = value.components(separatedBy: invalid).joined(separator: "-")
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled" : cleaned
    }

    private func proposalsForBlock(_ block: Block) async throws -> [ObjectProposal] {
        if localSettings.objectExtractionEnabled {
            let status = await helperController.start()
            helperStatus = status.message
            let router = await makeProviderRouter()
            let prompt = """
            Extract source-grounded objects from this single source block.
            Return only objects whose source_quote is an exact substring of the block.

            Source block:
            \(block.text)
            """
            let response = try await router.generateStructured(
                providerID: "local_helper",
                request: StructuredGenerationRequest(
                    model: "gemma-object-compatible",
                    prompt: prompt,
                    schemaName: ObjectExtractionSchema.name,
                    jsonSchema: ObjectExtractionSchema.json,
                    contextPreview: block.text
                )
            )
            guard let data = response.json.data(using: .utf8) else { return [] }
            return (try? JSONDecoder().decode(ObjectExtractionPayload.self, from: data).objects) ?? []
        }
        return mockProposal(from: block).map { [$0] } ?? []
    }

    private func mockProposal(from block: Block) -> ObjectProposal? {
        let lower = block.text.lowercased()
        if lower.contains("decision:") {
            return ObjectProposal(type: .decision, title: block.text.replacingOccurrences(of: "Decision:", with: "").trimmingCharacters(in: .whitespacesAndNewlines), summary: "Source-grounded decision extracted from this note.", sourceQuote: block.text, confidence: 0.9)
        }
        if block.text.hasSuffix("?") {
            return ObjectProposal(type: .question, title: String(block.text.prefix(90)), summary: "", sourceQuote: block.text, confidence: 0.82)
        }
        if lower.contains("todo") || lower.contains("[ ]") {
            return ObjectProposal(type: .task, title: String(block.text.prefix(90)), summary: "", sourceQuote: block.text, confidence: 0.78)
        }
        return nil
    }
}

struct VaultRootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 280)
        } content: {
            NoteListView()
                .navigationSplitViewColumnWidth(min: 260, ideal: 320, max: 420)
        } detail: {
            HStack(spacing: 0) {
                EditorPane()
                if model.showIntelligenceTray {
                    Divider()
                    IntelligenceTray()
                        .frame(minWidth: 300, idealWidth: 340, maxWidth: 420)
                }
            }
        }
        .sheet(isPresented: $model.showCommandPalette) {
            CommandPaletteView()
                .environmentObject(model)
                .frame(width: 560, height: 420)
        }
        .sheet(item: $model.editingObject) { object in
            ObjectEditView(object: object)
                .environmentObject(model)
                .frame(width: 480, height: 360)
        }
        .sheet(isPresented: $model.showLocalIntelligenceSetup) {
            LocalIntelligenceSetupView()
                .environmentObject(model)
                .frame(width: 560, height: 430)
        }
        .sheet(isPresented: $model.showVersionHistory) {
            NoteVersionHistoryView()
                .environmentObject(model)
                .frame(width: 620, height: 520)
        }
        .sheet(item: $model.rewriteProposal) { proposal in
            RewriteProposalView(proposal: proposal)
                .environmentObject(model)
                .frame(width: 640, height: 520)
        }
        .alert("The Vault", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

struct SidebarView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List {
            Section {
                TextField("Search notes, objects, decisions, questions...", text: $model.searchText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        Task {
                            await model.runSearch()
                            model.showCommandPalette = true
                        }
                    }
            }

            Section("Notes") {
                Button { model.selectFilter(.inbox) } label: { Label("Inbox", systemImage: "tray") }
                Button { model.selectFilter(.pinned) } label: { Label("Pinned", systemImage: "pin") }
                Button { model.selectFilter(.recent) } label: { Label("Recent", systemImage: "clock") }
                Button { model.selectFilter(.trash) } label: { Label("Trash", systemImage: "trash") }
            }
            .buttonStyle(.plain)

            Section("Spaces") {
                if model.spaces.isEmpty {
                    Text("No spaces yet")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.spaces) { space in
                    Button {
                        model.selectFilter(.space(space.id))
                    } label: {
                        Label(space.name, systemImage: "folder")
                    }
                }
                Button {
                    Task { await model.createSpace() }
                } label: {
                    Label("New Space", systemImage: "folder.badge.plus")
                }
            }
            .buttonStyle(.plain)

            DisclosureGroup("Tags") {
                if model.allTags.isEmpty {
                    Text("No tags yet")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(model.allTags) { tag in
                    Button {
                        model.selectFilter(.tag(tag.id))
                    } label: {
                        Label("#\(tag.name)", systemImage: "tag")
                    }
                }
            }
            .buttonStyle(.plain)

            Section("Local Intelligence") {
                HStack {
                    Circle()
                        .fill(model.helperStatus.localizedCaseInsensitiveContains("ok") ? .green : .secondary)
                        .frame(width: 7, height: 7)
                    Text(model.helperStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Start Helper") {
                    Task { await model.startHelper() }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                Task { await model.createNote() }
            } label: {
                Label("New Note", systemImage: "square.and.pencil")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .padding()
        }
    }
}

struct NoteListView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List(selection: Binding(
            get: { model.selectedNoteID },
            set: { model.select(noteID: $0) }
        )) {
            if model.notes.isEmpty {
                ContentUnavailableView("Create your first note", systemImage: "square.and.pencil")
            } else {
                ForEach(model.notes) { note in
                    NoteRow(note: note, objectCount: model.objectCounts[note.id] ?? 0)
                        .tag(Optional(note.id))
                }
            }
        }
        .navigationTitle("Notes")
        .toolbar {
            ToolbarItemGroup {
                Button {
                    Task { await model.createNote() }
                } label: {
                    Image(systemName: "square.and.pencil")
                }
                if model.selectedFilter == .trash {
                    Button {
                        Task { await model.restoreSelectedNote() }
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .disabled(model.selectedNoteID == nil)
                } else {
                    Button(role: .destructive) {
                        Task { await model.softDeleteSelectedNote() }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .disabled(model.selectedNoteID == nil)
                }

                Button {
                    Task { await model.exportSelectedNote() }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .disabled(model.selectedNoteID == nil)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .vaultTextViewDidPasteImage)) { notification in
            guard let data = notification.userInfo?["data"] as? Data else { return }
            let filename = notification.userInfo?["filename"] as? String ?? "Pasted Image.png"
            let mimeType = notification.userInfo?["mimeType"] as? String ?? "image/png"
            Task { await model.attachPastedImage(data: data, filename: filename, mimeType: mimeType) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .vaultTextViewDidDropFile)) { notification in
            guard let url = notification.userInfo?["url"] as? URL else { return }
            Task { await model.attachDroppedFile(url) }
        }
    }
}

struct NoteRow: View {
    let note: Note
    let objectCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(note.displayTitle)
                    .font(.headline)
                    .lineLimit(1)
                if note.pinned {
                    Image(systemName: "pin.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if objectCount > 0 {
                    Label("\(objectCount)", systemImage: "text.badge.checkmark")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .labelStyle(.titleAndIcon)
                }
            }
            Text(note.preview.isEmpty ? "No additional text" : note.preview)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Text(note.updatedAt, style: .relative)
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 5)
    }
}

struct EditorPane: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if model.selectedNoteID == nil {
                ContentUnavailableView("Create your first note", systemImage: "square.and.pencil")
            } else {
                HStack(spacing: 12) {
                    Spacer()
                    Button {
                        Task { await model.setPinnedSelectedNote(!(model.selectedNote?.pinned ?? false)) }
                    } label: {
                        Image(systemName: (model.selectedNote?.pinned ?? false) ? "pin.fill" : "pin")
                    }
                    .buttonStyle(.borderless)

                    Button {
                        model.showIntelligenceTray.toggle()
                    } label: {
                        Image(systemName: "sparkle.magnifyingglass")
                    }
                    .buttonStyle(.borderless)

                    Button {
                        Task {
                            await model.loadNoteVersions()
                            model.showVersionHistory = true
                        }
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .buttonStyle(.borderless)
                }
                .padding(.horizontal, 32)
                .padding(.top, 14)
                .padding(.bottom, 4)

                HStack(spacing: 8) {
                    TextField("Tags", text: $model.tagDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            Task { await model.saveSelectedNoteTags() }
                        }
                    Button {
                        Task { await model.saveSelectedNoteTags() }
                    } label: {
                        Image(systemName: "tag")
                    }
                    .buttonStyle(.borderless)
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 8)

                if !model.attachments.isEmpty {
                    AttachmentStrip()
                        .padding(.horizontal, 32)
                        .padding(.bottom, 8)
                }

                EditorContainerView(
                    noteID: model.selectedNoteID,
                    title: Binding(
                        get: { model.draftTitle },
                        set: { model.updateDraft(title: $0) }
                    ),
                    body: model.draftBody,
                    preferences: model.editorPreferences,
                    noteTitles: model.notes.map(\.displayTitle),
                    sourceReferenceProvider: { model.sourceReference(for: $0) },
                    onTitleChanged: { model.updateDraft(title: $0) },
                    onBodyChanged: { model.updateDraft(body: $0) },
                    onSelectionChanged: { model.updateEditorSelection($0) }
                )
            }
        }
        .toolbar {
            ToolbarItemGroup {
                Button {
                    Task { await model.analyzeSelectedNote() }
                } label: {
                    Label("Analyze Note", systemImage: "wand.and.stars")
                }
                .disabled(model.selectedNoteID == nil)

                Button {
                    Task { await model.attachImageToSelectedNote() }
                } label: {
                    Label("Attach Image", systemImage: "paperclip")
                }
                .disabled(model.selectedNoteID == nil)
            }
        }
    }
}

struct AttachmentStrip: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(model.attachments) { attachment in
                    Button {
                        model.openAttachment(attachment)
                    } label: {
                        Label(attachment.filename, systemImage: "photo")
                            .lineLimit(1)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .frame(height: 36)
    }
}

struct IntelligenceTray: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Intelligence")
                    .font(.headline)
                Spacer()
                Button {
                    model.showIntelligenceTray = false
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
            }

            Button {
                Task { await model.analyzeSelectedNote() }
            } label: {
                Label("Analyze this note", systemImage: "wand.and.stars")
            }
            .buttonStyle(.bordered)

            Menu {
                ForEach(ProviderRegistry.descriptors) { provider in
                    Button(provider.displayName) {
                        Task { await model.askCurrentNote(provider: provider) }
                    }
                }
            } label: {
                Label("Ask Current Note", systemImage: "text.bubble")
            }
            .disabled(model.selectedNoteID == nil)

            Button {
                model.prepareRewriteSelectedText()
            } label: {
                Label("Rewrite Selected Text", systemImage: "text.quote")
            }
            .buttonStyle(.bordered)
            .disabled((model.editorState.selectedRange?.lengthUTF16 ?? 0) == 0)

            Button {
                Task {
                    await model.loadNoteVersions()
                    model.showVersionHistory = true
                }
            } label: {
                Label("Note History", systemImage: "clock.arrow.circlepath")
            }
            .buttonStyle(.bordered)
            .disabled(model.selectedNoteID == nil)

            if !model.remoteAnswer.isEmpty {
                Text(model.remoteAnswer)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(8)
            }

            if model.localSettings.semanticSearchEnabled {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Related Notes")
                        .font(.subheadline.weight(.semibold))
                    if model.searchResults.isEmpty {
                        Text("Semantic search will enrich results after indexing.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.searchResults.prefix(3)) { result in
                            Button {
                                model.select(noteID: result.id)
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(result.title)
                                    Text(result.snippet)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Divider()

            if model.objects.isEmpty {
                ContentUnavailableView("No source-grounded objects detected in this note yet.", systemImage: "text.badge.checkmark")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(model.objects) { object in
                            ObjectCard(object: object)
                        }
                    }
                }
            }

            Spacer()
        }
        .padding(18)
        .task {
            await model.loadObjects()
        }
    }
}

struct ObjectCard: View {
    @EnvironmentObject private var model: AppModel
    let object: VaultObject

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(object.type.rawValue.capitalized)
                    .font(.caption)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                Spacer()
                Text(object.status.rawValue)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(object.title)
                .font(.headline)
                .lineLimit(2)
            Text(object.summary.isEmpty ? object.sourceQuote : object.summary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(4)

            HStack {
                Button("Accept") {
                    Task { await model.acceptObject(object) }
                }
                Button("Edit") {
                    model.editingObject = object
                }
                Button("Dismiss") {
                    Task { await model.dismissObject(object) }
                }
                Button("Open Source") {
                    model.openSource(for: object)
                }
            }
            .buttonStyle(.borderless)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}

struct ObjectEditView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: VaultObject

    init(object: VaultObject) {
        self._draft = State(initialValue: object)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit Object")
                .font(.headline)
            Picker("Type", selection: $draft.type) {
                ForEach(VaultObjectType.allCases, id: \.self) { type in
                    Text(type.rawValue.capitalized).tag(type)
                }
            }
            TextField("Title", text: $draft.title)
                .textFieldStyle(.roundedBorder)
            TextField("Summary", text: $draft.summary, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(3...6)
            TextField("Source quote", text: $draft.sourceQuote, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...4)
            Spacer()
            HStack {
                Button("Cancel") {
                    dismiss()
                }
                Spacer()
                Button("Save") {
                    Task { await model.saveEditedObject(draft) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
    }
}

struct NoteVersionHistoryView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Note History")
                    .font(.headline)
                Spacer()
                Button("Snapshot") {
                    Task { await model.createManualSnapshot() }
                }
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
            }

            if model.noteVersions.isEmpty {
                ContentUnavailableView("No snapshots yet", systemImage: "clock")
            } else {
                List(model.noteVersions) { version in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(version.reason.replacingOccurrences(of: "_", with: " ").capitalized)
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(version.createdAt, style: .relative)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(version.title.isEmpty ? "Untitled" : version.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(version.body.replacingOccurrences(of: "\n", with: " "))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .lineLimit(3)
                        HStack {
                            Spacer()
                            Button("Restore") {
                                Task {
                                    await model.restoreVersion(version)
                                    dismiss()
                                }
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .padding()
        .task {
            await model.loadNoteVersions()
        }
    }
}

struct RewriteProposalView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var proposed: String
    let proposal: RewriteProposal

    init(proposal: RewriteProposal) {
        self.proposal = proposal
        self._proposed = State(initialValue: proposal.proposed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Rewrite Proposal")
                .font(.headline)

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading) {
                    Text("Original")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ScrollView {
                        Text(proposal.original)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(10)
                    }
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                }
                VStack(alignment: .leading) {
                    Text("Proposed")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextEditor(text: $proposed)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                }
            }

            HStack {
                Button("Cancel") {
                    model.rewriteProposal = nil
                    dismiss()
                }
                Spacer()
                Button("Accept Replacement") {
                    model.rewriteProposal?.proposed = proposed
                    Task { await model.acceptRewriteProposal() }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
    }
}

struct CommandPaletteView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            TextField("Search notes, objects, actions...", text: $model.searchText)
                .textFieldStyle(.roundedBorder)
                .onChange(of: model.searchText) {
                    Task { await model.runSearch() }
                }
                .padding([.top, .horizontal])

            List {
            Button {
                Task { await model.createNote() }
                dismiss()
            } label: {
                Label("New Note", systemImage: "square.and.pencil")
            }

                Button {
                    model.prepareRewriteSelectedText()
                    dismiss()
                } label: {
                    Label("Rewrite Selected Text", systemImage: "text.quote")
                }
                .disabled((model.editorState.selectedRange?.lengthUTF16 ?? 0) == 0)

                Button {
                    Task {
                        await model.loadNoteVersions()
                        model.showVersionHistory = true
                    }
                    dismiss()
                } label: {
                    Label("Note History", systemImage: "clock.arrow.circlepath")
                }

                Button {
                    model.showIntelligenceTray.toggle()
                    dismiss()
                } label: {
                    Label("Toggle Intelligence Tray", systemImage: "sidebar.right")
                }

                Button {
                    Task { await model.importMarkdownFiles() }
                    dismiss()
                } label: {
                    Label("Import Markdown Files", systemImage: "square.and.arrow.down")
                }

                Button {
                    Task { await model.exportSelectedNote() }
                    dismiss()
                } label: {
                    Label("Export Selected Note", systemImage: "square.and.arrow.up")
                }
                .disabled(model.selectedNoteID == nil)

                ForEach(model.searchResults) { result in
                    Button {
                        model.select(noteID: result.id)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading) {
                            Text(result.title)
                            Text(result.snippet)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
            }
        }
    }
}

struct LocalIntelligenceSetupView: View {
    @EnvironmentObject private var model: AppModel

    private var installedCount: Int {
        model.helperModels.filter(\.installed).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "cpu")
                    .font(.system(size: 28))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Local Intelligence")
                        .font(.title2.bold())
                    Text("Bundled runtime. Models download only after you choose them.")
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                LabeledContent("Helper", value: model.helperStatus)
                LabeledContent("Runtime", value: model.helperRuntime)
                if !model.helperModels.isEmpty {
                    LabeledContent("Model packs", value: "\(installedCount) of \(model.helperModels.count) installed")
                }
            }

            GroupBox("Model Packs") {
                VStack(alignment: .leading, spacing: 10) {
                    if model.helperModels.isEmpty {
                        Text("Load the registry to see optional local search and extraction packs.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.helperModels) { helperModel in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(helperModel.displayName)
                                    Text(helperModel.installed ? "Installed" : helperModel.estimatedSize.map { "Available, \($0)" } ?? "Available")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if model.modelDownloadsInProgress.contains(helperModel.id) {
                                    ProgressView()
                                        .controlSize(.small)
                                } else if !helperModel.installed {
                                    Button("Download") {
                                        Task { await model.queueModelDownload(helperModel) }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Spacer()

            HStack {
                Button("Start Helper") {
                    Task { await model.startHelper() }
                }
                Button("Load Registry") {
                    Task {
                        await model.startHelper()
                        await model.loadHelperModels()
                    }
                }
                Spacer()
                Button("Skip") {
                    Task { await model.completeLocalIntelligenceSetup() }
                }
                Button("Done") {
                    Task { await model.completeLocalIntelligenceSetup() }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .task {
            await model.startHelper()
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TabView {
            EditorSettingsView()
                .tabItem {
                    Label("Editor", systemImage: "text.cursor")
                }
            LocalIntelligenceSettingsView()
                .tabItem {
                    Label("Local Intelligence", systemImage: "cpu")
                }
            ProviderSettingsView()
                .tabItem {
                    Label("Providers", systemImage: "network")
                }
        }
        .padding()
    }
}

struct EditorSettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section("Writing Surface") {
                Slider(value: Binding(
                    get: { model.editorPreferences.fontSize },
                    set: {
                        model.editorPreferences.fontSize = $0
                        Task { await model.saveSettings() }
                    }
                ), in: 13...22, step: 1) {
                    Text("Font Size")
                }
                LabeledContent("Font Size", value: "\(Int(model.editorPreferences.fontSize)) pt")

                Picker("Editor Width", selection: Binding(
                    get: { model.editorPreferences.lineWidth },
                    set: {
                        model.editorPreferences.lineWidth = $0
                        Task { await model.saveSettings() }
                    }
                )) {
                    Text("Narrow").tag(680.0)
                    Text("Comfortable").tag(740.0)
                    Text("Wide").tag(860.0)
                }

                Picker("Density", selection: Binding(
                    get: { model.editorPreferences.lineHeightMultiple },
                    set: {
                        model.editorPreferences.lineHeightMultiple = $0
                        Task { await model.saveSettings() }
                    }
                )) {
                    Text("Compact").tag(1.12)
                    Text("Comfortable").tag(1.25)
                    Text("Spacious").tag(1.4)
                }
            }

            Section("Native Text") {
                Toggle("Spellcheck", isOn: Binding(
                    get: { model.editorPreferences.spellcheckEnabled },
                    set: {
                        model.editorPreferences.spellcheckEnabled = $0
                        Task { await model.saveSettings() }
                    }
                ))
                Toggle("Smart Quotes", isOn: Binding(
                    get: { model.editorPreferences.smartQuotesEnabled },
                    set: {
                        model.editorPreferences.smartQuotesEnabled = $0
                        Task { await model.saveSettings() }
                    }
                ))
                Toggle("Smart Dashes", isOn: Binding(
                    get: { model.editorPreferences.smartDashesEnabled },
                    set: {
                        model.editorPreferences.smartDashesEnabled = $0
                        Task { await model.saveSettings() }
                    }
                ))
                LabeledContent("Text System", value: model.editorPreferences.textKitMode == .textKit1 ? "TextKit 1" : "TextKit 2 Experimental")
            }
        }
    }
}

struct LocalIntelligenceSettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section("Semantic Search") {
                LabeledContent("Status", value: model.localSettings.semanticSearchEnabled ? "Enabled" : "Not installed")
                LabeledContent("Helper", value: model.helperStatus)
                LabeledContent("Runtime", value: model.helperRuntime)
                Toggle("Enable semantic search", isOn: Binding(
                    get: { model.localSettings.semanticSearchEnabled },
                    set: {
                        model.localSettings.semanticSearchEnabled = $0
                        Task { await model.saveSettings() }
                    }
                ))
                Button("Rebuild Index") {}
                    .disabled(true)
                Button("Build Fallback Semantic Index") {
                    Task { await model.rebuildSemanticIndex() }
                }
                HStack {
                    Button("Start Local Helper") {
                        Task { await model.startHelper() }
                    }
                    Button("Stop Local Helper") {
                        Task { await model.stopHelper() }
                    }
                }
            }

            Section("Model Packs") {
                if model.helperModels.isEmpty {
                    Button("Load Model Registry") {
                        Task {
                            await model.startHelper()
                            await model.loadHelperModels()
                        }
                    }
                } else {
                    ForEach(model.helperModels) { helperModel in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(helperModel.displayName)
                                Text(helperModel.installed ? "Installed" : "Available")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let detail = helperModel.detail {
                                    Text(detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if let estimatedSize = helperModel.estimatedSize, !helperModel.installed {
                                    Text("Estimated size: \(estimatedSize)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if model.modelDownloadsInProgress.contains(helperModel.id) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Downloading")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else if helperModel.installed {
                                Button("Uninstall") {
                                    Task { await model.queueModelUninstall(helperModel) }
                                }
                            } else {
                                Button("Download") {
                                    Task { await model.queueModelDownload(helperModel) }
                                }
                            }
                        }
                    }
                }
            }

            Section("Object Extraction") {
                LabeledContent("Status", value: model.localSettings.objectExtractionEnabled ? "Enabled" : "Not installed")
                Toggle("Enable object extraction", isOn: Binding(
                    get: { model.localSettings.objectExtractionEnabled },
                    set: {
                        model.localSettings.objectExtractionEnabled = $0
                        Task { await model.saveSettings() }
                    }
                ))
                Button("Analyze Notes") {
                    Task { await model.analyzeSelectedNote() }
                }
            }

            Section("Privacy") {
                Picker("Remote provider mode", selection: Binding(
                    get: { model.localSettings.privacyMode },
                    set: {
                        model.localSettings.privacyMode = $0
                        Task { await model.saveSettings() }
                    }
                )) {
                    Text("Ask Before Sending").tag(PrivacyMode.askBeforeSending)
                    Text("Local Only").tag(PrivacyMode.localOnly)
                    Text("Allowed for Current Space").tag(PrivacyMode.allowedForCurrentSpace)
                    Text("Advanced Manual").tag(PrivacyMode.advancedManual)
                }
            }
        }
    }
}

struct ProviderSettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List(ProviderRegistry.descriptors) { provider in
            ProviderCard(provider: provider)
                .environmentObject(model)
        }
    }
}

struct ProviderCard: View {
    @EnvironmentObject private var model: AppModel
    let provider: ProviderDescriptor
    @State private var apiKey = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(provider.displayName)
                    .font(.headline)
                Spacer()
                Text(provider.requiresAPIKey ? (apiKey.isEmpty ? "Not configured" : "Ready") : "Ready")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("Default model: \(provider.defaultModel)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if provider.requiresAPIKey {
                SecureField("API key stored in Keychain", text: $apiKey)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        model.setProviderKey(apiKey, providerID: provider.id)
                    }
                HStack {
                    Button("Save Key") {
                        model.setProviderKey(apiKey, providerID: provider.id)
                    }
                    Button("Clear") {
                        apiKey = ""
                        model.setProviderKey("", providerID: provider.id)
                    }
                }
            }
            HStack {
                Button("Test Connection") {
                    Task { await model.testProvider(provider) }
                }
                Button("Ask Current Note") {
                    Task { await model.askCurrentNote(provider: provider) }
                }
                .disabled(model.selectedNoteID == nil)
            }
            if let status = model.providerTestStatus[provider.id] {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !model.remoteAnswer.isEmpty {
                Text(model.remoteAnswer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            }
        }
        .padding(.vertical, 8)
        .task {
            apiKey = model.providerKey(providerID: provider.id)
        }
    }
}

struct AppKitRemoteConfirmer: RemoteContextConfirmer {
    func confirmRemoteContext(_ preview: RemoteContextPreview) async -> Bool {
        await MainActor.run {
            let alert = NSAlert()
            alert.messageText = "Send note context to \(preview.providerID)?"
            alert.informativeText = """
            Model: \(preview.modelID)
            Operation: \(preview.operation)

            \(preview.contextPreview)
            """
            alert.addButton(withTitle: "Confirm")
            alert.addButton(withTitle: "Cancel")
            return alert.runModal() == .alertFirstButtonReturn
        }
    }
}
