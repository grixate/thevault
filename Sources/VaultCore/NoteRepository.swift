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
            try db.execute(
                sql: """
                INSERT INTO notes (id, title, body, space_id, pinned, archived, deleted_at, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                  title = excluded.title,
                  body = excluded.body,
                  space_id = excluded.space_id,
                  pinned = excluded.pinned,
                  archived = excluded.archived,
                  deleted_at = excluded.deleted_at,
                  updated_at = excluded.updated_at
                """,
                arguments: [
                    note.id,
                    note.title,
                    note.body,
                    note.spaceID,
                    note.pinned,
                    note.archived,
                    note.deletedAt.map(VaultDate.string),
                    VaultDate.string(note.createdAt),
                    VaultDate.string(note.updatedAt)
                ]
            )
            try self.replaceBlocks(for: note, db: db)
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
                sql: "UPDATE notes SET pinned = ?, updated_at = ? WHERE id = ?",
                arguments: [pinned, VaultDate.string(Date()), noteID]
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

    public func blocks(noteID: String) async throws -> [Block] {
        try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM blocks WHERE note_id = ? ORDER BY sort_index", arguments: [noteID])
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
        let existing = try Row.fetchAll(db, sql: "SELECT * FROM blocks WHERE note_id = ? ORDER BY sort_index", arguments: [note.id])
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
                INSERT INTO blocks (id, note_id, type, text, sort_index, content_hash, heading_path, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                  type = excluded.type,
                  text = excluded.text,
                  sort_index = excluded.sort_index,
                  content_hash = excluded.content_hash,
                  heading_path = excluded.heading_path,
                  updated_at = excluded.updated_at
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
                    VaultDate.string(block.updatedAt)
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
                try db.execute(sql: "DELETE FROM blocks WHERE id = ?", arguments: [blockID])
            }
        }
    }

    static func note(from row: Row) -> Note {
        Note(
            id: row["id"],
            title: row["title"],
            body: row["body"],
            spaceID: row["space_id"],
            pinned: row["pinned"],
            archived: row["archived"],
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
            sortIndex: row["sort_index"],
            contentHash: row["content_hash"],
            headingPath: row["heading_path"],
            createdAt: VaultDate.date(row["created_at"]),
            updatedAt: VaultDate.date(row["updated_at"])
        )
    }
}
