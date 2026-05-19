import Foundation

public enum NoteConstants {
    public static let autosaveDebounceNanoseconds: UInt64 = 350_000_000
}

public struct Note: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var body: String
    public var bodyFormat: String
    public var bodyHash: String
    public var bodyRevision: Int
    public var spaceID: String?
    public var pinned: Bool
    public var pinnedAt: Date?
    public var archived: Bool
    public var archivedAt: Date?
    public var isSensitive: Bool
    public var userVersion: Int
    public var deletedAt: Date?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = VaultID.make("note"),
        title: String = "",
        body: String = "",
        bodyFormat: String = "markdownish",
        bodyHash: String? = nil,
        bodyRevision: Int = 0,
        spaceID: String? = nil,
        pinned: Bool = false,
        pinnedAt: Date? = nil,
        archived: Bool = false,
        archivedAt: Date? = nil,
        isSensitive: Bool = false,
        userVersion: Int = 1,
        deletedAt: Date? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.bodyFormat = bodyFormat
        self.bodyHash = bodyHash ?? Hashing.sha256(body)
        self.bodyRevision = bodyRevision
        self.spaceID = spaceID
        self.pinned = pinned
        self.pinnedAt = pinnedAt
        self.archived = archived
        self.archivedAt = archivedAt
        self.isSensitive = isSensitive
        self.userVersion = userVersion
        self.deletedAt = deletedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        for rawLine in body.components(separatedBy: .newlines) {
            let stripped = Self.displayTitleCandidate(fromBodyLine: rawLine)
            if !stripped.isEmpty {
                return String(stripped.prefix(80))
            }
        }
        return "Untitled"
    }

    public var preview: String {
        body.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func displayTitleCandidate(fromBodyLine line: String) -> String {
        line
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"^#{1,6}\s+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct Space: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var sortIndex: Int
    public var deletedAt: Date?
    public var isSensitive: Bool
    public var remotePolicy: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = VaultID.make("space"),
        name: String,
        sortIndex: Int = 0,
        deletedAt: Date? = nil,
        isSensitive: Bool = false,
        remotePolicy: String = "inherit",
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.sortIndex = sortIndex
        self.deletedAt = deletedAt
        self.isSensitive = isSensitive
        self.remotePolicy = remotePolicy
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct Tag: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var createdAt: Date

    public init(id: String = VaultID.make("tag"), name: String, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
    }
}

public enum BlockType: String, Codable, CaseIterable, Sendable {
    case title
    case heading
    case paragraph
    case listItem = "list_item"
    case checkbox = "checkbox_item"
    case quote
    case code = "code_block"
    case attachment = "attachment_placeholder"
}

public struct Block: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var noteID: String
    public var type: BlockType
    public var text: String
    public var startUTF16: Int
    public var lengthUTF16: Int
    public var sortIndex: Int
    public var ordinal: Int
    public var bodyRevision: Int
    public var contentHash: String
    public var headingPath: String?
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(
        id: String = VaultID.make("block"),
        noteID: String,
        type: BlockType,
        text: String,
        startUTF16: Int = 0,
        lengthUTF16: Int? = nil,
        sortIndex: Int,
        ordinal: Int? = nil,
        bodyRevision: Int = 0,
        contentHash: String,
        headingPath: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        deletedAt: Date? = nil
    ) {
        self.id = id
        self.noteID = noteID
        self.type = type
        self.text = text
        self.startUTF16 = startUTF16
        self.lengthUTF16 = lengthUTF16 ?? (text as NSString).length
        self.sortIndex = sortIndex
        self.ordinal = ordinal ?? sortIndex
        self.bodyRevision = bodyRevision
        self.contentHash = contentHash
        self.headingPath = headingPath
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }

    public var range: BlockRange {
        BlockRange(startUTF16: startUTF16, lengthUTF16: lengthUTF16)
    }
}

