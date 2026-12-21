// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI

/// A web show's videos in a season, newest first, in place of the shelf of episodes a usual show has. Like the YouTube app: on
/// Apple TV a grid with the newest at the top left, getting older along each row and down; on iPhone and iPad a vertical
/// list of large thumbnails, in two or three columns where the screen is wide enough. Each shows its title and the day it was
/// published, never a season or episode number.
///
/// A web show's season can have hundreds of videos, so they load a page at a time as the page scrolls.
struct WebEpisodesSection: View {
    /// The season whose videos are shown (the show itself works too, for every season's together).
    let series: MediaItem

    /// Changing this fetches what's shown again, e.g. after playback, keeping the place in the list.
    var reloadID = 0

    /// How a video is opened and played. Selecting one plays it.
    let navigation: ItemNavigation

    /// The menu for each video, or nil for none.
    let actions: (MediaItem) -> ItemRowActions?

    @Environment(AppModel.self) private var appModel

    @State private var episodes: [MediaItem] = []

    /// How many videos the server has been asked for so far; the offset of the next page.
    @State private var nextOffset = 0
    @State private var hasMore = true
    @State private var isLoading = false
    @State private var errorMessage: String?

    /// Set when a refresh was asked for while a page was loading; it runs once the page is in.
    @State private var needsRefresh = false

    /// Bumped when the order changes, so a page that was loading in the old order is thrown away.
    @State private var generation = 0

    /// How wide the section is, which decides how many columns it has on iOS.
    @State private var width: CGFloat = 0

    private static let pageSize = 24

