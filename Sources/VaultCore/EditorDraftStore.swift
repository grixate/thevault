import Foundation
import GRDB

public final class EditorDraftStore: Sendable {
    private let database: VaultDatabase

    public init(database: VaultDatabase) {
        self.database = database
    }

    public func save(_ draft: EditorDraft) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                INSERT INTO editor_drafts (note_id, title, body, body_hash, body_revision, updated_at, recovered_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(note_id) DO UPDATE SET
                  title = excluded.title,
                  body = excluded.body,
                  body_hash = excluded.body_hash,
                  body_revision = excluded.body_revision,
                  updated_at = excluded.updated_at,
                  recovered_at = excluded.recovered_at
                """,
                arguments: [
                    draft.noteID,
                    draft.title,
                    draft.body,
                    draft.bodyHash,
                    draft.bodyRevision,
                    VaultDate.string(draft.updatedAt),
                    draft.recoveredAt.map(VaultDate.string)
                ]
            )
        }
    }

    public func draft(noteID: String) async throws -> EditorDraft? {
        try await database.writer.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM editor_drafts WHERE note_id = ?", arguments: [noteID]).map(Self.draft(from:))
        }
    }

    public func markRecovered(noteID: String, at date: Date = Date()) async throws {
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE editor_drafts SET recovered_at = ? WHERE note_id = ?", arguments: [VaultDate.string(date), noteID])
        }
    }

    public func remove(noteID: String) async throws {
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM editor_drafts WHERE note_id = ?", arguments: [noteID])
        }
    }

    static func draft(from row: Row) -> EditorDraft {
        EditorDraft(
            noteID: row["note_id"],
            title: row["title"],
            body: row["body"],
            bodyRevision: row["body_revision"],
            updatedAt: VaultDate.date(row["updated_at"]),
            recoveredAt: (row["recovered_at"] as String?).map(VaultDate.date)
        )
    }
}
