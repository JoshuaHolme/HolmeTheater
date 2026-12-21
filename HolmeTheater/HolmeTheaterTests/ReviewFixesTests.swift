// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Synchronization
import Testing
@testable import HolmeTheater

/// Defaults of a test's own, empty, so nothing it saves reaches the app's.
private func freshDefaults(_ name: String) -> UserDefaults {
    let suite = "\(name)-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite) ?? .standard
    defaults.removePersistentDomain(forName: suite)
    return defaults
}

struct FetchEachTests {
    @Test func resultsComeBackInTheElementsOrder() async throws {
        let results = try await JellyfinMediaService.fetchEach(Array(0..<20), atMost: 3) { n in
            // Later ones finish first.
            try await Task.sleep(for: .milliseconds(20 - n))
            return n * 10
        }
        #expect(results == (0..<20).map { $0 * 10 })
    }

    @Test func noMoreThanTheLimitRunAtOnce() async throws {
        let counts = Mutex((running: 0, most: 0))
        _ = try await JellyfinMediaService.fetchEach(Array(0..<12), atMost: 3) { n in
            counts.withLock { $0.running += 1; $0.most = max($0.most, $0.running) }
            try await Task.sleep(for: .milliseconds(10))
            counts.withLock { $0.running -= 1 }
            return n
        }
        #expect(counts.withLock { $0.most } == 3)
    }

    @Test func aFailureIsPassedOn() async {
        await #expect(throws: MediaServiceError.self) {
            _ = try await JellyfinMediaService.fetchEach([1, 2, 3]) { n -> Int in
                if n == 2 { throw MediaServiceError.serverUnreachable }
                return n
            }
        }
    }

    @Test func nothingToFetchIsNothing() async throws {
        let results = try await JellyfinMediaService.fetchEach([Int]()) { $0 }
        #expect(results.isEmpty)
    }
}

struct SignOutForgetsOnThisDayTests {
    @Test func signingOutForgetsWhatOnThisDayFound() async throws {
        // Two instances of one suite, which share what's in it: `UserDefaults` isn't `Sendable`, so the one the service
        // holds can't also be read here.
        let suite = "SignOutForgetsOnThisDayTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let identity = ClientIdentity(name: "Tests", version: "1", deviceName: "Tests", deviceID: "tests")
        guard let serviceDefaults = UserDefaults(suiteName: suite) else {
            Issue.record("Couldn't make the defaults")
            return
        }
        let service = JellyfinMediaService(identity: identity, defaults: serviceDefaults)
        // A server that refuses at once, so revoking the token in the background doesn't wait on the network.
        let server = ServerInfo(id: "s", name: "Local", url: try #require(URL(string: "http://127.0.0.1:9")))
        await service.restore(UserSession(server: server, userID: "user-1", username: "u", accessToken: "token"))

        // As `itemsOnThisDay` saves it.
        defaults.set(Data("{}".utf8), forKey: "onThisDay.user-1")
        defaults.set(Data("{}".utf8), forKey: "onThisDay.user-2")
        #expect(JellyfinMediaService.hasSavedOnThisDay(userID: "user-1", in: defaults))

        await service.signOut()
        #expect(!JellyfinMediaService.hasSavedOnThisDay(userID: "user-1", in: defaults))
        // Another account's is its own to forget.
        #expect(JellyfinMediaService.hasSavedOnThisDay(userID: "user-2", in: defaults))
    }
}

@MainActor
struct InjectedDefaultsTests {
    @Test func theDeviceIDIsMadeOnceAndKept() {
        let defaults = freshDefaults("ClientIdentityTests")
        let first = ClientIdentity.current(defaults: defaults)
        let second = ClientIdentity.current(defaults: defaults)
        #expect(!first.deviceID.isEmpty)
        #expect(first.deviceID == second.deviceID)
    }

    @Test func anotherInstallGetsAnotherDeviceID() {
        let first = ClientIdentity.current(defaults: freshDefaults("ClientIdentityTests"))
        let second = ClientIdentity.current(defaults: freshDefaults("ClientIdentityTests"))
        #expect(first.deviceID != second.deviceID)
    }

    @Test func theDownloadsNoticeShowsUntilAccepted() {
        let defaults = freshDefaults("ExperimentalDownloadsTests")
        #if os(tvOS)
        #expect(ExperimentalDownloads.needsNotice(in: defaults))
        ExperimentalDownloads.acknowledge(in: defaults)
        #expect(!ExperimentalDownloads.needsNotice(in: defaults))
        #else
        // Only Apple TV warns.
        #expect(!ExperimentalDownloads.needsNotice(in: defaults))
        #endif
    }
}

/// What a store does when the Keychain refuses to delete is the caller's to handle; the in-memory one never fails.
struct SessionStoreDeleteTests {
    @Test func deletingForgetsTheSession() throws {
        let store = InMemorySessionStore(session: .preview)
        try store.delete()
        #expect(try store.load() == nil)
    }
}
