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
        migrator.registerMigration("v2_editor_foundation") { db in
            try db.alter(table: "notes") { table in
                table.add(column: "body_hash", .text).notNull().defaults(to: "")
                table.add(column: "body_revision", .integer).notNull().defaults(to: 0)
                table.add(column: "pinned_at", .text)
            }
            try db.alter(table: "blocks") { table in
                table.add(column: "start_utf16", .integer).notNull().defaults(to: 0)
                table.add(column: "length_utf16", .integer).notNull().defaults(to: 0)
                table.add(column: "ordinal", .integer).notNull().defaults(to: 0)
                table.add(column: "body_revision", .integer).notNull().defaults(to: 0)
                table.add(column: "deleted_at", .text)
            }
            try db.create(index: "idx_blocks_note_revision", on: "blocks", columns: ["note_id", "body_revision"])
            try db.create(table: "editor_drafts", ifNotExists: true) { table in
                table.column("note_id", .text).primaryKey().references("notes", onDelete: .cascade)
                table.column("title", .text).notNull().defaults(to: "")
                table.column("body", .text).notNull().defaults(to: "")
                table.column("body_hash", .text).notNull()
                table.column("body_revision", .integer).notNull()
                table.column("updated_at", .text).notNull()
                table.column("recovered_at", .text)
            }
            try db.create(table: "note_versions", ifNotExists: true) { table in
                table.column("id", .text).primaryKey()
                table.column("note_id", .text).notNull().references("notes", onDelete: .cascade)
                table.column("title", .text).notNull().defaults(to: "")
                table.column("body", .text).notNull().defaults(to: "")
                table.column("body_hash", .text).notNull()
                table.column("body_revision", .integer).notNull()
                table.column("reason", .text).notNull()
                table.column("created_at", .text).notNull()
            }
            try db.create(table: "object_source_spans", ifNotExists: true) { table in
                table.column("object_id", .text).primaryKey().references("objects", onDelete: .cascade)
                table.column("note_id", .text).notNull().references("notes", onDelete: .cascade)
                table.column("block_id", .text).notNull().references("blocks", onDelete: .cascade)
                table.column("quote", .text).notNull()
                table.column("start_utf16", .integer).notNull()
                table.column("length_utf16", .integer).notNull()
                table.column("body_revision", .integer).notNull()
                table.column("content_hash", .text).notNull()
                table.column("created_at", .text).notNull()
            }
            try db.create(index: "idx_object_source_spans_note", on: "object_source_spans", columns: ["note_id", "block_id"])

            let rows = try Row.fetchAll(db, sql: "SELECT * FROM notes")
            let parser = BlockParser()
            for row in rows {
                var note = Note(
                    id: row["id"],
                    title: row["title"],
                    body: row["body"],
                    bodyHash: Hashing.sha256(row["body"] as String),
                    bodyRevision: row["body_revision"],
                    spaceID: row["space_id"],
                    pinned: row["pinned"],
                    pinnedAt: (row["pinned_at"] as String?).map(VaultDate.date),
                    archived: row["archived"],
                    deletedAt: (row["deleted_at"] as String?).map(VaultDate.date),
                    createdAt: VaultDate.date(row["created_at"]),
                    updatedAt: VaultDate.date(row["updated_at"])
                )
                if note.bodyHash.isEmpty {
                    note.bodyHash = Hashing.sha256(note.body)
                }
                try db.execute(
                    sql: "UPDATE notes SET body_hash = ?, body_revision = ? WHERE id = ?",
                    arguments: [note.bodyHash, note.bodyRevision, note.id]
                )
                let existing = try Row.fetchAll(db, sql: "SELECT * FROM blocks WHERE note_id = ? ORDER BY sort_index", arguments: [note.id])
                    .map(NoteRepository.block(from:))
                let blocks = parser.parse(note: note, existingBlocks: existing)
                for block in blocks {
                    try db.execute(
                        sql: """
                        INSERT INTO blocks (
                          id, note_id, type, text, sort_index, content_hash, heading_path,
                          created_at, updated_at, start_utf16, length_utf16, ordinal, body_revision, deleted_at
                        )
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        ON CONFLICT(id) DO UPDATE SET
                          type = excluded.type,
                          text = excluded.text,
                          sort_index = excluded.sort_index,
                          content_hash = excluded.content_hash,
                          heading_path = excluded.heading_path,
                          updated_at = excluded.updated_at,
                          start_utf16 = excluded.start_utf16,
                          length_utf16 = excluded.length_utf16,
                          ordinal = excluded.ordinal,
                          body_revision = excluded.body_revision,
                          deleted_at = NULL
                        """,
                        arguments: [
                            block.id, block.noteID, block.type.rawValue, block.text, block.sortIndex,
                            block.contentHash, block.headingPath, VaultDate.string(block.createdAt),
                            VaultDate.string(block.updatedAt), block.startUTF16, block.lengthUTF16,
                            block.ordinal, block.bodyRevision, block.deletedAt.map(VaultDate.string)
                        ]
                    )
                }
            }
        }
        migrator.registerMigration("v3_spec_integrity_and_ai_jobs") { db in
            try db.alter(table: "notes") { table in
                table.add(column: "body_format", .text).notNull().defaults(to: "markdownish")
                table.add(column: "archived_at", .text)
                table.add(column: "is_sensitive", .boolean).notNull().defaults(to: false)
                table.add(column: "user_version", .integer).notNull().defaults(to: 1)
                table.add(column: "content_hash", .text).notNull().defaults(to: "")
            }
            try db.execute(sql: "UPDATE notes SET content_hash = body_hash WHERE content_hash = ''")

            try db.alter(table: "spaces") { table in
                table.add(column: "deleted_at", .text)
                table.add(column: "is_sensitive", .boolean).notNull().defaults(to: false)
                table.add(column: "remote_policy", .text).notNull().defaults(to: "inherit")
            }

            try db.create(table: "embedding_models", ifNotExists: true) { table in
                table.column("id", .text).primaryKey()
                table.column("display_name", .text).notNull()
                table.column("dimension", .integer).notNull()
                table.column("installed", .boolean).notNull().defaults(to: false)
                table.column("created_at", .text).notNull()
                table.column("updated_at", .text).notNull()
            }

            try db.create(table: "ai_jobs", ifNotExists: true) { table in
                table.column("id", .text).primaryKey()
                table.column("kind", .text).notNull()
                table.column("owner_id", .text).notNull()
                table.column("status", .text).notNull()
                table.column("progress", .double).notNull().defaults(to: 0)
                table.column("error_message", .text)
                table.column("created_at", .text).notNull()
                table.column("updated_at", .text).notNull()
                table.column("cancelled_at", .text)
            }
            try db.create(index: "idx_ai_jobs_status", on: "ai_jobs", columns: ["status", "updated_at"], ifNotExists: true)

            try db.create(table: "provider_configs", ifNotExists: true) { table in
                table.column("provider_id", .text).primaryKey()
                table.column("enabled", .boolean).notNull().defaults(to: false)
                table.column("base_url", .text)
                table.column("default_model", .text)
                table.column("capabilities_json", .text)
                table.column("last_tested_at", .text)
                table.column("last_status", .text)
                table.column("updated_at", .text).notNull()
            }

            try db.create(table: "note_snapshots", ifNotExists: true) { table in
                table.column("id", .text).primaryKey()
                table.column("note_id", .text).notNull().references("notes", onDelete: .cascade)
                table.column("title", .text).notNull().defaults(to: "")
                table.column("body", .text).notNull().defaults(to: "")
                table.column("body_hash", .text).notNull()
                table.column("reason", .text).notNull()
                table.column("created_at", .text).notNull()
            }

            try db.create(table: "compiler_runs", ifNotExists: true) { table in
                table.column("id", .text).primaryKey()
                table.column("note_id", .text).references("notes", onDelete: .cascade)
                table.column("block_id", .text).references("blocks", onDelete: .setNull)
                table.column("provider_id", .text).notNull()
                table.column("model_id", .text).notNull()
                table.column("status", .text).notNull()
                table.column("input_hash", .text).notNull()
                table.column("output_json", .text)
                table.column("error_message", .text)
                table.column("created_at", .text).notNull()
                table.column("duration_ms", .integer)
            }

            try db.create(index: "idx_notes_deleted_updated", on: "notes", columns: ["deleted_at", "updated_at"], ifNotExists: true)
            try db.create(index: "idx_notes_space_updated", on: "notes", columns: ["space_id", "updated_at"], ifNotExists: true)
            try db.create(index: "idx_objects_type_status", on: "objects", columns: ["type", "status"], ifNotExists: true)
            try db.create(index: "idx_provider_runs_provider_created", on: "provider_runs", columns: ["provider_id", "created_at"], ifNotExists: true)
        }
        return migrator
    }
}
