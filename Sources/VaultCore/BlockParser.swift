import Foundation

public struct BlockParser: Sendable {
    public init() {}

    public func parse(note: Note, existingBlocks: [Block] = []) -> [Block] {
        let now = Date()
        var resolver = BlockIDResolver(existingBlocks: existingBlocks)
        var blocks: [Block] = []
        let titleText = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
        blocks.append(makeBlock(
            candidate: BlockCandidate(type: .title, text: titleText, startUTF16: 0, lengthUTF16: TextRange.utf16Length(titleText), headingPath: nil, ordinal: -1),
            note: note,
            now: now,
            resolver: &resolver
        ))

        let candidates = parseBody(note.body)
        for candidate in candidates {
            blocks.append(makeBlock(candidate: candidate, note: note, now: now, resolver: &resolver))
        }
        return blocks.sorted { $0.sortIndex < $1.sortIndex }
    }

    public func parseBody(_ body: String) -> [BlockCandidate] {
        let nsBody = body as NSString
        var candidates: [BlockCandidate] = []
        var currentHeading: String?
        var ordinal = 0
        var index = 0
        var paragraphStart: Int?
        var paragraphLines: [String] = []
        var paragraphHeading: String?

        func flushParagraph(until end: Int) {
            guard let start = paragraphStart else { return }
            let text = paragraphLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                candidates.append(BlockCandidate(
                    type: .paragraph,
                    text: text,
                    startUTF16: start,
                    lengthUTF16: max(0, end - start),
                    headingPath: paragraphHeading,
                    ordinal: ordinal
                ))
                ordinal += 1
            }
            paragraphStart = nil
            paragraphLines = []
            paragraphHeading = nil
        }

        while index < nsBody.length {
            let lineRange = nsBody.lineRange(for: NSRange(location: index, length: 0))
            let rawLine = nsBody.substring(with: lineRange)
            let lineWithoutNewline = rawLine.trimmingCharacters(in: .newlines)
            let trimmed = lineWithoutNewline.trimmingCharacters(in: .whitespacesAndNewlines)
            let lineEnd = lineRange.location + lineRange.length

            if trimmed.hasPrefix("```") {
                flushParagraph(until: lineRange.location)
                let codeStart = lineRange.location
                var codeEnd = lineEnd
                index = lineEnd
                while index < nsBody.length {
                    let nextRange = nsBody.lineRange(for: NSRange(location: index, length: 0))
                    let nextRaw = nsBody.substring(with: nextRange)
                    codeEnd = nextRange.location + nextRange.length
                    index = codeEnd
                    if nextRaw.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("```") {
                        break
                    }
                }
                let text = nsBody.substring(with: NSRange(location: codeStart, length: codeEnd - codeStart)).trimmingCharacters(in: .newlines)
                candidates.append(BlockCandidate(type: .code, text: text, startUTF16: codeStart, lengthUTF16: codeEnd - codeStart, headingPath: currentHeading, ordinal: ordinal))
                ordinal += 1
                continue
            }

            if trimmed.isEmpty {
                flushParagraph(until: lineRange.location)
                index = lineEnd
                continue
            }

            if let type = singleLineType(for: trimmed) {
                flushParagraph(until: lineRange.location)
                let displayText = normalizedLineText(trimmed, type: type)
                if type == .heading {
                    currentHeading = displayText.replacingOccurrences(of: #"^#{1,6}\s+"#, with: "", options: .regularExpression)
                }
                candidates.append(BlockCandidate(type: type, text: displayText, startUTF16: lineRange.location, lengthUTF16: lineRange.length, headingPath: currentHeading, ordinal: ordinal))
                ordinal += 1
            } else {
                if paragraphStart == nil {
                    paragraphStart = lineRange.location
                    paragraphHeading = currentHeading
                }
                paragraphLines.append(lineWithoutNewline)
            }
            index = lineEnd
        }
        flushParagraph(until: nsBody.length)
        return candidates
    }

