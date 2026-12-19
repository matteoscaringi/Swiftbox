import AppKit

/// rekordbox intelligent playlist, stored as XML in `djmdPlaylist.SmartList`.
struct SmartList: Hashable, Sendable {
    var matchAll: Bool
    var conditions: [SmartCondition]

    /// Reads an intelligent playlist's XML; `nil` if it can't be read.
    static func parse(_ xml: String) -> SmartList? {
        guard let data = xml.data(using: .utf8) else { return nil }
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() || !delegate.conditions.isEmpty else { return nil }
        return SmartList(matchAll: delegate.matchAll, conditions: delegate.conditions)
    }

    /// Whether `track` belongs in the playlist (all rules or any, as set).
    func matches(_ track: Track) -> Bool {
        guard !conditions.isEmpty else { return false }
        if matchAll { return conditions.allSatisfy { evaluate($0, track) } }
        return conditions.contains { evaluate($0, track) }
    }

    /// Whether `track` meets one rule. Properties Swiftbox doesn't know match every track.
    private func evaluate(_ condition: SmartCondition, _ track: Track) -> Bool {
        switch condition.property.lowercased() {
        case "mytag":
            let hasTag = track.myTagIDs.contains(Self.normalizeID(condition.left))
            return (condition.operatorNumber == 2 || condition.operatorNumber == 9) ? !hasTag : hasTag
        case "rating": return numeric(Double(track.rating), condition)
        case "bpm": return numeric(track.bpm, condition)
        case "artist": return text(track.artist, condition)
        case "title", "trackname": return text(track.title, condition)
        case "album": return text(track.album, condition)
        case "genre": return text(track.genre, condition)
        case "key": return text(track.key, condition)
        case "comments", "comment": return text(track.comment, condition)
        case "color", "trackcolor":
            return numeric(Double(track.colorID), condition)
        default:
            return true
        }
    }

    /// Compares a number property.
    private func numeric(_ value: Double, _ condition: SmartCondition) -> Bool {
        let left = Double(condition.left) ?? 0
        let right = Double(condition.right) ?? left
        switch condition.operatorNumber {
        case 1: return value == left
        case 2: return value != left
        case 3: return value > left
        case 4: return value < left
        case 5: return value >= min(left, right) && value <= max(left, right)
        default: return true
        }
    }

    /// Compares a text property, ignoring case.
    private func text(_ value: String, _ condition: SmartCondition) -> Bool {
        let lowercased = value.lowercased()
        let wanted = condition.left.lowercased()
        switch condition.operatorNumber {
        case 1: return lowercased == wanted
        case 2: return lowercased != wanted
        case 6, 8: return lowercased.contains(wanted)
        case 7, 9: return !lowercased.contains(wanted)
        default: return lowercased.contains(wanted)
        }
    }

    /// Smart lists store IDs as signed 32-bit integers; the tables store them unsigned.
    static func normalizeID(_ raw: String) -> String {
        guard let value = Int64(raw) else { return raw }
        return String(UInt32(truncatingIfNeeded: value))
    }

    /// Reads the smart list's XML: whether all or any rules must match, and the rules.
    private final class Delegate: NSObject, XMLParserDelegate {
        var matchAll = true
        var conditions: [SmartCondition] = []

        /// Picks up the playlist's settings and rules from the XML elements.
        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes: [String: String] = [:],
        ) {
            switch elementName {
            case "NODE":
                matchAll = attributes["LogicalOperator"] != "2"
            case "CONDITION":
                conditions.append(
                    SmartCondition(
                        property: attributes["PropertyName"] ?? "",
                        operatorNumber: Int(attributes["Operator"] ?? "") ?? 0,
                        left: attributes["ValueLeft"] ?? "",
                        right: attributes["ValueRight"] ?? "",
                    )
                )
            default: break
            }
        }
    }
}
