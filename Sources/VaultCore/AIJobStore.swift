import Foundation
import GRDB

public struct PersistedAIJob: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var kind: String
    public var ownerID: String
    public var status: String
    public var progress: Double
    public var errorMessage: String?
    public var createdAt: Date
    public var updatedAt: Date
    public var cancelledAt: Date?

    public init(
        id: String = VaultID.make("job"),
        kind: String,
        ownerID: String,
        status: String = "queued",
        progress: Double = 0,
        errorMessage: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        cancelledAt: Date? = nil
    ) {
        self.id = id
        self.kind = kind
        self.ownerID = ownerID
        self.status = status
        self.progress = progress
        self.errorMessage = errorMessage
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.cancelledAt = cancelledAt
    }
}

public final class AIJobStore: Sendable {
    private let database: VaultDatabase

    public init(database: VaultDatabase) {
        self.database = database
    }

    @discardableResult
    public func enqueue(kind: String, ownerID: String) async throws -> PersistedAIJob {
        let job = PersistedAIJob(kind: kind, ownerID: ownerID)
        try await database.writer.write { db in
            try db.execute(
                sql: """
                INSERT INTO ai_jobs (id, kind, owner_id, status, progress, error_message, created_at, updated_at, cancelled_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    job.id,
                    job.kind,
                    job.ownerID,
                    job.status,
                    job.progress,
                    job.errorMessage,
                    VaultDate.string(job.createdAt),
                    VaultDate.string(job.updatedAt),
                    job.cancelledAt.map(VaultDate.string)
                ]
            )
        }
        return job
    }

    public func update(jobID: String, status: String, progress: Double, errorMessage: String? = nil) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: "UPDATE ai_jobs SET status = ?, progress = ?, error_message = ?, updated_at = ? WHERE id = ?",
                arguments: [status, progress, errorMessage, VaultDate.string(Date()), jobID]
            )
        }
    }

    public func cancel(jobID: String) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: "UPDATE ai_jobs SET status = 'cancelled', cancelled_at = ?, updated_at = ? WHERE id = ?",
                arguments: [VaultDate.string(Date()), VaultDate.string(Date()), jobID]
            )
        }
    }

    public func pending(limit: Int = 50) async throws -> [PersistedAIJob] {
        try await database.writer.read { db in
            try Row.fetchAll(
                db,
                sql: "SELECT * FROM ai_jobs WHERE status IN ('queued', 'running') ORDER BY created_at LIMIT ?",
                arguments: [limit]
            ).map(Self.job(from:))
        }
    }

    static func job(from row: Row) -> PersistedAIJob {
        PersistedAIJob(
            id: row["id"],
            kind: row["kind"],
            ownerID: row["owner_id"],
            status: row["status"],
            progress: row["progress"],
            errorMessage: row["error_message"],
            createdAt: VaultDate.date(row["created_at"]),
            updatedAt: VaultDate.date(row["updated_at"]),
            cancelledAt: (row["cancelled_at"] as String?).map(VaultDate.date)
        )
    }
}