    private func makeBlock(candidate: BlockCandidate, note: Note, now: Date, resolver: inout BlockIDResolver) -> Block {
        let hash = Hashing.sha256("\(candidate.type.rawValue):\(candidate.normalizedText)")
        let old = resolver.resolve(candidate: candidate, hash: hash)
        return Block(
            id: old?.id ?? VaultID.make("block"),
            noteID: note.id,
            type: candidate.type,
            text: candidate.text,
            startUTF16: candidate.startUTF16,
            lengthUTF16: candidate.lengthUTF16,
            sortIndex: candidate.ordinal,
            ordinal: candidate.ordinal,
            bodyRevision: note.bodyRevision,
            contentHash: hash,
            headingPath: candidate.headingPath,
            createdAt: old?.createdAt ?? now,
            updatedAt: old?.contentHash == hash ? (old?.updatedAt ?? now) : now,
            deletedAt: nil
        )
    }

    private func singleLineType(for trimmed: String) -> BlockType? {
        if trimmed.range(of: #"^#{1,6}\s+"#, options: .regularExpression) != nil { return .heading }
        if trimmed.range(of: #"^!\[\[attachment:[^\]]+\]\]\s*$"#, options: .regularExpression) != nil { return .attachment }
        if trimmed.range(of: #"^\s*[-*]\s+\[[ xX]\]\s+"#, options: .regularExpression) != nil { return .checkbox }
        if trimmed.range(of: #"^\s*(\[\s?\]|\[[xX]\])\s+"#, options: .regularExpression) != nil { return .checkbox }
        if trimmed.range(of: #"^\s*[-*]\s+"#, options: .regularExpression) != nil { return .listItem }
        if trimmed.hasPrefix(">") { return .quote }
        return nil
    }

    private func normalizedLineText(_ trimmed: String, type: BlockType) -> String {
        guard type == .checkbox else { return trimmed }
        if trimmed.range(of: #"^\s*\[\s?\]\s+"#, options: .regularExpression) != nil {
            return trimmed.replacingOccurrences(of: #"^\s*\[\s?\]\s+"#, with: "- [ ] ", options: .regularExpression)
        }
        if trimmed.range(of: #"^\s*\[[xX]\]\s+"#, options: .regularExpression) != nil {
            return trimmed.replacingOccurrences(of: #"^\s*\[[xX]\]\s+"#, with: "- [x] ", options: .regularExpression)
        }
        if trimmed.range(of: #"^\s*[-*]\s+\[\]\s+"#, options: .regularExpression) != nil {
            return trimmed.replacingOccurrences(of: #"^\s*[-*]\s+\[\]\s+"#, with: "- [ ] ", options: .regularExpression)
        }
        return trimmed.replacingOccurrences(of: #"^\s*[-*]\s+\[[X]\]"#, with: "- [x]", options: .regularExpression)
    }
}

public struct BlockCandidate: Equatable, Sendable {
    public var type: BlockType
    public var text: String
    public var startUTF16: Int
    public var lengthUTF16: Int
    public var headingPath: String?
    public var ordinal: Int

    public var normalizedText: String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .lowercased()
    }
}

struct BlockIDResolver {
    private let existing: [Block]
    private var usedIDs: Set<String> = []

    init(existingBlocks: [Block]) {
        self.existing = existingBlocks
    }

    mutating func resolve(candidate: BlockCandidate, hash: String) -> Block? {
        let matches = existing
            .filter { !usedIDs.contains($0.id) && $0.type == candidate.type }
            .map { block -> (Block, Int) in
                var score = 0
                if block.contentHash == hash { score += 100 }
                if normalize(block.text) == candidate.normalizedText { score += 80 }
                if block.ordinal == candidate.ordinal { score += 40 }
                if block.headingPath == candidate.headingPath { score += 15 }
                score -= min(40, abs(block.ordinal - candidate.ordinal) * 3)
                return (block, score)
            }
            .filter { $0.1 > 20 }
            .sorted { $0.1 > $1.1 }
        guard let best = matches.first?.0 else { return nil }
        usedIDs.insert(best.id)
        return best
    }

    private func normalize(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .lowercased()
    }
}
