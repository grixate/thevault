import AppKit
import SwiftUI
import VaultCore

public extension Notification.Name {
    static let vaultTextViewDidPasteImage = Notification.Name("VaultTextViewDidPasteImage")
    static let vaultTextViewDidDropFile = Notification.Name("VaultTextViewDidDropFile")
}

public struct EditorRepresentable: NSViewRepresentable {
    public var noteID: String?
    public var initialText: String
    public var preferences: EditorPreferences
    public var noteTitles: [String]
    public var sourceReferenceProvider: (BlockRange) -> String?
    public var onTextChanged: (String) -> Void
    public var onSelectionChanged: (EditorState) -> Void

    public init(
        noteID: String?,
        initialText: String,
        preferences: EditorPreferences = .init(),
        noteTitles: [String] = [],
        sourceReferenceProvider: @escaping (BlockRange) -> String? = { _ in nil },
        onTextChanged: @escaping (String) -> Void,
        onSelectionChanged: @escaping (EditorState) -> Void = { _ in }
    ) {
        self.noteID = noteID
        self.initialText = initialText
        self.preferences = preferences
        self.noteTitles = noteTitles
        self.sourceReferenceProvider = sourceReferenceProvider
        self.onTextChanged = onTextChanged
        self.onSelectionChanged = onSelectionChanged
    }

    public func makeCoordinator() -> VaultTextViewCoordinator {
        VaultTextViewCoordinator(parent: self)
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.autohidesScrollers = true

        let textView = EditorTextViewFactory.makeTextView(mode: preferences.textKitMode)
        textView.delegate = context.coordinator
        textView.string = initialText
        configure(textView)
        textView.registerForDraggedTypes([.fileURL, .string])
        context.coordinator.noteID = noteID
        context.coordinator.noteTitles = noteTitles
        context.coordinator.lastExternalText = initialText
        context.coordinator.sourceReferenceProvider = sourceReferenceProvider
        scrollView.documentView = textView
        EditorCommandController.shared.focus(textView, sourceReferenceProvider: sourceReferenceProvider)
        MarkdownStylingEngine.apply(to: textView, preferences: preferences)
        DispatchQueue.main.async {
            textView.window?.makeFirstResponder(textView)
        }
        return scrollView
    }

    public func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        context.coordinator.parent = self
        context.coordinator.noteTitles = noteTitles
        context.coordinator.sourceReferenceProvider = sourceReferenceProvider
        if context.coordinator.noteID != noteID {
            context.coordinator.noteID = noteID
            textView.string = initialText
            context.coordinator.lastExternalText = initialText
            textView.undoManager?.removeAllActions()
            MarkdownStylingEngine.apply(to: textView, preferences: preferences)
            DispatchQueue.main.async {
                textView.window?.makeFirstResponder(textView)
            }
        } else if context.coordinator.lastExternalText != initialText {
            context.coordinator.lastExternalText = initialText
            if textView.string != initialText {
                let selectedRanges = textView.selectedRanges
                textView.string = initialText
                textView.selectedRanges = selectedRanges
                MarkdownStylingEngine.apply(to: textView, preferences: preferences)
            }
        }
        configure(textView)
        EditorCommandController.shared.focus(textView, sourceReferenceProvider: sourceReferenceProvider)
    }

    private func configure(_ textView: NSTextView) {
        textView.isRichText = false
        textView.importsGraphics = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = preferences.smartQuotesEnabled
        textView.isAutomaticDashSubstitutionEnabled = preferences.smartDashesEnabled
        textView.isAutomaticSpellingCorrectionEnabled = preferences.spellcheckEnabled
        textView.isContinuousSpellCheckingEnabled = preferences.spellcheckEnabled
        textView.usesAdaptiveColorMappingForDarkAppearance = true
        textView.font = NSFont.systemFont(ofSize: preferences.fontSize)
        textView.textColor = .labelColor
        textView.backgroundColor = .clear
        textView.insertionPointColor = .controlAccentColor
        textView.textContainerInset = NSSize(width: 32, height: 28)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(width: max(preferences.lineWidth, 320), height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
    }
}

