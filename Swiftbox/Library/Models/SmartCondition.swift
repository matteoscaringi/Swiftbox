import AppKit

/// One rule of an intelligent playlist: a track property, a comparison
/// (rekordbox's operator number) and the value or range to compare with.
///
/// The operator numbers, as Swiftbox reads them: 1 is, 2 is not, 3 greater
/// than, 4 less than, 5 in range; 6 and 8 contain, 7 and 9 don't contain.
struct SmartCondition: Hashable, Sendable {
    var property: String
    var operatorNumber: Int
    var left: String
    var right: String
}
