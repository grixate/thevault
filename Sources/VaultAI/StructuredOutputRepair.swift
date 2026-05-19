import Foundation

public enum StructuredOutputRepair {
    public static func extractJSONObject(_ output: String) -> String? {
        let chars = Array(output)
        for start in chars.indices where chars[start] == "{" {
            if let fragment = extractBalancedJSON(from: chars, start: start),
               let data = fragment.data(using: .utf8),
               (try? JSONSerialization.jsonObject(with: data)) != nil {
                return fragment
            }
        }
        return nil
    }

    private static func extractBalancedJSON(from chars: [Character], start: Int) -> String? {
        var depth = 0
        var inString = false
        var escaped = false
        for index in start..<chars.count {
            let char = chars[index]
            if escaped {
                escaped = false
                continue
            }
            if char == "\\" {
                escaped = true
                continue
            }
            if char == "\"" {
                inString.toggle()
                continue
            }
            guard !inString else { continue }
            if char == "{" {
                depth += 1
            } else if char == "}" {
                depth -= 1
                if depth == 0 {
                    return String(chars[start...index])
                }
            }
        }
        return nil
    }
}
