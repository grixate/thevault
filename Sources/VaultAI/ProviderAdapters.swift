import Foundation

public enum ProviderError: Error, LocalizedError {
    case notImplemented(String)
    case missingAPIKey(String)
    case unsupportedOperation(String)
    case invalidResponse(String)
    case processFailed(String)

    public var errorDescription: String? {
        switch self {
        case .notImplemented(let provider):
            return "\(provider) is registered but not fully implemented yet."
        case .missingAPIKey(let provider):
            return "\(provider) needs an API key."
        case .unsupportedOperation(let operation):
            return "Unsupported provider operation: \(operation)."
        case .invalidResponse(let provider):
            return "\(provider) returned an invalid response."
        case .processFailed(let message):
            return message
        }
    }
}

public final class LocalHelperProvider: ModelProvider {
    public let id = "local_helper"
    public let displayName = "Local Helper"
    public let capabilities = ModelCapabilities.localAll
    private let client: LocalHelperClient

    public init(client: LocalHelperClient) {
        self.client = client
    }

    public func listModels() async throws -> [ProviderModel] {
        try await client.models().map { model in
            ProviderModel(id: model.id, displayName: model.displayName, capabilities: capabilities, costHint: model.estimatedSize)
        }
    }

    public func generate(_ request: GenerationRequest) async throws -> GenerationResponse {
        let text = try await client.generate(model: request.model, prompt: request.prompt)
        return GenerationResponse(text: text, model: request.model)
    }

    public func generateStructured(_ request: StructuredGenerationRequest) async throws -> StructuredGenerationResponse {
        let json = try await client.generateStructured(
            model: request.model,
            prompt: request.prompt,
            schemaName: request.schemaName,
            jsonSchema: request.jsonSchema
        )
        return StructuredGenerationResponse(json: json, model: request.model)
    }

    public func embed(_ request: EmbeddingRequest) async throws -> EmbeddingResponse {
        let vectors = try await client.embed(model: request.model, input: request.input)
        return EmbeddingResponse(vectors: vectors, model: request.model)
    }

    public func stream(_ request: GenerationRequest) -> AsyncThrowingStream<GenerationDelta, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    let response = try await generate(request)
                    continuation.yield(GenerationDelta(text: response.text))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}

public struct StubProvider: ModelProvider {
    public let id: String
    public let displayName: String
    public let capabilities: ModelCapabilities

    public init(descriptor: ProviderDescriptor) {
        self.id = descriptor.id
        self.displayName = descriptor.displayName
        self.capabilities = descriptor.capabilities
    }

    public func listModels() async throws -> [ProviderModel] {
        [ProviderModel(id: id, displayName: displayName, capabilities: capabilities)]
    }

    public func generate(_ request: GenerationRequest) async throws -> GenerationResponse {
        throw ProviderError.notImplemented(displayName)
    }

    public func generateStructured(_ request: StructuredGenerationRequest) async throws -> StructuredGenerationResponse {
        throw ProviderError.notImplemented(displayName)
    }

    public func embed(_ request: EmbeddingRequest) async throws -> EmbeddingResponse {
        throw ProviderError.unsupportedOperation("embed")
    }

    public func stream(_ request: GenerationRequest) -> AsyncThrowingStream<GenerationDelta, Error> {
        AsyncThrowingStream { continuation in
            continuation.finish(throwing: ProviderError.notImplemented(displayName))
        }
    }
}

public struct CLIProviderConfiguration: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var command: String
    public var args: [String]
    public var timeoutMilliseconds: Int

    public init(id: String, name: String, command: String, args: [String] = [], timeoutMilliseconds: Int = 60_000) {
        self.id = id
        self.name = name
        self.command = command
        self.args = args
        self.timeoutMilliseconds = timeoutMilliseconds
    }
}

public final class CLIProvider: ModelProvider {
    public let id: String
    public let displayName: String
    public let capabilities = ModelCapabilities.remoteGeneration
    private let configuration: CLIProviderConfiguration

    public init(configuration: CLIProviderConfiguration) {
        self.id = configuration.id
        self.displayName = configuration.name
        self.configuration = configuration
    }

    public func listModels() async throws -> [ProviderModel] {
        [ProviderModel(id: configuration.id, displayName: configuration.name, capabilities: capabilities)]
    }

    public func generate(_ request: GenerationRequest) async throws -> GenerationResponse {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: configuration.command)
        process.arguments = configuration.args
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        let errorPipe = Pipe()
        process.standardError = errorPipe
        try process.run()
        input.fileHandleForWriting.write(Data(request.prompt.utf8))
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            throw ProviderError.processFailed(String(data: data, encoding: .utf8) ?? "CLI provider failed.")
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        return GenerationResponse(text: String(data: data, encoding: .utf8) ?? "", model: request.model)
    }

    public func generateStructured(_ request: StructuredGenerationRequest) async throws -> StructuredGenerationResponse {
        let response = try await generate(GenerationRequest(model: request.model, prompt: request.prompt, contextPreview: request.contextPreview))
        return StructuredGenerationResponse(json: response.text, model: response.model)
    }

    public func embed(_ request: EmbeddingRequest) async throws -> EmbeddingResponse {
        throw ProviderError.unsupportedOperation("embed")
    }

    public func stream(_ request: GenerationRequest) -> AsyncThrowingStream<GenerationDelta, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    let response = try await generate(request)
                    continuation.yield(GenerationDelta(text: response.text))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}

