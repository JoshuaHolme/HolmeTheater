// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI

/// Server address, then a username and password or Quick Connect. Either way it connects to the address itself.
///
/// Signing in updates `AppModel.state`, which makes `ContentView` swap this screen out,
/// so nothing here navigates on success.
struct SignInView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    @State private var address = ""

    /// Servers that answered on the local network, in the order they answered.
    @State private var discovered: [DiscoveredServer] = []
    @State private var isDiscovering = false
    /// Bumped to search the network again.
    @State private var discoverySearch = 0
    /// When coming back to the app last started a search, so going back and forth doesn't search over and over.
    @State private var lastActivationSearch: ContinuousClock.Instant?
    /// The address last filled in from a found server, as opposed to typed. Picking a server isn't asking for plain
    /// HTTP, so the user is still asked before an unencrypted connection is used.
    @State private var discoveredAddress: String?

    /// The server the address was last checked against; cleared when the address changes. Connecting is part of
    /// signing in, so the user never has to do it as a step of its own.
    @State private var server: ServerInfo?
    @State private var username = ""
    @State private var password = ""

    /// The code to show while waiting for Quick Connect approval.
    @State private var quickConnectCode: String?

    /// The running Quick Connect flow; non-nil from tapping the button until it finishes or is cancelled.
    @State private var quickConnectTask: Task<Void, Never>?
    @State private var isWorking = false
    /// Whether a sign-in is under way, from pressing a sign-in button until it's done or asking about encryption.
    @State private var isSigningIn = false
    /// The connect in progress and the address it's for, so connecting again to the same address waits for it rather
    /// than starting another, which would make the first one fail.
    @State private var connecting: (address: String, task: Task<Error?, Never>)?
    @State private var errorMessage: String?

    /// The server's own look for this screen, if it has set one up. Cleared when the address changes.
    @State private var branding: ServerBranding?

    /// The server's splash screen, once it's loaded. The form only takes on the look for showing over a picture when
    /// there is one, so a splash screen that's slow or fails to load leaves the form as it normally is.
    @State private var splash: Image?

    /// How the user is signing in.
    private enum Method { case password, quickConnect }

    /// What's waiting on the user's answer to "this connection isn't encrypted", or nil when it isn't asking.
    @State private var pendingMethod: Method?

    /// Whether the user accepted an unencrypted connection to the address as it is now.
    @State private var allowsUnencrypted = false

    private var trimmedAddress: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Whether the user typed `http://` or `https://` themselves, in which case that's what's used as it is.
    private var typedScheme: Bool { SignInRules.typedScheme(trimmedAddress, discoveredAddress: discoveredAddress) }

    /// The iPhone and iPad layout: a grouped form.
    private var iosForm: some View {
            Form {
                discoveredSection

                Section {
                    TextField("Server address", text: $address)
                        #if os(iOS)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                        .textContentType(.URL)
                        .submitLabel(.next)
                        // Looks the server up now, so its branding shows before anything is typed into the form.
                        .onSubmit { connectNow() }
                } header: {
                    Text("Server")
                } footer: {
                    if let server, server.url.scheme?.lowercased() == "http" {
                        // Plain HTTP is common for home servers, but the user should know it's not encrypted.
                        // Only the icon is orange: orange text is about 2:1 on the form's background in Light Mode.
                        Label {
                            Text("This connection isn't encrypted. Your password and what you watch can be seen by others on the same network.")
                        } icon: {
                            Image(systemName: "lock.open")
                                .foregroundStyle(.orange)
                        }
                    } else {
                        Text("Type it however you like, with or without https://. Without it, a secure connection is tried first.")
                    }
                }

                // Quick Connect first: typing a username and password with the remote is slow.
                quickConnectSection
                accountSection

                if let disclaimer = branding?.loginDisclaimer {
                    Section {
                        Text(disclaimer)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }
            }
            // Pulling down searches the network again, for a server that was off or not yet allowed to be found.
            .refreshable { await discoverServers() }
    }

    /// Servers that answered on the local network, to pick instead of typing an address. Only there while searching
    /// or once something's been found, so a server elsewhere doesn't come with an empty list above it.
    @ViewBuilder
    private var discoveredSection: some View {
        if !discovered.isEmpty || isDiscovering {
            Section("Servers on This Network") {
                ForEach(discovered) { server in
                    Button { choose(server) } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(server.name)
                                    .foregroundStyle(.primary)
                                Text(server.displayAddress)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if isChosen(server) {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .accessibilityAddTraits(isChosen(server) ? .isSelected : [])
                }
                if isDiscovering && discovered.isEmpty {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Looking for servers…")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                #if os(tvOS)
                tvLayout
                #else
                iosForm
                #endif
            }
            .navigationTitle("Sign In")
            // The server's splash screen behind the form, dimmed so the form stays readable. Only once the picture
            // has loaded: until then, the form keeps its own background and look, rather than going dark over nothing.
            #if os(iOS)
            .scrollContentBackground(splash == nil ? .automatic : .hidden)
            #endif
            .background {
                if let splash {
                    // Filling, a picture is larger than the screen on one side. Laid out by itself it would take that
                    // larger size, off center and past the edges; over a view the screen's size, it's centered on the
                    // screen and the overflow is clipped.
                    Color.clear
                        .overlay {
                            splash
                                .resizable()
                                .scaledToFill()
                        }
                        .clipped()
                        .overlay(.black.opacity(0.45))
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            // Over a picture the form's text needs the light-on-dark look to stay readable.
            .environment(\.colorScheme, splash == nil ? colorScheme : .dark)
            .animation(.easeInOut, value: branding)
            .animation(.easeInOut, value: splash != nil)
            .task(id: branding?.splashscreenURL) {
                guard let url = branding?.splashscreenURL else {
                    splash = nil
                    return
                }
                let image = await ImageCache.shared.image(for: url)
                // The address changed while it loaded, so the picture belongs to the old server.
                guard !Task.isCancelled else { return }
                splash = image.map { Image(platformImage: $0) }
            }
            // Once typing stops, looks the server up, so its branding is there without pressing anything. A failure
            // isn't shown: the address may only be half typed, and signing in will report it.
            .task(id: address) {
                guard !trimmedAddress.isEmpty else { return }
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                _ = await connectIfNeeded(reportsErrors: false)
            }
            .task(id: discoverySearch) { await discoverServers() }
            // The first search runs while the system is asking for local network access, so it finds nothing until
            // that's allowed. Coming back from the question (or from Settings) tries again.
            .onChange(of: scenePhase) {
                guard scenePhase == .active, discovered.isEmpty, !isDiscovering,
                      SignInRules.searchesOnActivation(lastSearch: lastActivationSearch, now: .now) else { return }
                lastActivationSearch = .now
                discoverySearch += 1
            }
            .onChange(of: address) {
                // A different address means a different server; start over.
                server = nil
                branding = nil
                allowsUnencrypted = false
                cancelQuickConnect()
            }
            .alert("This Connection Isn't Encrypted", isPresented: Binding(
                get: { pendingMethod != nil },
                set: { if !$0 { pendingMethod = nil } }
            )) {
                Button("Continue") {
                    allowsUnencrypted = true
                    if let method = pendingMethod {
                        Task { await signIn(using: method) }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Couldn't connect to \(server?.url.host() ?? trimmedAddress) securely, so this would use plain HTTP. Your password and what you watch can be seen by others on the same network.")
            }
        }
    }

    #if os(tvOS)
    /// Whether the username and password fields are showing. Quick Connect is the easy way on a TV, so they stay
    /// out of the way until asked for.
    @State private var showsPasswordFields = false

    /// The Apple TV layout: one centered column with large controls, instead of a form stretched across the screen.
    /// Quick Connect leads, since typing with the remote is slow.
    private var tvLayout: some View {
        ScrollView {
            VStack(spacing: 40) {
                VStack(spacing: 12) {
                    Text(server.map { String(localized: "Sign in to \($0.name)") } ?? String(localized: "Connect to Your Server"))
                        .font(.title2.weight(.semibold))
                        .multilineTextAlignment(.center)
                    tvAddressNote
                }

                tvDiscoveredServers

                TextField("Server address", text: $address)
                    .autocorrectionDisabled()
                    .textContentType(.URL)
                    .submitLabel(.next)
                    // Looks the server up now, so its branding shows before anything else is typed.
                    .onSubmit { connectNow() }

                tvQuickConnect

                if showsPasswordFields {
                    VStack(spacing: 24) {
                        TextField("Username", text: $username)
                            .textContentType(.username)
                            .autocorrectionDisabled()
                        SecureField("Password", text: $password)
                            .textContentType(.password)
                            .onSubmit { Task { await signIn(using: .password) } }
                        Button("Sign In") { Task { await signIn(using: .password) } }
                            .disabled(trimmedAddress.isEmpty || username.isEmpty || isWorking)
                    }
                } else if quickConnectCode == nil {
                    Button("Sign In with Password") { showsPasswordFields = true }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }

                if let disclaimer = branding?.loginDisclaimer {
                    Text(disclaimer)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 60)
        }
        .scrollClipDisabled()
    }

    /// Servers that answered on the local network, as buttons to pick one with instead of typing its address.
    @ViewBuilder
    private var tvDiscoveredServers: some View {
        if !discovered.isEmpty {
            VStack(spacing: 16) {
                ForEach(discovered) { server in
                    Button { choose(server) } label: {
                        HStack {
                            Text(server.name)
                                .font(.headline)
                            Spacer()
                            Text(server.displayAddress)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            if isChosen(server) {
                                Image(systemName: "checkmark")
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .accessibilityAddTraits(isChosen(server) ? .isSelected : [])
                }
            }
        } else if isDiscovering {
            HStack(spacing: 16) {
                ProgressView()
                Text("Looking for servers on this network…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// The hint under the heading: how to type the address, or a warning if the connection isn't encrypted.
    @ViewBuilder
    private var tvAddressNote: some View {
        if let server, server.url.scheme?.lowercased() == "http" {
            Label {
                Text("This connection isn't encrypted. Your password and what you watch can be seen by others on the same network.")
            } icon: {
                Image(systemName: "lock.open")
                    .foregroundStyle(.orange)
            }
            .font(.callout)
            .multilineTextAlignment(.center)
        } else {
            Text("Type it however you like, with or without https://. Without it, a secure connection is tried first.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    /// The Quick Connect button, or the code to enter on another device once it's been asked for.
    @ViewBuilder
    private var tvQuickConnect: some View {
        if let code = quickConnectCode {
            VStack(spacing: 20) {
                Text(code)
                    .font(.system(size: 96, weight: .bold, design: .monospaced))
                Text("In another signed-in Jellyfin app, open Quick Connect and enter this code.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Cancel", role: .cancel) { cancelQuickConnect() }
            }
        } else if quickConnectTask != nil || isWorking {
            ProgressView()
        } else {
            Button {
                Task { await signIn(using: .quickConnect) }
            } label: {
                Label("Use Quick Connect", systemImage: "ellipsis.rectangle")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(trimmedAddress.isEmpty)
        }
    }
    #endif

    private var quickConnectSection: some View {
        Section("Quick Connect") {
            if let code = quickConnectCode {
                Text(code)
                    .font(.largeTitle.monospaced().bold())
                Text("In another signed-in Jellyfin app, open Quick Connect and enter this code.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Cancel", role: .cancel) { cancelQuickConnect() }
            } else if quickConnectTask != nil || isWorking {
                ProgressView()
            } else {
                Button("Use Quick Connect") { Task { await signIn(using: .quickConnect) } }
                    .disabled(trimmedAddress.isEmpty)
            }
        }
    }

    private var accountSection: some View {
        Section {
            // Content types let password managers and iCloud Keychain offer AutoFill.
            TextField("Username", text: $username)
                .textContentType(.username)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
            SecureField("Password", text: $password)
                .textContentType(.password)
                .onSubmit { Task { await signIn(using: .password) } }

            Button("Sign In") { Task { await signIn(using: .password) } }
                .disabled(trimmedAddress.isEmpty || username.isEmpty || isWorking)
        } header: {
            if let server {
                Text("Sign in to \(server.name)")
            } else {
                Text("Account")
            }
        }
    }

    /// Whether `server` is the one the address field points at.
    private func isChosen(_ server: DiscoveredServer) -> Bool {
        trimmedAddress == server.address.absoluteString
    }

    /// Fills in a found server's address and connects to it, so its name and branding show straight away.
    private func choose(_ server: DiscoveredServer) {
        address = server.address.absoluteString
        discoveredAddress = address
        connectNow()
    }

    /// Connects to the address as it is now, showing any error. For when the user has said they're done with it.
    private func connectNow() {
        Task {
            isWorking = true
            errorMessage = nil
            _ = await connectIfNeeded()
            isWorking = false
        }
    }

    /// Searches the local network, showing each server as it answers. Ones that don't answer this time are dropped
    /// once the search ends.
    ///
    /// A server can come more than once, when a better address for it turns up; it replaces the earlier one in place,
    /// so each server has one row.
    private func discoverServers() async {
        guard !isDiscovering else { return }
        isDiscovering = true
        var found: [DiscoveredServer] = []
        for await server in appModel.discoverServers() {
            found.replaceOrAppend(server)
            let previous = discovered.first { $0.id == server.id }
            discovered.replaceOrAppend(server)
            // A better address for the server the user picked, before they've started signing in, takes its place.
            if let previous, SignInRules.followsUpgrade(
                from: previous, to: server, address: trimmedAddress,
                isSigningIn: isSigningIn || quickConnectTask != nil || pendingMethod != nil
            ) {
                choose(server)
            }
        }
        // Cancelled when the screen goes away; nothing left to update then.
        if !Task.isCancelled {
            discovered = found
        }
        isDiscovering = false
    }

    /// Connects to the typed address if that hasn't been done, then signs in with `method`. If the only connection that
    /// worked is unencrypted and the user didn't ask for that by typing `http://`, asks first, before anything is sent.
    private func signIn(using method: Method) async {
        errorMessage = nil
        isWorking = true
        isSigningIn = true
        defer {
            isWorking = false
            isSigningIn = false
        }

        guard await connectIfNeeded() else { return }

        if let server, SignInRules.asksBeforeUnencrypted(
            serverURL: server.url, typedScheme: typedScheme, allowsUnencrypted: allowsUnencrypted
        ) {
            pendingMethod = method
            return
        }

        switch method {
        case .password: await signInWithPassword()
        case .quickConnect: startQuickConnect()
        }
    }

    /// Connects to the typed address, if it hasn't been, and looks up the server's branding. Returns whether there's a
    /// server to sign in to; if not, `errorMessage` says why.
    ///
    /// Asked again for the same address while connecting, it waits for that connect rather than starting another:
    /// the service lets only its latest connect finish, so the first would fail and show an error even though the
    /// second worked.
    private func connectIfNeeded(reportsErrors: Bool = true) async -> Bool {
        guard server == nil else { return true }
        let submitted = address
        let task: Task<Error?, Never>
        if let connecting, connecting.address == submitted {
            task = connecting.task
        } else {
            task = Task { await connect(to: submitted) }
            connecting = (submitted, task)
        }
        let error = await task.value
        if connecting?.task == task { connecting = nil }

        // The address was edited while connecting, so this result belongs to the old one.
        guard address == submitted else { return false }
        if let error {
            // Superseded rather than failed: whatever superseded it reports for itself.
            if reportsErrors, !(error is CancellationError) { errorMessage = error.localizedDescription }
            return false
        }
        return server != nil
    }

    /// Connects to `submitted` and looks up its branding. Returns the error if it couldn't connect.
    private func connect(to submitted: String) async -> Error? {
        do {
            let connected = try await appModel.connect(to: submitted)
            guard address == submitted else { return CancellationError() }
            server = connected
            let fetched = await appModel.service.serverBranding()
            if address == submitted { branding = fetched }
            return nil
        } catch {
            return error
        }
    }

    private func signInWithPassword() async {
        do {
            try await appModel.signIn(username: username, password: password)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func startQuickConnect() {
        errorMessage = nil
        quickConnectTask = Task {
            do {
                try await appModel.signInWithQuickConnect { quickConnectCode = $0 }
            } catch {
                if !Task.isCancelled { errorMessage = error.localizedDescription }
            }
            // A cancelled attempt was already cleaned up by `cancelQuickConnect()`, and a newer attempt
            // may be running now; clearing state here would hide its code.
            guard !Task.isCancelled else { return }
            quickConnectCode = nil
            quickConnectTask = nil
        }
    }

    private func cancelQuickConnect() {
        quickConnectTask?.cancel()
        quickConnectTask = nil
        quickConnectCode = nil
    }
}

#Preview {
    SignInView()
        .environment(AppModel.preview(signedIn: false))
}

/// The sign-in screen's decisions, apart from the view so they can be tested.
nonisolated enum SignInRules {
    /// How long after coming back to the app started a search another return to it doesn't start one.
    static let activationSearchInterval: Duration = .seconds(30)

    /// Whether the user chose the address's scheme themselves: they typed one, rather than it being filled in from a
    /// found server.
    static func typedScheme(_ address: String, discoveredAddress: String?) -> Bool {
        address.contains("://") && address != discoveredAddress
    }

    /// Whether to ask before signing in to `serverURL`: it's plain HTTP, and the user neither typed `http://` nor has
    /// already said yes.
    static func asksBeforeUnencrypted(serverURL: URL, typedScheme: Bool, allowsUnencrypted: Bool) -> Bool {
        serverURL.scheme?.lowercased() == "http" && !typedScheme && !allowsUnencrypted
    }

    /// Whether coming back to the app should search again, given when doing so last did.
    static func searchesOnActivation(lastSearch: ContinuousClock.Instant?, now: ContinuousClock.Instant) -> Bool {
        guard let lastSearch else { return true }
        return now - lastSearch >= activationSearchInterval
    }

    /// Whether a found server's better address should replace the one in the address field: it's the server the field
    /// points at, at a new address, and nobody's signing in to it yet.
    static func followsUpgrade(
        from previous: DiscoveredServer,
        to server: DiscoveredServer,
        address: String,
        isSigningIn: Bool
    ) -> Bool {
        previous.id == server.id && previous.address != server.address
            && address == previous.address.absoluteString && !isSigningIn
    }
}

extension [DiscoveredServer] {
    /// Puts `server` in place of the one with its ID, or at the end if there isn't one.
    mutating func replaceOrAppend(_ server: DiscoveredServer) {
        if let index = firstIndex(where: { $0.id == server.id }) {
            self[index] = server
        } else {
            append(server)
        }
    }
}
