// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Synchronization
import Testing
@testable import HolmeTheater

struct ServerDiscoveryTests {
    private let home = ServerDiscovery.Subnet(address: ServerDiscovery.ipv4("192.168.1.20")!, mask: 0xFFFF_FF00)

    private func reply(_ json: String) -> Data { Data(json.utf8) }

    @Test func readsAServersAnswer() throws {
        let server = try #require(ServerDiscovery.server(fromReply: reply("""
            {"Address":"http://192.168.1.10:8096","Id":"abc123","Name":"Living Room","EndpointAddress":null}
            """)))
        #expect(server.id == "abc123")
        #expect(server.name == "Living Room")
        #expect(server.address.absoluteString == "http://192.168.1.10:8096")
        #expect(server.displayAddress == "192.168.1.10:8096")
    }

    @Test func rejectsAnswersThatArentAJellyfinServer() {
        #expect(ServerDiscovery.server(fromReply: reply("not json")) == nil)
        #expect(ServerDiscovery.server(fromReply: reply(#"{"Address":"http://a:1","Name":"No ID"}"#)) == nil)
        #expect(ServerDiscovery.server(fromReply: reply(#"{"Address":"file:///etc","Id":"x"}"#)) == nil)
        #expect(ServerDiscovery.server(fromReply: reply(#"{"Id":"x","Name":"No address"}"#)) == nil)
    }

    @Test func fallsBackToTheHostWhenThereIsNoName() throws {
        let server = try #require(ServerDiscovery.server(fromReply: reply(#"{"Address":"http://nas.local:8096","Id":"x","Name":"  "}"#)))
        #expect(server.name == "nas.local")
    }

    @Test func usesTheSenderWhenTheGivenAddressIsUnreachable() throws {
        // A server in a Docker container reports the container's address.
        let sender = ServerDiscovery.ipv4("192.168.1.10")!
        let server = try #require(ServerDiscovery.server(
            fromReply: reply(#"{"Address":"http://172.17.0.2:8096","Id":"x","Name":"Docker"}"#),
            sender: sender, subnets: [home]
        ))
        #expect(server.address.absoluteString == "http://192.168.1.10:8096")
    }

    @Test func keepsReachableAddressesAndHostNames() throws {
        let sender = ServerDiscovery.ipv4("192.168.1.10")!
        let onSubnet = try #require(ServerDiscovery.server(
            fromReply: reply(#"{"Address":"http://192.168.1.11:8096","Id":"x"}"#), sender: sender, subnets: [home]
        ))
        #expect(onSubnet.address.host() == "192.168.1.11")
        let named = try #require(ServerDiscovery.server(
            fromReply: reply(#"{"Address":"https://jellyfin.example.com","Id":"x"}"#), sender: sender, subnets: [home]
        ))
        #expect(named.address.host() == "jellyfin.example.com")
    }

    @Test func sweepsTheSubnetButNotThisDevice() {
        let addresses = home.sweepAddresses
        #expect(addresses.count == 253)
        #expect(addresses.first == ServerDiscovery.ipv4("192.168.1.1"))
        #expect(addresses.last == ServerDiscovery.ipv4("192.168.1.254"))
        #expect(!addresses.contains(home.address))
        #expect(home.broadcast == ServerDiscovery.ipv4("192.168.1.255"))
    }

    @Test func sweepsOnlyThisDevicesSlashTwentyFourOfALargeSubnet() {
        let large = ServerDiscovery.Subnet(address: ServerDiscovery.ipv4("10.0.5.7")!, mask: 0xFFFF_0000)
        let addresses = large.sweepAddresses
        #expect(addresses.count == 253)
        #expect(addresses.allSatisfy { $0 & 0xFFFF_FF00 == ServerDiscovery.ipv4("10.0.5.0")! })
        #expect(large.broadcast == ServerDiscovery.ipv4("10.0.255.255"))
    }

    @Test func readsAServersPublicInfo() throws {
        let root = try #require(URL(string: "http://192.168.1.3:30013"))
        // What a server in a TrueNAS app answers: its own address is the container's, which is why `root` is used.
        let server = try #require(ServerDiscovery.server(fromPublicInfo: reply("""
            {"LocalAddress":"http://172.16.14.2:8096","ServerName":"Apollo","Version":"12.4.0",
             "ProductName":"Jellyfin Server","Id":"9c6acd7c","StartupWizardCompleted":true}
            """), at: root))
        #expect(server.id == "9c6acd7c")
        #expect(server.name == "Apollo")
        #expect(server.address == root)
    }

    @Test func ignoresPublicInfoFromOtherServers() throws {
        let root = try #require(URL(string: "http://192.168.1.4:8096"))
        #expect(ServerDiscovery.server(fromPublicInfo: reply(#"{"Id":"x","ProductName":"Emby Server"}"#), at: root) == nil)
        #expect(ServerDiscovery.server(fromPublicInfo: reply(#"{"ServerName":"No ID"}"#), at: root) == nil)
        #expect(ServerDiscovery.server(fromPublicInfo: reply("<html></html>"), at: root) == nil)
    }

    @Test func readsAPublishedHTTPSAddress() {
        let info = reply(#"{"LocalAddress":"https://jellyfin.example.com/media","Id":"x","ProductName":"Jellyfin Server"}"#)
        #expect(ServerDiscovery.secureAddress(fromPublicInfo: info)?.absoluteString == "https://jellyfin.example.com/media")
    }

    @Test func triesHTTPSForAPublishedHostNameGivenWithoutAScheme() {
        // What Jellyfin reports when the published address is typed as just "tv.example.com".
        let info = reply(#"{"LocalAddress":"http://tv.example.com:8096","Id":"x"}"#)
        #expect(ServerDiscovery.secureAddress(fromPublicInfo: info)?.absoluteString == "https://tv.example.com")
    }

    @Test func ignoresPlainHTTPReportedAddresses() {
        // A container's own address: the probe already has a better one.
        #expect(ServerDiscovery.secureAddress(fromPublicInfo: reply(#"{"LocalAddress":"http://172.16.14.2:8096"}"#)) == nil)
        #expect(ServerDiscovery.secureAddress(fromPublicInfo: reply(#"{"LocalAddress":"http://[fd00::2]:8096"}"#)) == nil)
        #expect(ServerDiscovery.secureAddress(fromPublicInfo: reply(#"{"Id":"x"}"#)) == nil)
        #expect(ServerDiscovery.secureAddress(fromPublicInfo: reply(#"{"LocalAddress":"https://"}"#)) == nil)
    }

    @Test func rankingPrefersVerifiedHTTPS() {
        #expect(ServerDiscovery.Source.reply < .probe)
        #expect(ServerDiscovery.Source.probe < .secure)
    }

    @Test func readsAndWritesDottedAddresses() {
        #expect(ServerDiscovery.ipv4("192.168.1.10") == 0xC0A8_010A)
        #expect(ServerDiscovery.ipv4("256.1.1.1") == nil)
        #expect(ServerDiscovery.ipv4("nas.local") == nil)
        #expect(ServerDiscovery.dottedString(0xC0A8_010A) == "192.168.1.10")
    }
}

/// A value several tasks can read and change.
private nonisolated final class Shared<Value: Sendable>: Sendable {
    private let value: Mutex<Value>
    init(_ value: Value) { self.value = Mutex(value) }
    func get() -> Value { value.withLock { $0 } }
    func update(_ change: (inout Value) -> Void) { value.withLock { change(&$0) } }
}

struct DiscoveryRankingTests {
    private func server(_ address: String, id: String = "a") -> DiscoveredServer {
        DiscoveredServer(id: id, name: "Server", address: URL(string: address)!)
    }

    private func passedOn(_ finds: [(DiscoveredServer, ServerDiscovery.Source)]) -> [String] {
        let yielded = Shared<[String]>([])
        let results = ServerDiscovery.Results { server in yielded.update { $0.append(server.address.absoluteString) } }
        for (server, source) in finds { results.found(server, from: source) }
        return yielded.get()
    }

    @Test func aBetterAddressReplacesAWorseOne() {
        #expect(passedOn([
            (server("http://172.17.0.2:8096"), .reply),
            (server("http://192.168.1.3:30013"), .probe),
            (server("https://tv.example.com"), .secure)
        ]) == ["http://172.17.0.2:8096", "http://192.168.1.3:30013", "https://tv.example.com"])
    }

    @Test func aWorseAddressNeverReplacesABetterOne() {
        #expect(passedOn([
            (server("https://tv.example.com"), .secure),
            (server("http://192.168.1.3:30013"), .probe),
            (server("http://172.17.0.2:8096"), .reply)
        ]) == ["https://tv.example.com"])
    }

    @Test func eachServerIsRankedOnItsOwn() {
        #expect(passedOn([
            (server("http://192.168.1.3:8096", id: "a"), .probe),
            (server("http://192.168.1.4:8096", id: "b"), .reply),
            (server("http://192.168.1.3:8096", id: "a"), .probe)
        ]) == ["http://192.168.1.3:8096", "http://192.168.1.4:8096"])
    }
}

struct DiscoveryVerificationTests {
    private let found = DiscoveredServer(id: "apollo", name: "Apollo", address: URL(string: "http://192.168.1.3:30013")!)
    private let secure = URL(string: "https://tv.example.com")!

    private func info(id: String) -> Data { Data(#"{"Id":"\#(id)","ProductName":"Jellyfin Server"}"#.utf8) }

    @Test func switchesToAnAddressThatAnswersAsTheSameServer() async {
        let checked = await ServerDiscovery.verified(found, at: secure) { _ in info(id: "apollo") }
        #expect(checked?.address == secure)
        #expect(checked?.name == "Apollo")
    }

    @Test func keepsTheAddressWhenSomethingElseAnswers() async {
        #expect(await ServerDiscovery.verified(found, at: secure) { _ in info(id: "impostor") } == nil)
        // Nothing there, or an untrusted certificate, which the fetch reports the same way.
        #expect(await ServerDiscovery.verified(found, at: secure) { _ in nil } == nil)
        #expect(await ServerDiscovery.verified(found, at: nil) { _ in info(id: "apollo") } == nil)
        #expect(await ServerDiscovery.verified(found, at: found.address) { _ in info(id: "apollo") } == nil)
    }

    @Test func picksTheSecureAddressToTry() {
        #expect(ServerDiscovery.secureCandidate(for: URL(string: "https://tv.example.com/jf")!)?.absoluteString == "https://tv.example.com/jf")
        #expect(ServerDiscovery.secureCandidate(for: URL(string: "http://tv.example.com:8096")!)?.absoluteString == "https://tv.example.com")
        #expect(ServerDiscovery.secureCandidate(for: URL(string: "http://192.168.1.3:8096")!) == nil)
        #expect(ServerDiscovery.secureCandidate(for: URL(string: "http://[fd00::2]:8096")!) == nil)
    }

    @Test func namesARewrittenServerByWhereItAnswered() throws {
        let home = ServerDiscovery.Subnet(address: ServerDiscovery.ipv4("192.168.1.20")!, mask: 0xFFFF_FF00)
        let server = try #require(ServerDiscovery.server(
            fromReply: Data(#"{"Address":"http://172.17.0.2:8096","Id":"x","Name":""}"#.utf8),
            sender: ServerDiscovery.ipv4("192.168.1.10"), subnets: [home]
        ))
        #expect(server.name == "192.168.1.10")
    }

    @Test func probesEachAddressesPortsTogether() {
        let targets = ServerDiscovery.webProbeTargets(hosts: [ServerDiscovery.ipv4("10.0.0.1")!, ServerDiscovery.ipv4("10.0.0.2")!])
        #expect(targets.map(\.absoluteString) == [
            "http://10.0.0.1:8096", "http://10.0.0.1:30013", "http://10.0.0.2:8096", "http://10.0.0.2:30013"
        ])
    }
}

struct DiscoveryStreamTests {
    private let apollo = DiscoveredServer(id: "apollo", name: "Apollo", address: URL(string: "http://192.168.1.3:30013")!)

    @Test func finishesOnceEverySearchHasEnded() async {
        let stream = ServerDiscovery.stream(timeout: .seconds(30), searches: [
            { report in report(apollo, .probe) },
            // After the probe's, since the searches run together.
            { report in
                try? await Task.sleep(for: .milliseconds(100))
                report(apollo, .reply)
            }
        ])
        let start = ContinuousClock.now
        var found: [DiscoveredServer] = []
        for await server in stream { found.append(server) }
        #expect(ContinuousClock.now - start < .seconds(5))
        // The reply came second but ranks lower, so it isn't passed on.
        #expect(found == [apollo])
    }

    @Test func stopsSearchesWhenTimeIsUp() async {
        let wasCancelled = Shared(false)
        let stream = ServerDiscovery.stream(timeout: .milliseconds(200), searches: [
            { _ in
                do { try await Task.sleep(for: .seconds(30)) } catch { wasCancelled.update { $0 = true } }
            }
        ])
        let start = ContinuousClock.now
        for await _ in stream {}
        #expect(ContinuousClock.now - start < .seconds(5))
        #expect(wasCancelled.get())
    }

    @Test func stopsSearchesWhenNobodyIsListening() async throws {
        let wasCancelled = Shared(false)
        let finished = Shared(false)
        let listener = Task {
            for await _ in ServerDiscovery.stream(
                timeout: .seconds(30),
                searches: [{ _ in
                    do { try await Task.sleep(for: .seconds(30)) } catch { wasCancelled.update { $0 = true } }
                }],
                onFinish: { finished.update { $0 = true } }
            ) {}
        }
        try await Task.sleep(for: .milliseconds(100))
        listener.cancel()
        await listener.value

        // The search hears about it a moment later, on its own task.
        let deadline = ContinuousClock.now + .seconds(3)
        while !(wasCancelled.get() && finished.get()), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(wasCancelled.get())
        #expect(finished.get())
    }
}

struct SignInRulesTests {
    private func server(_ address: String) -> DiscoveredServer {
        DiscoveredServer(id: "apollo", name: "Apollo", address: URL(string: address)!)
    }

    @Test func aPickedAddressIsNotATypedScheme() {
        #expect(SignInRules.typedScheme("http://192.168.1.3:30013", discoveredAddress: nil))
        #expect(!SignInRules.typedScheme("http://192.168.1.3:30013", discoveredAddress: "http://192.168.1.3:30013"))
        // Edited after picking: what's there now was typed.
        #expect(SignInRules.typedScheme("http://192.168.1.4:30013", discoveredAddress: "http://192.168.1.3:30013"))
        #expect(!SignInRules.typedScheme("jellyfin.local", discoveredAddress: nil))
    }

    @Test func asksBeforeAnUnencryptedConnectionTheUserDidNotAskFor() throws {
        let plain = try #require(URL(string: "http://192.168.1.3:30013"))
        let secure = try #require(URL(string: "https://tv.example.com"))
        #expect(SignInRules.asksBeforeUnencrypted(serverURL: plain, typedScheme: false, allowsUnencrypted: false))
        #expect(!SignInRules.asksBeforeUnencrypted(serverURL: plain, typedScheme: true, allowsUnencrypted: false))
        #expect(!SignInRules.asksBeforeUnencrypted(serverURL: plain, typedScheme: false, allowsUnencrypted: true))
        #expect(!SignInRules.asksBeforeUnencrypted(serverURL: secure, typedScheme: false, allowsUnencrypted: false))
    }

    @Test func searchesAgainOnReturningOnlyNowAndThen() {
        let now = ContinuousClock.now
        #expect(SignInRules.searchesOnActivation(lastSearch: nil, now: now))
        #expect(!SignInRules.searchesOnActivation(lastSearch: now - .seconds(5), now: now))
        #expect(SignInRules.searchesOnActivation(lastSearch: now - .seconds(31), now: now))
    }

    @Test func followsABetterAddressForThePickedServer() {
        let plain = server("http://192.168.1.3:30013"), secure = server("https://tv.example.com")
        #expect(SignInRules.followsUpgrade(from: plain, to: secure, address: "http://192.168.1.3:30013", isSigningIn: false))
        // Signing in already, a different server picked, or nothing new.
        #expect(!SignInRules.followsUpgrade(from: plain, to: secure, address: "http://192.168.1.3:30013", isSigningIn: true))
        #expect(!SignInRules.followsUpgrade(from: plain, to: secure, address: "http://192.168.1.9:8096", isSigningIn: false))
        #expect(!SignInRules.followsUpgrade(from: plain, to: plain, address: "http://192.168.1.3:30013", isSigningIn: false))
    }

    @Test func keepsOneRowPerServer() {
        var list = [server("http://192.168.1.3:30013")]
        list.replaceOrAppend(server("https://tv.example.com"))
        list.replaceOrAppend(DiscoveredServer(id: "other", name: "Other", address: URL(string: "http://192.168.1.9:8096")!))
        #expect(list.map(\.address.absoluteString) == ["https://tv.example.com", "http://192.168.1.9:8096"])
    }
}
