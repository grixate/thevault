import Foundation
import GRDB
import VaultAI
import VaultCore

enum HarnessFailure: Error, CustomStringConvertible {
    case failed(String)

    var description: String {
        switch self {
        case .failed(let message):
            return message
        }
    }
}

func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() {
        throw HarnessFailure.failed(message)
    }
}

if CommandLine.arguments.contains("--performance") {
    try await runEditorPerformanceSmoke()
} else {
    try testMigrationsCreateRequiredTables()
    try await testNotesPersistAndSearchThroughFTS()
    try testBlockParserKeepsIDsStableForNormalEdits()
    try testUngroundedObjectProposalIsRejected()
    try await testLocalOnlyPrivacyBlocksRemoteProvider()
    try await testObjectSourceChangeMarksExistingObjectStale()
    try await testSemanticSearchFindsRelatedNote()
    try await testAttachmentStorePersistsMetadataAndFile()
    try await testSpacesAndRestoreFlow()
    try await testTagsAssignAndFilterNotes()
    try await testProviderRouterLogsCancelledRemotePreview()
    try testObjectExtractionPayloadDecodesSnakeCase()
    try testFallbackTitleRules()
    try await testEditorFoundationMigrationAndDraftRecovery()
    try testBlockParserSourceRangesAndTypes()
    try testUTF16RangesRoundTripMixedText()
    try await testObjectSourceSpanValidation()
    try await testNoteVersionSnapshotsPersist()
    print("TheVaultTestHarness: all checks passed")
}

func testMigrationsCreateRequiredTables() throws {
        let db = try VaultDatabase(writer: DatabaseQueue())
        let tables = try db.writer.read { database in
            try String.fetchAll(database, sql: "SELECT name FROM sqlite_master WHERE type IN ('table', 'virtual table') ORDER BY name")
        }
        try expect(tables.contains("notes"), "notes table missing")
        try expect(tables.contains("blocks"), "blocks table missing")
        try expect(tables.contains("objects"), "objects table missing")
        try expect(tables.contains("object_events"), "object_events table missing")
        try expect(tables.contains("provider_runs"), "provider_runs table missing")
        try expect(tables.contains("attachments"), "attachments table missing")
}

func testNotesPersistAndSearchThroughFTS() async throws {
        let db = try VaultDatabase(writer: DatabaseQueue())
        let repo = NoteRepository(database: db)
        let search = SearchService(database: db)
        let note = try await repo.createNote(title: "Local models", body: "The Vault should work offline with local intelligence.")

        let fetched = try await repo.note(id: note.id)
        try expect(fetched?.title == "Local models", "note did not persist")

        let results = try await search.search("offline intelligence")
        try expect(results.contains { $0.id == note.id }, "FTS search did not find note")
}

func testBlockParserKeepsIDsStableForNormalEdits() throws {
        let parser = BlockParser()
        let first = Note(id: "note_test", title: "Title", body: "# Heading\nFirst paragraph\n- [ ] Task")
        let blocks = parser.parse(note: first)
        let second = Note(id: "note_test", title: "Title", body: "# Heading\nFirst paragraph edited\n- [ ] Task")
        let reparsed = parser.parse(note: second, existingBlocks: blocks)

        try expect(
            blocks.first(where: { $0.sortIndex == 1 })?.id == reparsed.first(where: { $0.sortIndex == 1 })?.id,
            "edited block ID did not stay stable"
        )
        try expect(
            blocks.first(where: { $0.sortIndex == 2 })?.id == reparsed.first(where: { $0.sortIndex == 2 })?.id,
            "unchanged block ID did not stay stable"
        )
}

