/// One rule broken at one place.
struct Failure {
    /// The file, relative to the folder being checked.
    let path: String
    /// The line, counted from 1.
    let line: Int
    /// The rule's short name, as CLAUDE.md lists them.
    let rule: String
    /// What is wrong and what to do.
    let message: String
}
