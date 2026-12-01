import Foundation

// Aurral (aurral.org) answers, read leniently: fields drift between versions, so everything
// optional decodes to nil instead of failing the whole answer.

/// How adventurous recommendations are (Aurral's discovery mode).
public enum DiscoveryMode: String, Sendable, Hashable, CaseIterable, Codable, Identifiable {
    case safer, balanced, deeper
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .safer: "Familiar"
        case .balanced: "Balanced"
        case .deeper: "Adventurous"
        }
    }
}

/// What you tell Aurral about an artist it suggested.
public enum DiscoveryFeedbackAction: String, Sendable, Hashable, Codable {
    case moreLikeThis = "more_like_this"
    case lessLikeThis = "less_like_this"
    case blockArtist = "block_artist"
}

/// An artist Aurral suggests.
public struct DiscoveryArtist: Sendable, Hashable, Identifiable, Decodable {
    /// MusicBrainz artist id.
    public let id: String
    public let name: String
    public let image: URL?
    public let tags: [String]
    /// The tags it shares with your taste.
    public let matchedTags: [String]
    /// The artists in your listening it comes from.
    public let sourceArtists: [String]
    /// library, spotify, local, blended, lastfm_related…
    public let sourceType: String?
    /// safer, balanced, deeper.
    public let tier: String?
    public let matchPercent: Int?
    /// "Trending on Deezer" and the like.
    public let popularityLabel: String?
    public let firstDiscoveredAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, name, image, tags, matchedTags, sourceArtist, sourceArtists, sourceType
        case discoveryTier, matchPercent, popularityLabel, firstDiscoveredAt, navigateTo
    }

    public init(id: String, name: String, image: URL? = nil, tags: [String] = [], matchedTags: [String] = [],
                sourceArtists: [String] = [], sourceType: String? = nil, tier: String? = nil, matchPercent: Int? = nil,
                popularityLabel: String? = nil, firstDiscoveredAt: Date? = nil) {
        self.id = id
        self.name = name
        self.image = image
        self.tags = tags
        self.matchedTags = matchedTags
        self.sourceArtists = sourceArtists
        self.sourceType = sourceType
        self.tier = tier
        self.matchPercent = matchPercent
        self.popularityLabel = popularityLabel
        self.firstDiscoveredAt = firstDiscoveredAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientString(.id) ?? c.lenientString(.navigateTo) ?? ""
        name = c.lenientString(.name) ?? ""
        image = c.lenientString(.image).flatMap(URL.init(string:))
        tags = c.strings(.tags)
        matchedTags = c.strings(.matchedTags)
        let sources = c.strings(.sourceArtists)
        sourceArtists = sources.isEmpty ? (c.lenientString(.sourceArtist).map { [$0] } ?? []) : sources
        sourceType = c.lenientString(.sourceType)
        tier = c.lenientString(.discoveryTier)
        matchPercent = c.lenientInt(.matchPercent)
        popularityLabel = c.lenientString(.popularityLabel)
        firstDiscoveredAt = c.lenientString(.firstDiscoveredAt).flatMap(AurralDate.parse)
    }
}

/// An artist your recommendations grow from.
public struct DiscoverySeed: Sendable, Hashable, Identifiable, Decodable {
    /// The MusicBrainz id, or the name when Aurral gave none (seeds from what you play often lack one).
    public let id: String
    /// The MusicBrainz artist id, when known.
    public let mbid: String?
    public let name: String
    /// library, spotify, local, feedback…
    public let source: String?
    /// recent_additions, library_sample, liked…
    public let bucket: String?

    enum CodingKeys: String, CodingKey { case id, name, source, profileBucket }

    public init(id: String, name: String, source: String? = nil, bucket: String? = nil) {
        self.mbid = id.isEmpty ? nil : id
        self.id = id.isEmpty ? "name:" + name.lowercased() : id
        self.name = name
        self.source = source
        self.bucket = bucket
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.lenientString(.name) ?? ""
        mbid = c.lenientString(.id).flatMap { $0.isEmpty ? nil : $0 }
        id = mbid ?? "name:" + name.lowercased()
        source = c.lenientString(.source)
        bucket = c.lenientString(.profileBucket)
    }
}