public struct BlockRange: Codable, Equatable, Sendable {
    public var startUTF16: Int
    public var lengthUTF16: Int

    public init(startUTF16: Int, lengthUTF16: Int) {
        self.startUTF16 = startUTF16
        self.lengthUTF16 = lengthUTF16
    }

    public var nsRange: NSRange {
        NSRange(location: startUTF16, length: lengthUTF16)
    }
}

public struct EditorDraft: Identifiable, Codable, Equatable, Sendable {
    public var id: String { noteID }
    public var noteID: String
    public var title: String
    public var body: String
    public var bodyHash: String
    public var bodyRevision: Int
    public var updatedAt: Date
    public var recoveredAt: Date?

    public init(noteID: String, title: String, body: String, bodyRevision: Int, updatedAt: Date = Date(), recoveredAt: Date? = nil) {
        self.noteID = noteID
        self.title = title
        self.body = body
        self.bodyHash = Hashing.sha256(body)
        self.bodyRevision = bodyRevision
        self.updatedAt = updatedAt
        self.recoveredAt = recoveredAt
    }
}

public struct NoteVersion: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var noteID: String
    public var title: String
    public var body: String
    public var bodyHash: String
    public var bodyRevision: Int
    public var reason: String
    public var createdAt: Date

    public init(id: String = VaultID.make("ver"), noteID: String, title: String, body: String, bodyRevision: Int, reason: String, createdAt: Date = Date()) {
        self.id = id
        self.noteID = noteID
        self.title = title
        self.body = body
        self.bodyHash = Hashing.sha256(body)
        self.bodyRevision = bodyRevision
        self.reason = reason
        self.createdAt = createdAt
    }
}

public struct ObjectSourceSpan: Identifiable, Codable, Equatable, Sendable {
    public var id: String { objectID }
    public var objectID: String
    public var noteID: String
    public var blockID: String
    public var quote: String
    public var range: BlockRange
    public var bodyRevision: Int
    public var contentHash: String
    public var createdAt: Date

    public init(objectID: String, noteID: String, blockID: String, quote: String, range: BlockRange, bodyRevision: Int, contentHash: String, createdAt: Date = Date()) {
        self.objectID = objectID
        self.noteID = noteID
        self.blockID = blockID
        self.quote = quote
        self.range = range
        self.bodyRevision = bodyRevision
        self.contentHash = contentHash
        self.createdAt = createdAt
    }
}

public enum VaultObjectType: String, Codable, CaseIterable, Sendable {
    case idea
    case question
    case decision
    case task
    case claim
    case concept
    case source
}

public enum VaultObjectStatus: String, Codable, CaseIterable, Sendable {
    case proposed
    case accepted
    case edited
    case dismissed
    case stale
    case merged
    case invalid
}

public struct ObjectProposal: Codable, Equatable, Sendable {
    public var type: VaultObjectType
    public var title: String
    public var summary: String
    public var sourceQuote: String
    public var confidence: Double

    public init(
        type: VaultObjectType,
        title: String,
        summary: String,
        sourceQuote: String,
        confidence: Double
    ) {
        self.type = type
        self.title = title
        self.summary = summary
        self.sourceQuote = sourceQuote
        self.confidence = confidence
    }
}

