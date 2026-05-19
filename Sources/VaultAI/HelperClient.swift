import Foundation

public struct HelperHealth: Codable, Equatable, Sendable {
    public var status: String
    public var version: String
    public var runtime: String?

    public init(status: String, version: String, runtime: String? = nil) {
        self.status = status
        self.version = version
        self.runtime = runtime
    }
}

public struct HelperModel: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var displayName: String
    public var installed: Bool
    public var detail: String?
    public var estimatedSize: String?
    public var requiresLicenseAcceptance: Bool

    public init(
        id: String,
        displayName: String,
        installed: Bool,
        detail: String? = nil,
        estimatedSize: String? = nil,
        requiresLicenseAcceptance: Bool = false
    ) {
        self.id = id
        self.displayName = displayName
        self.installed = installed
        self.detail = detail
        self.estimatedSize = estimatedSize
        self.requiresLicenseAcceptance = requiresLicenseAcceptance
    }
}

public final class LocalHelperClient: Sendable {
    private let baseURL: URL
    private let token: String
    private let session: URLSession

    public init(baseURL: URL = URL(string: "http://127.0.0.1:48731")!, token: String, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.token = token
        self.session = session
    }

    public func health() async throws -> HelperHealth {
        try await get("/health")
    }

    public func models() async throws -> [HelperModel] {
        try await get("/models")
    }

    public func downloadModel(id: String) async throws -> String {
        let response: HelperActionResponse = try await post("/models/download", body: HelperModelActionRequest(id: id))
        return response.message
    }

    public func uninstallModel(id: String) async throws -> String {
        let response: HelperActionResponse = try await post("/models/uninstall", body: HelperModelActionRequest(id: id))
        return response.message
    }

    public func cancel(jobID: String) async throws -> String {
        let response: HelperActionResponse = try await post("/jobs/cancel", body: HelperJobCancelRequest(id: jobID))
        return response.message
    }

    public func generate(model: String, prompt: String) async throws -> String {
        let response: HelperGenerateResponse = try await post("/generate", body: HelperGenerateRequest(model: model, prompt: prompt))
        return response.text
    }

    public func generateStructured(model: String, prompt: String, schemaName: String, jsonSchema: String) async throws -> String {
        let response: HelperStructuredResponse = try await post(
            "/generate-structured",
            body: HelperStructuredRequest(model: model, prompt: prompt, schemaName: schemaName, jsonSchema: jsonSchema)
        )
        return response.json
    }

    public func embed(model: String, input: [String]) async throws -> [[Float]] {
        let response: HelperEmbeddingResponse = try await post("/embed", body: HelperEmbeddingRequest(model: model, input: input))
        return response.vectors
    }

    private func get<T: Decodable>(_ path: String) async throws -> T {
        var request = URLRequest(url: baseURL.appendingPathComponent(path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))))
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func post<RequestBody: Encodable, ResponseBody: Decodable>(_ path: String, body: RequestBody) async throws -> ResponseBody {
        var request = URLRequest(url: baseURL.appendingPathComponent(path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))))
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(ResponseBody.self, from: data)
    }
}

private struct HelperGenerateRequest: Codable {
    var model: String
    var prompt: String
}

private struct HelperGenerateResponse: Codable {
    var text: String
}

private struct HelperStructuredRequest: Codable {
    var model: String
    var prompt: String
    var schemaName: String
    var jsonSchema: String
}

private struct HelperStructuredResponse: Codable {
    var json: String
}

private struct HelperEmbeddingRequest: Codable {
    var model: String
    var input: [String]
}

private struct HelperEmbeddingResponse: Codable {
    var vectors: [[Float]]
}

private struct HelperModelActionRequest: Codable {
    var id: String
}

private struct HelperJobCancelRequest: Codable {
    var id: String
}

private struct HelperActionResponse: Codable {
    var status: String
    var message: String
}
