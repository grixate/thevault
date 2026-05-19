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
print("TheVaultTestHarness: all checks passed")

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

struct RejectingConfirmer: RemoteContextConfirmer {
    func confirmRemoteContext(_ preview: RemoteContextPreview) async -> Bool {
        false
    }
}
