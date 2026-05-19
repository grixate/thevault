import Foundation

public enum TextRange {
    public static func safeRange(_ range: BlockRange, in text: String) -> Range<String.Index>? {
        Range(range.nsRange, in: text)
    }

    public static func safeSubstring(_ range: BlockRange, in text: String) -> String? {
        guard let swiftRange = safeRange(range, in: text) else { return nil }
        return String(text[swiftRange])
    }

    public static func utf16Range(of quote: String, in text: String) -> BlockRange? {
        let nsText = text as NSString
        let found = nsText.range(of: quote)
        guard found.location != NSNotFound else { return nil }
        return BlockRange(startUTF16: found.location, lengthUTF16: found.length)
    }

    public static func utf16Length(_ text: String) -> Int {
        (text as NSString).length
    }
}
