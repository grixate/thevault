import Foundation
import GRDB

public final class SearchService: Sendable {
    private let database: VaultDatabase
    private let vectorStore: SQLiteVectorStore?
    private let embedder: DeterministicEmbeddingService

    public init(database: VaultDatabase, vectorStore: SQLiteVectorStore? = nil, embedder: DeterministicEmbeddingService = DeterministicEmbeddingService()) {
        self.database = database
        self.vectorStore = vectorStore
        self.embedder = embedder
    }

    public func search(_ query: String, limit: Int = 30, includeSemantic: Bool = true) async throws -> [SearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let ftsQuery = sanitizedFTSQuery(trimmed)
        let keywordResults = try await database.writer.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                SELECT notes.id,
                       notes.title,
                       notes.body,
                       snippet(note_fts, 1, '', '', '...', 18) AS snippet,
                       bm25(note_fts) AS rank
                FROM note_fts
                JOIN notes ON note_fts.rowid = notes.rowid
                WHERE note_fts MATCH ? AND notes.deleted_at IS NULL
                ORDER BY rank ASC, notes.updated_at DESC
                LIMIT ?
                """,
                arguments: [ftsQuery, limit]
            )
            return rows.map { row in
                let title: String = row["title"]
                let body: String = row["body"]
                let snippet = (row["snippet"] as String?)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let fallback = body.replacingOccurrences(of: "\n", with: " ")
                let rank: Double = row["rank"]
                return SearchResult(
                    id: row["id"],
                    kind: .note,
                    title: title.isEmpty ? "Untitled" : title,
                    snippet: (snippet?.isEmpty == false ? snippet : String(fallback.prefix(180))) ?? "",
                    score: 1 / (1 + abs(rank))
                )
            }
        }
        guard includeSemantic, let vectorStore else { return keywordResults }
        let queryVector = embedder.embed(trimmed)
        let nearest = try await vectorStore.nearest(
            to: queryVector,
            ownerType: "block",
            modelID: DeterministicEmbeddingService.modelID,
            limit: limit
        )
        let semanticResults = try await noteResultsForBlocks(nearest.map { ($0.0.ownerID, $0.1) }, limit: limit)
        return merge(keyword: keywordResults, semantic: semanticResults, limit: limit)
    }

    private func sanitizedFTSQuery(_ query: String) -> String {
        query
            .split(whereSeparator: { $0.isWhitespace || $0.isPunctuation })
            .map { String($0) + "*" }
            .joined(separator: " OR ")
    }

    private func noteResultsForBlocks(_ blockScores: [(String, Double)], limit: Int) async throws -> [SearchResult] {
        guard !blockScores.isEmpty else { return [] }
        return try await database.writer.read { db in
            var noteScores: [String: Double] = [:]
            for (blockID, score) in blockScores {
                if let noteID = try String.fetchOne(db, sql: "SELECT note_id FROM blocks WHERE id = ?", arguments: [blockID]) {
                    noteScores[noteID] = max(noteScores[noteID] ?? 0, score)
                }
            }
            var results: [SearchResult] = []
            for (noteID, score) in noteScores.sorted(by: { $0.value > $1.value }).prefix(limit) {
                if let row = try Row.fetchOne(db, sql: "SELECT id, title, body FROM notes WHERE id = ? AND deleted_at IS NULL", arguments: [noteID]) {
                    let title: String = row["title"]
                    let body: String = row["body"]
                    results.append(SearchResult(
                        id: row["id"],
                        kind: .note,
                        title: title.isEmpty ? "Untitled" : title,
                        snippet: String(body.replacingOccurrences(of: "\n", with: " ").prefix(180)),
                        score: score
                    ))
                }
            }
            return results
        }
    }

    private func merge(keyword: [SearchResult], semantic: [SearchResult], limit: Int) -> [SearchResult] {
        var byID: [String: SearchResult] = [:]
        for result in keyword {
            var adjusted = result
            adjusted.score = result.score * 0.45 + 0.1
            byID[result.id] = adjusted
        }
        for result in semantic {
            if var existing = byID[result.id] {
                existing.score += result.score * 0.35
                if existing.snippet.isEmpty { existing.snippet = result.snippet }
                byID[result.id] = existing
            } else {
                var adjusted = result
                adjusted.score = result.score * 0.35
                byID[result.id] = adjusted
            }
        }
        return byID.values.sorted { $0.score > $1.score }.prefix(limit).map { $0 }
    }
}
