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
    @ObservationIgnored private var libraryMembership: [String: Bool] = [:]

    /// What the server's tags said of a show, by its ID, for screens that only know a show by its ID (an episode's).
    /// Only for a minute, so a tag added or removed on the server is picked up soon after, not at the next launch.
    @ObservationIgnored private var taggedEntries: [String: (isTagged: Bool, date: Date)] = [:]

    private static let taggedLifetime: TimeInterval = 60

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
        Self.current = self
    }

    private static let discoveredKey = "webShowSettings.discovered"

    /// The settings the app is using, for places that build text outside a view and so can't read the environment: a peek,
    /// a VoiceOver label, the player's title, Now Playing. The most recent one made, which in the app is the only one.
    private(set) static weak var current: WebShowSettings?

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

    /// Lookups under way, by show, so a shelf of episodes of one show asks once.
    @ObservationIgnored private var lookups: [String: Task<Bool?, Never>] = [:]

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
        if isMarked { stored.showIDs.insert(showID) } else { stored.showIDs.remove(showID) }
    }

    /// Whether the user marked this library, which makes every show in it a web show.
    func isMarked(libraryID: String) -> Bool { stored.libraryIDs.contains(libraryID) }

    func setMarked(_ isMarked: Bool, libraryID: String) {
        if isMarked { stored.libraryIDs.insert(libraryID) } else { stored.libraryIDs.remove(libraryID) }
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
        if let immediate = immediateAnswer(seriesID: seriesID, series: series) {
            answer = immediate
        } else if let running = lookups[seriesID] {
            let found = await running.value
            answer = found ?? webSeriesIDs.contains(seriesID)
            guard found != nil else { return answer }
        } else {
            let lookup = Task { await self.lookUp(seriesID: seriesID, service: service) }
            lookups[seriesID] = lookup
            let found = await lookup.value
            lookups[seriesID] = nil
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
            guard let fetched = try? await service.items(withIDs: [seriesID]).first, fetched.tags != nil else { return nil }
            recordTagged(fetched.hasWebShowTag, seriesID: seriesID)
            if fetched.hasWebShowTag { return true }
        }

        // Read again, as `stored` can have changed while the server answered.
        let libraryIDs = stored.libraryIDs
        guard !libraryIDs.isEmpty else { return false }
        var couldAsk = true
        for libraryID in libraryIDs.sorted() {
            do {
                if try await service.isItem(seriesID, inLibrary: libraryID) {
                    libraryMembership[seriesID] = true
                    return true
                }
            } catch {
                couldAsk = false
            }
        }
        // A library that couldn't be asked might hold it, so that isn't an answer.
        guard couldAsk else { return nil }
        libraryMembership[seriesID] = false
        return false
    }

    /// Whether the server's tag makes a show a web show, as far as is known. Nil if it hasn't been looked up.
    func isTagged(seriesID: String) -> Bool? { taggedShows[seriesID] }
}
