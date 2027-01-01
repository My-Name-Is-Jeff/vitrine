// A search result, from the model Spotify drew its row from, a Search.Entity.Album, .Track, .Artist or .Playlist of
// Search_SearchviewKit. The row's own Element view keeps it in `runtime.props.entity` on the page typed into, and on the
// results page in `runtime.props`, an enum of the kinds of row, whose value has its own `props.entity`. Mirror loads each
// stored property up to the one asked for. Main thread only.
import UIKit

@objc(SGRSearchResultAlbum)
final class SGRSearchResultAlbum: NSObject {
    // [link, title, artist] of the album, or of the song's album, in `element`; nil for any other result.
    @objc(albumIn:) static func album(in element: UIView) -> [String]? {
        let child = SGRHomeCardAlbum.child
        guard let entity = entity(in: element), let artists = child(entity, "artists"), let first = Mirror(reflecting: artists).children.first?.value,
              let artist = child(first, "name") as? String else { return nil }
        let album = child(entity, "album") ?? entity
        guard let link = (child(album, "uri") as? URL)?.absoluteString, link.hasPrefix("spotify:album:"),
              let title = child(album, "name") as? String else { return nil }
        return [link, title, artist]
    }

    // [uri, picture] of the result in `element`: its spotify: address and the address of its picture ("" for none),
    // which Spotify names at the smallest size.
    @objc(resultIn:) static func result(in element: UIView) -> [String]? {
        let child = SGRHomeCardAlbum.child
        guard let entity = entity(in: element), let uri = (child(entity, "uri") as? URL)?.absoluteString else { return nil }
        return [uri, (child(entity, "imageURI") as? URL)?.absoluteString ?? ""]
    }

    // What Spotify says of the result in `element` that the line under its title does not, the one that says most first: the
    // end of the key of Spotify's own words for it, or a text as it is after "=". Read on 9.2.10; a field that another
    // version lacks says nothing.
    @objc(attributesIn:) static func attributes(in element: UIView) -> [String] {
        let child = SGRHomeCardAlbum.child
        guard let entity = entity(in: element) else { return [] }
        var said: [String] = []
        func when(_ field: String, _ word: String) { if child(entity, field) as? Bool == true { said.append(word) } }
        func text(_ field: String) { if let text = child(entity, field) as? String, !text.isEmpty { said.append("=" + text) } }
        when("isMatchedByLyrics", "sTrackRowSearchLyricsMatch")
        text("releaseSignifierText")
        text("signifierText")
        when("isPremiumOnly", "sTrackRowSearchPremiumOnlyAccessibilityLabel")
        when("isAgeAssured", "sTrackRowSearchAgeRestrictedVideo")
        when("verified", "sArtistRowSearchVerified")
        when("isVerified", "sArtistRowSearchVerified")
        when("isClassicalComposer", "sArtistRowSearchComposerEntity")
        when("isAiPersona", "sArtistRowSearchAiPersona")
        when("hasConcerts", "sArtistRowSearchEvent")
        when("personalized", "sPlaylistRowSearchMadeForYou")
        when("mixed", "sPlaylistRowSearchMixed")
        if name(of: child(entity, "albumState")) == "prerelease" { said.append("sAlbumRowSearchReleaseDateComingSoon") }
        if name(of: child(entity, "type")) == "audioWithVideo" { said.append("sTrackRowSearchVideoAccessibilityLabel") }
        if let year = child(entity, "releaseYear") as? Int, year > 0 { said.append("=\(year)") }
        if child(entity, "isMatchedByLyrics") != nil, let length = child(entity, "duration") as? Double, length >= 1, length < 86400 {
            let seconds = Int(length.rounded())
            said.append("=" + Duration.seconds(seconds).formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond)))
        }
        return said
    }

    // The name of an enum's case, with or without values of its own.
    private static func name(of value: Any?) -> String? {
        guard let value else { return nil }
        return Mirror(reflecting: value).children.first?.label ?? String(describing: value)
    }

    // Whether the result in `element` is a music video (videoMapped, videoUnmapped), whose picture is wide. A song that has a
    // video besides is audioWithVideo, with a cover.
    @objc(isVideoIn:) static func isVideo(in element: UIView) -> Bool {
        guard let entity = entity(in: element) else { return false }
        return name(of: SGRHomeCardAlbum.child(entity, "type"))?.hasPrefix("video") ?? false
    }

    private static func entity(in element: UIView) -> Any? {
        let child = SGRHomeCardAlbum.child
        guard let runtime = child(element, "runtime"), let props = child(runtime, "props") else { return nil }
        return child(props, "entity") ?? resultsEntity(props)
    }

    private static func resultsEntity(_ props: Any) -> Any? {
        guard let row = Mirror(reflecting: props).children.first?.value,
              let rowProps = SGRHomeCardAlbum.child(row, "props") else { return nil }
        return SGRHomeCardAlbum.child(rowProps, "entity")
    }
}
