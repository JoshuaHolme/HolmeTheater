// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Synchronization
import Testing
@testable import HolmeTheater

@MainActor
struct PlaybackSettingsTests {
    /// Settings kept in a store of their own, empty to start, so tests don't see each other's or the app's.
    private func freshDefaults() -> UserDefaults {
        let name = "PlaybackSettingsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func autoPlayIsOnUntilTurnedOffAndStaysOff() {
        let defaults = freshDefaults()
        #expect(PlaybackSettings(defaults: defaults).autoPlaysNext)

        PlaybackSettings(defaults: defaults).autoPlaysNext = false
        #expect(!PlaybackSettings(defaults: defaults).autoPlaysNext)
    }

    @Test func offsetsAreKeptPerAccount() {
        let defaults = freshDefaults()
        let settings = PlaybackSettings(defaults: defaults)
        settings.scope = "alice"
        settings.setSubtitleOffset(1.5, for: "movie")

        settings.scope = "bob"
        #expect(settings.subtitleOffset(for: "movie") == 0)
        settings.setSubtitleOffset(-2, for: "movie")

        // Read back by a new instance, as after a relaunch.
        let reopened = PlaybackSettings(defaults: defaults)
        reopened.scope = "alice"
        #expect(reopened.subtitleOffset(for: "movie") == 1.5)
        reopened.scope = "bob"
        #expect(reopened.subtitleOffset(for: "movie") == -2)
    }

    @Test func settingZeroForgetsAnOffset() {
        let defaults = freshDefaults()
        let settings = PlaybackSettings(defaults: defaults)
        settings.scope = "alice"
        settings.setSubtitleOffset(3, for: "movie")
        settings.setSubtitleOffset(0, for: "movie")
        #expect(settings.subtitleOffset(for: "movie") == 0)
        // Nothing left, so nothing kept.
        #expect(defaults.data(forKey: "subtitleOffsets") == nil)
    }

    @Test func removingOffsetsOnlyRemovesTheAccountsOwn() {
        let defaults = freshDefaults()
        let settings = PlaybackSettings(defaults: defaults)
        settings.scope = "alice"
        settings.setSubtitleOffset(1, for: "movie")
        settings.scope = "bob"
        settings.setSubtitleOffset(2, for: "movie")

        settings.removeSubtitleOffsets()
        #expect(settings.subtitleOffset(for: "movie") == 0)
        settings.scope = "alice"
        #expect(settings.subtitleOffset(for: "movie") == 1)
    }

    @Test func noOffsetIsKeptWithoutAnAccount() {
        let settings = PlaybackSettings(defaults: freshDefaults())
        settings.setSubtitleOffset(4, for: "movie")
        #expect(settings.subtitleOffset(for: "movie") == 0)
    }
}

struct BoundedTaskGroupTests {
    /// How many are running now, the most there have been, and which have been handled.
    private nonisolated final class Tally: Sendable {
        private let state = Mutex((running: 0, most: 0, handled: Set<Int>()))
        func start() { state.withLock { $0.running += 1; $0.most = max($0.most, $0.running) } }
        func end(_ element: Int) { state.withLock { $0.running -= 1; $0.handled.insert(element) } }
        var most: Int { state.withLock { $0.most } }
        var handled: Set<Int> { state.withLock { $0.handled } }
    }

    @Test func neverRunsMoreThanItsWidthAtOnce() async {
        let tally = Tally()
        await BoundedTaskGroup.forEach(Array(0..<30), atMost: 4) { element in
            tally.start()
            try? await Task.sleep(for: .milliseconds(10))
            tally.end(element)
        }

        #expect(tally.most <= 4)
        // Wide enough to have run some together.
        #expect(tally.most > 1)
        #expect(tally.handled == Set(0..<30))
    }
}