/// Aurral's recommendations and what they're based on.
public struct DiscoveryFeed: Sendable, Hashable, Decodable {
    public let recommendations: [DiscoveryArtist]
    /// Popular artists (Deezer's charts), beside the personal ones.
    public let globalTop: [DiscoveryArtist]
    public let basedOn: [DiscoverySeed]
    public let topGenres: [String]
    public let lastUpdated: Date?
    public let mode: DiscoveryMode?
    public let isEnriching: Bool
    public let configured: Bool

    enum CodingKeys: String, CodingKey {
        case recommendations, globalTop, basedOn, topGenres, topTags, lastUpdated, discoveryMode, isEnriching, configured
    }

    public init(recommendations: [DiscoveryArtist] = [], globalTop: [DiscoveryArtist] = [], basedOn: [DiscoverySeed] = [],
                topGenres: [String] = [], lastUpdated: Date? = nil, mode: DiscoveryMode? = nil,
                isEnriching: Bool = false, configured: Bool = true) {
        self.recommendations = recommendations
        self.globalTop = globalTop
        self.basedOn = basedOn
        self.topGenres = topGenres
        self.lastUpdated = lastUpdated
        self.mode = mode
        self.isEnriching = isEnriching
        self.configured = configured
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        recommendations = c.list(DiscoveryArtist.self, .recommendations).filter { !$0.id.isEmpty && !$0.name.isEmpty }
        globalTop = c.list(DiscoveryArtist.self, .globalTop).filter { !$0.id.isEmpty && !$0.name.isEmpty }
        basedOn = c.list(DiscoverySeed.self, .basedOn).filter { !$0.name.isEmpty }
        let genres = c.strings(.topGenres)
        topGenres = genres.isEmpty ? c.strings(.topTags) : genres
        lastUpdated = c.lenientString(.lastUpdated).flatMap(AurralDate.parse)
        mode = c.lenientString(.discoveryMode).flatMap(DiscoveryMode.init(rawValue:))
        isEnriching = c.lenientBool(.isEnriching) ?? false
        configured = c.lenientBool(.configured) ?? true
    }
}

/// A song from a chart, a mix or an artist's top tracks: enough to name it, show it and hear 30 s.
public struct PreviewTrack: Sendable, Hashable, Identifiable, Decodable {
    public let id: String
    public let title: String
    public let artist: String
    public let album: String?
    public let artwork: URL?
    public let preview: URL?
    public let durationMs: Int?
    public let albumMbid: String?
    public let trackMbid: String?
    public let artistMbid: String?
    /// Chart position and its change since last time (Deezer charts).
    public let position: Int?
    public let movement: Int?
    /// Already in Aurral's library (a mix's track that you own).
    public let owned: Bool

    enum CodingKeys: String, CodingKey {
        case id, key, title, trackName, name, artistName, artist, albumName, album, albumTitle
        case artworkUrl, largeArtworkUrl, preview_url, durationMs, duration_ms, length
        case albumMbid, trackMbid, mbid, artistMbid, position, movement, owned
    }

    public init(id: String, title: String, artist: String, album: String? = nil, artwork: URL? = nil, preview: URL? = nil,
                durationMs: Int? = nil, albumMbid: String? = nil, trackMbid: String? = nil, artistMbid: String? = nil,
                position: Int? = nil, movement: Int? = nil, owned: Bool = false) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.artwork = artwork
        self.preview = preview
        self.durationMs = durationMs
        self.albumMbid = albumMbid
        self.trackMbid = trackMbid
        self.artistMbid = artistMbid
        self.position = position
        self.movement = movement
        self.owned = owned
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = c.lenientString(.title) ?? c.lenientString(.trackName) ?? c.lenientString(.name) ?? ""
        artist = c.lenientString(.artistName) ?? c.lenientString(.artist) ?? ""
        album = c.lenientString(.albumName) ?? c.lenientString(.album) ?? c.lenientString(.albumTitle)
        artwork = AurralImage.url(c.lenientString(.largeArtworkUrl) ?? c.lenientString(.artworkUrl))
        preview = c.lenientString(.preview_url).flatMap { $0.isEmpty ? nil : URL(string: $0) }
        durationMs = c.lenientInt(.durationMs) ?? c.lenientInt(.duration_ms) ?? c.lenientInt(.length)
        // A mix's songs carry their ids inside `owned` (the copy Aurral has).
        let ownedCopy = try? c.decodeIfPresent(OwnedCopy.self, forKey: .owned)
        albumMbid = c.lenientString(.albumMbid) ?? ownedCopy?.albumMbid
        trackMbid = c.lenientString(.trackMbid) ?? c.lenientString(.mbid) ?? ownedCopy?.trackMbid
        artistMbid = c.lenientString(.artistMbid) ?? ownedCopy?.artistMbid
        position = c.lenientInt(.position)
        movement = c.lenientInt(.movement)
        owned = (try? c.decodeNil(forKey: .owned)) == false && c.contains(.owned)
        id = c.lenientString(.id) ?? c.lenientString(.key) ?? trackMbid ?? "\(artist)|\(title)"
    }
}

