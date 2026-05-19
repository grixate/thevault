import Foundation

public struct VaultAppDataLocations: Codable, Equatable, Sendable {
    public var applicationSupport: URL
    public var database: URL
    public var models: URL
    public var caches: URL
    public var logs: URL
    public var diagnostics: URL

    public init(applicationSupport: URL, database: URL, models: URL, caches: URL, logs: URL, diagnostics: URL) {
        self.applicationSupport = applicationSupport
        self.database = database
        self.models = models
        self.caches = caches
        self.logs = logs
        self.diagnostics = diagnostics
    }

    public static func live() throws -> VaultAppDataLocations {
        let fileManager = FileManager.default
        let support = try VaultDatabase.applicationSupportURL()
        let models = support.appendingPathComponent("Models", isDirectory: true)
        let diagnostics = support.appendingPathComponent("Diagnostics", isDirectory: true)
        let cachesBase = try fileManager.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let caches = cachesBase.appendingPathComponent("The Vault", isDirectory: true)
        let logsBase = try fileManager.url(for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let logs = logsBase.appendingPathComponent("Logs/The Vault", isDirectory: true)
        for url in [support, models, caches, logs, diagnostics] {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return VaultAppDataLocations(
            applicationSupport: support,
            database: support.appendingPathComponent("vault.sqlite"),
            models: models,
            caches: caches,
            logs: logs,
            diagnostics: diagnostics
        )
    }

    public func diskUsageBytes() -> Int64 {
        [applicationSupport, models, caches, logs].reduce(Int64(0)) { partial, url in
            partial + Self.directorySize(url)
        }
    }

    private static func directorySize(_ url: URL) -> Int64 {
        let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles])
        var total: Int64 = 0
        while let file = enumerator?.nextObject() as? URL {
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
            total += size
        }
        return total
    }
}
