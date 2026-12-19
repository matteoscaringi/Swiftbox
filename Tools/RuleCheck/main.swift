// Checks Swift sources against the measurable rules in CLAUDE.md. Run it
// through Tools/check_rules.sh. Each problem prints as
// `path:line: error: [rule] message`; the exit status is 1 if there are any.
//
// Usage: rulecheck <folder> [--app]. With --app the folder is the app's
// sources, which adds the app-only rules (debug code, threads, AppKit views).

import Foundation

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    print("Usage: rulecheck <folder> [--app]")
    exit(2)
}
let root = URL(fileURLWithPath: arguments[1])
let isAppSource = arguments.contains("--app")
guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else {
    print("No sources at \(root.path)")
    exit(2)
}

var failures: [Failure] = []
var fileCount = 0
for case let url as URL in enumerator where url.pathExtension == "swift" {
    let path = String(url.path.dropFirst(root.path.count + 1))
    do {
        let text = try String(contentsOf: url, encoding: .utf8)
        let file = SourceFile(path: path, text: text, isAppSource: isAppSource)
        let lines = LineChecks(file: file)
        failures += lines.failures + FileChecks.check(file, types: lines.topLevelTypes)
        fileCount += 1
    } catch {
        failures.append(Failure(path: path, line: 1, rule: "read", message: error.localizedDescription))
    }
}
for failure in failures.sorted(by: { ($0.path, $0.line) < ($1.path, $1.line) }) {
    // The compiler's own form, so Xcode lists each one as an issue on its line.
    print("\(root.path)/\(failure.path):\(failure.line): error: [\(failure.rule)] \(failure.message)")
}
print(failures.isEmpty ? "Rules: all \(fileCount) files pass." : "Rules: \(failures.count) problems.")
exit(failures.isEmpty ? 0 : 1)
