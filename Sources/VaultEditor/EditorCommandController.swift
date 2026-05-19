import AppKit
import Foundation
import VaultCore

@MainActor
public final class EditorCommandController {
    public static let shared = EditorCommandController()
    private weak var textView: NSTextView?
    private var sourceReferenceProvider: ((BlockRange) -> String?)?

    private init() {}

    public func focus(_ textView: NSTextView, sourceReferenceProvider: ((BlockRange) -> String?)? = nil) {
        self.textView = textView
        self.sourceReferenceProvider = sourceReferenceProvider
    }

    public var currentText: String? {
        textView?.string
    }

    public var selectedText: String {
        guard let textView else { return "" }
        let range = textView.selectedRange()
        guard range.length > 0 else { return "" }
        return (textView.string as NSString).substring(with: range)
    }

    public var selectedRange: BlockRange? {
        guard let range = textView?.selectedRange() else { return nil }
        return BlockRange(startUTF16: range.location, lengthUTF16: range.length)
    }

    public func focusEditor() {
        guard let textView else { return }
        textView.window?.makeFirstResponder(textView)
    }

    public func wrapSelection(prefix: String, suffix: String? = nil) {
        guard let textView else { return }
        let suffix = suffix ?? prefix
        let range = textView.selectedRange()
        let nsString = textView.string as NSString
        let selected = range.length > 0 ? nsString.substring(with: range) : ""
        let replacement = "\(prefix)\(selected)\(suffix)"
        textView.insertText(replacement, replacementRange: range)
        if selected.isEmpty {
            textView.setSelectedRange(NSRange(location: range.location + prefix.utf16.count, length: 0))
        }
    }

    public func setHeading(level: Int) {
        guard let textView else { return }
        let marker = String(repeating: "#", count: max(1, min(level, 6))) + " "
        replaceCurrentLine { line in
            marker + line.replacingOccurrences(of: #"^\s*#{1,6}\s+"#, with: "", options: .regularExpression)
        }
        MarkdownStylingEngine.apply(to: textView, preferences: .init())
    }

    public func setNormalParagraph() {
        replaceCurrentLine { line in
            line.replacingOccurrences(of: #"^\s*#{1,6}\s+"#, with: "", options: .regularExpression)
        }
    }

    public func toggleCheckboxForCurrentLine() {
        replaceCurrentLine { line in
            if line.hasPrefix("- [ ] ") {
                return "- [x] " + String(line.dropFirst(6))
            }
            if line.hasPrefix("- [x] ") || line.hasPrefix("- [X] ") {
                return "- [ ] " + String(line.dropFirst(6))
            }
            return "- [ ] " + line
        }
    }

    public func toggleBulletForCurrentLine() {
        replaceCurrentLine { line in
            line.hasPrefix("- ") ? String(line.dropFirst(2)) : "- \(line)"
        }
    }

    public func toggleQuoteForCurrentLine() {
        replaceCurrentLine { line in
            line.hasPrefix("> ") ? String(line.dropFirst(2)) : "> \(line)"
        }
    }

    public func insertCodeBlock() {
        guard let textView else { return }
        let range = textView.selectedRange()
        let nsString = textView.string as NSString
        let selected = range.length > 0 ? nsString.substring(with: range) : ""
        let replacement = "```\n\(selected)\n```"
        textView.insertText(replacement, replacementRange: range)
        if selected.isEmpty {
            textView.setSelectedRange(NSRange(location: range.location + 4, length: 0))
        }
    }

    public func findInNote() {
        textView?.performFindPanelAction(nil)
    }

    public func findNext() {
        textView?.performFindPanelAction(NSMenuItem(tag: NSTextFinder.Action.nextMatch.rawValue))
    }

    public func findPrevious() {
        textView?.performFindPanelAction(NSMenuItem(tag: NSTextFinder.Action.previousMatch.rawValue))
    }

    public func copySourceReference() {
        guard let range = selectedRange,
              let reference = sourceReferenceProvider?(range) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(reference, forType: .string)
    }

    public func replace(range blockRange: BlockRange, with replacement: String) {
        guard let textView else { return }
        let range = blockRange.nsRange
        guard NSMaxRange(range) <= (textView.string as NSString).length else { return }
        textView.insertText(replacement, replacementRange: range)
        textView.setSelectedRange(NSRange(location: range.location, length: (replacement as NSString).length))
    }

    public func highlight(_ highlight: SourceHighlight) {
        guard let textView else { return }
        SourceHighlighter.apply(highlight, to: textView)
    }

    private func replaceCurrentLine(_ transform: (String) -> String) {
        guard let textView else { return }
        let full = textView.string as NSString
        let cursor = min(textView.selectedRange().location, full.length)
        let lineRange = full.lineRange(for: NSRange(location: cursor, length: 0))
        let original = full.substring(with: lineRange)
        let newline = original.hasSuffix("\n") ? "\n" : ""
        let line = original.trimmingCharacters(in: .newlines)
        textView.insertText(transform(line) + newline, replacementRange: lineRange)
    }
}

@MainActor
public final class MarkdownTextCommandCenter {
    public static let shared = MarkdownTextCommandCenter()
    private init() {}

    public func focus(_ textView: NSTextView) {
        EditorCommandController.shared.focus(textView)
    }

    public func wrapSelection(prefix: String, suffix: String? = nil) {
        EditorCommandController.shared.wrapSelection(prefix: prefix, suffix: suffix)
    }

    public func toggleCheckboxForCurrentLine() {
        EditorCommandController.shared.toggleCheckboxForCurrentLine()
    }

    public func findInNote() {
        EditorCommandController.shared.findInNote()
    }
}

private extension NSMenuItem {
    convenience init(tag: Int) {
        self.init()
        self.tag = tag
    }
}
