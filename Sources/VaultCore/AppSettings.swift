import Foundation
import GRDB

public enum PrivacyMode: String, Codable, CaseIterable, Sendable {
    case localOnly
    case askBeforeSending
    case allowedForCurrentSpace
    case advancedManual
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