struct OwnedCopy: Decodable {
    var trackMbid: String?
    var albumMbid: String?
    var artistMbid: String?
}

/// An album as Aurral lists it (a release group): discographies, charts, search.
public struct AurralAlbum: Sendable, Hashable, Identifiable, Decodable {
    /// Release-group MusicBrainz id (a chart key when it came from Deezer).
    public let id: String
    public let title: String
    public let artist: String?
    public let artistMbid: String?
    public let year: Int?
    public let primaryType: String?
    public let secondaryTypes: [String]
    public let cover: URL?
    public let inLibrary: Bool
    public let position: Int?

    enum CodingKeys: String, CodingKey {
        case id, key, title, name, artistName, artistMbid, releaseDate, primaryType, secondaryTypes
        case coverUrl, artworkUrl, inLibrary, position
        case firstReleaseDate = "first-release-date", primaryTypeDash = "primary-type", secondaryTypesDash = "secondary-types"
        case artistCredit = "artist-credit"
    }

    public init(id: String, title: String, artist: String? = nil, artistMbid: String? = nil, year: Int? = nil,
                primaryType: String? = nil, secondaryTypes: [String] = [], cover: URL? = nil, inLibrary: Bool = false,
                position: Int? = nil) {
        self.id = id
        self.title = title
        self.artist = artist
        self.artistMbid = artistMbid
        self.year = year
        self.primaryType = primaryType
        self.secondaryTypes = secondaryTypes
        self.cover = cover
        self.inLibrary = inLibrary
        self.position = position
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientString(.id) ?? c.lenientString(.key) ?? ""
        title = c.lenientString(.title) ?? c.lenientString(.name) ?? ""
        var artist = c.lenientString(.artistName)
        if artist == nil, let credit = try? c.decodeIfPresent([Credit].self, forKey: .artistCredit) {
            artist = credit.map { ($0.name ?? "") + ($0.joinphrase ?? "") }.joined()
        }
        self.artist = artist
        artistMbid = c.lenientString(.artistMbid)
        let date = c.lenientString(.firstReleaseDate) ?? c.lenientString(.releaseDate)
        year = date.flatMap { Int($0.prefix(4)) }
        primaryType = c.lenientString(.primaryType) ?? c.lenientString(.primaryTypeDash)
        let secondary = c.strings(.secondaryTypes)
        secondaryTypes = secondary.isEmpty ? c.strings(.secondaryTypesDash) : secondary
        cover = AurralImage.url(c.lenientString(.coverUrl) ?? c.lenientString(.artworkUrl))
        inLibrary = c.lenientBool(.inLibrary) ?? false
        position = c.lenientInt(.position)
    }

    struct Credit: Decodable { var name: String?; var joinphrase: String? }

    /// Album, EP, Single; "Live", "Compilation" and the like after.
    public var kindLabel: String {
        ([primaryType].compactMap { $0 } + secondaryTypes).joined(separator: " · ")
    }
}

/// An artist's page in Aurral.
public struct AurralArtist: Sendable, Hashable, Decodable {
    public let id: String
    public let name: String
    public let disambiguation: String?
    public let country: String?
    public let bio: String?
    public let images: [URL]
    public let genres: [String]
    public let tags: [String]
    public let listeners: Int?
    public let topTracks: [PreviewTrack]
    public let similar: [SimilarArtist]
    public let albums: [AurralAlbum]
    /// "1986 – present" style years.
    public let activeFrom: String?

    enum CodingKeys: String, CodingKey {
        case id, name, disambiguation, country, bio, images, genres, tags, listeners, topTracks, similar
        case releaseGroups = "release-groups", lifeSpan = "life-span"
    }

