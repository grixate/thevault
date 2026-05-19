import Foundation
import GRDB

public final class NoteVersionStore: Sendable {
    private let database: VaultDatabase

    public init(database: VaultDatabase) {
        self.database = database
    }

    public func createSnapshot(note: Note, reason: String) async throws {
        let version = NoteVersion(
            noteID: note.id,
            title: note.title,
            body: note.body,
            bodyRevision: note.bodyRevision,
            reason: reason
        )
        try await database.writer.write { db in
            try db.execute(
                sql: """
                INSERT INTO note_versions (id, note_id, title, body, body_hash, body_revision, reason, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    version.id,
                    version.noteID,
                    version.title,
                    version.body,
                    version.bodyHash,
                    version.bodyRevision,
                    version.reason,
                    VaultDate.string(version.createdAt)
                ]
            )
        }
    }

    public func versions(noteID: String, limit: Int = 25) async throws -> [NoteVersion] {
        try await database.writer.read { db in
            try Row.fetchAll(
                db,
                sql: "SELECT * FROM note_versions WHERE note_id = ? ORDER BY created_at DESC LIMIT ?",
                arguments: [noteID, limit]
            ).map(Self.version(from:))
        }
    }

    static func version(from row: Row) -> NoteVersion {
        NoteVersion(
            id: row["id"],
            noteID: row["note_id"],
            title: row["title"],
            body: row["body"],
            bodyRevision: row["body_revision"],
            reason: row["reason"],
            createdAt: VaultDate.date(row["created_at"])
        )
    }
}
