import Foundation

/// A line Zenith writes to a client that subscribed (`{"op":"subscribe"}`): one JSON object per line (ADR 0016).
///
///     {"event":"subscribed"}
///     {"event":"action","id":"focus","action":"Pause"}
///     {"event":"dismissed","id":"focus"}
///
/// Ids are the client's own, without the `api.` prefix. Clients should ignore events and fields they don't know,
/// so new ones can be added without breaking them.
public enum ActivityEvent: Equatable, Sendable {
    /// Sent once, right after `subscribe`. A Zenith without events closes the connection instead, so a client can
    /// tell the two apart.
    case subscribed
    /// The button on an API activity's open card was pressed. `title` is the label it had (`action` in the upsert),
    /// so a client that changes the label (Pause, Resume) knows which one the person saw.
    case action(id: String, title: String?)
    /// The person removed the activity with the card's ×. Zenith has ended it; a client that keeps updating it should
    /// stop, or its next update brings it back.
    case dismissed(id: String)

    public var line: Data {
        let own = { (id: String) in id.hasPrefix(ActivityMessage.idPrefix) ? String(id.dropFirst(ActivityMessage.idPrefix.count)) : id }
        var o = ["event": "subscribed"]
        switch self {
        case .subscribed: break
        case .action(let id, let title):
            o = ["event": "action", "id": own(id)]
            o["action"] = title
        case .dismissed(let id):
            o = ["event": "dismissed", "id": own(id)]
        }
        var d = (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
        d.append(UInt8(ascii: "\n"))
        return d
    }
}
