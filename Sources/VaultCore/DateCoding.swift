import Foundation

public enum VaultDate {
    private static func formatter() -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }

    public static func string(_ date: Date) -> String {
        formatter().string(from: date)
    }

    public static func date(_ string: String) -> Date {
        formatter().date(from: string) ?? ISO8601DateFormatter().date(from: string) ?? Date()
    }
}
