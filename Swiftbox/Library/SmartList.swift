import Foundation

struct SmartCondition: Hashable, Sendable {
    var property: String
    var op: Int
    var left: String
    var right: String
}

/// rekordbox intelligent playlist, stored as XML in `djmdPlaylist.SmartList`.
struct SmartList: Hashable, Sendable {
    var matchAll: Bool
    var conditions: [SmartCondition]

    static func parse(_ xml: String) -> SmartList? {
        guard let data = xml.data(using: .utf8) else { return nil }
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() || !delegate.conditions.isEmpty else { return nil }
        return SmartList(matchAll: delegate.matchAll, conditions: delegate.conditions)
    }

    func matches(_ track: Track) -> Bool {
        guard !conditions.isEmpty else { return false }
        if matchAll { return conditions.allSatisfy { evaluate($0, track) } }
        return conditions.contains { evaluate($0, track) }
    }

    private func evaluate(_ c: SmartCondition, _ t: Track) -> Bool {
        switch c.property.lowercased() {
        case "mytag":
            let has = t.myTagIDs.contains(Self.normalizeID(c.left))
            return (c.op == 2 || c.op == 9) ? !has : has
        case "rating": return numeric(Double(t.rating), c)
        case "bpm": return numeric(t.bpm, c)
        case "artist": return text(t.artist, c)
        case "title", "trackname": return text(t.title, c)
        case "album": return text(t.album, c)
        case "genre": return text(t.genre, c)
        case "key": return text(t.key, c)
        case "comments", "comment": return text(t.comment, c)
        case "color", "trackcolor":
            return numeric(Double(t.colorID), c)
        default:
            return true
        }
    }

    private func numeric(_ value: Double, _ c: SmartCondition) -> Bool {
        let left = Double(c.left) ?? 0
        let right = Double(c.right) ?? left
        switch c.op {
        case 1: return value == left
        case 2: return value != left
        case 3: return value > left
        case 4: return value < left
        case 5: return value >= min(left, right) && value <= max(left, right)
        default: return true
        }
    }

    private func text(_ value: String, _ c: SmartCondition) -> Bool {
        let v = value.lowercased(), q = c.left.lowercased()
        switch c.op {
        case 1: return v == q
        case 2: return v != q
        case 6, 8: return v.contains(q)
        case 7, 9: return !v.contains(q)
        default: return v.contains(q)
        }
    }

    /// Smart lists store IDs as signed 32-bit integers; the tables store them unsigned.
    static func normalizeID(_ raw: String) -> String {
        guard let value = Int64(raw) else { return raw }
        return String(UInt32(truncatingIfNeeded: value))
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        var matchAll = true
        var conditions: [SmartCondition] = []

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes: [String: String] = [:]) {
            switch elementName {
            case "NODE":
                matchAll = attributes["LogicalOperator"] != "2"
            case "CONDITION":
                conditions.append(SmartCondition(
                    property: attributes["PropertyName"] ?? "",
                    op: Int(attributes["Operator"] ?? "") ?? 0,
                    left: attributes["ValueLeft"] ?? "",
                    right: attributes["ValueRight"] ?? ""))
            default: break
            }
        }
    }
}
