import Foundation

/// `pattern` compiled. The patterns are written in this tool, so one that
/// doesn't compile is a bug in the tool: it stops with the reason.
private func expression(_ pattern: String) -> NSRegularExpression {
    do {
        return try NSRegularExpression(pattern: pattern)
    } catch {
        fatalError("Bad pattern \(pattern): \(error)")
    }
}

/// The first match of `pattern` in `text`, as its capture groups (group 0 is
/// the whole match), or `nil`.
func match(_ pattern: String, _ text: String) -> [String]? {
    let range = NSRange(text.startIndex..., in: text)
    guard let result = expression(pattern).firstMatch(in: text, range: range) else { return nil }
    return (0..<result.numberOfRanges).map { group in
        Range(result.range(at: group), in: text).map { String(text[$0]) } ?? ""
    }
}

/// Every match of `pattern` in `text`, as the text of capture group 1.
func allMatches(_ pattern: String, _ text: String) -> [String] {
    let range = NSRange(text.startIndex..., in: text)
    return expression(pattern).matches(in: text, range: range).compactMap { result in
        Range(result.range(at: 1), in: text).map { String(text[$0]) }
    }
}