func testUngroundedObjectProposalIsRejected() throws {
        let block = Block(noteID: "note_1", type: .paragraph, text: "Decision: The Vault stays local-first.", sortIndex: 0, contentHash: "hash")
        let proposal = ObjectProposal(type: .decision, title: "The Vault is remote-first", summary: "", sourceQuote: "remote-first", confidence: 0.9)
        let result = ObjectValidator().validate(
            proposal: proposal,
            sourceBlock: block,
            sourceNoteID: "note_1",
            provider: "local",
            model: "mock"
        )

        switch result {
        case .accept:
            throw HarnessFailure.failed("ungrounded object proposal was accepted")
        case .reject(let reason):
            try expect(reason == "Quote not found in source block", "unexpected rejection reason")
        }
}

func testLocalOnlyPrivacyBlocksRemoteProvider() async throws {
        let provider = ProviderRegistry.descriptors.first { $0.id == "openai" }!
        let gate = RemotePrivacyGate(mode: .localOnly)
        let allowed = await gate.canSend(provider: provider, model: "gpt", operation: "answer", contextPreview: "secret note")
        try expect(allowed == false, "local-only mode allowed remote provider")
}

func testObjectSourceChangeMarksExistingObjectStale() async throws {
        let db = try VaultDatabase(writer: DatabaseQueue())
        let repo = NoteRepository(database: db)
        let store = ObjectStore(database: db)
        var note = try await repo.createNote(title: "Plan", body: "Decision: The Vault should work offline by default.")
        let block = try await repo.blocks(noteID: note.id).first { $0.type == .paragraph }!
        let object = VaultObject(
            type: .decision,
            title: "The Vault should work offline by default",
            summary: "",
            sourceNoteID: note.id,
            sourceBlockID: block.id,
            sourceQuote: block.text,
            confidence: 0.9,
            status: .accepted,
            createdByProvider: "local",
            createdByModel: "mock",
            promptVersion: "object_extractor_v1",
            sourceContentHash: block.contentHash
        )
        try await store.create(object)

        note.body = "Decision: The Vault should work offline first, with providers optional."
        note.updatedAt = Date()
        try await repo.upsert(note)

        let objects = try await store.objects(noteID: note.id)
        try expect(objects.first?.status == .stale, "source edit did not mark object stale")
}

func testSemanticSearchFindsRelatedNote() async throws {
    let db = try VaultDatabase(writer: DatabaseQueue())
    let repo = NoteRepository(database: db)
    let vectorStore = SQLiteVectorStore(database: db)
    let search = SearchService(database: db, vectorStore: vectorStore)
    let embedder = DeterministicEmbeddingService()
    let note = try await repo.createNote(title: "Offline architecture", body: "Local models should handle private semantic search.")
    let blocks = try await repo.blocks(noteID: note.id)
    for block in blocks {
        try await vectorStore.upsert(EmbeddingRecord(
            ownerType: "block",
            ownerID: block.id,
            modelID: DeterministicEmbeddingService.modelID,
            vector: embedder.embed(block.text),
            contentHash: block.contentHash
        ))
    }
    let results = try await search.search("private local semantic", includeSemantic: true)
    try expect(results.contains { $0.id == note.id }, "semantic fallback did not find related note")
}

func testAttachmentStorePersistsMetadataAndFile() async throws {
    let db = try VaultDatabase(writer: DatabaseQueue())
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let store = AttachmentStore(database: db, rootURL: temp)
    let repo = NoteRepository(database: db)
    let note = try await repo.createNote(title: "Image note", body: "Attached.")
    let data = Data([1, 2, 3, 4])
    let attachment = try await store.save(data: data, filename: "example.png", mimeType: "image/png", noteID: note.id)
    let fetched = try await store.attachments(noteID: note.id)
    try expect(fetched.first?.id == attachment.id, "attachment metadata did not persist")
    try expect(FileManager.default.fileExists(atPath: store.url(for: attachment).path), "attachment file missing")
}

