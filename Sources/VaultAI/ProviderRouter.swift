import Foundation
import VaultCore

public actor ProviderRouter {
    private var providers: [String: any ModelProvider]
    private var descriptors: [String: ProviderDescriptor]
    private let privacyGate: RemotePrivacyGate
    private let runStore: ProviderRunStore?

    public init(
        providers: [any ModelProvider],
        descriptors: [ProviderDescriptor] = ProviderRegistry.descriptors,
        privacyGate: RemotePrivacyGate,
        runStore: ProviderRunStore? = nil
    ) {
        self.providers = Dictionary(uniqueKeysWithValues: providers.map { ($0.id, $0) })
        self.descriptors = Dictionary(uniqueKeysWithValues: descriptors.map { ($0.id, $0) })
        self.privacyGate = privacyGate
        self.runStore = runStore
    }

    public func register(_ provider: any ModelProvider, descriptor: ProviderDescriptor? = nil) {
        providers[provider.id] = provider
        if let descriptor {
            descriptors[descriptor.id] = descriptor
        }
    }

    public func generate(providerID: String, request: GenerationRequest, currentSpaceAllowsRemote: Bool = false) async throws -> GenerationResponse {
        let provider = try providerForID(providerID)
        let descriptor = descriptors[providerID] ?? ProviderDescriptor(
            id: provider.id,
            displayName: provider.displayName,
            defaultModel: request.model,
            capabilities: provider.capabilities,
            requiresAPIKey: !provider.capabilities.supportsOffline
        )
        let preview = request.contextPreview ?? String(request.prompt.prefix(900))
        guard await privacyGate.canSend(provider: descriptor, model: request.model, operation: "generate", contextPreview: preview, currentSpaceAllowsRemote: currentSpaceAllowsRemote) else {
            try await record(providerID: providerID, modelID: request.model, operation: "generate", input: preview, output: nil, status: "cancelled", error: nil, startedAt: Date())
            throw ProviderError.unsupportedOperation("Remote context was not approved")
        }
        let startedAt = Date()
        do {
            let response = try await provider.generate(request)
            try await record(providerID: providerID, modelID: request.model, operation: "generate", input: preview, output: response.text, status: "succeeded", error: nil, startedAt: startedAt)
            return response
        } catch {
            try await record(providerID: providerID, modelID: request.model, operation: "generate", input: preview, output: nil, status: "failed", error: error.localizedDescription, startedAt: startedAt)
            throw error
        }
    }

    public func generateStructured(providerID: String, request: StructuredGenerationRequest, currentSpaceAllowsRemote: Bool = false) async throws -> StructuredGenerationResponse {
        let provider = try providerForID(providerID)
        let descriptor = descriptors[providerID] ?? ProviderDescriptor(
            id: provider.id,
            displayName: provider.displayName,
            defaultModel: request.model,
            capabilities: provider.capabilities,
            requiresAPIKey: !provider.capabilities.supportsOffline
        )
        let preview = request.contextPreview ?? String(request.prompt.prefix(900))
        guard await privacyGate.canSend(provider: descriptor, model: request.model, operation: "generate_structured", contextPreview: preview, currentSpaceAllowsRemote: currentSpaceAllowsRemote) else {
            try await record(providerID: providerID, modelID: request.model, operation: "generate_structured", input: preview, output: nil, status: "cancelled", error: nil, startedAt: Date())
            throw ProviderError.unsupportedOperation("Remote context was not approved")
        }
        let startedAt = Date()
        do {
            let response = try await provider.generateStructured(request)
            try await record(providerID: providerID, modelID: request.model, operation: "generate_structured", input: preview, output: response.json, status: "succeeded", error: nil, startedAt: startedAt)
            return response
        } catch {
            try await record(providerID: providerID, modelID: request.model, operation: "generate_structured", input: preview, output: nil, status: "failed", error: error.localizedDescription, startedAt: startedAt)
            throw error
        }
    }

    private func providerForID(_ id: String) throws -> any ModelProvider {
        guard let provider = providers[id] else { throw ProviderError.notImplemented(id) }
        return provider
    }

    private func record(
        providerID: String,
        modelID: String,
        operation: String,
        input: String,
        output: String?,
        status: String,
        error: String?,
        startedAt: Date
    ) async throws {
        let run = ProviderRun(
            providerID: providerID,
            modelID: modelID,
            operation: operation,
            inputHash: Hashing.sha256(input),
            inputPreview: String(input.prefix(500)),
            outputJSON: output.map { String($0.prefix(4_000)) },
            status: status,
            errorMessage: error,
            durationMilliseconds: Int(Date().timeIntervalSince(startedAt) * 1000)
        )
        try await runStore?.record(run)
    }
}
