import Foundation
import GRDB

public final class SpaceRepository: Sendable {
    private let database: VaultDatabase

    public init(database: VaultDatabase) {
        self.database = database
    }

    public func spaces() async throws -> [Space] {
        try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM spaces WHERE deleted_at IS NULL ORDER BY sort_index, name")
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
                INSERT INTO spaces (id, name, sort_index, deleted_at, is_sensitive, remote_policy, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                  name = excluded.name,
                  sort_index = excluded.sort_index,
                  deleted_at = excluded.deleted_at,
                  is_sensitive = excluded.is_sensitive,
                  remote_policy = excluded.remote_policy,
                  updated_at = excluded.updated_at
                """,
                arguments: [
                    space.id,
                    space.name,
                    space.sortIndex,
                    space.deletedAt.map(VaultDate.string),
                    space.isSensitive,
                    space.remotePolicy,
                    VaultDate.string(space.createdAt),
                    VaultDate.string(space.updatedAt)
                ]
            )
        }
    }

    public func setRemotePolicy(spaceID: String, remotePolicy: String, isSensitive: Bool) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: "UPDATE spaces SET remote_policy = ?, is_sensitive = ?, updated_at = ? WHERE id = ?",
                arguments: [remotePolicy, isSensitive, VaultDate.string(Date()), spaceID]
            )
        }
    }

    static func space(from row: Row) -> Space {
        Space(
            id: row["id"],
            name: row["name"],
            sortIndex: row["sort_index"],
            deletedAt: (row["deleted_at"] as String?).map(VaultDate.date),
            isSensitive: (row["is_sensitive"] as Bool?) ?? false,
            remotePolicy: (row["remote_policy"] as String?) ?? "inherit",
            createdAt: VaultDate.date(row["created_at"]),
            updatedAt: VaultDate.date(row["updated_at"])
        )
    }
}