func testSpacesAndRestoreFlow() async throws {
    let db = try VaultDatabase(writer: DatabaseQueue())
    let spaces = SpaceRepository(database: db)
    let repo = NoteRepository(database: db)
    let space = try await spaces.createSpace(name: "Research")
    var note = try await repo.createNote(title: "Inside space", body: "Space-scoped note.")
    note.spaceID = space.id
    try await repo.upsert(note)
    let filtered = try await repo.allNotes(spaceID: space.id)
    try expect(filtered.map(\.id).contains(note.id), "space-filtered notes did not include moved note")
    try await repo.softDelete(noteID: note.id)
    let deleted = try await repo.allNotes(onlyDeleted: true)
    try expect(deleted.contains { $0.id == note.id }, "soft-deleted note missing from trash")
    try await repo.restore(noteID: note.id)
    let restored = try await repo.note(id: note.id)
    try expect(restored?.deletedAt == nil, "restore did not clear deleted_at")
}

func testProviderRouterLogsCancelledRemotePreview() async throws {
    let db = try VaultDatabase(writer: DatabaseQueue())
    let runs = ProviderRunStore(database: db)
    let provider = StubProvider(descriptor: ProviderRegistry.descriptors.first { $0.id == "openai" }!)
    let router = ProviderRouter(
        providers: [provider],
        privacyGate: RemotePrivacyGate(mode: .askBeforeSending, confirmer: RejectingConfirmer()),
        runStore: runs
    )
    do {
        _ = try await router.generate(
            providerID: "openai",
            request: GenerationRequest(model: "gpt-test", prompt: "secret", contextPreview: "secret note context")
        )
        throw HarnessFailure.failed("cancelled remote preview was sent")
    } catch ProviderError.unsupportedOperation {
        let logged = try await runs.recentRuns()
        try expect(logged.first?.status == "cancelled", "cancelled provider run was not logged")
        try expect(logged.first?.inputPreview == "secret note context", "provider run did not keep context preview")
    }
}

func testTagsAssignAndFilterNotes() async throws {
    let db = try VaultDatabase(writer: DatabaseQueue())
    let repo = NoteRepository(database: db)
    let tags = TagRepository(database: db)
    let first = try await repo.createNote(title: "Research", body: "Tagged note")
    _ = try await repo.createNote(title: "Other", body: "Untagged note")
    try await tags.setTags(noteID: first.id, names: ["AI", "#local", "ai"])
    let allTags = try await tags.tags()
    try expect(allTags.map(\.name).contains("ai"), "tag was not created")
    try expect(allTags.map(\.name).contains("local"), "second tag was not created")
    let filtered = try await repo.allNotes(tagID: allTags.first { $0.name == "ai" }?.id)
    try expect(filtered.count == 1 && filtered.first?.id == first.id, "tag-filtered notes returned the wrong set")
}

