/// The checks made on a file as a whole.
enum FileChecks {
    /// Every whole-file check on `file`; `types` are its top-level, non-private types.
    static func check(_ file: SourceFile, types: [String]) -> [Failure] {
        var failures: [Failure] = []
        /// Records a failure on the file's first line.
        func fail(_ rule: String, _ message: String) {
            failures.append(Failure(path: file.path, line: 1, rule: rule, message: message))
        }
        let lineCount = file.lines.count
        if lineCount > maximumFileLines {
            fail("file-length", "\(lineCount) lines; split it (at most \(maximumFileLines))")
        }
        if lineCount > markRequiredAbove && !file.lines.contains(where: { $0.contains("// MARK: - ") }) {
            fail("sections", "over \(markRequiredAbove) lines with no `// MARK: -` sections")
        }
        if types.count > 1 {
            fail(
                "one-type-per-file",
                "\(types.count) types (\(types.joined(separator: ", "))): one per file",
            )
        }
        if let type = types.first {
            if file.extendedType != nil {
                fail("one-type-per-file", "a Type+Area file holds only extensions, not \(type)")
            } else if type != file.name {
                fail("one-type-per-file", "holds \(type): name the file \(type).swift")
            }
        }
        if file.isAppSource && file.path.hasPrefix("Model/Debug/") && !isWrappedInDebug(file) {
            fail("debug-only", "files in Model/Debug must be wrapped in `#if DEBUG` … `#endif`")
        }
        return failures
    }

    /// Whether everything in the file, imports apart, is inside one `#if DEBUG`.
    private static func isWrappedInDebug(_ file: SourceFile) -> Bool {
        let body = file.lines.filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return !trimmed.isEmpty && !trimmed.hasPrefix("import ")
        }
        return body.first == "#if DEBUG" && body.last == "#endif"
    }
}
