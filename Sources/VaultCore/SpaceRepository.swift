import Foundation
import GRDB

public final class SpaceRepository: Sendable {
    private let database: VaultDatabase

    public init(database: VaultDatabase) {
        self.database = database
    }

    public func spaces() async throws -> [Space] {
        try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM spaces ORDER BY sort_index, name")
                .map(Self.space(from:))
        }
    }

    public func createSpace(name: String) async throws -> Space {
        let nextSort = try await database.writer.read { db in
            try (Int.fetchOne(db, sql: "SELECT COALESCE(MAX(sort_index), -1) + 1 FROM spaces") ?? 0)
        }
        let space = Space(name: name, sortIndex: nextSort)
        try await upsert(space)
        return space
    }

    public func upsert(_ space: Space) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                INSERT INTO spaces (id, name, sort_index, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                  name = excluded.name,
                  sort_index = excluded.sort_index,
                  updated_at = excluded.updated_at
                """,
                arguments: [
                    space.id,
                    space.name,
                    space.sortIndex,
                    VaultDate.string(space.createdAt),
                    VaultDate.string(space.updatedAt)
                ]
            )
        }
    }

    static func space(from row: Row) -> Space {
        Space(
            id: row["id"],
            name: row["name"],
            sortIndex: row["sort_index"],
            createdAt: VaultDate.date(row["created_at"]),
            updatedAt: VaultDate.date(row["updated_at"])
        )
    }
}
