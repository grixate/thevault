import Foundation
import VaultAI
import VaultCore

struct LlamaRuntime {
    struct Pack {
        enum Kind {
            case embeddingGemmaDefault
            case generationHF(repo: String)
        }

        var id: String
        var displayName: String
        var detail: String
        var estimatedSize: String
        var requiresLicenseAcceptance: Bool
        var kind: Kind
    }

    static let packs: [Pack] = [
        Pack(
            id: "embeddinggemma-compatible",
            displayName: "EmbeddingGemma-compatible Search Pack",
            detail: "llama.cpp default EmbeddingGemma path for local semantic search.",
            estimatedSize: "< 200 MB RAM with quantization",
            requiresLicenseAcceptance: false,
            kind: .embeddingGemmaDefault
        ),
        Pack(
            id: "gemma-object-compatible",
            displayName: "Gemma 4 E2B Object Pack",
            detail: "ggml-org/gemma-4-E2B-it-GGUF:Q8_0 via llama.cpp for source-grounded extraction.",
            estimatedSize: "about 5 GB",
            requiresLicenseAcceptance: false,
            kind: .generationHF(repo: "ggml-org/gemma-4-E2B-it-GGUF:Q8_0")
        )
    ]

    var runtimeDescription: String {
        let cli = Self.executable("llama-cli")?.path ?? "missing llama-cli"
        let embedding = Self.executable("llama-embedding")?.path ?? "missing llama-embedding"
        return "\(cli); \(embedding)"
    }

    var available: Bool {
        Self.executable("llama-cli") != nil || Self.executable("llama-embedding") != nil
    }

    func helperModels() -> [HelperModel] {
        let cache = (try? Self.runCapture(executable: Self.executable("llama-cli"), arguments: ["--cache-list"], timeout: 10)) ?? ""
        return Self.packs.map { pack in
            HelperModel(
                id: pack.id,
                displayName: pack.displayName,
                installed: isInstalled(pack, cacheList: cache),
                detail: pack.detail,
                estimatedSize: pack.estimatedSize,
                requiresLicenseAcceptance: pack.requiresLicenseAcceptance
            )
        }
    }

    func download(packID: String) throws -> String {
        guard let pack = Self.packs.first(where: { $0.id == packID }) else {
            return "Unknown model pack."
        }
        switch pack.kind {
        case .embeddingGemmaDefault:
            _ = try Self.runCapture(
                executable: Self.executable("llama-embedding"),
                arguments: ["--embd-gemma-default", "--embd-output-format", "json", "-p", "The Vault local semantic search"],
                timeout: 900
            )
            return "EmbeddingGemma-compatible pack downloaded and warmed."
        case .generationHF(let repo):
            _ = try Self.runCapture(
                executable: Self.executable("llama-cli"),
                arguments: ["-hf", repo, "-n", "1", "-p", "OK"],
                timeout: 3_600
            )
            return "\(pack.displayName) downloaded and warmed."
        }
    }

    func uninstall(packID: String) -> String {
        "llama.cpp stores Hugging Face models in its shared cache. Use `llama-cli --cache-list` and llama.cpp cache tools to remove exact cached files."
    }

    func embed(_ request: EmbedRequest) throws -> [[Float]] {
        guard let executable = Self.executable("llama-embedding") else {
            return request.input.map { DeterministicEmbeddingService().embed($0) }
        }
        var vectors: [[Float]] = []
        for input in request.input {
            let output = try Self.runCapture(
                executable: executable,
                arguments: ["--embd-gemma-default", "--embd-output-format", "json", "-p", input],
                timeout: 120
            )
            if let parsed = Self.parseEmbeddingVectors(output), let first = parsed.first {
                vectors.append(first)
            } else {
                vectors.append(DeterministicEmbeddingService().embed(input))
            }
        }
        return vectors
    }

