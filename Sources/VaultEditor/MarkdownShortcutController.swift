import AppKit
import Foundation

@MainActor
public enum MarkdownShortcutController {
    public static func applyReturn(in textView: NSTextView) -> Bool {
        let full = textView.string as NSString
        let cursor = min(textView.selectedRange().location, full.length)
        let lineRange = full.lineRange(for: NSRange(location: cursor, length: 0))
        let line = full.substring(with: lineRange).trimmingCharacters(in: .newlines)
        let trimmed = line.trimmingCharacters(in: .whitespaces)

        if trimmed == "-" || trimmed == "- " || trimmed == "- [ ]" || trimmed == "- [ ] " {
            textView.insertText("\n", replacementRange: lineRange)
            return true
        }
        if line.range(of: #"^\s*[-*]\s+\[[ xX]\]\s+"#, options: .regularExpression) != nil {
            let indent = leadingWhitespace(line)
            textView.insertText("\n\(indent)- [ ] ", replacementRange: textView.selectedRange())
            return true
        }
        if line.range(of: #"^\s*[-*]\s+"#, options: .regularExpression) != nil {
            let indent = leadingWhitespace(line)
            textView.insertText("\n\(indent)- ", replacementRange: textView.selectedRange())
            return true
        }
        if line.range(of: #"^\s*>\s+"#, options: .regularExpression) != nil {
            let indent = leadingWhitespace(line)
            textView.insertText("\n\(indent)> ", replacementRange: textView.selectedRange())
            return true
        }
        return false
    }

    public static func indentCurrentLine(in textView: NSTextView) -> Bool {
        replaceLine(in: textView) { line in
            guard line.range(of: #"^\s*([-*]\s+|\[[ xX]\]\s+)"#, options: .regularExpression) != nil else { return nil }
            return "  \(line)"
        }
    }

    public static func outdentCurrentLine(in textView: NSTextView) -> Bool {
        replaceLine(in: textView) { line in
            if line.hasPrefix("  ") { return String(line.dropFirst(2)) }
            if line.hasPrefix("\t") { return String(line.dropFirst()) }
            return nil
        }
    }

    public static func normalizeCheckboxSyntax(in textView: NSTextView) {
        replaceLine(in: textView) { line in
            if line.range(of: #"^\s*\[\s?\]\s+"#, options: .regularExpression) != nil {
                return line.replacingOccurrences(of: #"^\s*\[\s?\]\s+"#, with: "- [ ] ", options: .regularExpression)
            }
            if line.range(of: #"^\s*[-*]\s+\[\]\s+"#, options: .regularExpression) != nil {
                return line.replacingOccurrences(of: #"^\s*[-*]\s+\[\]\s+"#, with: "- [ ] ", options: .regularExpression)
            }
            return nil
        }
    }

    @discardableResult
    private static func replaceLine(in textView: NSTextView, transform: (String) -> String?) -> Bool {
        let full = textView.string as NSString
        let cursor = min(textView.selectedRange().location, full.length)
        let lineRange = full.lineRange(for: NSRange(location: cursor, length: 0))
        let original = full.substring(with: lineRange)
        let newline = original.hasSuffix("\n") ? "\n" : ""
        let line = original.trimmingCharacters(in: .newlines)
        guard let replacement = transform(line) else { return false }
        textView.insertText(replacement + newline, replacementRange: lineRange)
        return true
    }

    private static func leadingWhitespace(_ line: String) -> String {
        String(line.prefix { $0 == " " || $0 == "\t" })
    }
}
