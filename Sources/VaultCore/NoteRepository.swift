import Foundation
import GRDB

public final class NoteRepository: Sendable {
    private let database: VaultDatabase
    private let parser: BlockParser

    public init(database: VaultDatabase, parser: BlockParser = BlockParser()) {
        self.database = database
        self.parser = parser
    }

    public func createNote(title: String = "", body: String = "") async throws -> Note {
        let now = Date()
        let note = Note(title: title, body: body, createdAt: now, updatedAt: now)
        try await upsert(note)
        return note
    }

    public func upsert(_ note: Note) async throws {
        try await database.writer.write { db in
            let existing = try Row.fetchOne(db, sql: "SELECT body_hash, body_revision FROM notes WHERE id = ?", arguments: [note.id])
            let newHash = Hashing.sha256(note.body)
            let oldHash = existing?["body_hash"] as String?
            let oldRevision = (existing?["body_revision"] as Int?) ?? note.bodyRevision
            let revision = oldHash == nil || oldHash == newHash ? oldRevision : oldRevision + 1
            let userVersion = oldHash == nil || oldHash == newHash ? note.userVersion : note.userVersion + 1
            try db.execute(
                sql: """
                INSERT INTO notes (
                  id, title, body, body_format, body_hash, body_revision, content_hash,
                  space_id, pinned, pinned_at, archived, archived_at, is_sensitive,
                  user_version, deleted_at, created_at, updated_at
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                  title = excluded.title,
                  body = excluded.body,
                  body_format = excluded.body_format,
                  body_hash = excluded.body_hash,
                  body_revision = excluded.body_revision,
                  content_hash = excluded.content_hash,
                  space_id = excluded.space_id,
                  pinned = excluded.pinned,
                  pinned_at = excluded.pinned_at,
                  archived = excluded.archived,
                  archived_at = excluded.archived_at,
                  is_sensitive = excluded.is_sensitive,
                  user_version = excluded.user_version,
                  deleted_at = excluded.deleted_at,
                  updated_at = excluded.updated_at
                """,
                arguments: [
                    note.id,
                    note.title,
                    note.body,
                    note.bodyFormat,
                    newHash,
                    revision,
                    newHash,
                    note.spaceID,
                    note.pinned,
                    note.pinnedAt.map(VaultDate.string),
                    note.archived,
                    note.archivedAt.map(VaultDate.string),
                    note.isSensitive,
                    userVersion,
                    note.deletedAt.map(VaultDate.string),
                    VaultDate.string(note.createdAt),
                    VaultDate.string(note.updatedAt)
                ]
            )
            var storedNote = note
            storedNote.bodyHash = newHash
            storedNote.bodyRevision = revision
            storedNote.userVersion = userVersion
            try self.replaceBlocks(for: storedNote, db: db)
        }
    }

    public func allNotes(includeDeleted: Bool = false, onlyDeleted: Bool = false, spaceID: String? = nil, tagID: String? = nil, pinnedOnly: Bool = false) async throws -> [Note] {
        try await database.writer.read { db in
            var clauses: [String] = []
            var arguments: StatementArguments = []
            if onlyDeleted {
                clauses.append("deleted_at IS NOT NULL")
            } else if !includeDeleted {
                clauses.append("deleted_at IS NULL")
            }
            if let spaceID {
                clauses.append("space_id = ?")
                arguments += [spaceID]
            }
            if pinnedOnly {
                clauses.append("pinned = 1")
            }
            if let tagID {
                clauses.append("id IN (SELECT note_id FROM note_tags WHERE tag_id = ?)")
                arguments += [tagID]
            }
            let filter = clauses.isEmpty ? "" : "WHERE \(clauses.joined(separator: " AND "))"
            let rows = try Row.fetchAll(db, sql: """
                SELECT * FROM notes \(filter)
                ORDER BY pinned DESC, updated_at DESC
                """, arguments: arguments)
            return rows.map(Self.note(from:))
        }
    }

