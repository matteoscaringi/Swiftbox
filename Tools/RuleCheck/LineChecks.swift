/// The checks made on each line of a file, in order, with what they need to
/// know about the lines before (brace depth, `#if DEBUG`).
struct LineChecks {
    /// The file being checked.
    let file: SourceFile
    /// What has been found so far.
    private(set) var failures: [Failure] = []
    /// The top-level, non-private types declared so far.
    private(set) var topLevelTypes: [String] = []
    /// How many braces are open before the current line.
    private var depth = 0
    /// How many `#if DEBUG` blocks are open.
    private var debugDepth = 0
    /// For each open `#if`, whether it is `#if DEBUG`.
    private var conditionals: [Bool] = []

    /// Checks every line of `file`.
    init(file: SourceFile) {
        self.file = file
        for index in file.code.indices {
            checkLine(index)
        }
    }

    // MARK: - One line

    /// Runs every check on line `index` (0-based).
    private mutating func checkLine(_ index: Int) {
        let code = file.code[index]
        let trimmed = code.trimmingCharacters(in: .whitespaces)
        followConditionals(trimmed)
        checkImport(trimmed, at: index)
        checkTypeDeclaration(trimmed, at: index)
        checkExtension(trimmed, at: index)
        checkFunction(trimmed, at: index)
        checkMagicNumber(trimmed, at: index)
        checkNames(code, at: index)
        checkDebugOnly(code, at: index)
        checkForbidden(code, at: index)
        checkIgnoredErrors(code, at: index)
        checkForceUnwraps(code, at: index)
        checkConcurrency(code, at: index)
        for character in code {
            if character == "{" { depth += 1 }
            if character == "}" { depth -= 1 }
        }
    }

    /// Records a failure on line `index` (0-based).
    private mutating func fail(_ index: Int, _ rule: String, _ message: String) {
        failures.append(Failure(path: file.path, line: index + 1, rule: rule, message: message))
    }

    /// Keeps track of which lines are inside `#if DEBUG`.
    private mutating func followConditionals(_ trimmed: String) {
        if trimmed.hasPrefix("#if") {
            let isDebug = trimmed == "#if DEBUG"
            conditionals.append(isDebug)
            if isDebug { debugDepth += 1 }
        } else if trimmed.hasPrefix("#endif"), let isDebug = conditionals.popLast(), isDebug {
            debugDepth -= 1
        }
    }

    // MARK: - Declarations

