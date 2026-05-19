import Foundation

public struct LocalModelRegistry: Sendable {
    public var packs: [LocalModelPack]

    public init(packs: [LocalModelPack]) {
        self.packs = packs
    }

    public static func load(from url: URL) throws -> LocalModelRegistry {
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        if let wrapper = try? decoder.decode(RegistryFile.self, from: data) {
            return LocalModelRegistry(packs: wrapper.localPacks)
        }
        return LocalModelRegistry(packs: try decoder.decode([LocalModelPack].self, from: data))
    }

    public static func bundledOrDefault(bundle: Bundle = .main) -> LocalModelRegistry {
        if let url = bundle.url(forResource: "default_models", withExtension: "json", subdirectory: "ModelRegistry"),
           let registry = try? load(from: url) {
            return registry
        }
        return LocalModelRegistry(packs: [
            LocalModelPack(
                id: "embeddinggemma-compatible",
                displayName: "EmbeddingGemma-compatible Search Pack",
                purpose: "semantic_search",
                estimatedSize: "< 200 MB RAM with quantization"
            ),
            LocalModelPack(
                id: "gemma-object-compatible",
                displayName: "Gemma-compatible Object Extraction Pack",
                purpose: "object_extraction",
                estimatedSize: "about 5 GB"
            )
        ])
    }
}

private struct RegistryFile: Decodable {
    var packs: [RegistryPack]

    var localPacks: [LocalModelPack] {
        packs.map {
            LocalModelPack(
                id: $0.id,
                displayName: $0.displayName,
                purpose: $0.purpose,
                estimatedSize: $0.estimatedSize,
                required: $0.required
            )
        }
    }
}

private struct RegistryPack: Decodable {
    var id: String
    var displayName: String
    var purpose: String
    var estimatedSize: String
    var required: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case displayName
        case purpose
        case estimatedSize
        case required
        case licenseRequired
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        displayName = try container.decode(String.self, forKey: .displayName)
        purpose = try container.decode(String.self, forKey: .purpose)
        estimatedSize = try container.decode(String.self, forKey: .estimatedSize)
        required = (try? container.decode(Bool.self, forKey: .required))
            ?? (try? container.decode(Bool.self, forKey: .licenseRequired))
            ?? false
    }
}
