// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import HolmeTheater

/// The downloads index's writer, which keeps only the latest version waiting and writes it in the background.
struct DownloadIndexWriterTests {
    private func indexFile() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "DownloadIndexWriterTests-\(UUID().uuidString).json")
    }

    private func index(ids: [String]) -> DownloadIndex {
        var index = DownloadIndex()
        for id in ids { index.records[id] = Sample.record(Sample.movie(id: id)) }
        return index
    }

    @Test func flushWritesWhatIsWaitingBeforeReturning() {
        let url = indexFile()
        let writer = DownloadIndexWriter(url: url)
        writer.submit(index(ids: ["a"]))
        writer.flush()
        #expect(Set(DownloadIndexWriter.load(from: url).records.keys) == ["a"])
    }

    @Test func aBurstEndsWithTheLatestVersion() {
        let url = indexFile()
        let writer = DownloadIndexWriter(url: url)
        writer.submit(index(ids: ["a"]))
        writer.submit(index(ids: ["a", "b"]))
        writer.submit(index(ids: ["c"]))
        writer.flush()
        #expect(Set(DownloadIndexWriter.load(from: url).records.keys) == ["c"])
    }

    @Test func flushingWithNothingWaitingWritesNothing() {
        let url = indexFile()
        DownloadIndexWriter(url: url).flush()
        #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
    }

    @Test func aMissingOrDamagedIndexLoadsEmpty() throws {
        let url = indexFile()
        #expect(DownloadIndexWriter.load(from: url).records.isEmpty)
        try Data("not json".utf8).write(to: url)
        #expect(DownloadIndexWriter.load(from: url).records.isEmpty)
    }
}

@MainActor
struct SeasonCountCacheTests {
    @Test func remembersACountAndIgnoresAnUnknownOne() {
        let cache = SeasonCountCache()
        cache.record(3, ofSeries: "show")
        cache.record(nil, ofSeries: "show")
        #expect(cache.count(ofSeries: "show") == 3)
        #expect(cache.count(ofSeries: "other") == nil)
    }

    @Test func removingAllForgetsEveryCount() {
        let cache = SeasonCountCache()
        cache.record(3, ofSeries: "show")
        cache.removeAll()
        #expect(cache.count(ofSeries: "show") == nil)
    }

    @Test func prefetchingAsksTheServiceOnce() async throws {
        let cache = SeasonCountCache()
        let service = MockMediaService(latency: .zero)
        cache.prefetch(seriesID: "show", service: service)
        // Asked again while the first is still on its way: no second request.
        cache.prefetch(seriesID: "show", service: service)
        let expected = try await service.seasonCount(ofSeries: "show")
        for _ in 0..<100 where cache.count(ofSeries: "show") == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(cache.count(ofSeries: "show") == expected)
    }
}

/// Moving home sections one place at a time, as screens without drag to reorder do.
@MainActor
struct HomeSectionOrderTests {
    private func settings() -> HomeSettings {
        let name = "HomeSectionOrderTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return HomeSettings(defaults: defaults)
    }

    @Test func movingDownSwapsWithTheNextSection() throws {
        let settings = settings()
        let before = settings.sections
        try #require(before.count >= 2)
        settings.moveSection(before[0], by: 1)
        #expect(settings.sections == [before[1], before[0]] + before.dropFirst(2))
    }

    @Test func movingUpSwapsWithThePreviousSection() throws {
        let settings = settings()
        let before = settings.sections
        try #require(before.count >= 2)
        settings.moveSection(before[1], by: -1)
        #expect(settings.sections == [before[1], before[0]] + before.dropFirst(2))
    }

    @Test func movingPastEitherEndDoesNothing() throws {
        let settings = settings()
        let before = settings.sections
        let first = try #require(before.first), last = try #require(before.last)
        settings.moveSection(first, by: -1)
        settings.moveSection(last, by: 1)
        #expect(settings.sections == before)
    }

    @Test func upNextStaysAfterTheSectionItFollowedWhileCombined() throws {
        let settings = settings()
        settings.combinesUpNext = true
        #expect(!settings.sections.contains(.nextUp))
        let first = try #require(settings.sections.first)
        settings.moveSection(first, by: 1)

        // Uncombined again, Up Next is back right after Continue Watching, wherever that went.
        settings.combinesUpNext = false
        let order = settings.sections
        let continueIndex = try #require(order.firstIndex(of: .continueWatching))
        #expect(order.firstIndex(of: .nextUp) == continueIndex + 1)
    }

    @Test func aHiddenSectionKeepsItsPlace() {
        let settings = settings()
        let before = settings.sections
        settings.setVisible(false, for: .onThisDay)
        #expect(settings.sections == before)
        #expect(!settings.visibleSections.contains(.onThisDay))
    }
}