    private var columns: [GridItem] {
        #if os(tvOS)
        // About four across, as the YouTube app has them.
        [GridItem(.adaptive(minimum: Layout.wideCardWidth + 80), spacing: Layout.cardSpacing, alignment: .top)]
        #else
        Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: Self.columnCount(forWidth: width, isLandscapePhone: verticalSizeClass == .compact))
        #endif
    }

    #if !os(tvOS)
    /// Compact on a phone held sideways, including the iPhone Duo's outside screen.
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    #endif

    /// One column on a phone upright, two on a phone sideways (the Duo's outside screen) or where the screen is about as wide
    /// as a folded-open Duo upright (or an iPad upright), and three from there, as in landscape on the open Duo, and more
    /// still on a big iPad.
    static func columnCount(forWidth width: CGFloat, isLandscapePhone: Bool = false) -> Int {
        let count = switch width {
        case ..<600: 1
        case ..<820: 2
        default: max(3, Int(width / 380))
        }
        return isLandscapePhone ? max(2, count) : count
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: Layout.shelfHeadingGap) {
            HStack(alignment: .firstTextBaseline) {
                Text(headingTitle)
                    .font(Layout.shelfHeadingFont)
                    #if os(tvOS)
                    .foregroundStyle(.secondary)
                    #endif
                    .accessibilityAddTraits(.isHeader)

                Spacer(minLength: 16)

                sortMenu
            }
            .padding(.horizontal, Layout.contentInset)
            .tvFocusSection()

            LazyVGrid(columns: columns, alignment: .leading, spacing: rowSpacing) {
                ForEach(episodes) { episode in
                    card(for: episode)
                }
            }
            .padding(.horizontal, Layout.contentInset)
            .tvFocusSection()

            footer
                .padding(.horizontal, Layout.contentInset)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: series.id) { reset() }
        .onChange(of: oldestFirst) { reset() }
        .onChange(of: reloadID) { Task { await refresh() } }
    }

    private var oldestFirst: Bool { appModel.webShows.oldestFirst }

    /// Chooses whether the newest or the oldest video comes first. The choice is kept for every web show.
    private var sortMenu: some View {
        Menu {
            Picker("Sort", selection: Binding(
                get: { appModel.webShows.oldestFirst },
                set: { appModel.webShows.oldestFirst = $0 }
            )) {
                Text("Newest First").tag(false)
                Text("Oldest First").tag(true)
            }
        } label: {
            Label(oldestFirst ? "Oldest First" : "Newest First", systemImage: "arrow.up.arrow.down")
                #if !os(tvOS)
                .font(.subheadline.weight(.semibold))
                #endif
        }
        #if !os(tvOS)
        // A glass capsule, like the app's other buttons that sit over artwork: it picks up whatever is behind it, so it
        // reads over a light page, a dark one or a blurred poster alike.
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .tint(.primary)
        #endif
        .accessibilityLabel("Sort")
        .accessibilityValue(oldestFirst ? "Oldest First" : "Newest First")
    }

    /// The space between one row of videos and the next.
    private var rowSpacing: CGFloat {
        #if os(tvOS)
        Layout.cardSpacing
        #else
        16
        #endif
    }

    private var headingTitle: String {
        if let count = series.episodeCount, count > 0 {
            return count == 1 ? String(localized: "1 Video") : String(localized: "\(count) Videos")
        }
        return String(localized: "Videos")
    }

    // MARK: Cards

    @ViewBuilder
    private func card(for episode: MediaItem) -> some View {
        let actions = actions(episode)
        #if os(tvOS)
        Button { navigation.tap(episode) } label: {
            WebEpisodeCard(item: episode, actions: actions)
        }
        .cardLinkStyle()
        .contextMenu { ItemActionButtons(entries: actions?.menuEntries(for: episode) ?? []) }
        .accessibilityLabel(episode.webAccessibilityDescription)
        #else
        WebEpisodeCard(item: episode, actions: actions, peek: WatchActions.peekSpec(for: episode, actions: actions, navigation: navigation, webShows: appModel.webShows))
        #endif
    }

    // MARK: Loading

    /// The error and Retry button if a page failed, or else a spinner that loads the next page when it scrolls into view,
    /// which also loads the first. Keyed on the count, so it asks again if a page doesn't fill the screen.
    @ViewBuilder
    private var footer: some View {
        if let errorMessage {
            VStack {
                Text(errorMessage)
                    .foregroundStyle(.red)
                Button("Retry") { Task { await loadMore() } }
            }
            .frame(maxWidth: .infinity)
        } else if hasMore {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical)
                .accessibilityLabel("Loading")
                .task(id: episodes.count) { await loadMore() }
        }
    }

    /// Forgets what's loaded, for a different season.
    private func reset() {
        generation += 1
        episodes = []
        nextOffset = 0
        hasMore = true
        errorMessage = nil
    }

    /// Fetches the next page and adds it. Does nothing if one is already loading or there are no more.
    private func loadMore() async {
        guard hasMore, !isLoading else { return }
        isLoading = true
        errorMessage = nil
        let startedIn = generation
        await appendNextPage(generation: startedIn)
        isLoading = false

        // The order changed meanwhile, and the page was dropped: the new order's first page is still to load.
        if startedIn != generation {
            Task { await loadMore() }
        }

        if needsRefresh {
            // Unstructured: this task is the footer's, which is cancelled if the footer scrolls away.
            Task { await refresh() }
        }
    }

    private func appendNextPage(generation startedIn: Int) async {
        do {
            let page = try await appModel.service.episodes(of: series, offset: nextOffset, limit: Self.pageSize, newestFirst: !oldestFirst)
            // Scrolled away, or the screen closed, while loading; the footer will ask again. Or the order changed.
            guard !Task.isCancelled, startedIn == generation else { return }

            // Videos added on the server mid-scroll can shift the pages, so skip any already shown.
            let known = Set(episodes.map(\.id))
            episodes += page.filter { !known.contains($0.id) }
            nextOffset += page.count

            // The next thumbnails are fetched now, so they're there when scrolled to.
            ImageCache.shared.prefetch(page.compactMap(\.gridArtworkURL))
            hasMore = page.count >= Self.pageSize
        } catch {
            guard !Task.isCancelled, startedIn == generation else { return }
            errorMessage = error.localizedDescription
        }
    }

    /// Fetches everything loaded so far again, a page at a time, and swaps it in, so the watch state is current after
    /// playback without the list jumping back to the top. If a page is loading, it waits for it. If the request fails, the
    /// list stays as it is; it's only out of date.
    private func refresh() async {
        guard !isLoading else {
            needsRefresh = true
            return
        }
        needsRefresh = false
        isLoading = true

        let limit = max(nextOffset, Self.pageSize)
        let startedIn = generation
        // In pages, as a long list would otherwise be one very large request.
        var fresh: [MediaItem]? = []
        do {
            while let loaded = fresh?.count, loaded < limit {
                let page = try await appModel.service.episodes(of: series, offset: loaded, limit: min(Self.pageSize, limit - loaded), newestFirst: !oldestFirst)
                fresh?.append(contentsOf: page)
                if page.isEmpty { break }
            }
        } catch {
            fresh = nil
        }
        isLoading = false

        // Reset meanwhile: the footer's load was turned away while this ran, so the first page is still to load.
        guard startedIn == generation else {
            Task { await loadMore() }
            return
        }
        guard let fresh else { return }
        episodes = fresh
        nextOffset = fresh.count
        hasMore = fresh.count >= limit
        errorMessage = nil
    }
}

