// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import JellyfinAPI
import Testing
@testable import HolmeTheater

/// Turning the server's items into the app's, as `JellyfinMediaService.makeItem(from:client:isExtra:)` does for every
/// list and page. The items are decoded from JSON shaped like the server's, so the tests read like what it sends.
struct ItemMappingTests {
    private let client = JellyfinClient(configuration: .init(
        url: .exampleServer, client: "Tests", deviceName: "Tests", deviceID: "tests", version: "1"
    ))

    private func item(_ json: String, isExtra: Bool = false) throws -> MediaItem? {
        let dto = try JSONDecoder().decode(BaseItemDto.self, from: Data(json.utf8))
        return JellyfinMediaService.makeItem(from: dto, client: client, isExtra: isExtra)
    }

    @Test func anItemWithoutAnIDOrNameIsLeftOut() throws {
        #expect(try item(#"{"Name": "No ID", "Type": "Movie"}"#) == nil)
        #expect(try item(#"{"Id": "noname", "Type": "Movie"}"#) == nil)
    }

    @Test func aBareMovieKeepsItsDefaults() throws {
        let movie = try #require(try item(#"{"Id": "m1", "Name": "Bare", "Type": "Movie"}"#))
        #expect(movie.kind == .movie)
        #expect(movie.runtime == nil)
        #expect(movie.playedFraction == nil)
        #expect(movie.isPlayed == false)
        #expect(movie.posterURL == nil)
        #expect(movie.genres.isEmpty)
        #expect(movie.people.isEmpty)
    }

    @Test func runtimeTicksBecomeSeconds() throws {
        // 90 minutes in 100-nanosecond ticks.
        let movie = try #require(try item(#"{"Id": "m", "Name": "M", "Type": "Movie", "RunTimeTicks": 54000000000}"#))
        #expect(movie.runtime == 5400)
    }

    @Test func progressIsOnlyReportedForItemsActuallyStarted() throws {
        let started = try #require(try item("""
        {"Id": "a", "Name": "A", "Type": "Movie",
         "UserData": {"Key": "a", "PlaybackPositionTicks": 100, "PlayedPercentage": 25}}
        """))
        #expect(started.playedFraction == 0.25)

        // The server gives a percentage for finished items too, with no position.
        let finished = try #require(try item("""
        {"Id": "b", "Name": "B", "Type": "Movie",
         "UserData": {"Key": "b", "PlaybackPositionTicks": 0, "PlayedPercentage": 100, "Played": true}}
        """))
        #expect(finished.playedFraction == nil)
        #expect(finished.isPlayed)
    }

    @Test func aPercentageOutOfRangeIsClamped() throws {
        let item = try #require(try item("""
        {"Id": "c", "Name": "C", "Type": "Movie",
         "UserData": {"Key": "c", "PlaybackPositionTicks": 100, "PlayedPercentage": 140}}
        """))
        #expect(item.playedFraction == 1)
    }

    @Test func anEpisodePrefersItsShowsPosterAndAMoviePrefersItsOwn() throws {
        let episode = try #require(try item("""
        {"Id": "e1", "Name": "Pilot", "Type": "Episode", "SeriesId": "s1", "SeriesPrimaryImageTag": "showtag",
         "ImageTags": {"Primary": "owntag"}}
        """))
        #expect(episode.posterURL?.path().contains("/Items/s1/Images/Primary") == true)

        let movie = try #require(try item("""
        {"Id": "m2", "Name": "M", "Type": "Movie", "SeriesId": "s1", "SeriesPrimaryImageTag": "showtag",
         "ImageTags": {"Primary": "owntag"}}
        """))
        #expect(movie.posterURL?.path().contains("/Items/m2/Images/Primary") == true)
    }

    @Test func artworkURLsCarryTheTagAndWidthButNoToken() throws {
        let movie = try #require(try item(#"{"Id": "m3", "Name": "M", "Type": "Movie", "ImageTags": {"Primary": "abc"}}"#))
        let url = try #require(movie.posterURL)
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.contains(URLQueryItem(name: "tag", value: "abc")))
        #expect(query.contains(URLQueryItem(name: "maxWidth", value: String(JellyfinMediaService.posterWidth))))
        #expect(!query.contains { $0.name.lowercased() == "apikey" || $0.name.lowercased() == "api_key" })
        #expect(ServerAddress.isSameOrigin(url, .exampleServer))
    }

    @Test func anIDThatCouldEscapeThePathGetsNoArtwork() throws {
        let movie = try #require(try item(#"{"Id": "..", "Name": "M", "Type": "Movie", "ImageTags": {"Primary": "abc"}}"#))
        #expect(movie.posterURL == nil)
    }

    @Test func peopleKeepOnlyShownRolesWithoutRepeats() throws {
        let movie = try #require(try item("""
        {"Id": "m4", "Name": "M", "Type": "Movie", "People": [
            {"Id": "p1", "Name": "Lead", "Role": "Hero", "Type": "Actor"},
            {"Id": "p2", "Name": "Boss", "Role": "", "Type": "Director"},
            {"Id": "p3", "Name": "Singer", "Type": "Lyricist"},
            {"Name": "No ID", "Type": "Actor"}
        ]}
        """))
        #expect(movie.people.map(\.name) == ["Lead", "Boss"])
        #expect(movie.people.first?.character == "Hero")
        // A character name is only kept for actors.
        #expect(movie.people.last?.character == nil)
    }

    @Test func anExtraIsRecognizedByItsTypeOrWhereItCameFrom() throws {
        let trailer = try #require(try item(#"{"Id": "x1", "Name": "Trailer", "Type": "Video", "ExtraType": "Trailer"}"#))
        #expect(trailer.kind == .extra)
        #expect(trailer.extraLabel == "Trailer")

        // A server may leave the type out of a list of extras.
        let untyped = try #require(try item(#"{"Id": "x2", "Name": "Clip", "Type": "Video"}"#, isExtra: true))
        #expect(untyped.kind == .extra)
        #expect(untyped.extraLabel == nil)
    }

    @Test func aMoviesNetworkLineIsItsFirstStudio() throws {
        let movie = try #require(try item("""
        {"Id": "m5", "Name": "M", "Type": "Movie", "Studios": [{"Name": "First"}, {"Name": "Second"}]}
        """))
        #expect(movie.network == "First")
    }

    @Test func chaptersStartInSecondsAndHaveStillsOnlyWithATag() throws {
        let movie = try #require(try item("""
        {"Id": "m6", "Name": "M", "Type": "Movie", "Chapters": [
            {"Name": "Opening", "StartPositionTicks": 0, "ImageTag": "c0"},
            {"Name": "Middle", "StartPositionTicks": 6000000000}
        ]}
        """))
        #expect(movie.chapters.map(\.start) == [0, 600])
        #expect(movie.chapters.first?.imageURL != nil)
        #expect(movie.chapters.last?.imageURL == nil)
    }
}