    /// Only Apple's frameworks.
    private mutating func checkImport(_ trimmed: String, at index: Int) {
        if let module = match(#"^(?:@testable\s+)?import\s+([\w.]+)"#, trimmed)?[1],
            !appleModules.contains(module)
        {
            fail(index, "dependencies", "imports \(module), which isn't an Apple framework")
        }
    }

    /// Every type has a doc comment; the top-level, non-private ones are counted.
    private mutating func checkTypeDeclaration(_ trimmed: String, at index: Int) {
        let pattern =
            #"^((?:@\w+(?:\([^)]*\))?\s+)*)((?:private|fileprivate|public|internal|final|indirect|nonisolated)\s+)*(struct|class|enum|protocol|actor)\s+(\w+)"#
        guard let declaration = match(pattern, trimmed) else { return }
        let name = declaration[4]
        if !file.hasDocComment(above: index) {
            fail(index, "docs", "\(declaration[3]) \(name) has no `///` doc comment")
        }
        if depth == 0 && !declaration[0].contains("private ") { topLevelTypes.append(name) }
    }

    /// An extension is documented, and extends this file's own type unless it is private.
    private mutating func checkExtension(_ trimmed: String, at index: Int) {
        guard depth == 0, let extended = match(#"^(private\s+|fileprivate\s+)?extension\s+(\w+)"#, trimmed)
        else {
            return
        }
        let isPrivate = !extended[1].isEmpty
        let isOwnType = extended[2] == (file.extendedType ?? file.name)
        if !isPrivate && !isOwnType {
            fail(index, "one-type-per-file", "extension \(extended[2]) belongs in \(extended[2])+….swift")
        }
        if !file.hasDocComment(above: index) {
            fail(index, "docs", "extension \(extended[2]) has no `///` doc comment")
        }
    }

    /// Functions and initializers are documented; they and view bodies are short.
    private mutating func checkFunction(_ trimmed: String, at index: Int) {
        let pattern =
            #"^(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:private|fileprivate|public|internal|static|class|final|override|mutating|nonisolated|convenience|required)\s+)*(func\s+([^\s(<]+)|init[?!]?\s*[(<])"#
        let function = match(pattern, trimmed)
        if let function {
            let name = function[2].isEmpty ? "init" : function[2]
            if !file.hasDocComment(above: index) {
                fail(index, "docs", "\(name) has no `///` doc comment")
            }
            let parameters = file.parameterCount(from: index)
            if parameters > maximumParameters {
                fail(
                    index,
                    "parameters",
                    "\(name) takes \(parameters) parameters; group them in a type (at most \(maximumParameters))",
                )
            }
        }
        guard function != nil || match(#"^(?:private\s+)?var\s+body\s*:"#, trimmed) != nil else { return }
        let length = file.blockLength(from: index)
        if length > maximumFunctionLines {
            fail(
                index,
                "function-length",
                "\(length) lines; split it into named steps (at most \(maximumFunctionLines))",
            )
        }
    }

    /// A property set to a number other than 0 or 1 says what the number is.
    private mutating func checkMagicNumber(_ trimmed: String, at index: Int) {
        let property =
            #"^(?:@\w+\s+)*(?:(?:private|fileprivate|static|public|internal|nonisolated)(?:\(set\))?\s+)*(?:let|var)\s+\w+"#
        guard depth >= 1, match(property, trimmed) != nil,
            let literal = match(#"=\s*-?([0-9][0-9_.eE+-]*|0x[0-9A-Fa-f_]+)\s*(?:$|\{)"#, trimmed)?[1],
            !["0", "1", "0.0", "1.0"].contains(literal),
            !file.hasComment(aboveGroupAt: index), !file.lines[index].contains("//")
        else { return }
        fail(
            index,
            "magic-numbers",
            "the value \(literal) needs a comment saying what it is or where it comes from",
        )
    }

    // MARK: - Names

    /// No one- or two-letter names (except the allowed ones) and no abbreviations.
    private mutating func checkNames(_ code: String, at index: Int) {
        let declaredNames = [
            #"\b(?:let|var)\s+\(?\s*([A-Za-z_]\w*)"#,
            #"\bfor\s+\(?([A-Za-z_]\w*)"#,
            #"\bfunc\s+([A-Za-z_]\w*)"#,
            #"\b(?:struct|class|enum|protocol|actor|typealias|case)\s+([A-Za-z_]\w*)"#,
            #"\{\s*\(?\s*([A-Za-z_]\w*)(?:\s*,\s*[A-Za-z_]\w*)*\s*\)?\s+in\b"#,
            #"\{\s*\(?\s*[A-Za-z_]\w*\s*,\s*([A-Za-z_]\w*)\s*\)?\s+in\b"#,
            #"(?:\(|,)\s*_\s+([A-Za-z_]\w*)\s*:"#,
            #"(?:\(|,)\s*[A-Za-z_]\w*\s+([A-Za-z_]\w*)\s*:"#,
            // A parameter whose label is its name: `(count: Int` or, one per line, `count: Int,`.
            #"(?:\(|,|^)\s*([A-Za-z_]\w*)\s*:\s*(?:inout\s+)?(?:@\w+\s+)*[A-Z(\[]"#,
        ]
        for pattern in declaredNames {
            for name in allMatches(pattern, code) where name != "_" {
                checkName(name, at: index)
            }
        }
    }

    /// One declared name.
    private mutating func checkName(_ name: String, at index: Int) {
        if name.count <= 2 && !allowedShortNames.contains(name) {
            fail(index, "names", "`\(name)` is too short: use a full word")
        }
        // The name's last word: `saltPtr` ends in `ptr`, `onRamp` in `ramp`.
        let lastWord = allMatches(#"([A-Z]?[a-z0-9]+|[A-Z]+(?![a-z]))"#, name).last?.lowercased() ?? name
        if bannedAbbreviations.contains(name) || bannedAbbreviations.contains(lastWord) {
            fail(index, "names", "`\(name)` is abbreviated: write the word out")
        }
    }

    // MARK: - Code

    /// In the app, debug code (`print`, the debug hooks, `debug…` members)
    /// stays inside `#if DEBUG`.
    private mutating func checkDebugOnly(_ code: String, at index: Int) {
        guard file.isAppSource, debugDepth == 0, !file.path.hasPrefix("Model/Debug/") else { return }
        let hook = "SWIFTBOX_" + "DEBUG_"  // split, so this file doesn't match itself
        if file.lines[index].contains(hook) || match(#"\bprint\("#, code) != nil
            || match(#"\b(?:var|let|func)\s+debug[A-Z]"#, code) != nil
        {
            fail(index, "debug-only", "debug code outside `#if DEBUG`")
        }
    }

    /// Old state APIs, `try!`, leftover notes, commented-out code, home folders.
    private mutating func checkForbidden(_ code: String, at index: Int) {
        let raw = file.lines[index]
        if match(#"\bObservableObject\b|@Published|@StateObject|@ObservedObject"#, code) != nil {
            fail(index, "apple-apis", "use the Observation framework")
        }
        if match(#"\btry!"#, code) != nil {
            fail(index, "errors", "handle the error instead of `try!`")
        }
        if match(#"//\s*(TODO|FIXME|XXX|HACK)\b"#, raw) != nil {
            fail(index, "no-leftovers", "no TODO/FIXME notes: do it, or list it under Known debt")
        }
        if match(#"^\s*//\s*(let|var|func|if|for|guard|return|import|switch|case)\s"#, raw) != nil {
            fail(index, "no-leftovers", "looks like commented-out code")
        }
        if raw.contains("\"/" + "Users/") {  // split, so this file doesn't match itself
            fail(index, "paths", "never hard-code a home folder")
        }
    }

    /// Every `try?` says why the error can be ignored (sleeping in a task needs no reason).
    private mutating func checkIgnoredErrors(_ code: String, at index: Int) {
        guard code.contains("try?"), !code.contains("try? await Task.sleep"), !file.hasComment(at: index)
        else {
            return
        }
        fail(index, "errors", "`try?` needs a comment saying why the error can be ignored")
    }

    /// Every force unwrap or force cast (`!` after a value) says why it can't fail.
    private mutating func checkForceUnwraps(_ code: String, at index: Int) {
        guard match(#"[\w\)\]]!(?!=)"#, code) != nil, !file.hasComment(at: index) else { return }
        fail(index, "force-unwraps", "`!` needs a comment saying why it can't be nil, or unwrap it safely")
    }

    /// In the app, threads and GCD only where real-time code or C callbacks
    /// need them, and AppKit views only where SwiftUI can't do the job.
    private mutating func checkConcurrency(_ code: String, at index: Int) {
        guard file.isAppSource else { return }
        let threads = #"\bDispatchQueue\b|\bThread\b|\bDispatchSemaphore\b|\bNSLock\b"#
        if !threadFiles.contains(file.path), match(threads, code) != nil {
            fail(
                index,
                "concurrency",
                "use Swift Concurrency; threads and GCD only in the files CLAUDE.md lists",
            )
        }
        let appKitViews = #"\bNSViewRepresentable\b|\bNSViewControllerRepresentable\b"#
        if !appKitViewFiles.contains(file.path), match(appKitViews, code) != nil {
            fail(index, "swiftui", "AppKit views only where SwiftUI can't do the job (listed in CLAUDE.md)")
        }
    }
}