func testObjectExtractionPayloadDecodesSnakeCase() throws {
    let data = Data(#"{"objects":[{"type":"decision","title":"Stay local-first","summary":"","source_quote":"Decision: Stay local-first","confidence":0.9}]}"#.utf8)
    let payload = try JSONDecoder().decode(ObjectExtractionPayload.self, from: data)
    try expect(payload.objects.first?.sourceQuote == "Decision: Stay local-first", "object extraction payload did not decode source_quote")
}

func testFallbackTitleRules() throws {
    let note = Note(title: "", body: "\n\n### Привет, The Vault\nBody")
    try expect(note.displayTitle == "Привет, The Vault", "fallback title did not strip heading markers")
    let long = Note(title: "", body: String(repeating: "a", count: 100))
    try expect(long.displayTitle.count == 80, "fallback title was not capped")
    try expect(Note(title: "", body: "\n\n").displayTitle == "Untitled", "empty fallback title did not use Untitled")
}

func testEditorFoundationMigrationAndDraftRecovery() async throws {
    let db = try VaultDatabase(writer: DatabaseQueue())
    let columns = try await db.writer.read { database in
        try String.fetchAll(database, sql: "SELECT name FROM pragma_table_info('notes')")
    }
    try expect(columns.contains("body_hash"), "notes.body_hash missing")
    try expect(columns.contains("body_revision"), "notes.body_revision missing")
    try expect(columns.contains("pinned_at"), "notes.pinned_at missing")
    let tables = try await db.writer.read { database in
        try String.fetchAll(database, sql: "SELECT name FROM sqlite_master WHERE type = 'table'")
    }
    try expect(tables.contains("editor_drafts"), "editor_drafts table missing")
    try expect(tables.contains("note_versions"), "note_versions table missing")
    try expect(tables.contains("object_source_spans"), "object_source_spans table missing")

    let repo = NoteRepository(database: db)
    let draftStore = EditorDraftStore(database: db)
    let note = try await repo.createNote(title: "Draft", body: "Saved")
    try await draftStore.save(EditorDraft(noteID: note.id, title: "Draft", body: "Unsaved 🧠", bodyRevision: note.bodyRevision))
    let draft = try await draftStore.draft(noteID: note.id)
    try expect(draft?.body == "Unsaved 🧠", "editor draft did not persist")
}

func testBlockParserSourceRangesAndTypes() throws {
    let parser = BlockParser()
    let body = """
    # Heading

    Paragraph one
    continues here.
    - item
    - [ ] task
    > quote
    ```
    let x = 1
    ```
    ![[attachment:att_123]]
    """
    let note = Note(id: "note_ranges", title: "Title", body: body)
    let blocks = parser.parse(note: note)
    try expect(blocks.contains { $0.type == .paragraph && $0.text.contains("continues here") }, "paragraph block did not merge consecutive lines")
    try expect(blocks.contains { $0.type == .listItem }, "list item block missing")
    try expect(blocks.contains { $0.type == .checkbox }, "checkbox block missing")
    try expect(blocks.contains { $0.type == .quote }, "quote block missing")
    try expect(blocks.contains { $0.type == .code }, "code block missing")
    try expect(blocks.contains { $0.type == .attachment }, "attachment block missing")
    let paragraph = try blocks.first { $0.type == .paragraph }.unwrap("paragraph missing")
    try expect(TextRange.safeSubstring(paragraph.range, in: body)?.contains("Paragraph one") == true, "paragraph range did not slice source")
}

func testUTF16RangesRoundTripMixedText() throws {
    let text = "Привет, The Vault\nemoji 🧠✨ inside text\ncafé with accent\nсемантический поиск + local-first AI"
    for quote in ["Привет", "🧠✨", "café", "семантический поиск"] {
        let range = try TextRange.utf16Range(of: quote, in: text).unwrap("quote range missing")
        try expect(TextRange.safeSubstring(range, in: text) == quote, "UTF-16 range failed for \(quote)")
    }
}

func testObjectSourceSpanValidation() async throws {
    let db = try VaultDatabase(writer: DatabaseQueue())
    let repo = NoteRepository(database: db)
    let spanStore = ObjectSourceSpanStore(database: db)
    let note = try await repo.createNote(title: "Source", body: "Decision: Работать offline by default.")
    let block = try await repo.blocks(noteID: note.id).first { $0.type == .paragraph }.unwrap("source block missing")
    let object = VaultObject(
        type: .decision,
        title: "Work offline",
        summary: "",
        sourceNoteID: note.id,
        sourceBlockID: block.id,
        sourceQuote: "Работать offline",
        confidence: 0.9,
        status: .accepted,
        createdByProvider: "local",
        createdByModel: "mock",
        promptVersion: "object_extractor_v1",
        sourceContentHash: block.contentHash
    )
    let span = try spanStore.validatedSpan(object: object, block: block).unwrap("source span was not validated")
    try expect(TextRange.safeSubstring(span.range, in: note.body) == "Работать offline", "object source span did not point to exact quote")
}

func testNoteVersionSnapshotsPersist() async throws {
    let db = try VaultDatabase(writer: DatabaseQueue())
    let repo = NoteRepository(database: db)
    let versions = NoteVersionStore(database: db)
    let note = try await repo.createNote(title: "History", body: "Original body")
    try await versions.createSnapshot(note: note, reason: "manual_snapshot")
    let fetched = try await versions.versions(noteID: note.id)
    try expect(fetched.first?.body == "Original body", "note version body did not persist")
    try expect(fetched.first?.reason == "manual_snapshot", "note version reason did not persist")
}

func runEditorPerformanceSmoke() async throws {
    var results: [(String, Double, Double)] = []
    let parser = BlockParser()
    let largeBody = makeLargeBody(targetCharacters: 120_000)
    let note = Note(id: "note_perf", title: "Performance", body: largeBody)

    let parseMS = try measureMilliseconds {
        let blocks = parser.parse(note: note)
        try expect(blocks.count > 1_000, "large note parse returned too few blocks")
        try expect(blocks.contains { $0.type == .checkbox }, "large note parse missed checkbox blocks")
        try expect(blocks.contains { $0.type == .code }, "large note parse missed code blocks")
    }
    results.append(("parse_120k_chars_ms", parseMS, 700))

    let rangeMS = try measureMilliseconds {
        for _ in 0..<500 {
            let range = try TextRange.utf16Range(of: "семантический поиск", in: largeBody).unwrap("performance quote missing")
            try expect(TextRange.safeSubstring(range, in: largeBody) == "семантический поиск", "performance range round-trip failed")
        }
    }
    results.append(("utf16_quote_500x_ms", rangeMS, 250))

    let db = try VaultDatabase(writer: DatabaseQueue())
    let repo = NoteRepository(database: db)
    let search = SearchService(database: db)
    let upsertMS = try await measureMillisecondsAsync {
        try await repo.upsert(note)
    }
    results.append(("sqlite_upsert_parse_120k_ms", upsertMS, 1_500))

    let searchMS = try await measureMillisecondsAsync {
        let found = try await search.search("semantic local-first offline")
        try expect(found.contains { $0.id == note.id }, "large note FTS search did not find note")
    }
    results.append(("fts_search_120k_ms", searchMS, 250))

    for (name, value, budget) in results {
        print("\(name): \(String(format: "%.2f", value)) / budget \(String(format: "%.0f", budget)) ms")
        try expect(value <= budget, "\(name) exceeded budget: \(value)ms > \(budget)ms")
    }
    print("TheVaultTestHarness: performance smoke passed")
}

func measureMilliseconds(_ work: () throws -> Void) throws -> Double {
    let start = Date()
    try work()
    return Date().timeIntervalSince(start) * 1_000
}

func measureMillisecondsAsync(_ work: () async throws -> Void) async throws -> Double {
    let start = Date()
    try await work()
    return Date().timeIntervalSince(start) * 1_000
}

func makeLargeBody(targetCharacters: Int) -> String {
    let seed = [
        "# Editor performance",
        "The Vault should keep writing local-first and immediate.",
        "Привет, The Vault keeps семантический поиск source ranges stable.",
        "- [ ] Verify checkbox behavior with emoji 🧠✨ inside text.",
        "- Bullet item with https://example.com/a/very/long/link for link styling.",
        "> Quiet quote block for source highlights.",
        "```swift",
        "let editor = \"native\"",
        "```",
        "![[attachment:att_perf]]"
    ].joined(separator: "\n")
    var body = ""
    while body.count < targetCharacters {
        body += seed
        body += "\n\n"
    }
    return body
}

struct RejectingConfirmer: RemoteContextConfirmer {
    func confirmRemoteContext(_ preview: RemoteContextPreview) async -> Bool {
        false
    }
}

extension Optional {
    func unwrap(_ message: String) throws -> Wrapped {
        guard let value = self else { throw HarnessFailure.failed(message) }
        return value
    }
}
