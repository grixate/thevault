import Foundation

public struct BlockParser: Sendable {
    public init() {}

    public func parse(note: Note, existingBlocks: [Block] = []) -> [Block] {
        let oldBySort = Dictionary(uniqueKeysWithValues: existingBlocks.map { ($0.sortIndex, $0) })
        var blocks: [Block] = []
        let now = Date()
        let titleText = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let titleHash = Hashing.sha256("title:\(titleText)")
        let oldTitle = oldBySort[-1]
        blocks.append(Block(
            id: oldTitle?.id ?? VaultID.make("block"),
            noteID: note.id,
            type: .title,
            text: titleText,
            sortIndex: -1,
            contentHash: titleHash,
            createdAt: oldTitle?.createdAt ?? now,
            updatedAt: oldTitle?.contentHash == titleHash ? (oldTitle?.updatedAt ?? now) : now
        ))

        var currentHeading: String?
        let lines = note.body.components(separatedBy: .newlines)
        for (index, rawLine) in lines.enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let type = typeForLine(line)
            if type == .heading {
                currentHeading = line.replacingOccurrences(of: #"^#{1,6}\s*"#, with: "", options: .regularExpression)
            }
            let hash = Hashing.sha256("\(type.rawValue):\(line)")
            let old = oldBySort[index]
            blocks.append(Block(
                id: reuseID(old: old, line: line, hash: hash, existingBlocks: existingBlocks) ?? VaultID.make("block"),
                noteID: note.id,
                type: type,
                text: line,
                sortIndex: index,
                contentHash: hash,
                headingPath: currentHeading,
                createdAt: old?.createdAt ?? now,
                updatedAt: old?.contentHash == hash ? (old?.updatedAt ?? now) : now
            ))
        }
        return blocks.sorted { $0.sortIndex < $1.sortIndex }
    }

    private func reuseID(old: Block?, line: String, hash: String, existingBlocks: [Block]) -> String? {
        if let old { return old.id }
        return existingBlocks.first { $0.contentHash == hash || $0.text == line }?.id
    }

    private func typeForLine(_ line: String) -> BlockType {
        if line.hasPrefix("#") { return .heading }
        if line.hasPrefix("- [ ]") || line.hasPrefix("- [x]") || line.hasPrefix("[ ]") || line.hasPrefix("[]") {
            return .checkbox
        }
        if line.hasPrefix("- ") || line.hasPrefix("* ") { return .listItem }
        return .paragraph
    }
}
