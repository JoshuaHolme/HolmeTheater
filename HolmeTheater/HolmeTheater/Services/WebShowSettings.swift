// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Observation

/// Which shows are web shows: videos from YouTube or a similar site, which have far more episodes than a usual show and are
/// better shown as a feed, newest first, than as seasons and episode numbers.
///
/// A show is a web show if any of these is so:
/// - it has the "web show" tag on the server (see ``MediaItem/hasWebShowTag``), which applies on every device;
/// - the user marked it on this device;
/// - the user marked the library it's in on this device.
@Observable
final class WebShowSettings {
    /// Everything that's saved.
    private struct Stored: Codable, Hashable {
        var showIDs: Set<String> = []
        var libraryIDs: Set<String> = []
        /// Optional so settings saved before this existed still load; nil is newest first.
        var oldestFirst: Bool?
    }

    private var stored: Stored {
        didSet {
            guard stored != oldValue else { return }
            revision += 1
            // `webSeriesIDs` may no longer hold, but it's kept for offline use; the cards ask again, as they key on
            // `revision`, and it's corrected then.
            if stored.libraryIDs != oldValue.libraryIDs { libraryMembership = [:] }
            if let data = try? JSONEncoder().encode(stored) {
                defaults.set(data, forKey: Self.key)
            }
        }
    }

    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "webShowSettings"

    /// Whether a show is in any marked library, by the show's ID, so each is only looked up once. Cleared when the marked
    /// libraries change.
    private var libraryMembership: [String: Bool] = [:]

    /// What the server's tags said of a show, by its ID, for screens that only know a show by its ID (an episode's).
    /// Only for a while, so a tag added or removed on the server is picked up later, not at the next launch. (A show's own
    /// page reads its tags afresh.)
    @ObservationIgnored private var taggedEntries: [String: (isTagged: Bool, date: Date)] = [:]

    private static let taggedLifetime: TimeInterval = 15 * 60

    private var taggedShows: TaggedLookup { TaggedLookup(entries: taggedEntries) }

    private func recordTagged(_ isTagged: Bool, seriesID: String) {
        taggedEntries[seriesID] = (isTagged, .now)
    }

    /// Reads ``taggedEntries``, leaving out what's too old to trust.
    private struct TaggedLookup {
        let entries: [String: (isTagged: Bool, date: Date)]