public struct OpenAICompatibleConfiguration: Sendable {
    public var providerID: String
    public var displayName: String
    public var baseURL: URL
    public var apiKey: String?
    public var defaultHeaders: [String: String]

    public init(
        providerID: String,
        displayName: String,
        baseURL: URL,
        apiKey: String?,
        defaultHeaders: [String: String] = [:]
    ) {
        self.providerID = providerID
        self.displayName = displayName
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.defaultHeaders = defaultHeaders
    }
}

public final class OpenAICompatibleProvider: ModelProvider {
    public let id: String
    public let displayName: String
    public let capabilities = ModelCapabilities.remoteAll
    private let configuration: OpenAICompatibleConfiguration
    private let session: URLSession
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(configuration: OpenAICompatibleConfiguration, session: URLSession = .shared) {
        self.id = configuration.providerID
        self.displayName = configuration.displayName
        self.configuration = configuration
        self.session = session
    }

    public func listModels() async throws -> [ProviderModel] {
        [ProviderModel(id: "configured-default", displayName: "Configured default", capabilities: capabilities)]
    }

    public func generate(_ request: GenerationRequest) async throws -> GenerationResponse {
        let body = OpenAIChatRequest(
            model: request.model,
            messages: [.init(role: "user", content: request.prompt)],
            responseFormat: nil
        )
        let response: OpenAIChatResponse = try await post("chat/completions", body: body)
        guard let text = response.choices.first?.message.content else {
            throw ProviderError.invalidResponse(displayName)
        }
        return GenerationResponse(text: text, model: response.model ?? request.model)
    }

    public func generateStructured(_ request: StructuredGenerationRequest) async throws -> StructuredGenerationResponse {
        let responseFormat = OpenAIResponseFormat(
            type: "json_schema",
            jsonSchema: .init(name: request.schemaName, schema: AnyCodableJSON(rawJSON: request.jsonSchema), strict: true)
        )
        let body = OpenAIChatRequest(
            model: request.model,
            messages: [.init(role: "user", content: request.prompt)],
            responseFormat: responseFormat
        )
        let response: OpenAIChatResponse = try await post("chat/completions", body: body)
        guard let json = response.choices.first?.message.content else {
            throw ProviderError.invalidResponse(displayName)
        }
        return StructuredGenerationResponse(json: json, model: response.model ?? request.model)
    }

    public func embed(_ request: EmbeddingRequest) async throws -> EmbeddingResponse {
        let body = OpenAIEmbeddingRequest(model: request.model, input: request.input)
        let response: OpenAIEmbeddingResponse = try await post("embeddings", body: body)
        return EmbeddingResponse(vectors: response.data.sorted { $0.index < $1.index }.map(\.embedding), model: response.model ?? request.model)
    }

    public func stream(_ request: GenerationRequest) -> AsyncThrowingStream<GenerationDelta, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    let response = try await generate(request)
                    continuation.yield(GenerationDelta(text: response.text))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    private func post<RequestBody: Encodable, ResponseBody: Decodable>(_ path: String, body: RequestBody) async throws -> ResponseBody {
        guard let apiKey = configuration.apiKey, !apiKey.isEmpty else {
            throw ProviderError.missingAPIKey(displayName)
        }
        let url = configuration.baseURL.appendingPathComponent(path)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        for (key, value) in configuration.defaultHeaders {
            request.setValue(value, forHTTPHeaderField: key)
        }
        request.httpBody = try encoder.encode(body)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ProviderError.invalidResponse(displayName)
        }
        return try decoder.decode(ResponseBody.self, from: data)
    }
}

public final class AnthropicProvider: ModelProvider {
    public let id = "anthropic"
    public let displayName = "Anthropic"
    public let capabilities = ModelCapabilities.remoteGeneration
    private let apiKey: String?
    private let session: URLSession
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(apiKey: String?, session: URLSession = .shared) {
        self.apiKey = apiKey
        self.session = session
    }

    public func listModels() async throws -> [ProviderModel] {
        [ProviderModel(id: "configured-default", displayName: "Configured default", capabilities: capabilities)]
    }

