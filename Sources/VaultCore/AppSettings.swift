import Foundation
import GRDB

public enum PrivacyMode: String, Codable, CaseIterable, Sendable {
    case localOnly
    case askBeforeSending
    case allowedForCurrentSpace
    case allowRemote
    case advancedManual

    public var displayName: String {
        switch self {
        case .localOnly:
            return "Local Only"
        case .askBeforeSending:
            return "Ask Before Remote"
        case .allowedForCurrentSpace:
            return "Allow Selected Spaces"
        case .allowRemote:
            return "Allow Remote"
        case .advancedManual:
            return "Advanced Manual"
        }
    }
}

public struct LocalIntelligenceSettings: Codable, Equatable, Sendable {
    public var semanticSearchEnabled: Bool
    public var objectExtractionEnabled: Bool
    public var privacyMode: PrivacyMode
    public var setupCompleted: Bool

    public init(
        semanticSearchEnabled: Bool = false,
        objectExtractionEnabled: Bool = false,
        privacyMode: PrivacyMode = .askBeforeSending,
        setupCompleted: Bool = false
    ) {
        self.semanticSearchEnabled = semanticSearchEnabled
        self.objectExtractionEnabled = objectExtractionEnabled
        self.privacyMode = privacyMode
        self.setupCompleted = setupCompleted
    }

    enum CodingKeys: String, CodingKey {
        case semanticSearchEnabled
        case objectExtractionEnabled
        case privacyMode
        case setupCompleted
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        semanticSearchEnabled = try container.decodeIfPresent(Bool.self, forKey: .semanticSearchEnabled) ?? false
        objectExtractionEnabled = try container.decodeIfPresent(Bool.self, forKey: .objectExtractionEnabled) ?? false
        privacyMode = try container.decodeIfPresent(PrivacyMode.self, forKey: .privacyMode) ?? .askBeforeSending
        setupCompleted = try container.decodeIfPresent(Bool.self, forKey: .setupCompleted) ?? false
    }
}

public enum VaultAppearanceMode: String, Codable, CaseIterable, Sendable {
    case system
    case light
    case dark
}

public enum VaultAccentChoice: String, Codable, CaseIterable, Sendable {
    case blue
    case indigo
    case graphite
}

public struct VaultUISettings: Codable, Equatable, Sendable {
    public var appearanceMode: VaultAppearanceMode
    public var accentChoice: VaultAccentChoice
    public var editorLineWidth: Double
    public var sidebarDensity: Double
    public var showWordCount: Bool
    public var focusModeEnabled: Bool

    public init(
        appearanceMode: VaultAppearanceMode = .system,
        accentChoice: VaultAccentChoice = .indigo,
        editorLineWidth: Double = 760,
        sidebarDensity: Double = 1,
        showWordCount: Bool = false,
        focusModeEnabled: Bool = false
    ) {
        self.appearanceMode = appearanceMode
        self.accentChoice = accentChoice
        self.editorLineWidth = editorLineWidth
        self.sidebarDensity = sidebarDensity
        self.showWordCount = showWordCount
        self.focusModeEnabled = focusModeEnabled
    }

    enum CodingKeys: String, CodingKey {
        case appearanceMode
        case accentChoice
        case editorLineWidth
        case sidebarDensity
        case showWordCount
        case focusModeEnabled
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        appearanceMode = try container.decodeIfPresent(VaultAppearanceMode.self, forKey: .appearanceMode) ?? .system
        accentChoice = try container.decodeIfPresent(VaultAccentChoice.self, forKey: .accentChoice) ?? .indigo
        editorLineWidth = try container.decodeIfPresent(Double.self, forKey: .editorLineWidth) ?? 760
        sidebarDensity = try container.decodeIfPresent(Double.self, forKey: .sidebarDensity) ?? 1
        showWordCount = try container.decodeIfPresent(Bool.self, forKey: .showWordCount) ?? false
        focusModeEnabled = try container.decodeIfPresent(Bool.self, forKey: .focusModeEnabled) ?? false
    }
}

public struct VaultGeneralSettings: Codable, Equatable, Sendable {
    public var openLastNoteOnLaunch: Bool
    public var defaultNewNoteLocation: String
    public var globalQuickCaptureShortcut: String
    public var lastSelectedNoteID: String?

    public init(
        openLastNoteOnLaunch: Bool = true,
        defaultNewNoteLocation: String = "current_scope",
        globalQuickCaptureShortcut: String = "",
        lastSelectedNoteID: String? = nil
    ) {
        self.openLastNoteOnLaunch = openLastNoteOnLaunch
        self.defaultNewNoteLocation = defaultNewNoteLocation
        self.globalQuickCaptureShortcut = globalQuickCaptureShortcut
        self.lastSelectedNoteID = lastSelectedNoteID
    }
}

public struct VaultSearchSettings: Codable, Equatable, Sendable {
    public var keywordSearchEnabled: Bool
    public var semanticSearchEnabled: Bool
    public var showResultReasons: Bool

    public init(
        keywordSearchEnabled: Bool = true,
        semanticSearchEnabled: Bool = false,
        showResultReasons: Bool = true
    ) {
        self.keywordSearchEnabled = keywordSearchEnabled
        self.semanticSearchEnabled = semanticSearchEnabled
        self.showResultReasons = showResultReasons
    }
}

public struct VaultProviderConfiguration: Codable, Equatable, Sendable {
    public var providerID: String
    public var enabled: Bool
    public var baseURL: String
    public var defaultModel: String
    public var cliCommand: String
    public var cliArguments: String
    public var cliTimeoutMilliseconds: Int

    public init(
        providerID: String,
        enabled: Bool = false,
        baseURL: String = "",
        defaultModel: String = "",
        cliCommand: String = "/usr/bin/env",
        cliArguments: String = "cat",
        cliTimeoutMilliseconds: Int = 60_000
    ) {
        self.providerID = providerID
        self.enabled = enabled
        self.baseURL = baseURL
        self.defaultModel = defaultModel
        self.cliCommand = cliCommand
        self.cliArguments = cliArguments
        self.cliTimeoutMilliseconds = cliTimeoutMilliseconds
    }
}

public struct VaultProviderSettings: Codable, Equatable, Sendable {
    public var configurations: [String: VaultProviderConfiguration]

    public init(configurations: [String: VaultProviderConfiguration] = [:]) {
        self.configurations = configurations
    }

    public func configuration(for providerID: String) -> VaultProviderConfiguration? {
        configurations[providerID]
    }
}

public final class SettingsStore: Sendable {
    private let database: VaultDatabase
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(database: VaultDatabase) {
        self.database = database
    }

    public func set<T: Encodable>(_ value: T, forKey key: String) async throws {
        let data = try encoder.encode(value)
        let json = String(data: data, encoding: .utf8) ?? "{}"
        try await database.writer.write { db in
            try db.execute(
                sql: """
                INSERT INTO app_settings (key, value_json, updated_at)
                VALUES (?, ?, ?)
                ON CONFLICT(key) DO UPDATE SET value_json = excluded.value_json, updated_at = excluded.updated_at
                """,
                arguments: [key, json, VaultDate.string(Date())]
            )
        }
    }

    public func value<T: Decodable & Sendable>(_ type: T.Type, forKey key: String, default defaultValue: T) async throws -> T {
        try await database.writer.read { db in
            guard let json: String = try String.fetchOne(db, sql: "SELECT value_json FROM app_settings WHERE key = ?", arguments: [key]),
                  let data = json.data(using: .utf8) else {
                return defaultValue
            }
            return (try? self.decoder.decode(type, from: data)) ?? defaultValue
        }
    }
}
