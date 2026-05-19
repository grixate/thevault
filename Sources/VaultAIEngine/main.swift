import Foundation
import Network
import VaultAI
import VaultCore

struct EngineResponse: Codable {
    var status: String
    var message: String
}

let arguments = Array(CommandLine.arguments.dropFirst())

if arguments.contains("--serve") {
    let token = value(after: "--token", in: arguments) ?? UUID().uuidString
    let port = UInt16(value(after: "--port", in: arguments) ?? "48731") ?? 48731
    let server = try VaultAIHTTPServer(port: port, token: token)
    try server.start()
} else if arguments.contains("--health") {
    let runtime = LlamaRuntime()
    printJSON(HelperHealth(status: "ok", version: "0.1.0", runtime: runtime.runtimeDescription))
} else if arguments.contains("--models") {
    printJSON(LlamaRuntime().helperModels())
} else {
    printJSON(EngineResponse(
        status: "stub",
        message: "VaultAIEngine endpoints are scaffolded. Use --serve --token <token>, --health, or --models."
    ))
}

func value(after flag: String, in arguments: [String]) -> String? {
    guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
    return arguments[index + 1]
}

func printJSON<T: Encodable>(_ value: T) {
    let data = (try? JSONEncoder().encode(value)) ?? Data("{}".utf8)
    print(String(data: data, encoding: .utf8) ?? "{}")
}

final class VaultAIHTTPServer {
    private let listener: NWListener
    private let token: String
    private let runtime = LlamaRuntime()

    init(port: UInt16, token: String) throws {
        self.token = token
        guard let endpointPort = NWEndpoint.Port(rawValue: port) else {
            throw RuntimeError.processFailed("Invalid helper port: \(port)")
        }
        self.listener = try NWListener(using: .tcp, on: endpointPort)
    }

    func start() throws {
        listener.newConnectionHandler = { [token, runtime] connection in
            connection.start(queue: .global(qos: .userInitiated))
            Self.receive(on: connection, token: token, runtime: runtime, buffer: Data())
        }
        listener.start(queue: .main)
        fputs("VaultAIEngine listening on 127.0.0.1:\(listener.port?.rawValue ?? 0)\n", stderr)
        dispatchMain()
    }

