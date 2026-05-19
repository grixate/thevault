import Foundation
import GRDB

public final class ObjectRelationStore: Sendable {
    private let database: VaultDatabase

    public init(database: VaultDatabase) {
        self.database = database
    }

    public func create(_ relation: ObjectRelation) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                INSERT INTO object_relations (
                  id, from_object_id, to_object_id, relation_type, confidence, status,
                  created_by_provider, created_by_model, created_at, updated_at
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    relation.id,
                    relation.fromObjectID,
                    relation.toObjectID,
                    relation.relationType.rawValue,
                    relation.confidence,
                    relation.status.rawValue,
                    relation.createdByProvider,
                    relation.createdByModel,
                    VaultDate.string(relation.createdAt),
                    VaultDate.string(relation.updatedAt)
                ]
            )
        }
    }

    public func relations(objectID: String) async throws -> [ObjectRelation] {
        try await database.writer.read { db in
            try Row.fetchAll(
                db,
                sql: """
                SELECT * FROM object_relations
                WHERE from_object_id = ? OR to_object_id = ?
                ORDER BY updated_at DESC
                """,
                arguments: [objectID, objectID]
            ).map(Self.relation(from:))
        }
    }

    public func proposeRelations(for object: VaultObject, candidates: [VaultObject]) async throws {
        for candidate in candidates where candidate.id != object.id {
            let relationType = relationTypeBetween(object, candidate)
            guard let relationType else { continue }
            try await create(ObjectRelation(
                fromObjectID: object.id,
                toObjectID: candidate.id,
                relationType: relationType,
                confidence: 0.62,
                createdByProvider: "local_rules",
                createdByModel: "relation_rules_v1"
            ))
        }
    }

    private func relationTypeBetween(_ left: VaultObject, _ right: VaultObject) -> ObjectRelationType? {
        let leftText = "\(left.title) \(left.summary) \(left.sourceQuote)".lowercased()
        let rightText = "\(right.title) \(right.summary) \(right.sourceQuote)".lowercased()
        let leftWords = Set(leftText.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 4 })
        let rightWords = Set(rightText.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 4 })
        guard !leftWords.isEmpty, !rightWords.isEmpty else { return nil }
        let overlap = leftWords.intersection(rightWords)
        guard Double(overlap.count) / Double(max(leftWords.count, rightWords.count)) >= 0.2 else { return nil }
        let similarTitle = left.title.localizedCaseInsensitiveContains(right.title)
            || right.title.localizedCaseInsensitiveContains(left.title)
        if left.type == right.type && similarTitle {
            return .duplicates
        }
        return .related
    }

    static func relation(from row: Row) -> ObjectRelation {
        ObjectRelation(
            id: row["id"],
            fromObjectID: row["from_object_id"],
            toObjectID: row["to_object_id"],
            relationType: ObjectRelationType(rawValue: row["relation_type"]) ?? .related,
            confidence: row["confidence"],
            status: ObjectRelationStatus(rawValue: row["status"]) ?? .proposed,
            createdByProvider: row["created_by_provider"],
            createdByModel: row["created_by_model"],
            createdAt: VaultDate.date(row["created_at"]),
            updatedAt: VaultDate.date(row["updated_at"])
        )
    }
}
