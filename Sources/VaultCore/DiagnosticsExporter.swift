import Foundation

public struct DiagnosticsExporter: Sendable {
    public init() {}

    public func writeBundle(locations: VaultAppDataLocations, summary: [String: String]) throws -> URL {
        let timestamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let directory = locations.diagnostics.appendingPathComponent("diagnostics-\(timestamp)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let redactedSummary = summary.mapValues(Self.redact)
        let data = try JSONSerialization.data(withJSONObject: redactedSummary, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: directory.appendingPathComponent("summary.redacted.json"), options: .atomic)
        let readme = """
        The Vault diagnostics bundle.

        This bundle is redacted by default. It should not contain note bodies, API keys, prompts, model outputs, or source quotes.
        Created: \(Date())
        """
        try readme.write(to: directory.appendingPathComponent("README.txt"), atomically: true, encoding: .utf8)
        return directory
    }

    private static func redact(_ value: String) -> String {
        let lowered = value.lowercased()
        if lowered.contains("api") || lowered.contains("key") || lowered.contains("secret") || lowered.contains("token") {
            return "[redacted]"
        }
        return value.count > 500 ? String(value.prefix(500)) + "..." : value
    }
}