public struct VaultObject: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var type: VaultObjectType
    public var title: String
    public var summary: String
    public var sourceNoteID: String
    public var sourceBlockID: String
    public var sourceQuote: String
    public var confidence: Double
    public var status: VaultObjectStatus
    public var createdByProvider: String
    public var createdByModel: String
    public var promptVersion: String
    public var sourceContentHash: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = VaultID.make("obj"),
        type: VaultObjectType,
        title: String,
        summary: String,
        sourceNoteID: String,
        sourceBlockID: String,
        sourceQuote: String,
        confidence: Double,
        status: VaultObjectStatus = .proposed,
        createdByProvider: String,
        createdByModel: String,
        promptVersion: String,
        sourceContentHash: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.type = type
        self.title = title
        self.summary = summary
        self.sourceNoteID = sourceNoteID
        self.sourceBlockID = sourceBlockID
        self.sourceQuote = sourceQuote
        self.confidence = confidence
        self.status = status
        self.createdByProvider = createdByProvider
        self.createdByModel = createdByModel
        self.promptVersion = promptVersion
        self.sourceContentHash = sourceContentHash
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct SearchResult: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case note
        case object
        case action
        case setting
        case provider
    }

    public var id: String
    public var kind: Kind
    public var title: String
    public var snippet: String
    public var score: Double

    public init(id: String, kind: Kind, title: String, snippet: String, score: Double) {
        self.id = id
        self.kind = kind
        self.title = title
        self.snippet = snippet
        self.score = score
    }
}

public struct Attachment: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var noteID: String
    public var blockID: String?
    public var filename: String
    public var mimeType: String
    public var relativePath: String
    public var byteCount: Int
    public var createdAt: Date

    public init(
        id: String = VaultID.make("att"),
        noteID: String,
        blockID: String? = nil,
        filename: String,
        mimeType: String,
        relativePath: String,
        byteCount: Int,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.noteID = noteID
        self.blockID = blockID
        self.filename = filename
        self.mimeType = mimeType
        self.relativePath = relativePath
        self.byteCount = byteCount
        self.createdAt = createdAt
    }
}

public struct ProviderRun: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var providerID: String
    public var modelID: String
    public var operation: String
    public var inputHash: String
    public var inputPreview: String?
    public var outputJSON: String?
    public var status: String
    public var errorMessage: String?
    public var tokensIn: Int?
    public var tokensOut: Int?
    public var durationMilliseconds: Int?
    public var createdAt: Date

    public init(
        id: String = VaultID.make("run"),
        providerID: String,
        modelID: String,
        operation: String,
        inputHash: String,
        inputPreview: String? = nil,
        outputJSON: String? = nil,
        status: String,
        errorMessage: String? = nil,
        tokensIn: Int? = nil,
        tokensOut: Int? = nil,
        durationMilliseconds: Int? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.providerID = providerID
        self.modelID = modelID
        self.operation = operation
        self.inputHash = inputHash
        self.inputPreview = inputPreview
        self.outputJSON = outputJSON
        self.status = status
        self.errorMessage = errorMessage
        self.tokensIn = tokensIn
        self.tokensOut = tokensOut
        self.durationMilliseconds = durationMilliseconds
        self.createdAt = createdAt
    }
}

public struct ObjectCorrectionEvent: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var objectID: String?
    public var eventType: String
    public var beforeJSON: String?
    public var afterJSON: String?
    public var sourceInputJSON: String?
    public var createdAt: Date

    public init(
        id: String,
        objectID: String?,
        eventType: String,
        beforeJSON: String?,
        afterJSON: String?,
        sourceInputJSON: String?,
        createdAt: Date
    ) {
        self.id = id
        self.objectID = objectID
        self.eventType = eventType
        self.beforeJSON = beforeJSON
        self.afterJSON = afterJSON
        self.sourceInputJSON = sourceInputJSON
        self.createdAt = createdAt
    }
}

public struct CompilerRun: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var noteID: String?
    public var blockID: String?
    public var providerID: String
    public var modelID: String
    public var status: String
    public var inputHash: String
    public var outputJSON: String?
    public var errorMessage: String?
    public var createdAt: Date
    public var durationMilliseconds: Int?

    public init(
        id: String = VaultID.make("compiler"),
        noteID: String?,
        blockID: String?,
        providerID: String,
        modelID: String,
        status: String,
        inputHash: String,
        outputJSON: String? = nil,
        errorMessage: String? = nil,
        createdAt: Date = Date(),
        durationMilliseconds: Int? = nil
    ) {
        self.id = id
        self.noteID = noteID
        self.blockID = blockID
        self.providerID = providerID
        self.modelID = modelID
        self.status = status
        self.inputHash = inputHash
        self.outputJSON = outputJSON
        self.errorMessage = errorMessage
        self.createdAt = createdAt
        self.durationMilliseconds = durationMilliseconds
    }
}

