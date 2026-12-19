import Foundation

/// A Swift file as the checks read it.
struct SourceFile {
    /// Relative to the folder being checked.
    let path: String
    /// Whether it is part of the app (rather than a tool), which adds the
    /// app-only rules.
    let isAppSource: Bool
    /// The text, line by line.
    let lines: [String]
    /// The lines with string literals emptied and comments removed.
    let code: [String]
    /// The file's name without `.swift`.
    let name: String
    /// For a `Type+Area.swift` file, the type it extends.
    let extendedType: String?

    /// Reads `text` as the file at `path`.
    init(path: String, text: String, isAppSource: Bool) {
        self.path = path
        self.isAppSource = isAppSource
        lines = text.components(separatedBy: "\n")
        code = Self.codeLines(lines)
        name = (path as NSString).lastPathComponent.replacingOccurrences(of: ".swift", with: "")
        extendedType = name.contains("+") ? String(name.split(separator: "+")[0]) : nil
    }

    // MARK: - Reading code

    /// The lines with string literals emptied and comments removed, so the
    /// checks only see code. Multi-line strings are followed across lines.
    private static func codeLines(_ lines: [String]) -> [String] {
        var insideMultilineString = false
        return lines.map { line in
            if insideMultilineString {
                if line.contains("\"\"\"") { insideMultilineString = false }
                return ""
            }
            if line.trimmingCharacters(in: .whitespaces).hasSuffix("\"\"\""),
                line.components(separatedBy: "\"\"\"").count == 2
            {
                insideMultilineString = true
            }
            var code = line.replacingOccurrences(
                of: #""(?:\\.|[^"\\])*""#,
                with: "\"\"",
                options: .regularExpression,
            )
            if let comment = code.range(of: "//") { code = String(code[..<comment.lowerBound]) }
            return code
        }
    }

    /// How many lines the block opened on line `start` (0-based) takes, to its
    /// closing brace.
    func blockLength(from start: Int) -> Int {
        var depth = 0
        var opened = false
        for index in start..<code.count {
            for character in code[index] {
                if character == "{" {
                    depth += 1
                    opened = true
                }
                if character == "}" { depth -= 1 }
            }
            if opened && depth <= 0 { return index - start + 1 }
        }
        return code.count - start
    }

    /// How many parameters the declaration starting on line `start` (0-based)
    /// takes: the entries between its first `(` and the matching `)`.
    func parameterCount(from start: Int) -> Int {
        var depth = 0
        var parameters = 0
        var current = ""
        var previous: Character = " "
        for index in start..<code.count {
            for character in code[index] {
                defer { previous = character }
                if character == "(" || character == "[" || character == "<" {
                    depth += 1
                    if depth == 1 { continue }
                }
                if character == ")" || character == "]" || (character == ">" && previous != "-") {
                    depth -= 1
                    if depth == 0 {
                        return parameters + (current.trimmingCharacters(in: .whitespaces).isEmpty ? 0 : 1)
                    }
                }
                guard depth >= 1 else { continue }
                if depth == 1 && character == "," {
                    if !current.trimmingCharacters(in: .whitespaces).isEmpty { parameters += 1 }
                    current = ""
                } else {
                    current.append(character)
                }
            }
        }
        return parameters
    }

    // MARK: - Comments

    /// Whether the declaration on line `index` (0-based) has a `///` doc comment
    /// above it. Attributes such as `@MainActor` may come between.
    func hasDocComment(above index: Int) -> Bool {
        var lineIndex = index - 1
        while lineIndex >= 0 {
            let line = lines[lineIndex].trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("///") { return true }
            guard line.hasPrefix("@") else { return false }
            lineIndex -= 1
        }
        return false
    }

    /// Whether a comment (`//` or `///`) is directly above line `index`, or above
    /// the run of `let`/`var` lines it belongs to: one comment may explain a
    /// group of related values.
    func hasComment(aboveGroupAt index: Int) -> Bool {
        let declaration =
            #"^(?:@\w+\s+)*(?:(?:private|fileprivate|static|public|internal)(?:\(set\))?\s+)*(?:let|var)\s"#
        var lineIndex = index - 1
        while lineIndex >= 0 {
            let line = lines[lineIndex].trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("//") { return true }
            guard match(declaration, line) != nil else { return false }
            lineIndex -= 1
        }
        return false
    }

    /// Whether line `index` (0-based) ends in a comment, or a comment is
    /// directly above it.
    func hasComment(at index: Int) -> Bool {
        let above = index > 0 ? lines[index - 1].trimmingCharacters(in: .whitespaces) : ""
        return lines[index].contains("//") || above.hasPrefix("//")
    }
}
