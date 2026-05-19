import AppKit
import Foundation
import OSLog
import VaultCore

@MainActor
public enum MarkdownStylingEngine {
    private static let fullRestyleLimit = 20_000

    public static func apply(to textView: NSTextView, preferences: EditorPreferences, changedRange: NSRange? = nil) {
        let signpost = OSSignpostID(log: VaultLog.editorPoints)
        os_signpost(.begin, log: VaultLog.editorPoints, name: "style_update", signpostID: signpost)
        defer { os_signpost(.end, log: VaultLog.editorPoints, name: "style_update", signpostID: signpost) }

        let string = textView.string as NSString
        let fullRange = NSRange(location: 0, length: string.length)
        let targetRange: NSRange
        if string.length > fullRestyleLimit, let changedRange {
            targetRange = string.paragraphRange(for: changedRange)
        } else {
            targetRange = fullRange
        }

        let storage = textView.textStorage
        let baseFont = NSFont.systemFont(ofSize: preferences.fontSize)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = preferences.lineHeightMultiple
        storage?.beginEditing()
        storage?.setAttributes([
            .font: baseFont,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph
        ], range: targetRange)

        applyLineStyles(storage: storage, text: string, in: targetRange, baseFont: baseFont, preferences: preferences)
        applyInlineStyles(storage: storage, text: string, in: targetRange, baseFont: baseFont)
        storage?.endEditing()
    }

    private static func applyLineStyles(storage: NSTextStorage?, text: NSString, in range: NSRange, baseFont: NSFont, preferences: EditorPreferences) {
        var location = range.location
        let maxLocation = min(NSMaxRange(range), text.length)
        while location < maxLocation {
            let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
            let line = text.substring(with: lineRange).trimmingCharacters(in: .newlines)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let safeRange = NSIntersectionRange(lineRange, range)
            if trimmed.hasPrefix("# ") {
                storage?.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: preferences.fontSize + 9), range: safeRange)
            } else if trimmed.hasPrefix("## ") {
                storage?.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: preferences.fontSize + 5), range: safeRange)
            } else if trimmed.hasPrefix("### ") {
                storage?.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: preferences.fontSize + 2), range: safeRange)
            } else if trimmed.hasPrefix(">") {
                let quoteParagraph = NSMutableParagraphStyle()
                quoteParagraph.firstLineHeadIndent = 18
                quoteParagraph.headIndent = 18
                quoteParagraph.lineHeightMultiple = preferences.lineHeightMultiple
                storage?.addAttributes([
                    .foregroundColor: NSColor.secondaryLabelColor,
                    .paragraphStyle: quoteParagraph
                ], range: safeRange)
            } else if trimmed.hasPrefix("```") {
                storage?.addAttribute(.font, value: NSFont.monospacedSystemFont(ofSize: preferences.fontSize - 1, weight: .regular), range: safeRange)
            }
            location = NSMaxRange(lineRange)
        }
    }

    private static func applyInlineStyles(storage: NSTextStorage?, text: NSString, in range: NSRange, baseFont: NSFont) {
        applyRegex(#"https?://[^\s\])>]+"#, text: text, range: range) {
            storage?.addAttributes([.foregroundColor: NSColor.linkColor, .underlineStyle: NSUnderlineStyle.single.rawValue], range: $0)
        }
        applyRegex(#"\*\*([^*\n]+)\*\*"#, text: text, range: range) {
            storage?.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: baseFont.pointSize), range: $0)
        }
        applyRegex(#"(?<!\*)\*([^*\n]+)\*(?!\*)"#, text: text, range: range) {
            let italic = NSFontManager.shared.convert(baseFont, toHaveTrait: .italicFontMask)
            storage?.addAttribute(.font, value: italic, range: $0)
        }
        applyRegex(#"`([^`\n]+)`"#, text: text, range: range) {
            storage?.addAttributes([
                .font: NSFont.monospacedSystemFont(ofSize: baseFont.pointSize - 1, weight: .regular),
                .backgroundColor: NSColor.quaternaryLabelColor.withAlphaComponent(0.18)
            ], range: $0)
        }
        applyRegex(#"\[\[[^\]]+\]\]"#, text: text, range: range) {
            storage?.addAttributes([.foregroundColor: NSColor.controlAccentColor, .underlineStyle: NSUnderlineStyle.single.rawValue], range: $0)
        }
    }

    private static func applyRegex(_ pattern: String, text: NSString, range: NSRange, apply: (NSRange) -> Void) {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
        regex.enumerateMatches(in: text as String, range: range) { match, _, _ in
            guard let match else { return }
            apply(match.range)
        }
    }
}

@MainActor
public enum SourceHighlighter {
    public static func apply(_ highlight: SourceHighlight, to textView: NSTextView) {
        let nsRange = highlight.range.nsRange
        guard NSMaxRange(nsRange) <= (textView.string as NSString).length else { return }
        let signpost = OSSignpostID(log: VaultLog.editorPoints)
        os_signpost(.begin, log: VaultLog.editorPoints, name: "source_highlight", signpostID: signpost)
        textView.scrollRangeToVisible(nsRange)
        textView.textStorage?.addAttribute(.backgroundColor, value: NSColor.controlAccentColor.withAlphaComponent(0.22), range: nsRange)
        os_signpost(.end, log: VaultLog.editorPoints, name: "source_highlight", signpostID: signpost)
        let range = nsRange
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard NSMaxRange(range) <= (textView.string as NSString).length else { return }
            textView.textStorage?.removeAttribute(.backgroundColor, range: range)
        }
    }
}
