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

    public func object(id: String) async throws -> VaultObject? {
        try await database.writer.read { db in
            try Row.fetchOne(
                db,
                sql: "SELECT * FROM objects WHERE id = ?",
                arguments: [id]
            ).map(Self.object(from:))
        }
    }

    public func searchObjects(query: String, limit: Int = 30) async throws -> [SearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let pattern = "%\(trimmed)%"
        return try await database.writer.read { db in
            try Row.fetchAll(
                db,
                sql: """
                SELECT id, type, title, summary, source_quote, updated_at
                FROM objects
                WHERE status != 'dismissed'
                  AND (
                    title LIKE ? COLLATE NOCASE
                    OR summary LIKE ? COLLATE NOCASE
                    OR source_quote LIKE ? COLLATE NOCASE
                    OR type LIKE ? COLLATE NOCASE
                  )
                ORDER BY updated_at DESC
                LIMIT ?
                """,
                arguments: [pattern, pattern, pattern, pattern, limit]
            ).map { row in
                let type: String = row["type"]
                let title: String = row["title"]
                let summary: String = row["summary"]
                let quote: String = row["source_quote"]
                return SearchResult(
                    id: row["id"],
                    kind: .object,
                    title: "\(type.capitalized): \(title)",
                    snippet: summary.isEmpty ? quote : summary,
                    score: 0.8
                )
            }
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

    public func correctionEvents(limit: Int = 500) async throws -> [ObjectCorrectionEvent] {
        try await database.writer.read { db in
            try Row.fetchAll(
                db,
                sql: "SELECT * FROM object_events ORDER BY created_at DESC LIMIT ?",
                arguments: [limit]
            ).map(Self.event(from:))
        }
    }

    public func correctionEventsJSON(limit: Int = 500, redacted: Bool = true) async throws -> String {
        let events = try await correctionEvents(limit: limit)
        let exported = events.map { event in
            ObjectCorrectionEvent(
                id: event.id,
                objectID: event.objectID,
                eventType: event.eventType,
                beforeJSON: redacted ? Self.redactedObjectJSON(event.beforeJSON) : event.beforeJSON,
                afterJSON: redacted ? Self.redactedObjectJSON(event.afterJSON) : event.afterJSON,
                sourceInputJSON: redacted ? Self.redactedObjectJSON(event.sourceInputJSON) : event.sourceInputJSON,
                createdAt: event.createdAt
            )
        }
        let data = try JSONEncoder.vaultPretty.encode(exported)
        return String(data: data, encoding: .utf8) ?? "[]"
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

    static func event(from row: Row) -> ObjectCorrectionEvent {
        ObjectCorrectionEvent(
            id: row["id"],
            objectID: row["object_id"],
            eventType: row["event_type"],
            beforeJSON: row["before_json"],
            afterJSON: row["after_json"],
            sourceInputJSON: row["source_input_json"],
            createdAt: VaultDate.date(row["created_at"])
        )
    }

    private static func redactedObjectJSON(_ json: String?) -> String? {
        guard let json, !json.isEmpty else { return json }
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else {
            return "[redacted]"
        }
        let redacted = redactJSONValue(object)
        guard let redactedData = try? JSONSerialization.data(withJSONObject: redacted, options: [.sortedKeys]) else {
            return "[redacted]"
        }
        return String(data: redactedData, encoding: .utf8)
    }

    private static func redactJSONValue(_ value: Any) -> Any {
        if var dictionary = value as? [String: Any] {
            for key in dictionary.keys {
                if ["body", "text", "title", "summary", "sourceQuote", "source_quote", "sourceInputJSON", "source_input_json"].contains(key) {
                    dictionary[key] = "[redacted]"
                } else {
                    dictionary[key] = redactJSONValue(dictionary[key] as Any)
                }
            }
            return dictionary
        }
        if let array = value as? [Any] {
            return array.map(redactJSONValue)
        }
        if let string = value as? String, string.count > 180 {
            return String(string.prefix(180)) + "..."
        }
        return value
    }
}

private extension JSONEncoder {
    static var vaultPretty: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}
