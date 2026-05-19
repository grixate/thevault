import Foundation
import GRDB

public final class ProviderRunStore: Sendable {
    private let database: VaultDatabase

    public init(database: VaultDatabase) {
        self.database = database
    }

    public func record(_ run: ProviderRun) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                INSERT INTO provider_runs (
                  id, provider_id, model_id, operation, input_hash, input_preview,
                  output_json, status, error_message, tokens_in, tokens_out, duration_ms, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    run.id,
                    run.providerID,
                    run.modelID,
                    run.operation,
                    run.inputHash,
                    run.inputPreview,
                    run.outputJSON,
                    run.status,
                    run.errorMessage,
                    run.tokensIn,
                    run.tokensOut,
                    run.durationMilliseconds,
                    VaultDate.string(run.createdAt)
                ]
            )
        }
    }

    public func recentRuns(limit: Int = 50) async throws -> [ProviderRun] {
        try await database.writer.read { db in
            try Row.fetchAll(
                db,
                sql: "SELECT * FROM provider_runs ORDER BY created_at DESC LIMIT ?",
                arguments: [limit]
            ).map(Self.run(from:))
        }
    }

    public func clearRuns() async throws {
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM provider_runs")
        }
    }

    static func run(from row: Row) -> ProviderRun {
        ProviderRun(
            id: row["id"],
            providerID: row["provider_id"],
            modelID: row["model_id"],
            operation: row["operation"],
            inputHash: row["input_hash"],
            inputPreview: row["input_preview"],
            outputJSON: row["output_json"],
            status: row["status"],
            errorMessage: row["error_message"],
            tokensIn: row["tokens_in"],
            tokensOut: row["tokens_out"],
            durationMilliseconds: row["duration_ms"],
            createdAt: VaultDate.date(row["created_at"])
        )
    }
}