/// One video of a web show: its thumbnail, with how long it is and how far through it you are, and under that its title and
/// the day it was published.
private struct WebEpisodeCard: View {
    let item: MediaItem
    var actions: ItemRowActions?

    /// If given, the card peeks and pops when long-pressed. See `peekAndPop(_:passthrough:isAccessibilityElement:)`.
    var peek: PeekAndPopSpec?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.captionGap) {
            ArtworkView(url: item.gridArtworkURL, aspectRatio: 16.0 / 9.0)
                .overlay(alignment: .bottomTrailing) { durationLabel }
                .overlay(alignment: .bottom) { progressBar }
                .overlay(alignment: .topTrailing) {
                    if item.showsWatchedBadge {
                        WatchedBadge()
                    }
                }
                .overlay(alignment: .topLeading) { DownloadedBadge(item: item) }
                .focusHighlight()
                .peekAndPop(peek)

            HStack(alignment: .top, spacing: 4) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 4 : 2)
                        .multilineTextAlignment(.leading)
                    if let published = item.publishedDateText {
                        Text(published)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 0)

                #if !os(tvOS)
                if let actions {
                    ItemActionsMenu(item: item, actions: actions)
                }
                #endif
            }
            // On tvOS every card in a row is as tall as a two-line title, so the rows line up.
            .frame(minHeight: Self.captionMinHeight, alignment: .top)
            .peekAndPop(peek, passthrough: actions == nil ? .none : .trailingEdge(ItemActionsMenu.reservedWidth), isAccessibilityElement: false)
        }
        .contentShape(Rectangle())
    }

    /// Room for a two-line title and a date, so cards in a row line up.
    private static var captionMinHeight: CGFloat? {
        #if os(tvOS)
        110
        #else
        // A list of one column has nothing to line up with, and a title of one line shouldn't leave a gap.
        nil
        #endif
    }

    /// How long the video is, in the corner of its thumbnail.
    @ViewBuilder
    private var durationLabel: some View {
        if let runtime = item.runtime, runtime > 0 {
            Text(TimeCode.clock(runtime))
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                // It sits on a thumbnail that doesn't grow with the text.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4))
                // Above the progress bar, which runs along the bottom edge.
                .padding(.horizontal, 8)
                .padding(.bottom, item.playedFraction == nil ? 8 : 14)
                .accessibilityHidden(true)
        }
    }

    /// How far through the video you are, along the bottom of its thumbnail.
    @ViewBuilder
    private var progressBar: some View {
        if let fraction = item.playedFraction {
            Capsule()
                .fill(.white.opacity(0.35))
                .frame(height: 4)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(.tint)
                            .frame(width: proxy.size.width * min(max(fraction, 0), 1))
                    }
                }
                .artworkOverlayEdge()
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
                .accessibilityHidden(true)
        }
    }
}

extension MediaItem {
    /// What VoiceOver reads for a web video: its title and the day it was published, then how much has been watched.
    var webAccessibilityDescription: String {
        var parts = [title, publishedDateText].compactMap { $0 }
        if showsWatchedBadge {
            parts.append(String(localized: "Watched"))
        } else if let playedFraction {
            let percent = playedFraction.formatted(.percent.precision(.fractionLength(0)))
            parts.append(String(localized: "\(percent) watched"))
        }
        return parts.joined(separator: ", ")
    }
}
