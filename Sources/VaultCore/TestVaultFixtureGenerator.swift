import Foundation

public enum TestVaultFixtureProfile: String, CaseIterable, Codable, Sendable {
    case tiny
    case normal
    case dirty
    case large
}

public struct TestVaultFixtureGenerator: Sendable {
    public init() {}

    @discardableResult
    public func generate(profile: TestVaultFixtureProfile, at directory: URL) async throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let databaseURL = directory.appendingPathComponent("vault.sqlite")
        if FileManager.default.fileExists(atPath: databaseURL.path) {
            try FileManager.default.removeItem(at: databaseURL)
        }
        let database = try VaultDatabase(path: databaseURL.path)
        let notes = NoteRepository(database: database)
        let spaces = SpaceRepository(database: database)
        let objects = ObjectStore(database: database)

        let research = try await spaces.createSpace(name: "Research")
        let inboxCount: Int
        switch profile {
        case .tiny:
            inboxCount = 3
        case .normal:
            inboxCount = 60
        case .dirty:
            inboxCount = 30
        case .large:
            inboxCount = 500
        }

        for index in 0..<inboxCount {
            let title = "Fixture note \(index + 1)"
            let body = body(profile: profile, index: index)
            var note = try await notes.createNote(title: title, body: body)
            if index % 4 == 0 {
                note.spaceID = research.id
            }
            if profile == .dirty && index % 7 == 0 {
                note.isSensitive = true
            }
            try await notes.upsert(note)

            if index % 5 == 0,
               let block = try await notes.blocks(noteID: note.id).first(where: { $0.type == .paragraph }) {
                try await objects.create(VaultObject(
                    type: index % 10 == 0 ? .decision : .question,
                    title: index % 10 == 0 ? "Stay local-first" : "Review fixture note",
                    summary: "Generated fixture object for QA and search checks.",
                    sourceNoteID: note.id,
                    sourceBlockID: block.id,
                    sourceQuote: block.text,
                    confidence: 0.82,
                    status: .accepted,
                    createdByProvider: "fixture",
                    createdByModel: "fixture_v1",
                    promptVersion: "fixture_object_v1",
                    sourceContentHash: block.contentHash
                ))
            }
        }

        return databaseURL
    }

    private func body(profile: TestVaultFixtureProfile, index: Int) -> String {
        let base = """
        # Fixture \(index + 1)

        Decision: The Vault should stay local-first and responsive while indexing happens later.
        Question: How should this note appear in global search?
        - [ ] Verify checkbox behavior for fixture \(index + 1)
        > Source quote for object extraction validation.
        Привет, mixed-language retrieval should keep UTF-16 ranges stable.
        """
        switch profile {
        case .tiny, .normal:
            return base
        case .dirty:
            return base + "\n\nAPI key looking text should stay out of diagnostics: sk-test-redacted-\(index)\n![[attachment:att_missing_\(index)]]"
        case .large:
            return Array(repeating: base, count: 12).joined(separator: "\n\n")
        }
    }
}
