// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// When the "Up Next" card appears near the end of an episode. Pure, so both players share it and it can be tested.
///
/// Where the server has marked the credits, the card comes up as they start. Otherwise it comes up when Jellyfin's web app
/// shows its own: about 30 seconds before the end. Either way, the card only offers the next episode; nothing moves on until
/// this one finishes, or the viewer chooses to.
nonisolated enum UpNextTiming {
    /// Episodes shorter than this get no card unless their credits are marked.
    static let minimumRuntime: TimeInterval = 10 * 60

    /// Without marked credits, the card doesn't come up with less than this left, e.g. after skipping to the very end. It
    /// plays on to the next episode all the same.
    static let minimumRemaining: TimeInterval = 20

    /// How long before the end the card appears without marked credits, as in Jellyfin's web app: 30 seconds, 35 for an
    /// episode of 40 minutes or more, 40 for one of 50 or more.
    static func lead(forDuration duration: TimeInterval) -> TimeInterval {
        switch duration {
        case (50 * 60)...: 40
        case (40 * 60)...: 35
        default: 30
        }
    }

    /// Where the server says the credits start, if it marked them in the second half.
    static func creditsStart(in segments: [MediaSegment], duration: TimeInterval) -> TimeInterval? {
        guard let start = segments.last(where: { $0.kind == .outro })?.start,
              start > duration / 2, start < duration else { return nil }
        return start
    }

    /// When the card appears, in seconds from the start: where the credits start, if the server marked them, else
    /// ``lead(forDuration:)`` before the end. Nil if it doesn't (a short episode with no credits marked).
    static func appearance(duration: TimeInterval, segments: [MediaSegment]) -> TimeInterval? {
        guard duration > 0 else { return nil }
        if let credits = creditsStart(in: segments, duration: duration) { return credits }
        guard duration >= minimumRuntime else { return nil }
        return duration - lead(forDuration: duration)
    }

    /// Whether the card shows at `position`.
    ///
    /// - Parameter wasShowing: Whether it was showing a moment ago. Once up, it stays until the end, unless the position
    ///   moves back before where it appears. Without marked credits, it only comes up with at least ``minimumRemaining``
    ///   left.
    static func isShowing(position: TimeInterval, duration: TimeInterval, segments: [MediaSegment], wasShowing: Bool) -> Bool {
        guard let appearance = appearance(duration: duration, segments: segments),
              position >= appearance, position < duration + 1 else { return false }
        return wasShowing
            || creditsStart(in: segments, duration: duration) != nil
            || duration - position >= minimumRemaining
    }
}