    struct Image: Decodable { var image: String?; var front: Bool? }
    struct Tag: Decodable {
        var name: String?
        init(from decoder: Decoder) throws {
            if let s = try? decoder.singleValueContainer().decode(String.self) { name = s; return }
            let c = try decoder.container(keyedBy: Key.self)
            name = try? c.decodeIfPresent(String.self, forKey: .name)
        }
        enum Key: String, CodingKey { case name }
    }
    struct LifeSpan: Decodable { var begin: String?; var end: String?; var ended: Bool? }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientString(.id) ?? ""
        name = c.lenientString(.name) ?? ""
        disambiguation = c.lenientString(.disambiguation).flatMap { $0.isEmpty ? nil : $0 }
        country = c.lenientString(.country)
        bio = c.lenientString(.bio).flatMap { $0.isEmpty ? nil : $0 }
        let images = (try? c.decodeIfPresent([Image].self, forKey: .images)) ?? []
        self.images = images.sorted { ($0.front ?? false) && !($1.front ?? false) }.compactMap { $0.image.flatMap(URL.init(string:)) }
        genres = c.strings(.genres)
        tags = ((try? c.decodeIfPresent([Tag].self, forKey: .tags)) ?? []).compactMap(\.name)
        listeners = c.lenientInt(.listeners)
        topTracks = c.list(PreviewTrack.self, .topTracks)
        similar = c.list(SimilarArtist.self, .similar)
        albums = c.list(AurralAlbum.self, .releaseGroups).filter { !$0.id.isEmpty }
        if let span = try? c.decodeIfPresent(LifeSpan.self, forKey: .lifeSpan), let begin = span.begin?.prefix(4), !begin.isEmpty {
            let end = (span.ended ?? false) ? span.end.map { "–" + $0.prefix(4) } ?? "" : ""
            activeFrom = String(begin) + end
        } else {
            activeFrom = nil
        }
    }
}

/// An artist like another, with how alike (0–100).
public struct SimilarArtist: Sendable, Hashable, Identifiable, Decodable {
    public let id: String
    public let name: String
    public let image: URL?
    public let match: Int?

    enum CodingKeys: String, CodingKey { case id, name, image, match }

    public init(id: String, name: String, image: URL? = nil, match: Int? = nil) {
        self.id = id
        self.name = name
        self.image = image
        self.match = match
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientString(.id) ?? ""
        name = c.lenientString(.name) ?? ""
        image = c.lenientString(.image).flatMap(URL.init(string:))
        match = c.lenientInt(.match)
    }
}

/// Deezer's charts, as Aurral passes them on.
public struct TrendingCharts: Sendable, Hashable, Decodable {
    public let region: String?
    public let songs: [PreviewTrack]
    public let albums: [AurralAlbum]
    public let artists: [ChartArtist]
    public let genres: [ChartGenre]

    enum CodingKeys: String, CodingKey { case region, songs, albums, artists, genres }
    struct Songs: Decodable { var items: [PreviewTrack] }

    public init(region: String? = nil, songs: [PreviewTrack] = [], albums: [AurralAlbum] = [], artists: [ChartArtist] = [],
                genres: [ChartGenre] = []) {
        self.region = region
        self.songs = songs
        self.albums = albums
        self.artists = artists
        self.genres = genres
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        region = c.lenientString(.region)
        songs = ((try? c.decodeIfPresent(Songs.self, forKey: .songs))?.items ?? []).filter { !$0.title.isEmpty }
        albums = c.list(AurralAlbum.self, .albums)
        artists = c.list(ChartArtist.self, .artists)
        genres = c.list(ChartGenre.self, .genres)
    }
}

public struct ChartArtist: Sendable, Hashable, Identifiable, Decodable {
    public let id: String
    public let name: String
    public let image: URL?
    public let mbid: String?
    public let fans: Int?
    public let position: Int?

    enum CodingKeys: String, CodingKey { case key, name, imageUrl, mbid, fans, position }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.lenientString(.name) ?? ""
        id = c.lenientString(.key) ?? name
        image = c.lenientString(.imageUrl).flatMap(URL.init(string:))
        mbid = c.lenientString(.mbid).flatMap { $0.isEmpty ? nil : $0 }
        fans = c.lenientInt(.fans)
        position = c.lenientInt(.position)
    }
}

