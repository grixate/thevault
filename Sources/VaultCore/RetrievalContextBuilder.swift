import Foundation

public final class RetrievalContextBuilder: Sendable {
    private let notes: NoteRepository
    private let objects: ObjectStore
    private let search: SearchService

    public init(notes: NoteRepository, objects: ObjectStore, search: SearchService) {
        self.notes = notes
        self.objects = objects
        self.search = search
    }

    public func currentNotePackage(note: Note, query: String = "", includeObjects: Bool = true) async throws -> RetrievalContextPackage {
        var items: [RetrievalContextItem] = [
            RetrievalContextItem(
                kind: "note",
                title: note.displayTitle,
                text: note.body,
                sourceNoteID: note.id,
                sourceNoteTitle: note.displayTitle,
                isSensitive: note.isSensitive
            )
        ]
        if includeObjects {
            let noteObjects = try await objects.objects(noteID: note.id)
            items.append(contentsOf: noteObjects.prefix(12).map { object in
                RetrievalContextItem(
                    kind: "object_\(object.type.rawValue)",
                    title: object.title,
                    text: object.sourceQuote,
                    sourceNoteID: object.sourceNoteID,
                    sourceNoteTitle: note.displayTitle,
                    sourceBlockID: object.sourceBlockID,
                    isSensitive: note.isSensitive
                )
            })
        }
        return RetrievalContextPackage(operation: "ask_current_note", query: query, items: items)
    }

    public func searchPackage(query: String, limit: Int = 8, includeSemantic: Bool = true) async throws -> RetrievalContextPackage {
        let results = try await search.search(query, limit: limit, includeSemantic: includeSemantic)
        var items: [RetrievalContextItem] = []
        for result in results.prefix(limit) {
            if result.kind == .note, let note = try await notes.note(id: result.id) {
                items.append(RetrievalContextItem(
                    kind: "note_result",
                    title: note.displayTitle,
                    text: String(note.body.prefix(2_500)),
                    sourceNoteID: note.id,
                    sourceNoteTitle: note.displayTitle,
                    isSensitive: note.isSensitive
                ))
            } else {
                items.append(RetrievalContextItem(
                    kind: result.kind.rawValue,
                    title: result.title,
                    text: result.snippet
                ))
            }
        }
        return RetrievalContextPackage(operation: "search_retrieval", query: query, items: items)
    }
}