public struct LocalModelPack: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var displayName: String
    public var purpose: String
    public var estimatedSize: String
    public var required: Bool

    public init(id: String, displayName: String, purpose: String, estimatedSize: String, required: Bool = false) {
        self.id = id
        self.displayName = displayName
        self.purpose = purpose
        self.estimatedSize = estimatedSize
        self.required = required
    }
}

public enum ObjectRelationType: String, Codable, CaseIterable, Sendable {
    case supports
    case contradicts
    case refines
    case related
    case duplicates
}

public enum ObjectRelationStatus: String, Codable, CaseIterable, Sendable {
    case proposed
    case accepted
    case dismissed
}

public struct ObjectRelation: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var fromObjectID: String
    public var toObjectID: String
    public var relationType: ObjectRelationType
    public var confidence: Double
    public var status: ObjectRelationStatus
    public var createdByProvider: String
    public var createdByModel: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = VaultID.make("rel"),
        fromObjectID: String,
        toObjectID: String,
        relationType: ObjectRelationType,
        confidence: Double,
        status: ObjectRelationStatus = .proposed,
        createdByProvider: String,
        createdByModel: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.fromObjectID = fromObjectID
        self.toObjectID = toObjectID
        self.relationType = relationType
        self.confidence = confidence
        self.status = status
        self.createdByProvider = createdByProvider
        self.createdByModel = createdByModel
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct RetrievalContextItem: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var kind: String
    public var title: String
    public var text: String
    public var sourceNoteID: String?
    public var sourceNoteTitle: String?
    public var sourceBlockID: String?
    public var sourceRange: BlockRange?
    public var isSensitive: Bool

    public init(
        id: String = VaultID.make("ctx"),
        kind: String,
        title: String,
        text: String,
        sourceNoteID: String? = nil,
        sourceNoteTitle: String? = nil,
        sourceBlockID: String? = nil,
        sourceRange: BlockRange? = nil,
        isSensitive: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.text = text
        self.sourceNoteID = sourceNoteID
        self.sourceNoteTitle = sourceNoteTitle
        self.sourceBlockID = sourceBlockID
        self.sourceRange = sourceRange
        self.isSensitive = isSensitive
    }
}

public struct RetrievalContextPackage: Codable, Equatable, Sendable {
    public var operation: String
    public var query: String
    public var items: [RetrievalContextItem]
    public var estimatedTokens: Int
    public var includesSensitiveContent: Bool

    public init(operation: String, query: String, items: [RetrievalContextItem]) {
        self.operation = operation
        self.query = query
        self.items = items
        self.estimatedTokens = max(1, items.reduce(0) { $0 + $1.text.count } / 4)
        self.includesSensitiveContent = items.contains(where: \.isSensitive)
    }

    public var promptText: String {
        items.map { item in
            """
            [\(item.kind)] \(item.title)
            Source note: \(item.sourceNoteTitle ?? item.sourceNoteID ?? "Unknown")
            \(item.text)
            """
        }.joined(separator: "\n\n")
    }

    public var previewText: String {
        let preview = items.map { item in
            let redacted = item.isSensitive ? " [sensitive]" : ""
            return "- \(item.kind): \(item.title)\(redacted)\n  \(String(item.text.prefix(280)))"
        }.joined(separator: "\n")
        return """
        Operation: \(operation)
        Estimated tokens: \(estimatedTokens)

        \(preview)
        """
    }
}

public enum VaultID {
    public static func make(_ prefix: String) -> String {
        "\(prefix)_\(UUID().uuidString.lowercased())"
    }
}