public struct ChartGenre: Sendable, Hashable, Identifiable, Decodable {
    public let id: Int
    public let name: String
    public let covers: [URL]

    enum CodingKeys: String, CodingKey { case id, name, covers }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientInt(.id) ?? 0
        name = c.lenientString(.name) ?? ""
        covers = c.strings(.covers).compactMap(URL.init(string:))
    }
}

/// A playlist Aurral or one of its providers made (Made for You, mixes).
public struct AurralPlaylist: Sendable, Hashable, Identifiable, Decodable {
    public let provider: String
    public let id: String
    public let name: String
    public let summary: String?
    public let curator: String?
    public let artwork: URL?
    public let trackCount: Int?
    public let tracks: [PreviewTrack]

    enum CodingKeys: String, CodingKey { case provider, id, name, description, curator, artworkUrl, trackCount, tracks }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        provider = c.lenientString(.provider) ?? ""
        id = c.lenientString(.id) ?? ""
        name = c.lenientString(.name) ?? ""
        summary = c.lenientString(.description).flatMap { $0.isEmpty ? nil : $0 }
        curator = c.lenientString(.curator)
        artwork = AurralImage.url(c.lenientString(.artworkUrl))
        trackCount = c.lenientInt(.trackCount)
        tracks = c.list(PreviewTrack.self, .tracks)
    }

    /// Stable across providers.
    public var key: String { provider + "/" + id }
}

public struct MadeForYou: Sendable, Hashable, Decodable {
    public let discovery: [AurralPlaylist]
    public let mixes: [AurralPlaylist]

    enum CodingKeys: String, CodingKey { case discovery, mixes }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        discovery = c.list(AurralPlaylist.self, .discovery)
        mixes = c.list(AurralPlaylist.self, .mixes)
    }
}

/// What you told Aurral about an artist.
public struct DiscoveryFeedback: Sendable, Hashable, Identifiable, Decodable {
    public let id: String
    public let artistId: String?
    public let artistName: String
    public let action: DiscoveryFeedbackAction?
    public let createdAt: Date?

    enum CodingKeys: String, CodingKey { case id, artistId, artistName, action, createdAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientString(.id) ?? UUID().uuidString
        artistId = c.lenientString(.artistId)
        artistName = c.lenientString(.artistName) ?? ""
        action = c.lenientString(.action).flatMap(DiscoveryFeedbackAction.init(rawValue:))
        createdAt = c.lenientString(.createdAt).flatMap(AurralDate.parse)
    }
}

/// Unified search: artists, albums and songs.
public struct AurralSearchResults: Sendable, Hashable, Decodable {
    public let artists: [SearchArtist]
    public let albums: [AurralAlbum]
    public let tracks: [PreviewTrack]

    public struct SearchArtist: Sendable, Hashable, Identifiable, Decodable {
        public let id: String
        public let name: String
        public let image: URL?
        public let disambiguation: String?
        public let inLibrary: Bool

        enum CodingKeys: String, CodingKey { case id, name, image, disambiguation, inLibrary }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = c.lenientString(.id) ?? ""
            name = c.lenientString(.name) ?? ""
            image = c.lenientString(.image).flatMap(URL.init(string:))
            disambiguation = c.lenientString(.disambiguation).flatMap { $0.isEmpty ? nil : $0 }
            inLibrary = c.lenientBool(.inLibrary) ?? false
        }
    }

    enum CodingKeys: String, CodingKey { case artists, albums, tracks }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        artists = c.list(SearchArtist.self, .artists).filter { !$0.id.isEmpty }
        albums = c.list(AurralAlbum.self, .albums).filter { !$0.id.isEmpty }
        tracks = c.list(PreviewTrack.self, .tracks)
    }
}

/// One line in Aurral's activity (requests and downloads).
public struct AurralActivity: Sendable, Hashable, Identifiable, Decodable {
    public let id: String
    public let title: String
    public let subtitle: String?
    /// The state in Aurral's words ("Downloading", "Completed", "Failed"…).
    public let statusLabel: String
    public let status: String?
    public let requestedAt: Date?
    public let kind: String?
    public let artistName: String?
    public let albumName: String?
    public let albumMbid: String?
    public let trackName: String?

