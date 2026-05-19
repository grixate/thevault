import Foundation
import VaultCore

public struct ModelCapabilities: Codable, Equatable, Sendable {
    public var supportsGeneration: Bool
    public var supportsStructuredOutput: Bool
    public var supportsEmbeddings: Bool
    public var supportsStreaming: Bool
    public var supportsToolUse: Bool
    public var supportsOffline: Bool
    public var supportsVision: Bool
    public var supportsAudio: Bool
    public var supportsReasoning: Bool
    public var supportsStoreFalse: Bool
    public var supportsJsonSchema: Bool
    public var supportsStrictTools: Bool
    public var maxContextTokens: Int?

    public init(
        supportsGeneration: Bool,
        supportsStructuredOutput: Bool,
        supportsEmbeddings: Bool,
        supportsStreaming: Bool,
        supportsToolUse: Bool,
        supportsOffline: Bool,
        supportsVision: Bool = false,
        supportsAudio: Bool = false,
        supportsReasoning: Bool = false,
        supportsStoreFalse: Bool = false,
        supportsJsonSchema: Bool = false,
        supportsStrictTools: Bool = false,
        maxContextTokens: Int? = nil
    ) {
        self.supportsGeneration = supportsGeneration
        self.supportsStructuredOutput = supportsStructuredOutput
        self.supportsEmbeddings = supportsEmbeddings
        self.supportsStreaming = supportsStreaming
        self.supportsToolUse = supportsToolUse
        self.supportsOffline = supportsOffline
        self.supportsVision = supportsVision
        self.supportsAudio = supportsAudio
        self.supportsReasoning = supportsReasoning
        self.supportsStoreFalse = supportsStoreFalse
        self.supportsJsonSchema = supportsJsonSchema
        self.supportsStrictTools = supportsStrictTools
        self.maxContextTokens = maxContextTokens
    }
}

public struct ProviderModel: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var displayName: String
    public var capabilities: ModelCapabilities
    public var costHint: String?

    public init(id: String, displayName: String, capabilities: ModelCapabilities, costHint: String? = nil) {
        self.id = id
        self.displayName = displayName
        self.capabilities = capabilities
        self.costHint = costHint
    }
}

public struct GenerationRequest: Codable, Equatable, Sendable {
    public var model: String
    public var prompt: String
    public var contextPreview: String?
    public var sourceTitles: [String]
    public var objectTitles: [String]
    public var estimatedTokens: Int?
    public var includesSensitiveContent: Bool

    public init(
        model: String,
        prompt: String,
        contextPreview: String? = nil,
        sourceTitles: [String] = [],
        objectTitles: [String] = [],
        estimatedTokens: Int? = nil,
        includesSensitiveContent: Bool = false
    ) {
        self.model = model
        self.prompt = prompt
        self.contextPreview = contextPreview
        self.sourceTitles = sourceTitles
        self.objectTitles = objectTitles
        self.estimatedTokens = estimatedTokens
        self.includesSensitiveContent = includesSensitiveContent
    }
}

public struct StructuredGenerationRequest: Codable, Equatable, Sendable {
    public var model: String
    public var prompt: String
    public var schemaName: String
    public var jsonSchema: String
    public var contextPreview: String?
    public var sourceTitles: [String]
    public var objectTitles: [String]
    public var estimatedTokens: Int?
    public var includesSensitiveContent: Bool

    public init(
        model: String,
        prompt: String,
        schemaName: String,
        jsonSchema: String,
        contextPreview: String? = nil,
        sourceTitles: [String] = [],
        objectTitles: [String] = [],
        estimatedTokens: Int? = nil,
        includesSensitiveContent: Bool = false
    ) {
        self.model = model
        self.prompt = prompt
        self.schemaName = schemaName
        self.jsonSchema = jsonSchema
        self.contextPreview = contextPreview
        self.sourceTitles = sourceTitles
        self.objectTitles = objectTitles
        self.estimatedTokens = estimatedTokens
        self.includesSensitiveContent = includesSensitiveContent
    }
}

public struct GenerationResponse: Codable, Equatable, Sendable {
    public var text: String
    public var model: String

    public init(text: String, model: String) {
        self.text = text
        self.model = model
    }
}

public struct StructuredGenerationResponse: Codable, Equatable, Sendable {
    public var json: String
    public var model: String

    public init(json: String, model: String) {
        self.json = json
        self.model = model
    }
}

public struct EmbeddingRequest: Codable, Equatable, Sendable {
    public var model: String
    public var input: [String]

    public init(model: String, input: [String]) {
        self.model = model
        self.input = input
    }
}

public struct EmbeddingResponse: Codable, Equatable, Sendable {
    public var vectors: [[Float]]
    public var model: String

