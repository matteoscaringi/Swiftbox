import Foundation

/// One control on the controller: what it does, on which deck, and which of
/// several (a pad's number, an effect's position).
struct ControlBinding: Hashable, Codable, Identifiable, Sendable {
    /// What the control does.
    var action: ControlAction
    var deck: Int  // 0…3, ignored for global actions
    var index: Int  // pad number for pad actions

    var id: String { "\(action.rawValue).\(deck).\(index)" }

    /// The control's name, with its deck and index, for Settings.
    var title: String {
        var text = action.title
        if [.hotCue, .hotCueDelete].contains(action) {
            text += " \(["A", "B", "C", "D", "E", "F", "G", "H"][index % 8])"
        }
        if action == .stemToggle { text += " \(StemKind(rawValue: index)?.title ?? "")" }
        if [.fxPartSelect, .fxPartSolo].contains(action) {
            text += " \(FXPart(rawValue: index)?.title ?? "")"
        }
        if action == .crossfaderAssign { text += " \(["A", "THRU", "B"][index % 3])" }
        if action == .colorFXSelect { text += " \(ColorFXType(rawValue: index)?.title ?? "")" }
        if action == .beatFXType { text += " \(BeatFXType(rawValue: index)?.title ?? "")" }
        if action == .beatFXTarget {
            text += " \(BeatFXTarget(rawValue: index).map { $0 == .master ? "MASTER" : $0.title } ?? "")"
        }
        if action == .beatLoop { text += " \(FLX10Mapping.beatLoopSizes[index % 8].beatText)" }
        if action == .beatJump {
            text +=
                " \(FLX10Mapping.beatJumps[index % 8] > 0 ? "+" : "")\(FLX10Mapping.beatJumps[index % 8].beatText)"
        }
        return text
    }
}
