// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

#if os(iOS)
import SwiftUI

/// Moves the subtitles earlier or later, for a file whose subtitles don't line up with the speech. The picture and
/// subtitles stay visible behind it, so the change can be judged as it's made.
struct SubtitleTimingPanel: View {
    let session: PlaybackSession
    let touch: () -> Void
    let done: () -> Void

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Subtitle Timing")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(Self.offsetText(session.subtitleOffset))
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .contentTransition(.numericText())
            }

            HStack(spacing: 12) {
                nudge("minus", label: "Show Earlier", by: -0.1)
                Slider(
                    value: Binding(get: { session.subtitleOffset }, set: { session.setSubtitleOffset($0); touch() }),
                    in: -10...10,
                    step: 0.1
                )
                .tint(.white)
                .accessibilityLabel("Subtitle timing")
                .accessibilityValue(Self.offsetText(session.subtitleOffset))
                nudge("plus", label: "Show Later", by: 0.1)
            }

            HStack {
                Button("Reset") { session.resetSubtitleOffset(); touch() }
                    .foregroundStyle(.red)
                    .disabled(session.subtitleOffset == 0)
                    .frame(minHeight: 44)
                Spacer()
                Button("Done", action: done)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .frame(minHeight: 44)
            }
            .font(.subheadline)
        }
        .padding(16)
        .background(.black.opacity(contrast == .increased ? 0.6 : 0.3), in: .rect(cornerRadius: 24))
        .glassEffect(.clear, in: .rect(cornerRadius: 24))
    }

    private func nudge(_ systemImage: String, label: LocalizedStringKey, by seconds: TimeInterval) -> some View {
        Button {
            session.adjustSubtitleOffset(by: seconds)
            touch()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(label)
    }

    /// "+1.5 s", "−0.25 s" or "0 s".
    private static func offsetText(_ offset: TimeInterval) -> String { SubtitleOffset.text(offset) }
}

/// The episode that follows, offered near the end of one (when Jellyfin's web app offers it; see ``UpNextTiming``): its
/// still, number and title, and a countdown to the end of this one, when the next starts. Autoplay can be cancelled from
/// it, and tapping it plays the episode at once; nothing else moves on before the end. Reads the position itself, so the
/// rest of the controls aren't rebuilt as it moves.
struct NextEpisodeOverlay: View {
    let session: PlaybackSession
    let model: PlayerControlsModel
    let play: (MediaItem) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Whether the card is on screen: an episode with a successor, from the credits to the end.
    static func isShowing(session: PlaybackSession, model: PlayerControlsModel) -> Bool {
        guard session.nextEpisode != nil, !session.autoPlayCancelled else { return false }
        return UpNextTiming.isShowing(
            position: model.currentTime, duration: model.duration, segments: session.segments, wasShowing: session.isShowingUpNext
        )
    }

    var body: some View {
        let isShowing = Self.isShowing(session: session, model: model)
        Group {
            if let next = session.nextEpisode, isShowing {
                NextEpisodeCard(session: session, model: model, next: next, play: play)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
            }
        }
        // Remembered, since once up, the card stays to the end, even in the last seconds where it wouldn't come up.
        .onChange(of: isShowing, initial: true) { _, isShowing in
            if session.isShowingUpNext != isShowing { session.isShowingUpNext = isShowing }
        }
    }
}

/// The card itself, while it's on screen. Its countdown is the time left in this episode, as in Jellyfin's web app: the next
/// one starts when this one ends (see `PlayerView`), not before.
private struct NextEpisodeCard: View {
    let session: PlaybackSession
    let model: PlayerControlsModel
    let next: MediaItem
    let play: (MediaItem) -> Void

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var cardWidth: CGFloat = 320

    var body: some View {
        let appearance = UpNextTiming.appearance(duration: model.duration, segments: session.segments) ?? model.currentTime
        let remaining = max(0, model.duration - model.currentTime)
        card(remaining: remaining, total: max(1, model.duration - appearance))
            .onAppear {
                AccessibilityNotification.Announcement(String(localized: "Up next: \(next.title)")).post()
            }
    }

