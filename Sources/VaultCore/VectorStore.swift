import Foundation
import GRDB

public struct EmbeddingRecord: Sendable, Equatable {
    public var ownerType: String
    public var ownerID: String
    public var modelID: String
    public var vector: [Float]
    public var contentHash: String

    public init(ownerType: String, ownerID: String, modelID: String, vector: [Float], contentHash: String) {
        self.ownerType = ownerType
        self.ownerID = ownerID
        self.modelID = modelID
        self.vector = vector
        self.contentHash = contentHash
    }
}

public final class SQLiteVectorStore: Sendable {
    private let database: VaultDatabase

    public init(database: VaultDatabase) {
        self.database = database
    }

    public func upsert(_ record: EmbeddingRecord) async throws {
        let vector = Data(bytes: record.vector, count: record.vector.count * MemoryLayout<Float>.size)
        try await database.writer.write { db in
            try db.execute(
                sql: """
                INSERT INTO embeddings (id, owner_type, owner_id, model_id, dimension, vector, content_hash, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(owner_type, owner_id, model_id) DO UPDATE SET
                  dimension = excluded.dimension,
                  vector = excluded.vector,
                  content_hash = excluded.content_hash,
                  created_at = excluded.created_at
                """,
                arguments: [
                    VaultID.make("emb"),
                    record.ownerType,
                    record.ownerID,
                    record.modelID,
                    record.vector.count,
                    vector,
                    record.contentHash,
                    VaultDate.string(Date())
                ]
            )
        }
    }

    public func records(ownerType: String? = nil, modelID: String? = nil) async throws -> [EmbeddingRecord] {
        try await database.writer.read { db in
            var clauses: [String] = []
            var arguments: StatementArguments = []
            if let ownerType {
                clauses.append("owner_type = ?")
                arguments += [ownerType]
            }
            if let modelID {
                clauses.append("model_id = ?")
                arguments += [modelID]
            }
            let whereClause = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
            let rows = try Row.fetchAll(db, sql: "SELECT * FROM embeddings \(whereClause)", arguments: arguments)
            return rows.compactMap { row in
                guard let data: Data = row["vector"] else { return nil }
                let dimension: Int = row["dimension"]
                let vector = data.withUnsafeBytes { raw -> [Float] in
                    let buffer = raw.bindMemory(to: Float.self)
                    return Array(buffer.prefix(dimension))
                }
                return EmbeddingRecord(
                    ownerType: row["owner_type"],
                    ownerID: row["owner_id"],
                    modelID: row["model_id"],
                    vector: vector,
                    contentHash: row["content_hash"]
                )
            }
        }
    }

    public func nearest(to query: [Float], ownerType: String, modelID: String, limit: Int = 20) async throws -> [(EmbeddingRecord, Double)] {
        let records = try await records(ownerType: ownerType, modelID: modelID)
        return records
            .map { ($0, cosineSimilarity(query, $0.vector)) }
            .sorted { $0.1 > $1.1 }
            .prefix(limit)
            .map { $0 }
    }

    private func cosineSimilarity(_ lhs: [Float], _ rhs: [Float]) -> Double {
        guard lhs.count == rhs.count, !lhs.isEmpty else { return 0 }
        var dot: Double = 0
        var leftNorm: Double = 0
        var rightNorm: Double = 0
        for index in lhs.indices {
            let left = Double(lhs[index])
            let right = Double(rhs[index])
            dot += left * right
            leftNorm += left * left
            rightNorm += right * right
        }
        guard leftNorm > 0, rightNorm > 0 else { return 0 }
        return dot / (sqrt(leftNorm) * sqrt(rightNorm))
    }
}

public struct DeterministicEmbeddingService: Sendable {
    public static let modelID = "local-deterministic-v1"
    public let dimension: Int

    public init(dimension: Int = 128) {
        self.dimension = dimension
    }

    public func embed(_ text: String) -> [Float] {
        var vector = Array(repeating: Float(0), count: dimension)
        let tokens = text.lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
        for token in tokens where !token.isEmpty {
            let hash = abs(token.hashValue)
            vector[hash % dimension] += 1
            if token.count > 4 {
                vector[(hash / 31) % dimension] += 0.35
            }
        }
        let norm = sqrt(vector.reduce(Float(0)) { $0 + $1 * $1 })
        guard norm > 0 else { return vector }
        return vector.map { $0 / norm }
    }
}
