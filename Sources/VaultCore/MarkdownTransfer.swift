import Foundation

public struct MarkdownExporter: Sendable {
    public init() {}

    public func markdown(for note: Note) -> String {
        let title = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { return note.body }
        if note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "# \(title)\n"
        }
        return "# \(title)\n\n\(note.body)"
    }
}

public struct MarkdownImporter: Sendable {
    public init() {}

    public func note(filename: String, contents: String) -> Note {
        let lines = contents.components(separatedBy: .newlines)
        if let first = lines.first, first.hasPrefix("# ") {
            return Note(
                title: String(first.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines),
                body: lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        return Note(title: filename.replacingOccurrences(of: ".md", with: ""), body: contents)
    }
}
