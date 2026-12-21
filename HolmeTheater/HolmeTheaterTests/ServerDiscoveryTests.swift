// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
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
