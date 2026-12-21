// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Darwin
import Foundation
import OSLog
import Synchronization

/// A Jellyfin server that answered on the local network.
nonisolated struct DiscoveredServer: Identifiable, Hashable, Sendable {
    /// The server's own ID, the same however it's reached.
    let id: String
    let name: String
    /// Where to connect, with its scheme and port, e.g. `http://192.168.1.10:8096`.
    let address: URL

    /// The address without the scheme, for showing under the name.
    var displayAddress: String {
        guard let host = address.host() else { return address.absoluteString }
        return address.port.map { "\(host):\($0)" } ?? host
    }
}

/// Finds Jellyfin servers on the local network, two ways at once:
///
/// - The way other Jellyfin clients do: sending "Who is JellyfinServer?" to UDP port 7359, which a server answers with
///   its name, ID and address. The question is broadcast first. Sending a broadcast needs Apple's multicast networking
///   entitlement on iOS, though, and without it the send fails. So when the broadcast can't be sent, or nobody has
///   answered it after a moment, the question goes to each address on the local subnet in turn instead.
/// - By asking each address on the subnet for Jellyfin's public server info over HTTP, on the ports servers usually
///   use. A server in a container, as NAS apps like TrueNAS's run it, often only has its web port forwarded, so it
///   never hears the UDP question; and when it does answer, the address it gives is the container's own. This finds
///   those, at an address that's known to work.
///
/// Neither needs more than the user's local network permission.
nonisolated enum ServerDiscovery {
    static let port: UInt16 = 7359
    static let question = "Who is JellyfinServer?"

    /// Where to look for a server's web interface: Jellyfin's default, then the TrueNAS SCALE app's.
    static let webPorts = [8096, 30013]

    /// How many web probes run at once. Most addresses on a subnet have nothing on them, and each of those holds its
    /// probe until it times out, so this sets how long a search takes; it's kept well under the open-file limit.
    private static let webProbeWidth = 96

    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "HolmeTheater", category: "Discovery")

    /// An IPv4 interface address and its netmask, both in host byte order.
    struct Subnet: Hashable, Sendable {
        let address: UInt32
        let mask: UInt32

        func contains(_ other: UInt32) -> Bool { other & mask == address & mask }

        /// The subnet's broadcast address.
        var broadcast: UInt32 { address | ~mask }

        /// The addresses to ask one at a time when broadcasting doesn't work: the whole subnet, or for one larger than
        /// a /24, just the /24 this device is in, so a big network doesn't mean thousands of packets. Never this device.
        var sweepAddresses: [UInt32] {
            let sweepMask = mask.nonzeroBitCount < 24 ? 0xFFFF_FF00 : mask
            let network = address & sweepMask
            let last = network | ~sweepMask
            // A /31 or /32 has no host range to ask.
            guard last > network + 1 else { return [] }
            return (network + 1 ..< last).filter { $0 != address }
        }
    }

    /// Asks the network for servers, yielding each one as it's found, and finishes after `timeout`. A server comes
    /// again whenever a better address for it turns up (see `Source`). Cancelling the task that's iterating stops it
    /// early.
    static func servers(timeout: Duration = .seconds(6)) -> AsyncStream<DiscoveredServer> {
        AsyncStream { continuation in
            let results = Results(continuation)
            let task = Task.detached(priority: .userInitiated) {
                await withTaskGroup(of: Void.self) { group in
                    group.addTask { search(timeout: timeout) { results.found($0, from: .reply) } }
                    group.addTask { await probeWebPorts(timeout: timeout) { results.found($0, from: $1) } }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Where a server's address came from, worst to best. A later one replaces an earlier one for the same server.
    enum Source: Int, Comparable, Sendable {
        /// What the server said in its UDP answer, which may not be reachable from here.
        case reply
        /// Where the web probe reached it, over plain HTTP.
        case probe
        /// The HTTPS address the server reports for itself, once it's answered there as the same server, with a
        /// certificate the system trusts.
        case secure

        static func < (a: Source, b: Source) -> Bool { a.rawValue < b.rawValue }
    }

    /// What's been yielded so far, so each server comes once, or again when a better address for it turns up.
    private final class Results: Sendable {
        private let continuation: AsyncStream<DiscoveredServer>.Continuation
        /// Where each yielded server's address came from, by server ID.
        private let yielded = Mutex<[String: Source]>([:])

        init(_ continuation: AsyncStream<DiscoveredServer>.Continuation) { self.continuation = continuation }

        func found(_ server: DiscoveredServer, from source: Source) {
            let isBetter = yielded.withLock { yielded in
                if let previous = yielded[server.id], previous >= source { return false }
                yielded[server.id] = source
                return true
            }
            if isBetter { continuation.yield(server) }
        }
    }

    /// Reads `/System/Info/Public` fetched from `url`, the server's root, into the server it describes. Only a
    /// Jellyfin server's answer counts; other things on the network may answer on the same ports.
    static func server(fromPublicInfo data: Data, at url: URL) -> DiscoveredServer? {
        struct Info: Decodable {
            let Id: String?
            let ServerName: String?
            let ProductName: String?
        }
        guard let info = try? JSONDecoder().decode(Info.self, from: data),
              let id = info.Id, !id.isEmpty,
              info.ProductName.map({ $0.localizedCaseInsensitiveContains("Jellyfin") }) ?? true else { return nil }
        let name = info.ServerName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let host = url.host() ?? url.absoluteString
        return DiscoveredServer(id: id, name: name?.isEmpty == false ? name ?? host : host, address: url)
    }

    /// Reads a server's answer. `sender` is where the answer came from, in host byte order, and `subnets` are this
    /// device's.
    ///
    /// A server in a container often gives the container's own address, which can't be reached from outside it. So when
    /// the address it gives is an IPv4 address on none of this device's subnets, the address the answer came from is used
    /// instead, with the same scheme and port.
    static func server(fromReply data: Data, sender: UInt32? = nil, subnets: [Subnet] = []) -> DiscoveredServer? {
        struct Reply: Decodable {
            let Address: String?
            let Id: String?
            let Name: String?
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data),
              let id = reply.Id, !id.isEmpty,
              let string = reply.Address, var components = URLComponents(string: string),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty else { return nil }

        if let sender, let given = ipv4(host), !subnets.contains(where: { $0.contains(given) }),
           subnets.contains(where: { $0.contains(sender) }) {
            components.host = dottedString(sender)
        }
        guard let url = components.url else { return nil }

        let name = reply.Name?.trimmingCharacters(in: .whitespacesAndNewlines)
        return DiscoveredServer(id: id, name: name?.isEmpty == false ? name ?? host : host, address: url)
    }

    /// The HTTPS address to try for a server, from what its `/System/Info/Public` says it's at: its published
    /// address, when one's set up.
    ///
    /// An `https` address is tried as it is. A plain `http` one with a host name is tried as `https` on the default
    /// port, since a published address typed without a scheme comes back as `http` with the server's own port, even
    /// when it's served over HTTPS by a reverse proxy. Plain HTTP at an IP address isn't worth trying: the probe has
    /// already reached the server that way, and in a container it's usually the container's own address anyway.
    static func secureAddress(fromPublicInfo data: Data) -> URL? {
        struct Info: Decodable { let LocalAddress: String? }
        guard let string = try? JSONDecoder().decode(Info.self, from: data).LocalAddress,
              var components = URLComponents(string: string),
              let host = components.host, !host.isEmpty else { return nil }
        switch components.scheme?.lowercased() {
        case "https":
            break
        case "http":
            // IPv4 and IPv6 literals; certificates are issued for names.
            guard ipv4(host) == nil, !host.contains(":") else { return nil }
            components.scheme = "https"
            components.port = nil
        default:
            return nil
        }
        return components.url
    }

    // MARK: - Web probe

    /// Asks every address on the local subnets for Jellyfin's public server info on each of `webPorts`, until all have
    /// answered or failed, or `timeout` passes. Each server found is passed on straight away, then again at its HTTPS
    /// address if it reports one that works.
    private static func probeWebPorts(
        timeout: Duration,
        found: @escaping @Sendable (DiscoveredServer, Source) -> Void
    ) async {
        let hosts = Set(localSubnets().flatMap(\.sweepAddresses)).sorted()
        let targets = webPorts.flatMap { port in
            hosts.compactMap { URL(string: "http://\(dottedString($0)):\(port)") }
        }
        guard !targets.isEmpty else { return }

        let configuration = URLSessionConfiguration.ephemeral
        // An address with nothing on it never answers, so the wait is short; a server on the same network answers
        // in milliseconds.
        configuration.timeoutIntervalForRequest = 1.2
        configuration.timeoutIntervalForResource = 1.5
        configuration.waitsForConnectivity = false
        configuration.httpMaximumConnectionsPerHost = 1
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        // A published address may go out to the internet and back in through the router, so it gets longer. It's
        // checked with the system's usual certificate trust: an address the app couldn't sign in at isn't offered.
        let secureConfiguration = URLSessionConfiguration.ephemeral
        secureConfiguration.timeoutIntervalForRequest = 3
        secureConfiguration.timeoutIntervalForResource = 4
        secureConfiguration.waitsForConnectivity = false
        secureConfiguration.httpCookieStorage = nil
        secureConfiguration.urlCache = nil
        let secureSession = URLSession(configuration: secureConfiguration)
        defer { secureSession.invalidateAndCancel() }

        // Whichever ends first, the probes or the time allowed, cancels the other.
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                await BoundedTaskGroup.forEach(targets, atMost: webProbeWidth) { root in
                    guard !Task.isCancelled else { return }
                    guard let data = await publicInfo(at: root, using: session),
                          let server = server(fromPublicInfo: data, at: root) else { return }
                    found(server, .probe)

                    // Only the same server counts: the published address could point somewhere else entirely.
                    guard let secure = secureAddress(fromPublicInfo: data),
                          let secureData = await publicInfo(at: secure, using: secureSession),
                          let secureServer = Self.server(fromPublicInfo: secureData, at: secure),
                          secureServer.id == server.id else { return }
                    found(DiscoveredServer(id: server.id, name: server.name, address: secure), .secure)
                }
            }
            group.addTask { try? await Task.sleep(for: timeout) }
            await group.next()
            group.cancelAll()
        }
    }

    /// Fetches `/System/Info/Public` from the server at `root`, or nil if nothing answers there with it.
    private static func publicInfo(at root: URL, using session: URLSession) async -> Data? {
        var request = URLRequest(url: root.appending(path: "System/Info/Public"))
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    // MARK: - Sockets

    /// Runs one search on the calling thread, blocking until `timeout` passes or the task is cancelled.
    private static func search(timeout: Duration, found: (DiscoveredServer) -> Void) {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else {
            logger.error("Couldn't open a socket for discovery: \(String(cString: strerror(errno)))")
            return
        }
        defer { close(fd) }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &on, socklen_t(MemoryLayout<Int32>.size))

        let subnets = localSubnets()
        let broadcasts = Set(subnets.map(\.broadcast) + [UInt32.max])
        // `reduce` rather than `contains`, so every broadcast is sent rather than stopping at the first that works.
        let broadcastSent = broadcasts.reduce(false) { send(on: fd, to: $1) || $0 }
        if !broadcastSent { logger.info("Broadcast discovery isn't available; asking each local address instead") }

        let clock = ContinuousClock()
        let start = clock.now
        let deadline = start + timeout
        var hasSwept = false
        var seen = Set<String>()
        var buffer = [UInt8](repeating: 0, count: 4096)

        while clock.now < deadline, !Task.isCancelled {
            if !hasSwept, !broadcastSent || (seen.isEmpty && clock.now - start > .seconds(1)) {
                hasSwept = true
                sweep(on: fd, subnets: subnets)
            }

            var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            guard poll(&descriptor, 1, 100) > 0 else { continue }

            var from = sockaddr_in()
            var fromLength = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &from) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    recvfrom(fd, &buffer, buffer.count, 0, $0, &fromLength)
                }
            }
            guard count > 0 else { continue }
            let sender = UInt32(bigEndian: from.sin_addr.s_addr)
            if let server = server(fromReply: Data(buffer[0 ..< count]), sender: sender, subnets: subnets),
               seen.insert(server.id).inserted {
                found(server)
            }
        }
    }

    /// Asks every address in each subnet, pausing now and then so the burst doesn't overrun the interface's queue.
    private static func sweep(on fd: Int32, subnets: [Subnet]) {
        let addresses = Set(subnets.flatMap(\.sweepAddresses))
        for (index, address) in addresses.enumerated() {
            if Task.isCancelled { return }
            _ = send(on: fd, to: address)
            if index % 32 == 31 { usleep(2_000) }
        }
    }

    /// Sends the question to `address` (host byte order). Returns whether it went.
    private static func send(on fd: Int32, to address: UInt32) -> Bool {
        var destination = sockaddr_in()
        destination.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        destination.sin_family = sa_family_t(AF_INET)
        destination.sin_port = port.bigEndian
        destination.sin_addr = in_addr(s_addr: address.bigEndian)
        let payload = Array(question.utf8)
        let sent = withUnsafePointer(to: &destination) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(fd, payload, payload.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return sent == payload.count
    }

    /// This device's IPv4 subnets, leaving out loopback, link-local, and point-to-point links like cellular and VPNs.
    static func localSubnets() -> [Subnet] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }

        var subnets: [Subnet] = []
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = entry.pointee
            let flags = Int32(interface.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_RUNNING != 0,
                  flags & IFF_LOOPBACK == 0, flags & IFF_POINTOPOINT == 0,
                  let address = interface.ifa_addr, address.pointee.sa_family == sa_family_t(AF_INET),
                  let netmask = interface.ifa_netmask else { continue }
            let subnet = Subnet(address: hostOrder(address), mask: hostOrder(netmask))
            // 169.254.x.x: a link with no real network on it.
            guard subnet.address & 0xFFFF_0000 != 0xA9FE_0000, !subnets.contains(subnet) else { continue }
            subnets.append(subnet)
        }
        return subnets
    }

    private static func hostOrder(_ address: UnsafeMutablePointer<sockaddr>) -> UInt32 {
        address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
    }

    /// "192.168.1.10" as a number in host byte order, or nil if `string` isn't a dotted IPv4 address.
    static func ipv4(_ string: String) -> UInt32? {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var value: UInt32 = 0
        for part in parts {
            guard let byte = UInt8(part) else { return nil }
            value = value << 8 | UInt32(byte)
        }
        return value
    }

    static func dottedString(_ address: UInt32) -> String {
        [24, 16, 8, 0].map { String((address >> UInt32($0)) & 0xFF) }.joined(separator: ".")
    }
}