    public func generate(_ request: GenerationRequest) async throws -> GenerationResponse {
        guard let apiKey, !apiKey.isEmpty else { throw ProviderError.missingAPIKey(displayName) }
        var urlRequest = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        urlRequest.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        urlRequest.httpBody = try encoder.encode(AnthropicMessagesRequest(
            model: request.model,
            maxTokens: 2048,
            messages: [.init(role: "user", content: request.prompt)]
        ))
        let (data, response) = try await session.data(for: urlRequest)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ProviderError.invalidResponse(displayName)
        }
        let decoded = try decoder.decode(AnthropicMessagesResponse.self, from: data)
        let text = decoded.content.map(\.text).joined(separator: "\n")
        return GenerationResponse(text: text, model: decoded.model ?? request.model)
    }

    public func generateStructured(_ request: StructuredGenerationRequest) async throws -> StructuredGenerationResponse {
        let prompt = """
        \(request.prompt)

        Return only JSON that conforms to this schema:
        \(request.jsonSchema)
        """
        let response = try await generate(GenerationRequest(
            model: request.model,
            prompt: prompt,
            contextPreview: request.contextPreview,
            sourceTitles: request.sourceTitles,
            objectTitles: request.objectTitles,
            estimatedTokens: request.estimatedTokens,
            includesSensitiveContent: request.includesSensitiveContent
        ))
        return StructuredGenerationResponse(json: response.text, model: response.model)
    }

    public func embed(_ request: EmbeddingRequest) async throws -> EmbeddingResponse {
        throw ProviderError.unsupportedOperation("embed")
    }

    public func stream(_ request: GenerationRequest) -> AsyncThrowingStream<GenerationDelta, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    let response = try await generate(request)
                    continuation.yield(GenerationDelta(text: response.text))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}

private struct OpenAIChatRequest: Encodable {
    var model: String
    var messages: [OpenAIMessage]
    var responseFormat: OpenAIResponseFormat?

    enum CodingKeys: String, CodingKey {
        case model
        case messages
        case responseFormat = "response_format"
    }
}

private struct OpenAIMessage: Codable {
    var role: String
    var content: String
}

private struct OpenAIResponseFormat: Encodable {
    var type: String
    var jsonSchema: JSONSchema

    enum CodingKeys: String, CodingKey {
        case type
        case jsonSchema = "json_schema"
    }

    struct JSONSchema: Encodable {
        var name: String
        var schema: AnyCodableJSON
        var strict: Bool
    }
}

private struct OpenAIChatResponse: Decodable {
    var model: String?
    var choices: [Choice]

    struct Choice: Decodable {
        var message: OpenAIMessage
    }
}

private struct OpenAIEmbeddingRequest: Encodable {
    var model: String
    var input: [String]
}

private struct OpenAIEmbeddingResponse: Decodable {
    var model: String?
    var data: [Embedding]

    struct Embedding: Decodable {
        var index: Int
        var embedding: [Float]
    }
}

private struct AnthropicMessagesRequest: Encodable {
    var model: String
    var maxTokens: Int
    var messages: [OpenAIMessage]

    enum CodingKeys: String, CodingKey {
        case model
        case maxTokens = "max_tokens"
        case messages
    }
}

private struct AnthropicMessagesResponse: Decodable {
    var model: String?
    var content: [Content]

    struct Content: Decodable {
        var type: String
        var text: String
    }
}

private struct AnyCodableJSON: Encodable {
    var rawJSON: String

    func encode(to encoder: Encoder) throws {
        let data = Data(rawJSON.utf8)
        let object = try JSONSerialization.jsonObject(with: data)
        var container = encoder.singleValueContainer()
        switch object {
        case let dictionary as [String: Any]:
            try container.encode(JSONValue.object(dictionary.mapValues(JSONValue.init)))
        case let array as [Any]:
            try container.encode(JSONValue.array(array.map(JSONValue.init)))
        default:
            try container.encode(JSONValue.null)
        }
    }
}

private enum JSONValue: Encodable {
    case object([String: JSONValue])
    case array([JSONValue])
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    init(_ value: Any) {
        switch value {
        case let dictionary as [String: Any]:
            self = .object(dictionary.mapValues(JSONValue.init))
        case let array as [Any]:
            self = .array(array.map(JSONValue.init))
        case let string as String:
            self = .string(string)
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                self = .bool(number.boolValue)
            } else {
                self = .number(number.doubleValue)
            }
        case let bool as Bool:
            self = .bool(bool)
        default:
            self = .null
        }
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case .object(let dictionary):
            var container = encoder.container(keyedBy: DynamicCodingKey.self)
            for (key, value) in dictionary {
                try container.encode(value, forKey: DynamicCodingKey(stringValue: key))
            }
        case .array(let array):
            var container = encoder.unkeyedContainer()
            for value in array {
                try container.encode(value)
            }
        case .string(let string):
            var container = encoder.singleValueContainer()
            try container.encode(string)
        case .number(let number):
            var container = encoder.singleValueContainer()
            try container.encode(number)
        case .bool(let bool):
            var container = encoder.singleValueContainer()
            try container.encode(bool)
        case .null:
            var container = encoder.singleValueContainer()
            try container.encodeNil()
        }
    }
}

private struct DynamicCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue: Int) {
        self.stringValue = "\(intValue)"
        self.intValue = intValue
    }
}
