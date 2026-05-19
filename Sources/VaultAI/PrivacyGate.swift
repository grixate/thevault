import Foundation
import VaultCore

public struct RemoteContextPreview: Codable, Equatable, Sendable {
    public var providerID: String
    public var modelID: String
    public var operation: String
    public var contextPreview: String
    public var sourceTitles: [String]
    public var objectTitles: [String]
    public var estimatedTokens: Int
    public var includesSensitiveContent: Bool

    public init(
        providerID: String,
        modelID: String,
        operation: String,
        contextPreview: String,
        sourceTitles: [String] = [],
        objectTitles: [String] = [],
        estimatedTokens: Int? = nil,
        includesSensitiveContent: Bool = false
    ) {
        self.providerID = providerID
        self.modelID = modelID
        self.operation = operation
        self.contextPreview = contextPreview
        self.sourceTitles = sourceTitles
        self.objectTitles = objectTitles
        self.estimatedTokens = estimatedTokens ?? max(1, contextPreview.count / 4)
        self.includesSensitiveContent = includesSensitiveContent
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
        sourceTitles: [String] = [],
        objectTitles: [String] = [],
        estimatedTokens: Int? = nil,
        includesSensitiveContent: Bool = false,
        currentSpaceAllowsRemote: Bool = false
    ) async -> Bool {
        if provider.capabilities.supportsOffline { return true }
        if mode == .localOnly {
            return false
        }
        if includesSensitiveContent {
            if mode == .allowedForCurrentSpace, !currentSpaceAllowsRemote {
                return false
            }
            guard let confirmer else { return false }
            return await confirmer.confirmRemoteContext(RemoteContextPreview(
                providerID: provider.id,
                modelID: model,
                operation: operation,
                contextPreview: contextPreview,
                sourceTitles: sourceTitles,
                objectTitles: objectTitles,
                estimatedTokens: estimatedTokens,
                includesSensitiveContent: true
            ))
        }
        switch mode {
        case .localOnly:
            return false
        case .allowedForCurrentSpace:
            return currentSpaceAllowsRemote
        case .allowRemote:
            return true
        case .advancedManual:
            return true
        case .askBeforeSending:
            guard let confirmer else { return false }
            return await confirmer.confirmRemoteContext(RemoteContextPreview(
                providerID: provider.id,
                modelID: model,
                operation: operation,
                contextPreview: contextPreview,
                sourceTitles: sourceTitles,
                objectTitles: objectTitles,
                estimatedTokens: estimatedTokens,
                includesSensitiveContent: includesSensitiveContent
            ))
        }
    }
}