    public func note(id: String) async throws -> Note? {
        try await database.writer.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM notes WHERE id = ?", arguments: [id]).map(Self.note(from:))
        }
    }

    public func softDelete(noteID: String) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: "UPDATE notes SET deleted_at = ?, updated_at = ? WHERE id = ?",
                arguments: [VaultDate.string(Date()), VaultDate.string(Date()), noteID]
            )
        }
    }

    public func restore(noteID: String) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: "UPDATE notes SET deleted_at = NULL, updated_at = ? WHERE id = ?",
                arguments: [VaultDate.string(Date()), noteID]
            )
        }
    }

    public func setPinned(noteID: String, pinned: Bool) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: "UPDATE notes SET pinned = ?, pinned_at = ?, updated_at = ? WHERE id = ?",
                arguments: [pinned, pinned ? VaultDate.string(Date()) : nil, VaultDate.string(Date()), noteID]
            )
        }
    }

    public func move(noteID: String, toSpaceID spaceID: String?) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: "UPDATE notes SET space_id = ?, updated_at = ? WHERE id = ?",
                arguments: [spaceID, VaultDate.string(Date()), noteID]
            )
        }
    }

    public func setSensitive(noteID: String, isSensitive: Bool) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: "UPDATE notes SET is_sensitive = ?, updated_at = ? WHERE id = ?",
                arguments: [isSensitive, VaultDate.string(Date()), noteID]
            )
        }
    }

    public func blocks(noteID: String) async throws -> [Block] {
        try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM blocks WHERE note_id = ? AND deleted_at IS NULL ORDER BY sort_index", arguments: [noteID])
                .map(Self.block(from:))
        }
    }

    public func objectCounts(noteIDs: [String]) async throws -> [String: Int] {
        guard !noteIDs.isEmpty else { return [:] }
        return try await database.writer.read { db in
            var counts: [String: Int] = [:]
            for noteID in noteIDs {
                counts[noteID] = try Int.fetchOne(
                    db,
                    sql: "SELECT COUNT(*) FROM objects WHERE source_note_id = ? AND status NOT IN ('dismissed', 'invalid')",
                    arguments: [noteID]
                ) ?? 0
            }
            return counts
        }
    }

    public func markObjectsStaleForChangedBlocks(noteID: String, newBlocks: [Block]) async throws {
        try await database.writer.write { db in
            let oldRows = try Row.fetchAll(db, sql: "SELECT id, content_hash FROM blocks WHERE note_id = ?", arguments: [noteID])
            let oldHashes = Dictionary(uniqueKeysWithValues: oldRows.map { ($0["id"] as String, $0["content_hash"] as String) })
            let changedIDs = newBlocks.compactMap { block -> String? in
                guard let oldHash = oldHashes[block.id], oldHash != block.contentHash else { return nil }
                return block.id
            }
            guard !changedIDs.isEmpty else { return }
            for blockID in changedIDs {
                try db.execute(
                    sql: """
                    UPDATE objects
                    SET status = 'stale', updated_at = ?
                    WHERE source_block_id = ?
                      AND status IN ('proposed', 'accepted', 'edited')
                    """,
                    arguments: [VaultDate.string(Date()), blockID]
                )
            }
        }
    }

    private func replaceBlocks(for note: Note, db: Database) throws {
        let existing = try Row.fetchAll(db, sql: "SELECT * FROM blocks WHERE note_id = ? AND deleted_at IS NULL ORDER BY sort_index", arguments: [note.id])
            .map(Self.block(from:))
        let newBlocks = parser.parse(note: note, existingBlocks: existing)
        let oldHashes = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0.contentHash) })
        let newBlockIDs = Set(newBlocks.map(\.id))
        let changedIDs = newBlocks.compactMap { block -> String? in
            guard let oldHash = oldHashes[block.id], oldHash != block.contentHash else { return nil }
            return block.id
        }
        let removedIDs = existing.map(\.id).filter { !newBlockIDs.contains($0) }

        for block in newBlocks {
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
                    block.id,
                    block.noteID,
                    block.type.rawValue,
                    block.text,
                    block.sortIndex,
                    block.contentHash,
                    block.headingPath,
                    VaultDate.string(block.createdAt),
                    VaultDate.string(block.updatedAt),
                    block.startUTF16,
                    block.lengthUTF16,
                    block.ordinal,
                    block.bodyRevision,
                    block.deletedAt.map(VaultDate.string)
                ]
            )
        }

        for blockID in changedIDs + removedIDs {
            try db.execute(
                sql: """
                UPDATE objects
                SET status = 'stale', updated_at = ?
                WHERE source_block_id = ?
                  AND status IN ('proposed', 'accepted', 'edited')
                """,
                arguments: [VaultDate.string(Date()), blockID]
            )
        }

        for blockID in removedIDs {
            let linkedObjectCount = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM objects WHERE source_block_id = ?",
                arguments: [blockID]
            ) ?? 0
            if linkedObjectCount == 0 {
                try db.execute(sql: "UPDATE blocks SET deleted_at = ? WHERE id = ?", arguments: [VaultDate.string(Date()), blockID])
            }
        }
    }

    static func note(from row: Row) -> Note {
        Note(
            id: row["id"],
            title: row["title"],
            body: row["body"],
            bodyFormat: (row["body_format"] as String?) ?? "markdownish",
            bodyHash: row["body_hash"],
            bodyRevision: row["body_revision"],
            spaceID: row["space_id"],
            pinned: row["pinned"],
            pinnedAt: (row["pinned_at"] as String?).map(VaultDate.date),
            archived: row["archived"],
            archivedAt: (row["archived_at"] as String?).map(VaultDate.date),
            isSensitive: (row["is_sensitive"] as Bool?) ?? false,
            userVersion: (row["user_version"] as Int?) ?? 1,
            deletedAt: (row["deleted_at"] as String?).map(VaultDate.date),
            createdAt: VaultDate.date(row["created_at"]),
            updatedAt: VaultDate.date(row["updated_at"])
        )
    }

    static func block(from row: Row) -> Block {
        Block(
            id: row["id"],
            noteID: row["note_id"],
            type: BlockType(rawValue: row["type"]) ?? .paragraph,
            text: row["text"],
            startUTF16: row["start_utf16"],
            lengthUTF16: row["length_utf16"],
            sortIndex: row["sort_index"],
            ordinal: row["ordinal"],
            bodyRevision: row["body_revision"],
            contentHash: row["content_hash"],
            headingPath: row["heading_path"],
            createdAt: VaultDate.date(row["created_at"]),
            updatedAt: VaultDate.date(row["updated_at"]),
            deletedAt: (row["deleted_at"] as String?).map(VaultDate.date)
        )
    }
}
