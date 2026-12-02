import Foundation

/// One song in the player's queue ("Up next").
public struct UpNextTrack: Sendable, Equatable, Identifiable {
    /// Unique within a queue even when a song appears twice.
    public let id: String
    public var title: String
    /// Artists, or the show for a podcast episode. May be empty.
    public var artist: String

    public init(id: String, title: String, artist: String) {
        self.id = id
        self.title = title
        self.artist = artist
    }
}
