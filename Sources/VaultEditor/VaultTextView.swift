import AppKit
import SwiftUI

public extension Notification.Name {
    static let vaultTextViewDidPasteImage = Notification.Name("VaultTextViewDidPasteImage")
}

public struct VaultTextView: NSViewRepresentable {
    @Binding private var text: String
    private let onCommit: (String) -> Void

    public init(text: Binding<String>, onCommit: @escaping (String) -> Void = { _ in }) {
        self._text = text
        self.onCommit = onCommit
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.autohidesScrollers = true

        let textView = PasteAwareTextView()
        textView.isRichText = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = true
        textView.isContinuousSpellCheckingEnabled = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.allowsUndo = true
        textView.usesAdaptiveColorMappingForDarkAppearance = true
        textView.font = NSFont.preferredFont(forTextStyle: .body)
        textView.textColor = .labelColor
        textView.backgroundColor = .clear
        textView.insertionPointColor = .controlAccentColor
        textView.textContainerInset = NSSize(width: 32, height: 28)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(width: scrollView.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.string = text
        textView.delegate = context.coordinator

        scrollView.documentView = textView
        return scrollView
    }

    public func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if textView.string != text {
            let selectedRanges = textView.selectedRanges
            textView.string = text
            textView.selectedRanges = selectedRanges
        }
    }

    @MainActor
    public final class Coordinator: NSObject, NSTextViewDelegate {
        private let parent: VaultTextView

        init(_ parent: VaultTextView) {
            self.parent = parent
        }

        public func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            MarkdownTextCommandCenter.shared.focus(textView)
            parent.text = textView.string
            parent.onCommit(textView.string)
        }

        public func textDidBeginEditing(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            MarkdownTextCommandCenter.shared.focus(textView)
        }

        public func textView(
            _ textView: NSTextView,
            shouldChangeTextIn affectedCharRange: NSRange,
            replacementString: String?
        ) -> Bool {
            guard replacementString == "\n" else { return true }
            return !applyMarkdownContinuationIfNeeded(textView: textView)
        }

        private func applyMarkdownContinuationIfNeeded(textView: NSTextView) -> Bool {
            let nsString = textView.string as NSString
            let cursor = textView.selectedRange().location
            guard cursor <= nsString.length else { return false }
            let prefix = nsString.substring(to: cursor)
            guard let lastLine = prefix.components(separatedBy: .newlines).last else { return false }
            if lastLine.hasPrefix("- [ ] ") {
                textView.insertText("\n- [ ] ", replacementRange: textView.selectedRange())
                return true
            } else if lastLine.hasPrefix("- ") {
                textView.insertText("\n- ", replacementRange: textView.selectedRange())
                return true
            }
            return false
        }
    }
}

@MainActor
public final class MarkdownTextCommandCenter {
    public static let shared = MarkdownTextCommandCenter()
    private weak var textView: NSTextView?

    private init() {}

    public func focus(_ textView: NSTextView) {
        self.textView = textView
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
            textView.setSelectedRange(NSRange(location: range.location + prefix.count, length: 0))
        }
    }

    public func toggleCheckboxForCurrentLine() {
        guard let textView else { return }
        let full = textView.string as NSString
        let cursor = min(textView.selectedRange().location, full.length)
        let lineRange = full.lineRange(for: NSRange(location: cursor, length: 0))
        let line = full.substring(with: lineRange)
        let replacement: String
        if line.hasPrefix("- [ ] ") {
            replacement = line.replacingOccurrences(of: "- [ ] ", with: "- [x] ", options: [], range: line.startIndex..<line.index(line.startIndex, offsetBy: 6))
        } else if line.hasPrefix("- [x] ") {
            replacement = line.replacingOccurrences(of: "- [x] ", with: "- [ ] ", options: [], range: line.startIndex..<line.index(line.startIndex, offsetBy: 6))
        } else {
            replacement = "- [ ] \(line)"
        }
        textView.insertText(replacement, replacementRange: lineRange)
    }

    public func findInNote() {
        guard let textView else { return }
        textView.performFindPanelAction(nil)
    }
}

final class PasteAwareTextView: NSTextView {
    override func paste(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        if let data = pasteboard.data(forType: .png) {
            NotificationCenter.default.post(
                name: .vaultTextViewDidPasteImage,
                object: self,
                userInfo: ["data": data, "filename": "Pasted Image.png", "mimeType": "image/png"]
            )
            return
        }
        if let data = pasteboard.data(forType: .tiff),
           let image = NSImage(data: data),
           let tiff = image.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiff),
           let png = bitmap.representation(using: .png, properties: [:]) {
            NotificationCenter.default.post(
                name: .vaultTextViewDidPasteImage,
                object: self,
                userInfo: ["data": png, "filename": "Pasted Image.png", "mimeType": "image/png"]
            )
            return
        }
        super.paste(sender)
    }
}
