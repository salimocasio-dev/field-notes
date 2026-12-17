import Foundation

/// The MIME type of a saved text file: `type/subtype` with optional `;name=value` parameters. The
/// same rule as `textMimeEssence` in `src/text-file-saver.ts`. The text is always written as UTF-8.
enum TextMime {
    private static let token = #"[A-Za-z0-9!#$&^_.+-]+"#
    private static let quoted = #""(?:[^"\\]|\\.)*""#

    // Constant patterns: a failure here is a mistake in this file, found by the first run.
    private static let whole = try! NSRegularExpression(
        pattern: "^(\(token))/(\(token))((?:[ \\t]*;[ \\t]*\(token)[ \\t]*=[ \\t]*(?:\(token)|\(quoted)))*)$")
    private static let parts = try! NSRegularExpression(
        pattern: ";[ \\t]*(\(token))[ \\t]*=[ \\t]*(\(token)|\(quoted))")

    /// The lower-case `type/subtype`, or nil when the type is not a UTF-8 text type.
    static func essence(_ mimeType: String) -> String? {
        if hasControlCharacter(mimeType) { return nil }
        let text = mimeType as NSString
        let all = NSRange(location: 0, length: text.length)
        guard let match = whole.firstMatch(in: mimeType, options: [], range: all), match.range == all
        else { return nil }
        let essence = "\(text.substring(with: match.range(at: 1)))/\(text.substring(with: match.range(at: 2)))"
            .lowercased()
        guard essence.hasPrefix("text/") || essence == "application/json" else { return nil }
        let tail = text.substring(with: match.range(at: 3)) as NSString
        for param in parts.matches(in: tail as String, options: [], range: NSRange(location: 0, length: tail.length)) {
            guard tail.substring(with: param.range(at: 1)).lowercased() == "charset" else { continue }
            var value = tail.substring(with: param.range(at: 2))
            if value.hasPrefix("\"") {
                value = String(value.dropFirst().dropLast())
                    .replacingOccurrences(of: #"\\(.)"#, with: "$1", options: .regularExpression)
            }
            if value.lowercased() != "utf-8" { return nil }
        }
        return essence
    }

    /// Same rules as `checkTextFileName`: a plain name, no control characters, 255 units at most.
    static func isPlainFileName(_ name: String) -> Bool {
        !name.isEmpty && name.utf16.count <= 255 && !name.contains("/") && !name.contains("\\")
            && !name.hasPrefix(".") && !hasControlCharacter(name)
    }

    private static func hasControlCharacter(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0.value <= 0x1f || $0.value == 0x7f }
    }
}