    private static func receive(on connection: NWConnection, token: String, runtime: LlamaRuntime, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, isComplete, error in
            if error != nil {
                send(status: 400, body: EngineResponse(status: "error", message: "Bad request"), on: connection)
                return
            }
            var nextBuffer = buffer
            if let data {
                nextBuffer.append(data)
            }
            guard let request = String(data: nextBuffer, encoding: .utf8) else {
                send(status: 400, body: EngineResponse(status: "error", message: "Bad request"), on: connection)
                return
            }
            guard isComplete || httpRequestIsComplete(request) else {
                receive(on: connection, token: token, runtime: runtime, buffer: nextBuffer)
                return
            }
            handle(request, token: token, runtime: runtime, on: connection)
        }
    }

    private static func httpRequestIsComplete(_ request: String) -> Bool {
        guard let headerEnd = request.range(of: "\r\n\r\n") else { return false }
        let header = String(request[..<headerEnd.lowerBound])
        let body = String(request[headerEnd.upperBound...])
        let contentLength = header
            .components(separatedBy: "\r\n")
            .first { $0.lowercased().hasPrefix("content-length:") }
            .flatMap { Int($0.split(separator: ":", maxSplits: 1).last?.trimmingCharacters(in: .whitespaces) ?? "") } ?? 0
        return body.utf8.count >= contentLength
    }

    private static func handle(_ request: String, token: String, runtime: LlamaRuntime, on connection: NWConnection) {
        let lines = request.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            send(status: 400, body: EngineResponse(status: "error", message: "Bad request"), on: connection)
            return
        }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else {
            send(status: 400, body: EngineResponse(status: "error", message: "Bad request"), on: connection)
            return
        }
        let method = String(parts[0])
        let path = String(parts[1]).split(separator: "?").first.map(String.init) ?? "/"
        let authorized = lines.contains { $0.trimmingCharacters(in: .whitespaces) == "Authorization: Bearer \(token)" }
        guard authorized else {
            send(status: 401, body: EngineResponse(status: "unauthorized", message: "Missing or invalid bearer token."), on: connection)
            return
        }

        let body = request.components(separatedBy: "\r\n\r\n").dropFirst().joined(separator: "\r\n\r\n")

        switch (method, path) {
        case ("GET", "/health"), ("GET", "/status"):
            send(status: 200, body: HelperHealth(status: "ok", version: "0.1.0", runtime: runtime.runtimeDescription), on: connection)
        case ("GET", "/models"):
            send(status: 200, body: runtime.helperModels(), on: connection)
        case ("POST", "/models/download"):
            let request = decode(ModelActionRequest.self, from: body)
            do {
                let message = try runtime.download(packID: request?.id ?? "")
                send(status: 202, body: EngineResponse(status: "queued", message: message), on: connection)
            } catch {
                send(status: 500, body: EngineResponse(status: "failed", message: error.localizedDescription), on: connection)
            }
        case ("POST", "/models/uninstall"):
            let request = decode(ModelActionRequest.self, from: body)
            send(status: 202, body: EngineResponse(status: "queued", message: runtime.uninstall(packID: request?.id ?? "")), on: connection)
        case ("POST", "/embed"):
            let request = decode(EmbedRequest.self, from: body)
            do {
                let request = request ?? EmbedRequest(model: DeterministicEmbeddingService.modelID, input: [])
                let vectors = try runtime.embed(request)
                send(status: 200, body: EmbedStubResponse(vectors: vectors, model: request.model), on: connection)
            } catch {
                let request = request ?? EmbedRequest(model: DeterministicEmbeddingService.modelID, input: [])
                let vectors = request.input.map { DeterministicEmbeddingService().embed($0) }
                send(status: 200, body: EmbedStubResponse(vectors: vectors, model: DeterministicEmbeddingService.modelID), on: connection)
            }
        case ("POST", "/generate"):
            let request = decode(GenerateRequest.self, from: body)
            let text = (try? request.map(runtime.generate)) ?? request.map { "Local helper response for \($0.model): \($0.prompt.prefix(240))" } ?? ""
            send(status: 200, body: GenerateStubResponse(text: text, model: request?.model ?? "local-helper"), on: connection)
        case ("POST", "/generate-structured"):
            let request = decode(StructuredRequest.self, from: body)
            let json = (try? request.flatMap(runtime.generateStructured)) ?? objectExtractionJSON(from: request?.prompt ?? "")
            send(status: 200, body: StructuredStubResponse(json: json, model: request?.model ?? "local-helper"), on: connection)
        case ("POST", "/jobs/cancel"):
            send(status: 202, body: EngineResponse(status: "cancelled", message: "Cancellation accepted by stub helper."), on: connection)
        default:
            send(status: 404, body: EngineResponse(status: "not_found", message: "Unknown endpoint."), on: connection)
        }
    }

    private static func send<T: Encodable>(status: Int, body: T, on connection: NWConnection) {
        let data = (try? JSONEncoder().encode(body)) ?? Data("{}".utf8)
        let reason = reasonPhrase(status)
        var response = Data("HTTP/1.1 \(status) \(reason)\r\nContent-Type: application/json\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n".utf8)
        response.append(data)
        connection.send(content: response, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private static func reasonPhrase(_ status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 202: return "Accepted"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 404: return "Not Found"
        case 500: return "Internal Server Error"
        default: return "OK"
        }
    }

    private static func decode<T: Decodable>(_ type: T.Type, from body: String) -> T? {
        guard let data = body.data(using: .utf8), !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func objectExtractionJSON(from prompt: String) -> String {
        let block = prompt
            .components(separatedBy: "Source block:")
            .last?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? prompt
        let line = block.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? block.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.count >= 3 else { return #"{"objects":[]}"# }
        let lower = line.lowercased()
        let type: String?
        if lower.contains("decision:") {
            type = "decision"
        } else if line.hasSuffix("?") {
            type = "question"
        } else if lower.contains("todo") || lower.contains("[ ]") || lower.contains("- [ ]") {
            type = "task"
        } else if lower.contains("claim:") {
            type = "claim"
        } else if lower.contains("source:") {
            type = "source"
        } else if lower.contains("concept:") {
            type = "concept"
        } else if lower.contains("idea:") {
            type = "idea"
        } else {
            type = nil
        }
        guard let type else { return #"{"objects":[]}"# }
        let title = line
            .replacingOccurrences(of: #"(?i)^\s*(decision|claim|source|concept|idea)\s*:\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "- [ ]", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let object = EngineObject(
            type: type,
            title: String(title.prefix(90)),
            summary: "Source-grounded \(type) extracted locally.",
            sourceQuote: String(line.prefix(500)),
            confidence: 0.86
        )
        let payload = EngineObjectPayload(objects: [object])
        guard let data = try? JSONEncoder().encode(payload) else { return #"{"objects":[]}"# }
        return String(data: data, encoding: .utf8) ?? #"{"objects":[]}"#
    }
}

struct ModelActionRequest: Codable {
    var id: String
}

struct GenerateRequest: Codable {
    var model: String
    var prompt: String
}

struct StructuredRequest: Codable {
    var model: String
    var prompt: String
    var schemaName: String?
    var jsonSchema: String?
}

struct EmbedRequest: Codable {
    var model: String
    var input: [String]
}

struct EngineObjectPayload: Codable {
    var objects: [EngineObject]
}

struct EngineObject: Codable {
    var type: String
    var title: String
    var summary: String
    var sourceQuote: String
    var confidence: Double

    enum CodingKeys: String, CodingKey {
        case type
        case title
        case summary
        case sourceQuote = "source_quote"
        case confidence
    }
}

struct EmbedStubResponse: Codable {
    var vectors: [[Float]]
    var model: String
}

struct GenerateStubResponse: Codable {
    var text: String
    var model: String
}

struct StructuredStubResponse: Codable {
    var json: String
    var model: String
}
