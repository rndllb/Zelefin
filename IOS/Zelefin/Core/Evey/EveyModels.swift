import Foundation

/// An integer the server may send as a number or as a quoted string (protobuf int64 fields are strings).
struct EveyInt: Decodable, Hashable, Sendable {
    let value: Int64

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Int64.self) {
            value = number
        } else if let text = try? container.decode(String.self), let number = Int64(text) {
            value = number
        } else if let number = try? container.decode(Double.self) {
            value = Int64(number)
        } else {
            value = 0
        }
    }
}

struct EveyUser: Decodable, Hashable, Sendable {
    var id: String
    var username: String?
    var isAdmin: Bool?
}

struct EveyProfile: Decodable, Hashable, Sendable, Identifiable {
    var id: String
    var userId: String?
    var name: String
    var avatarPath: String?
    var isDefault: Bool?
    var isKids: Bool?
    var hasPin: Bool?
    var maxRating: String?
}

struct EveyProfileList: Decodable, Sendable {
    var profiles: [EveyProfile]?
}

struct EveyAuthResponse: Decodable, Sendable {
    var accessToken: String
    var refreshToken: String
    var user: EveyUser?
}

struct EveyPinProof: Decodable, Sendable {
    var valid: Bool?
    var pinToken: String?
}

struct EveySetupStatus: Decodable, Sendable {
    var setupComplete: Bool?
    var serverName: String?
}

struct EveyLibrary: Decodable, Hashable, Sendable {
    var id: String
    var name: String
    var type: String?
    var itemCount: Int?
}

struct EveyLibraryList: Decodable, Sendable {
    var libraries: [EveyLibrary]?
}

struct EveyStream: Decodable, Hashable, Sendable {
    var index: Int?
    var type: String?
    var codec: String?
    var language: String?
    var title: String?
    var isDefault: Bool?
    var isForced: Bool?
    var isExternal: Bool?
    var width: Int?
    var height: Int?
    var channels: Int?
    var bitDepth: Int?
    var colorTransfer: String?
    var isHearingImpaired: Bool?
    var isVisualImpaired: Bool?
    var isCommentary: Bool?

    var isVideo: Bool { type == "MEDIA_STREAM_TYPE_VIDEO" }
    var isAudio: Bool { type == "MEDIA_STREAM_TYPE_AUDIO" }
    var isSubtitle: Bool { type == "MEDIA_STREAM_TYPE_SUBTITLE" }
}

struct EveyPerson: Decodable, Hashable, Sendable {
    var id: String?
    var name: String?
    var role: String?
    var type: String?
    var thumbUrl: String?
    var sortOrder: Int?
}

struct EveyUserData: Decodable, Hashable, Sendable {
    var played: Bool?
    var positionMs: EveyInt?
    var durationMs: EveyInt?
    var playCount: Int?
    var lastPlayedAt: String?
}

/// One picture the server knows for a title; only its kind matters here.
struct EveyArtworkEntry: Decodable, Hashable, Sendable {
    var type: String?
}

/// A trailer Evey lists for a title: a site and key (YouTube, Vimeo), or a plain link an admin added.
struct EveyTrailerEntry: Decodable, Hashable, Sendable {
    var site: String?
    var key: String?
    var type: String?
    var official: Bool?
    var url: String?
}

struct EveyMedia: Decodable, Hashable, Sendable {
    var id: String
    var libraryId: String?
    var parentId: String?
    var type: String?
    var title: String?
    var originalTitle: String?
    var overview: String?
    var tagline: String?
    var containerFormat: String?
    var durationMs: EveyInt?
    var bitrate: EveyInt?
    var fileSize: EveyInt?
    var indexNumber: Int?
    var communityRating: Double?
    var officialRating: String?
    var premiereDate: String?
    var year: Int?
    var providerIds: [String: String]?
    var genres: [String]?
    var studios: [String]?
    var streams: [EveyStream]?
    var people: [EveyPerson]?
    var createdAt: String?
    var seriesTitle: String?
    var seasonTitle: String?
    var seasonIndexNumber: Int?
    var userData: EveyUserData?
    var artwork: [EveyArtworkEntry]?
    var trailers: [EveyTrailerEntry]?

    /// Evey answers an empty 204 for a title with no logo, so only ask for the ones it lists.
    var hasLogo: Bool { artwork?.contains { $0.type == "ARTWORK_TYPE_LOGO" } ?? false }
}

struct EveyMediaPage: Decodable, Sendable {
    struct Pagination: Decodable, Sendable {
        var totalItems: Int?
        var nextCursor: String?
    }

    var items: [EveyMedia]?
    var pagination: Pagination?
}

/// Rows of the feeds (continue watching, recently added) carry only what a card shows.
struct EveyFeedItem: Decodable, Hashable, Sendable {
    var mediaItemId: String
    var parentId: String?
    var title: String?
    var type: String?
    var positionMs: EveyInt?
    var seasonNumber: Int?
    var episodeNumber: Int?
    var year: Int?
    var communityRating: Double?
}

struct EveyFeed: Decodable, Sendable {
    var items: [EveyFeedItem]?
}

struct EveyResumeList: Decodable, Sendable {
    var items: [EveyMedia]?
}

struct EveyPlaybackInfo: Decodable, Sendable {
    var play_method: String?
    var video_decision: String?
    var audio_decision: String?
    var video_codec: String?
    var container: String?
}

struct EveyStreamToken: Decodable, Sendable {
    var token: String?
}

struct EveyPlaybackSession: Decodable, Sendable {
    var id: String?
}

struct EveySegmentList: Decodable, Sendable {
    struct Segment: Decodable, Sendable {
        var type: String?
        var kind: String?
        var startMs: EveyInt?
        var endMs: EveyInt?
    }

    var segments: [Segment]?
}

struct EveyChapterList: Decodable, Sendable {
    struct Chapter: Decodable, Sendable {
        var title: String?
        var name: String?
        var startMs: EveyInt?
    }

    var chapters: [Chapter]?
}

struct EveyGenreList: Decodable, Sendable {
    var genres: [String]?
}

struct EveyPersonDetail: Decodable, Sendable {
    var id: String?
    var name: String?
    var biography: String?
    var thumbUrl: String?
}

/// What a saved Evey account keeps beyond the session token: the account's refresh token and the profile in use.
/// The profile id is the account's `userID`, so each profile is its own saved account.
struct EveyLink: Codable, Equatable, Sendable {
    var refreshToken: String
    var accountUserID: String
    var profileID: String
    var profileName: String
    var profileHasPin: Bool
}

/// An Evey login waiting for "Who's watching?".
struct EveyQuickConnect: Decodable, Sendable {
    var code: String
    var secret: String?
    var expiresAt: String?
}

struct EveyQuickConnectStatus: Decodable, Sendable {
    var authorized: Bool?
    var auth: EveyAuthResponse?
}

struct EveyPendingSignIn: Sendable {
    let url: URL
    let accessToken: String
    let refreshToken: String
    let accountUserID: String
    let serverName: String?
    let profiles: [EveyProfile]
}
