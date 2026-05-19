import Foundation

public enum EditorCommand: String, CaseIterable, Sendable {
    case newNote
    case findInNote
    case searchAllNotes
    case commandPalette
    case settings
    case bold
    case italic
    case underline
    case quickOpen
    case toggleIntelligenceTray
    case newSpace
    case closeTransientUI
}

public enum MarkdownShortcut {
    public static func toggledCheckboxLine(_ line: String) -> String {
        if line.hasPrefix("- [ ] ") {
            return line.replacingOccurrences(of: "- [ ] ", with: "- [x] ", options: [], range: line.startIndex..<line.index(line.startIndex, offsetBy: 6))
        }
        if line.hasPrefix("- [x] ") {
            return line.replacingOccurrences(of: "- [x] ", with: "- [ ] ", options: [], range: line.startIndex..<line.index(line.startIndex, offsetBy: 6))
        }
        return line
    }
}
