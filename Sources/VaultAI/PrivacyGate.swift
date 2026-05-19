import Foundation
import VaultCore

public struct RemoteContextPreview: Codable, Equatable, Sendable {
    public var providerID: String
    public var modelID: String
    public var operation: String
    public var contextPreview: String

    public init(providerID: String, modelID: String, operation: String, contextPreview: String) {
        self.providerID = providerID
        self.modelID = modelID
        self.operation = operation
        self.contextPreview = contextPreview
    }
}

public protocol RemoteContextConfirmer: Sendable {
    func confirmRemoteContext(_ preview: RemoteContextPreview) async -> Bool
}

public struct RemotePrivacyGate: Sendable {
    public var mode: PrivacyMode
    public var confirmer: (any RemoteContextConfirmer)?

    public init(mode: PrivacyMode, confirmer: (any RemoteContextConfirmer)? = nil) {
        self.mode = mode
        self.confirmer = confirmer
    }

    public func canSend(
        provider: ProviderDescriptor,
        model: String,
        operation: String,
        contextPreview: String,
        currentSpaceAllowsRemote: Bool = false
    ) async -> Bool {
        if provider.capabilities.supportsOffline { return true }
        switch mode {
        case .localOnly:
            return false
        case .allowedForCurrentSpace:
            return currentSpaceAllowsRemote
        case .advancedManual:
            return true
        case .askBeforeSending:
            guard let confirmer else { return false }
            return await confirmer.confirmRemoteContext(RemoteContextPreview(
                providerID: provider.id,
                modelID: model,
                operation: operation,
                contextPreview: contextPreview
            ))
        }
    }
}