    public init(vectors: [[Float]], model: String) {
        self.vectors = vectors
        self.model = model
    }
}

public struct GenerationDelta: Codable, Equatable, Sendable {
    public var text: String

    public init(text: String) {
        self.text = text
    }
}

public protocol ModelProvider: Sendable {
    var id: String { get }
    var displayName: String { get }
    var capabilities: ModelCapabilities { get }

    func listModels() async throws -> [ProviderModel]
    func generate(_ request: GenerationRequest) async throws -> GenerationResponse
    func generateStructured(_ request: StructuredGenerationRequest) async throws -> StructuredGenerationResponse
    func embed(_ request: EmbeddingRequest) async throws -> EmbeddingResponse
    func stream(_ request: GenerationRequest) -> AsyncThrowingStream<GenerationDelta, Error>
}

public struct ProviderDescriptor: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var displayName: String
    public var defaultModel: String
    public var capabilities: ModelCapabilities
    public var requiresAPIKey: Bool

    public init(
        id: String,
        displayName: String,
        defaultModel: String,
        capabilities: ModelCapabilities,
        requiresAPIKey: Bool
    ) {
        self.id = id
        self.displayName = displayName
        self.defaultModel = defaultModel
        self.capabilities = capabilities
        self.requiresAPIKey = requiresAPIKey
    }
}

public enum ProviderRegistry {
    public static let descriptors: [ProviderDescriptor] = [
        ProviderDescriptor(id: "local_helper", displayName: "Local Helper", defaultModel: "gemma-local", capabilities: .localAll, requiresAPIKey: false),
        ProviderDescriptor(id: "apple_foundation_models", displayName: "Apple Foundation Models", defaultModel: "system-default", capabilities: .localGeneration, requiresAPIKey: false),
        ProviderDescriptor(id: "openai", displayName: "OpenAI", defaultModel: "gpt-4.1-mini", capabilities: .remoteAll, requiresAPIKey: true),
        ProviderDescriptor(id: "anthropic", displayName: "Anthropic", defaultModel: "claude-sonnet-4", capabilities: .remoteGeneration, requiresAPIKey: true),
        ProviderDescriptor(id: "openrouter", displayName: "OpenRouter", defaultModel: "openrouter/auto", capabilities: .remoteAll, requiresAPIKey: true),
        ProviderDescriptor(id: "deepseek", displayName: "DeepSeek", defaultModel: "deepseek-v4-flash", capabilities: .remoteGeneration, requiresAPIKey: true),
        ProviderDescriptor(id: "moonshot_kimi", displayName: "Moonshot / Kimi", defaultModel: "kimi-k2", capabilities: .remoteGeneration, requiresAPIKey: true),
        ProviderDescriptor(id: "alibaba_qwen", displayName: "Alibaba Cloud / Qwen", defaultModel: "qwen-plus", capabilities: .remoteGeneration, requiresAPIKey: true),
        ProviderDescriptor(id: "custom_openai_compatible", displayName: "Custom OpenAI-compatible", defaultModel: "custom", capabilities: .remoteAll, requiresAPIKey: true),
        ProviderDescriptor(id: "local_openai_compatible", displayName: "Local OpenAI-compatible", defaultModel: "local", capabilities: .localAll, requiresAPIKey: false),
        ProviderDescriptor(id: "cli", displayName: "CLI Adapter", defaultModel: "cli", capabilities: .remoteGeneration, requiresAPIKey: false)
    ]
}

public extension ModelCapabilities {
    static let localAll = ModelCapabilities(
        supportsGeneration: true,
        supportsStructuredOutput: true,
        supportsEmbeddings: true,
        supportsStreaming: true,
        supportsToolUse: false,
        supportsOffline: true
    )

    static let localGeneration = ModelCapabilities(
        supportsGeneration: true,
        supportsStructuredOutput: true,
        supportsEmbeddings: false,
        supportsStreaming: true,
        supportsToolUse: false,
        supportsOffline: true
    )

    static let remoteAll = ModelCapabilities(
        supportsGeneration: true,
        supportsStructuredOutput: true,
        supportsEmbeddings: true,
        supportsStreaming: true,
        supportsToolUse: true,
        supportsOffline: false,
        supportsReasoning: true,
        supportsStoreFalse: true,
        supportsJsonSchema: true,
        supportsStrictTools: true
    )

    static let remoteGeneration = ModelCapabilities(
        supportsGeneration: true,
        supportsStructuredOutput: true,
        supportsEmbeddings: false,
        supportsStreaming: true,
        supportsToolUse: true,
        supportsOffline: false,
        supportsReasoning: true,
        supportsStrictTools: true
    )
}
