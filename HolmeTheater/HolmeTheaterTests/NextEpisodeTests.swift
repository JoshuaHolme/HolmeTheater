// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import HolmeTheater

/// What plays after an episode, from the episodes of its season (`PlaybackSession.episode(after:in:)`).
struct NextEpisodeTests {
    private let one = Sample.episode(id: "e1", episodeNumber: 1)
    private let two = Sample.episode(id: "e2", episodeNumber: 2)
    private let three = Sample.episode(id: "e3", episodeNumber: 3)

    @Test func theNextInTheListFollows() {
        #expect(PlaybackSession.episode(after: one, in: [one, two, three])?.id == "e2")
        #expect(PlaybackSession.episode(after: two, in: [one, two, three])?.id == "e3")
    }

    @Test func theLastHasNothingAfterIt() {
        #expect(PlaybackSession.episode(after: three, in: [one, two, three]) == nil)
    }

    @Test func anEpisodeNotInTheListHasNothingAfterIt() {
        #expect(PlaybackSession.episode(after: three, in: [one, two]) == nil)
    }

    @Test func whatIsntAnEpisodeIsSkipped() {
        // A season's children can include extras or other videos between episodes.
        let extra = Sample.movie(id: "x")
        #expect(PlaybackSession.episode(after: one, in: [one, extra, two])?.id == "e2")
        #expect(PlaybackSession.episode(after: one, in: [one, extra]) == nil)
    }
}