    private func card(remaining: TimeInterval, total: TimeInterval) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { play(next) } label: {
                // The title goes under the picture at accessibility sizes, where beside it there'd be a few letters.
                (dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))) {
                    CachedAsyncImage(url: next.thumbnailURL ?? next.backdropURL) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            Color.white.opacity(0.1)
                        }
                    }
                    .frame(width: 128, height: 72)
                    .clipShape(.rect(cornerRadius: 10))

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Up Next")
                            .font(.caption.weight(.semibold))
                            .secondaryPlayerText()
                        if let line = Self.numberLine(for: next, webShows: session.webShows) {
                            Text(line)
                                .font(.caption)
                                .secondaryPlayerText()
                        }
                        Text(next.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                    }
                    .multilineTextAlignment(.leading)
                    // Room for the close button in the corner.
                    .padding(.trailing, 24)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Up next: \(Self.numberLine(for: next, webShows: session.webShows) ?? ""), \(next.title)")
            .accessibilityHint("Plays the episode")
            .accessibilityAddTraits(.isButton)

            // Side by side, or stacked when the text is too big for them to fit.
            ViewThatFits {
                HStack {
                    playButton
                    Spacer()
                    countdownText(remaining)
                }
                VStack(alignment: .leading, spacing: 8) {
                    playButton
                    countdownText(remaining)
                }
            }

            // The countdown, running out left to right the way the video does. The text above says it for
            // VoiceOver.
            ProgressView(value: total - min(remaining, total), total: total)
                .tint(.white)
                .accessibilityHidden(true)
        }
        .padding(14)
        .frame(maxWidth: cardWidth)
        // A light scrim, since the glass is clear and the text is white over whatever the picture is showing.
        .background(.black.opacity(contrast == .increased ? 0.6 : 0.3), in: .rect(cornerRadius: 24))
        .glassEffect(.clear, in: .rect(cornerRadius: 24))
        .overlay(alignment: .topTrailing) {
            // Turns autoplay off and puts the card away. A 44-point target around the 28-point circle.
            Button {
                session.autoPlayCancelled = true
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 28, height: 28)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding([.top, .trailing], 2)
            .accessibilityLabel("Cancel Autoplay")
        }
        .accessibilityElement(children: .contain)
    }

    private var playButton: some View {
        Button { play(next) } label: {
            Label("Play", systemImage: "play.fill")
                .font(.headline)
                // Dark on white, like the Skip button and the show page's Play button.
                .foregroundStyle(.black)
        }
        .buttonStyle(.glassProminent)
        .tint(.white)
        .controlSize(.regular)
    }

    private func countdownText(_ remaining: TimeInterval) -> some View {
        Text("Playing in \(Int(remaining.rounded(.up)))")
            .font(.subheadline.monospacedDigit().weight(.semibold))
            .foregroundStyle(.white.opacity(0.9))
            .contentTransition(.numericText())
            // The number changes every second; VoiceOver reads it when asked, not on each change.
            .accessibilityAddTraits(.updatesFrequently)
    }

    /// "Season 2, Episode 4", or what's known of it.
    private static func numberLine(for item: MediaItem, webShows: WebShowSettings?) -> String? {
        // A web show's video has the day it was published instead.
        if webShows?.hidesNumbers(of: item) == true { return item.publishedDateText }
        return switch (item.seasonNumber, item.episodeNumber) {
        case let (season?, episode?): String(localized: "Season \(season), Episode \(episode)")
        case let (nil, episode?): String(localized: "Episode \(episode)")
        default: nil
        }
    }
}

/// "Skip Intro", "Skip Credits" and so on, while the picture is in a stretch the server has marked. Reads the
/// position itself, so the rest of the controls aren't rebuilt as it moves.
struct SkipSegmentButton: View {
    let session: PlaybackSession
    let model: PlayerControlsModel

    var body: some View {
        if let segment = session.segment(at: model.currentTime), !NextEpisodeOverlay.isShowing(session: session, model: model) {
            Button {
                model.seek(to: segment.end)
            } label: {
                Label(segment.kind.skipActionTitle, systemImage: "forward.end.fill")
                    .font(.headline)
                    // It floats over the picture and controls, so it stops growing before it covers them.
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    // Dark on white, like the show page's Play button.
                    .foregroundStyle(.black)
            }
            .buttonStyle(.glassProminent)
            .tint(.white)
            .controlSize(.large)
            .transition(.opacity)
        }
    }
}
#endif
