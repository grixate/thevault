import Foundation
import GRDB

public final class TagRepository: Sendable {
    private let database: VaultDatabase

    public init(database: VaultDatabase) {
        self.database = database
    }

    public func tags() async throws -> [Tag] {
        try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM tags ORDER BY name")
                .map(Self.tag(from:))
        }
    }

    public func tags(noteID: String) async throws -> [Tag] {
        try await database.writer.read { db in
            try Row.fetchAll(
                db,
                sql: """
                SELECT tags.*
                FROM tags
                JOIN note_tags ON note_tags.tag_id = tags.id
                WHERE note_tags.note_id = ?
                ORDER BY tags.name
                """,
                arguments: [noteID]
            ).map(Self.tag(from:))
        }
    }

    public func setTags(noteID: String, names: [String]) async throws {
        let normalized = names
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " #,\n\t")).lowercased() }
            .filter { !$0.isEmpty }
        let unique = Array(Set(normalized)).sorted()
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM note_tags WHERE note_id = ?", arguments: [noteID])
            for name in unique {
                let tagID: String
                if let existing: String = try String.fetchOne(db, sql: "SELECT id FROM tags WHERE name = ?", arguments: [name]) {
                    tagID = existing
                } else {
                    tagID = VaultID.make("tag")
                    try db.execute(
                        sql: "INSERT INTO tags (id, name, created_at) VALUES (?, ?, ?)",
                        arguments: [tagID, name, VaultDate.string(Date())]
                    )
                }
                try db.execute(
                    sql: "INSERT OR IGNORE INTO note_tags (note_id, tag_id) VALUES (?, ?)",
                    arguments: [noteID, tagID]
                )
            }
        }
    }

    static func tag(from row: Row) -> Tag {
        Tag(
            id: row["id"],
            name: row["name"],
            createdAt: VaultDate.date(row["created_at"])
        )
    }
}
