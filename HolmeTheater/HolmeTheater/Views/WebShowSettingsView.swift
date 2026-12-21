// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI

/// Lets the user say which libraries and shows are web shows: videos from YouTube or a similar site, shown newest first with
/// the day each was published instead of season and episode numbers. It also says how to do the same on the server, where a
/// tag marks a show for every device.
struct WebShowSettingsView: View {
    @Environment(AppModel.self) private var appModel

    /// The TV libraries, once loaded.
    @State private var libraries: [Library]?
    @State private var failed = false

    /// What to tell the user about the server's tag.
    private static let tagExplanation = String(localized: "You can also mark a show on your server, for every device: in Jellyfin, open the show's Edit Metadata and add the tag \"web show\" to its Tags.")

    var body: some View {
        content
            .task {
                do {
                    libraries = try await appModel.service.libraries().filter { $0.kind == .tvShows && $0.role == .library }
                } catch {
                    failed = true
                }
            }
    }

    private func isMarked(_ library: Library) -> Binding<Bool> {
        Binding(
            get: { appModel.webShows.isMarked(libraryID: library.id) },
            set: { appModel.webShows.setMarked($0, libraryID: library.id) }
        )
    }

    @ViewBuilder
    private var content: some View {
        #if os(tvOS)
        tvContent
        #else
        listContent
        #endif
    }

    #if os(tvOS)
    private var tvContent: some View {
        @Bindable var webShows = appModel.webShows

        return VStack(alignment: .leading, spacing: 44) {
            TVSettingsCaption(text: "Web shows are videos from YouTube or a similar site. Their seasons and videos show the day each was published instead of season and episode numbers.")

            VStack(alignment: .leading, spacing: 14) {
                TVToggleRow(title: "Oldest First", isOn: $webShows.oldestFirst)
                TVSettingsCaption(text: "List the seasons and videos of web shows with the oldest first. Off, the newest come first.")
            }

            VStack(alignment: .leading, spacing: 16) {
                TVSettingsHeading(title: "Libraries")
                if let libraries {
                    ForEach(libraries) { library in
                        TVToggleRow(title: "\(library.name)", isOn: isMarked(library))
                    }
                    if libraries.isEmpty {
                        TVSettingsCaption(text: "No TV libraries")
                    } else {
                        TVSettingsCaption(text: "Every show in a library you turn on is a web show.")
                    }
                } else if failed {
                    TVSettingsCaption(text: "Couldn't load your libraries.")
                } else {
                    SkeletonLines(count: 2)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Loading")
                }
            }

            VStack(alignment: .leading, spacing: 14) {
                NavigationLink { WebShowPickerView() } label: {
                    TVSettingsRow(title: "Shows", showsChevron: true)
                }
                .buttonStyle(.card)
                TVSettingsCaption(text: "Choose individual shows.")
                TVSettingsCaption(text: LocalizedStringKey(Self.tagExplanation))
            }
        }
        .tvSettingsPage(title: String(localized: "Web Shows"))
    }
    #else
    private var listContent: some View {
        @Bindable var webShows = appModel.webShows

        return List {
            Section {
                Toggle("Oldest First", isOn: $webShows.oldestFirst)
            } footer: {
                Text("List the seasons and videos of web shows with the oldest first. Off, the newest come first.")
            }

            Section {
                if let libraries {
                    ForEach(libraries) { library in
                        Toggle(library.name, isOn: isMarked(library))
                    }
                    if libraries.isEmpty {
                        Text("No TV libraries")
                            .foregroundStyle(.secondary)
                    }
                } else if failed {
                    Text("Couldn't load your libraries.")
                        .foregroundStyle(.secondary)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                }
            } header: {
                Text("Libraries")
            } footer: {
                Text("Web shows are videos from YouTube or a similar site. Their seasons and videos show the day each was published instead of season and episode numbers.\n\nEvery show in a library you turn on is a web show.")
            }

            Section {
                NavigationLink("Shows") { WebShowPickerView() }
            } footer: {
                Text(Self.tagExplanation)
            }
        }
        .navigationTitle("Web Shows")
        .themeWash()
    }
    #endif
}

/// Every show in the TV libraries, each with a switch for whether it's a web show.
private struct WebShowPickerView: View {
    @Environment(AppModel.self) private var appModel

    /// The shows, by title, once loaded.
    @State private var shows: [MediaItem]?
    @State private var failed = false
    @State private var search = ""

    /// Which TV libraries each show is in, by the show's ID.
    @State private var showLibraries: [String: Set<String>] = [:]

    private var matching: [MediaItem] {
        guard let shows else { return [] }
        let query = search.trimmingCharacters(in: .whitespaces)
        return query.isEmpty ? shows : shows.filter { $0.title.localizedStandardContains(query) }
    }

    /// Whether a show's switch can't be changed here: its tag or its library already makes it a web show.
    private func isLocked(_ show: MediaItem) -> Bool {
        show.hasWebShowTag || showLibraries[show.id, default: []].contains { appModel.webShows.isMarked(libraryID: $0) }
    }

    /// The switch for a show. One that's locked is on.
    private func isWebShow(_ show: MediaItem) -> Binding<Bool> {
        Binding(
            get: { isLocked(show) || appModel.webShows.isMarked(showID: show.id) },
            set: { appModel.webShows.setMarked($0, showID: show.id) }
        )
    }

    var body: some View {
        content
            .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        #if os(tvOS)
        VStack(alignment: .leading, spacing: 16) {
            if shows != nil {
                ForEach(matching) { show in
                    TVToggleRow(title: "\(show.title)", isOn: isWebShow(show))
                        .disabled(isLocked(show))
                }
                if matching.isEmpty {
                    TVSettingsCaption(text: "No shows")
                }
                TVSettingsCaption(text: "A show tagged \"web show\" on your server stays on until you remove the tag there. A show in a library marked as web shows stays on until you turn the library off.")
            } else if failed {
                TVSettingsCaption(text: "Couldn't load your shows.")
            } else {
                SkeletonLines(count: 4)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Loading")
            }
        }
        .tvSettingsPage(title: String(localized: "Shows"))
        #else
        List {
            if shows != nil {
                Section {
                    ForEach(matching) { show in
                        Toggle(show.title, isOn: isWebShow(show))
                            .disabled(isLocked(show))
                    }
                } footer: {
                    Text("A show tagged \"web show\" on your server stays on until you remove the tag there. A show in a library marked as web shows stays on until you turn the library off.")
                }
            } else if failed {
                Text("Couldn't load your shows.")
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        }
        .searchable(text: $search)
        .overlay {
            if shows != nil, matching.isEmpty {
                ContentUnavailableView("No Shows", systemImage: "tv")
            }
        }
        .navigationTitle("Shows")
        .themeWash()
        #endif
    }

    private func load() async {
        do {
            let libraries = try await appModel.service.libraries().filter { $0.kind == .tvShows && $0.role == .library }
            var all: [MediaItem] = []
            var membership: [String: Set<String>] = [:]
            for library in libraries {
                let items = try await appModel.service.items(in: library)
                for item in items { membership[item.id, default: []].insert(library.id) }
                all += items
            }
            showLibraries = membership
            var seen = Set<String>()
            shows = all
                .filter { $0.kind == .series && seen.insert($0.id).inserted }
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        } catch {
            failed = true
        }
    }
}

#Preview {
    NavigationStack {
        WebShowSettingsView()
    }
    .environment(AppModel.preview())
}
