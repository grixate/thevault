import Foundation
import GRDB

public enum ObjectEventType: String, Codable, CaseIterable, Sendable {
    case objectAccepted = "object_accepted"
    case objectDismissed = "object_dismissed"
    case objectEdited = "object_edited"
    case objectTypeChanged = "object_type_changed"
    case objectTitleChanged = "object_title_changed"
    case objectSummaryChanged = "object_summary_changed"
    case objectSourceQuoteChanged = "object_source_quote_changed"
    case objectMerged = "object_merged"
    case objectMarkedStale = "object_marked_stale"
}

public final class ObjectStore: Sendable {
    private let database: VaultDatabase
    private let encoder = JSONEncoder()

    public init(database: VaultDatabase) {
        self.database = database
        encoder.outputFormatting = [.sortedKeys]
    }

    public func create(_ object: VaultObject, sourceInputJSON: String? = nil) async throws {
        try await database.writer.write { db in
            try self.insert(object, db: db)
            try self.logEvent(
                db: db,
                objectID: object.id,
                eventType: .objectEdited,
                beforeJSON: nil,
                afterJSON: try? String(data: self.encoder.encode(object), encoding: .utf8),
                sourceInputJSON: sourceInputJSON
            )
        }
    }

    public func objects(noteID: String) async throws -> [VaultObject] {
        try await database.writer.read { db in
            try Row.fetchAll(
                db,
                sql: "SELECT * FROM objects WHERE source_note_id = ? AND status != 'dismissed' ORDER BY updated_at DESC",
                arguments: [noteID]
            ).map(Self.object(from:))
        }
    }

    public func updateStatus(objectID: String, status: VaultObjectStatus, eventType: ObjectEventType) async throws {
        try await database.writer.write { db in
            let before = try Row.fetchOne(db, sql: "SELECT * FROM objects WHERE id = ?", arguments: [objectID]).map(Self.object(from:))
            try db.execute(
                sql: "UPDATE objects SET status = ?, updated_at = ? WHERE id = ?",
                arguments: [status.rawValue, VaultDate.string(Date()), objectID]
            )
            let after = try Row.fetchOne(db, sql: "SELECT * FROM objects WHERE id = ?", arguments: [objectID]).map(Self.object(from:))
            try self.logEvent(
                db: db,
                objectID: objectID,
                eventType: eventType,
                beforeJSON: before.flatMap { try? String(data: self.encoder.encode($0), encoding: .utf8) },
                afterJSON: after.flatMap { try? String(data: self.encoder.encode($0), encoding: .utf8) },
                sourceInputJSON: nil
            )
        }
    }

    public func edit(_ object: VaultObject) async throws {
        try await database.writer.write { db in
            let before = try Row.fetchOne(db, sql: "SELECT * FROM objects WHERE id = ?", arguments: [object.id]).map(Self.object(from:))
            try db.execute(
                sql: """
                UPDATE objects
                SET type = ?, title = ?, summary = ?, source_quote = ?, confidence = ?, status = ?, updated_at = ?
                WHERE id = ?
                """,
                arguments: [
                    object.type.rawValue,
                    object.title,
                    object.summary,
                    object.sourceQuote,
                    object.confidence,
                    VaultObjectStatus.edited.rawValue,
                    VaultDate.string(Date()),
                    object.id
                ]
            )
            let after = try Row.fetchOne(db, sql: "SELECT * FROM objects WHERE id = ?", arguments: [object.id]).map(Self.object(from:))
            try self.logEvent(
                db: db,
                objectID: object.id,
                eventType: .objectEdited,
                beforeJSON: before.flatMap { try? String(data: self.encoder.encode($0), encoding: .utf8) },
                afterJSON: after.flatMap { try? String(data: self.encoder.encode($0), encoding: .utf8) },
                sourceInputJSON: nil
            )
        }
    }

    private func insert(_ object: VaultObject, db: Database) throws {
        try db.execute(
            sql: """
            INSERT INTO objects (
              id, type, title, summary, source_note_id, source_block_id, source_quote,
              confidence, status, created_by_provider, created_by_model, prompt_version,
              source_content_hash, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            arguments: [
                object.id,
                object.type.rawValue,
                object.title,
                object.summary,
                object.sourceNoteID,
                object.sourceBlockID,
                object.sourceQuote,
                object.confidence,
                object.status.rawValue,
                object.createdByProvider,
                object.createdByModel,
                object.promptVersion,
                object.sourceContentHash,
                VaultDate.string(object.createdAt),
                VaultDate.string(object.updatedAt)
            ]
        )
    }

    private func logEvent(
        db: Database,
        objectID: String?,
        eventType: ObjectEventType,
        beforeJSON: String?,
        afterJSON: String?,
        sourceInputJSON: String?
    ) throws {
        try db.execute(
            sql: """
            INSERT INTO object_events (id, object_id, event_type, before_json, after_json, source_input_json, created_at)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """,
            arguments: [
                VaultID.make("event"),
                objectID,
                eventType.rawValue,
                beforeJSON,
                afterJSON,
                sourceInputJSON,
                VaultDate.string(Date())
            ]
        )
    }

    static func object(from row: Row) -> VaultObject {
        VaultObject(
            id: row["id"],
            type: VaultObjectType(rawValue: row["type"]) ?? .idea,
            title: row["title"],
            summary: row["summary"],
            sourceNoteID: row["source_note_id"],
            sourceBlockID: row["source_block_id"],
            sourceQuote: row["source_quote"],
            confidence: row["confidence"],
            status: VaultObjectStatus(rawValue: row["status"]) ?? .invalid,
            createdByProvider: row["created_by_provider"],
            createdByModel: row["created_by_model"],
            promptVersion: row["prompt_version"],
            sourceContentHash: row["source_content_hash"],
            createdAt: VaultDate.date(row["created_at"]),
            updatedAt: VaultDate.date(row["updated_at"])
        )
    }
}
