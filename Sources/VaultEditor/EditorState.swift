import Foundation
import VaultCore

public enum EditorTextKitMode: String, Codable, CaseIterable, Sendable {
    case textKit1
    case textKit2Experimental
}

public struct EditorPreferences: Codable, Equatable, Sendable {
    public var fontSize: Double
    public var lineHeightMultiple: Double
    public var lineWidth: Double
    public var spellcheckEnabled: Bool
    public var smartQuotesEnabled: Bool
    public var smartDashesEnabled: Bool
    public var textKitMode: EditorTextKitMode

    public init(
        fontSize: Double = 16,
        lineHeightMultiple: Double = 1.25,
        lineWidth: Double = 740,
        spellcheckEnabled: Bool = true,
        smartQuotesEnabled: Bool = false,
        smartDashesEnabled: Bool = false,
        textKitMode: EditorTextKitMode = .textKit1
    ) {
        self.fontSize = fontSize
        self.lineHeightMultiple = lineHeightMultiple
        self.lineWidth = lineWidth
        self.spellcheckEnabled = spellcheckEnabled
        self.smartQuotesEnabled = smartQuotesEnabled
        self.smartDashesEnabled = smartDashesEnabled
        self.textKitMode = textKitMode
    }
}

public struct EditorState: Equatable, Sendable {
    public var selectedRange: BlockRange?
    public var selectedTextPreview: String
    public var activeBlockID: String?
    public var activeBlockType: BlockType?
    public var isDirty: Bool
    public var autosaveState: String

    public init(
        selectedRange: BlockRange? = nil,
        selectedTextPreview: String = "",
        activeBlockID: String? = nil,
        activeBlockType: BlockType? = nil,
        isDirty: Bool = false,
        autosaveState: String = "Saved"
    ) {
        self.selectedRange = selectedRange
        self.selectedTextPreview = selectedTextPreview
        self.activeBlockID = activeBlockID
        self.activeBlockType = activeBlockType
        self.isDirty = isDirty
        self.autosaveState = autosaveState
    }
}

public struct SourceHighlight: Equatable, Sendable {
    public var range: BlockRange
    public var expiresAt: Date?

    public init(range: BlockRange, expiresAt: Date? = Date().addingTimeInterval(3)) {
        self.range = range
        self.expiresAt = expiresAt
    }
}
