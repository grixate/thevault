import Foundation
import GRDB

public final class ObjectSourceSpanStore: Sendable {
    private let database: VaultDatabase

    public init(database: VaultDatabase) {
        self.database = database
    }

    public func upsert(_ span: ObjectSourceSpan) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                INSERT INTO object_source_spans (
                  object_id, note_id, block_id, quote, start_utf16, length_utf16,
                  body_revision, content_hash, created_at
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(object_id) DO UPDATE SET
                  note_id = excluded.note_id,
                  block_id = excluded.block_id,
                  quote = excluded.quote,
                  start_utf16 = excluded.start_utf16,
                  length_utf16 = excluded.length_utf16,
                  body_revision = excluded.body_revision,
                  content_hash = excluded.content_hash,
                  created_at = excluded.created_at
                """,
                arguments: [
                    span.objectID,
                    span.noteID,
                    span.blockID,
                    span.quote,
                    span.range.startUTF16,
                    span.range.lengthUTF16,
                    span.bodyRevision,
                    span.contentHash,
                    VaultDate.string(span.createdAt)
                ]
            )
        }
    }

    public func span(objectID: String) async throws -> ObjectSourceSpan? {
        try await database.writer.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM object_source_spans WHERE object_id = ?", arguments: [objectID]).map(Self.span(from:))
        }
    }

    public func validatedSpan(object: VaultObject, block: Block) -> ObjectSourceSpan? {
        guard block.contentHash == object.sourceContentHash,
              let local = TextRange.utf16Range(of: object.sourceQuote, in: block.text) else {
            return nil
        }
        let absolute = BlockRange(startUTF16: block.startUTF16 + local.startUTF16, lengthUTF16: local.lengthUTF16)
        return ObjectSourceSpan(
            objectID: object.id,
            noteID: object.sourceNoteID,
            blockID: object.sourceBlockID,
            quote: object.sourceQuote,
            range: absolute,
            bodyRevision: block.bodyRevision,
            contentHash: block.contentHash
        )
    }

    static func span(from row: Row) -> ObjectSourceSpan {
        ObjectSourceSpan(
            objectID: row["object_id"],
            noteID: row["note_id"],
            blockID: row["block_id"],
            quote: row["quote"],
            range: BlockRange(startUTF16: row["start_utf16"], lengthUTF16: row["length_utf16"]),
            bodyRevision: row["body_revision"],
            contentHash: row["content_hash"],
            createdAt: VaultDate.date(row["created_at"])
        )
    }
}
