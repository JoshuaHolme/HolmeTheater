// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import HolmeTheater

struct WebShowTests {
    /// Settings kept apart from the real ones.
    private func makeSettings() -> WebShowSettings {
        let name = "WebShowTests-\(UUID().uuidString)"
        return WebShowSettings(defaults: UserDefaults(suiteName: name) ?? .standard)
    }

    private func series(id: String = "show", tags: [String]? = []) -> MediaItem {
        var item = MediaItem.previewSeries
        item = MediaItem(
            id: id, title: item.title, kind: .series, overview: nil, year: nil, runtime: nil, posterURL: nil, backdropURL: nil,
            playedFraction: nil, isPlayed: false, seriesTitle: nil, seasonNumber: nil, episodeNumber: nil, tags: tags
        )
        return item
    }

    @Test func tagIgnoresCaseSpacesAndPunctuation() {
        #expect(series(tags: ["Web Show"]).hasWebShowTag)
        #expect(series(tags: ["web-show"]).hasWebShowTag)
        #expect(series(tags: ["WEBSHOW"]).hasWebShowTag)
        #expect(series(tags: ["Comedy", "web_show"]).hasWebShowTag)
        #expect(series(tags: ["Web Shows"]).hasWebShowTag)
        #expect(!series(tags: ["web"]).hasWebShowTag)
        #expect(!series(tags: nil).hasWebShowTag)
    }

    @Test func aMarkedShowIsAWebShowAtOnce() {
        let settings = makeSettings()
        #expect(settings.immediateAnswer(seriesID: "show", series: series()) == false)
        settings.setMarked(true, showID: "show")
        #expect(settings.immediateAnswer(seriesID: "show", series: series()) == true)
        settings.setMarked(false, showID: "show")
        #expect(settings.immediateAnswer(seriesID: "show", series: series()) == false)
    }

    @Test func aTaggedShowIsAWebShowAtOnce() {
        let settings = makeSettings()
        #expect(settings.immediateAnswer(seriesID: "show", series: series(tags: ["web show"])) == true)
        // Remembered, for a screen that only has the ID.
        #expect(settings.immediateAnswer(seriesID: "show") == true)
    }

    @Test func aShowNotYetSeenNeedsALookup() {
        let settings = makeSettings()
        #expect(settings.immediateAnswer(seriesID: "unseen") == nil)
    }

    @Test func aMarkedLibraryNeedsALookupForItsShows() {
        let settings = makeSettings()
        settings.setMarked(true, libraryID: "library")
        #expect(settings.immediateAnswer(seriesID: "show", series: series()) == nil)
    }

    @Test func marksSurviveRelaunch() {
        let name = "WebShowTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        WebShowSettings(defaults: defaults).setMarked(true, showID: "show")
        WebShowSettings(defaults: defaults).setMarked(true, libraryID: "library")
        let reloaded = WebShowSettings(defaults: defaults)
        #expect(reloaded.isMarked(showID: "show"))
        #expect(reloaded.isMarked(libraryID: "library"))
    }

    @Test func publishedDateIsReadInUTC() {
        var episode = MediaItem.previewEpisode
        // Midnight UTC on Jan 5 is still Jan 4 in the Americas.
        episode.airDate = Date(timeIntervalSince1970: 978_652_800)
        #expect(episode.publishedDateText == Date(timeIntervalSince1970: 978_652_800)
            .formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: .gmt)))
        episode.airDate = nil
        #expect(episode.publishedDateText == nil)
    }

    @Test func aWebShowsEpisodeDisplaysWithoutNumbers() {
        let settings = makeSettings()
        var episode = MediaItem.previewEpisode
        episode.seasonNumber = 2
        episode.episodeNumber = 5
        episode.airDate = Date(timeIntervalSince1970: 978_652_800)
        let seriesID = episode.seriesID ?? "series"
        episode.seriesID = seriesID

        // A usual show's episode keeps them.
        #expect(settings.displayed(episode).seasonNumber == 2)
        #expect(settings.displayed(episode).seasonEpisodeText != nil)

        settings.setMarked(true, showID: seriesID)
        let shown = settings.displayed(episode)
        #expect(shown.seasonEpisodeText == nil)
        #expect(shown.episodeAirLine == shown.publishedDateText)
        #expect(shown.gridStatusLine?.contains("E5") != true)
        // The item itself, which is what plays, is untouched.
        #expect(episode.episodeNumber == 5)
    }

    @Test func aFoundWebShowIsRememberedAcrossLaunches() async {
        let name = "WebShowTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        let settings = WebShowSettings(defaults: defaults)
        let tagged = series(id: "tagged", tags: ["web show"])

        let answer = await settings.isWebShow(seriesID: "tagged", series: tagged, service: MockMediaService())
        #expect(answer)

        let relaunched = WebShowSettings(defaults: defaults)
        var episode = MediaItem.previewEpisode
        episode.seriesID = "tagged"
        #expect(relaunched.hidesNumbers(of: episode))
    }

    @Test func aCopyWithNoTagListDoesNotForgetAWebShow() async {
        let defaults = UserDefaults(suiteName: "WebShowTests-\(UUID().uuidString)") ?? .standard
        let settings = WebShowSettings(defaults: defaults)
        _ = await settings.isWebShow(seriesID: "show", series: series(id: "show", tags: ["web show"]), service: MockMediaService())

        // A downloaded copy of the show, from before tags were kept.
        _ = await settings.isWebShow(seriesID: "show", series: series(id: "show", tags: nil), service: MockMediaService())
        var episode = MediaItem.previewEpisode
        episode.seriesID = "show"
        #expect(settings.hidesNumbers(of: episode))
    }
}
