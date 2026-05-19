import Foundation
import VaultCore

public enum ObjectValidationResult: Equatable, Sendable {
    case accept(VaultObject)
    case reject(String)
}

public struct ObjectValidator: Sendable {
    public var existingObjects: [VaultObject]

    public init(existingObjects: [VaultObject] = []) {
        self.existingObjects = existingObjects
    }

    public func validate(
        proposal: ObjectProposal,
        sourceBlock: Block,
        sourceNoteID: String,
        provider: String,
        model: String,
        promptVersion: String = "object_extractor_v1"
    ) -> ObjectValidationResult {
        guard proposal.confidence >= 0, proposal.confidence <= 1 else {
            return .reject("Invalid confidence")
        }
        guard proposal.title.count >= 3, proposal.title.count <= 90 else {
            return .reject("Title length outside allowed range")
        }
        guard proposal.summary.count <= 280 else {
            return .reject("Summary too long")
        }
        guard proposal.sourceQuote.count >= 3, proposal.sourceQuote.count <= 500 else {
            return .reject("Source quote length outside allowed range")
        }
        guard sourceBlock.text.contains(proposal.sourceQuote) else {
            return .reject("Quote not found in source block")
        }
        guard !isNearDuplicate(proposal, sourceBlockID: sourceBlock.id) else {
            return .reject("Near duplicate")
        }

        return .accept(VaultObject(
            type: proposal.type,
            title: proposal.title,
            summary: proposal.summary,
            sourceNoteID: sourceNoteID,
            sourceBlockID: sourceBlock.id,
            sourceQuote: proposal.sourceQuote,
            confidence: proposal.confidence,
            status: .proposed,
            createdByProvider: provider,
            createdByModel: model,
            promptVersion: promptVersion,
            sourceContentHash: sourceBlock.contentHash
        ))
    }

    private func isNearDuplicate(_ proposal: ObjectProposal, sourceBlockID: String) -> Bool {
        let normalizedTitle = normalize(proposal.title)
        return existingObjects.contains { object in
            object.sourceBlockID == sourceBlockID &&
            object.type == proposal.type &&
            normalize(object.title) == normalizedTitle &&
            object.status != .dismissed &&
            object.status != .invalid
        }
    }

    private func normalize(_ text: String) -> String {
        text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct ObjectExtractionPayload: Codable, Equatable, Sendable {
    public var objects: [ObjectProposal]

    public init(objects: [ObjectProposal]) {
        self.objects = objects
    }

    enum CodingKeys: String, CodingKey {
        case objects
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        objects = try container.decode([DecodedObjectProposal].self, forKey: .objects).map(\.proposal)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(objects.map(DecodedObjectProposal.init), forKey: .objects)
    }
}

private struct DecodedObjectProposal: Codable {
    var type: VaultObjectType
    var title: String
    var summary: String
    var sourceQuote: String
    var confidence: Double

    var proposal: ObjectProposal {
        ObjectProposal(type: type, title: title, summary: summary, sourceQuote: sourceQuote, confidence: confidence)
    }

    init(_ proposal: ObjectProposal) {
        self.type = proposal.type
        self.title = proposal.title
        self.summary = proposal.summary
        self.sourceQuote = proposal.sourceQuote
        self.confidence = proposal.confidence
    }

    enum CodingKeys: String, CodingKey {
        case type
        case title
        case summary
        case sourceQuote = "source_quote"
        case confidence
    }
}

public enum ObjectExtractionSchema {
    public static let name = "vault_object_extraction_v1"
    public static let json = """
    {
      "type": "object",
      "additionalProperties": false,
      "required": ["objects"],
      "properties": {
        "objects": {
          "type": "array",
          "maxItems": 5,
          "items": {
            "type": "object",
            "additionalProperties": false,
            "required": ["type", "title", "summary", "source_quote", "confidence"],
            "properties": {
              "type": { "type": "string", "enum": ["idea", "question", "decision", "task", "claim", "concept", "source"] },
              "title": { "type": "string", "minLength": 3, "maxLength": 90 },
              "summary": { "type": "string", "minLength": 0, "maxLength": 280 },
              "source_quote": { "type": "string", "minLength": 3, "maxLength": 500 },
              "confidence": { "type": "number", "minimum": 0, "maximum": 1 }
            }
          }
        }
      }
    }
    """
}