    enum CodingKeys: String, CodingKey {
        case id, title, subtitle, status, statusLabel, requestedAt, kind, artistName, albumName, albumMbid, trackName
    }

    /// The song or album, without the status word Aurral puts in front of `title`.
    public var name: String {
        if let trackName, !trackName.isEmpty { return trackName }
        if let albumName, !albumName.isEmpty { return albumName }
        for word in [statusLabel, status ?? ""] where !word.isEmpty && title.hasPrefix(word + " ") {
            return String(title.dropFirst(word.count + 1))
        }
        return title
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientString(.id) ?? UUID().uuidString
        title = c.lenientString(.title) ?? ""
        subtitle = c.lenientString(.subtitle)
        status = c.lenientString(.status)
        statusLabel = c.lenientString(.statusLabel) ?? c.lenientString(.status)?.capitalized ?? ""
        requestedAt = c.lenientString(.requestedAt).flatMap(AurralDate.parse)
        kind = c.lenientString(.kind)
        artistName = c.lenientString(.artistName)
        albumName = c.lenientString(.albumName)
        albumMbid = c.lenientString(.albumMbid)
        trackName = c.lenientString(.trackName)
    }

    /// Still on its way (not finished, not failed).
    public var isActive: Bool {
        let s = (status ?? statusLabel).lowercased()
        return ["pending", "queued", "searching", "downloading", "processing", "importing", "requested", "waiting"]
            .contains { s.contains($0) }
    }
    public var isFailed: Bool { (status ?? statusLabel).lowercased().contains("fail") }
}

public struct AurralActivityPage: Sendable, Hashable, Decodable {
    public let items: [AurralActivity]
    public let total: Int
    public let paused: Bool

    enum CodingKeys: String, CodingKey { case items, total, paused }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = c.list(AurralActivity.self, .items)
        total = c.lenientInt(.total) ?? items.count
        paused = c.lenientBool(.paused) ?? false
    }
}

/// The answer to an album request.
public struct AurralRequestResult: Sendable, Hashable, Decodable {
    /// "available" when the album was already there.
    public let status: String?
    public let queued: Bool
    public let albumId: String?

    enum CodingKeys: String, CodingKey { case status, queued, album, jobId }
    struct Album: Decodable { var id: String? }

    public init(status: String?, queued: Bool, albumId: String?) {
        self.status = status
        self.queued = queued
        self.albumId = albumId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = c.lenientString(.status)
        queued = c.lenientBool(.queued) ?? false
        albumId = (try? c.decodeIfPresent(Album.self, forKey: .album))?.id
    }
}

/// Picture addresses as Aurral gives them, made fast and keyless: Cover Art Archive's 1200 px files
/// often take 20 s, its 500 px ones a few; Aurral's own `/api/…/release-group/<id>/cover` paths need
/// the key and only redirect to the archive, so they go to the archive directly.
public enum AurralImage {
    public static func url(_ raw: String?) -> URL? {
        guard var text = raw?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        if text.hasPrefix("/") {
            let parts = text.split(separator: "/")
            if let i = parts.firstIndex(of: "release-group"), parts.indices.contains(i + 1) {
                return URL(string: "https://coverartarchive.org/release-group/\(parts[i + 1])/front-500")
            }
            // Aurral's own pictures (mix covers): a path on the Aurral server, which needs its key.
            return URL(string: text)
        }
        if text.contains("coverartarchive.org"), text.hasSuffix("-1200.jpg") {
            text = String(text.dropLast("-1200.jpg".count)) + "-500.jpg"
        }
        return URL(string: text)
    }
}

enum AurralDate {
    nonisolated(unsafe) static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    nonisolated(unsafe) static let plain = ISO8601DateFormatter()

    static func parse(_ text: String) -> Date? {
        withFraction.date(from: text) ?? plain.date(from: text)
    }
}

extension KeyedDecodingContainer {
    /// A list of strings, skipping anything that isn't one.
    func strings(_ key: Key) -> [String] {
        guard let values = try? decodeIfPresent([LenientString].self, forKey: key) else { return [] }
        return values.compactMap(\.value).filter { !$0.isEmpty }
    }
}

struct LenientString: Decodable {
    let value: String?
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { value = s }
        else if let n = try? c.decode(Int.self) { value = String(n) }
        else { value = nil }
    }
}