    func generate(_ request: GenerateRequest) throws -> String {
        guard objectPackInstalled(), let executable = Self.executable("llama-cli") else {
            return "Local llama.cpp object model is not installed. Install the Gemma 4 E2B Object Pack in Local Intelligence settings."
        }
        return try Self.runCapture(
            executable: executable,
            arguments: [
                "-hf", "ggml-org/gemma-4-E2B-it-GGUF:Q8_0",
                "-ngl", "99",
                "--single-turn",
                "--reasoning", "off",
                "-n", "256",
                "--temp", "0.2",
                "-p", request.prompt
            ],
            timeout: 180
        ).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func generateStructured(_ request: StructuredRequest) throws -> String? {
        guard objectPackInstalled(), let executable = Self.executable("llama-cli") else { return nil }
        let prompt = """
        Return strict JSON only. No markdown, no explanation.
        Shape: {"objects":[{"type":"idea|question|decision|task|claim|concept|source","title":"...","summary":"...","source_quote":"exact quote from the source","confidence":0.0}]}
        If there are no useful objects, return {"objects":[]}.

        \(request.prompt)
        """
        let grammarOutput = try Self.runCapture(
            executable: executable,
            arguments: [
                "-hf", "ggml-org/gemma-4-E2B-it-GGUF:Q8_0",
                "-ngl", "99",
                "--single-turn",
                "--reasoning", "off",
                "-n", "384",
                "--temp", "0",
                "--grammar", Self.objectExtractionGrammar,
                "-p", prompt
            ],
            timeout: 240
        )
        if !grammarOutput.localizedCaseInsensitiveContains("failed to parse grammar"),
           let json = Self.extractJSONObject(from: grammarOutput) {
            return json
        }

        let promptOnlyOutput = try Self.runCapture(
            executable: executable,
            arguments: [
                "-hf", "ggml-org/gemma-4-E2B-it-GGUF:Q8_0",
                "-ngl", "99",
                "--single-turn",
                "--reasoning", "off",
                "-n", "384",
                "--temp", "0",
                "-p", prompt
            ],
            timeout: 240
        )
        return Self.extractJSONObject(from: promptOnlyOutput)
    }

    private func objectPackInstalled() -> Bool {
        let cache = (try? Self.runCapture(executable: Self.executable("llama-cli"), arguments: ["--cache-list"], timeout: 10)) ?? ""
        return cache.localizedCaseInsensitiveContains("gemma-4-E2B-it-GGUF")
    }

    private func isInstalled(_ pack: Pack, cacheList: String) -> Bool {
        switch pack.kind {
        case .embeddingGemmaDefault:
            return cacheList.localizedCaseInsensitiveContains("embeddinggemma")
        case .generationHF(let repo):
            let repoName = repo.split(separator: ":").first.map(String.init) ?? repo
            return cacheList.localizedCaseInsensitiveContains(repoName.split(separator: "/").last.map(String.init) ?? repoName)
        }
    }

    static func executable(_ name: String) -> URL? {
        let helperDirectory = Bundle.main.executableURL?.deletingLastPathComponent()
        let candidates = [
            helperDirectory?.appendingPathComponent("LlamaRuntime/bin/\(name)").path,
            helperDirectory?.appendingPathComponent("../Resources/LlamaRuntime/bin/\(name)").standardized.path,
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/usr/bin/\(name)"
        ].compactMap { $0 }
        if let found = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return URL(fileURLWithPath: found)
        }
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        for directory in path.split(separator: ":") {
            let candidate = "\(directory)/\(name)"
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return URL(fileURLWithPath: candidate)
            }
        }
        return nil
    }

    static func runCapture(executable: URL?, arguments: [String], timeout: TimeInterval) throws -> String {
        guard let executable else { throw RuntimeError.missingExecutable }
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["LLAMA_LOG_COLORS"] = "0"
        process.environment = environment
        let output = Pipe()
        let error = Pipe()
        process.standardOutput = output
        process.standardError = error
        let stdoutBuffer = ProcessOutputBuffer()
        let stderrBuffer = ProcessOutputBuffer()
        output.fileHandleForReading.readabilityHandler = { handle in
            stdoutBuffer.append(handle.availableData)
        }
        error.fileHandleForReading.readabilityHandler = { handle in
            stderrBuffer.append(handle.availableData)
        }
        try process.run()

        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
            output.fileHandleForReading.readabilityHandler = nil
            error.fileHandleForReading.readabilityHandler = nil
            throw RuntimeError.timeout
        }

        output.fileHandleForReading.readabilityHandler = nil
        error.fileHandleForReading.readabilityHandler = nil
        stdoutBuffer.append(output.fileHandleForReading.readDataToEndOfFile())
        stderrBuffer.append(error.fileHandleForReading.readDataToEndOfFile())
        let stdout = stdoutBuffer.stringValue
        let stderr = stderrBuffer.stringValue
        guard process.terminationStatus == 0 else {
            throw RuntimeError.processFailed(stderr.isEmpty ? stdout : stderr)
        }
        return stdout.isEmpty ? stderr : stdout
    }

    static func parseEmbeddingVectors(_ output: String) -> [[Float]]? {
        guard let json = extractJSONFragment(from: output),
              let data = json.data(using: .utf8) else { return nil }
        if let array = try? JSONDecoder().decode([[Float]].self, from: data) {
            return array
        }
        if let response = try? JSONDecoder().decode(OpenAIEmbeddingLikeResponse.self, from: data) {
            return response.data.map(\.embedding)
        }
        return nil
    }

    static func extractJSONObject(from output: String) -> String? {
        let characters = Array(output)
        var lastValidObject: String?
        var lastObjectPayload: String?
        for start in characters.indices where characters[start] == "{" {
            guard let fragment = extractJSONFragment(from: characters, start: start),
                  let data = fragment.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) else { continue }
            lastValidObject = fragment
            if let dictionary = object as? [String: Any], dictionary["objects"] != nil {
                lastObjectPayload = fragment
            }
        }
        return lastObjectPayload ?? lastValidObject
    }

    static let objectExtractionGrammar = #"""
    root ::= "{" space "\"objects\"" space ":" space objects-array "}" space
    objects-array ::= "[" space (object ("," space object){0,7})? "]" space
    object ::= "{" space type-kv "," space title-kv "," space summary-kv "," space quote-kv "," space confidence-kv "}" space
    type-kv ::= "\"type\"" space ":" space object-type
    object-type ::= ("\"idea\"" | "\"question\"" | "\"decision\"" | "\"task\"" | "\"claim\"" | "\"concept\"" | "\"source\"") space
    title-kv ::= "\"title\"" space ":" space short-string
    summary-kv ::= "\"summary\"" space ":" space medium-string
    quote-kv ::= "\"source_quote\"" space ":" space quote-string
    confidence-kv ::= "\"confidence\"" space ":" space confidence
    short-string ::= "\"" char{1,140} "\"" space
    medium-string ::= "\"" char{1,420} "\"" space
    quote-string ::= "\"" char{1,800} "\"" space
    char ::= [^"\\\x7F\x00-\x1F] | "\\" (["\\bfnrt] | "u" hex hex hex hex)
    hex ::= [0-9a-fA-F]
    confidence ::= ("0" ("." [0-9]{1,3})? | "1" ("." "0"{1,3})?) space
    space ::= [ \n\t]*
    """#

    private static func extractJSONFragment(from output: String) -> String? {
        let characters = Array(output)
        guard let start = characters.firstIndex(where: { $0 == "{" || $0 == "[" }) else { return nil }
        return extractJSONFragment(from: characters, start: start)
    }

    private static func extractJSONFragment(from characters: [Character], start: Array<Character>.Index) -> String? {
        let opening = characters[start]
        let closing: Character = opening == "{" ? "}" : "]"
        var depth = 0
        var inString = false
        var escaped = false
        for index in start..<characters.count {
            let char = characters[index]
            if escaped {
                escaped = false
                continue
            }
            if char == "\\" {
                escaped = true
                continue
            }
            if char == "\"" {
                inString.toggle()
                continue
            }
            if inString { continue }
            if char == opening { depth += 1 }
            if char == closing {
                depth -= 1
                if depth == 0 {
                    return String(characters[start...index])
                }
            }
        }
        return nil
    }
}

enum RuntimeError: Error, LocalizedError {
    case missingExecutable
    case timeout
    case processFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingExecutable:
            return "llama.cpp executable was not found."
        case .timeout:
            return "llama.cpp runtime timed out."
        case .processFailed(let message):
            return message
        }
    }
}

private struct OpenAIEmbeddingLikeResponse: Decodable {
    var data: [Item]

    struct Item: Decodable {
        var embedding: [Float]
    }
}

private final class ProcessOutputBuffer: @unchecked Sendable {
    private var data = Data()
    private let lock = NSLock()

    func append(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    var stringValue: String {
        lock.lock()
        let snapshot = data
        lock.unlock()
        return String(data: snapshot, encoding: .utf8) ?? ""
    }
}
