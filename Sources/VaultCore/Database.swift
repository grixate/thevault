import Foundation
import GRDB

public final class VaultDatabase: Sendable {
    public let writer: DatabaseWriter

    public init(writer: DatabaseWriter) throws {
        self.writer = writer
        try Self.migrator.migrate(writer)
    }

    public convenience init(path: String) throws {
        var config = Configuration()
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA foreign_keys = ON")
            try db.execute(sql: "PRAGMA journal_mode = WAL")
        }
        try self.init(writer: DatabaseQueue(path: path, configuration: config))
    }

    public static func applicationSupportURL() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let url = base.appendingPathComponent("The Vault", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    public static func live() throws -> VaultDatabase {
        let url = try applicationSupportURL().appendingPathComponent("vault.sqlite")
        return try VaultDatabase(path: url.path)
    }

    public static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1_initial") { db in
            try db.create(table: "notes") { table in
                table.column("id", .text).primaryKey()
                table.column("title", .text).notNull().defaults(to: "")
                table.column("body", .text).notNull().defaults(to: "")
                table.column("space_id", .text)
                table.column("pinned", .boolean).notNull().defaults(to: false)
                table.column("archived", .boolean).notNull().defaults(to: false)
                table.column("deleted_at", .text)
                table.column("created_at", .text).notNull()
                table.column("updated_at", .text).notNull()
            }

            try db.create(table: "blocks") { table in
                table.column("id", .text).primaryKey()
                table.column("note_id", .text).notNull().references("notes", onDelete: .cascade)
                table.column("type", .text).notNull()
                table.column("text", .text).notNull()
                table.column("sort_index", .integer).notNull()
                table.column("content_hash", .text).notNull()
                table.column("heading_path", .text)
                table.column("created_at", .text).notNull()
                table.column("updated_at", .text).notNull()
            }
            try db.create(index: "idx_blocks_note_sort", on: "blocks", columns: ["note_id", "sort_index"])

            try db.execute(sql: """
                CREATE VIRTUAL TABLE note_fts USING fts5(
                  title,
                  body,
                  content='notes',
                  content_rowid='rowid'
                )
                """)
            try db.execute(sql: """
                CREATE TRIGGER notes_ai AFTER INSERT ON notes BEGIN
                  INSERT INTO note_fts(rowid, title, body) VALUES (new.rowid, new.title, new.body);
                END
                """)
            try db.execute(sql: """
                CREATE TRIGGER notes_ad AFTER DELETE ON notes BEGIN
                  INSERT INTO note_fts(note_fts, rowid, title, body) VALUES('delete', old.rowid, old.title, old.body);
                END
                """)
            try db.execute(sql: """
                CREATE TRIGGER notes_au AFTER UPDATE ON notes BEGIN
                  INSERT INTO note_fts(note_fts, rowid, title, body) VALUES('delete', old.rowid, old.title, old.body);
                  INSERT INTO note_fts(rowid, title, body) VALUES (new.rowid, new.title, new.body);
                END
                """)

            try db.create(table: "spaces") { table in
                table.column("id", .text).primaryKey()
                table.column("name", .text).notNull()
                table.column("sort_index", .integer).notNull().defaults(to: 0)
                table.column("created_at", .text).notNull()
                table.column("updated_at", .text).notNull()
            }
            try db.create(table: "tags") { table in
                table.column("id", .text).primaryKey()
                table.column("name", .text).notNull().unique()
                table.column("created_at", .text).notNull()
            }
            try db.create(table: "note_tags") { table in
                table.column("note_id", .text).notNull().references("notes", onDelete: .cascade)
                table.column("tag_id", .text).notNull().references("tags", onDelete: .cascade)
                table.primaryKey(["note_id", "tag_id"])
            }
            try db.create(table: "embeddings") { table in
                table.column("id", .text).primaryKey()
                table.column("owner_type", .text).notNull()
                table.column("owner_id", .text).notNull()
                table.column("model_id", .text).notNull()
                table.column("dimension", .integer).notNull()
                table.column("vector", .blob).notNull()
                table.column("content_hash", .text).notNull()
                table.column("created_at", .text).notNull()
                table.uniqueKey(["owner_type", "owner_id", "model_id"])
            }
            try db.create(table: "objects") { table in
                table.column("id", .text).primaryKey()
                table.column("type", .text).notNull()
                table.column("title", .text).notNull()
                table.column("summary", .text).notNull().defaults(to: "")
                table.column("source_note_id", .text).notNull().references("notes", onDelete: .cascade)
                table.column("source_block_id", .text).notNull().references("blocks", onDelete: .cascade)
                table.column("source_quote", .text).notNull()
                table.column("confidence", .double).notNull()
                table.column("status", .text).notNull()
                table.column("created_by_provider", .text).notNull()
                table.column("created_by_model", .text).notNull()
                table.column("prompt_version", .text).notNull()
                table.column("source_content_hash", .text).notNull()
                table.column("created_at", .text).notNull()
                table.column("updated_at", .text).notNull()
            }
            try db.create(index: "idx_objects_source_block", on: "objects", columns: ["source_block_id"])

            try db.create(table: "object_relations") { table in
                table.column("id", .text).primaryKey()
                table.column("from_object_id", .text).notNull().references("objects", onDelete: .cascade)
                table.column("to_object_id", .text).notNull().references("objects", onDelete: .cascade)
                table.column("relation_type", .text).notNull()
                table.column("confidence", .double).notNull()
                table.column("status", .text).notNull()
                table.column("created_by_provider", .text).notNull()
                table.column("created_by_model", .text).notNull()
                table.column("created_at", .text).notNull()
                table.column("updated_at", .text).notNull()
            }
            try db.create(table: "object_events") { table in
                table.column("id", .text).primaryKey()
                table.column("object_id", .text).references("objects", onDelete: .setNull)
                table.column("event_type", .text).notNull()
                table.column("before_json", .text)
                table.column("after_json", .text)
                table.column("source_input_json", .text)
                table.column("created_at", .text).notNull()
            }
            try db.create(table: "provider_runs") { table in
                table.column("id", .text).primaryKey()
                table.column("provider_id", .text).notNull()
                table.column("model_id", .text).notNull()
                table.column("operation", .text).notNull()
                table.column("input_hash", .text).notNull()
                table.column("input_preview", .text)
                table.column("output_json", .text)
                table.column("status", .text).notNull()
                table.column("error_message", .text)
                table.column("tokens_in", .integer)
                table.column("tokens_out", .integer)
                table.column("duration_ms", .integer)
                table.column("created_at", .text).notNull()
            }
            try db.create(table: "app_settings") { table in
                table.column("key", .text).primaryKey()
                table.column("value_json", .text).notNull()
                table.column("updated_at", .text).notNull()
            }
            try db.create(table: "attachments") { table in
                table.column("id", .text).primaryKey()
                table.column("note_id", .text).notNull().references("notes", onDelete: .cascade)
                table.column("block_id", .text).references("blocks", onDelete: .setNull)
                table.column("filename", .text).notNull()
                table.column("mime_type", .text).notNull()
                table.column("relative_path", .text).notNull()
                table.column("byte_count", .integer).notNull()
                table.column("created_at", .text).notNull()
            }
        }
        return migrator
    }
}