        subscript(seriesID: String) -> Bool? {
            guard let entry = entries[seriesID], -entry.date.timeIntervalSinceNow < WebShowSettings.taggedLifetime else { return nil }
            return entry.isTagged
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        stored = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) } ?? Stored()
        webSeriesIDs = Set(defaults.stringArray(forKey: Self.discoveredKey) ?? [])
    }

    private static let discoveredKey = "webShowSettings.discovered"

    /// Goes up whenever a mark changes, so a screen can ask again.
    private(set) var revision = 0

    /// The shows that have been found to be web shows, whether by their tag on the server or by being in a marked library.
    /// Cards read it to hide an episode's numbers. It's kept on the device, so downloads and offline screens know too, and
    /// is corrected each time a show is looked up again. Not the user's own marks, which are in `stored`.
    private(set) var webSeriesIDs: Set<String> = [] {
        didSet {
            guard webSeriesIDs != oldValue else { return }
            defaults.set(webSeriesIDs.sorted(), forKey: Self.discoveredKey)
        }
    }

    /// Lookups under way, by show and ``revision``, so a shelf of episodes of one show asks once, and a lookup started before
    /// the marks changed isn't joined after.
    @ObservationIgnored private var lookups: [String: Task<Bool?, Never>] = [:]

    /// Shows whose tags are to be asked for in the next request, and that request, so a screen of many shows asks once.
    @ObservationIgnored private var queuedTagIDs: Set<String> = []
    @ObservationIgnored private var tagBatch: Task<Void, Never>?

    /// Shows whose library is to be asked for in the next requests, and those requests, so a screen of many shows asks once
    /// for each marked library.
    @ObservationIgnored private var queuedMembershipIDs: Set<String> = []
    @ObservationIgnored private var membershipBatch: Task<[String: Bool]?, Never>?

    // MARK: Display

    /// Whether an episode is of a web show, as far as is known. Reading it makes a view update once the show is found out.
    func hidesNumbers(of item: MediaItem) -> Bool {
        guard item.kind == .episode, let seriesID = item.seriesID else { return false }
        return stored.showIDs.contains(seriesID) || webSeriesIDs.contains(seriesID)
    }

    /// The episode as a card should show it: a web show's with no season or episode number, so every line built from them
    /// (its caption, its status line) leaves them out and has the date instead. Anything else is as it is. For display
    /// only; to play or open an item, use the item itself.
    func displayed(_ item: MediaItem) -> MediaItem {
        guard hidesNumbers(of: item) else { return item }
        var shown = item
        shown.seasonNumber = nil
        shown.episodeNumber = nil
        return shown
    }

    /// "Show name · Jan 5, 2001" for a web show's episode, in place of "Show name · S1E3". Anything else's usual subtitle.
    func subtitle(for item: MediaItem) -> String? {
        guard hidesNumbers(of: item) else { return item.subtitle }
        let parts = [item.seriesTitle, item.publishedDateText].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Finds out whether an episode's show is a web show, so cards showing it can hide its numbers. Cheap to ask again.
    func resolve(_ item: MediaItem, service: any MediaService) async {
        guard item.kind == .episode, let seriesID = item.seriesID else { return }
        _ = await isWebShow(seriesID: seriesID, service: service)
    }

    // MARK: Order

    /// Whether a web show's seasons and videos are listed oldest first. Off, they're newest first, as on YouTube.
    var oldestFirst: Bool {
        get { stored.oldestFirst ?? false }
        set { stored.oldestFirst = newValue ? true : nil }
    }

    // MARK: Marks

    /// Whether the user marked this show on this device. A show tagged on the server is a web show whether or not it is.
    func isMarked(showID: String) -> Bool { stored.showIDs.contains(showID) }

    func setMarked(_ isMarked: Bool, showID: String) {
        if isMarked {
            stored.showIDs.insert(showID)
        } else {
            stored.showIDs.remove(showID)
            webSeriesIDs.remove(showID)
        }
    }

    /// Whether the user marked this library, which makes every show in it a web show.
    func isMarked(libraryID: String) -> Bool { stored.libraryIDs.contains(libraryID) }

    func setMarked(_ isMarked: Bool, libraryID: String) {
        if isMarked { stored.libraryIDs.insert(libraryID) } else { stored.libraryIDs.remove(libraryID) }
    }

    /// Whether a show is known to be in a marked library, which makes it a web show whatever its own mark says.
    func isInMarkedLibrary(showID: String) -> Bool { libraryMembership[showID] == true }

    /// A web show's seasons (usually one for each year) in the order the user chose, newest first unless set otherwise.
    /// Specials (season 0) stay last either way.
    func ordered(_ seasons: [MediaItem]) -> [MediaItem] {
        let newestFirst = !oldestFirst
        // Specials go after every numbered season, whichever way they run.
        func rank(_ season: MediaItem) -> Int { (season.episodeNumber ?? 0) > 0 ? season.episodeNumber ?? 0 : (newestFirst ? -1 : Int.max) }
        return seasons.sorted { newestFirst ? rank($0) > rank($1) : rank($0) < rank($1) }
    }

    // MARK: Asking

    /// What's known about a show without asking the server, or nil if that takes a lookup (it might be in a marked library).
    ///
    /// - Parameters:
    ///   - seriesID: The show's ID.
    ///   - series: The show itself, if it's at hand; its tags are then read from it.
    func immediateAnswer(seriesID: String, series: MediaItem? = nil) -> Bool? {
        // A copy with no tag list at all (a download, saved before tags were kept) says nothing either way.
        if let series, series.tags != nil { recordTagged(series.hasWebShowTag, seriesID: seriesID) }
        if stored.showIDs.contains(seriesID) || taggedShows[seriesID] == true { return true }
        if let known = libraryMembership[seriesID], known { return true }
        guard taggedShows[seriesID] != nil else { return nil }
        if stored.libraryIDs.isEmpty { return false }
        return libraryMembership[seriesID]
    }

    /// Whether a show is a web show, asking the server for what it needs: the show's tags if only its ID is known, and
    /// which library it's in if any library is marked. Anything the server can't say counts as no.
    func isWebShow(seriesID: String, series: MediaItem? = nil, service: any MediaService) async -> Bool {
        let answer: Bool
        let key = "\(revision)|\(seriesID)"
        if let immediate = immediateAnswer(seriesID: seriesID, series: series) {
            answer = immediate
        } else if let running = lookups[key] {
            let found = await running.value
            answer = found ?? webSeriesIDs.contains(seriesID)
            guard found != nil else { return answer }
        } else {
            let lookup = Task { await self.lookUp(seriesID: seriesID, service: service) }
            lookups[key] = lookup
            let found = await lookup.value
            lookups[key] = nil
            // The server couldn't say (offline, say): what was found before stands.
            answer = found ?? webSeriesIDs.contains(seriesID)
            guard found != nil else { return answer }
        }
        // Remembered for the cards, which have only an episode and so only its show's ID, and for when there's no server.
        if answer {
            webSeriesIDs.insert(seriesID)
        } else if webSeriesIDs.contains(seriesID) {
            webSeriesIDs.remove(seriesID)
        }
        return answer
    }

    /// The part of ``isWebShow(seriesID:series:service:)`` that asks the server. Nil if the server couldn't say.
    private func lookUp(seriesID: String, service: any MediaService) async -> Bool? {
        if taggedShows[seriesID] == nil {
            // Without the tag list (a downloaded copy, answering because the server can't) there's no answer.
            await fetchTags(including: seriesID, service: service)
            guard let isTagged = taggedShows[seriesID] else { return nil }
            if isTagged { return true }
        }

        // Read again, as `stored` can have changed while the server answered.
        let libraryIDs = stored.libraryIDs
        let startRevision = revision
        guard !libraryIDs.isEmpty else { return false }
        // Asked along with every other show asked about at about the same time.
        let answers = await fetchMembership(including: seriesID, service: service)
        // The marks changed while the server answered, so this says nothing about the new ones. And a library that
        // couldn't be asked might hold the show, so no answer is no answer.
        guard revision == startRevision, let answer = answers?[seriesID] else { return nil }
        libraryMembership[seriesID] = answer
        return answer
    }

    /// Asks the server which of the shows asked about at about the same time are in the marked libraries, in one request for
    /// each library. A show is missing from the answer if a library that might hold it couldn't be asked; the whole answer
    /// is nil if the marks changed meanwhile.
    private func fetchMembership(including seriesID: String, service: any MediaService) async -> [String: Bool]? {
        queuedMembershipIDs.insert(seriesID)
        if membershipBatch == nil {
            membershipBatch = Task {
                // A moment for the other cards on screen to ask too.
                try? await Task.sleep(for: .milliseconds(50))
                let ids = queuedMembershipIDs.sorted()
                queuedMembershipIDs = []
                membershipBatch = nil
                let libraryIDs = stored.libraryIDs.sorted()
                let startRevision = revision
                var found: Set<String> = []
                var couldAsk = true
                for libraryID in libraryIDs {
                    do {
                        found.formUnion(try await service.itemIDs(ids, inLibrary: libraryID))
                    } catch {
                        couldAsk = false
                    }
                }
                guard revision == startRevision else { return nil }
                var answers: [String: Bool] = [:]
                for id in ids {
                    if found.contains(id) {
                        answers[id] = true
                    } else if couldAsk {
                        answers[id] = false
                    }
                }
                return answers
            }
        }
        return await membershipBatch?.value
    }

    /// Asks the server for a show's tags, along with those of every other show asked about at about the same time.
    private func fetchTags(including seriesID: String, service: any MediaService) async {
        queuedTagIDs.insert(seriesID)
        if tagBatch == nil {
            tagBatch = Task {
                // A moment for the other cards on screen to ask too.
                try? await Task.sleep(for: .milliseconds(50))
                let ids = queuedTagIDs.sorted()
                queuedTagIDs = []
                tagBatch = nil
                guard let shows = try? await service.items(withIDs: ids) else { return }
                // A copy with no tag list (a download) says nothing either way.
                for show in shows where show.tags != nil {
                    recordTagged(show.hasWebShowTag, seriesID: show.id)
                }
            }
        }
        await tagBatch?.value
    }

    /// Whether the server's tag makes a show a web show, as far as is known. Nil if it hasn't been looked up.
    func isTagged(seriesID: String) -> Bool? { taggedShows[seriesID] }
}
