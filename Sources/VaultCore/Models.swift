import Foundation

public enum NoteConstants {
    public static let autosaveDebounceNanoseconds: UInt64 = 350_000_000
}

public struct Note: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var body: String
    public var spaceID: String?
    public var pinned: Bool
    public var archived: Bool
    public var deletedAt: Date?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = VaultID.make("note"),
        title: String = "",
        body: String = "",
        spaceID: String? = nil,
        pinned: Bool = false,
        archived: Bool = false,
        deletedAt: Date? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.spaceID = spaceID
        self.pinned = pinned
        self.archived = archived
        self.deletedAt = deletedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return "Untitled"
    }

    public var preview: String {
        body.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct Space: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var sortIndex: Int
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = VaultID.make("space"),
        name: String,
        sortIndex: Int = 0,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.sortIndex = sortIndex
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
    case checkbox
    case quote
    case code
    case attachment
}

public struct Block: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var noteID: String
    public var type: BlockType
    public var text: String
    public var sortIndex: Int
    public var contentHash: String
    public var headingPath: String?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = VaultID.make("block"),
        noteID: String,
        type: BlockType,
        text: String,
        sortIndex: Int,
        contentHash: String,
        headingPath: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.noteID = noteID
        self.type = type
        self.text = text
        self.sortIndex = sortIndex
        self.contentHash = contentHash
        self.headingPath = headingPath
        self.createdAt = createdAt
        self.updatedAt = updatedAt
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

public enum VaultID {
    public static func make(_ prefix: String) -> String {
        "\(prefix)_\(UUID().uuidString.lowercased())"
    }
}
