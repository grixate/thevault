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
                    model.commandPaletteMode = .search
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
                    model.commandPaletteMode = .command
                    model.showCommandPalette = true
                }
                .keyboardShortcut("k", modifiers: .command)

                Button("Quick Open Note") {
                    model.commandPaletteMode = .quickOpen
                    model.showCommandPalette = true
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Button("Toggle Intelligence Tray") {
                    model.showIntelligenceTray.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])

                Button("Toggle Focus Mode") {
                    model.focusMode.toggle()
                    Task { await model.saveSettings() }
                }
                .keyboardShortcut("f", modifiers: [.command, .option])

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

enum CommandPaletteMode: String {
    case command
    case quickOpen
    case search
}

enum VaultSearchFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case notes = "Notes"
    case decisions = "Decisions"
    case questions = "Questions"
    case tasks = "Tasks"
    case concepts = "Concepts"
    case sources = "Sources"

    var id: String { rawValue }

    var objectType: VaultObjectType? {
        switch self {
        case .all, .notes:
            return nil
        case .decisions:
            return .decision
        case .questions:
            return .question
        case .tasks:
            return .task
        case .concepts:
            return .concept
        case .sources:
            return .source
        }
    }
}

struct ToastItem: Identifiable, Equatable {
    let id = UUID()
    var message: String
}

enum VaultSettingsTab: String, CaseIterable, Identifiable {
    case general = "General"
    case appearance = "Appearance"
    case editor = "Editor"
    case search = "Search"
    case localIntelligence = "Local Intelligence"
    case providers = "Providers"
    case privacy = "Privacy"
    case advanced = "Advanced"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintbrush"
        case .editor: "text.cursor"
        case .search: "magnifyingglass"
        case .localIntelligence: "cpu"
        case .providers: "network"
        case .privacy: "lock.shield"
        case .advanced: "wrench.and.screwdriver"
        }
    }
}

@MainActor
final class RemoteConfirmationRequest: Identifiable {
    let id = UUID()
    let preview: RemoteContextPreview
    private var continuation: CheckedContinuation<Bool, Never>?

    init(preview: RemoteContextPreview, continuation: CheckedContinuation<Bool, Never>) {
        self.preview = preview
        self.continuation = continuation
    }

    func resolve(_ allowed: Bool) {
        continuation?.resume(returning: allowed)
        continuation = nil
    }
}

final class AppRemoteConfirmer: RemoteContextConfirmer, @unchecked Sendable {
    private weak var model: AppModel?

    init(model: AppModel) {
        self.model = model
    }

    func confirmRemoteContext(_ preview: RemoteContextPreview) async -> Bool {
        guard let model else { return false }
        return await model.confirmRemoteContext(preview)
    }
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
    @Published var uiSettings = VaultUISettings()
    @Published var generalSettings = VaultGeneralSettings()
    @Published var searchSettings = VaultSearchSettings()
    @Published var providerSettings = VaultProviderSettings()
    @Published var focusMode = false
    @Published var commandPaletteMode: CommandPaletteMode = .command
    @Published var selectedSearchFilter: VaultSearchFilter = .all
    @Published var selectedSettingsTab: VaultSettingsTab = .general
    @Published var providerRuns: [ProviderRun] = []
    @Published var remoteConfirmationRequest: RemoteConfirmationRequest?
    @Published var toastQueue: [ToastItem] = []
    @Published var diskUsageText = "Not checked"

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
    private var retrievalBuilder: RetrievalContextBuilder?
    private var appLocations: VaultAppDataLocations?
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

    var preferredColorScheme: ColorScheme? {
        switch uiSettings.appearanceMode {
        case .system:
            return nil
        case .light:
            return .light
        case .dark:
            return .dark
        }
    }

    var wordCount: Int {
        draftBody.split { $0.isWhitespace || $0.isNewline }.count
    }

