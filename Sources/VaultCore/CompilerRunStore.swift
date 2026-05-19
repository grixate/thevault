import Foundation
import GRDB

public final class CompilerRunStore: Sendable {
    private let database: VaultDatabase

    public init(database: VaultDatabase) {
        self.database = database
    }

    public func record(_ run: CompilerRun) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                INSERT INTO compiler_runs (
                  id, note_id, block_id, provider_id, model_id, status, input_hash,
                  output_json, error_message, created_at, duration_ms
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    run.id,
                    run.noteID,
                    run.blockID,
                    run.providerID,
                    run.modelID,
                    run.status,
                    run.inputHash,
                    run.outputJSON,
                    run.errorMessage,
                    VaultDate.string(run.createdAt),
                    run.durationMilliseconds
                ]
            )
        }
    }

    public func recentRuns(noteID: String? = nil, limit: Int = 50) async throws -> [CompilerRun] {
        try await database.writer.read { db in
            if let noteID {
                return try Row.fetchAll(
                    db,
                    sql: "SELECT * FROM compiler_runs WHERE note_id = ? ORDER BY created_at DESC LIMIT ?",
                    arguments: [noteID, limit]
                ).map(Self.run(from:))
            }
            return try Row.fetchAll(
                db,
                sql: "SELECT * FROM compiler_runs ORDER BY created_at DESC LIMIT ?",
                arguments: [limit]
            ).map(Self.run(from:))
        }
    }

    static func run(from row: Row) -> CompilerRun {
        CompilerRun(
            id: row["id"],
            noteID: row["note_id"],
            blockID: row["block_id"],
            providerID: row["provider_id"],
            modelID: row["model_id"],
            status: row["status"],
            inputHash: row["input_hash"],
            outputJSON: row["output_json"],
            errorMessage: row["error_message"],
            createdAt: VaultDate.date(row["created_at"]),
            durationMilliseconds: row["duration_ms"]
        )
    }
}