@MainActor
public final class VaultTextViewCoordinator: NSObject, NSTextViewDelegate {
    var parent: EditorRepresentable
    var noteID: String?
    var noteTitles: [String] = []
    var sourceReferenceProvider: ((BlockRange) -> String?)?
    var lastExternalText = ""
    private var selectionTask: Task<Void, Never>?
    private var styleTask: Task<Void, Never>?
    private var textChangeTask: Task<Void, Never>?
    private var backlinkReplacementRange: NSRange?

    init(parent: EditorRepresentable) {
        self.parent = parent
    }

    public func textDidChange(_ notification: Notification) {
        guard let textView = notification.object as? NSTextView else { return }
        VaultLog.editor.debug("text_change_received")
        EditorCommandController.shared.focus(textView, sourceReferenceProvider: sourceReferenceProvider)
        let latest = textView.string
        showBacklinkAutocompleteIfNeeded(in: textView)
        textChangeTask?.cancel()
        textChangeTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            parent.onTextChanged(latest)
        }
        scheduleStyling(textView: textView)
    }

    public func textDidBeginEditing(_ notification: Notification) {
        guard let textView = notification.object as? NSTextView else { return }
        EditorCommandController.shared.focus(textView, sourceReferenceProvider: sourceReferenceProvider)
    }

    public func textViewDidChangeSelection(_ notification: Notification) {
        guard let textView = notification.object as? NSTextView else { return }
        selectionTask?.cancel()
        selectionTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard !Task.isCancelled else { return }
            let range = textView.selectedRange()
            let selected = range.length > 0 ? (textView.string as NSString).substring(with: range) : ""
            parent.onSelectionChanged(EditorState(
                selectedRange: BlockRange(startUTF16: range.location, lengthUTF16: range.length),
                selectedTextPreview: String(selected.prefix(200)),
                isDirty: true,
                autosaveState: "Editing"
            ))
        }
    }

    public func textView(
        _ textView: NSTextView,
        shouldChangeTextIn affectedCharRange: NSRange,
        replacementString: String?
    ) -> Bool {
        switch replacementString {
        case "\n":
            return !MarkdownShortcutController.applyReturn(in: textView)
        case "\t":
            return !MarkdownShortcutController.indentCurrentLine(in: textView)
        case "":
            return true
        default:
            return true
        }
    }

    public func textView(
        _ textView: NSTextView,
        completions words: [String],
        forPartialWordRange charRange: NSRange,
        indexOfSelectedItem index: UnsafeMutablePointer<Int>?
    ) -> [String] {
        let prefix = (textView.string as NSString).substring(to: charRange.location)
        guard prefix.hasSuffix("[[") else { return words }
        index?.pointee = 0
        return noteTitles
    }

    private func scheduleStyling(textView: NSTextView) {
        styleTask?.cancel()
        styleTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            MarkdownStylingEngine.apply(to: textView, preferences: parent.preferences)
        }
    }

    private func showBacklinkAutocompleteIfNeeded(in textView: NSTextView) {
        guard !noteTitles.isEmpty else { return }
        let selected = textView.selectedRange()
        guard selected.length == 0 else { return }
        let text = textView.string as NSString
        guard selected.location <= text.length else { return }
        let paragraphRange = text.paragraphRange(for: NSRange(location: selected.location, length: 0))
        let beforeCursorRange = NSRange(location: paragraphRange.location, length: selected.location - paragraphRange.location)
        let beforeCursor = text.substring(with: beforeCursorRange)
        guard let match = beforeCursor.range(of: #"\[\[([^\]\n]*)$"#, options: .regularExpression) else { return }
        let query = String(beforeCursor[match].dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = noteTitles
            .filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }
            .prefix(8)
        guard !matches.isEmpty else { return }
        backlinkReplacementRange = NSRange(location: beforeCursorRange.location + (beforeCursor as NSString).range(of: String(beforeCursor[match])).location, length: (beforeCursor[match] as NSString).length)

        let menu = NSMenu(title: "Linked Notes")
        for title in matches {
            let item = NSMenuItem(title: title, action: #selector(insertBacklink(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = title
            menu.addItem(item)
        }
        if let window = textView.window {
            let screenRect = textView.firstRect(forCharacterRange: selected, actualRange: nil)
            let windowPoint = window.convertPoint(fromScreen: screenRect.origin)
            let point = textView.convert(windowPoint, from: nil)
            menu.popUp(positioning: menu.items.first, at: point, in: textView)
        }
    }

    @objc private func insertBacklink(_ sender: NSMenuItem) {
        guard let title = sender.representedObject as? String,
              let range = backlinkReplacementRange,
              let textView = EditorCommandController.shared.currentText else { return }
        let length = (textView as NSString).length
        guard NSMaxRange(range) <= length else { return }
        EditorCommandController.shared.replace(range: BlockRange(startUTF16: range.location, lengthUTF16: range.length), with: "[[\(title)]]")
        backlinkReplacementRange = nil
    }
}

@MainActor
public enum EditorTextViewFactory {
    public static func makeTextView(mode: EditorTextKitMode) -> PasteAwareTextView {
        let textView = PasteAwareTextView()
        textView.textKitModeLabel = mode.rawValue
        return textView
    }
}

public final class PasteAwareTextView: NSTextView {
    var textKitModeLabel = EditorTextKitMode.textKit1.rawValue

    public override func paste(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        if let data = pasteboard.data(forType: .png) {
            postImagePaste(data: data, filename: "Pasted Image.png", mimeType: "image/png")
            return
        }
        if let data = pasteboard.data(forType: .tiff),
           let image = NSImage(data: data),
           let tiff = image.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiff),
           let png = bitmap.representation(using: .png, properties: [:]) {
            postImagePaste(data: png, filename: "Pasted Image.png", mimeType: "image/png")
            return
        }
        super.paste(sender)
    }

    public override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        .copy
    }

    public override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL], let first = urls.first {
            NotificationCenter.default.post(name: .vaultTextViewDidDropFile, object: self, userInfo: ["url": first])
            return true
        }
        return super.performDragOperation(sender)
    }

    public override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command),
           let url = linkURL(at: characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))) {
            NSWorkspace.shared.open(url)
            return
        }
        super.mouseDown(with: event)
    }

    public override func keyDown(with event: NSEvent) {
        if event.keyCode == 36, event.modifierFlags.contains(.command) {
            EditorCommandController.shared.toggleCheckboxForCurrentLine()
            return
        }
        if event.keyCode == 48, event.modifierFlags.contains(.shift), MarkdownShortcutController.outdentCurrentLine(in: self) {
            return
        }
        super.keyDown(with: event)
    }

    public override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        if selectedRange().length > 0 {
            menu.addItem(.separator())
            let copyReference = NSMenuItem(title: "Copy Source Reference", action: #selector(copySourceReferenceFromMenu), keyEquivalent: "")
            copyReference.target = self
            menu.addItem(copyReference)
            let askSelection = NSMenuItem(title: "Ask Selected Text", action: nil, keyEquivalent: "")
            askSelection.isEnabled = false
            menu.addItem(askSelection)
            let createObject = NSMenuItem(title: "Create Object from Selection", action: nil, keyEquivalent: "")
            createObject.isEnabled = false
            menu.addItem(createObject)
        }
        return menu
    }

    @objc private func copySourceReferenceFromMenu() {
        EditorCommandController.shared.copySourceReference()
    }

    private func linkURL(at index: Int) -> URL? {
        let text = string as NSString
        guard index < text.length else { return nil }
        let paragraphRange = text.paragraphRange(for: NSRange(location: index, length: 0))
        let paragraph = text.substring(with: paragraphRange)
        guard let regex = try? NSRegularExpression(pattern: #"https?://[^\s\])>]+"#) else { return nil }
        let localIndex = index - paragraphRange.location
        for match in regex.matches(in: paragraph, range: NSRange(location: 0, length: (paragraph as NSString).length)) {
            if NSLocationInRange(localIndex, match.range) {
                return URL(string: (paragraph as NSString).substring(with: match.range))
            }
        }
        return nil
    }

    private func postImagePaste(data: Data, filename: String, mimeType: String) {
        VaultLog.editor.debug("paste_image_received")
        NotificationCenter.default.post(
            name: .vaultTextViewDidPasteImage,
            object: self,
            userInfo: ["data": data, "filename": filename, "mimeType": mimeType]
        )
    }
}