    func bootstrap() async {
        guard database == nil else { return }
        do {
            let database = try VaultDatabase.live()
            self.appLocations = try VaultAppDataLocations.live()
            let vectorStore = SQLiteVectorStore(database: database)
            self.database = database
            self.vectorStore = vectorStore
            let notesRepository = NoteRepository(database: database)
            let searchService = SearchService(database: database, vectorStore: vectorStore)
            let objectStore = ObjectStore(database: database)
            self.notesRepository = notesRepository
            self.spaceRepository = SpaceRepository(database: database)
            self.tagRepository = TagRepository(database: database)
            self.searchService = searchService
            self.objectStore = objectStore
            self.settingsStore = SettingsStore(database: database)
            self.attachmentStore = try AttachmentStore.live(database: database)
            self.providerRunStore = ProviderRunStore(database: database)
            self.editorDraftStore = EditorDraftStore(database: database)
            self.noteVersionStore = NoteVersionStore(database: database)
            self.objectSourceSpanStore = ObjectSourceSpanStore(database: database)
            self.retrievalBuilder = RetrievalContextBuilder(
                notes: notesRepository,
                objects: objectStore,
                search: searchService
            )
            await loadSettings()
            showLocalIntelligenceSetup = false
            await reloadSpaces()
            await reloadTags()
            await reloadNotes(selectFirstIfNeeded: true)
            let status = await helperController.status()
            helperStatus = status.running ? status.message : (localSettings.semanticSearchEnabled ? "Fallback semantic index ready" : "Optional helper stopped")
            refreshDiskUsage()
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
            uiSettings = try await settingsStore.value(
                VaultUISettings.self,
                forKey: "ui_preferences",
                default: VaultUISettings()
            )
            generalSettings = try await settingsStore.value(
                VaultGeneralSettings.self,
                forKey: "general_preferences",
                default: VaultGeneralSettings()
            )
            searchSettings = try await settingsStore.value(
                VaultSearchSettings.self,
                forKey: "search_preferences",
                default: VaultSearchSettings()
            )
            providerSettings = try await settingsStore.value(
                VaultProviderSettings.self,
                forKey: "provider_preferences",
                default: VaultProviderSettings()
            )
            if localSettings.semanticSearchEnabled {
                searchSettings.semanticSearchEnabled = true
            }
            focusMode = uiSettings.focusModeEnabled
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func saveSettings() async {
        guard let settingsStore else { return }
        do {
            try await settingsStore.set(localSettings, forKey: "local_intelligence")
            try await settingsStore.set(editorPreferences, forKey: "editor_preferences")
            uiSettings.focusModeEnabled = focusMode
            try await settingsStore.set(uiSettings, forKey: "ui_preferences")
            try await settingsStore.set(generalSettings, forKey: "general_preferences")
            searchSettings.semanticSearchEnabled = localSettings.semanticSearchEnabled
            try await settingsStore.set(searchSettings, forKey: "search_preferences")
            try await settingsStore.set(providerSettings, forKey: "provider_preferences")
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
                if generalSettings.openLastNoteOnLaunch,
                   let lastSelectedNoteID = generalSettings.lastSelectedNoteID,
                   notes.contains(where: { $0.id == lastSelectedNoteID }) {
                    selectedNoteID = lastSelectedNoteID
                } else {
                    selectedNoteID = notes.first?.id
                }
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
        generalSettings.lastSelectedNoteID = noteID
        Task { await saveSettings() }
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

    func setSelectedNoteSensitive(_ isSensitive: Bool) async {
        guard let selectedNoteID, let notesRepository else { return }
        do {
            try await notesRepository.setSensitive(noteID: selectedNoteID, isSensitive: isSensitive)
            await reloadNotes()
            loadSelectedDraft()
            showToast(isSensitive ? "Note marked sensitive" : "Note sensitivity removed")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func createNote() async {
        guard let notesRepository else { return }
        do {
            var note = try await notesRepository.createNote(title: "", body: "")
            if generalSettings.defaultNewNoteLocation == "current_scope", case .space(let spaceID) = selectedFilter {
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
        guard let searchService, searchSettings.keywordSearchEnabled else { return }
        do {
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else {
                searchResults = []
                return
            }
            let includeNotes = selectedSearchFilter == .all || selectedSearchFilter == .notes
            let includeObjects = selectedSearchFilter != .notes
            var results: [SearchResult] = []
            if includeNotes {
                results.append(contentsOf: try await searchService.search(query, includeSemantic: localSettings.semanticSearchEnabled && searchSettings.semanticSearchEnabled))
            }
            if includeObjects {
                let objectResults = try await objectStore?.searchObjects(query: query) ?? []
                if let type = selectedSearchFilter.objectType {
                    let prefix = "\(type.rawValue.capitalized):"
                    results.append(contentsOf: objectResults.filter { $0.title.hasPrefix(prefix) })
                } else {
                    results.append(contentsOf: objectResults)
                }
            }
            searchResults = results.sorted { $0.score > $1.score }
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

    func createObjectFromSelection(type: VaultObjectType = .idea) async {
        guard let range = EditorCommandController.shared.selectedRange,
              range.lengthUTF16 > 0,
              let selectedNoteID,
              let objectStore else {
            errorMessage = "Select text before creating an object."
            return
        }
        let quote = EditorCommandController.shared.selectedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !quote.isEmpty else {
            errorMessage = "Select text before creating an object."
            return
        }
        if selectedBlocks.isEmpty {
            await loadSelectedBlocks()
        }
        guard let block = selectedBlocks.first(where: { block in
            range.startUTF16 >= block.startUTF16 && range.startUTF16 <= block.startUTF16 + max(block.lengthUTF16, 1)
        }) else {
            errorMessage = "The selection is not attached to a source block yet."
            return
        }
        let object = VaultObject(
            type: type,
            title: String(quote.prefix(90)),
            summary: "",
            sourceNoteID: selectedNoteID,
            sourceBlockID: block.id,
            sourceQuote: quote,
            confidence: 1,
            status: .accepted,
            createdByProvider: "user",
            createdByModel: "manual_selection",
            promptVersion: "manual_object_v1",
            sourceContentHash: block.contentHash
        )
        do {
            try await objectStore.create(object, sourceInputJSON: quote)
            try await objectSourceSpanStore?.upsert(ObjectSourceSpan(
                objectID: object.id,
                noteID: selectedNoteID,
                blockID: block.id,
                quote: quote,
                range: range,
                bodyRevision: block.bodyRevision,
                contentHash: block.contentHash
            ))
            await loadObjects()
            showIntelligenceTray = true
            showToast("Object created from selection")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func openSource(for object: VaultObject) {
        select(noteID: object.sourceNoteID)
        showIntelligenceTray = false
        Task { await highlightSource(for: object) }
    }

    func openSourceForObjectID(_ objectID: String) async {
        do {
            if let object = try await objectStore?.object(id: objectID) {
                openSource(for: object)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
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
        guard isProviderEnabled(descriptor) else {
            providerTestStatus[descriptor.id] = "Provider is disabled"
            return
        }
        if descriptor.capabilities.supportsOffline {
            providerTestStatus[descriptor.id] = descriptor.id == "local_helper" ? helperStatus : "Local placeholder ready"
            return
        }
        do {
            let router = await makeProviderRouter()
            _ = try await router.generate(
                providerID: descriptor.id,
                request: GenerationRequest(
                    model: configuredModel(for: descriptor),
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
        guard isProviderEnabled(descriptor) else {
            errorMessage = "\(descriptor.displayName) is disabled in Provider settings."
            return
        }
        var currentNote = selectedNote
        currentNote.title = draftTitle
        currentNote.body = draftBody
        do {
            let contextPackage = try await retrievalBuilder?.currentNotePackage(note: currentNote, includeObjects: true)
            let prompt = """
            Answer briefly using only this note as context.

            Title: \(currentNote.displayTitle)

            \(contextPackage?.promptText ?? currentNote.body)
            """
            let router = await makeProviderRouter()
            let response = try await router.generate(
                providerID: descriptor.id,
                request: GenerationRequest(
                    model: configuredModel(for: descriptor),
                    prompt: prompt,
                    contextPreview: String((contextPackage?.previewText ?? prompt).prefix(1_500)),
                    sourceTitles: contextPackage?.items.compactMap(\.sourceNoteTitle).uniquePreservingOrder() ?? [currentNote.displayTitle],
                    objectTitles: contextPackage?.items.filter { $0.kind.hasPrefix("object_") }.map(\.title) ?? [],
                    estimatedTokens: contextPackage?.estimatedTokens,
                    includesSensitiveContent: contextPackage?.includesSensitiveContent ?? currentNote.isSensitive
                ),
                currentSpaceAllowsRemote: currentSpaceAllowsRemote(for: currentNote)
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
        let gate = RemotePrivacyGate(mode: localSettings.privacyMode, confirmer: AppRemoteConfirmer(model: self))
        let openAI = ProviderRegistry.descriptors.first { $0.id == "openai" }!
        let openRouter = ProviderRegistry.descriptors.first { $0.id == "openrouter" }!
        let deepSeek = ProviderRegistry.descriptors.first { $0.id == "deepseek" }!
        let kimi = ProviderRegistry.descriptors.first { $0.id == "moonshot_kimi" }!
        let qwen = ProviderRegistry.descriptors.first { $0.id == "alibaba_qwen" }!
        let custom = ProviderRegistry.descriptors.first { $0.id == "custom_openai_compatible" }!
        let localCompatible = ProviderRegistry.descriptors.first { $0.id == "local_openai_compatible" }!
        let cliDescriptor = ProviderRegistry.descriptors.first { $0.id == "cli" }!
        let cliConfiguration = providerConfiguration(for: cliDescriptor)
        let providers: [any ModelProvider] = [
            LocalHelperProvider(client: await helperController.makeClient()),
            StubProvider(descriptor: ProviderRegistry.descriptors.first { $0.id == "apple_foundation_models" }!),
            OpenAICompatibleProvider(configuration: OpenAICompatibleConfiguration(
                providerID: "openai",
                displayName: "OpenAI",
                baseURL: configuredBaseURL(for: openAI),
                apiKey: providerKey(providerID: "openai")
            )),
            AnthropicProvider(apiKey: providerKey(providerID: "anthropic")),
            OpenAICompatibleProvider(configuration: OpenAICompatibleConfiguration(
                providerID: "openrouter",
                displayName: "OpenRouter",
                baseURL: configuredBaseURL(for: openRouter),
                apiKey: providerKey(providerID: "openrouter"),
                defaultHeaders: [
                    "HTTP-Referer": "https://the-vault.local",
                    "X-Title": "The Vault"
                ]
            )),
            OpenAICompatibleProvider(configuration: OpenAICompatibleConfiguration(
                providerID: "deepseek",
                displayName: "DeepSeek",
                baseURL: configuredBaseURL(for: deepSeek),
                apiKey: providerKey(providerID: "deepseek")
            )),
            OpenAICompatibleProvider(configuration: OpenAICompatibleConfiguration(
                providerID: "moonshot_kimi",
                displayName: "Moonshot / Kimi",
                baseURL: configuredBaseURL(for: kimi),
                apiKey: providerKey(providerID: "moonshot_kimi")
            )),
            OpenAICompatibleProvider(configuration: OpenAICompatibleConfiguration(
                providerID: "alibaba_qwen",
                displayName: "Alibaba Cloud / Qwen",
                baseURL: configuredBaseURL(for: qwen),
                apiKey: providerKey(providerID: "alibaba_qwen")
            )),
            OpenAICompatibleProvider(configuration: OpenAICompatibleConfiguration(
                providerID: "custom_openai_compatible",
                displayName: "Custom OpenAI-compatible",
                baseURL: configuredBaseURL(for: custom),
                apiKey: providerKey(providerID: "custom_openai_compatible")
            )),
            OpenAICompatibleProvider(configuration: OpenAICompatibleConfiguration(
                providerID: "local_openai_compatible",
                displayName: "Local OpenAI-compatible",
                baseURL: configuredBaseURL(for: localCompatible),
                apiKey: "local"
            )),
            CLIProvider(configuration: CLIProviderConfiguration(
                id: "cli",
                name: "CLI Adapter",
                command: cliConfiguration.cliCommand,
                args: cliConfiguration.cliArguments.split(separator: " ").map(String.init),
                timeoutMilliseconds: cliConfiguration.cliTimeoutMilliseconds
            ))
        ]
        return ProviderRouter(providers: providers, privacyGate: gate, runStore: providerRunStore)
    }

    func confirmRemoteContext(_ preview: RemoteContextPreview) async -> Bool {
        await withCheckedContinuation { continuation in
            remoteConfirmationRequest = RemoteConfirmationRequest(preview: preview, continuation: continuation)
        }
    }

    func resolveRemoteConfirmation(_ allowed: Bool) {
        remoteConfirmationRequest?.resolve(allowed)
        remoteConfirmationRequest = nil
        if !allowed {
            showToast("Remote request cancelled")
        }
    }

    func loadProviderRuns() async {
        do {
            providerRuns = try await providerRunStore?.recentRuns(limit: 100) ?? []
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clearProviderRuns() async {
        do {
            try await providerRunStore?.clearRuns()
            providerRuns = []
            showToast("Provider history cleared")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func refreshDiskUsage() {
        guard let appLocations else { return }
        let bytes = appLocations.diskUsageBytes()
        diskUsageText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    func exportDiagnostics() async {
        do {
            let locations = try appLocations ?? VaultAppDataLocations.live()
            let url = try DiagnosticsExporter().writeBundle(locations: locations, summary: [
                "helper_status": helperStatus,
                "helper_runtime": helperRuntime,
                "privacy_mode": localSettings.privacyMode.rawValue,
                "semantic_search": "\(localSettings.semanticSearchEnabled)",
                "object_extraction": "\(localSettings.objectExtractionEnabled)",
                "disk_usage": diskUsageText
            ])
            showToast("Diagnostics exported to \(url.lastPathComponent)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func showToast(_ message: String) {
        toastQueue.append(ToastItem(message: message))
    }

    func dismissToast(_ toast: ToastItem) {
        toastQueue.removeAll { $0.id == toast.id }
    }

    func providerConfiguration(for provider: ProviderDescriptor) -> VaultProviderConfiguration {
        var configuration = providerSettings.configurations[provider.id] ?? VaultProviderConfiguration(
            providerID: provider.id,
            enabled: provider.capabilities.supportsOffline,
            baseURL: defaultBaseURL(for: provider.id),
            defaultModel: provider.defaultModel
        )
        if configuration.defaultModel.isEmpty {
            configuration.defaultModel = provider.defaultModel
        }
        if configuration.baseURL.isEmpty {
            configuration.baseURL = defaultBaseURL(for: provider.id)
        }
        return configuration
    }

    func updateProviderConfiguration(_ configuration: VaultProviderConfiguration) {
        providerSettings.configurations[configuration.providerID] = configuration
        Task { await saveSettings() }
    }

    func configuredModel(for descriptor: ProviderDescriptor) -> String {
        providerConfiguration(for: descriptor).defaultModel.isEmpty ? descriptor.defaultModel : providerConfiguration(for: descriptor).defaultModel
    }

    func isProviderEnabled(_ descriptor: ProviderDescriptor) -> Bool {
        providerConfiguration(for: descriptor).enabled || descriptor.capabilities.supportsOffline
    }

    private func defaultBaseURL(for providerID: String) -> String {
        switch providerID {
        case "openai":
            return "https://api.openai.com/v1"
        case "openrouter":
            return "https://openrouter.ai/api/v1"
        case "deepseek":
            return "https://api.deepseek.com"
        case "moonshot_kimi":
            return "https://api.moonshot.ai/v1"
        case "alibaba_qwen":
            return "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case "custom_openai_compatible":
            return "https://api.openai.com/v1"
        case "local_openai_compatible":
            return "http://127.0.0.1:11434/v1"
        default:
            return ""
        }
    }

    private func configuredBaseURL(for descriptor: ProviderDescriptor) -> URL {
        let configuration = providerConfiguration(for: descriptor)
        return URL(string: configuration.baseURL) ?? URL(string: defaultBaseURL(for: descriptor.id)) ?? URL(string: "http://127.0.0.1")!
    }

    private func currentSpaceAllowsRemote(for note: Note) -> Bool {
        if note.isSensitive { return false }
        guard let spaceID = note.spaceID,
              let space = spaces.first(where: { $0.id == spaceID }) else {
            return localSettings.privacyMode == .allowRemote || localSettings.privacyMode == .advancedManual
        }
        if space.isSensitive { return false }
        return space.remotePolicy == "allow_remote" || localSettings.privacyMode == .allowRemote || localSettings.privacyMode == .advancedManual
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
        NavigationSplitView(columnVisibility: Binding(
            get: { model.focusMode ? .detailOnly : .all },
            set: { _ in }
        )) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 260)
        } content: {
            NoteListView()
                .navigationSplitViewColumnWidth(min: 280, ideal: 320, max: 360)
        } detail: {
            MainDetailView()
        }
        .tint(VaultDesign.Colors.accent(model.uiSettings.accentChoice))
        .preferredColorScheme(model.preferredColorScheme)
        .overlay {
            if model.showCommandPalette {
                CommandPaletteOverlay()
                    .environmentObject(model)
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
                    .zIndex(20)
            }
        }
        .sheet(item: $model.editingObject) { object in
            ObjectEditView(object: object)
                .environmentObject(model)
                .frame(width: 480, height: 360)
        }
        .sheet(item: $model.remoteConfirmationRequest, onDismiss: {
            model.resolveRemoteConfirmation(false)
        }) { request in
            RemoteContextConfirmationView(request: request)
                .environmentObject(model)
                .frame(width: 620, height: 560)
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
        .overlay(alignment: .bottomTrailing) {
            VStack(alignment: .trailing, spacing: VaultDesign.Space.xs) {
                ForEach(model.toastQueue) { toast in
                    HStack(spacing: VaultDesign.Space.sm) {
                        Text(toast.message)
                            .font(.callout)
                        Button {
                            model.dismissToast(toast)
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Dismiss notification")
                    }
                    .padding(.horizontal, VaultDesign.Space.md)
                    .padding(.vertical, VaultDesign.Space.sm)
                    .vaultPanel()
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
                    .task {
                        try? await Task.sleep(nanoseconds: 2_800_000_000)
                        model.dismissToast(toast)
                    }
                }
            }
            .padding(VaultDesign.Space.xl)
        }
    }
}

struct MainDetailView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let overlayTray = proxy.size.width < 1_140
            ZStack(alignment: .trailing) {
                if model.showIntelligenceTray && !overlayTray {
                    HStack(spacing: 0) {
                        EditorPane()
                        Divider()
                        IntelligenceTray()
                            .frame(minWidth: 340, idealWidth: 380, maxWidth: 420)
                    }
                } else {
                    EditorPane()
                }

                if model.showIntelligenceTray && overlayTray {
                    Color.black.opacity(0.08)
                        .ignoresSafeArea()
                        .onTapGesture {
                            model.showIntelligenceTray = false
                        }
                    IntelligenceTray()
                        .frame(width: min(max(proxy.size.width * 0.42, 320), 420))
                        .frame(maxHeight: .infinity)
                        .background(VaultDesign.Colors.surfaceElevated)
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(VaultDesign.Colors.borderSubtle)
                                .frame(width: 1)
                        }
                        .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: model.showIntelligenceTray)
        }
    }
}

struct SidebarView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List {
            Section("Quick Access") {
                sidebarButton("All Notes", systemImage: "tray.full", filter: .inbox)
                sidebarButton("Recent", systemImage: "clock", filter: .recent)
                sidebarButton("Pinned", systemImage: "pin", filter: .pinned)
                sidebarButton("Trash", systemImage: "trash", filter: .trash)
            }
            .buttonStyle(.plain)

            Section("Spaces") {
                if model.spaces.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("No spaces yet")
                        Text("Create a space to group notes by project or area.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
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
                        .foregroundStyle(.secondary)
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
                    Text(localStatusLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .help(model.helperStatus)
                Button {
                    Task { await model.startHelper() }
                } label: {
                    Label("Start Helper", systemImage: "play.circle")
                        .font(.caption)
                }
            }
        }
        .navigationTitle("The Vault")
        .toolbar {
            ToolbarItemGroup {
                VaultIconButton(title: "Command Palette", systemImage: "command") {
                    model.commandPaletteMode = .command
                    model.showCommandPalette = true
                }
                VaultIconButton(title: "Search", systemImage: "magnifyingglass") {
                    model.commandPaletteMode = .search
                    model.showCommandPalette = true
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

    private var localStatusLabel: String {
        if model.localSettings.semanticSearchEnabled || model.localSettings.objectExtractionEnabled {
            return model.helperStatus.localizedCaseInsensitiveContains("ok") ? "Local ready" : "Local paused"
        }
        return "Optional"
    }

    private func sidebarButton(_ title: String, systemImage: String, filter: SidebarFilter) -> some View {
        Button {
            model.selectFilter(filter)
        } label: {
            HStack {
                Label(title, systemImage: systemImage)
                Spacer()
                if model.selectedFilter == filter {
                    Image(systemName: "checkmark")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityLabel(title)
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
                VaultEmptyStateView(
                    title: emptyTitle,
                    message: emptyMessage,
                    systemImage: "square.and.pencil",
                    actionTitle: "New Note"
                ) {
                    Task { await model.createNote() }
                }
                .listRowSeparator(.hidden)
                .frame(maxWidth: .infinity)
            } else {
                ForEach(model.notes) { note in
                    NoteRow(note: note, objectCount: model.objectCounts[note.id] ?? 0)
                        .tag(Optional(note.id))
                        .contextMenu {
                            Button(note.pinned ? "Unpin Note" : "Pin Note") {
                                model.select(noteID: note.id)
                                Task { await model.setPinnedSelectedNote(!note.pinned) }
                            }
                            Button("Open Source Objects") {
                                model.select(noteID: note.id)
                                model.showIntelligenceTray = true
                            }
                            Divider()
                            Button("Export Note") {
                                model.select(noteID: note.id)
                                Task { await model.exportSelectedNote() }
                            }
                            Button("Move to Trash", role: .destructive) {
                                model.select(noteID: note.id)
                                Task { await model.softDeleteSelectedNote() }
                            }
                        }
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
                .help("New Note")
                .accessibilityLabel("New Note")
                if model.selectedFilter == .trash {
                    Button {
                        Task { await model.restoreSelectedNote() }
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .disabled(model.selectedNoteID == nil)
                    .help("Restore Note")
                    .accessibilityLabel("Restore Note")
                } else {
                    Button(role: .destructive) {
                        Task { await model.softDeleteSelectedNote() }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .disabled(model.selectedNoteID == nil)
                    .help("Move Note to Trash")
                    .accessibilityLabel("Move Note to Trash")
                }

                Button {
                    Task { await model.exportSelectedNote() }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .disabled(model.selectedNoteID == nil)
                .help("Export Selected Note")
                .accessibilityLabel("Export Selected Note")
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
        .onDeleteCommand {
            if model.selectedFilter == .trash {
                Task { await model.restoreSelectedNote() }
            } else {
                Task { await model.softDeleteSelectedNote() }
            }
        }
        .onMoveCommand { direction in
            guard !model.notes.isEmpty else { return }
            let current = model.selectedNoteID.flatMap { selected in model.notes.firstIndex { $0.id == selected } } ?? 0
            switch direction {
            case .up:
                model.select(noteID: model.notes[max(current - 1, 0)].id)
            case .down:
                model.select(noteID: model.notes[min(current + 1, model.notes.count - 1)].id)
            default:
                break
            }
        }
    }

    private var emptyTitle: String {
        switch model.selectedFilter {
        case .trash:
            return "Trash is empty"
        case .space:
            return "No notes here yet"
        case .tag:
            return "No tagged notes"
        default:
            return "Start with a note"
        }
    }

    private var emptyMessage: String {
        switch model.selectedFilter {
        case .trash:
            return "Deleted notes will appear here until restored or removed later."
        case .space:
            return "Start with a quick thought, draft, or source snippet."
        case .tag:
            return "Tag notes from the editor metadata row to collect them here."
        default:
            return "Capture a thought, draft an idea, or paste a source."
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
                    .font(.callout.weight(.semibold))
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
                        .labelStyle(.iconOnly)
                        .help("\(objectCount) source-grounded objects")
                }
                Spacer()
            }
            Text(note.preview.isEmpty ? "No additional text" : note.preview)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Text(note.updatedAt, style: .relative)
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, VaultDesign.Space.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct EditorPane: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if model.selectedNoteID == nil {
                VaultEmptyStateView(
                    title: "Start with a note",
                    message: "Capture a thought, draft an idea, or paste a source.",
                    systemImage: "square.and.pencil",
                    actionTitle: "New Note"
                ) {
                    Task { await model.createNote() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 12) {
                    if model.focusMode {
                        VaultStatusBadge(text: "Focus", color: .secondary, systemImage: "rectangle.compress.vertical")
                    }
                    Spacer()
                    VaultIconButton(title: (model.selectedNote?.pinned ?? false) ? "Unpin Note" : "Pin Note", systemImage: (model.selectedNote?.pinned ?? false) ? "pin.fill" : "pin") {
                        Task { await model.setPinnedSelectedNote(!(model.selectedNote?.pinned ?? false)) }
                    }

                    VaultIconButton(title: "Toggle Intelligence Tray", systemImage: "sparkle.magnifyingglass") {
                        model.showIntelligenceTray.toggle()
                    }

                    VaultIconButton(title: "Create Object from Selection", systemImage: "quote.opening") {
                        Task { await model.createObjectFromSelection() }
                    }

                    VaultIconButton(title: "Note History", systemImage: "clock.arrow.circlepath") {
                        Task {
                            await model.loadNoteVersions()
                            model.showVersionHistory = true
                        }
                    }
                }
                .padding(.horizontal, VaultDesign.Space.xxl)
                .padding(.top, 14)
                .padding(.bottom, 4)

                HStack(spacing: 8) {
                    TextField("Tags", text: $model.tagDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            Task { await model.saveSelectedNoteTags() }
                        }
                    Toggle("Sensitive", isOn: Binding(
                        get: { model.selectedNote?.isSensitive ?? false },
                        set: { value in
                            Task { await model.setSelectedNoteSensitive(value) }
                        }
                    ))
                    .toggleStyle(.checkbox)
                    .help("Sensitive notes always require explicit remote confirmation and are excluded from automatic remote allowances.")
                    Button {
                        Task { await model.saveSelectedNoteTags() }
                    } label: {
                        Image(systemName: "tag")
                    }
                    .buttonStyle(.borderless)
                    .help("Save Tags")
                    .accessibilityLabel("Save Tags")
                }
                .padding(.horizontal, VaultDesign.Space.xxl)
                .padding(.bottom, 8)

                if !model.attachments.isEmpty {
                    AttachmentStrip()
                        .padding(.horizontal, VaultDesign.Space.xxl)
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

                if model.uiSettings.showWordCount {
                    HStack {
                        Spacer()
                        Text("\(model.wordCount) words")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, VaultDesign.Space.xxl)
                    .padding(.vertical, VaultDesign.Space.xs)
                }
            }
        }
        .toolbar {
            ToolbarItemGroup {
                if !model.focusMode {
                    Button {
                        Task { await model.analyzeSelectedNote() }
                    } label: {
                        Label("Analyze Note", systemImage: "wand.and.stars")
                    }
                    .disabled(model.selectedNoteID == nil)
                    .help("Analyze Note")

                    Button {
                        Task { await model.attachImageToSelectedNote() }
                    } label: {
                        Label("Attach Image", systemImage: "paperclip")
                    }
                    .disabled(model.selectedNoteID == nil)
                    .help("Attach Image")
                }

                Button {
                    model.focusMode.toggle()
                    Task { await model.saveSettings() }
                } label: {
                    Label(model.focusMode ? "Exit Focus Mode" : "Focus Mode", systemImage: model.focusMode ? "rectangle.expand.vertical" : "rectangle.compress.vertical")
                }
                .help(model.focusMode ? "Exit Focus Mode" : "Focus Mode")
            }
        }
    }
}

struct AttachmentStrip: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: VaultDesign.Space.xs) {
                ForEach(model.attachments) { attachment in
                    Button {
                        model.openAttachment(attachment)
                    } label: {
                        Label(attachment.filename, systemImage: "photo")
                            .lineLimit(1)
                    }
                    .buttonStyle(.bordered)
                    .help("Open attachment")
                }
            }
        }
        .frame(height: 36)
    }
}

struct IntelligenceTray: View {
    @EnvironmentObject private var model: AppModel
    @State private var askDraft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: VaultDesign.Space.md) {
            HStack {
                Text("Intelligence")
                    .font(VaultDesign.Typography.heading)
                Spacer()
                VaultStatusBadge(text: model.localSettings.privacyMode == .localOnly ? "Local only" : "Ask remote", color: model.localSettings.privacyMode == .localOnly ? .green : .secondary)
                VaultIconButton(title: "Close Intelligence Tray", systemImage: "xmark") {
                    model.showIntelligenceTray = false
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: VaultDesign.Space.lg) {
                    VaultInspectorSection(title: "Current Note", detail: model.objects.isEmpty ? nil : "\(model.objects.count) objects") {
                        if model.objects.isEmpty {
                            Text("No objects found yet.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            objectSummary
                        }
                        Button {
                            Task { await model.analyzeSelectedNote() }
                        } label: {
                            Label("Analyze note", systemImage: "wand.and.stars")
                        }
                        .buttonStyle(.bordered)
                        .disabled(model.selectedNoteID == nil)
                    }

                    VaultInspectorSection(title: "Extracted Objects") {
                        if model.objects.isEmpty {
                            VaultEmptyStateView(
                                title: model.localSettings.objectExtractionEnabled ? "No objects found" : "Local intelligence is optional",
                                message: model.localSettings.objectExtractionEnabled ? "This note may not contain decisions, questions, or concepts yet." : "The Vault works as a notes app without it. Install local models to extract objects offline.",
                                systemImage: "text.badge.checkmark",
                                actionTitle: model.localSettings.objectExtractionEnabled ? nil : "Install"
                            ) {
                                model.showLocalIntelligenceSetup = true
                            }
                            .frame(maxWidth: .infinity)
                        } else {
                            LazyVStack(alignment: .leading, spacing: VaultDesign.Space.sm) {
                                ForEach(model.objects) { object in
                                    ObjectCard(object: object)
                                }
                            }
                        }
                    }

                    VaultInspectorSection(title: "Related Notes") {
                        if model.localSettings.semanticSearchEnabled {
                            if model.searchResults.isEmpty {
                                Text("Related notes will appear after indexing.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(model.searchResults.prefix(3)) { result in
                                    Button {
                                        model.select(noteID: result.id)
                                    } label: {
                                        VaultCommandResultRow(title: result.title, subtitle: "Related by meaning", systemImage: "doc.text.magnifyingglass", isSelected: false)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        } else {
                            Text("Semantic search is not installed. Keyword notes still work normally.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    VaultInspectorSection(title: "Ask This Note") {
                        TextField("Ask this note...", text: $askDraft)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit {
                                Task { await askDefaultProvider() }
                            }
                        HStack {
                            Menu {
                                ForEach(ProviderRegistry.descriptors) { provider in
                                    Button(provider.displayName) {
                                        Task { await model.askCurrentNote(provider: provider) }
                                    }
                                    .disabled(!model.isProviderEnabled(provider))
                                }
                            } label: {
                                Label("Choose provider", systemImage: "text.bubble")
                            }
                            .disabled(model.selectedNoteID == nil)

                            Button {
                                model.prepareRewriteSelectedText()
                            } label: {
                                Label("Rewrite selection", systemImage: "text.quote")
                            }
                            .disabled((model.editorState.selectedRange?.lengthUTF16 ?? 0) == 0)
                        }
                        if !model.remoteAnswer.isEmpty {
                            Text(model.remoteAnswer)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineLimit(10)
                                .padding(VaultDesign.Space.sm)
                                .background(VaultDesign.Colors.surfacePrimary, in: RoundedRectangle(cornerRadius: VaultDesign.Radius.medium, style: .continuous))
                        }
                    }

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
                }
                .padding(.bottom, VaultDesign.Space.xl)
            }
        }
        .padding(VaultDesign.Space.md)
        .onExitCommand {
            model.showIntelligenceTray = false
        }
        .task {
            await model.loadObjects()
        }
    }

    private var objectSummary: some View {
        let grouped = Dictionary(grouping: model.objects, by: \.type)
        return VStack(alignment: .leading, spacing: VaultDesign.Space.xs) {
            ForEach(VaultObjectType.allCases.filter { grouped[$0]?.isEmpty == false }, id: \.self) { type in
                HStack {
                    VaultObjectTypeBadge(type: type)
                    Spacer()
                    Text("\(grouped[type]?.count ?? 0)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func askDefaultProvider() async {
        let provider = ProviderRegistry.descriptors.first { $0.id == "local_helper" } ?? ProviderRegistry.descriptors[0]
        await model.askCurrentNote(provider: provider)
        askDraft = ""
    }
}

struct ObjectCard: View {
    @EnvironmentObject private var model: AppModel
    let object: VaultObject
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: VaultDesign.Space.xs) {
            HStack {
                VaultObjectTypeBadge(type: object.type)
                Spacer()
                statusBadge
            }
            Text(object.title)
                .font(.callout.weight(.semibold))
                .lineLimit(2)

            Text("\"\(object.sourceQuote)\"")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(expanded ? 6 : 3)

            if expanded && !object.summary.isEmpty {
                Text(object.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(6)
            }

            HStack {
                Button("Accept") {
                    Task { await model.acceptObject(object) }
                }
                .disabled(object.status == .accepted)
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
        .padding(VaultDesign.Space.sm)
        .vaultPanel()
        .onTapGesture {
            expanded.toggle()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(object.type.rawValue.capitalized), \(object.status.rawValue), \(object.title), source quote available")
    }

    private var statusBadge: some View {
        switch object.status {
        case .proposed:
            return VaultStatusBadge(text: "Proposed", color: .secondary)
        case .accepted:
            return VaultStatusBadge(text: "Accepted", color: .green, systemImage: "checkmark")
        case .edited:
            return VaultStatusBadge(text: "Edited", color: .blue, systemImage: "pencil")
        case .stale:
            return VaultStatusBadge(text: "Stale", color: .orange, systemImage: "exclamationmark.triangle")
        case .dismissed:
            return VaultStatusBadge(text: "Dismissed", color: .secondary)
        case .merged:
            return VaultStatusBadge(text: "Merged", color: .teal)
        case .invalid:
            return VaultStatusBadge(text: "Source missing", color: .red, systemImage: "xmark.octagon")
        }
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
                VaultEmptyStateView(
                    title: "No snapshots yet",
                    message: "Manual and recovery snapshots will appear here.",
                    systemImage: "clock",
                    actionTitle: "Snapshot"
                ) {
                    Task { await model.createManualSnapshot() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                    .background(VaultDesign.Colors.surfacePrimary, in: RoundedRectangle(cornerRadius: VaultDesign.Radius.medium, style: .continuous))
                }
                VStack(alignment: .leading) {
                    Text("Proposed")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextEditor(text: $proposed)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .background(VaultDesign.Colors.surfacePrimary, in: RoundedRectangle(cornerRadius: VaultDesign.Radius.medium, style: .continuous))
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

struct CommandPaletteItem: Identifiable {
    enum Section: String, CaseIterable {
        case notes = "Notes"
        case objects = "Objects"
        case actions = "Actions"
        case settings = "Settings"
        case providers = "Providers"
    }

    let id: String
    let section: Section
    let title: String
    let subtitle: String?
    let systemImage: String
    let action: () -> Void
}

struct CommandPaletteOverlay: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @FocusState private var searchFocused: Bool
    @State private var selectedID: String?

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.16)
                .ignoresSafeArea()
                .onTapGesture { close() }

            VStack(spacing: 0) {
                HStack(spacing: VaultDesign.Space.sm) {
                    Image(systemName: model.commandPaletteMode == .search ? "magnifyingglass" : "command")
                        .foregroundStyle(.secondary)
                    TextField(placeholder, text: $model.searchText)
                        .textFieldStyle(.plain)
                        .font(.title3)
                        .focused($searchFocused)
                        .onSubmit { activateSelected() }
                        .onChange(of: model.searchText) {
                            Task { await model.runSearch() }
                            selectedID = nil
                        }
                }
                .padding(VaultDesign.Space.md)

                if model.commandPaletteMode == .search {
                    Picker("Search Filter", selection: $model.selectedSearchFilter) {
                        ForEach(VaultSearchFilter.allCases) { filter in
                            Text(filter.rawValue).tag(filter)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, VaultDesign.Space.md)
                    .padding(.bottom, VaultDesign.Space.sm)
                    .onChange(of: model.selectedSearchFilter) {
                        Task { await model.runSearch() }
                    }
                }

                Divider()

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: VaultDesign.Space.sm) {
                        ForEach(CommandPaletteItem.Section.allCases, id: \.self) { section in
                            let sectionItems = items.filter { $0.section == section }
                            if !sectionItems.isEmpty {
                                VaultSectionHeader(title: section.rawValue)
                                    .padding(.horizontal, VaultDesign.Space.md)
                                    .padding(.top, VaultDesign.Space.xs)
                                ForEach(sectionItems) { item in
                                    Button {
                                        item.action()
                                    } label: {
                                        VaultCommandResultRow(
                                            title: item.title,
                                            subtitle: item.subtitle,
                                            systemImage: item.systemImage,
                                            isSelected: selectedID == item.id
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .onHover { hovering in
                                        if hovering { selectedID = item.id }
                                    }
                                }
                            }
                        }

                        if items.isEmpty {
                            VaultEmptyStateView(
                                title: "No results",
                                message: "Try another query or create a new note.",
                                systemImage: "magnifyingglass",
                                actionTitle: "New Note"
                            ) {
                                Task { await model.createNote() }
                                close()
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(VaultDesign.Space.sm)
                }
                .frame(maxHeight: 460)
            }
            .frame(width: 620)
            .background {
                RoundedRectangle(cornerRadius: VaultDesign.Radius.overlay, style: .continuous)
                    .fill(reduceTransparency ? AnyShapeStyle(VaultDesign.Colors.surfaceElevated) : AnyShapeStyle(.regularMaterial))
            }
            .overlay {
                RoundedRectangle(cornerRadius: VaultDesign.Radius.overlay, style: .continuous)
                    .stroke(VaultDesign.Colors.borderStrong)
            }
            .shadow(color: .black.opacity(0.18), radius: 24, x: 0, y: 18)
            .padding(.top, 72)
            .onAppear {
                searchFocused = true
                if selectedID == nil {
                    selectedID = items.first?.id
                }
            }
            .onExitCommand { close() }
            .onMoveCommand { direction in
                switch direction {
                case .down:
                    moveSelection(1)
                case .up:
                    moveSelection(-1)
                default:
                    break
                }
            }
        }
    }

    private var placeholder: String {
        switch model.commandPaletteMode {
        case .command:
            return "Search notes, objects, actions..."
        case .quickOpen:
            return "Open note..."
        case .search:
            return "Search all notes and objects..."
        }
    }

    private var items: [CommandPaletteItem] {
        var output: [CommandPaletteItem] = []
        let query = model.searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if query.isEmpty {
            output.append(contentsOf: actionItems)
        }
        output.append(contentsOf: noteItems(query: query))
        output.append(contentsOf: objectItems(query: query))
        if model.commandPaletteMode != .quickOpen {
            output.append(contentsOf: settingItems(query: query))
            output.append(contentsOf: providerItems(query: query))
            if !query.isEmpty {
                output.append(contentsOf: actionItems.filter { $0.title.lowercased().contains(query) || ($0.subtitle?.lowercased().contains(query) ?? false) })
            }
        }
        return output
    }

    private var actionItems: [CommandPaletteItem] {
        [
            CommandPaletteItem(id: "action-new-note", section: .actions, title: "New Note", subtitle: "Create a note in the current space or Inbox", systemImage: "square.and.pencil") {
                Task { await model.createNote() }
                close()
            },
            CommandPaletteItem(id: "action-create-object", section: .actions, title: "Create Object from Selection", subtitle: "Use the selected text as an accepted source quote", systemImage: "quote.opening") {
                Task { await model.createObjectFromSelection() }
                close()
            },
            CommandPaletteItem(id: "action-rewrite-selection", section: .actions, title: "Rewrite Selected Text", subtitle: "Prepare a proposal without changing the note", systemImage: "text.quote") {
                model.prepareRewriteSelectedText()
                close()
            },
            CommandPaletteItem(id: "action-toggle-tray", section: .actions, title: "Toggle Intelligence Tray", subtitle: "Show source-grounded objects and related notes", systemImage: "sidebar.right") {
                model.showIntelligenceTray.toggle()
                close()
            },
            CommandPaletteItem(id: "action-focus", section: .actions, title: model.focusMode ? "Exit Focus Mode" : "Focus Mode", subtitle: "Keep the editor primary", systemImage: "rectangle.compress.vertical") {
                model.focusMode.toggle()
                Task { await model.saveSettings() }
                close()
            },
            CommandPaletteItem(id: "action-import", section: .actions, title: "Import Markdown Files", subtitle: "Import files or a folder", systemImage: "square.and.arrow.down") {
                Task { await model.importMarkdownFiles() }
                close()
            },
            CommandPaletteItem(id: "action-export", section: .actions, title: "Export Selected Note", subtitle: "Write the current note as Markdown", systemImage: "square.and.arrow.up") {
                Task { await model.exportSelectedNote() }
                close()
            }
        ]
    }

    private func noteItems(query: String) -> [CommandPaletteItem] {
        let source = query.isEmpty ? model.notes.prefix(5).map { $0 } : model.searchResults.filter { $0.kind == .note }.map { result in
            model.notes.first(where: { $0.id == result.id }) ?? Note(id: result.id, title: result.title, body: result.snippet)
        }
        return source.map { note in
            CommandPaletteItem(id: "note-\(note.id)", section: .notes, title: note.displayTitle, subtitle: note.preview, systemImage: "doc.text") {
                model.select(noteID: note.id)
                close()
            }
        }
    }

    private func objectItems(query: String) -> [CommandPaletteItem] {
        let localObjects = model.objects
            .filter { query.isEmpty || $0.title.lowercased().contains(query) || $0.sourceQuote.lowercased().contains(query) }
            .prefix(8)
            .map { object in
                CommandPaletteItem(id: "object-\(object.id)", section: .objects, title: "\(object.type.rawValue.capitalized): \(object.title)", subtitle: object.sourceQuote, systemImage: "text.badge.checkmark") {
                    model.openSource(for: object)
                    close()
                }
            }
        let searchObjects = model.searchResults
            .filter { $0.kind == .object }
            .map { result in
                CommandPaletteItem(id: "search-object-\(result.id)", section: .objects, title: result.title, subtitle: result.snippet, systemImage: "text.badge.checkmark") {
                    Task { await model.openSourceForObjectID(result.id) }
                    close()
                }
            }
        var seen: Set<String> = []
        return (localObjects + searchObjects).filter { item in
            if seen.contains(item.id) { return false }
            seen.insert(item.id)
            return true
        }
    }

    private func settingItems(query: String) -> [CommandPaletteItem] {
        VaultSettingsTab.allCases
            .filter { query.isEmpty ? false : $0.rawValue.lowercased().contains(query) }
            .map { tab in
                CommandPaletteItem(id: "setting-\(tab.id)", section: .settings, title: tab.rawValue, subtitle: "Open Settings", systemImage: tab.systemImage) {
                    model.selectedSettingsTab = tab
                    NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                    close()
                }
            }
    }

    private func providerItems(query: String) -> [CommandPaletteItem] {
        guard !query.isEmpty else { return [] }
        return ProviderRegistry.descriptors
            .filter { $0.displayName.lowercased().contains(query) }
            .map { provider in
                CommandPaletteItem(id: "provider-\(provider.id)", section: .providers, title: provider.displayName, subtitle: provider.capabilities.supportsOffline ? "Local provider" : "Remote provider, confirmation required", systemImage: provider.capabilities.supportsOffline ? "cpu" : "network") {
                    model.selectedSettingsTab = .providers
                    NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                    close()
                }
            }
    }

    private func moveSelection(_ delta: Int) {
        let all = items
        guard !all.isEmpty else { return }
        let currentIndex = selectedID.flatMap { id in all.firstIndex { $0.id == id } } ?? 0
        let next = min(max(currentIndex + delta, 0), all.count - 1)
        selectedID = all[next].id
    }

    private func activateSelected() {
        let all = items
        let item = selectedID.flatMap { id in all.first { $0.id == id } } ?? all.first
        item?.action()
    }

    private func close() {
        model.showCommandPalette = false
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
        NavigationSplitView {
            List(VaultSettingsTab.allCases, selection: $model.selectedSettingsTab) { tab in
                Label(tab.rawValue, systemImage: tab.systemImage)
                    .tag(tab)
            }
            .navigationTitle("Settings")
            .navigationSplitViewColumnWidth(210)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: VaultDesign.Space.lg) {
                    Text(model.selectedSettingsTab.rawValue)
                        .font(.title2.weight(.semibold))
                    selectedPane
                }
                .padding(VaultDesign.Space.xl)
                .frame(maxWidth: 760, alignment: .leading)
            }
        }
        .task {
            await model.loadProviderRuns()
        }
    }

    @ViewBuilder
    private var selectedPane: some View {
        switch model.selectedSettingsTab {
        case .general:
            GeneralSettingsView()
        case .appearance:
            AppearanceSettingsView()
        case .editor:
            EditorSettingsView()
        case .search:
            SearchSettingsView()
        case .localIntelligence:
            LocalIntelligenceSettingsView()
        case .providers:
            ProviderSettingsView()
        case .privacy:
            PrivacySettingsView()
        case .advanced:
            AdvancedSettingsView()
        }
    }
}

struct SettingsGroup<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    var body: some View {
        GroupBox(title) {
            VStack(alignment: .leading, spacing: VaultDesign.Space.md) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, VaultDesign.Space.xs)
        }
    }
}

struct GeneralSettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        SettingsGroup(title: "Startup") {
            Toggle("Open last note on launch", isOn: Binding(
                get: { model.generalSettings.openLastNoteOnLaunch },
                set: {
                    model.generalSettings.openLastNoteOnLaunch = $0
                    Task { await model.saveSettings() }
                }
            ))
            Picker("Default new note location", selection: Binding(
                get: { model.generalSettings.defaultNewNoteLocation },
                set: {
                    model.generalSettings.defaultNewNoteLocation = $0
                    Task { await model.saveSettings() }
                }
            )) {
                Text("Inbox").tag("inbox")
                Text("Current Space").tag("current_scope")
            }
            TextField("Global quick capture shortcut", text: Binding(
                get: { model.generalSettings.globalQuickCaptureShortcut },
                set: {
                    model.generalSettings.globalQuickCaptureShortcut = $0
                    Task { await model.saveSettings() }
                }
            ))
            .textFieldStyle(.roundedBorder)
            Button("Import Markdown Files") {
                Task { await model.importMarkdownFiles() }
            }
        }
    }
}

struct AppearanceSettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        SettingsGroup(title: "Appearance") {
            Picker("Theme", selection: Binding(
                get: { model.uiSettings.appearanceMode },
                set: {
                    model.uiSettings.appearanceMode = $0
                    Task { await model.saveSettings() }
                }
            )) {
                Text("System").tag(VaultAppearanceMode.system)
                Text("Light").tag(VaultAppearanceMode.light)
                Text("Dark").tag(VaultAppearanceMode.dark)
            }
            Picker("Accent", selection: Binding(
                get: { model.uiSettings.accentChoice },
                set: {
                    model.uiSettings.accentChoice = $0
                    Task { await model.saveSettings() }
                }
            )) {
                Text("Blue").tag(VaultAccentChoice.blue)
                Text("Indigo").tag(VaultAccentChoice.indigo)
                Text("Graphite").tag(VaultAccentChoice.graphite)
            }
            Picker("Editor Width", selection: Binding(
                get: { model.editorPreferences.lineWidth },
                set: {
                    model.editorPreferences.lineWidth = $0
                    model.uiSettings.editorLineWidth = $0
                    Task { await model.saveSettings() }
                }
            )) {
                Text("Narrow").tag(680.0)
                Text("Comfortable").tag(740.0)
                Text("Wide").tag(860.0)
            }
            Toggle("Focus mode", isOn: Binding(
                get: { model.focusMode },
                set: {
                    model.focusMode = $0
                    Task { await model.saveSettings() }
                }
            ))
        }
    }
}

struct EditorSettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: VaultDesign.Space.lg) {
            SettingsGroup(title: "Writing Surface") {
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
                Toggle("Show word count", isOn: Binding(
                    get: { model.uiSettings.showWordCount },
                    set: {
                        model.uiSettings.showWordCount = $0
                        Task { await model.saveSettings() }
                    }
                ))
            }

            SettingsGroup(title: "Native Text") {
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

struct SearchSettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        SettingsGroup(title: "Search") {
            Toggle("Keyword search enabled", isOn: Binding(
                get: { model.searchSettings.keywordSearchEnabled },
                set: {
                    model.searchSettings.keywordSearchEnabled = $0
                    Task { await model.saveSettings() }
                }
            ))
            Toggle("Show result reasons", isOn: Binding(
                get: { model.searchSettings.showResultReasons },
                set: {
                    model.searchSettings.showResultReasons = $0
                    Task { await model.saveSettings() }
                }
            ))
            LabeledContent("Semantic Search", value: model.localSettings.semanticSearchEnabled ? "Enabled" : "Not installed")
            Button("Build Fallback Semantic Index") {
                Task { await model.rebuildSemanticIndex() }
            }
            Button("Open Search") {
                model.commandPaletteMode = .search
                model.showCommandPalette = true
            }
        }
    }
}

struct LocalIntelligenceSettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: VaultDesign.Space.lg) {
            SettingsGroup(title: "Local Intelligence") {
                Text("Local intelligence is optional. Notes, editing, and keyword search work without models.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                LabeledContent("Status", value: model.localSettings.semanticSearchEnabled ? "Enabled" : "Not installed")
                LabeledContent("Helper", value: model.helperStatus)
                LabeledContent("Disk usage", value: model.diskUsageText)
                Button("Refresh Disk Usage") {
                    model.refreshDiskUsage()
                }
                Toggle("Enable semantic search", isOn: Binding(
                    get: { model.localSettings.semanticSearchEnabled },
                    set: {
                        model.localSettings.semanticSearchEnabled = $0
                        Task { await model.saveSettings() }
                    }
                ))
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

            SettingsGroup(title: "Object Extraction") {
                LabeledContent("Status", value: model.localSettings.objectExtractionEnabled ? "Enabled" : "Not installed")
                Toggle("Enable object extraction", isOn: Binding(
                    get: { model.localSettings.objectExtractionEnabled },
                    set: {
                        model.localSettings.objectExtractionEnabled = $0
                        Task { await model.saveSettings() }
                    }
                ))
                Button("Analyze Current Note") {
                    Task { await model.analyzeSelectedNote() }
                }
            }

            SettingsGroup(title: "Model Packs") {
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
        }
    }
}

struct ProviderSettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: VaultDesign.Space.md) {
            Text("External providers can receive note context when you explicitly use them. The Vault will not send notes silently.")
                .font(.callout)
                .foregroundStyle(.secondary)
            ForEach(ProviderRegistry.descriptors) { provider in
                ProviderCard(provider: provider)
                    .environmentObject(model)
                    .vaultPanel()
            }
        }
    }
}

struct ProviderCard: View {
    @EnvironmentObject private var model: AppModel
    let provider: ProviderDescriptor
    @State private var apiKey = ""
    @State private var configuration: VaultProviderConfiguration

    init(provider: ProviderDescriptor) {
        self.provider = provider
        self._configuration = State(initialValue: VaultProviderConfiguration(
            providerID: provider.id,
            enabled: provider.capabilities.supportsOffline,
            defaultModel: provider.defaultModel
        ))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: VaultDesign.Space.sm) {
            HStack {
                Text(provider.displayName)
                    .font(.headline)
                Spacer()
                VaultStatusBadge(
                    text: statusText,
                    color: statusColor
                )
            }
            Text("Default model: \(provider.defaultModel)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack {
                capability("Chat", provider.capabilities.supportsGeneration)
                capability("Structured", provider.capabilities.supportsStructuredOutput)
                capability("Embeddings", provider.capabilities.supportsEmbeddings)
                capability("Streaming", provider.capabilities.supportsStreaming)
                capability("Tools", provider.capabilities.supportsToolUse)
            }
            Toggle("Enabled", isOn: Binding(
                get: { configuration.enabled || provider.capabilities.supportsOffline },
                set: {
                    configuration.enabled = $0
                    model.updateProviderConfiguration(configuration)
                }
            ))
            .disabled(provider.capabilities.supportsOffline)

            TextField("Default model", text: Binding(
                get: { configuration.defaultModel },
                set: { configuration.defaultModel = $0 }
            ))
            .textFieldStyle(.roundedBorder)

            if needsBaseURL {
                TextField("Base URL", text: Binding(
                    get: { configuration.baseURL },
                    set: { configuration.baseURL = $0 }
                ))
                .textFieldStyle(.roundedBorder)
            }

            if provider.id == "cli" {
                TextField("Command path", text: Binding(
                    get: { configuration.cliCommand },
                    set: { configuration.cliCommand = $0 }
                ))
                .textFieldStyle(.roundedBorder)
                TextField("Arguments", text: Binding(
                    get: { configuration.cliArguments },
                    set: { configuration.cliArguments = $0 }
                ))
                .textFieldStyle(.roundedBorder)
                Stepper("Timeout: \(configuration.cliTimeoutMilliseconds / 1_000)s", value: Binding(
                    get: { configuration.cliTimeoutMilliseconds },
                    set: { configuration.cliTimeoutMilliseconds = $0 }
                ), in: 5_000...300_000, step: 5_000)
            }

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
                Button("Save Provider") {
                    if configuration.defaultModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        configuration.defaultModel = provider.defaultModel
                    }
                    model.updateProviderConfiguration(configuration)
                    model.showToast("\(provider.displayName) settings saved")
                }
                Button("Test Connection") {
                    Task { await model.testProvider(provider) }
                }
                Button("Ask Current Note") {
                    Task { await model.askCurrentNote(provider: provider) }
                }
                .disabled(model.selectedNoteID == nil || !model.isProviderEnabled(provider))
            }
            if let status = model.providerTestStatus[provider.id] {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(VaultDesign.Space.sm)
        .task {
            apiKey = model.providerKey(providerID: provider.id)
            configuration = model.providerConfiguration(for: provider)
        }
    }

    private func capability(_ title: String, _ enabled: Bool) -> some View {
        VaultStatusBadge(text: title, color: enabled ? .secondary : .gray.opacity(0.55), systemImage: enabled ? "checkmark" : nil)
    }

    private var needsBaseURL: Bool {
        ["openai", "openrouter", "deepseek", "moonshot_kimi", "alibaba_qwen", "custom_openai_compatible", "local_openai_compatible"].contains(provider.id)
    }

    private var statusText: String {
        if !configuration.enabled && !provider.capabilities.supportsOffline { return "Disabled" }
        if provider.requiresAPIKey && apiKey.isEmpty { return "Needs key" }
        return "Ready"
    }

    private var statusColor: Color {
        if !configuration.enabled && !provider.capabilities.supportsOffline { return .secondary }
        if provider.requiresAPIKey && apiKey.isEmpty { return .orange }
        return .green
    }
}

struct PrivacySettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: VaultDesign.Space.lg) {
            SettingsGroup(title: "Remote Calls") {
                Picker("Mode", selection: Binding(
                    get: { model.localSettings.privacyMode },
                    set: {
                        model.localSettings.privacyMode = $0
                        Task { await model.saveSettings() }
                    }
                )) {
                    Text("Ask Before Sending").tag(PrivacyMode.askBeforeSending)
                    Text("Local Only").tag(PrivacyMode.localOnly)
                    Text("Allowed for Current Space").tag(PrivacyMode.allowedForCurrentSpace)
                    Text("Allow Remote").tag(PrivacyMode.allowRemote)
                    Text("Advanced Manual").tag(PrivacyMode.advancedManual)
                }
                Text("Nothing is sent without permission in Ask Before Sending mode.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            SettingsGroup(title: "Provider Run History") {
                HStack {
                    Button("Refresh") {
                        Task { await model.loadProviderRuns() }
                    }
                    Button("Clear Provider Logs", role: .destructive) {
                        Task { await model.clearProviderRuns() }
                    }
                    .disabled(model.providerRuns.isEmpty)
                }
                if model.providerRuns.isEmpty {
                    Text("No provider runs recorded.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.providerRuns.prefix(20)) { run in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(run.providerID)
                                    .font(.callout.weight(.semibold))
                                VaultStatusBadge(text: run.status, color: run.status == "succeeded" ? .green : (run.status == "cancelled" ? .secondary : .orange))
                                Spacer()
                                Text(run.createdAt, style: .relative)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text("\(run.operation) · \(run.modelID)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let preview = run.inputPreview {
                                Text(preview)
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(2)
                            }
                        }
                        .padding(.vertical, VaultDesign.Space.xs)
                    }
                }
            }
        }
        .task {
            await model.loadProviderRuns()
        }
    }
}

struct AdvancedSettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        SettingsGroup(title: "Technical Details") {
            LabeledContent("Helper runtime", value: model.helperRuntime)
            LabeledContent("Helper status", value: model.helperStatus)
            LabeledContent("Text system", value: model.editorPreferences.textKitMode == .textKit1 ? "TextKit 1" : "TextKit 2 Experimental")
            LabeledContent("Privacy mode", value: model.localSettings.privacyMode.rawValue)
            Button("Export Redacted Diagnostics") {
                Task { await model.exportDiagnostics() }
            }
            Text("Model paths, context size, runtime flags, JSON repair settings, local server port, debug logs, and migration diagnostics live here as they become configurable.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct RemoteContextConfirmationView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showDetails = false
    let request: RemoteConfirmationRequest

    var body: some View {
        VStack(alignment: .leading, spacing: VaultDesign.Space.lg) {
            HStack {
                Image(systemName: "lock.shield")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Review Remote Context")
                        .font(.title3.weight(.semibold))
                    Text("This will send selected note context to \(request.preview.providerID).")
                        .foregroundStyle(.secondary)
                }
            }

            SettingsGroup(title: "Request") {
                LabeledContent("Provider", value: request.preview.providerID)
                LabeledContent("Model", value: request.preview.modelID)
                LabeledContent("Action", value: request.preview.operation)
                LabeledContent("Scope", value: "Current note context")
                LabeledContent("Estimated tokens", value: "\(request.preview.estimatedTokens)")
                if request.preview.includesSensitiveContent {
                    VaultStatusBadge(text: "Sensitive context", color: .orange, systemImage: "exclamationmark.triangle")
                }
                if !request.preview.sourceTitles.isEmpty {
                    LabeledContent("Sources", value: request.preview.sourceTitles.joined(separator: ", "))
                }
                if !request.preview.objectTitles.isEmpty {
                    LabeledContent("Objects", value: request.preview.objectTitles.joined(separator: ", "))
                }
            }

            SettingsGroup(title: "Context Preview") {
                ScrollView {
                    Text(request.preview.contextPreview)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(VaultDesign.Space.sm)
                }
                .frame(minHeight: 180)
                .background(VaultDesign.Colors.surfacePrimary, in: RoundedRectangle(cornerRadius: VaultDesign.Radius.medium, style: .continuous))
                Toggle("Show details", isOn: $showDetails)
                if showDetails {
                    Text("The provider run is logged locally with a context preview and status. API keys stay in Keychain.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            HStack {
                Button("Cancel") {
                    model.resolveRemoteConfirmation(false)
                }
                Spacer()
                Button("Send") {
                    model.resolveRemoteConfirmation(true)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(VaultDesign.Space.xl)
    }
}

extension Array where Element: Hashable {
    func uniquePreservingOrder() -> [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}
